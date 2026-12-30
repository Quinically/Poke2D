# Poke2D battle core — shared contract

Gen 8 mechanics (`gen8customgame` in pokemon-showdown — `gen8ou` bans
Dynamax via Dynamax Clause, which is wrong for cartridge story battles),
Godot 4 client talks to a Node
sidecar over local HTTP. The sidecar is authoritative; Godot never computes
damage. All Showdown protocol lines are translated to the JSON events below.

## Sidecar HTTP API (implemented by main agent in `sidecar/server.mjs`)

- `GET /health` → `{ok:true, format:'gen8customgame', battles:number}`
- `POST /battles` body `{player:{name,team:[sets]}, enemy:{name,team:[sets]}, seed?:[n,n,n,n], wild?:bool, caughtSpeciesCount?:number, hasFirstBadge?:bool, allowDynamax?:bool, medicine?:{potion?:number,super_potion?:number,revive?:number}}`
  → `{battleId, events:[...], done:bool}`. A set: `{name?, species, ability?, item?, moves:[], evs?, nature?, level?, hp_frac?, shiny?}`.
- `GET /battles/:id/events?since=<seq>` → `{events:[{seq,type,...}], done:bool}`
- `POST /battles/:id/choice` body `{choice: {type:'move',move:1,dynamax?:bool,mega?:bool,zmove?:bool,ultra?:bool,target?:number} | {type:'switch',index:2} | {type:'team',order:[2,1,3]} | {type:'catch',ball:'poke'|'great'|'ultra'|'master'} | {type:'medicine',item:'potion'|'super_potion'|'revive',partyIndex:0} | {type:'run'} | {type:'default'} | {type:'pass'} | {raw:'move 2'}}`
  → `{ok:true}`
- `GET /battles/:id/request` → last request JSON sent to p1 (or `{}` if none yet)

Player and enemy teams must each contain 1–6 sets. Completed sessions expire
after five minutes.

### Dynamax gating

Dynamax is opt-in **per battle** and off by default:

- Unless the `POST /battles` body carries `allowDynamax: true` (strictly
  `true`), the battle runs as `gen8customgame@@@Dynamax Clause`, the p1
  request sent to the client has `canDynamax`/`maxMoves` stripped from every
  active Pokémon, and any Dynamax choice (`{type:'move', dynamax:true}` or a
  raw/gigantamax/max move string) is rejected with an `error` event
  ("Dynamax is locked for this battle.") plus a repeated request, so the
  client can choose again. The p2 AI obeys the same lock.
- With `allowDynamax: true` both sides may Dynamax once per battle via the
  normal `dynamax` move flag / `move N dynamax` choice.

Client rule (`battle/battle.gd`): the game sends `allowDynamax:true` only for
trainer battles where the player has the Dynamax Band (`dynamax_unlocked`)
**and** (the battle is the gym battle — `pending_trainer.gym` — or the player
already has the first badge). Wild battles never send it. The hidden
`--test-battle` QA mode also sends it.

### Party identity

The active team has one to six members. The server leaves fainted members out of the simulation. Switch choices refer to the current one-based simulator order. Each player request entry carries a zero-based `partyIndex` into the original saved party. Player faint events use the same index. Switch events include a `shiny` boolean. Win and tie events include `party_hp` as fractions in original party order, including zeroes for members who started fainted.

Enriched requests/events: request `pokemon` entries also carry `partyIndex`
and `types`; active move entries carry `type`, `category`, `power`,
`accuracy` (null = always hits), `priority` and `desc`. Events of types
`switch`, `drag`, `poke`, `detailschange` and `replace` carry `species` and,
when Showdown knows it, `types`. Player `switch`/`drag` events also carry
`shiny` (parsed from the details string).

### Bag actions

A move request in a wild battle carries `catchOdds`, a map from ball keys to probabilities in [0, 1]. The simulation recomputes odds on each request, including after switches. The client shows stocked balls without percentages.

During a normal move request, medicine targets the original zero-based `partyIndex`. The server checks its remaining stock, the target and the turn before applying healing. It emits `medicine {item, partyIndex, pokemon, active, hp, maxhp, restored}` and spends the player's turn. Debit inventory on this event. Invalid choices leave stock and the turn intact. Revive can target a partner that fainted during the current battle. Previously fainted partners are absent from the simulation and can be revived in the field.

### Wild catch and run

Only in `wild: true` battles, and only during the player's move request:

- `{type:'catch', ball}` → `catch_begin {ball, species}`, then one
  `catch_shake {index, breaks, critical}` per shake shown, then either
  `caught {species, critical, ball, hp, maxhp}` followed by the terminal
  `win` (the battle is force-ended for p1), or `catch_fail {shakes, species}`
  and the turn is spent — the wild Pokémon moves. The client debits one ball
  on `catch_begin`. A critical catch shows one shake; a regular catch three;
  a failed catch shakes 0–3 times before breaking out.
