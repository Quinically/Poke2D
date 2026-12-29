import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
	parseLine,
	parsePokemonRef,
	parseHP,
	parseCondition,
	parseDetails,
} from './protocol.mjs';

// ---- helpers: parsePokemonRef ----

test('parsePokemonRef parses side, slot and name', () => {
	assert.deepEqual(parsePokemonRef('p1a: Nick'), { side: 'p1', slot: 'a', name: 'Nick' });
	assert.deepEqual(parsePokemonRef('p2b: Foe Mon'), { side: 'p2', slot: 'b', name: 'Foe Mon' });
});

test('parsePokemonRef parses a side-only ref with null slot', () => {
	assert.deepEqual(parsePokemonRef('p1: Ash'), { side: 'p1', slot: null, name: 'Ash' });
});

test('parsePokemonRef returns null for non-refs', () => {
	assert.equal(parsePokemonRef('Nick'), null);
	assert.equal(parsePokemonRef(''), null);
	assert.equal(parsePokemonRef(null), null);
});

// ---- helpers: parseHP / parseCondition ----

test('parseHP parses "123/200"', () => {
	assert.deepEqual(parseHP('123/200'), { hp: 123, maxhp: 200 });
});

test('parseHP handles "0 fnt"', () => {
	assert.deepEqual(parseHP('0 fnt'), { hp: 0, maxhp: 0 });
});

test('parseCondition parses status as third field ("123/200 brn")', () => {
	assert.deepEqual(parseCondition('123/200 brn'), { hp: 123, maxhp: 200, status: 'brn' });
});

test('parseCondition without status gives status null', () => {
	assert.deepEqual(parseCondition('200/200'), { hp: 200, maxhp: 200, status: null });
});

test('parseCondition handles "0 fnt"', () => {
	assert.deepEqual(parseCondition('0 fnt'), { hp: 0, maxhp: 0, status: 'fnt' });
});

// ---- helpers: parseDetails ----

test('parseDetails parses species, level and gender', () => {
	assert.deepEqual(parseDetails('Species, L50, M'), { species: 'Species', level: 50, gender: 'M' });
	assert.deepEqual(parseDetails('Species, L50, F'), { species: 'Species', level: 50, gender: 'F' });
});

test('parseDetails with level missing gives level null', () => {
	assert.deepEqual(parseDetails('Species, M'), { species: 'Species', level: null, gender: 'M' });
	assert.deepEqual(parseDetails('Species'), { species: 'Species', level: null, gender: null });
});

test('parseDetails keeps species with forme suffix intact', () => {
	assert.deepEqual(parseDetails('Venusaur-Mega, L50, F'), {
		species: 'Venusaur-Mega',
		level: 50,
		gender: 'F',
	});
	assert.deepEqual(parseDetails('Giratina-Origin, L100'), {
		species: 'Giratina-Origin',
		level: 100,
		gender: null,
	});
});

// ---- parseLine: basics ----

test('empty / whitespace line -> null', () => {
	assert.equal(parseLine(''), null);
	assert.equal(parseLine('   '), null);
	assert.equal(parseLine('\n'), null);
});

test('turn', () => {
	assert.deepEqual(parseLine('|turn|3'), { type: 'turn', turn: 3 });
});

test('move with target and [from]', () => {
	assert.deepEqual(parseLine('|move|p1a: Nick|Surf|p2a: Foe|[from] move: Something'), {
		type: 'move',
		side: 'p1',
		pokemon: 'Nick',
		move: 'Surf',
		target: 'p2a: Foe',
		from: 'move: Something',
	});
});

test('move without target -> target null', () => {
	assert.deepEqual(parseLine('|move|p1a: Nick|Surf'), {
		type: 'move',
		side: 'p1',
		pokemon: 'Nick',
		move: 'Surf',
		target: null,
	});
	assert.deepEqual(parseLine('|move|p1a: Nick|Surf|'), {
		type: 'move',
		side: 'p1',
		pokemon: 'Nick',
		move: 'Surf',
		target: null,
	});
});

// ---- damage / heal ----

test('damage with [from] suffix', () => {
	assert.deepEqual(parseLine('|damage|p2a: Foe|123/200|[from] item: Leftovers'), {
		type: 'damage',
		target: 'p2a: Foe',
		pokemon: 'Foe',
		hp: 123,
		maxhp: 200,
		fainted: false,
		from: 'item: Leftovers',
	});
});

