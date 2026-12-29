// Poke2D battle sidecar: authoritative Gen 8 battles via pokemon-showdown.
//
// Godot (or any client) never computes battle outcomes. This server owns a
// Showdown BattleStream per battle, feeds the p2 side to a heuristic AI, and
// republishes the omniscient log as translated JSON events (see
// docs/CONTRACT.md + sidecar/protocol.mjs). Local HTTP only, 127.0.0.1.

import http from 'node:http';
import {appendFileSync, mkdirSync} from 'node:fs';
import {randomInt, randomUUID} from 'node:crypto';
import {createRequire} from 'node:module';
import {parseLine} from './protocol.mjs';
import {attemptCatch, attemptFlee, createRng, CATCH_RATES} from './catch.mjs';
import {HeuristicAI} from './ai.mjs';
import {DEFAULT_PLAYER_TEAM, DEFAULT_ENEMY_TEAM} from './teams.mjs';

const require = createRequire(import.meta.url);
const {BattleStream, getPlayerStreams, Teams, Dex} = require('pokemon-showdown');

// Custom Game keeps Team Preview and Gen 8 cartridge mechanics. Apply
// Dynamax Clause to both sides until the client opts in for the battle.
const FORMAT = 'gen8customgame';
const LOCKED_FORMAT = `${FORMAT}@@@Dynamax Clause`;

// Technical log for debugging (logs/sidecar.log). Best-effort: never let
// logging failures take the battle down.
try {
  mkdirSync('logs', {recursive: true});
} catch {}
function techLog(msg) {
  try {
    appendFileSync('logs/sidecar.log', `${new Date().toISOString()} ${msg}\n`);
  } catch {}
}

export function buildChoice(choice) {
  if (!choice) return 'default';
  if (typeof choice === 'string') return choice;
  if (choice.raw) return choice.raw;
  switch (choice.type) {
    case 'move': {
      let s = `move ${choice.move}`;
      if (choice.mega) s += ' mega';
      if (choice.zmove) s += ' zmove';
      if (choice.ultra) s += ' ultra';
      if (choice.dynamax) s += ' dynamax';
      if (choice.target) s += ` ${choice.target}`;
      return s;
    }
    case 'switch':
      return `switch ${choice.index}`;
    case 'team': {
      const order = Array.isArray(choice.order) ? choice.order.join('') : String(choice.order);
      return `team ${order}`;
    }
    case 'pass':
      return 'pass';
    case 'default':
    default:
      return 'default';
  }
}

class BattleSession {
  constructor({player, enemy, seed, wild = false, caughtSpeciesCount = 0, hasFirstBadge = false, allowDynamax = false, onFinish}) {
    this.id = randomUUID();
    this.battleSeed = seed ?? Array.from({length: 4}, () => randomInt(65536));
    techLog(`battle ${this.id} created: ${player.name} vs ${enemy.name}, seed=${JSON.stringify(this.battleSeed)}${wild ? ' [WILD]' : ''}`);
    this.events = [];
    this.seq = 0;
    this.done = false;
    this.lastRequest = null;
    this.onFinish = onFinish;
    this.ending = false;

    this.wild = !!wild;
    this.wildState = null;
    this.fleeAttempts = 0;
    this.caughtSpeciesCount = caughtSpeciesCount;
    this.hasFirstBadge = hasFirstBadge;
    this.allowDynamax = allowDynamax;
    this.playerSets = player.team;
    this.partyPokemon = new Array(player.team.length).fill(null);
    this.partyIndices = player.team.flatMap((set, index) => Number(set.hp_frac ?? 1) <= 0 ? [] : [index]);
    this.faintPartyIndices = [];
    this.rng = createRng((this.battleSeed[0] * 31 + this.battleSeed[1]) * 7919 + 13);
    if (this.partyIndices.length === 0) {
      this.finish({type: 'win', winner: enemy.name ?? 'Rival'});
      return;
    }

    const battleStream = new BattleStream();
    this.battleStream = battleStream;
    this._hpApplied = false;
    this.streams = getPlayerStreams(battleStream);
    this.ai = new HeuristicAI(this.streams.p2, {seed: this.battleSeed[0] * 1000 + 7});
    void this.ai.start();

    void this.readOmniscient();
    void this.readPlayer();
    void this.ai.log; // BattlePlayer keeps its own log; we read omniscient instead.

    const spec = {formatid: this.allowDynamax ? FORMAT : LOCKED_FORMAT, seed: this.battleSeed};
    const p1spec = {name: player.name ?? 'Ash', team: Teams.pack(this.partyIndices.map((index) => player.team[index]))};
    const p2spec = {name: enemy.name ?? 'Rival', team: Teams.pack(enemy.team)};
    void this.streams.omniscient.write(
      `>start ${JSON.stringify(spec)}\n` +
        `>player p1 ${JSON.stringify(p1spec)}\n` +
        `>player p2 ${JSON.stringify(p2spec)}`,
    );
  }

