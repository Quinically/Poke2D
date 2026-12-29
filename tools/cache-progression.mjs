import { readFile, writeFile } from 'node:fs/promises';
import showdown from 'pokemon-showdown';

const swordShield = showdown.Dex.mod('gen8');
const brilliantDiamondShiningPearl = showdown.Dex.mod('gen8bdsp');

function getSpeciesProgression(name) {
  const dex = swordShield.species.get(name).isNonstandard
    ? brilliantDiamondShiningPearl
    : swordShield;
  const species = dex.species.get(name);
  if (!species.exists || species.isNonstandard || species.name !== name) {
    throw new Error(`No Gen 8 progression data for ${name}`);
  }

  // Each stage has its own learning levels. Pre-evolution moves stay on their
  // original stages so they can be learned at the correct level before evolving.
  const { learnset } = dex.species.getLearnsetData(species.id);
  const moves = [];
  for (const [id, sources] of Object.entries(learnset ?? {})) {
    const move = dex.moves.get(id);
    if (!move.exists || move.isNonstandard) continue;
    for (const source of sources) {
      const level = source.match(/^8L(\d+)$/);
      if (level) moves.push([Number(level[1]), move.name]);
    }
  }
  if (!moves.length) throw new Error(`No Gen 8 level-up moves for ${name}`);
  moves.sort(([levelA, moveA], [levelB, moveB]) => levelA - levelB || moveA.localeCompare(moveB, 'en'));

  return {
    hp: species.baseStats.hp,
    types: species.types,
    abilities: Object.values(species.abilities),
    ability_slots: species.abilities,
    ...(species.prevo ? { prevo: species.prevo } : {}),
    moves,
  };
}

const gameState = await readFile(new URL('../state/game_state.gd', import.meta.url), 'utf8');
const speciesData = gameState.match(/^const SPECIES_DATA\s*:=\s*\{\r?\n([\s\S]*?)^\}/m);
if (!speciesData) throw new Error('Could not find SPECIES_DATA in game_state.gd');
const names = Array.from(speciesData[1].matchAll(/^\s*"([^"]+)":\s*\{/gm), ([, name]) => name);
if (names.length === 0) throw new Error('SPECIES_DATA has no species');

const entries = names.map(name => [name, getSpeciesProgression(name)]);
for (const [name, { prevo }] of entries) {
  if (prevo && !names.includes(prevo)) throw new Error(`Missing ${prevo} in SPECIES_DATA for ${name}`);
}

const rows = entries.map(([name, record]) => `  ${JSON.stringify(name)}: ${JSON.stringify(record)}`);
await writeFile(new URL('../data/cache/progression.json', import.meta.url), `{\n${rows.join(',\n')}\n}\n`);
