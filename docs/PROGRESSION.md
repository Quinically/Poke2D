# Progression beyond gyms

The first optional route is playable in Willowmere. A player can arrive with a battle-worn party, explore the marsh without fighting, then unlock a shortcut they will use on future trips.

## What the reference games do

| Game | Mechanic | Design implication for Poke2D |
| --- | --- | --- |
| **Pokémon Red and Blue** | Oak’s aides reward 10, 30 and 50 registered species with Flash, Itemfinder and Exp. All, respectively. The Safari Game costs 500 Pokédollars, provides 30 balls and ends when those balls or 500 steps run out. Your own Pokémon cannot weaken the targets. | A collection milestone can change how you explore. A short expedition can make the route itself a decision when you have a clear budget. [Oak’s aides](https://bulbapedia.bulbagarden.net/wiki/Professors%27_aides) · [Safari Game walkthrough](https://bulbapedia.bulbagarden.net/wiki/Walkthrough:Pok%C3%A9mon_Red_and_Blue/Part_11) |
| **Pokémon Emerald** | The Trick House gives returning visitors new puzzles as badges accrue, with the final puzzle after the Champion. The seven Battle Frontier facilities award Battle Points and streak milestones earn Symbols. The Battle Factory lets you use rentals and swap in one Pokémon from the opponent you just beat. BP buys items or tutor moves. | A familiar location can offer a new decision on each visit. For battles, changing the roster and previewing the next opponent gives the replay a tactical reason. Milestone recognition and spendable supplies serve different purposes. [Trick House](https://bulbapedia.bulbagarden.net/wiki/Trick_House) · [Battle Frontier walkthrough](https://bulbapedia.bulbagarden.net/wiki/Walkthrough:Pok%C3%A9mon_Emerald/Part_21) |
| **Pokémon Legends: Arceus** | Catching, evolving and seeing specific moves can contribute to species research. Research raises expedition rank and unlocks areas. Base camps provide recovery and crafting. The Daybreak update adds simultaneous outbreaks that recur after their introductory requests. | Give different activities credit toward the same report, use a hub the player already visits, and let a visible change in local encounters make a familiar route worth revisiting. [Official gameplay guide](https://legends.arceus.pokemon.com/en-us/gameplay/) · [Research task examples](https://bulbapedia.bulbagarden.net/wiki/Research_task_(Legends:_Arceus)) · [Nintendo’s Daybreak notes](https://en-americas-support.nintendo.com/app/answers/detail/a_id/57648/kw/Arceus) |

## What to try in this build

1. **Make a collection plan.** Open the Field Journal. Twelve habitat entries point to the grass where a missing species can be found. Five goals pay out once. Registration includes stored partners and evolutions, so an older save can claim qualifying rewards. The goals track species ownership. They do not require a specific capture location. [Journal](../overworld/field_journal.gd)
2. **Change the route.** After the Grove Badge, head south of Route 1 to the Willowmere Waystation. Inspect the three teal posts in any order, then file the report at the noticeboard. Collect one Great Ball and ride the tram to the lookout cache. Try it before challenging Iona. Each site is reachable without a battle. [Survey](../overworld/survey.gd)
3. **Return for a sighting.** The noticeboard rotates through Wingull, Wooloo and Chewtle. Visit the gold post and report back for one Potion. Only a filed report advances the rotation. A sighting counts as an observation. It doesn't automatically register a catch. [Survey tests](../tests/survey_test.gd)
4. **Plan the climb.** Beat Iona to cross to Tidewatch Heights. Choose whether to challenge Orrin or Ada first. Both marks grant access to Maris. The second badge opens a lift between the summit and Route 1. [Trail and opponents](../overworld/frontier.gd)

## Next experiments, in playtest order

### Give a sighting two outcomes

The current rotation changes where you go, but each visit asks for the same action. Let players observe for free or approach for a guaranteed encounter with the featured species. Show its level first. Let players who flee, lose or decline return and observe. A player with few supplies has a reason to explore, and a collector can use the same trip to find a missing partner. Keep one payout per report.

### Make a familiar place change

After the first survey, let a keeper in the lab show a model of Willowmere's waterways. Direct water through three channels to grow a row of stepping stones. The real marsh then gains a short path to a hidden reed bed. Change the puzzle after the Tide Badge and let the Journal remember each solution. Test whether returning players notice the new path and can explain what they did to open it.

### Offer a short tactical challenge after Maris

At the summit, let players draft three temporary partners from six, preview the first rival's tactic, then swap one partner after each win. Three victories earn a pennant in the lab. Save a personal best and leave the campaign party, inventory and XP untouched. A loss should prompt a different draft on the next attempt. If the same team always wins, improve the opposing tactics before extending the streak.

### Let the player trigger a rare field event

After three different sightings, give the player a choice between two temporary gathering spots. Mark the chosen habitat on the map for the next five encounters. Archive a habitat sketch for observing two distinct behaviors there. Count encounters instead of using a real-time deadline so leaving the game never wastes the reward.