  push(event) {
    this.events.push({seq: this.seq++, ...event});
  }

  finish(event) {
    if (this.done) return;
    event.party_hp = this.partyPokemon.map((m) => m?.maxhp > 0 ? Math.max(0, m.hp) / m.maxhp : 0);
    this.push(event);
    this.done = true;
    this.onFinish(this.id);
    techLog(`battle ${this.id} ended: ${event.type} ${event.winner ?? ''}`);
  }

  // Showdown player streams push whole messages joined by '\n' with NO
  // trailing newline (see getPlayerStreams in sim/battle-stream). Consumers
  // must split each chunk directly — buffering for a trailing newline would
  // hold the final line (|request|{...}) forever and deadlock the battle.
  async readOmniscient() {
    for await (const chunk of this.streams.omniscient) {
      for (const rawLine of String(chunk).split('\n')) {
        const line = rawLine.trimEnd();
        if (!line || line.startsWith('>')) continue;
        try {
          this.ai.observeLine(line);
        } catch (err) {
          console.error('[sidecar] ai.observeLine failed:', err.message);
        }
        const event = parseLine(line);
        if (event) {
          if (event.type === 'switch' || event.type === 'drag') {
            event.shiny = (event.details ?? '').split(', ').includes('shiny');
          }
          if (event.type === 'faint' && String(event.target).startsWith('p1')) {
            event.partyIndex = this.faintPartyIndices.shift();
          }
          if (event.species && ['switch', 'drag', 'poke', 'detailschange', 'replace'].includes(event.type)) {
            try {
              const types = Dex.species.get(event.species)?.types;
              if (types) event.types = types;
            } catch {}
          }
          if (this.wild) this._trackWild(event);
          if (event.type === 'win' || event.type === 'tie') {
            this.finish(event);
          } else {
            this.push(event);
          }
        }
      }
    }
  }

  _applyStartingHp() {
    // Player sets may carry hp_frac (persisted party HP). Apply it to the
    // sim pokemon before team preview completes so switch conditions and
    // damage math start from the saved fraction.
    try {
      const battle = this.battleStream?.battle;
      if (!battle?.p1) return;
      battle.p1.pokemon.forEach((mon, i) => {
        const index = this.partyIndices[i];
        this.partyPokemon[index] = mon;
        const frac = Number(this.playerSets[index].hp_frac ?? 1);
        if (Number.isFinite(frac)) mon.hp = Math.min(mon.maxhp, Math.max(1, Math.round(mon.maxhp * frac)));
      });
      const getRequestData = battle.p1.getRequestData.bind(battle.p1);
      battle.p1.getRequestData = (...args) => {
        const request = getRequestData(...args);
        for (const [index, entry] of request.pokemon.entries()) {
          entry.partyIndex = this.partyPokemon.indexOf(battle.p1.pokemon[index]);
        }
        return request;
      };
      // Capture the object at log time. The active slot and nickname in a
      // translated faint event cannot identify a party member after a switch.
      const add = battle.add.bind(battle);
      battle.add = (tag, ...args) => {
        if (tag === 'faint' && args[0]?.side === battle.p1) {
          this.faintPartyIndices.push(this.partyPokemon.indexOf(args[0]));
        }
        return add(tag, ...args);
      };
      techLog(`battle ${this.id} starting HP applied`);
    } catch (err) {
      console.error('[sidecar] apply starting HP failed:', err.message);
    }
  }

