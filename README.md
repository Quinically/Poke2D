# Poke2D

A playable Aurea Town + Route 1 demo. The Godot 4.8 client talks to a local Node sidecar for battles (Gen 8 rules via pokemon-showdown); the sidecar is authoritative and Godot never computes damage. Sprite, cry and progression data are cached in this checkout.

## Play

From this directory, run `npm start`. The launcher starts the local battle server, opens Godot, and stops its own server when you exit. You can also run `node /home/xero/Poke2D/tools/play.mjs` from another directory on this machine.

For a fresh checkout, install Godot 4.8, Node and npm, then run `npm ci` and `godot --headless --import` once. If you play from the editor, keep `npm run sidecar` running separately. The default battle address is `127.0.0.1:8765`.

| Control | Action |
| --- | --- |
| WASD or arrows | Walk, including diagonals |
| Shift | Run |
| E, Space, Enter or Z | Talk, interact, finish or advance text |
| Esc | Open the field menu or go back |
| Mouse | Select a starter, shop, manage your team and choose battle actions |
| F, then 1–4 | Choose a battle move |
| P / Tab | Battle party / battle log |
| F7 | Music on/off (sound effects stay on) |
| F8 | Mute/unmute everything |

Music follows the scene — field music in the overworld and lab, battle music in battles, crossfaded — plus sound effects for confirmations, hits, ball throws/shakes, captures, level-ups and victories. F7/F8 settings persist in Godot's user directory (`audio.cfg`).

## First trip

1. Face Professor Hawthorne beside the town sign and press E. Choose a level 5 partner: Scorbunny, Grookey or Sobble, each with two moves (an attack plus Growl).
2. Walk through the tall grass east of the lab. An encounter needs at least 2.5 seconds in grass; staying outside for more than half a second resets that timer. Use Bag in a wild battle to throw a ball. Report back after your first catch for ₽2000 and 5 extra Poké Balls. If you run out of balls before that first catch, talk to the professor again for 5 more.
3. The blue-roofed Mart in the southeast sells Potions (₽300) and balls (Poké ₽200, Great ₽600, Ultra ₽1200, Master ₽99999). The southwest house heals your team for free.
4. Win a wild battle or two to reach level 6 and learn your first elemental attack. Rest at home, then head south through the gate to Route 1 and challenge Picnicker Lia. Her team is Rookidee Lv. 4 and Yamper Lv. 5, paying ₽300. Rematches field both at Lv. 8 and pay ₽200.
5. With the professor's quest done and Lia beaten, talk to Leader Fern inside the lab. Fern gives you the **Dynamax Band** and offers the gym challenge: Zigzagoon Lv. 8 and Seedot Lv. 9 for the **Grove Badge and ₽900** (rematches pay ₽300). Winning also makes wild Pokémon easier to catch.
6. Money between fights: Lia/gym rewards, ₽150 per ripe berry bush in Aurea Town (face a bush and press E), and the professor's ₽2000.

## Dynamax

- Wild battles never allow Dynamax — for either side.
- Trainer battles allow it only once you have the Dynamax Band **and** (it's the gym battle or you already hold the Grove Badge) — so Lia rematches after the badge qualify, but Lia's first battle and the road there don't.
- When allowed, tick **Dynamax** beside your move list: one Pokémon powers up for up to three turns, once per battle. In code this is the sidecar's per-battle `allowDynamax: true`; without it the battle runs under Dynamax Clause and Dynamax choices are rejected.

## Regions and scaling

Town grass (Route 102 pool) and Route 1 grass have different encounter tables:

- **Town** (levels 3–4): mostly Poochyena and Wurmple, then Lotad, Zigzagoon, Ralts and Seedot.
- **Route 1**: mostly Rookidee and Yamper, then Chewtle, with rarer Poochyena, Zigzagoon, Lotad and Seedot; Wurmple and Ralts are 1% each.

Wild levels scale as you progress on Route 1: base levels +2 to start, +3 after beating Lia, +4 after earning the Grove Badge.

## Team, PC and storage

In **Esc → Party & PC** (also the lab computer), you can set your lead, use a Potion (+20 HP), deposit/withdraw/swap Pokémon, and learn moves. The party holds six; extra catches go to storage (paged six to a view). You can't deposit or swap away your last healthy Pokémon, and only a usable Pokémon can lead.

Level-up moves fill empty slots automatically after battle (up to four). In Party & PC → **Learn moves** you can also recall any move your line learns at or below your level; with four moves equipped, pick one to replace.

Evolution runs when a battle settles, following the level thresholds in `state/game_state.gd` — e.g. starters evolve at 16 and 35, Wurmple at 7 then 10, Ralts at 16 then 30 — chaining multiple stages from one XP award if needed. Stone evolutions stop (Lotad reaches Lombre, Seedot reaches Nuzleaf). The evolved Pokémon keeps its moves, nature, EVs and shiny status, with its ability mapped to the matching slot.

## Berries

Each of the two bushes with sparkling red berries in Aurea Town can be harvested once for ₽150, then regrows after **3 completed battles**. Fleeing a wild battle does not count as completed; wins, losses, ties and captures do. The bush tells you how many completed battles remain.

## Saving

Progress loads on launch and the previous good save is kept as a backup (`~/.local/share/godot/app_userdata/Poke2D/` on this Linux desktop). Use **Esc → Save** any time, but important actions also autosave: choosing a starter, finishing the professor's quest or taking the ball refill, buying from the Mart, harvesting berries, resting at home, closing Party & PC (or the lab terminal) after changes, receiving the Dynamax Band, and when any battle settles. Autosave never runs mid-battle.

## Shiny Pokémon

Wild encounters roll a 1 in 400 shiny chance. A shiny shows a ★ in your party list and battle panels, uses the shiny sprites, keeps its shiny status in storage and through evolution, and is saved like any other Pokémon. Starters are never shiny.

## Verify

- `npm test` runs the Node suites, Godot import and startup, state and move tests, movement and story checks, real battle integrations, a full input-driven playthrough, a fresh-process reload, berry regrowth, regional encounters, both gym battles and recovery checks.
- `npm run test:journey -- --render` checks music, effects and mute settings with a dummy audio driver, runs the journey in a window and prints the directory containing screenshots.
- `node tools/verify.mjs --gym` tests gym access, the Band, the badge and a rematch using an isolated pre-trained team.
- `npm run cache-progression` rebuilds the level-up data from the installed Showdown dependency.

The verification runner uses a temporary Linux data directory and its own local server port. It leaves your normal save untouched.

See [docs/CONTRACT.md](docs/CONTRACT.md) for the sidecar HTTP API, battle events and data-cache contract.
