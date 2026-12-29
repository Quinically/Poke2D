# Poke2D

A playable Aurea Town and Route 1 demo. The Godot 4.8 client uses a local Node server for battles. Game assets and progression data are cached in this checkout.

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

## First trip

1. Face the professor beside the sign and press E. Choose a level 5 partner.
2. Walk through the tall grass east of the lab. Encounters need at least 2.5 seconds in grass. Staying outside for more than half a second resets that timer.
3. Use Bag in a wild battle to throw a ball. Return to the professor after catching one for the reward. If you run out before your first catch, ask for more.
4. The blue-roofed Mart in the southeast sells balls and Potions. The southwest house heals your team. Follow the south path to challenge Lia. She pays ₽300 on the first win and ₽200 for harder rematches.
5. In **Esc → Party & PC**, change your lead, use a Potion, manage storage or learn moves. You can also visit the computer inside the lab. Extra catches go into storage once your party has six members.
6. Use **Esc → Save** before quitting. Progress loads on launch. The previous good save is retained as a backup in Godot's user directory. On this Linux desktop the files are under `~/.local/share/godot/app_userdata/Poke2D/`.

Wild encounters have a 1 in 400 shiny chance. Level-up moves fill empty slots. Replacing an equipped move requires choosing it in the party menu. Evolution runs after battle. The current roster has a limited set of evolution paths and the demo ends after Route 1.

## Verify

- `npm test` runs the Node suites, Godot import and startup, state and move tests, movement and story checks, real battle integrations, a full input-driven playthrough, a fresh-process reload, and battle recovery checks.
- `npm run test:journey -- --render` runs the journey in a window and prints the directory containing screenshots.
- `npm run cache-progression` rebuilds the level-up data from the installed Showdown dependency.

The verification runner uses a temporary Linux data directory and its own local server port. It leaves your normal save untouched.