  async readPlayer() {
    for await (const chunk of this.streams.p1) {
      if (!this._hpApplied) {
        this._hpApplied = true;
        this._applyStartingHp();
      }
      for (const rawLine of String(chunk).split('\n')) {
        const line = rawLine.trimEnd();
        if (line.startsWith('|request|')) {
          try {
            const request = JSON.parse(line.slice('|request|'.length));
            const clientRequest = JSON.parse(JSON.stringify(request));
            const liveParty = this.battleStream.battle.p1.pokemon;
            for (const [index, p] of (clientRequest.side?.pokemon ?? []).entries()) {
              if (p.partyIndex === undefined) {
                // The initial preview was serialized before starting HP was restored.
                p.partyIndex = this.partyPokemon.indexOf(liveParty[index]);
                p.condition = liveParty[index].getSwitchRequestData().condition;
              }
              try {
                const sp = Dex.species.get(String(p.details ?? '').split(', ')[0]);
                if (sp?.exists) p.types = sp.types;
              } catch {}
            }
            for (const act of clientRequest.active ?? []) {
              if (!this.allowDynamax) {
                delete act.canDynamax;
                delete act.maxMoves;
              }
              if (Array.isArray(act.moves)) {
                for (const m of act.moves) {
                  try {
                    const mv = Dex.moves.get(m.id ?? m.move);
                    if (mv?.exists) {
                      m.type = mv.type;
                      m.category = mv.category;
                      m.power = mv.basePower || 0;
                      m.accuracy = mv.accuracy === true ? null : (mv.accuracy ?? null);
                      m.priority = mv.priority || 0;
                      m.desc = mv.shortDesc || null;
                    }
                  } catch {}
                }
              }
              const mm = act.maxMoves?.maxMoves;
              if (Array.isArray(mm)) {
                for (const m of act.maxMoves.maxMoves) {
                  try {
                    const mv = Dex.moves.get(m.id ?? m.move);
                    if (mv?.exists) {
                      m.type = mv.type;
                      m.category = mv.category;
                      m.power = mv.basePower || 0;
                      m.accuracy = mv.accuracy === true ? null : (mv.accuracy ?? null);
                      m.priority = mv.priority || 0;
                      m.desc = mv.shortDesc || null;
                    }
                  } catch {}
                }
              }
            }
            this.lastRequest = clientRequest;
            if (!request.wait) this.push({type: 'request', request: clientRequest});
          } catch (err) {
            console.error('[sidecar] bad request JSON:', err.message);
          }
        } else if (line.startsWith('|error|')) {
          const message = line.slice('|error|'.length);
          this.push({type: 'error', message});
          // Showdown sends its own corrected request for unavailable choices.
          if (!message.startsWith('[Unavailable choice]')) this._repeatRequest();
        }
      }
    }
  }

  choose(choice) {
    if (this.done || this.ending) return;
    if (this.wild && choice?.type === 'catch') return this._attemptCatch(choice.ball ?? 'poke');
    if (this.wild && choice?.type === 'run') return this._attemptRun();
    const built = buildChoice(choice);
    if (!this.allowDynamax && (choice?.dynamax ||
        /(?:^|[,\n])\s*move\s+[^,\n]+\s(?:dynamax|gigantamax|max)(?:\s+[+-]?[1-3])?\s*(?=$|[,\n])/i.test(built))) {
      return this._rejectChoice('Dynamax is locked for this battle.');
    }
    techLog(`battle ${this.id} p1 choice: ${built}`);
    void this.streams.p1.write(built);
  }

