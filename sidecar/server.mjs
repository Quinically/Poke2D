// Poke2D battle sidecar: authoritative Gen 8 battles via pokemon-showdown.
//
// Godot (or any client) never computes battle outcomes. This server owns a
// Showdown BattleStream per battle, feeds the p2 side to a heuristic AI, and
// republishes the omniscient log as translated JSON events (see
// docs/CONTRACT.md + sidecar/protocol.mjs). Local HTTP only, 127.0.0.1.

import http from 'node:http';
import {appendFileSync, mkdirSync} from 'node:fs';
import {randomUUID} from 'node:crypto';
import {createRequire} from 'node:module';
import {parseLine} from './protocol.mjs';
import {attemptCatch, attemptFlee, createRng, CATCH_RATES} from './catch.mjs';
import {HeuristicAI} from './ai.mjs';
import {DEFAULT_PLAYER_TEAM, DEFAULT_ENEMY_TEAM} from './teams.mjs';

const require = createRequire(import.meta.url);
const {BattleStream, getPlayerStreams, Teams, Dex} = require('pokemon-showdown');

// gen8customgame, NOT gen8ou: OU's Dynamax Clause bans Dynamax entirely,
// but Dynamax is a core Gen 8 cartridge mechanic. Custom Game keeps Team
// Preview and all Gen 8 mechanics with no ladder clauses — closer to how
// in-game Sword/Shield story battles actually play.
const FORMAT = 'gen8customgame';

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
  constructor({player, enemy, seed, wild = false, caughtSpeciesCount = 0, hasFirstBadge = false}) {
    this.id = randomUUID();
    techLog(`battle ${this.id} created: ${player.name} vs ${enemy.name}, seed=${JSON.stringify(seed ?? [1, 2, 3, 4])}${wild ? ' [WILD]' : ''}`);
    this.events = [];
    this.seq = 0;
    this.done = false;
    this.lastRequest = null;
    this.rawLastRequest = null;
    this.battleSeed = seed ?? [1, 2, 3, 4];

    // Wild battles: catching/running live in this sidecar (Showdown's sim
    // has no ball throws). A failed ball/flee must still consume the
    // player's turn, so each p1 set secretly gains Splash as a last move:
    // on failure we spend that turn on Splash and suppress its log line,
    // letting the wild Pokemon attack normally. The client-facing request
    // is filtered so Splash never appears in the player's moveset UI.
    this.wild = !!wild;
    this.wildState = null;
    this.fleeAttempts = 0;
    this.caughtSpeciesCount = caughtSpeciesCount;
    this.hasFirstBadge = hasFirstBadge;
    this.playerSets = player.team;
    this.enemySets = enemy.team;
    this.suppressSplashMove = false;
    this.splashFallback = false;
    this.rng = createRng((this.battleSeed[0] * 31 + this.battleSeed[1]) * 7919 + 13);
    if (this.wild) {
      player = {
        ...player,
        team: player.team.map((s) => ({
          ...s,
          moves: [...s.moves.filter((m) => String(m).toLowerCase() !== 'splash'), 'Splash'],
        })),
      };
      this.playerSets = player.team;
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

    const spec = {formatid: FORMAT, seed: this.battleSeed};
    const p1spec = {name: player.name ?? 'Ash', team: Teams.pack(player.team)};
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
          if (event.species && ['switch', 'drag', 'poke', 'detailschange', 'replace'].includes(event.type)) {
            try {
              const types = Dex.species.get(event.species)?.types;
              if (types) event.types = types;
            } catch {}
          }
          if (this.wild) this._trackWild(event);
          if (
            this.suppressSplashMove &&
            event.type === 'move' &&
            event.side === 'p1' &&
            event.move === 'Splash'
          ) {
            this.suppressSplashMove = false;
            continue;
          }
          if (event.type === 'win' || event.type === 'tie') {
            // Report end-of-battle HP fractions (team order) so the client
            // persists party HP between battles.
            try {
              const b = this.battleStream?.battle;
              if (b?.p1) {
                event.party_hp = b.p1.pokemon.map((m) => (m.maxhp > 0 ? Math.max(0, m.hp) / m.maxhp : 1));
              }
            } catch {}
          }
          this.push(event);
          if (event.type === 'win' || event.type === 'tie') {
            this.done = true;
            techLog(`battle ${this.id} ended: ${event.type} ${event.winner ?? ''}`);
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
        const frac = this.playerSets?.[i]?.hp_frac;
        if (frac == null) return;
        const f = Math.min(1, Math.max(0, Number(frac)));
        mon.hp = Math.max(0, Math.round(mon.maxhp * f));
        if (mon.hp <= 0) mon.fainted = true;
      });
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
            this.rawLastRequest = request;
            // Always clone + enrich with types for the UI; wild battles
            // additionally hide the secret Splash filler from the moveset.
            const clientRequest = JSON.parse(JSON.stringify(request));
            for (const p of clientRequest.side?.pokemon ?? []) {
              if (this.wild && Array.isArray(p.moves)) {
                p.moves = p.moves.filter((m) => String(m).toLowerCase() !== 'splash');
              }
              try {
                const sp = Dex.species.get(String(p.details ?? '').split(', ')[0]);
                if (sp?.exists) p.types = sp.types;
              } catch {}
            }
            for (const act of clientRequest.active ?? []) {
              if (Array.isArray(act.moves)) {
                if (this.wild) {
                  act.moves = act.moves.filter(
                    (m) => String(m.id ?? m.move ?? '').toLowerCase() !== 'splash',
                  );
                }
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
                if (this.wild) {
                  act.maxMoves.maxMoves = mm.filter(
                    (m) => String(m.id ?? m.move ?? '').toLowerCase() !== 'splash',
                  );
                }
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
          this.push({type: 'error', message: line.slice('|error|'.length)});
          if (this.splashFallback) {
            // Hidden Splash was unavailable (e.g. Choice lock): spend the
            // turn on the first real move instead of deadlocking.
            this.splashFallback = false;
            this.suppressSplashMove = false;
            techLog(`battle ${this.id} splash unavailable, falling back to move 1`);
            void this.streams.p1.write('move 1');
          }
        }
      }
    }
  }

  choose(choice) {
    if (this.wild && choice?.type === 'catch') return this._attemptCatch(choice.ball ?? 'poke');
    if (this.wild && choice?.type === 'run') return this._attemptRun();
    const built = buildChoice(choice);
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

  _activePlayerInfo() {
    const side = this.rawLastRequest?.side?.pokemon ?? [];
    const idx = Math.max(0, side.findIndex((p) => p.active));
    const details = String(side[idx]?.details ?? '');
    const [species, lvl] = details.split(', ');
    const level = Number(String(lvl ?? '').replace('L', '')) || 50;
    return {idx, species: species ?? '', level, set: this.playerSets[idx] ?? {}};
  }

  _speedOf(set, speciesName, level) {
    const base = Dex.species.get(speciesName)?.stats?.spe ?? 50;
    const ev = set?.evs?.spe ?? 0;
    let natureMod = 1;
    try {
      const nat = Dex.natures.get(set?.nature || 'Serious');
      if (nat?.plus === 'spe') natureMod = 1.1;
      else if (nat?.minus === 'spe') natureMod = 0.9;
    } catch {}
    const lvl = level ?? set?.level ?? 50;
    return Math.floor(Math.floor(((2 * base + 31 + Math.floor(ev / 4)) * lvl) / 100 + 5) * natureMod);
  }

  _forceEnd(sideId) {
    techLog(`battle ${this.id} forcewin ${sideId}`);
    void this.streams.omniscient.write(`>forcewin ${sideId}`);
  }

  _splashPass() {
    const side = this.rawLastRequest?.side?.pokemon ?? [];
    const idx0 = Math.max(0, side.findIndex((p) => p.active));
    const moves = side[idx0]?.moves ?? [];
    const splashIdx = moves.findIndex((m) => String(m).toLowerCase() === 'splash');
    this.suppressSplashMove = splashIdx >= 0;
    this.splashFallback = true;
    const choice = splashIdx >= 0 ? `move ${splashIdx + 1}` : 'move 1';
    techLog(`battle ${this.id} spending turn on hidden filler: ${choice} (suppress=${this.suppressSplashMove})`);
    void this.streams.p1.write(choice);
  }

  _attemptCatch(ball) {
    const foe = this.wildState;
    const req = this.rawLastRequest;
    if (!foe || !req?.active || req.forceSwitch?.some(Boolean) || req.teamPreview || foe.hp <= 0) {
      this.push({type: 'error', message: 'catch not available right now'});
      return;
    }
    const {level: playerLevel} = this._activePlayerInfo();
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
      this._splashPass();
    }
  }

  _attemptRun() {
    const foe = this.wildState;
    const req = this.rawLastRequest;
    if (!foe || !req?.active || req.forceSwitch?.some(Boolean) || req.teamPreview) {
      this.push({type: 'error', message: 'cannot run right now'});
      return;
    }
    const {species, level, set} = this._activePlayerInfo();
    const ourSpeed = this._speedOf(set, species, level);
    const foeSpeed = this._speedOf(this.enemySets[0] ?? {}, foe.species, foe.level);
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
      this._splashPass();
    }
  }
}

const battles = new Map();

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

export function createSidecarServer() {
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
          seed: body.seed,
          wild: !!body.wild,
          caughtSpeciesCount: body.caughtSpeciesCount ?? 0,
          hasFirstBadge: !!body.hasFirstBadge,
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
