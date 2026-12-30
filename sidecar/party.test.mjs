import assert from 'node:assert/strict';
import {once} from 'node:events';
import {test} from 'node:test';
import {createSidecarServer} from './server.mjs';
import {catchProbability} from './catch.mjs';

async function connect(t) {
  const server = createSidecarServer().listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => new Promise((resolve) => server.close(resolve)));
  const base = `http://127.0.0.1:${server.address().port}`;
  return async (path, body) => {
    const response = await fetch(base + path, body === undefined ? undefined : {
      method: 'POST', headers: {'content-type': 'application/json'}, body: JSON.stringify(body),
    });
    assert.ok(response.ok, `${response.status} ${path}`);
    return response.json();
  };
}

const set = (species, moves, fields = {}) => ({species, name: species, moves, level: 50, ...fields});
const passiveFoe = set('Wooloo', ['Splash']);

async function start(request, team, enemy = passiveFoe, fields = {}) {
  const {battleId, events} = await request('/battles', {
    seed: [1, 2, 3, 4], player: {name: 'Ash', team}, enemy: {name: 'Rival', team: [enemy]}, ...fields,
  });
  const choice = async (action) => request(`/battles/${battleId}/choice`, {choice: action});
  const read = async () => request(`/battles/${battleId}/events`);
  const readRequest = async () => request(`/battles/${battleId}/request`);
  const preview = events.find((event) => event.type === 'request' && event.request.teamPreview);
  if (preview) await choice({type: 'team', order: preview.request.side.pokemon.map((_, i) => i + 1)});
  return {choice, read, readRequest};
}

function lastRequest(events) {
  return events.findLast((event) => event.type === 'request')?.request;
}

test('Dynamax is locked for both sides by default and rejected choices can be retried', async (t) => {
  const request = await connect(t);
  const battle = await start(request, [set('Pikachu', ['Quick Attack'])], set('Wooloo', ['Tackle']));
  const opening = (await battle.read()).events;
  assert.ok(opening.some(({tag, parts}) => tag === 'rule' && parts[0].startsWith('Dynamax Clause:')));
  assert.deepEqual(await battle.readRequest(), lastRequest(opening));
  for (const choice of [{type: 'move', move: 1, dynamax: true}, {raw: 'move 1 gigantamax'}, 'move 1 max']) {
    const {events: before} = await battle.read();
    await battle.choice(choice);
    const retry = (await battle.read()).events.slice(before.length);
    assert.deepEqual(retry.map(({type}) => type), ['error', 'request']);
    assert.match(retry[0].message, /Dynamax is locked/);
    assert.deepEqual(lastRequest(retry), lastRequest(opening));
    const [active] = lastRequest(retry).active;
    assert.equal(Object.hasOwn(active, 'canDynamax'), false);
    assert.equal(Object.hasOwn(active, 'maxMoves'), false);
  }
  await battle.choice({type: 'move', move: 1});
  const {events} = await battle.read();
  assert.ok(events.some(({type, side, move}) => type === 'move' && side === 'p1' && move === 'Quick Attack'));
  assert.ok(events.some(({type, side, move}) => type === 'move' && side === 'p2' && move === 'Tackle'));
  assert.equal(events.some(({type}) => type === 'dynamax'), false);
});

test('a battle can explicitly allow Dynamax', async (t) => {
  const request = await connect(t);
  const battle = await start(request, [set('Pikachu', ['Quick Attack'])], set('Wooloo', ['Tackle']), {allowDynamax: true});
  assert.ok((await battle.readRequest()).active[0].canDynamax);
  await battle.choice({type: 'move', move: 1, dynamax: true});
  const {events} = await battle.read();
  assert.ok(events.some(({type, target}) => type === 'dynamax' && target.startsWith('p1')));
  assert.ok(lastRequest(events).active[0].maxMoves?.maxMoves?.length);
});