  _trackWild(event) {
    const w = this.wildState;
    switch (event.type) {
      case 'switch':
      case 'drag':
        if (event.side === 'p2') {
          this.wildState = {
            species: event.species,
            level: event.level ?? 50,
            hp: event.hp,
            maxhp: event.maxhp,
            status: event.status || null,
          };
        }
        break;
      case 'damage':
      case 'heal':
        if (w && String(event.target).startsWith('p2')) {
          w.hp = event.hp;
          w.maxhp = event.maxhp;
        }
        break;
      case 'status':
        if (w && String(event.target).startsWith('p2')) w.status = event.status;
        break;
      case 'curestatus':
        if (w && String(event.target).startsWith('p2')) w.status = null;
        break;
      case 'faint':
        if (w && String(event.target).startsWith('p2')) w.hp = 0;
        break;
    }
  }

  _repeatRequest() {
    const p1 = this.battleStream?.battle?.p1;
    if (!this.done && !this.ending && p1?.activeRequest && !p1.activeRequest.wait &&
        !p1.isChoiceDone() && this.lastRequest && !this.lastRequest.wait) {
      this.push({type: 'request', request: this.lastRequest});
    }
  }

  _rejectChoice(message) {
    this.push({type: 'error', message});
    this._repeatRequest();
  }

  _wildTurnAvailable() {
    const p1 = this.battleStream?.battle?.p1;
    return p1?.requestState === 'move' && !p1.isChoiceDone() &&
      p1.active[0]?.hp > 0 && this.wildState?.hp > 0;
  }

  _forceEnd(sideId) {
    this.ending = true;
    techLog(`battle ${this.id} forcewin ${sideId}`);
    void this.streams.omniscient.write(`>forcewin ${sideId}`);
  }

  _spendWildTurn() {
    // The trainer used the turn. A direct pass cannot be blocked by
    // Taunt, Choice items, or the Pokémon's current moveset.
    const battle = this.battleStream.battle;
    battle.p1.choice.actions.push({choice: 'pass'});
    if (battle.allChoicesDone()) battle.commitChoices();
    battle.sendUpdates();
  }

  _attemptCatch(ball) {
    const foe = this.wildState;
    if (!this._wildTurnAvailable()) {
      this._rejectChoice('catch not available right now');
      return;
    }
    const playerLevel = this.battleStream.battle.p1.active[0].level;
    const difficulty = !this.hasFirstBadge && foe.level > playerLevel ? 410 / 4096 : 1;
    const rate = CATCH_RATES[String(foe.species).toLowerCase()] ?? 255;
    const result = attemptCatch({
      rate,
      hp: foe.hp,
      maxhp: foe.maxhp,
      ball,
      status: foe.status,
      level: foe.level,
      caughtSpecies: this.caughtSpeciesCount,
      difficulty,
      rng: this.rng,
    });
    techLog(
      `battle ${this.id} catch attempt ball=${ball} vs ${foe.species} hp=${foe.hp}/${foe.maxhp} status=${foe.status} -> caught=${result.caught} shakes=${result.shakes} crit=${result.critical} a=${Math.round(result.a)}`,
    );
    this.push({type: 'catch_begin', ball, species: foe.species});
    const showShakes = result.caught ? (result.critical ? 1 : 3) : result.shakes;
    for (let i = 1; i <= showShakes; i++) {
      this.push({
        type: 'catch_shake',
        index: i,
        breaks: !result.caught && i === showShakes,
        critical: result.critical,
      });
    }
    if (result.caught) {
      this.push({
        type: 'caught',
        species: foe.species,
        critical: result.critical,
        ball,
        hp: foe.hp,
        maxhp: foe.maxhp,
      });
      this._forceEnd('p1');
    } else {
      this.push({type: 'catch_fail', shakes: result.shakes, species: foe.species});
      this._spendWildTurn();
    }
  }

  _attemptRun() {
    if (!this._wildTurnAvailable()) {
      this._rejectChoice('cannot run right now');
      return;
    }
    const battle = this.battleStream.battle;
    const ourSpeed = battle.p1.active[0].storedStats.spe;
    const foeSpeed = battle.p2.active[0].storedStats.spe;
    const result = attemptFlee({ourSpeed, foeSpeed, attempts: this.fleeAttempts, rng: this.rng});
    techLog(
      `battle ${this.id} flee attempt speeds=${ourSpeed}/${foeSpeed} attempts=${this.fleeAttempts} odds=${result.odds} -> ${result.success}`,
    );
    if (result.success) {
      this.push({type: 'fled'});
      this._forceEnd('p2');
    } else {
      this.fleeAttempts++;
      this.push({type: 'flee_fail', attempts: this.fleeAttempts});
      this._spendWildTurn();
    }
  }
}

