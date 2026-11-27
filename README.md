# Wasteland Escort: prototype

A first playable version of the design doc: one hex map, two 5-unit squads, the escort mode, and an AI opponent for testing. Everything is drawn in code (no art yet), so the project runs as soon as you open it.

## Run it

1. Install Godot 4.3 or newer (the standard version, not .NET) from godotengine.org.
2. Open Godot, click **Import**, and select `project.godot` in this folder.
3. Press **F5** (Run Project).

## Rules in this build

- You are blue, the AI is red. Round 1 you attack, round 2 you defend, and a third round decides a 1:1 tie.
- Attackers: get a unit next to the captive (white figure in the jail), press **G** to take the chain (2.5 s, cancelled by moving or being hit), then drag her to the **CAR** (teal hex; its spot changes every round).
- Defenders win if 20 minutes pass. Killing the whole other squad also wins. Killing the captive loses the round for the side that killed her.
- If the chain holder dies, she stays where she is until someone grabs the chain. Either side can grab it.
- Units shoot on their own once they spot an enemy. Hit chance drops with distance, cover, crouching or lying down, and shooting on the move.
- Hits roll head, legs or torso. Armour only protects the torso. Head hits do double damage, and leg hits slow the unit down.
- Missed shots can hit anyone near the line of fire, including your own units and the captive. Grenades hurt everyone in the blast.
- Shots make noise. Enemies turn toward it, and red rings show you where enemy shots came from.

## Controls

| Input | Action |
| --- | --- |
| Left click / drag | Select units (Shift adds) |
| Right click | Move selected units |
| 1–5 | Select melee / shotgun / pistol / explosives / rifle |
| Ctrl+A | Select all |
| X / C / V | Stand / crouch / lie down |
| D / P / B | Stance: defend / patrol / berserk |
| G | Grab the captive's chain |
| S | Stop |
| Arrows, mouse wheel | Move camera, zoom |
| F1 | Toggle fog of war (debug) |
| Esc | Pause (debug) |
| Enter | Next round |

**Stances:** *Defend* holds position and shoots. *Patrol* walks back and forth along the last move order. *Berserk* chases any enemy it sees.

## Where things live

- `scripts/classes.gd`: class stats (HP, armour, weapons). Change these to balance the game.
- `scripts/hex_map.gd`: map layout, line of sight, pathfinding.
- `scripts/main.gd`: rules, combat, input, drawing, HUD.
- `scripts/ai.gd`: the test opponent.
- `MATCH_TIME` at the top of `main.gd`: set it to 300 for quick 5-minute tests.

## Not in this build yet

Online host and join, the dog and cat, ammo pickups, found heavy weapons, smashing doors, throwing obstacles, climbing onto objects, real sprites, and story.
