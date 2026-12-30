// End-to-end battle test against a running sidecar (npm run sidecar).
// Plays a full Gen 8 battle through the HTTP API only and asserts that the
// engine-driven mechanics actually arrive as events: burn status, Dynamax,
// Drizzle weather on switch-in, damage, and a win/tie terminator.

const BASE = process.env.POKE_SIDECAR_URL ?? 'http://127.0.0.1:8765';

const playerTeam = [
  {
    name: 'Arcanine',
    species: 'Arcanine',
    ability: 'Intimidate',
    moves: ['Will-O-Wisp', 'Flare Blitz', 'Extreme Speed', 'Flamethrower'],
    nature: 'Adamant',
    evs: {atk: 252, spe: 252, hp: 4},
    level: 50,
  },
  {
    name: 'Pelipper',
    species: 'Pelipper',
    ability: 'Drizzle',
    moves: ['Surf', 'Hurricane', 'Roost', 'U-turn'],
    nature: 'Modest',
    evs: {spa: 252, hp: 252},
    level: 50,
  },
  {
    name: 'Venusaur',
    species: 'Venusaur',
    ability: 'Overgrow',
    moves: ['Giga Drain', 'Sludge Bomb', 'Sleep Powder', 'Synthesis'],
    nature: 'Modest',
    evs: {spa: 252, spe: 252, hp: 4},
    level: 50,
  },
];