test('damage "0 fnt" -> hp 0, fainted true', () => {
	assert.deepEqual(parseLine('|damage|p2a: Foe|0 fnt'), {
		type: 'damage',
		target: 'p2a: Foe',
		pokemon: 'Foe',
		hp: 0,
		maxhp: 0,
		fainted: true,
	});
});

test('heal', () => {
	assert.deepEqual(parseLine('|heal|p1a: Nick|150/200|[from] item: Leftovers'), {
		type: 'heal',
		target: 'p1a: Nick',
		pokemon: 'Nick',
		hp: 150,
		maxhp: 200,
		fainted: false,
		from: 'item: Leftovers',
	});
});

// ---- status / boosts ----

test('-status with [from], and -curestatus', () => {
	assert.deepEqual(parseLine('|-status|p1a: Nick|brn|[from] move: Will-O-Wisp'), {
		type: 'status',
		target: 'p1a: Nick',
		pokemon: 'Nick',
		status: 'brn',
		from: 'move: Will-O-Wisp',
	});
	assert.deepEqual(parseLine('|-curestatus|p1a: Nick|brn'), {
		type: 'curestatus',
		target: 'p1a: Nick',
		pokemon: 'Nick',
		status: 'brn',
	});
});

test('-boost and -unboost (change negative)', () => {
	assert.deepEqual(parseLine('|-boost|p1a: Nick|spe|1'), {
		type: 'boost',
		target: 'p1a: Nick',
		pokemon: 'Nick',
		stat: 'spe',
		change: 1,
	});
	assert.deepEqual(parseLine('|-unboost|p1a: Nick|spe|2'), {
		type: 'unboost',
		target: 'p1a: Nick',
		pokemon: 'Nick',
		stat: 'spe',
		change: -2,
	});
});

test('-setboost, -clearboost, -clearallboost', () => {
	assert.deepEqual(parseLine('|-setboost|p1a: Nick|atk|2'), {
		type: 'setboost',
		target: 'p1a: Nick',
		pokemon: 'Nick',
		stat: 'atk',
		value: 2,
	});
	assert.deepEqual(parseLine('|-clearboost|p1a: Nick'), {
		type: 'clearboost',
		target: 'p1a: Nick',
		pokemon: 'Nick',
	});
	assert.deepEqual(parseLine('|-clearallboost'), { type: 'clearallboost' });
});

// ---- weather / field / side ----

test('-weather with [upkeep], and without', () => {
	assert.deepEqual(parseLine('|-weather|RainDance|[upkeep]'), {
		type: 'weather',
		weather: 'RainDance',
		upkeep: true,
	});
	assert.deepEqual(parseLine('|-weather|RainDance'), {
		type: 'weather',
		weather: 'RainDance',
		upkeep: false,
	});
});

test('-weather none -> upkeep false', () => {
	assert.deepEqual(parseLine('|-weather|none'), {
		type: 'weather',
		weather: 'none',
		upkeep: false,
	});
});

test('-fieldstart / -fieldend', () => {
	assert.deepEqual(parseLine('|-fieldstart|move: Trick Room'), {
		type: 'fieldstart',
		effect: 'move: Trick Room',
	});
	assert.deepEqual(parseLine('|-fieldend|move: Trick Room'), {
		type: 'fieldend',
		effect: 'move: Trick Room',
	});
});

test('-sidestart / -sideend', () => {
	assert.deepEqual(parseLine('|-sidestart|p1: Ash|move: Stealth Rock'), {
		type: 'sidestart',
		side: 'p1',
		effect: 'move: Stealth Rock',
	});
	assert.deepEqual(parseLine('|-sideend|p2: Foe|move: Stealth Rock'), {
		type: 'sideend',
		side: 'p2',
		effect: 'move: Stealth Rock',
	});
});

// ---- volatile / item / ability ----

test('-start / -end with [from]', () => {
	assert.deepEqual(parseLine('|-start|p1a: Nick|Substitute|[from] move: Substitute'), {
		type: 'start',
		target: 'p1a: Nick',
		pokemon: 'Nick',
		effect: 'Substitute',
		from: 'move: Substitute',
	});
	assert.deepEqual(parseLine('|-end|p1a: Nick|Substitute'), {
		type: 'end',
		target: 'p1a: Nick',
		pokemon: 'Nick',
		effect: 'Substitute',
	});
});

test('-item and -enditem (item may be empty on consume)', () => {
	assert.deepEqual(parseLine('|-item|p1a: Nick|Leftovers'), {
		type: 'item',
		target: 'p1a: Nick',
		pokemon: 'Nick',
		item: 'Leftovers',
	});
	assert.deepEqual(parseLine('|-enditem|p1a: Nick|'), {
		type: 'enditem',
		target: 'p1a: Nick',
		pokemon: 'Nick',
		item: '',
	});
});

