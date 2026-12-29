// Pure Showdown-protocol -> JSON-event translation utilities.
// See docs/CONTRACT.md ("Event shapes") for the exact shapes produced here.
// No dependencies; every function is pure.

/**
 * Parse a pokemon reference such as "p1a: Nick" or "p1: Ash".
 * @returns {{side: string, slot: string|null, name: string}|null}
 */
export function parsePokemonRef(str) {
	if (typeof str !== 'string') return null;
	const m = /^(p\d+)([a-zA-Z])?:\s*(.+)$/.exec(str.trim());
	if (!m) return null;
	const name = m[3].trim();
	if (!name) return null;
	return { side: m[1], slot: m[2] ?? null, name };
}

/**
 * Parse "123/200" -> {hp: 123, maxhp: 200}.
 * A bare number (e.g. "0" in "0 fnt") yields maxhp 0 when hp is 0,
 * otherwise maxhp mirrors hp; extra tokens ("123/200 brn") are ignored.
 */
export function parseHP(str) {
	if (typeof str !== 'string' || !str.trim()) return { hp: 0, maxhp: 0 };
	const token = str.trim().split(/\s+/)[0];
	const parts = token.split('/');
	const hp = parseInt(parts[0], 10);
	if (Number.isNaN(hp)) return { hp: 0, maxhp: 0 };
	if (parts.length > 1) {
		const maxhp = parseInt(parts[1], 10);
		return { hp, maxhp: Number.isNaN(maxhp) ? 0 : maxhp };
	}
	return { hp, maxhp: hp === 0 ? 0 : hp };
}

/**
 * Parse "123/200 brn" -> {hp: 123, maxhp: 200, status: 'brn'}.
 * No status token -> status: null. "0 fnt" -> {hp: 0, maxhp: 0, status: 'fnt'}.
 */
export function parseCondition(str) {
	if (typeof str !== 'string' || !str.trim()) {
		return { hp: 0, maxhp: 0, status: null };
	}
	const tokens = str.trim().split(/\s+/);
	const { hp, maxhp } = parseHP(tokens[0]);
	const status = tokens.length > 1 ? tokens.slice(1).join(' ') : null;
	return { hp, maxhp, status: status || null };
}

/**
 * Parse "Species, L50, M" -> {species, level, gender}.
 * Level missing -> level: null. Gender missing -> gender: null.
 * Species keeps any forme suffix verbatim (e.g. "Venusaur-Mega").
 */
export function parseDetails(str) {
	if (typeof str !== 'string' || !str.trim()) {
		return { species: '', level: null, gender: null };
	}
	const parts = str.split(',').map(p => p.trim()).filter(p => p.length > 0);
	const species = parts[0] ?? '';
	let level = null;
	let gender = null;
	for (const part of parts.slice(1)) {
		const lm = /^L(\d+)$/i.exec(part);
		if (lm) {
			level = parseInt(lm[1], 10);
		} else if (part === 'M' || part === 'F') {
			gender = part;
		}
	}
	return { species, level, gender };
}

function pokemonName(ref) {
	if (typeof ref !== 'string' || !ref) return null;
	return parsePokemonRef(ref)?.name ?? ref;
}

function sideOf(ref) {
	if (typeof ref !== 'string' || !ref) return null;
	return parsePokemonRef(ref)?.side ?? ref;
}

// Find an arg like "[from] move: Will-O-Wisp" / "[of] p1a: Nick" and return
// the text after the prefix, or undefined when absent.
function extractPrefixed(args, prefix) {
	for (const arg of args) {
		if (typeof arg === 'string' && arg.startsWith(prefix)) {
			return arg.slice(prefix.length).trim();
		}
	}
	return undefined;
}

function withFrom(event, args) {
	const from = extractPrefixed(args, '[from]');
	if (from !== undefined) event.from = from;
	return event;
}

function intOr(value, fallback = 0) {
	const n = parseInt(value, 10);
	return Number.isNaN(n) ? fallback : n;
}

/**
 * Parse one Showdown protocol line into a JSON event (server adds `seq`).
 * Returns null only for empty/whitespace lines; anything unrecognised
 * falls back to {type: 'raw', tag, parts, line} so no line is dropped.
 */