const enemyTeam = [
  {
    // Slow lead so Will-O-Wisp gets fair attempts to land the burn.
    name: 'Ferrothorn',
    species: 'Ferrothorn',
    ability: 'Iron Barbs',
    moves: ['Power Whip', 'Gyro Ball', 'Stealth Rock', 'Leech Seed'],
    nature: 'Relaxed',
    evs: {hp: 252, def: 252, spd: 4},
    level: 50,
  },
  {
    name: 'Garchomp',
    species: 'Garchomp',
    ability: 'Rough Skin',
    moves: ['Earthquake', 'Dragon Claw', 'Swords Dance', 'Stealth Rock'],
    nature: 'Jolly',
    evs: {atk: 252, spe: 252, hp: 4},
    level: 50,
  },
  {
    name: 'Toxapex',
    species: 'Toxapex',
    ability: 'Merciless',
    moves: ['Scald', 'Toxic', 'Poison Jab', 'Baneful Bunker'],
    nature: 'Bold',
    evs: {hp: 252, def: 252, spe: 4},
    level: 50,
  },
];

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function main() {
  const health = await (await fetch(`${BASE}/health`)).json();
  if (!health.ok) throw new Error('sidecar unhealthy');
  console.log(`sidecar ok: format=${health.format}`);

  const created = await (
    await fetch(`${BASE}/battles`, {
      method: 'POST',
      headers: {'content-type': 'application/json'},
      body: JSON.stringify({
        player: {name: 'Ash', team: playerTeam},
        enemy: {name: 'Rival', team: enemyTeam},
        allowDynamax: true,
        seed: [42, 7, 99, 2024],
      }),
    })
  ).json();
  const battleId = created.battleId;
  if (!battleId) throw new Error(`no battleId: ${JSON.stringify(created)}`);
  console.log(`battle created: ${battleId}`);

  const events = [];
  let since = -1;
  let answeredRequestSeq = -1;
  let done = false;
  let dynamaxUsed = false;
  let burnAttempts = 0;
  let moveChoices = 0;
  const deadline = Date.now() + 120_000;

  const choose = async (choice) => {
    const res = await fetch(`${BASE}/battles/${battleId}/choice`, {
      method: 'POST',
      headers: {'content-type': 'application/json'},
      body: JSON.stringify({choice}),
    });
    if (!res.ok) throw new Error(`choice failed: ${res.status} ${await res.text()}`);
  };

  while (!done && Date.now() < deadline) {
    const data = await (
      await fetch(`${BASE}/battles/${battleId}/events?since=${since}`)
    ).json();
    for (const ev of data.events) {
      events.push(ev);
      since = ev.seq;
      if (ev.type === 'win' || ev.type === 'tie') done = true;

      if (ev.type === 'request' && ev.seq > answeredRequestSeq) {
        answeredRequestSeq = ev.seq;
        const req = ev.request;
        const party = req.side?.pokemon ?? [];

        if (req.teamPreview) {
          await choose({type: 'team', order: party.map((_, i) => i + 1)});
        } else if (req.forceSwitch?.some(Boolean)) {
          // Prefer Pelipper so Drizzle fires; else first healthy bench mon.
          let pick = party.findIndex(
            (p, i) => p.details.startsWith('Pelipper') && !p.condition.endsWith(' fnt'),
          );
          if (pick < 0) {
            pick = party.findIndex((p) => !p.condition.endsWith(' fnt') && !p.active);
          }
          if (pick < 0) pick = party.findIndex((p) => !p.condition.endsWith(' fnt'));
          await choose({type: 'switch', index: pick + 1});
        } else if (req.active) {
          const activeDetails = party.find((p) => p.active)?.details ?? '';
          const foeBurned = events.some(
            (e) => e.type === 'status' && e.status === 'brn' && String(e.target).startsWith('p2'),
          );
          moveChoices++;
          if (activeDetails.startsWith('Arcanine') && !foeBurned && burnAttempts < 3) {
            burnAttempts++;
            await choose({type: 'move', move: 1}); // Will-O-Wisp
          } else if (activeDetails.startsWith('Arcanine') && !dynamaxUsed) {
            dynamaxUsed = true;
            await choose({type: 'move', move: 2, dynamax: true}); // Flare Blitz + Dynamax
          } else if (activeDetails.startsWith('Arcanine')) {
            await choose({type: 'move', move: 4}); // Flamethrower (accurate)
          } else if (activeDetails.startsWith('Pelipper')) {
            await choose({type: 'move', move: 1}); // Surf (rain-boosted)
          } else if (activeDetails.startsWith('Venusaur')) {
            await choose({type: 'move', move: 2}); // Sludge Bomb
          } else {
            await choose({type: 'move', move: 1});
          }
        }
      }
    }
    if (data.done) done = true;
    await sleep(60);
  }

  if (!done) throw new Error('battle did not finish within deadline');

  const count = (pred) => events.filter(pred).length;
  const checks = [
    ['win/tie terminator received', count((e) => e.type === 'win' || e.type === 'tie') === 1],
    ['damage events flowed', count((e) => e.type === 'damage') >= 5],
    ['move presentation data', events.some(e => e.type === 'move' && e.moveType === 'Fire' && e.category === 'Status' && e.power === 0)],
    ['turns advanced', count((e) => e.type === 'turn') >= 3],
    ['burn status applied (brn)', count((e) => e.type === 'status' && e.status === 'brn') >= 1],
    ['dynamax event fired', count((e) => e.type === 'dynamax') >= 1],
    ['rain weather event (Drizzle)', count((e) => e.type === 'weather' && e.weather === 'RainDance') >= 1],
    ['move events for both sides', count((e) => e.type === 'move' && e.side === 'p1') >= 1 && count((e) => e.type === 'move' && e.side === 'p2') >= 1],
    ['request events reached client', count((e) => e.type === 'request') >= 3],
  ];

  console.log(`events=${events.length} moves_chosen=${moveChoices}`);
  console.log(
    'event types:',
    [...new Set(events.map((e) => e.type))].sort().join(', '),
  );
  let failed = 0;
  for (const [name, ok] of checks) {
    console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}`);
    if (!ok) failed++;
  }
  if (failed) {
    console.error(`\n${failed} check(s) failed. First raw lines:`);
    for (const e of events.filter((x) => x.type === 'raw').slice(0, 5)) {
      console.error(' raw:', e.line);
    }
    process.exit(1);
  }
  console.log('\nINTEGRATION PASS');
}

main().catch((err) => {
  console.error('INTEGRATION ERROR:', err);
  process.exit(1);
});
