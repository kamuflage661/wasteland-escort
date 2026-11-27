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
}