test('escape after switching preserves HP by original party slot', async (t) => {
  const request = await connect(t);
  const battle = await start(request, [
    set('Pikachu', ['Quick Attack'], {hp_frac: 0.5}),
    set('Jolteon', ['Quick Attack'], {hp_frac: 1}),
  ], passiveFoe, {wild: true});
  await battle.choice({type: 'switch', index: 2});
  await battle.choice({type: 'run'});
  if (!(await battle.read()).events.some((event) => event.type === 'fled')) await battle.choice({type: 'run'});
  const {events} = await battle.read();
  const result = events.find((event) => event.type === 'win');
  assert.ok(events.some((event) => event.type === 'fled'));
  assert.ok(result.party_hp[0] > 0.49 && result.party_hp[0] < 0.51, JSON.stringify(result.party_hp));
  assert.equal(result.party_hp[1], 1);
  assert.deepEqual(lastRequest(events).side.pokemon.map((mon) => mon.partyIndex), [1, 0]);
});

test('an already fainted Pokémon does not prevent defeat of the only usable member', async (t) => {
  const request = await connect(t);
  const battle = await start(request, [
    set('Pikachu', ['Growl'], {level: 1, hp_frac: 0}),
    set('Pikachu', ['Growl'], {level: 1, hp_frac: 0.01, shiny: true}),
  ], set('Arcanine', ['Extreme Speed']));
  const opening = (await battle.read()).events;
  assert.deepEqual(lastRequest(opening).side.pokemon.map((mon) => mon.partyIndex), [1]);
  assert.equal(opening.find((event) => event.type === 'switch' && event.side === 'p1').shiny, true);
  await battle.choice({type: 'move', move: 1});
  const {events, done} = await battle.read();
  assert.equal(done, true);
  assert.equal(events.find((event) => event.type === 'faint').partyIndex, 1);
  const result = events.find((event) => event.type === 'win');
  assert.equal(result.winner, 'Rival');
  assert.deepEqual(result.party_hp, [0, 0]);
});

test('a failed escape gives the foe a turn without attacking on the player’s behalf', async (t) => {
  const request = await connect(t);
  const battle = await start(request, [set('Shuckle', ['Tackle'])], set('Rookidee', ['Peck']), {wild: true});
  await battle.choice({type: 'run'});
  const {events, done} = await battle.read();
  const failure = events.find((event) => event.type === 'flee_fail');
  assert.ok(failure);
  assert.equal(done, false);
  assert.ok(events.some((event) => event.seq > failure.seq && event.type === 'damage' && event.target.startsWith('p1')));
  assert.equal(events.some((event) => event.seq > failure.seq && event.type === 'move' && event.side === 'p1'), false);
  assert.ok(lastRequest(events).active);
});

test('a failed catch while taunted spends the turn without using a real move', async (t) => {
  const request = await connect(t);
  const battle = await start(request, [set('Shuckle', ['Tackle'], {level: 5})],
    set('Grimmsnarl', ['Taunt'], {ability: 'Prankster'}), {wild: true});
  await battle.choice({type: 'move', move: 1});
  await battle.choice({type: 'catch', ball: 'poke'});
  const {events, done} = await battle.read();
  const failure = events.find((event) => event.type === 'catch_fail');
  assert.ok(failure);
  assert.equal(done, false);
  assert.equal(events.some((event) => event.seq > failure.seq && event.type === 'move' && event.side === 'p1'), false);
  assert.ok(events.some((event) => event.seq > failure.seq && event.type === 'turn'));
});

test('wild requests show live catch odds by ball with the species and badge modifiers', async (t) => {
  const request = await connect(t);
  const player = [set('Pikachu', ['Nuzzle'], {level: 8})];
  const enemy = set('Wingull', ['Splash'], {level: 11});
  const wild = await start(request, player, enemy, {wild: true});
  const badge = await start(request, player, enemy, {wild: true, hasFirstBadge: true});
  const initial = (await wild.readRequest()).catchOdds;
  assert.deepEqual(Object.keys(initial), ['poke', 'great', 'ultra', 'master']);
  assert.ok(initial.poke < initial.great && initial.great < initial.ultra);
  assert.equal(initial.master, 1);
  assert.ok((await badge.readRequest()).catchOdds.poke > initial.poke);
  await wild.choice({type: 'move', move: 1});
  const {events} = await wild.read();
  const damage = events.find((event) => event.type === 'damage' && event.target.startsWith('p2'));
  assert.ok(damage && damage.hp > 0 && damage.hp < damage.maxhp);
  assert.ok(events.some((event) => event.type === 'status' && event.target.startsWith('p2') && event.status === 'par'));
  const odds = lastRequest(events).catchOdds;
  assert.ok(odds.poke > initial.poke);
  assert.equal(odds.poke, catchProbability({ball: 'poke', rate: 190, level: 11, hp: damage.hp,
    maxhp: damage.maxhp, status: 'par', difficulty: 410 / 4096}));
  assert.deepEqual((await wild.readRequest()).catchOdds, odds);
});