test('-ability with [from]', () => {
	assert.deepEqual(parseLine('|-ability|p1a: Nick|Blaze|[from] move: Something'), {
		type: 'ability',
		target: 'p1a: Nick',
		pokemon: 'Nick',
		ability: 'Blaze',
		from: 'move: Something',
	});
});

// ---- formechange / mega / dynamax ----

test('-formechange, -mega, -dynamax', () => {
	assert.deepEqual(parseLine('|-formechange|p1a: Nick|Species-Dynamax'), {
		type: 'formechange',
		target: 'p1a: Nick',
		pokemon: 'Nick',
		forme: 'Species-Dynamax',
	});
	assert.deepEqual(parseLine('|-mega|p1a: Nick|Venusaur-Mega, L50, F'), {
		type: 'mega',
		target: 'p1a: Nick',
		pokemon: 'Nick',
		details: 'Venusaur-Mega, L50, F',
	});
	assert.deepEqual(parseLine('|-dynamax|p1a: Nick'), {
		type: 'dynamax',
		target: 'p1a: Nick',
		pokemon: 'Nick',
	});
});

// ---- switch / drag / faint ----

test('switch basic', () => {
	assert.deepEqual(parseLine('|switch|p1a: Nick|Species, L50|123/200'), {
		type: 'switch',
		side: 'p1',
		pokemon: 'Nick',
		species: 'Species',
		level: 50,
		hp: 123,
		maxhp: 200,
		status: null,
		details: 'Species, L50',
	});
});

test('switch condition with status ("123/200 brn" as condition)', () => {
	assert.deepEqual(parseLine('|switch|p1a: Nick|Species, L50, M|123/200 brn'), {
		type: 'switch',
		side: 'p1',
		pokemon: 'Nick',
		species: 'Species',
		level: 50,
		hp: 123,
		maxhp: 200,
		status: 'brn',
		details: 'Species, L50, M',
	});
});

test('switch with level missing -> level null; drag mirrors switch', () => {
	assert.deepEqual(parseLine('|switch|p1a: Nick|Species|100/100'), {
		type: 'switch',
		side: 'p1',
		pokemon: 'Nick',
		species: 'Species',
		level: null,
		hp: 100,
		maxhp: 100,
		status: null,
		details: 'Species',
	});
	assert.deepEqual(parseLine('|drag|p2a: Foe|Other, L50|200/200'), {
		type: 'drag',
		side: 'p2',
		pokemon: 'Foe',
		species: 'Other',
		level: 50,
		hp: 200,
		maxhp: 200,
		status: null,
		details: 'Other, L50',
	});
});

test('switch species with forme suffix', () => {
	const ev = parseLine('|switch|p1a: Nick|Venusaur-Mega, L50|200/200');
	assert.equal(ev.species, 'Venusaur-Mega');
	assert.equal(ev.level, 50);
});

test('faint', () => {
	assert.deepEqual(parseLine('|faint|p2a: Foe'), {
		type: 'faint',
		target: 'p2a: Foe',
		pokemon: 'Foe',
	});
});

// ---- win / tie / cant / fail / miss ----

test('win and tie', () => {
	assert.deepEqual(parseLine('|win|Ash'), { type: 'win', winner: 'Ash' });
	assert.deepEqual(parseLine('|tie'), { type: 'tie' });
});

test('cant', () => {
	assert.deepEqual(parseLine('|cant|p1a: Nick|par'), {
		type: 'cant',
		target: 'p1a: Nick',
		pokemon: 'Nick',
		reason: 'par',
	});
});

test('-fail and -miss', () => {
	assert.deepEqual(parseLine('|-fail|p1a: Nick'), {
		type: 'fail',
		target: 'p1a: Nick',
		pokemon: 'Nick',
	});
	assert.deepEqual(parseLine('|-miss|p1a: Nick|p2a: Foe'), {
		type: 'miss',
		pokemon: 'Nick',
		target: 'p2a: Foe',
	});
});

// ---- effectiveness / crit ----

test('-resisted, -supereffective, -immune, -crit', () => {
	assert.deepEqual(parseLine('|-resisted|p2a: Foe'), {
		type: 'resisted',
		target: 'p2a: Foe',
		pokemon: 'Foe',
	});
	assert.deepEqual(parseLine('|-supereffective|p2a: Foe'), {
		type: 'supereffective',
		target: 'p2a: Foe',
		pokemon: 'Foe',
	});
	assert.deepEqual(parseLine('|-immune|p2a: Foe'), {
		type: 'immune',
		target: 'p2a: Foe',
		pokemon: 'Foe',
	});
	assert.deepEqual(parseLine('|-crit|p2a: Foe'), {
		type: 'crit',
		target: 'p2a: Foe',
		pokemon: 'Foe',
	});
});

