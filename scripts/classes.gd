extends RefCounted
## Class stats. Tweak numbers here to balance the game.
## range is in hexes, rate is seconds between shots, noise is how far (hexes) a shot is heard,
## area > 0 makes it explosive (blast radius in hexes).

const CLASSES := {
	"melee": {
		"letter": "M", "hp": 120.0, "armor": 3, "speed": 100.0, "vision": 8, "skill": 0.5,
		"weapon": {"name": "Machete", "range": 1.3, "damage": 35.0, "accuracy": 0.85, "rate": 0.9,
			"ammo": -1, "noise": 2, "area": 0.0, "falloff": false, "melee": true},
	},
	"shotgun": {
		"letter": "S", "hp": 100.0, "armor": 4, "speed": 85.0, "vision": 8, "skill": 0.4,
		"weapon": {"name": "Shotgun", "range": 4.5, "damage": 45.0, "accuracy": 0.8, "rate": 1.4,
			"ammo": 24, "noise": 12, "area": 0.0, "falloff": true, "melee": false},
	},
	"pistol": {
		"letter": "P", "hp": 90.0, "armor": 1, "speed": 115.0, "vision": 9, "skill": 0.6,
		"weapon": {"name": "Pistol", "range": 7.0, "damage": 16.0, "accuracy": 0.72, "rate": 0.6,
			"ammo": 60, "noise": 8, "area": 0.0, "falloff": false, "melee": false},
	},
	"explosives": {
		"letter": "E", "hp": 100.0, "armor": 3, "speed": 85.0, "vision": 8, "skill": 0.4,
		"weapon": {"name": "Grenade launcher", "range": 8.0, "damage": 40.0, "accuracy": 0.55, "rate": 3.0,
			"ammo": 8, "noise": 16, "area": 1.6, "falloff": false, "melee": false},
	},
	"rifle": {
		"letter": "R", "hp": 90.0, "armor": 2, "speed": 85.0, "vision": 12, "skill": 0.8,
		"weapon": {"name": "Rifle", "range": 12.0, "damage": 38.0, "accuracy": 0.8, "rate": 2.2,
			"ammo": 20, "noise": 16, "area": 0.0, "falloff": false, "melee": false},
	},
	# Animals: the blue squad has the dog, the red squad the cat.
	# The dog barks at enemies it sees, revealing them to its squad (and itself to everyone nearby).
	# The cat is hard to spot and almost silent: a scout.
	"dog": {
		"letter": "D", "hp": 70.0, "armor": 0, "speed": 140.0, "vision": 10, "skill": 0.5, "animal": true,
		"weapon": {"name": "Bite", "range": 1.2, "damage": 22.0, "accuracy": 0.8, "rate": 0.8,
			"ammo": -1, "noise": 6, "area": 0.0, "falloff": false, "melee": true},
	},
	"cat": {
		"letter": "K", "hp": 45.0, "armor": 0, "speed": 135.0, "vision": 12, "skill": 0.5, "animal": true,
		"weapon": {"name": "Claws", "range": 1.1, "damage": 9.0, "accuracy": 0.75, "rate": 0.9,
			"ammo": -1, "noise": 0, "area": 0.0, "falloff": false, "melee": true},
	},
}

## Heavy weapon lying somewhere on the map. Any human can pick it up with E.
const MACHINEGUN := {"name": "Machine gun", "range": 9.0, "damage": 20.0, "accuracy": 0.6, "rate": 0.18,
	"ammo": 120, "noise": 18, "area": 0.0, "falloff": false, "melee": false}
