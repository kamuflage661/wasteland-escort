# Wasteland Escort for OpenRA (Red Alert)

An experiment: the escort mode as a custom map for [OpenRA](https://www.openra.net)'s Red Alert, with Red Alert's graphics, sounds and netcode. It's a single map file. No mod install and no compiling needed.

![Map overview](overview.png)

## Install

1. Install OpenRA (release-20250330) from openra.net and start **Red Alert** once. Let it download the game content: it fetches Red Alert's original freeware files.
2. Copy `wasteland-escort.oramap` into your maps folder:
   - **Windows:** `%APPDATA%\OpenRA\maps\ra\release-20250330\`
   - **Linux:** `~/.config/openra/maps/ra/release-20250330/` (older installs: `~/.openra/maps/ra/release-20250330/`)
   - **macOS:** `~/Library/Application Support/OpenRA/maps/ra/release-20250330/`
3. In OpenRA: **Multiplayer → Create Server** (or **Skirmish**), choose the map **Wasteland Escort**. Your friend needs the same file.

## How to play

- **Roles come from the spawn point.** Whoever starts in the **west** attacks, and whoever starts next to the **concrete jail** defends. Pick spawns in the lobby, and swap them for round two.
- **Attackers:** get an infantry soldier next to the captive and **stay there for 3 seconds** with no defender nearby. You then hold her chain, and she follows that soldier. Walk her to the **escape car**, a jeep at one of four random corners/edges.
- **Defenders:** hold out for **20 minutes**, or wipe out the attackers. If the chain holder dies she stays put, and either side can take her by standing next to her.
- **Whoever kills the captive loses.** Watch grenades, flamers and the exploding barrels.
- **Squad per player:** rifleman (E1), grenadier (E2), flamethrower (E4), spy with a silenced pistol (can disguise as the enemy), medic (heals), attack dog. No base building and no money.
- **Bots:** add **Escort AI** to an empty slot to play alone. It follows the escort rules (the stock AIs would try to build a base).

## Compared with the Godot version

OpenRA gives you: Red Alert's art, sounds and voices, proven online play, replays and spectators. Red Alert infantry already take cover (go prone) under fire.

Not here: hexes, the isometric view, crouch/prone orders, aimed hit locations, vision cones, the dog's bark reveal, the cat, ammo pickups and the machine gun. Those need C# code inside OpenRA.

**Legal note:** Red Alert's graphics and sounds belong to EA. OpenRA downloads them from the freeware release, and this map doesn't include them. That's fine for playing with friends, but a public release of the game would need the Godot version's own art.

## Files

- `make_map.py`: builds the map (terrain, jail, ruined town, cover, spawns, car spots). Run `python3 openra/make_map.py`.
- `map/rules.yaml`: game rules (starting squad, no economy, captive, escape car, Escort AI).
- `map/escort.lua`: the escort mode: chain, escape, timer, win conditions, bot behaviour.

Checked with OpenRA's own validator (`OpenRA.Utility ra --check-yaml`), and the Lua logic was played through test matches against a stand-in for OpenRA's scripting API. It hasn't been played in a real OpenRA game yet: send me anything odd you see.
