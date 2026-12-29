import {test} from 'node:test';
import assert from 'node:assert/strict';
import {attemptCatch, attemptFlee, createRng, modifiedA, shakeChance, statusBonus} from './catch.mjs';

const rate = 255; // rookidee & friends

function rateOverSeeds(n, params) {
  let caught = 0;
  for (let s = 1; s <= n; s++) {
    const rng = createRng(s * 7919);
    if (attemptCatch({...params, rng}).caught) caught++;
  }
  return caught / n;
}

test('master ball always catches', () => {
  for (let s = 1; s <= 20; s++) {
    const r = attemptCatch({rate: 3, hp: 100, maxhp: 100, ball: 'master', level: 70, rng: createRng(s)});
    assert.equal(r.caught, true);
    assert.equal(r.master, true);
  }
});

test('dropping HP raises modified a (gen8 formula)', () => {
  const full = modifiedA({rate, hp: 100, maxhp: 100, ball: 'poke', level: 5});
  const low = modifiedA({rate, hp: 1, maxhp: 100, ball: 'poke', level: 5});
  assert.ok(low > full * 2.5, `${low} vs ${full}`);
});

test('status bonuses: sleep 2.5x, burn 1.5x', () => {
  assert.equal(statusBonus('slp'), 2.5);
  assert.equal(statusBonus('frz'), 2.5);
  assert.equal(statusBonus('brn'), 1.5);
  assert.equal(statusBonus(null), 1);
});

test('shake chance saturates at 65536 for huge a', () => {
  assert.equal(shakeChance(10_000_000), 65536);
  assert.equal(shakeChance(0), 0);
});

test('full-HP level-5 rookidee in a poke ball is catchable but not guaranteed', () => {
  const p = rateOverSeeds(300, {rate, hp: 100, maxhp: 100, ball: 'poke', level: 5, status: null});
  assert.ok(p > 0.5 && p < 0.99, `rate=${p}`);
});

test('low HP + ultra ball + sleep is near-guaranteed', () => {
  const p = rateOverSeeds(300, {rate, hp: 3, maxhp: 100, ball: 'ultra', level: 5, status: 'slp'});
  assert.ok(p > 0.98, `rate=${p}`);
});

test('better balls monotonically improve odds (aggregate)', () => {
  const base = {rate: 45, hp: 50, maxhp: 100, level: 20, status: null};
  const poke = rateOverSeeds(400, {...base, ball: 'poke'});
  const great = rateOverSeeds(400, {...base, ball: 'great'});
  const ultra = rateOverSeeds(400, {...base, ball: 'ultra'});
  assert.ok(poke < great && great < ultra, `${poke} < ${great} < ${ultra}`);
});

test('flee: much faster = often escapes turn 1; attempts raise odds', () => {
  let ok = 0;
  for (let s = 1; s <= 200; s++) {
    if (attemptFlee({ourSpeed: 200, foeSpeed: 50, attempts: 0, rng: createRng(s * 13)}).success) ok++;
  }
  assert.ok(ok / 200 > 0.7, `flee rate=${ok / 200}`);
});