- `{type:'run'}` → `fled` then the terminal `win` for p2 on success, or
  `flee_fail {attempts}` with the turn spent on failure; repeated attempts
  get easier.
- Catch/flee attempts outside the move request are rejected with an `error`
  event ("catch not available right now" / "cannot run right now") and a
  repeated request. Catch odds use the Gen 8 formula (ball modifier, HP,
  status, level/critical-capture modifiers from `caughtSpeciesCount`); while
  the player has no first badge, a foe above the player's level has its
  catch value scaled by 410/4096, making it much harder to catch.

A successful catch or escape is followed by one terminal result. The server
reports invalid choices as error events and resends an actionable request
when possible.

## Event shapes (implemented by Ember subagent in `sidecar/protocol.mjs`)

`parseLine(line: string) -> object | null` (null for empty lines). Server adds `seq`.

- `|turn|3` → `{type:'turn', turn:3}`
- `|move|p1a: Nick|Surf|p2a: Foe|[from]...` → `{type:'move', side:'p1', pokemon:'Nick', move:'Surf', target:'p2a: Foe'|null, from?:string}`
- `|-damage|p2a: Foe|123/200|[from] item: Leftovers` → `{type:'damage', target:'p2a: Foe', pokemon:'Foe', hp:123, maxhp:200, fainted:false, from?:string}` (`0 fnt` → `hp:0, fainted:true`); `|-heal|...` → same shape with `type:'heal'` (real lines carry the dash prefix; undashed spellings also accepted)
- `|-status|p1a: Nick|brn|[from] move: Will-O-Wisp` → `{type:'status', target, pokemon, status:'brn', from?}`; `|-curestatus|...` → `{type:'curestatus',...}`
- `|-boost|p1a: Nick|spe|1` → `{type:'boost', target, pokemon, stat:'spe', change:1}`; `-unboost` → change negative
- `|-setboost|p1a: Nick|atk|2` → `{type:'setboost', target, pokemon, stat, value:2}`
- `|-clearboost|p1a: Nick` → `{type:'clearboost', target, pokemon}`; `|-clearallboost` → `{type:'clearallboost'}`
- `|-weather|RainDance|[upkeep]` → `{type:'weather', weather:'RainDance', upkeep:true}`; `|-weather|none` → `{weather:'none', upkeep:false}`
- `|-fieldstart|move: Trick Room` → `{type:'fieldstart', effect:'move: Trick Room'}`; `-fieldend` likewise
- `|-sidestart|p1: Ash|move: Stealth Rock` → `{type:'sidestart', side:'p1', effect:'move: Stealth Rock'}`; `-sideend` likewise
- `|-start|p1a: Nick|Substitute|[from] move: Substitute` → `{type:'start', target, pokemon, effect, from?}`; `-end` likewise
- `|-item|p1a: Nick|Leftovers` → `{type:'item', target, pokemon, item, from?}`; `-enditem` likewise (item may be empty on consume)
- `|-ability|p1a: Nick|Blaze|[from]...` → `{type:'ability', target, pokemon, ability, from?}`
- `|-formechange|p1a: Nick|Species-Dynamax` → `{type:'formechange', target, pokemon, forme}`; `|-mega|p1a: Nick|Details...` → `{type:'mega', target, pokemon, details}`; `|-start|p1a: Nick|Dynamax|` → `{type:'dynamax', target, pokemon}` and `|-end|...|Dynamax|` → `{type:'dynamaxend',...}` (observed live protocol; a raw `|-dynamax|` line also maps to `dynamax`)
- `|switch|p1a: Nick|Species, L50|123/200` → `{type:'switch', side:'p1', pokemon:'Nick', species:'Species', level:50, hp, maxhp, status:null|'brn'..., details}` level may be null; `|drag|...` → type `'drag'` same shape
- `|faint|p2a: Foe` → `{type:'faint', target, pokemon}` (player faints also carry `partyIndex`, added by the server)
- `|win|Ash` → `{type:'win', winner:'Ash'}`; `|tie` → `{type:'tie'}`
- `|cant|p1a: Nick|par` → `{type:'cant', target, pokemon, reason:'par'}`
- `|-fail|p1a: Nick` → `{type:'fail', target, pokemon}`; `|-miss|p1a: Nick|p2a: Foe` → `{type:'miss', pokemon:'Nick', target:'p2a: Foe'}`
- `|-resisted|p2a: Foe` → `{type:'resisted', target, pokemon}`; `-supereffective` → `'supereffective'`; `-immune` → `'immune'`; `-crit|p2a: Foe` → `{type:'crit', target, pokemon}`
- `|poke|p1|Species, L50` → `{type:'poke', side:'p1', species:'Species', level:50}`
- `|teampreview` → `{type:'teampreview'}`
- `|detailschange|p1a: Nick|NewSpecies, L50` → `{type:'detailschange', target, pokemon, details, species}`
- `|replace|p1a: Nick|Species, L50` → `{type:'replace', target, pokemon, details, species}`
- `|-activate|p1a: Nick|move: Protect|[of] p1a: Nick` → `{type:'activate', target, pokemon, effect, of?}`
- `|-prepare|p1a: Nick|Solar Beam|p2a: Foe` → `{type:'prepare', pokemon:'Nick', move:'Solar Beam', target?}`
- `|-clearstatus|p1a: Nick` → `{type:'clearstatus', target, pokemon}`
- Server-side only (not from `parseLine`): `{type:'request', request}` for each
  actionable p1 request, `{type:'error', message}` for Showdown/rejected
  choices, and the wild-battle `catch_begin`, `catch_shake`, `caught`,
  `catch_fail`, `fled`, `flee_fail` events described above.
