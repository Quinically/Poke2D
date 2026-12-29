// Wild-battle integration test against a running sidecar (npm run sidecar).
// Scenario A: weaken a wild Rookidee, then throw Ultra Balls until caught;
//   asserts caught+win events and that the hidden Splash filler never leaks
//   into the client event stream.
// Scenario B: run away from a fresh wild battle; asserts fled + terminator.

const BASE = process.env.POKE_SIDECAR_URL ?? 'http://127.0.0.1:8765';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const playerTeam = [
  {
    name: 'Scorbunny',
    species: 'Scorbunny',
    ability: 'Blaze',
    moves: ['Ember', 'Quick Attack'],
    nature: 'Jolly',
    evs: {atk: 252, spe: 252, hp: 4},
    level: 50,
  },
];
const wildTeam = [
  {
    name: 'Rookidee',
    species: 'Rookidee',
    ability: 'Keen Eye',
    moves: ['Peck', 'Growl'],
    nature: 'Jolly',
    evs: {},
    level: 5,
  },
];

async function playBattle({seed, decide, team = playerTeam}) {
  const created = await (
    await fetch(`${BASE}/battles`, {
      method: 'POST',
      headers: {'content-type': 'application/json'},
      body: JSON.stringify({
        player: {name: 'Ash', team},
        enemy: {name: 'Wild', team: wildTeam},
        wild: true,
        caughtSpeciesCount: 3,
        seed,
      }),
    })
  ).json();
  const id = created.battleId;
  if (!id) throw new Error(`no battleId: ${JSON.stringify(created)}`);
  const events = [];
  let since = -1;
  let answered = -1;
  let done = false;
  const deadline = Date.now() + 90_000;
  const choose = async (choice) => {
    const res = await fetch(`${BASE}/battles/${id}/choice`, {
      method: 'POST',
      headers: {'content-type': 'application/json'},
      body: JSON.stringify({choice}),
    });
    if (!res.ok) throw new Error(`choice failed ${res.status}`);
  };
  while (!done && Date.now() < deadline) {
    const data = await (await fetch(`${BASE}/battles/${id}/events?since=${since}`)).json();
    for (const ev of data.events) {
      events.push(ev);
      since = ev.seq;
      if (ev.type === 'win' || ev.type === 'tie') done = true;
      if (ev.type === 'request' && ev.seq > answered) {
        answered = ev.seq;
        await decide(ev.request, events, choose);
      }
    }
    if (data.done) done = true;
    await sleep(50);
  }
  if (!done) throw new Error('battle did not finish');
  return events;
}

function foeHpFrac(events) {
  for (let i = events.length - 1; i >= 0; i--) {
    const e = events[i];
    if (e.type === 'damage' && String(e.target).startsWith('p2') && e.maxhp > 0) {
      return e.hp / e.maxhp;
    }
  }
  return 1;
}

async function main() {
  const health = await (await fetch(`${BASE}/health`)).json();
  if (!health.ok) throw new Error('sidecar unhealthy');

  // Scenario A: catch. Level-matched so Ember weakens without one-shotting.
  const level5Team = [
    {
      name: 'Scorbunny',
      species: 'Scorbunny',
      ability: 'Blaze',
      moves: ['Ember', 'Quick Attack'],
      nature: 'Jolly',
      evs: {},
      level: 5,
    },
  ];
  let attacks = 0;
  const eventsA = await playBattle({
    seed: [7, 7, 7, 7],
    team: level5Team,
    decide: async (req, evs, choose) => {
      const party = req.side?.pokemon ?? [];
      if (req.teamPreview) return choose({type: 'team', order: party.map((_, i) => i + 1)});
      if (req.forceSwitch?.some(Boolean)) return choose({type: 'switch', index: 1});
      if (req.active) {
        if (foeHpFrac(evs) > 0.35 && attacks < 3) {
          attacks++;
          return choose({type: 'move', move: 1}); // Ember: weaken
        }
        return choose({type: 'catch', ball: 'ultra'});
      }
    },
  });
  const countA = (pred) => eventsA.filter(pred).length;
  const checksA = [
    ['caught event received', countA((e) => e.type === 'caught') === 1],
    ['catch_begin shown', countA((e) => e.type === 'catch_begin') >= 1],
    ['win terminator after catch', countA((e) => e.type === 'win') === 1],
    ['no Splash leaked to client', countA((e) => e.type === 'move' && e.move === 'Splash') === 0],
    [
      'request moves hide Splash',
      eventsA
        .filter((e) => e.type === 'request' && e.request.active)
        .every((e) => e.request.active[0].moves.every((m) => (m.id ?? m.move) !== 'splash')),
    ],
  ];

  // Scenario B: flee (player outspeeds hugely -> capped odds 255 -> guaranteed).
  const eventsB = await playBattle({
    seed: [9, 9, 9, 9],
    decide: async (req, evs, choose) => {
      const party = req.side?.pokemon ?? [];
      if (req.teamPreview) return choose({type: 'team', order: party.map((_, i) => i + 1)});
      if (req.active) return choose({type: 'run'});
    },
  });
  const countB = (pred) => eventsB.filter(pred).length;
  const checksB = [
    ['fled event received', countB((e) => e.type === 'fled') === 1],
    ['win terminator after flee', countB((e) => e.type === 'win') === 1],
    ['no Splash leaked (flee path)', countB((e) => e.type === 'move' && e.move === 'Splash') === 0],
  ];

  let failed = 0;
  for (const [name, ok] of [...checksA, ...checksB]) {
    console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}`);
    if (!ok) failed++;
  }
  console.log(
    `A events=${eventsA.length} catches=${countA((e) => e.type === 'catch_begin')} fails=${countA((e) => e.type === 'catch_fail')}`,
  );
  if (failed) process.exit(1);
  console.log('\nWILD INTEGRATION PASS');
}

main().catch((err) => {
  console.error('WILD INTEGRATION ERROR:', err);
  process.exit(1);
});
