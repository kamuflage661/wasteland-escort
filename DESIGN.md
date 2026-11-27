# Wasteland Escort — Game Design Doc

As of Nov 27, 2026

## Overview

A real-time tactical game in isometric view: two 5-person squads fight on one hex map in short, brutal 20-minute matches with permanent death. One squad must escape with a chained captive; the other must stop them.

- **Inspiration:** Fallout 2 (look, tone, hit chance, aimed shots)
- **Players:** two friends online (PvP), plus an AI opponent for testing
- **Project type:** hobby, built by the two of us
- **Working title:** Wasteland Escort (placeholder)

## Setting and story

The world ended in a social collapse: people stopped caring about each other. The theme lives in the story only; it adds no game mechanics.

Candidate source: Philip K. Dick's novelette "The Last of the Masters" (1954). It is set 200 years after a global anarchist revolution, and centres on Bors, the last government robot. Its copyright was not renewed, so it is public domain in the US; in Poland and the EU it may still be protected, which matters only for a public release. [source](https://www.sffaudio.com/?p=37968)

The story blames a revolution against government, not a loss of care. Pick one, or blend them.

## Squads and classes

Both squads field the same 5 fixed classes. Gear is chosen before the match; ammo is limited, with refills at random spots on the map.

| Class | Strength | Role |
| --- | --- | --- |
| Melee | Indoors, close range | Smashes doors and some obstacles, throws objects |
| Shotgun | Close range | Burst damage at short distance |
| Pistol | Indoors, agility | Fast, mobile fighter |
| Explosives | Area damage | Grenade launcher, grenades, traps |
| Rifle | Long range | Covers open ground |

**Animals.** One squad has a dog, the other a cat. They are of equal value and can die. The dog is noisier; the cat is nearly silent.

## Combat

Combat runs in real time, RTS-style: units fire on their own once they spot an enemy, and players steer them with orders and stances instead of single shots.

- **Map:** hex grid, used for movement and cover positions
- **Stances:** defend, patrol, berserk
- **Postures:** stand, crouch, lie down; units can also climb onto objects. Crouching or lying hides you behind low cover and makes you harder to spot and hit.
- **Actions:** hide, throw obstacles, use heavier weapons found on the map (either squad can use them)
- **Vision:** fog of war; each unit has a vision cone; walls block sight
- **Noise:** units react to sounds such as gunfire
- **Destruction:** some objects can be smashed, not all
- **Hits:** chance-based, like Fallout. Aimed shots at head or legs depend on the character's skill.
- **Damage:** HP plus armour; unarmoured body parts take full damage
- **Friendly fire:** on
- **Death:** permanent

## Match rules

The attacking squad must free a chained captive (an NPC woman) and drive her away by car within 20 minutes; the defenders must stop them. Squads swap roles each round.

**The captive and the chain**

- She is an NPC chained to one squad member and walks with them.
- The chained unit can still fight.
- Taking the chain is a "grab chain" action that takes some time; either squad can do it, so defenders can recapture her.
- If the chain holder dies, the chain stays on her and she stays where she is until someone grabs it.
- She can be hit, including by friendly fire.

**The car**

- It spawns in a different place each match and is ready to drive.
- Defenders can block it.

**Outcomes**

| Event | Result |
| --- | --- |
| Attackers drive her away | Attackers win |
| 20 minutes pass without an escape | Defenders win |
| One squad kills the whole other squad | Killer squad wins |
| She is killed | The squad that killed her loses |

**Rounds.** Two rounds with sides swapped; at 1–1 a third round decides it. Attackers can win faster because they don't need to hold out for 20 minutes.

## Tech

Build it in Godot 4: it's free, strong at 2D isometric, has hex tile maps built in, and supports host-and-join multiplayer out of the box.

- **Art:** 2D isometric sprites, in the style of Fallout 2
- **Networking:** one player hosts, the other joins by IP. Run the simulation on the host so both players see the same result.
- **AI:** for testing only. It gives the same orders and stances a player can, so it reuses the player controls.
- **Alternatives considered:** Unity (more tutorials, heavier), GameMaker (good 2D, harder online play), Unreal (overkill for 2D)

## MVP scope and build order

The first playable version is one map, two squads of the 5 classes, and the escort mode. Build it in this order, getting each step playable before starting the next:

1. Hex map with movement, walls and cover, one unit, offline
2. Vision cones, fog of war and auto-shooting with hit chance
3. All 5 classes, posture (crouch, lie down) and stances
4. Test AI that uses the same orders and stances
5. Captive, chain, car and win conditions
6. Host-and-join online play
7. Noise, the dog and cat, friendly fire, aimed shots
8. Random ammo spots, found heavy weapons, smashable objects
9. Art and story pass

## Open questions

- [ ] What do the dog and cat actually do, besides making more or less noise?
- [ ] Does each squad keep its animal when roles swap?
- [ ] How long does "grab chain" take? Does the chained unit move or fight slower?
- [ ] Do the defenders know where the car is?
- [ ] What heavy weapons are on the map, and where?
- [ ] Story: Dick's anarchist collapse, the loss-of-care idea, or a blend?
- [ ] Risk: online play is step 6, but it is hard to add late. Write the game from step 2 so the host runs the simulation.

## Decisions made in the build (Nov 28, 2026)

These answer some open questions above; change them if you disagree.

- **Dog and cat:** the dog stays with Blue and the cat with Red when roles swap. The dog barks at enemies it sees, revealing them to its squad for 3 s while giving away its own position; it bites hard. The cat is hard to spot, silent and far-sighted, but barely fights.
- **Grab chain:** takes 2.5 s; moving or being hit cancels it. The chain holder moves at 75% speed and can still fight.
- **Car:** visible to both sides.
- **Heavy weapon:** one machine gun at a random spot each round; any human picks it up with E.
- **Doors:** four closed doors on the map. Melee smashes one in 2 s; grenades blow them open.
- **Online:** host-and-join over UDP port 7777, built in from the start; the host runs the simulation.