// ---- poke / teampreview / detailschange / replace ----

test('poke', () => {
	assert.deepEqual(parseLine('|poke|p1|Species, L50'), {
		type: 'poke',
		side: 'p1',
		species: 'Species',
		level: 50,
	});
});

test('poke with level missing -> level null', () => {
	assert.deepEqual(parseLine('|poke|p2|Species'), {
		type: 'poke',
		side: 'p2',
		species: 'Species',
		level: null,
	});
});

test('teampreview', () => {
	assert.deepEqual(parseLine('|teampreview'), { type: 'teampreview' });
});

test('detailschange and replace (incl. forme species)', () => {
	assert.deepEqual(parseLine('|detailschange|p1a: Nick|NewSpecies, L50'), {
		type: 'detailschange',
		target: 'p1a: Nick',
		pokemon: 'Nick',
		details: 'NewSpecies, L50',
		species: 'NewSpecies',
	});
	assert.deepEqual(parseLine('|replace|p1a: Nick|Charizard-Mega-X, L50, M'), {
		type: 'replace',
		target: 'p1a: Nick',
		pokemon: 'Nick',
		details: 'Charizard-Mega-X, L50, M',
		species: 'Charizard-Mega-X',
	});
});

// ---- activate / prepare / clearstatus ----

test('-activate with [of]', () => {
	assert.deepEqual(parseLine('|-activate|p1a: Nick|move: Protect|[of] p1a: Nick'), {
		type: 'activate',
		target: 'p1a: Nick',
		pokemon: 'Nick',
		effect: 'move: Protect',
		of: 'p1a: Nick',
	});
});

test('-prepare with and without target', () => {
	assert.deepEqual(parseLine('|-prepare|p1a: Nick|Solar Beam|p2a: Foe'), {
		type: 'prepare',
		pokemon: 'Nick',
		move: 'Solar Beam',
		target: 'p2a: Foe',
	});
	assert.deepEqual(parseLine('|-prepare|p1a: Nick|Solar Beam'), {
		type: 'prepare',
		pokemon: 'Nick',
		move: 'Solar Beam',
	});
});

test('-clearstatus', () => {
	assert.deepEqual(parseLine('|-clearstatus|p1a: Nick'), {
		type: 'clearstatus',
		target: 'p1a: Nick',
		pokemon: 'Nick',
	});
});

// ---- raw fallback ----

test('unknown line falls back to raw (never dropped)', () => {
	assert.deepEqual(parseLine('|player|p1|Ash'), {
		type: 'raw',
		tag: 'player',
		parts: ['p1', 'Ash'],
		line: '|player|p1|Ash',
	});
	assert.deepEqual(parseLine('|-somefutureevent|p1a: Nick|foo'), {
		type: 'raw',
		tag: '-somefutureevent',
		parts: ['p1a: Nick', 'foo'],
		line: '|-somefutureevent|p1a: Nick|foo',
	});
});

test('real Showdown |-damage| / |-heal| lines (dash prefix)', () => {
	assert.deepEqual(parseLine('|-damage|p2a: Ferrothorn|0 fnt'), {
		type: 'damage',
		target: 'p2a: Ferrothorn',
		pokemon: 'Ferrothorn',
		hp: 0,
		maxhp: 0,
		fainted: true,
	});
	assert.deepEqual(parseLine('|-heal|p1a: Arcanine|330/330|[silent]'), {
		type: 'heal',
		target: 'p1a: Arcanine',
		pokemon: 'Arcanine',
		hp: 330,
		maxhp: 330,
		fainted: false,
	});
});

test('Dynamax activation is |-start|...|Dynamax|', () => {
	assert.deepEqual(parseLine('|-start|p1a: Arcanine|Dynamax|'), {
		type: 'dynamax',
		target: 'p1a: Arcanine',
		pokemon: 'Arcanine',
	});
	assert.deepEqual(parseLine('|-end|p1a: Arcanine|Dynamax|'), {
		type: 'dynamaxend',
		target: 'p1a: Arcanine',
		pokemon: 'Arcanine',
	});
	// Non-Dynamax persistent effects keep the generic start/end shape.
	assert.equal(parseLine('|-start|p1a: Nick|Substitute')?.type, 'start');
});
