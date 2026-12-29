# Poke2D battle core — shared contract

Gen 8 mechanics (`gen8customgame` in pokemon-showdown — `gen8ou` bans
Dynamax via Dynamax Clause, which is wrong for cartridge story battles),
Godot 4 client talks to a Node
sidecar over local HTTP. The sidecar is authoritative; Godot never computes
damage. All Showdown protocol lines are translated to the JSON events below.

## Sidecar HTTP API (implemented by main agent in `sidecar/server.mjs`)

- `GET /health` → `{ok:true, format:'gen8customgame', battles:number}`
- `POST /battles` body `{player:{name,team:[sets]}, enemy:{name,team:[sets]}, seed?:[n,n,n,n], wild?:bool, caughtSpeciesCount?:number, hasFirstBadge?:bool}`
  → `{battleId, events:[]}`. A set: `{name?, species, ability?, item?, moves:[], evs?, nature?, level?, hp_frac?, shiny?}`.
- `GET /battles/:id/events?since=<seq>` → `{events:[{seq,type,...}], done:bool}`
- `POST /battles/:id/choice` body `{choice: {type:'move',move:1,dynamax?:bool,mega?:bool,zmove?:bool,ultra?:bool,target?:number} | {type:'switch',index:2} | {type:'team',order:[2,1,3]} | {type:'catch',ball:'poke'|'great'|'ultra'|'master'} | {type:'run'} | {type:'default'} | {type:'pass'} | {raw:'move 2'}}`
  → `{ok:true}`
- `GET /battles/:id/request` → last request JSON sent to p1 (or `{}` if none yet)

### Party identity

The active team has one to six members. The server leaves fainted members out of the simulation. Switch choices refer to the current one-based simulator order. Each player request entry carries a zero-based `partyIndex` into the original saved party. Player faint events use the same index. Switch events include a `shiny` boolean. Win and tie events include `party_hp` as fractions in original party order, including zeroes for members who started fainted.

A successful catch or escape is followed by one terminal result. A failed attempt spends the turn. The client debits a ball on `catch_begin`. The server reports invalid choices as error events and resends an actionable request when possible. Completed sessions expire after five minutes.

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
- `|faint|p2a: Foe` → `{type:'faint', target, pokemon}`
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

Species slugs (23): grookey, thwackey, rillaboom, scorbunny, raboot, cinderace,
sobble, drizzile, inteleon, rookidee, corvisquire, corviknight, obstagoon,
wooloo, dubwool, yamper, boltund, chewtle, drednaw, pelipper, wingull,
mareanie, toxapex.

Game code must never call pokeapi.co at runtime — only this script does, once.

## Default teams (main agent owns; keep in sync with roster)

Player: Scorbunny / Grookey / Sobble (level 50). Enemy: Rookidee / Yamper / Chewtle (level 50).