test('a caught Pokémon yields one terminal result and keeps original party HP', async (t) => {
  const request = await connect(t);
  const battle = await start(request, [
    set('Pikachu', ['Quick Attack'], {hp_frac: 0}),
    set('Pikachu', ['Quick Attack'], {hp_frac: 0.5}),
  ], passiveFoe, {wild: true});
  await battle.choice({type: 'move', move: 99});
  const beforeCatch = (await battle.read()).events;
  const error = beforeCatch.find((event) => event.type === 'error');
  assert.ok(error);
  assert.ok(beforeCatch.some((event) => event.seq > error.seq && event.type === 'request' && event.request.active));
  await battle.choice({type: 'catch', ball: 'master'});
  await battle.choice({type: 'catch', ball: 'master'});
  const {events, done} = await battle.read();
  assert.equal(done, true);
  assert.equal(events.filter((event) => event.type === 'caught').length, 1);
  const results = events.filter((event) => event.type === 'win');
  assert.equal(results.length, 1);
  assert.equal(results[0].party_hp[0], 0);
  assert.ok(results[0].party_hp[1] > 0.49 && results[0].party_hp[1] < 0.51);
});

test('a fully fainted party immediately loses with zero HP in every slot', async (t) => {
  const request = await connect(t);
  const battle = await start(request, [set('Pikachu', ['Growl'], {hp_frac: 0})]);
  const {events, done} = await battle.read();
  assert.equal(done, true);
  assert.equal(lastRequest(events), undefined);
  const result = events.find((event) => event.type === 'win');
  assert.equal(result.winner, 'Rival');
  assert.deepEqual(result.party_hp, [0]);
});

test('medicine respects original slots, uses one turn and only consumes on success', async t => {
  const request = await connect(t);
  const battle = await start(request, [
    set('Wooloo', ['Growl']), set('Arcanine', ['Growl'], {hp_frac: 0.25}),
  ], passiveFoe, {medicine: {potion: 1, super_potion: 1}});
  const use = (item, partyIndex) => battle.choice({type: 'medicine', item, partyIndex});
  const before = await battle.readRequest();
  await use('potion', 0);
  assert.deepEqual(await battle.readRequest(), before);
  await use('potion', 1);
  await use('potion', 1);
  await battle.choice({type: 'switch', index: 2});
  await use('super_potion', 1);
  const {events} = await battle.read();
  const items = events.filter(e => e.type === 'medicine');
  assert.deepEqual(items.map(e => [e.partyIndex, e.active, e.restored]), [[1, false, 20], [1, true, 60]]);
  assert.equal(events.filter(e => e.type === 'move' && e.side === 'p2').length, 3);
  assert.equal(events.filter(e => e.type === 'error').length, 2);
  assert.equal(parseInt(lastRequest(events).side.pokemon[0].condition), items[1].hp);
});

test('Revive restores a fainted bench slot and it can switch back into play', async t => {
  const request = await connect(t);
  const battle = await start(request, [
    set('Pikachu', ['Growl'], {level: 1}), set('Arcanine', ['Growl'], {level: 100}),
  ], set('Wooloo', ['Tackle'], {level: 15}), {medicine: {revive: 1}});
  await battle.choice({type: 'move', move: 1});
  await battle.choice({type: 'switch', index: 2});
  await battle.choice({type: 'medicine', item: 'revive', partyIndex: 0});
  const {events} = await battle.read();
  const item = events.find(e => e.type === 'medicine');
  assert.ok(item);
  assert.equal(item.hp, Math.floor(item.maxhp / 2));
  assert.equal(parseInt(lastRequest(events).side.pokemon[1].condition), item.hp);
  await battle.choice({type: 'switch', index: 2});
  assert.equal((await battle.read()).events.filter(e => e.type === 'switch' && e.side === 'p1').at(-1).species, 'Pikachu');
});