const COMPLETED_BATTLE_TTL_MS = 5 * 60 * 1000;

function sendJson(res, status, body) {
  const data = JSON.stringify(body);
  res.writeHead(status, {
    'content-type': 'application/json',
    'access-control-allow-origin': '*',
    'access-control-allow-headers': 'content-type',
    'access-control-allow-methods': 'GET,POST,OPTIONS',
  });
  res.end(data);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let data = '';
    req.on('data', (chunk) => (data += chunk));
    req.on('end', () => {
      if (!data) return resolve({});
      try {
        resolve(JSON.parse(data));
      } catch (err) {
        reject(err);
      }
    });
  });
}

export function createSidecarServer({defaultSeed} = {}) {
  const battles = new Map();
  return http.createServer(async (req, res) => {
    if (req.method === 'OPTIONS') return sendJson(res, 204, {});
    const url = new URL(req.url, 'http://127.0.0.1');
    try {
      if (req.method === 'GET' && url.pathname === '/health') {
        return sendJson(res, 200, {ok: true, format: FORMAT, battles: battles.size});
      }

      if (req.method === 'POST' && url.pathname === '/battles') {
        const body = await readBody(req);
        const player = body.player ?? {name: 'Ash', team: DEFAULT_PLAYER_TEAM};
        const enemy = body.enemy ?? {name: 'Rival', team: DEFAULT_ENEMY_TEAM};
        if (!Array.isArray(player.team) || player.team.length < 1 || player.team.length > 6) {
          return sendJson(res, 400, {error: 'player.team must have 1-6 sets'});
        }
        if (!Array.isArray(enemy.team) || enemy.team.length < 1 || enemy.team.length > 6) {
          return sendJson(res, 400, {error: 'enemy.team must have 1-6 sets'});
        }
        const session = new BattleSession({
          player,
          enemy,
          seed: body.seed ?? defaultSeed,
          wild: !!body.wild,
          caughtSpeciesCount: body.caughtSpeciesCount ?? 0,
          hasFirstBadge: !!body.hasFirstBadge,
          allowDynamax: body.allowDynamax === true,
          onFinish: (id) => setTimeout(() => battles.delete(id), COMPLETED_BATTLE_TTL_MS).unref(),
        });
        battles.set(session.id, session);
        // Give the engine a tick to emit teampreview/poke lines before replying.
        await new Promise((r) => setTimeout(r, 50));
        return sendJson(res, 201, {battleId: session.id, events: session.events, done: session.done});
      }

      const battleMatch = /^\/battles\/([^/]+)\/(events|choice|request)$/.exec(url.pathname);
      if (battleMatch) {
        const [, id, action] = battleMatch;
        const session = battles.get(id);
        if (!session) return sendJson(res, 404, {error: 'battle not found'});

        if (req.method === 'GET' && action === 'events') {
          const since = Number(url.searchParams.get('since') ?? -1);
          return sendJson(res, 200, {
            events: session.events.filter((e) => e.seq > since),
            done: session.done,
          });
        }
        if (req.method === 'GET' && action === 'request') {
          return sendJson(res, 200, session.lastRequest ?? {});
        }
        if (req.method === 'POST' && action === 'choice') {
          const body = await readBody(req);
          session.choose(body.choice);
          await new Promise((r) => setTimeout(r, 30));
          return sendJson(res, 200, {ok: true});
        }
      }

      return sendJson(res, 404, {error: 'not found'});
    } catch (err) {
      console.error('[sidecar]', err);
      return sendJson(res, 500, {error: String(err?.message ?? err)});
    }
  });
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const port = Number(process.env.POKE_SIDECAR_PORT ?? 8765);
  createSidecarServer().listen(port, '127.0.0.1', () => {
    console.log(`[sidecar] Poke2D battle sidecar (${FORMAT}) listening on http://127.0.0.1:${port}`);
  });
}