- Anything else non-empty → `{type:'raw', tag:'<first field>', parts:[...rest], line}` — never drop a line silently (`parseLine` returns null only for empty/whitespace lines).
- Helper exports: `parsePokemonRef('p1a: Nick') -> {side:'p1', slot:'a', name:'Nick'} | null`, `parseHP('123/200') -> {hp:123,maxhp:200}`, `parseCondition('123/200 brn') -> {hp,maxhp,status}`, `parseDetails('Species, L50, M') -> {species, level, gender}`.

## Cache script (implemented by DeepSeek subagent in `tools/cache-data.mjs`)

One-time Node script (built-in `fetch`, no deps). For each species slug below,
fetch `https://pokeapi.co/api/v2/pokemon/{slug}/` **once**, download sprite PNGs
and cry, and write:

- `data/cache/roster.json`: array of `{slug, name, id, types:[...], stats:{hp,atk,def,spa,spd,spe}, height, weight, files:{front,back,frontShiny,backShiny,cry}}`
  where file values are repo-relative paths like `assets/sprites/front/scorbunny.png`.
- Binaries under `assets/sprites/{front,back,front-shiny,back-shiny}/<slug>.png` (fall back to official-artwork when a sprite field is null; skip a file only if every source is null) and `assets/cries/<slug>.ogg` (from `cries.latest`, skip if null).
- Idempotent: skip downloads for files that already exist; print a summary line per species. Support `--force`.

Species slugs (27): grookey, thwackey, rillaboom, scorbunny, raboot, cinderace,
sobble, drizzile, inteleon, rookidee, corvisquire, corviknight, obstagoon,
wooloo, dubwool, yamper, boltund, chewtle, drednaw, pelipper, wingull,
mareanie, toxapex, arcanine, venusaur, ferrothorn, garchomp.

Game code must never call pokeapi.co at runtime — only this script does, once.

## Default teams (main agent owns; keep in sync with roster)

Used by the sidecar only when a `POST /battles` body omits a team
(`sidecar/teams.mjs`). Player: Scorbunny / Grookey / Sobble (level 50).
Enemy: Rookidee / Yamper / Chewtle (level 50).

## Game state, saving and audio (client-side contract)

`state/game_state.gd` (autoload `GameState`) persists save version 3 to
`user://save.json` (previous good save kept as `save.json.bak`): party,
storage, last healing location, potions, super potions, revives, berries, journal records and claims, money, quest stage/baseline, caught counts, ball counts,
`has_first_badge`, `battles_completed`, `harvests`, `dynamax_unlocked`,
`defeated_trainers`, return tile. Loaded values are validated and clamped.

- `autosave()` writes only outside battles/test runs and is called at
  battle settle, starter choice, quest completion/ball refill, shop
  purchase, berry harvest, rest at home, Party & PC/terminal close with
  changes, and the Dynamax Band gift. Manual **Esc → Save** (`save_game()`)
  is always available in the field.
- `battles_completed` increments once per settled battle that was not fled;
  berry bushes regrow after 3 such battles and each harvest adds a Ripe Berry worth ₽150 at the Mart.
- Namespaced entries in `harvests` preserve the trail cache, survey progress, tram access and rotation. Trainer victory flags track the crossing, marks and summit.
- Version 3 migrates the Seedot line to the corrected growth curve while preserving the current level and fractional progress toward the next level.
- `state/game_audio.gd` (autoload `GameAudio`) plays pooled effects via
  `play_effect(cue)` (`res://assets/audio/<cue>.wav`, silently skipped if
  missing) and crossfades field music (overworld/lab) with battle music.
  F7 toggles music only, F8 mutes all audio; both persist in
  `user://audio.cfg`.
