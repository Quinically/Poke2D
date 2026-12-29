import fs from 'fs/promises';
import { writeFile } from 'fs/promises';
import path from 'path';

const speciesSlugs = [
  'grookey', 'thwackey', 'rillaboom', 'scorbunny', 'raboot', 'cinderace',
  'sobble', 'drizzile', 'inteleon', 'rookidee', 'corvisquire', 'corviknight',
  'obstagoon', 'wooloo', 'dubwool', 'yamper', 'boltund', 'chewtle',
  'drednaw', 'pelipper', 'wingull', 'mareanie', 'toxapex',
  'arcanine', 'venusaur', 'ferrothorn', 'garchomp'
];

const BASE_URL = 'https://pokeapi.co/api/v2/pokemon/';
const SPRIBASE_DIR = 'assets/sprites';
const CRIES_DIR = 'assets/cries';
const CACHE_DIR = 'data/cache';

async function ensureDir(dir) {
  try {
    await fs.mkdir(dir, { recursive: true });
  } catch (err) {
    if (err.code !== 'EEXIST') throw err;
  }
}

async function fetchWithRetry(url, retries = 3) {
  for (let i = 0; i < retries; i++) {
    try {
      const response = await fetch(url);
      if (response.ok) return response.json();
    } catch (err) {
      if (i === retries - 1) throw err;
      await new Promise(resolve => setTimeout(resolve, 1000 * (i + 1)));
    }
  }
  throw new Error(`Failed to fetch ${url} after ${retries} retries`);
}

async function downloadFile(url, dest, force = false) {
  if (!force && await fileExists(dest)) return;
  
  const response = await fetch(url);
  if (!response.ok) throw new Error(`Failed to download ${url}`);
  
  await ensureDir(path.dirname(dest));
  const buffer = await response.arrayBuffer();
  await writeFile(dest, Buffer.from(buffer));
}

async function fileExists(path) {
  try {
    await fs.access(path);
    return true;
  } catch {
    return false;
  }
}

async function processSpecies(slug, force) {
  const pokemon = await fetchWithRetry(`${BASE_URL}${slug}/`);
  
  const rosterEntry = {
    slug,
    name: pokemon.name,
    id: pokemon.id,
    types: pokemon.types.map(t => t.type.name),
    stats: pokemon.stats.reduce((acc, s) => {
      acc[s.stat.name] = s.base_stat;
      return acc;
    }, {}),
    height: pokemon.height,
    weight: pokemon.weight,
    files: {}
  };

  const sprites = pokemon.sprites;
  const spriteUrls = [
    ['front', sprites.front_default || sprites.other['official-artwork'].front_default],
    ['back', sprites.back_default || sprites.other['official-artwork'].back_default],
    ['frontShiny', sprites.front_shiny || sprites.other['official-artwork'].front_shiny],
    ['backShiny', sprites.back_shiny || sprites.other['official-artwork'].back_shiny]
  ];

  for (const [type, url] of spriteUrls) {
    if (url) {
      const dest = path.join(SPRIBASE_DIR, `${type}/${slug}.png`);
      rosterEntry.files[type] = dest;
      await downloadFile(url, dest, force);
    }
  }

  if (pokemon.cries.latest) {
    const dest = path.join(CRIES_DIR, `${slug}.ogg`);
    rosterEntry.files.cry = dest;
    await downloadFile(pokemon.cries.latest, dest, force);
  }

  console.log(`Processed ${pokemon.name}`);
  return rosterEntry;
}

async function main() {
  const force = process.argv.includes('--force');
  
  await ensureDir(SPRIBASE_DIR);
  await ensureDir(CRIES_DIR);
  await ensureDir(CACHE_DIR);

  const roster = [];
  let successes = 0;
  let filesDownloaded = 0;

  for (const slug of speciesSlugs) {
    try {
      const entry = await processSpecies(slug, force);
      roster.push(entry);
      successes++;
      filesDownloaded += Object.values(entry.files).filter(f => f).length;
    } catch (err) {
      console.error(`Failed to process ${slug}:`, err.message);
    }
  }

  const rosterPath = path.join(CACHE_DIR, 'roster.json');
  await writeFile(rosterPath, JSON.stringify(roster, null, 2));

  console.log(`
Summary:`);
  console.log(`- Roster entries written: ${roster.length}`);
  console.log(`- Files downloaded: ${filesDownloaded}`);
  console.log(`- Failures: ${speciesSlugs.length - successes}`);
}

main().catch(err => {
  console.error('Fatal error:', err);
  process.exit(1);
});
