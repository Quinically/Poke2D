// Gen 8 capture mechanics (Sword/Shield), per Bulbapedia "Catch rate":
//
//   a = floor((3*HPmax - 2*HPcur) / (3*HPmax) * 4096 * rate * ballBonus)
//       * levelBonus * statusBonus * difficulty
//   levelBonus = max((30 - level) / 10, 1)
//   statusBonus = 2.5 (sleep/freeze), 1.5 (paralysis/poison/burn), else 1
//   shakeChance b = 65536 * (a / 1044480)^0.1875, 4 shake checks (Gen VI+ formula,
//   unchanged through Gen VIII); caught iff all 4 pass.
//   Critical capture: c = floor(a * dexMultiplier / 6); if rand(0..255) < c, a
//   single shake check is made instead (much higher success chance).
// Master Ball bypasses the formula (guaranteed).
//
// Showdown's sim has no catching (trainer battles only), so this module is
// the authority for wild battles; the sidecar feeds the engine a hidden
// Splash turn when an attempt fails so the wild Pokemon still attacks.

export const BALL_BONUS = {poke: 1, great: 1.5, ultra: 2};

// Verified via PokeAPI pokemon-species capture_rate (2026-12-28).
export const CATCH_RATES = {
  rookidee: 255,
  yamper: 255,
  chewtle: 255,
  wooloo: 255,
  poochyena: 255,
  wurmple: 255,
  lotad: 255,
  zigzagoon: 255,
  ralts: 235,
  seedot: 255,
};

export function mulberry32(seed) {
  let a = seed >>> 0;
  return () => {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/** Returns rng(maxExclusive) -> int in [0, maxExclusive), seeded deterministically. */
export function createRng(seedNumber) {
  const next = mulberry32(seedNumber);
  return (maxExclusive) => Math.floor(next() * maxExclusive);
}

export function statusBonus(status) {
  if (status === 'slp' || status === 'frz') return 2.5;
  if (status === 'par' || status === 'psn' || status === 'tox' || status === 'brn') return 1.5;
  return 1;
}

export function criticalMultiplier(caughtSpeciesCount) {
  if (caughtSpeciesCount > 600) return 2.5;
  if (caughtSpeciesCount >= 451) return 2;
  if (caughtSpeciesCount >= 301) return 1.5;
  if (caughtSpeciesCount >= 151) return 1;
  if (caughtSpeciesCount >= 31) return 0.5;
  return 0;
}

export function modifiedA({rate, hp, maxhp, ball, status, level, difficulty = 1}) {
  const ballBonus = BALL_BONUS[ball] ?? 1;
  const levelBonus = Math.max((30 - level) / 10, 1);
  const inner = Math.floor(((3 * maxhp - 2 * hp) / (3 * maxhp)) * 4096 * rate * ballBonus);
  return inner * levelBonus * statusBonus(status) * difficulty;
}

export function shakeChance(a) {
  if (a <= 0) return 0;
  return Math.min(65536, 65536 * Math.pow(a / 1044480, 0.1875));
}

/**
 * Attempt one capture.
 * @returns {{caught:boolean, shakes:number, critical:boolean, a:number, master:boolean}}
 *   shakes = number of PASSED shake checks before success/break-out
 *   (non-critical success = 4; critical success = 1).
 */
export function attemptCatch({rate, hp, maxhp, ball, status, level, caughtSpecies = 0, difficulty = 1, rng}) {
  if (ball === 'master') {
    return {caught: true, shakes: 4, critical: false, a: Infinity, master: true};
  }
  const a = modifiedA({rate, hp, maxhp, ball, status, level, difficulty});
  const b = shakeChance(a);

  const critC = Math.floor((a * criticalMultiplier(caughtSpecies)) / 6);
  const critical = rng(256) < critC;
  if (critical) {
    const caught = rng(65536) < b;
    return {caught, shakes: caught ? 1 : 0, critical: true, a, master: false};
  }

  let shakes = 0;
  for (let i = 0; i < 4; i++) {
    if (rng(65536) < b) shakes++;
    else break;
  }
  return {caught: shakes === 4, shakes, critical: false, a, master: false};
}

/**
 * Gen III+ flee formula: base = (ourSpeed*128)/foeSpeed + 30*attempts,
 * capped at 255, then compared against a random 0..255 roll. (The raw
 * mod-256 reading wraps a 2x speed advantage to 0, which contradicts the
 * games; the capped form is what cartridge titles implement.)
 */
export function fleeOdds(ourSpeed, foeSpeed, attempts) {
  return Math.min(255, Math.floor((ourSpeed * 128) / Math.max(1, foeSpeed) + 30 * attempts));
}

export function attemptFlee({ourSpeed, foeSpeed, attempts, rng}) {
  const odds = fleeOdds(ourSpeed, foeSpeed, attempts);
  return {success: odds >= 255 || rng(256) < odds, odds};
}