export function parseLine(line) {
	if (typeof line !== 'string') return null;
	const trimmed = line.trim();
	if (!trimmed) return null;

	const fields = trimmed.split('|');
	// A leading "|" yields an initial empty field; drop it.
	if (fields[0] === '') fields.shift();
	const tag = fields[0] ?? '';
	const args = fields.slice(1);
	const [a0, a1, a2] = args;

	switch (tag) {
		case 'turn':
			return { type: 'turn', turn: intOr(a0) };

		case 'move': {
			const ev = {
				type: 'move',
				side: sideOf(a0),
				pokemon: pokemonName(a0),
				move: a1 ?? null,
				target: a2 && !a2.startsWith('[') ? a2 : null,
			};
			return withFrom(ev, args.slice(3).concat(a2 && a2.startsWith('[') ? [a2] : []));
		}

		// Real Showdown lines are |-damage| / |-heal| (dash prefix); the
		// undashed spellings are accepted too for robustness.
		case 'damage':
		case 'heal':
		case '-damage':
		case '-heal': {
			const { hp, maxhp, status } = parseCondition(a1 ?? '');
			const ev = {
				type: tag.replace(/^-/, ''),
				target: a0 ?? null,
				pokemon: pokemonName(a0),
				hp,
				maxhp,
				fainted: hp === 0 || status === 'fnt',
			};
			return withFrom(ev, args.slice(2));
		}

		case '-status':
		case '-curestatus': {
			const ev = {
				type: tag.slice(1),
				target: a0 ?? null,
				pokemon: pokemonName(a0),
				status: a1 ?? null,
			};
			return withFrom(ev, args.slice(2));
		}

		case '-boost':
		case '-unboost': {
			const raw = intOr(a2);
			return {
				type: tag.slice(1),
				target: a0 ?? null,
				pokemon: pokemonName(a0),
				stat: a1 ?? null,
				change: tag === '-unboost' ? -Math.abs(raw) : raw,
			};
		}

		case '-setboost':
			return {
				type: 'setboost',
				target: a0 ?? null,
				pokemon: pokemonName(a0),
				stat: a1 ?? null,
				value: intOr(a2),
			};

		case '-clearboost':
			return { type: 'clearboost', target: a0 ?? null, pokemon: pokemonName(a0) };

		case '-clearallboost':
			return { type: 'clearallboost' };

		case '-weather':
			return {
				type: 'weather',
				weather: a0 ?? null,
				upkeep: args.slice(1).includes('[upkeep]'),
			};

		case '-fieldstart':
		case '-fieldend':
			return { type: tag.slice(1), effect: a0 ?? null };

		case '-sidestart':
		case '-sideend':
			return { type: tag.slice(1), side: sideOf(a0), effect: a1 ?? null };

		case '-start':
		case '-end': {
			// Dynamax activation is |-start|pXa: Nick|Dynamax| in this
			// Showdown version (no separate -dynamax line on switch-in).
			if (a1 === 'Dynamax') {
				return {
					type: tag === '-start' ? 'dynamax' : 'dynamaxend',
					target: a0 ?? null,
					pokemon: pokemonName(a0),
				};
			}
			const ev = {
				type: tag.slice(1),
				target: a0 ?? null,
				pokemon: pokemonName(a0),
				effect: a1 ?? null,
			};
			return withFrom(ev, args.slice(2));
		}

		case '-item':
		case '-enditem': {
			const ev = {
				type: tag.slice(1),
				target: a0 ?? null,
				pokemon: pokemonName(a0),
				item: a1 ?? '',
			};
			return withFrom(ev, args.slice(2));
		}

		case '-ability': {
			const ev = {
				type: 'ability',
				target: a0 ?? null,
				pokemon: pokemonName(a0),
				ability: a1 ?? null,
			};
			return withFrom(ev, args.slice(2));
		}

		case '-formechange':
			return {
				type: 'formechange',
				target: a0 ?? null,
				pokemon: pokemonName(a0),
				forme: a1 ?? null,
			};

		case '-mega':
			return {
				type: 'mega',
				target: a0 ?? null,
				pokemon: pokemonName(a0),
				details: a1 ?? null,
			};

		case '-dynamax':
			return { type: 'dynamax', target: a0 ?? null, pokemon: pokemonName(a0) };

		case 'switch':
		case 'drag': {
			const details = a1 ?? '';
			const { species, level } = parseDetails(details);
			const { hp, maxhp, status } = parseCondition(a2 ?? '');
			return {
				type: tag,
				side: sideOf(a0),
				pokemon: pokemonName(a0),
				species,
				level,
				hp,
				maxhp,
				status,
				details,
			};
		}

		case 'faint':
			return { type: 'faint', target: a0 ?? null, pokemon: pokemonName(a0) };

		case 'win':
			return { type: 'win', winner: a0 ?? null };

		case 'tie':
			return { type: 'tie' };

		case 'cant':
			return {
				type: 'cant',
				target: a0 ?? null,
				pokemon: pokemonName(a0),
				reason: a1 ?? null,
			};

		case '-fail':
			return { type: 'fail', target: a0 ?? null, pokemon: pokemonName(a0) };

		case '-miss':
			return {
				type: 'miss',
				pokemon: pokemonName(a0),
				target: a1 && !a1.startsWith('[') ? a1 : null,
			};

		case '-resisted':
		case '-supereffective':
		case '-immune':
		case '-crit':
			return {
				type: tag.slice(1),
				target: a0 ?? null,
				pokemon: pokemonName(a0),
			};

		case 'poke': {
			const { species, level } = parseDetails(a1 ?? '');
			return { type: 'poke', side: a0 ?? null, species, level };
		}

		case 'teampreview':
			return { type: 'teampreview' };

		case 'detailschange':
		case 'replace': {
			const details = a1 ?? '';
			return {
				type: tag,
				target: a0 ?? null,
				pokemon: pokemonName(a0),
				details,
				species: parseDetails(details).species,
			};
		}

		case '-activate': {
			const ev = {
				type: 'activate',
				target: a0 ?? null,
				pokemon: pokemonName(a0),
				effect: a1 ?? null,
			};
			const of = extractPrefixed(args.slice(2), '[of]');
			if (of !== undefined) ev.of = of;
			return ev;
		}

		case '-prepare': {
			const ev = {
				type: 'prepare',
				pokemon: pokemonName(a0),
				move: a1 ?? null,
			};
			if (a2 && !a2.startsWith('[')) ev.target = a2;
			return ev;
		}

		case '-clearstatus':
			return { type: 'clearstatus', target: a0 ?? null, pokemon: pokemonName(a0) };

		default:
			return { type: 'raw', tag, parts: args, line: trimmed };
	}
}
