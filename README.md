# Poke2D

A two-badge adventure through Aurea Town, Route 1, Willowmere and Tidewatch Heights. The Godot 4.8 client talks to a local Node sidecar for battles (Gen 8 rules via pokemon-showdown); the sidecar is authoritative and Godot never computes damage. Sprite, cry and progression data are cached in this checkout.

## Download for your PC

| System | Download | Start playing |
| --- | --- | --- |
| Windows 11 x64 | [Poke2D-Windows-x64.zip](https://github.com/Quinically/Poke2D/releases/latest/download/Poke2D-Windows-x64.zip) | Choose **Extract All**, open the Poke2D folder and double-click **Play.exe**. |
| Linux x64 | [Poke2D-Linux-x64.tar.gz](https://github.com/Quinically/Poke2D/releases/latest/download/Poke2D-Linux-x64.tar.gz) | Extract the archive, open the Poke2D folder and run **Play** or type `./Play` in that folder. |

Keep the **Game** folder beside the launcher. Both downloads include Godot, Node and the battle service. Play offline. Closing the window stops the service. The Windows build is unsigned.

**First steps** — Walk with the arrows or WASD, hold Shift to run, face the professor and press E. Press Esc to change fonts, open the Field Journal or save.

## Run from source

From this directory, run `npm start`. The launcher starts the local battle server, opens Godot, and stops its own server when you exit.

For a fresh checkout, install Godot 4.8, Node and npm, then run `npm ci` and `godot --headless --import` once. If you play from the editor, keep `npm run sidecar` running separately. The default battle address is `127.0.0.1:8765`.

| Control | Action |
| --- | --- |
| WASD or arrows | Walk, including diagonals |
| Shift | Run |
| E, Space, Enter or Z | Talk, interact, finish or advance text |
| Esc | Open the field menu or go back |
| Arrows | Move between choices in menus, encounter offers and battles |
| Mouse | Select actions and interact with menus |
| Tab at the Mart | Switch between buying and selling |
| F, then 1–4 | Choose a battle move |
| P / Tab | Battle party / battle log |
| F7 | Music on/off (sound effects stay on) |
| F8 | Mute/unmute everything |

Music follows the scene — field music in the overworld and lab, battle music in battles, crossfaded — plus sound effects for confirmations, hits, ball throws/shakes, captures, level-ups and victories. F7/F8 settings persist in Godot's user directory (`audio.cfg`).

## First trip

1. Face Professor Hawthorne beside the town sign and press E. Choose a level 5 partner: Scorbunny, Grookey or Sobble, each with two moves (an attack plus Growl).
2. Walk through the tall grass east of the lab. An encounter needs at least 2.5 seconds in grass; staying outside for more than half a second resets that timer. Use Bag in a wild battle to throw a ball. Report back after your first catch for ₽2000 and 5 extra Poké Balls. If you run out of balls before that first catch, talk to the professor again for 5 more.
3. The blue-roofed Mart is in the southeast. Pick berries from the town bushes, open **Sell** at the Mart and choose how many to trade. Rest at the southwest house for free.
4. Win a wild battle or two to reach level 6 and learn your first elemental attack. Head south to Route 1 and challenge Picnicker Lia. You can decline an encounter and come back later.
5. With the professor's quest done and Lia beaten, talk to Leader Fern inside the lab. Fern gives you the **Dynamax Band**. Beat Fern for the **Grove Badge** and ₽900. Lia and Fern both offer rematches.

## Beyond the Grove Badge

- Head south through Route 1 into **Willowmere**. Rest at the waystation. Read the noticeboard outside, face the teal flags at Reedbank, the Lookout and Boardwalk Bend and press E at each. Return to the board for a Great Ball and the permanent lookout tram. No battles are required for this survey.
- Follow the next sighting to a gold flag and file your observation for a Potion. Sightings rotate between Wingull, Wooloo and Chewtle. At the gold flag you can watch quietly, or approach for one guaranteed encounter and log it afterwards. Look for a cache near the lookout.
- Every third filed sighting leads to a **rare gathering**. Choose one of two groups to follow for the next five Willowmere encounters. The starters you did not pick come first, and shiny odds are 1 in 100 for that group.
- Beat Scout Iona to open the crossing to **Tidewatch Heights**. Earn marks from Ranger Orrin and Keeper Ada in either order. Defeat Leader Maris at the summit for the **Tide Badge**, ₽1400 and a lift back to Route 1.
- Open the field menu with Esc to check your objective or claim Field Journal prizes. Its five goals count registered species, including stored partners and evolutions.

## Summit Cup

With the Tide Badge, press E at the board beside Leader Maris. Draft three of six level 50 rentals and win three battles in a row. You see each rival's plan before the battle, and after a win you can trade one rental for one of theirs. Rentals heal between rounds.

Your own team, bag and money are not used, and the cup gives no XP. There is no Bag or Dynamax. Winning earns a pennant and an evolution stone: Dawn first, then Water and Leaf in turn. The first win also pays ₽3000. Closing the game during a run ends the run and nothing else.

## Dynamax

- Wild battles never allow Dynamax — for either side.
- Trainer battles allow it only once you have the Dynamax Band **and** (it's the gym battle or you already hold the Grove Badge) — so Lia rematches after the badge qualify, but Lia's first battle and the road there don't.
- When allowed, tick **Dynamax** beside your move list: one Pokémon powers up for up to three turns, once per battle. In code this is the sidecar's per-battle `allowDynamax: true`; without it the battle runs under Dynamax Clause and Dynamax choices are rejected.

## Regions and scaling

Each region has its own encounter pool.

- **Town** (levels 3–4): mostly Poochyena and Wurmple, then Lotad, Zigzagoon, Ralts and Seedot.
- **Route 1**: mostly Rookidee and Yamper, then Chewtle, with rarer Poochyena, Zigzagoon, Lotad and Seedot; Wurmple and Ralts are 1% each.
- **Willowmere** (levels 10–13) includes Wingull, Wooloo and Beautifly.
- **Tidewatch Heights** (levels 15–19) includes Mareanie, Corvisquire and Drednaw.

Wild levels scale as you progress on Route 1: base levels +2 to start, +3 after beating Lia, +4 after earning the Grove Badge.

## Team, PC and storage

The first healthy partner follows you on safe ground and opens your next battle. Choose **Lead** to change it. In **Esc → Party & PC** (also the lab computer), you can set your lead, use a Potion (+20 HP), deposit/withdraw/swap Pokémon, and learn moves. The party holds six; extra catches go to storage (paged six to a view). You can't deposit or swap away your last healthy Pokémon, and only a usable Pokémon can lead.

Level-up moves fill empty slots automatically after battle (up to four). In Party & PC → **Learn moves** you can also recall any move your line learns at or below your level; with four moves equipped, pick one to replace.

Evolution runs when a battle settles, following the level thresholds in `state/game_state.gd` — e.g. starters evolve at 16 and 35, Wurmple at 7 then 10, Ralts at 20 then 30 — chaining multiple stages from one XP award if needed. Three species use stones instead. Open **Bag**, select the stone and choose who evolves: Water Stone for Lombre → Ludicolo, Leaf Stone for Nuzleaf → Shiftry, Dawn Stone for Kirlia → Gallade (before it reaches level 30). The Mart sells Water and Leaf Stones for ₽3000. The evolved Pokémon keeps its moves, nature, EVs and shiny status, with its ability mapped to the matching slot.

## Catching and the Bag

The wild battle Bag hides catch percentages. Watch for the ball to shake and wait for the final click. Odds depend on the species, its level, remaining HP, status and your ball. Before the Grove Badge, a foe above your active partner's level gets a large catch penalty. Switching to a stronger partner can help.

- Weaken the target without knocking it out. Sleep and freezing multiply the catch value by 2.5, paralysis, burn or poison by 1.5. These factors apply to the catch value before the shake checks.
- Great and Ultra Balls multiply that value by 1.5 and 2. A Master Ball guarantees capture. Critical catches can finish after one shake.
- Potions restore 20 HP, Super Potions restore 60 and Revives restore half of a fainted partner's maximum HP. Using medicine in battle costs a turn. Use the field Bag to revive anyone who fainted before the battle began.
- Ripe Berries sell for ₽150 each. Bushes regrow after three completed battles. Fleeing does not count.

This campaign uses Gen 8 level-up lists, with BDSP data for species outside Sword and Shield. It has its own XP pacing, trainer teams, shiny odds and encounter levels. Some evolved forms appear in the wild below their normal evolution levels. Wurmple follows the Silcoon branch. Pokémon have no gender here, so any Kirlia can use a Dawn Stone. Other alternate evolutions are not implemented.

## Display and recovery

Open **Esc → Font** to switch between Pixel and Classic. The setting takes effect immediately and persists after closing the game. Pixel uses [Jersey 10](assets/fonts/OFL.txt). If you have your own copy of `Minecraft.ttf`, put it in the same folder as the save and restart to add a third option.

If your whole party faints, everyone recovers outside your last rest stop. The starting checkpoint is your home in Aurea Town. Rest at the Willowmere Waystation to move the checkpoint there. Rest at home to switch back.

## Saving

The game opens on a start menu: pick an existing trainer (in creation order; your original save appears first as "Trainer" and can be renamed), rename, or choose **New Game** and enter a name. Use **Esc → Save & Switch Player** in-game to save and return to this menu. Each trainer has their own save, with the previous good copy kept as a backup (`~/.local/share/godot/app_userdata/Poke2D/` on this Linux desktop). Use **Esc → Save** any time, but important actions also autosave: choosing a starter, finishing the professor's quest or taking the ball refill, buying or selling at the Mart, filing observations, claiming Journal prizes, harvesting berries, resting at home, closing Party & PC (or the lab terminal) after changes, receiving the Dynamax Band, and when any battle settles. Autosave never runs mid-battle.

## Shiny Pokémon

Wild encounters roll a 1 in 400 shiny chance. A shiny shows a ★ in your party list and battle panels, uses the shiny sprites, keeps its shiny status in storage and through evolution, and is saved like any other Pokémon. Starters are never shiny.

## Verify

- `npm test` runs the Node suites, Godot import and startup, state and move tests, movement and story checks, real battle integrations, a full input-driven playthrough, a fresh-process reload, berry regrowth, regional encounters, the survey, both gym battles and recovery checks.
- `npm run test:journey -- --render` checks music, effects and mute settings with a dummy audio driver, runs the journey in a window and prints the directory containing screenshots.
- `node tools/verify.mjs --gym` tests gym access, the Band, both badges, the Summit Cup and a rematch using an isolated pre-trained team.
- `npm run cache-progression` rebuilds the level-up data from the installed Showdown dependency.

The verification runner uses a temporary Linux data directory and its own local server port. It leaves your normal save untouched.

See [docs/CONTRACT.md](docs/CONTRACT.md) for the sidecar HTTP API, battle events and data-cache contract.

See [progression research and proposed activities](docs/PROGRESSION.md) and the [playtest checklist](TODO.md).

## Build the desktop downloads

Run `npm ci` on Linux with Godot 4.8, Go, Python 3.12+ and curl.

- `python3 tools/build_desktop.py linux` creates `dist/Poke2D-Linux-x64.tar.gz`.
- `python3 tools/linux/verify.py` extracts the Linux package into a temporary folder, runs the opening quest and battle tests, and checks duplicate launches and shutdown with the system tools off PATH.
- `python3 tools/build_desktop.py windows` creates `dist/Poke2D-Windows-x64.zip`. The previous command `python3 tools/windows/build.py` still works.

The build uses the Arch Linux Godot and Go license paths. On another distribution, provide `tools/windows/Godot.txt` with the Godot license and use a Go installation with its LICENSE under GOROOT.

The script downloads the official Godot 4.8 export templates and Node 22.24.0 for the selected x64 platform, verifies their SHA-256 checksums, and caches the runtime files under `~/.cache/poke2d-win`. Each uncached platform needs about 1.4 GB of downloads. The game is exported from a temporary copy containing only game resources. Distribute the archive intact.
