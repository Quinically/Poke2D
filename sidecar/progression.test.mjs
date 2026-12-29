import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

const cachePath = new URL('../data/cache/progression.json', import.meta.url);

test('the progression cache gives Scorbunny its Gen 8 stats and level-up moves', () => {
  const { Scorbunny } = JSON.parse(readFileSync(cachePath, 'utf8'));
  assert.equal(Scorbunny.hp, 50);
  assert.deepEqual(Scorbunny.types, ['Fire']);
  assert.deepEqual(Scorbunny.abilities, ['Blaze', 'Libero']);
  assert.deepEqual(Scorbunny.ability_slots, { 0: 'Blaze', H: 'Libero' });
  assert.deepEqual(Scorbunny.moves, [
    [1, 'Growl'], [1, 'Tackle'], [6, 'Ember'], [8, 'Quick Attack'], [12, 'Double Kick'],
    [17, 'Flame Charge'], [20, 'Agility'], [24, 'Headbutt'], [28, 'Counter'], [32, 'Bounce'],
    [36, 'Double-Edge'],
  ]);
});

test('evolution moves and pre-evolution level-up moves keep their original levels', () => {
  const { Cinderace, Raboot } = JSON.parse(readFileSync(cachePath, 'utf8'));
  assert.equal(Cinderace.prevo, 'Raboot');
  assert.equal(Raboot.prevo, 'Scorbunny');
  assert.deepEqual(Cinderace.moves.filter(([level]) => level === 0), [[0, 'Pyro Ball']]);
  assert.deepEqual(Cinderace.moves.filter(([, name]) => name === 'Double-Edge'), [[54, 'Double-Edge']]);
  assert.deepEqual(Raboot.moves.filter(([, name]) => name === 'Double-Edge'), [[48, 'Double-Edge']]);
});

test('Sinnoh Gen 8 data fills in the species absent from Sword and Shield', () => {
  const { Poochyena, Silcoon, Wurmple, Beautifly } = JSON.parse(readFileSync(cachePath, 'utf8'));
  assert.deepEqual(Poochyena.ability_slots, { 0: 'Run Away', 1: 'Quick Feet', H: 'Rattled' });
  assert.ok(Poochyena.moves.some(([level, name]) => level === 13 && name === 'Mud-Slap'));
  assert.deepEqual(Wurmple.moves, [[1, 'String Shot'], [1, 'Tackle'], [5, 'Poison Sting'], [15, 'Bug Bite']]);
  assert.equal(Silcoon.prevo, 'Wurmple');
  assert.equal(Beautifly.prevo, 'Silcoon');
  assert.deepEqual(Beautifly.types, ['Bug', 'Flying']);
});
