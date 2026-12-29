// Heuristic AI opponent for the Gen 8 battle sidecar.
//
// Extends Showdown's BattlePlayer: receiveRequest() gets this side's choice
// request, observeLine() lets us track the foe from the omniscient battle log.
// Damage is never computed here — this only picks *which* move/switch to ask
// the engine for, using type effectiveness and simple board awareness. The
// engine itself resolves every outcome exactly.

import {createRequire} from 'node:module';

const require = createRequire(import.meta.url);
const {Dex} = require('pokemon-showdown');
const {BattlePlayer} = require('pokemon-showdown/dist/sim/battle-stream');

function mulberry32(seed) {
  let a = seed >>> 0;
  return () => {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function hpFraction(condition) {
  if (!condition || condition.endsWith(' fnt')) return 0;
  const m = /^(\d+)\/(\d+)/.exec(condition);
  if (!m) return 1;
  return Number(m[1]) / Number(m[2]);
}

function speciesOf(details) {
  return (details || '').split(', ')[0];
}

/** 2 ** Dex.getEffectiveness exponent sum = real type multiplier (0, 0.25, 1, 2, 4). */
function typeMultiplier(moveType, defenderSpecies) {
  if (!defenderSpecies) return 1;
  return 2 ** Dex.getEffectiveness(moveType, defenderSpecies);
}

export class HeuristicAI extends BattlePlayer {
  constructor(playerStream, options = {}) {
    super(playerStream, false);
    this.rng = mulberry32(options.seed ?? 12345);
    this.foe = {species: null, hpFrac: 1, status: null, boosts: {}};
    this.own = {boosts: {}, status: null};
    this.foeTeam = [];
    this.dynamaxed = false;
  }

  receiveError(error) {
    // A stale choice after a faint/switch is normal; never crash the sidecar.
    if (!error.message.startsWith('[Unavailable choice]')) {
      console.error('[ai] error:', error.message);
    }
  }

  /** Feed every omniscient log line here to keep a minimal read on the foe. */
  observeLine(line) {
    if (!line.startsWith('|')) return;
    const parts = line.slice(1).split('|');
    const [tag, a = '', b = '', c = ''] = parts;
    const isFoe = a.startsWith('p1a:');
    const isOwn = a.startsWith('p2a:');
    switch (tag) {
      case 'switch':
      case 'drag':
        if (isFoe) {
          this.foe.species = speciesOf(b);
          this.foe.hpFrac = hpFraction(c);
          this.foe.boosts = {};
        } else if (isOwn) {
          this.own.boosts = {};
          this.own.status = null;
        }
        break;
      case 'poke':
        if (a === 'p1') this.foeTeam.push(speciesOf(b));
        break;
      case 'damage':
      case 'heal':
        if (isFoe) this.foe.hpFrac = hpFraction(b);
        break;
      case '-status':
        if (isFoe) this.foe.status = b;
        if (isOwn) this.own.status = b;
        break;
      case '-curestatus':
        if (isFoe) this.foe.status = null;
        if (isOwn) this.own.status = null;
        break;
      case '-boost':
        if (isFoe) this.foe.boosts[b] = (this.foe.boosts[b] || 0) + Number(c);
        if (isOwn) this.own.boosts[b] = (this.own.boosts[b] || 0) + Number(c);
        break;
      case '-unboost':
        if (isFoe) this.foe.boosts[b] = (this.foe.boosts[b] || 0) - Number(c);
        if (isOwn) this.own.boosts[b] = (this.own.boosts[b] || 0) - Number(c);
        break;
      case '-clearboost':
        if (isFoe) this.foe.boosts = {};
        if (isOwn) this.own.boosts = {};
        break;
      case 'faint':
        if (isFoe) this.foe.status = null;
        break;
    }
  }

  /** Best type multiplier any of the attacker's STAB/known types gets vs defender. */
  matchupScore(attackerDetails, defenderSpecies) {
    if (!defenderSpecies) return 1;
    const atk = Dex.species.get(speciesOf(attackerDetails));
    if (!atk?.exists) return 1;
    return Math.max(...atk.types.map((t) => typeMultiplier(t, defenderSpecies)));
  }

  receiveRequest(request) {
    if (request.wait) return;
    const side = request.side.pokemon;

    if (request.forceSwitch) {
      const choices = request.forceSwitch.map((mustSwitch, i) => {
        if (!mustSwitch) return 'pass';
        const canSwitch = side
          .map((p, j) => ({p, j}))
          .filter(({p, j}) => j !== i && !p.condition.endsWith(' fnt'))
          .sort(
            (x, y) =>
              this.matchupScore(y.p.details, this.foe.species) -
              this.matchupScore(x.p.details, this.foe.species),
          );
        return canSwitch.length ? `switch ${canSwitch[0].j + 1}` : 'pass';
      });
      this.choose(choices.join(', '));
      return;
    }

    if (request.teamPreview) {
      const order = side
        .map((p, j) => j)
        .sort((x, y) => {
          const sx = Math.max(0, ...this.foeTeam.map((f) => this.matchupScore(side[x].details, f)));
          const sy = Math.max(0, ...this.foeTeam.map((f) => this.matchupScore(side[y].details, f)));
          return sy - sx;
        });
      this.choose(`team ${order.map((j) => j + 1).join('')}`);
      return;
    }

    const choices = (request.active || []).map((active, i) => {
      const pokemon = side[i];
      if (!pokemon || pokemon.condition.endsWith(' fnt') || pokemon.commanding) return 'pass';
      return this.chooseMove(active, pokemon);
    });
    this.choose(choices.join(', '));
  }

  chooseMove(active, pokemon) {
    const ownSpecies = Dex.species.get(speciesOf(pokemon.details));
    const foeSpecies = this.foe.species ? Dex.species.get(this.foe.species) : null;
    const ownHp = hpFraction(pokemon.condition);
    const maxMoves = active.maxMoves?.maxMoves;
    const moveList = maxMoves || active.moves || [];

    let best = -Infinity;
    let bestIndex = 1;
    let bestIsDamage = false;

    moveList.forEach((entry, idx) => {
      if (entry.disabled || entry.pp === 0) return;
      const move = Dex.moves.get(entry.id);
      if (!move.exists) return;
      const eff = foeSpecies ? typeMultiplier(move.type, foeSpecies) : 1;
      const stab = ownSpecies?.types?.includes(move.type) ? 1.5 : 1;
      let score;

      if (move.basePower > 0) {
        score = move.basePower * eff * stab;
        if (move.priority > 0 && this.foe.hpFrac < 0.35) score += 10;
        if (eff === 0) score = -1;
      } else if (move.status && !this.foe.status && eff > 0) {
        score = 38;
      } else if (move.volatileStatus === 'confusion' && eff > 0) {
        score = 22;
      } else if (move.heal) {
        score = ownHp < 0.55 ? 46 : 2;
      } else if (move.boosts && move.target === 'self') {
        const speBoost = this.own.boosts.spe || 0;
        score = speBoost >= 2 ? 3 : ownHp > 0.55 ? 30 : 8;
      } else if (move.weather || move.pseudoWeather || move.sideCondition) {
        score = 26;
      } else if (move.boosts) {
        score = 20 * eff;
      } else {
        score = 6;
      }

      // Small random jitter avoids perfectly repetitive play between seeds.
      score += this.rng() * 2;
      if (score > best) {
        best = score;
        bestIndex = idx + 1;
        bestIsDamage = move.basePower > 0;
      }
    });

    let choice = `move ${bestIndex}`;
    const wantDynamax =
      !maxMoves &&
      active.canDynamax &&
      bestIsDamage &&
      !this.dynamaxed &&
      (this.foe.hpFrac < 0.55 || ownHp > 0.65) &&
      this.rng() < 0.75;
    if (wantDynamax) {
      choice += ' dynamax';
      this.dynamaxed = true;
    }
    return choice;
  }
}
