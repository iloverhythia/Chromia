extends Reference

# Siamese Dungeon: a secret.
#
# One of the Settings pages has a very small, nearly invisible face in a
# corner (SdDoor.gd). Clicking it drops a bomb on the menu (SdNuke.gd) and
# when the cloud clears you are standing in a stone hall: Siamese Dungeon
# (SdGame.gd runs it, SdHub.gd is the hall). The face floats there on a pair of
# wings and explains: five locks, five keis (spelt keis), hidden all around
# the game. Five portals lead to Mercury, Venus, Mars, Uranus and Jupiter
# (SdPlanet.gd): you have a pistol, each world is twelve stages of enemies
# (SdEnemy.gd: all of them are the picture enemy.png) and then a boss
# (SdBoss.gd: the pictures boss1..4, and on Jupiter Siamese himself) that
# holds that world's kei. A world is about an hour, five about five hours. With all five keis the locks can
# be opened. What is behind them is nothing, and you are told you wasted your
# time.
#
# Nothing here uses the physics engine: the ground is flat, walls and rocks
# are circles and boxes that are checked by hand, shots are worked out as
# lines. So the whole game can be stepped without drawing (step(dt)), which is
# how its length was measured: a pretend player that aims like a person plays
# every world through (see the test notes in SdGame.gd).
#
# Kills pay Jarvis coins (COINS). A stall in the hall (SdHub.gd, the window is
# in SdHud.gd) sells twenty guns (GUNS) and avatars (AVATARS, built from plain
# shapes in SdGear.gd). Each stage has its own mix of enemy kinds (STAGE_MIX).
# A sixth portal is endless mode (ENDLESS): waves until you fall. Other
# players in the same place are seen walking about and shooting (SdNet.gd):
# no lobbies, one place for everybody, and the same enemies for everybody there (one game runs them: SdNet).
#
# Progress is kept in user://siamese_dungeon.json (coins, what was bought, and
# the stage and wave each world was left at). In VR you stand in it (SdVr.gd);
# on phones it has touch controls (SdHud.gd).

const DIR := "res://scripts/siamese/"
const SAVE := "user://siamese_dungeon.json"
# the noise the keis (the enemies) make, over and over
const KEI_SOUND := "res://assets/sfx/siamese_keis.ogg"
# everything in the dungeon is heard through this bus: its own volume (the pause window's Settings)
const BUS := "Siamese"

# The dungeon's bus, made the first time it is asked for. `volume` 0..1 sets
# how loud it is; left out, a new bus takes the volume of the saved game.
static func bus(volume: float = -1.0) -> String:
	var i := AudioServer.get_bus_index(BUS)
	if i < 0:
		AudioServer.add_bus()
		i = AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(i, BUS)
		AudioServer.set_bus_send(i, "Master")
		if volume < 0.0:
			volume = 1.0
			var f := File.new()
			if f.file_exists(SAVE) and f.open(SAVE, File.READ) == OK:
				var v = parse_json(f.get_as_text())
				f.close()
				if v is Dictionary:
					volume = clamp(float(v.get("vol", 1.0)), 0.0, 1.0)
	if volume >= 0.0:
		AudioServer.set_bus_volume_db(i, linear2db(max(volume, 0.0001)))
		AudioServer.set_bus_mute(i, volume <= 0.001)
	return BUS
const STAGES := 12
const G := 24.0 # how fast things fall where gravity is 1

# which Settings page the door is on (the page's name in prefabs/menu/settings_page.tscn)
const DOOR_PAGES := ["Replays & Misc"]

const KINDS := {
	"grunt": {"ai": "chase", "hp": 42, "spd": 4.2, "dmg": 7, "r": 0.55, "h": 1.5, "shape": "capsule"},
	"runner": {"ai": "zig", "hp": 22, "spd": 6.5, "dmg": 5, "r": 0.42, "h": 1.0, "shape": "prism"},
	"spitter": {"ai": "shoot", "hp": 34, "spd": 3.2, "dmg": 6, "r": 0.55, "h": 1.4, "shape": "sphere", "shot": 13.0, "cd": 2.6},
	"floater": {"ai": "fly", "hp": 26, "spd": 5.0, "dmg": 5, "r": 0.55, "h": 1.0, "shape": "saucer", "shot": 15.0, "cd": 3.0},
	"bomber": {"ai": "bomb", "hp": 24, "spd": 5.8, "dmg": 17, "r": 0.5, "h": 1.0, "shape": "ball"},
	"brute": {"ai": "brute", "hp": 230, "spd": 2.6, "dmg": 20, "r": 1.0, "h": 2.6, "shape": "cube"},
	"splitter": {"ai": "chase", "hp": 64, "spd": 3.7, "dmg": 6, "r": 0.72, "h": 1.5, "shape": "blob", "split": "mite", "n": 2},
	"mite": {"ai": "zig", "hp": 12, "spd": 5.4, "dmg": 2, "r": 0.32, "h": 0.6, "shape": "sphere"},
	"sniper": {"ai": "snipe", "hp": 30, "spd": 2.4, "dmg": 11, "r": 0.5, "h": 1.9, "shape": "tall", "shot": 30.0, "cd": 4.6},
	"charger": {"ai": "charge", "hp": 52, "spd": 4.4, "dmg": 10, "r": 0.6, "h": 1.5},
	"mortar": {"ai": "lob", "hp": 36, "spd": 3.0, "dmg": 11, "r": 0.6, "h": 1.3, "cd": 3.8},
	"blinker": {"ai": "blink", "hp": 30, "spd": 4.6, "dmg": 7, "r": 0.5, "h": 1.4},
	"healer": {"ai": "heal", "hp": 40, "spd": 3.4, "dmg": 0, "r": 0.5, "h": 1.5},
}

# Jarvis coins for a kill, by kind (more on the harder worlds, see SdPlanet.coins_for)
const COINS := {"grunt": 3, "runner": 2, "spitter": 4, "floater": 4, "bomber": 3, "brute": 15, "splitter": 5, "mite": 1,
	"sniper": 6, "charger": 5, "mortar": 6, "blinker": 5, "healer": 8}

# what they are called on the screen (more than one of them)
const KIND_NAMES := {"grunt": "grunts", "runner": "runners", "spitter": "spitters", "floater": "floaters", "bomber": "bombers",
	"brute": "brutes", "splitter": "splitters", "mite": "mites", "sniper": "snipers", "charger": "chargers", "mortar": "mortars",
	"blinker": "blinkers", "healer": "healers"}

# Which kinds each of the twelve stages has: no two stages the same. From the
# fourth stage on a world adds its own kind (NATIVE) to the mix.
const STAGE_MIX := [
	["grunt", "runner"],
	["runner", "spitter"],
	["grunt", "bomber"],
	["charger", "spitter"],
	["floater", "runner"],
	["splitter", "grunt", "brute"],
	["blinker", "mortar"],
	["sniper", "bomber", "grunt"],
	["healer", "charger", "floater"],
	["mortar", "splitter", "sniper"],
	["blinker", "healer", "runner", "brute"],
	["charger", "bomber", "floater", "mortar", "brute"],
]
const NATIVE := ["bomber", "splitter", "sniper", "floater", "blinker"]

# The guns of the shop, cheapest first. The first one is free and is what
# everyone starts with.
#   dmg      of one shot (of one pellet when there are `pellets`)
#   gap      seconds between shots; mag / reload: bullets and seconds to refill
#   spread   how far off the line a shot can go (radians)
#   pierce   how many things one shot goes through after the first
#   burst    shots let go on one pull
#   range    how far it reaches (220 when not said)
#   proj     it throws something that flies (at this speed) and bursts: boom is
#            how wide, grav how much it drops
#   look     what the model is made of: [body length, barrel length, barrel
#            thickness, how many barrels, stock, magazine (0 none, 1 box, 2
#            drum), scope, body colour, second colour]
const GUNS := [
	{"id": "pistol", "name": "PISTOL", "price": 0, "dmg": 14.0, "gap": 0.19, "mag": 12, "reload": 1.0,
		"desc": "The one you were given.", "look": [0.2, 0.05, 0.016, 1, false, 0, false, Color("9aa0ad"), Color("3a2a1e")]},
	{"id": "revolver", "name": "REVOLVER", "price": 200, "dmg": 40.0, "gap": 0.4, "mag": 6, "reload": 1.3, "kick": 1.7,
		"desc": "Six slow, heavy shots.", "look": [0.16, 0.14, 0.02, 1, false, 2, false, Color("c9ccd4"), Color("5a3a22")]},
	{"id": "smg", "name": "SMG", "price": 400, "dmg": 8.0, "gap": 0.075, "mag": 30, "reload": 1.3, "spread": 0.03, "kick": 0.5,
		"desc": "Small bullets, a lot of them.", "look": [0.26, 0.08, 0.016, 1, false, 1, false, Color("2a2c33"), Color("55585f")]},
	{"id": "shotgun", "name": "SHOTGUN", "price": 650, "dmg": 9.0, "pellets": 8, "spread": 0.085, "gap": 0.75, "mag": 6, "reload": 1.8, "range": 45.0, "kick": 2.0,
		"desc": "Eight pellets a shot. Stand close.", "look": [0.3, 0.3, 0.024, 1, true, 0, false, Color("3a3d46"), Color("6a4326")]},
	{"id": "burst", "name": "BURST RIFLE", "price": 900, "dmg": 16.0, "burst": 3, "gap": 0.42, "mag": 24, "reload": 1.4, "spread": 0.008,
		"desc": "Three shots on every pull.", "look": [0.34, 0.2, 0.016, 1, true, 1, false, Color("4a5a3a"), Color("22252a")]},
	{"id": "dual", "name": "DUAL PISTOLS", "price": 1200, "dmg": 15.0, "gap": 0.11, "mag": 24, "reload": 1.5, "dual": true,
		"desc": "One in each hand.", "look": [0.2, 0.05, 0.016, 1, false, 0, false, Color("d9a93a"), Color("22252a")]},
	{"id": "ar", "name": "ASSAULT RIFLE", "price": 1600, "dmg": 14.0, "gap": 0.1, "mag": 30, "reload": 1.5, "spread": 0.014, "kick": 0.6,
		"desc": "Good at everything.", "look": [0.36, 0.22, 0.018, 1, true, 1, false, Color("2a2c33"), Color("6a4326")]},
	{"id": "double", "name": "DOUBLE BARREL", "price": 2000, "dmg": 12.0, "pellets": 10, "spread": 0.11, "gap": 0.3, "mag": 2, "reload": 1.5, "range": 40.0, "kick": 2.5,
		"desc": "Two shots. Both of them hurt.", "look": [0.22, 0.34, 0.022, 2, true, 0, false, Color("55585f"), Color("7a4a26")]},
	{"id": "marksman", "name": "MARKSMAN RIFLE", "price": 2500, "dmg": 60.0, "gap": 0.4, "mag": 10, "reload": 1.6, "pierce": 1, "kick": 1.4,
		"desc": "Goes through one and hits the next.", "look": [0.38, 0.32, 0.016, 1, true, 1, true, Color("6a5a3a"), Color("22252a")]},
	{"id": "crossbow", "name": "CROSSBOW", "price": 3000, "dmg": 150.0, "gap": 0.9, "mag": 5, "reload": 1.6, "pierce": 3, "bow": true,
		"desc": "A bolt through four of them.", "look": [0.34, 0.16, 0.012, 1, true, 0, false, Color("5a3a22"), Color("9aa0ad")]},
	{"id": "lmg", "name": "LMG", "price": 3600, "dmg": 15.0, "gap": 0.085, "mag": 80, "reload": 2.8, "spread": 0.028, "kick": 0.7,
		"desc": "Eighty rounds before it stops.", "look": [0.42, 0.28, 0.022, 1, true, 2, false, Color("3a4030"), Color("22252a")]},
	{"id": "autoshot", "name": "AUTO SHOTGUN", "price": 4300, "dmg": 8.0, "pellets": 8, "spread": 0.09, "gap": 0.28, "mag": 10, "reload": 2.2, "range": 45.0, "kick": 1.5,
		"desc": "A shotgun that does not wait.", "look": [0.36, 0.26, 0.026, 1, true, 2, false, Color("22252a"), Color("b33a2a")]},
	{"id": "sniper", "name": "SNIPER RIFLE", "price": 5000, "dmg": 220.0, "gap": 1.0, "mag": 5, "reload": 2.0, "pierce": 2, "kick": 2.6,
		"desc": "One shot, one very large hole.", "look": [0.42, 0.5, 0.016, 1, true, 1, true, Color("2e3a2a"), Color("15161a")]},
	{"id": "grenade", "name": "GRENADE LAUNCHER", "price": 6000, "dmg": 130.0, "gap": 0.7, "mag": 6, "reload": 2.2, "proj": 26.0, "grav": 1.0, "boom": 4.5, "kick": 1.8,
		"desc": "Lobs a grenade. Everything near it is hit.", "look": [0.3, 0.22, 0.05, 1, true, 2, false, Color("4a5a3a"), Color("22252a")]},
	{"id": "flame", "name": "FLAMETHROWER", "price": 7000, "dmg": 9.0, "gap": 0.04, "mag": 150, "reload": 2.5, "range": 13.0, "pierce": 4, "spread": 0.06, "flame": true, "kick": 0.15,
		"desc": "Short reach. Burns through a whole crowd.", "look": [0.36, 0.26, 0.03, 1, false, 2, false, Color("b33a2a"), Color("d9a93a")]},
	{"id": "laser", "name": "LASER RIFLE", "price": 8200, "dmg": 12.0, "gap": 0.05, "mag": 100, "reload": 2.0, "beam": Color(0.3, 1.0, 0.5), "kick": 0.1,
		"desc": "A line of light that never misses.", "look": [0.4, 0.2, 0.02, 1, true, 0, false, Color("e9e6df"), Color("2aff8a")]},
	{"id": "minigun", "name": "MINIGUN", "price": 9500, "dmg": 11.0, "gap": 0.035, "mag": 250, "reload": 3.5, "spread": 0.04, "kick": 0.4,
		"desc": "Six barrels going round.", "look": [0.3, 0.42, 0.014, 6, false, 2, false, Color("55585f"), Color("22252a")]},
	{"id": "rocket", "name": "ROCKET LAUNCHER", "price": 11000, "dmg": 320.0, "gap": 1.0, "mag": 4, "reload": 2.6, "proj": 34.0, "grav": 0.0, "boom": 5.5, "kick": 2.8,
		"desc": "Flies straight and takes the wave with it.", "look": [0.5, 0.2, 0.07, 1, false, 0, true, Color("4a5a3a"), Color("b33a2a")]},
	{"id": "rail", "name": "RAILGUN", "price": 13000, "dmg": 450.0, "gap": 1.1, "mag": 4, "reload": 2.4, "pierce": 99, "beam": Color(0.4, 0.8, 1.0), "kick": 3.0,
		"desc": "Goes through everything in the line.", "look": [0.5, 0.44, 0.026, 2, true, 0, true, Color("2a3550"), Color("4ad0ff")]},
	{"id": "jarvis", "name": "JARVIS CANNON", "price": 20000, "dmg": 420.0, "gap": 0.55, "mag": 8, "reload": 2.6, "proj": 40.0, "grav": 0.0, "boom": 6.5, "coin": true, "kick": 2.2,
		"desc": "Fires Jarvis coins. They explode.", "look": [0.4, 0.2, 0.09, 1, true, 2, false, Color("d9a93a"), Color("fff0a0")]},
	# Eighty more, dearer and stronger one after the other: eight makes (IRON up to
	# SIAMESE), ten kinds of each. Their prices count on Breckens Upgrades' coin multiplier.
	{"id": "iron_pistol", "name": "IRON PISTOL", "price": 26000, "dmg": 80.6, "gap": 0.16, "mag": 14, "reload": 1.0,
		"desc": "A quick sidearm. Plain iron, built to last.", "look": [0.2, 0.06, 0.016, 1, false, 0, false, Color("6a6e78"), Color("2a2c33")]},
	{"id": "iron_smg", "name": "IRON SMG", "price": 28000, "dmg": 40.3, "gap": 0.07, "mag": 36, "reload": 1.2, "spread": 0.028, "kick": 0.5,
		"desc": "A hose of small bullets. Plain iron, built to last.", "look": [0.26, 0.09, 0.016, 1, false, 1, false, Color("6a6e78"), Color("2a2c33")]},
	{"id": "iron_scatter", "name": "IRON SCATTERGUN", "price": 30000, "dmg": 45.4, "pellets": 9, "gap": 0.6, "mag": 7, "reload": 1.7, "spread": 0.085, "range": 48.0, "kick": 2.0,
		"desc": "Nine pellets a shot. Stand close. Plain iron, built to last.", "look": [0.3, 0.3, 0.026, 1, true, 0, false, Color("6a6e78"), Color("2a2c33")]},
	{"id": "iron_carbine", "name": "IRON CARBINE", "price": 33000, "dmg": 57.9, "gap": 0.095, "mag": 32, "reload": 1.4, "spread": 0.012, "kick": 0.6,
		"desc": "Steady and fast. Plain iron, built to last.", "look": [0.36, 0.22, 0.018, 1, true, 1, false, Color("6a6e78"), Color("2a2c33")]},
	{"id": "iron_repeater", "name": "IRON REPEATER", "price": 35000, "dmg": 75.2, "burst": 3, "gap": 0.36, "mag": 27, "reload": 1.3, "spread": 0.008,
		"desc": "Three shots on every pull. Plain iron, built to last.", "look": [0.34, 0.24, 0.016, 1, true, 1, false, Color("6a6e78"), Color("2a2c33")]},
	{"id": "iron_crossbow", "name": "IRON CROSSBOW", "price": 38000, "dmg": 387.0, "gap": 0.8, "mag": 6, "reload": 1.5, "pierce": 3, "bow": true,
		"desc": "A bolt through four of them. Plain iron, built to last.", "look": [0.34, 0.16, 0.012, 1, true, 0, false, Color("6a6e78"), Color("2a2c33")]},
	{"id": "iron_rifle", "name": "IRON LONG RIFLE", "price": 41000, "dmg": 477.0, "gap": 0.9, "mag": 6, "reload": 1.9, "pierce": 2, "kick": 2.6,
		"desc": "One shot, through three of them. Plain iron, built to last.", "look": [0.42, 0.5, 0.016, 1, true, 1, true, Color("6a6e78"), Color("2a2c33")]},
	{"id": "iron_launcher", "name": "IRON LAUNCHER", "price": 45000, "dmg": 327.0, "gap": 0.8, "mag": 5, "reload": 2.2, "proj": 34.0, "grav": 0.0, "boom": 5.0, "kick": 2.4,
		"desc": "Flies straight and bursts wide. Plain iron, built to last.", "look": [0.46, 0.2, 0.065, 1, false, 0, true, Color("6a6e78"), Color("2a2c33")]},
	{"id": "iron_beam", "name": "IRON BEAM", "price": 48000, "dmg": 33.3, "gap": 0.05, "mag": 110, "reload": 1.9, "kick": 0.1, "beam": Color(1.0, 0.8, 0.5),
		"desc": "A line of light that never misses. Plain iron, built to last.", "look": [0.4, 0.2, 0.02, 1, true, 0, false, Color("6a6e78"), Color("2a2c33")]},
	{"id": "iron_chaingun", "name": "IRON CHAINGUN", "price": 52000, "dmg": 27.0, "gap": 0.034, "mag": 260, "reload": 3.2, "spread": 0.04, "kick": 0.4,
		"desc": "Six barrels going round. Plain iron, built to last.", "look": [0.3, 0.42, 0.014, 6, false, 2, false, Color("6a6e78"), Color("2a2c33")]},
	{"id": "venom_twins", "name": "VENOM TWINS", "price": 56000, "dmg": 70.5, "gap": 0.1, "mag": 28, "reload": 1.4, "dual": true,
		"desc": "One in each hand. Green, and it stings.", "look": [0.2, 0.06, 0.016, 1, false, 0, false, Color("3a7a2a"), Color("9aff3a")]},
	{"id": "venom_smg", "name": "VENOM SMG", "price": 61000, "dmg": 53.4, "gap": 0.07, "mag": 36, "reload": 1.2, "spread": 0.028, "kick": 0.5,
		"desc": "A hose of small bullets. Green, and it stings.", "look": [0.26, 0.09, 0.016, 1, false, 1, false, Color("3a7a2a"), Color("9aff3a")]},
	{"id": "venom_scatter", "name": "VENOM SCATTERGUN", "price": 66000, "dmg": 60.2, "pellets": 9, "gap": 0.6, "mag": 7, "reload": 1.7, "spread": 0.085, "range": 48.0, "kick": 2.0,
		"desc": "Nine pellets a shot. Stand close. Green, and it stings.", "look": [0.3, 0.3, 0.026, 2, true, 0, false, Color("3a7a2a"), Color("9aff3a")]},
	{"id": "venom_carbine", "name": "VENOM CARBINE", "price": 71000, "dmg": 76.7, "gap": 0.095, "mag": 32, "reload": 1.4, "spread": 0.012, "kick": 0.6,
		"desc": "Steady and fast. Green, and it stings.", "look": [0.36, 0.22, 0.018, 1, true, 1, false, Color("3a7a2a"), Color("9aff3a")]},
	{"id": "venom_repeater", "name": "VENOM REPEATER", "price": 77000, "dmg": 99.6, "burst": 3, "gap": 0.36, "mag": 27, "reload": 1.3, "spread": 0.008,
		"desc": "Three shots on every pull. Green, and it stings.", "look": [0.34, 0.24, 0.016, 1, true, 1, false, Color("3a7a2a"), Color("9aff3a")]},
	{"id": "venom_crossbow", "name": "VENOM CROSSBOW", "price": 83000, "dmg": 512.0, "gap": 0.8, "mag": 6, "reload": 1.5, "pierce": 3, "bow": true,
		"desc": "A bolt through four of them. Green, and it stings.", "look": [0.34, 0.16, 0.012, 1, true, 0, false, Color("3a7a2a"), Color("9aff3a")]},
	{"id": "venom_rifle", "name": "VENOM LONG RIFLE", "price": 90000, "dmg": 632.0, "gap": 0.9, "mag": 6, "reload": 1.9, "pierce": 2, "kick": 2.6,
		"desc": "One shot, through three of them. Green, and it stings.", "look": [0.42, 0.5, 0.016, 1, true, 1, true, Color("3a7a2a"), Color("9aff3a")]},
	{"id": "venom_launcher", "name": "VENOM LAUNCHER", "price": 97000, "dmg": 433.0, "gap": 0.8, "mag": 5, "reload": 2.2, "proj": 34.0, "grav": 0.0, "boom": 5.25, "kick": 2.4,
		"desc": "Flies straight and bursts wide. Green, and it stings.", "look": [0.46, 0.2, 0.065, 1, false, 0, true, Color("3a7a2a"), Color("9aff3a")]},
	{"id": "venom_burner", "name": "VENOM BURNER", "price": 110000, "dmg": 27.9, "gap": 0.04, "mag": 160, "reload": 2.4, "spread": 0.06, "range": 15.0, "pierce": 4, "kick": 0.15, "flame": true,
		"desc": "Short reach. Burns a whole crowd. Green, and it stings.", "look": [0.36, 0.26, 0.03, 1, false, 2, false, Color("3a7a2a"), Color("9aff3a")]},
	{"id": "venom_chaingun", "name": "VENOM CHAINGUN", "price": 120000, "dmg": 35.7, "gap": 0.034, "mag": 260, "reload": 3.2, "spread": 0.04, "kick": 0.4,
		"desc": "Six barrels going round. Green, and it stings.", "look": [0.3, 0.42, 0.014, 6, false, 2, false, Color("3a7a2a"), Color("9aff3a")]},
	{"id": "frost_pistol", "name": "FROST PISTOL", "price": 130000, "dmg": 141.0, "gap": 0.16, "mag": 14, "reload": 1.0,
		"desc": "A quick sidearm. Cold to hold.", "look": [0.2, 0.06, 0.016, 1, false, 0, false, Color("cfe8ff"), Color("4ab8ff")]},
	{"id": "frost_smg", "name": "FROST SMG", "price": 140000, "dmg": 70.7, "gap": 0.07, "mag": 36, "reload": 1.2, "spread": 0.028, "kick": 0.5,
		"desc": "A hose of small bullets. Cold to hold.", "look": [0.26, 0.09, 0.016, 1, false, 1, false, Color("cfe8ff"), Color("4ab8ff")]},
	{"id": "frost_scatter", "name": "FROST SCATTERGUN", "price": 150000, "dmg": 79.7, "pellets": 9, "gap": 0.6, "mag": 7, "reload": 1.7, "spread": 0.085, "range": 48.0, "kick": 2.0,
		"desc": "Nine pellets a shot. Stand close. Cold to hold.", "look": [0.3, 0.3, 0.026, 1, true, 0, false, Color("cfe8ff"), Color("4ab8ff")]},
	{"id": "frost_carbine", "name": "FROST CARBINE", "price": 160000, "dmg": 102.0, "gap": 0.095, "mag": 32, "reload": 1.4, "spread": 0.012, "kick": 0.6,
		"desc": "Steady and fast. Cold to hold.", "look": [0.36, 0.22, 0.018, 1, true, 1, false, Color("cfe8ff"), Color("4ab8ff")]},
	{"id": "frost_repeater", "name": "FROST REPEATER", "price": 170000, "dmg": 132.0, "burst": 3, "gap": 0.36, "mag": 27, "reload": 1.3, "spread": 0.008,
		"desc": "Three shots on every pull. Cold to hold.", "look": [0.34, 0.24, 0.016, 1, true, 1, false, Color("cfe8ff"), Color("4ab8ff")]},
	{"id": "frost_crossbow", "name": "FROST CROSSBOW", "price": 180000, "dmg": 678.0, "gap": 0.8, "mag": 6, "reload": 1.5, "pierce": 3, "bow": true,
		"desc": "A bolt through four of them. Cold to hold.", "look": [0.34, 0.16, 0.012, 1, true, 0, false, Color("cfe8ff"), Color("4ab8ff")]},
	{"id": "frost_rifle", "name": "FROST LONG RIFLE", "price": 200000, "dmg": 837.0, "gap": 0.9, "mag": 6, "reload": 1.9, "pierce": 2, "kick": 2.6,
		"desc": "One shot, through three of them. Cold to hold.", "look": [0.42, 0.5, 0.016, 1, true, 1, true, Color("cfe8ff"), Color("4ab8ff")]},
	{"id": "frost_launcher", "name": "FROST LAUNCHER", "price": 210000, "dmg": 574.0, "gap": 0.8, "mag": 5, "reload": 2.2, "proj": 34.0, "grav": 0.0, "boom": 5.5, "kick": 2.4,
		"desc": "Flies straight and bursts wide. Cold to hold.", "look": [0.46, 0.2, 0.065, 1, false, 0, true, Color("cfe8ff"), Color("4ab8ff")]},
	{"id": "frost_beam", "name": "FROST BEAM", "price": 230000, "dmg": 58.4, "gap": 0.05, "mag": 110, "reload": 1.9, "kick": 0.1, "beam": Color(0.5, 0.85, 1.0),
		"desc": "A line of light that never misses. Cold to hold.", "look": [0.4, 0.2, 0.02, 1, true, 0, false, Color("cfe8ff"), Color("4ab8ff")]},
	{"id": "frost_chaingun", "name": "FROST CHAINGUN", "price": 250000, "dmg": 47.3, "gap": 0.034, "mag": 260, "reload": 3.2, "spread": 0.04, "kick": 0.4,
		"desc": "Six barrels going round. Cold to hold.", "look": [0.3, 0.42, 0.014, 6, false, 2, false, Color("cfe8ff"), Color("4ab8ff")]},
	{"id": "ember_twins", "name": "EMBER TWINS", "price": 270000, "dmg": 124.0, "gap": 0.1, "mag": 28, "reload": 1.4, "dual": true,
		"desc": "One in each hand. Still glowing from the forge.", "look": [0.2, 0.06, 0.016, 1, false, 0, false, Color("8a2a16"), Color("ff8a2a")]},
	{"id": "ember_smg", "name": "EMBER SMG", "price": 290000, "dmg": 93.7, "gap": 0.07, "mag": 36, "reload": 1.2, "spread": 0.028, "kick": 0.5,
		"desc": "A hose of small bullets. Still glowing from the forge.", "look": [0.26, 0.09, 0.016, 1, false, 1, false, Color("8a2a16"), Color("ff8a2a")]},
	{"id": "ember_scatter", "name": "EMBER SCATTERGUN", "price": 310000, "dmg": 106.0, "pellets": 9, "gap": 0.6, "mag": 7, "reload": 1.7, "spread": 0.085, "range": 48.0, "kick": 2.0,
		"desc": "Nine pellets a shot. Stand close. Still glowing from the forge.", "look": [0.3, 0.3, 0.026, 2, true, 0, false, Color("8a2a16"), Color("ff8a2a")]},
	{"id": "ember_carbine", "name": "EMBER CARBINE", "price": 340000, "dmg": 134.0, "gap": 0.095, "mag": 32, "reload": 1.4, "spread": 0.012, "kick": 0.6,
		"desc": "Steady and fast. Still glowing from the forge.", "look": [0.36, 0.22, 0.018, 1, true, 1, false, Color("8a2a16"), Color("ff8a2a")]},
	{"id": "ember_repeater", "name": "EMBER REPEATER", "price": 360000, "dmg": 175.0, "burst": 3, "gap": 0.36, "mag": 27, "reload": 1.3, "spread": 0.008,
		"desc": "Three shots on every pull. Still glowing from the forge.", "look": [0.34, 0.24, 0.016, 1, true, 1, false, Color("8a2a16"), Color("ff8a2a")]},
	{"id": "ember_crossbow", "name": "EMBER CROSSBOW", "price": 390000, "dmg": 898.0, "gap": 0.8, "mag": 6, "reload": 1.5, "pierce": 3, "bow": true,
		"desc": "A bolt through four of them. Still glowing from the forge.", "look": [0.34, 0.16, 0.012, 1, true, 0, false, Color("8a2a16"), Color("ff8a2a")]},
	{"id": "ember_rifle", "name": "EMBER LONG RIFLE", "price": 420000, "dmg": 1109.0, "gap": 0.9, "mag": 6, "reload": 1.9, "pierce": 2, "kick": 2.6,
		"desc": "One shot, through three of them. Still glowing from the forge.", "look": [0.42, 0.5, 0.016, 1, true, 1, true, Color("8a2a16"), Color("ff8a2a")]},
	{"id": "ember_launcher", "name": "EMBER LAUNCHER", "price": 460000, "dmg": 760.0, "gap": 0.8, "mag": 5, "reload": 2.2, "proj": 34.0, "grav": 0.0, "boom": 5.75, "kick": 2.4,
		"desc": "Flies straight and bursts wide. Still glowing from the forge.", "look": [0.46, 0.2, 0.065, 1, false, 0, true, Color("8a2a16"), Color("ff8a2a")]},
	{"id": "ember_burner", "name": "EMBER BURNER", "price": 500000, "dmg": 48.9, "gap": 0.04, "mag": 160, "reload": 2.4, "spread": 0.06, "range": 17.0, "pierce": 4, "kick": 0.15, "flame": true,
		"desc": "Short reach. Burns a whole crowd. Still glowing from the forge.", "look": [0.36, 0.26, 0.03, 1, false, 2, false, Color("8a2a16"), Color("ff8a2a")]},
	{"id": "ember_chaingun", "name": "EMBER CHAINGUN", "price": 540000, "dmg": 62.7, "gap": 0.034, "mag": 260, "reload": 3.2, "spread": 0.04, "kick": 0.4,
		"desc": "Six barrels going round. Still glowing from the forge.", "look": [0.3, 0.42, 0.014, 6, false, 2, false, Color("8a2a16"), Color("ff8a2a")]},
	{"id": "storm_pistol", "name": "STORM PISTOL", "price": 580000, "dmg": 248.0, "gap": 0.16, "mag": 14, "reload": 1.0,
		"desc": "A quick sidearm. It hums before it fires.", "look": [0.2, 0.06, 0.016, 1, false, 0, false, Color("2a3550"), Color("ffe94a")]},
	{"id": "storm_smg", "name": "STORM SMG", "price": 630000, "dmg": 124.0, "gap": 0.07, "mag": 36, "reload": 1.2, "spread": 0.028, "kick": 0.5,
		"desc": "A hose of small bullets. It hums before it fires.", "look": [0.26, 0.09, 0.016, 1, false, 1, false, Color("2a3550"), Color("ffe94a")]},
	{"id": "storm_scatter", "name": "STORM SCATTERGUN", "price": 680000, "dmg": 140.0, "pellets": 9, "gap": 0.6, "mag": 7, "reload": 1.7, "spread": 0.085, "range": 48.0, "kick": 2.0,
		"desc": "Nine pellets a shot. Stand close. It hums before it fires.", "look": [0.3, 0.3, 0.026, 1, true, 0, false, Color("2a3550"), Color("ffe94a")]},
	{"id": "storm_carbine", "name": "STORM CARBINE", "price": 730000, "dmg": 178.0, "gap": 0.095, "mag": 32, "reload": 1.4, "spread": 0.012, "kick": 0.6,
		"desc": "Steady and fast. It hums before it fires.", "look": [0.36, 0.22, 0.018, 1, true, 1, false, Color("2a3550"), Color("ffe94a")]},
	{"id": "storm_repeater", "name": "STORM REPEATER", "price": 790000, "dmg": 231.0, "burst": 3, "gap": 0.36, "mag": 27, "reload": 1.3, "spread": 0.008,
		"desc": "Three shots on every pull. It hums before it fires.", "look": [0.34, 0.24, 0.016, 1, true, 1, false, Color("2a3550"), Color("ffe94a")]},
	{"id": "storm_crossbow", "name": "STORM CROSSBOW", "price": 850000, "dmg": 1190.0, "gap": 0.8, "mag": 6, "reload": 1.5, "pierce": 3, "bow": true,
		"desc": "A bolt through four of them. It hums before it fires.", "look": [0.34, 0.16, 0.012, 1, true, 0, false, Color("2a3550"), Color("ffe94a")]},
	{"id": "storm_rifle", "name": "STORM LONG RIFLE", "price": 920000, "dmg": 1469.0, "gap": 0.9, "mag": 6, "reload": 1.9, "pierce": 2, "kick": 2.6,
		"desc": "One shot, through three of them. It hums before it fires.", "look": [0.42, 0.5, 0.016, 1, true, 1, true, Color("2a3550"), Color("ffe94a")]},
	{"id": "storm_launcher", "name": "STORM LAUNCHER", "price": 1000000, "dmg": 1007.0, "gap": 0.8, "mag": 5, "reload": 2.2, "proj": 34.0, "grav": 0.0, "boom": 6.0, "kick": 2.4,
		"desc": "Flies straight and bursts wide. It hums before it fires.", "look": [0.46, 0.2, 0.065, 1, false, 0, true, Color("2a3550"), Color("ffe94a")]},
	{"id": "storm_beam", "name": "STORM BEAM", "price": 1100000, "dmg": 102.0, "gap": 0.05, "mag": 110, "reload": 1.9, "kick": 0.1, "beam": Color(1.0, 0.95, 0.4),
		"desc": "A line of light that never misses. It hums before it fires.", "look": [0.4, 0.2, 0.02, 1, true, 0, false, Color("2a3550"), Color("ffe94a")]},
	{"id": "storm_chaingun", "name": "STORM CHAINGUN", "price": 1200000, "dmg": 83.0, "gap": 0.034, "mag": 260, "reload": 3.2, "spread": 0.04, "kick": 0.4,
		"desc": "Six barrels going round. It hums before it fires.", "look": [0.3, 0.42, 0.014, 6, false, 2, false, Color("2a3550"), Color("ffe94a")]},
	{"id": "void_twins", "name": "VOID TWINS", "price": 1300000, "dmg": 217.0, "gap": 0.1, "mag": 28, "reload": 1.4, "dual": true,
		"desc": "One in each hand. Made of what is behind the gate.", "look": [0.2, 0.06, 0.016, 1, false, 0, false, Color("1a1226"), Color("a04aff")]},
	{"id": "void_smg", "name": "VOID SMG", "price": 1400000, "dmg": 164.0, "gap": 0.07, "mag": 36, "reload": 1.2, "spread": 0.028, "kick": 0.5,
		"desc": "A hose of small bullets. Made of what is behind the gate.", "look": [0.26, 0.09, 0.016, 1, false, 1, false, Color("1a1226"), Color("a04aff")]},
	{"id": "void_scatter", "name": "VOID SCATTERGUN", "price": 1500000, "dmg": 185.0, "pellets": 9, "gap": 0.6, "mag": 7, "reload": 1.7, "spread": 0.085, "range": 48.0, "kick": 2.0,
		"desc": "Nine pellets a shot. Stand close. Made of what is behind the gate.", "look": [0.3, 0.3, 0.026, 2, true, 0, false, Color("1a1226"), Color("a04aff")]},
	{"id": "void_carbine", "name": "VOID CARBINE", "price": 1600000, "dmg": 236.0, "gap": 0.095, "mag": 32, "reload": 1.4, "spread": 0.012, "kick": 0.6,
		"desc": "Steady and fast. Made of what is behind the gate.", "look": [0.36, 0.22, 0.018, 1, true, 1, false, Color("1a1226"), Color("a04aff")]},
	{"id": "void_repeater", "name": "VOID REPEATER", "price": 1700000, "dmg": 306.0, "burst": 3, "gap": 0.36, "mag": 27, "reload": 1.3, "spread": 0.008,
		"desc": "Three shots on every pull. Made of what is behind the gate.", "look": [0.34, 0.24, 0.016, 1, true, 1, false, Color("1a1226"), Color("a04aff")]},
	{"id": "void_crossbow", "name": "VOID CROSSBOW", "price": 1900000, "dmg": 1576.0, "gap": 0.8, "mag": 6, "reload": 1.5, "pierce": 3, "bow": true,
		"desc": "A bolt through four of them. Made of what is behind the gate.", "look": [0.34, 0.16, 0.012, 1, true, 0, false, Color("1a1226"), Color("a04aff")]},
	{"id": "void_rifle", "name": "VOID LONG RIFLE", "price": 2000000, "dmg": 1945.0, "gap": 0.9, "mag": 6, "reload": 1.9, "pierce": 2, "kick": 2.6,
		"desc": "One shot, through three of them. Made of what is behind the gate.", "look": [0.42, 0.5, 0.016, 1, true, 1, true, Color("1a1226"), Color("a04aff")]},
	{"id": "void_launcher", "name": "VOID LAUNCHER", "price": 2200000, "dmg": 1334.0, "gap": 0.8, "mag": 5, "reload": 2.2, "proj": 34.0, "grav": 0.0, "boom": 6.25, "kick": 2.4,
		"desc": "Flies straight and bursts wide. Made of what is behind the gate.", "look": [0.46, 0.2, 0.065, 1, false, 0, true, Color("1a1226"), Color("a04aff")]},
	{"id": "void_burner", "name": "VOID BURNER", "price": 2300000, "dmg": 85.7, "gap": 0.04, "mag": 160, "reload": 2.4, "spread": 0.06, "range": 19.0, "pierce": 4, "kick": 0.15, "flame": true,
		"desc": "Short reach. Burns a whole crowd. Made of what is behind the gate.", "look": [0.36, 0.26, 0.03, 1, false, 2, false, Color("1a1226"), Color("a04aff")]},
	{"id": "void_chaingun", "name": "VOID CHAINGUN", "price": 2500000, "dmg": 110.0, "gap": 0.034, "mag": 260, "reload": 3.2, "spread": 0.04, "kick": 0.4,
		"desc": "Six barrels going round. Made of what is behind the gate.", "look": [0.3, 0.42, 0.014, 6, false, 2, false, Color("1a1226"), Color("a04aff")]},
	{"id": "royal_pistol", "name": "ROYAL PISTOL", "price": 2700000, "dmg": 435.0, "gap": 0.16, "mag": 14, "reload": 1.0,
		"desc": "A quick sidearm. White and gold, for show and for war.", "look": [0.2, 0.06, 0.016, 1, false, 0, false, Color("f2f0ea"), Color("d9a93a")]},
	{"id": "royal_smg", "name": "ROYAL SMG", "price": 3000000, "dmg": 218.0, "gap": 0.07, "mag": 36, "reload": 1.2, "spread": 0.028, "kick": 0.5,
		"desc": "A hose of small bullets. White and gold, for show and for war.", "look": [0.26, 0.09, 0.016, 1, false, 1, false, Color("f2f0ea"), Color("d9a93a")]},
	{"id": "royal_scatter", "name": "ROYAL SCATTERGUN", "price": 3200000, "dmg": 245.0, "pellets": 9, "gap": 0.6, "mag": 7, "reload": 1.7, "spread": 0.085, "range": 48.0, "kick": 2.0,
		"desc": "Nine pellets a shot. Stand close. White and gold, for show and for war.", "look": [0.3, 0.3, 0.026, 1, true, 0, false, Color("f2f0ea"), Color("d9a93a")]},
	{"id": "royal_carbine", "name": "ROYAL CARBINE", "price": 3500000, "dmg": 312.0, "gap": 0.095, "mag": 32, "reload": 1.4, "spread": 0.012, "kick": 0.6,
		"desc": "Steady and fast. White and gold, for show and for war.", "look": [0.36, 0.22, 0.018, 1, true, 1, false, Color("f2f0ea"), Color("d9a93a")]},
	{"id": "royal_repeater", "name": "ROYAL REPEATER", "price": 3700000, "dmg": 406.0, "burst": 3, "gap": 0.36, "mag": 27, "reload": 1.3, "spread": 0.008,
		"desc": "Three shots on every pull. White and gold, for show and for war.", "look": [0.34, 0.24, 0.016, 1, true, 1, false, Color("f2f0ea"), Color("d9a93a")]},
	{"id": "royal_crossbow", "name": "ROYAL CROSSBOW", "price": 4000000, "dmg": 2087.0, "gap": 0.8, "mag": 6, "reload": 1.5, "pierce": 3, "bow": true,
		"desc": "A bolt through four of them. White and gold, for show and for war.", "look": [0.34, 0.16, 0.012, 1, true, 0, false, Color("f2f0ea"), Color("d9a93a")]},
	{"id": "royal_rifle", "name": "ROYAL LONG RIFLE", "price": 4400000, "dmg": 2576.0, "gap": 0.9, "mag": 6, "reload": 1.9, "pierce": 2, "kick": 2.6,
		"desc": "One shot, through three of them. White and gold, for show and for war.", "look": [0.42, 0.5, 0.016, 1, true, 1, true, Color("f2f0ea"), Color("d9a93a")]},
	{"id": "royal_launcher", "name": "ROYAL LAUNCHER", "price": 4700000, "dmg": 1767.0, "gap": 0.8, "mag": 5, "reload": 2.2, "proj": 34.0, "grav": 0.0, "boom": 6.5, "kick": 2.4,
		"desc": "Flies straight and bursts wide. White and gold, for show and for war.", "look": [0.46, 0.2, 0.065, 1, false, 0, true, Color("f2f0ea"), Color("d9a93a")]},
	{"id": "royal_beam", "name": "ROYAL BEAM", "price": 5100000, "dmg": 180.0, "gap": 0.05, "mag": 110, "reload": 1.9, "kick": 0.1, "beam": Color(1.0, 0.85, 0.4),
		"desc": "A line of light that never misses. White and gold, for show and for war.", "look": [0.4, 0.2, 0.02, 1, true, 0, false, Color("f2f0ea"), Color("d9a93a")]},
	{"id": "royal_chaingun", "name": "ROYAL CHAINGUN", "price": 5500000, "dmg": 146.0, "gap": 0.034, "mag": 260, "reload": 3.2, "spread": 0.04, "kick": 0.4,
		"desc": "Six barrels going round. White and gold, for show and for war.", "look": [0.3, 0.42, 0.014, 6, false, 2, false, Color("f2f0ea"), Color("d9a93a")]},
	{"id": "siamese_twins", "name": "SIAMESE TWINS", "price": 5900000, "dmg": 380.0, "gap": 0.1, "mag": 28, "reload": 1.4, "dual": true,
		"desc": "One in each hand. The dungeon's own. Nothing is better.", "look": [0.2, 0.06, 0.016, 1, false, 0, false, Color("e8d8b8"), Color("3a2a22")]},
	{"id": "siamese_smg", "name": "SIAMESE SMG", "price": 6400000, "dmg": 288.0, "gap": 0.07, "mag": 36, "reload": 1.2, "spread": 0.028, "kick": 0.5,
		"desc": "A hose of small bullets. The dungeon's own. Nothing is better.", "look": [0.26, 0.09, 0.016, 1, false, 1, false, Color("e8d8b8"), Color("3a2a22")]},
	{"id": "siamese_scatter", "name": "SIAMESE SCATTERGUN", "price": 6900000, "dmg": 325.0, "pellets": 9, "gap": 0.6, "mag": 7, "reload": 1.7, "spread": 0.085, "range": 48.0, "kick": 2.0,
		"desc": "Nine pellets a shot. Stand close. The dungeon's own. Nothing is better.", "look": [0.3, 0.3, 0.026, 2, true, 0, false, Color("e8d8b8"), Color("3a2a22")]},
	{"id": "siamese_carbine", "name": "SIAMESE CARBINE", "price": 7500000, "dmg": 414.0, "gap": 0.095, "mag": 32, "reload": 1.4, "spread": 0.012, "kick": 0.6,
		"desc": "Steady and fast. The dungeon's own. Nothing is better.", "look": [0.36, 0.22, 0.018, 1, true, 1, false, Color("e8d8b8"), Color("3a2a22")]},
	{"id": "siamese_repeater", "name": "SIAMESE REPEATER", "price": 8100000, "dmg": 538.0, "burst": 3, "gap": 0.36, "mag": 27, "reload": 1.3, "spread": 0.008,
		"desc": "Three shots on every pull. The dungeon's own. Nothing is better.", "look": [0.34, 0.24, 0.016, 1, true, 1, false, Color("e8d8b8"), Color("3a2a22")]},
	{"id": "siamese_crossbow", "name": "SIAMESE CROSSBOW", "price": 8800000, "dmg": 2765.0, "gap": 0.8, "mag": 6, "reload": 1.5, "pierce": 3, "bow": true,
		"desc": "A bolt through four of them. The dungeon's own. Nothing is better.", "look": [0.34, 0.16, 0.012, 1, true, 0, false, Color("e8d8b8"), Color("3a2a22")]},
	{"id": "siamese_rifle", "name": "SIAMESE LONG RIFLE", "price": 9500000, "dmg": 3412.0, "gap": 0.9, "mag": 6, "reload": 1.9, "pierce": 2, "kick": 2.6,
		"desc": "One shot, through three of them. The dungeon's own. Nothing is better.", "look": [0.42, 0.5, 0.016, 1, true, 1, true, Color("e8d8b8"), Color("3a2a22")]},
	{"id": "siamese_launcher", "name": "SIAMESE LAUNCHER", "price": 10000000, "dmg": 2340.0, "gap": 0.8, "mag": 5, "reload": 2.2, "proj": 34.0, "grav": 0.0, "boom": 6.75, "kick": 2.4,
		"desc": "Flies straight and bursts wide. The dungeon's own. Nothing is better.", "look": [0.46, 0.2, 0.065, 1, false, 0, true, Color("e8d8b8"), Color("3a2a22")]},
	{"id": "siamese_burner", "name": "SIAMESE BURNER", "price": 11000000, "dmg": 150.0, "gap": 0.04, "mag": 160, "reload": 2.4, "spread": 0.06, "range": 21.0, "pierce": 4, "kick": 0.15, "flame": true,
		"desc": "Short reach. Burns a whole crowd. The dungeon's own. Nothing is better.", "look": [0.36, 0.26, 0.03, 1, false, 2, false, Color("e8d8b8"), Color("3a2a22")]},
	{"id": "siamese_chaingun", "name": "SIAMESE CHAINGUN", "price": 12000000, "dmg": 193.0, "gap": 0.034, "mag": 260, "reload": 3.2, "spread": 0.04, "kick": 0.4,
		"desc": "Six barrels going round. The dungeon's own. Nothing is better.", "look": [0.3, 0.42, 0.014, 6, false, 2, false, Color("e8d8b8"), Color("3a2a22")]},
]

# The avatars of the shop: what the others see you as. The first is free: the
# astronaut (white suit, gold visor, the pack on its back).
#   head   helmet (a visor), box (a robot's), alien, ball, knight, pic:<which picture>
const AVATARS := [
	{"id": "astronaut", "name": "ASTRONAUT", "price": 0, "suit": Color("e9e6df"), "trim": Color("b33a2a"), "visor": Color("d49a2a"), "head": "helmet", "pack": true,
		"desc": "The one everybody starts as."},
	{"id": "cadet", "name": "ORANGE CADET", "price": 300, "suit": Color("f07a1c"), "trim": Color("22252a"), "visor": Color("2a3550"), "head": "helmet", "pack": true,
		"desc": "The same suit, in launch-day orange."},
	{"id": "midnight", "name": "MIDNIGHT", "price": 600, "suit": Color("1c1e26"), "trim": Color("2ad0ff"), "visor": Color("2ad0ff"), "head": "helmet", "pack": true, "glow": true,
		"desc": "Black suit, lit visor."},
	{"id": "robot", "name": "ROBOT", "price": 1000, "suit": Color("8a909c"), "trim": Color("ffd23c"), "visor": Color("ff4a36"), "head": "box", "glow": true,
		"desc": "Beep."},
	{"id": "alien", "name": "ALIEN", "price": 1500, "suit": Color("5ad06a"), "trim": Color("2a6a3a"), "visor": Color("0a0a0c"), "head": "alien",
		"desc": "Comes in peace. Carries a gun."},
	{"id": "ninja", "name": "NINJA", "price": 2000, "suit": Color("17181c"), "trim": Color("c8281e"), "visor": Color("e8d0b0"), "head": "ball", "band": true,
		"desc": "You will not see it coming. You will, it is right there."},
	{"id": "knight", "name": "KNIGHT", "price": 2800, "suit": Color("aab0bc"), "trim": Color("2a4ad0"), "visor": Color("15161a"), "head": "knight", "cape": true,
		"desc": "Armour, a plume and a cape."},
	{"id": "wizard", "name": "WIZARD", "price": 3600, "suit": Color("5a2a9a"), "trim": Color("ffd23c"), "visor": Color("e8d0b0"), "head": "ball", "hat": true, "robe": true,
		"desc": "A robe and a very tall hat."},
	{"id": "demon", "name": "DEMON", "price": 4500, "suit": Color("9a1c16"), "trim": Color("15161a"), "visor": Color("ffd23c"), "head": "ball", "horns": true, "wings": Color("3a0a0a"), "glow": true,
		"desc": "Horns and wings."},
	{"id": "angel", "name": "ANGEL", "price": 5500, "suit": Color("f4f0e6"), "trim": Color("ffd23c"), "visor": Color("e8d0b0"), "head": "ball", "halo": true, "wings": Color("ffffff"), "robe": true,
		"desc": "A halo and wings."},
	{"id": "keihead", "name": "KEI HEAD", "price": 7000, "suit": Color("3a3d46"), "trim": Color("f6cb76"), "visor": Color("f6cb76"), "head": "pic:kei",
		"desc": "A kei for a head."},
	{"id": "siamese", "name": "LITTLE SIAMESE", "price": 9000, "suit": Color("7a1f16"), "trim": Color("ffd23c"), "visor": Color("ffd23c"), "head": "pic:face", "halo": true, "wings": Color("ffffff"),
		"desc": "Him, but small."},
	{"id": "jarvis", "name": "GOLDEN JARVIS", "price": 12000, "suit": Color("e0aa2a"), "trim": Color("fff0a0"), "visor": Color("fff0a0"), "head": "pic:coin", "crown": true, "shine": true,
		"desc": "Solid gold, with a coin for a face."},
]

# Endless mode: its own place, the sixth portal of the hall.
const ENDLESS := {
	"id": "endless", "name": "THE VOID", "title": "endless mode", "kei": Color("b89aff"), "kei_sat": 0.6,
	"sky": Color("05040c"), "fog": Color("140c26"), "fog_far": 95.0,
	"ground": [Color("15121f"), Color("2c2640"), Color("0a0812")], "crack": Color("7a4aff"),
	"light": Color("d8ccff"), "light_e": 1.0, "ambient": Color("4a4070"), "rock": Color("2a2440"),
	"gravity": 1.0, "slip": 0.0, "diff": 1.0, "hazard": "none",
	"enemy": [Color("1c1830"), Color("9a6aff")], "roster": ["grunt"],
}

# Guns not in the shop: staff with the "dungeon_cheats" permission only
# (SdGame.cheats_ok: the CHEATS page, and Q goes through them too).
#   dj   DJ'S FACE: five of DJ's face a pull, every one a huge burst.
#        The picture is assets/images/siamese/dj.png (until it is there, a pink disc).
const ADMIN_GUNS := [
	{"id": "dj", "name": "DJ'S FACE", "price": 0, "dmg": 3000.0, "gap": 0.09, "mag": 999, "reload": 0.1, "proj": 75.0, "grav": 0.0, "boom": 12.0,
		"volley": 5, "volley_spread": 0.07, "face": true, "admin": true, "kick": 0.3,
		"desc": "It is DJ. It is not fair.", "look": [0.36, 0.22, 0.05, 1, true, 2, true, Color("ff3ad0"), Color("2ad0ff")]},
]

static func gun(id: String) -> Dictionary:
	for g in GUNS:
		if g.id == id:
			return g
	for g in SHARD_GUNS:
		if g.id == id:
			return g
	for g in ADMIN_GUNS:
		if g.id == id:
			return g
	return GUNS[0]

# Breckens Upgrades (the stall with the cat): each is bought a level at a time,
# for good, and works with every gun. A level costs base x grow^(the level you
# have), rounded.
#   dmg     damage x1.10 a level            coin   Jarvis coins x1.20 a level
#   speed   +4% walking a level             aim    shots 12% straighter, the gun 12% steadier, what it throws 5% faster
#   reload  5% quicker a level              rate   3% less wait between shots
#   mag     +10% bullets a level            hp     +15 health a level
#   regen   health comes back 30% faster and 0.3 s sooner
const UPGRADES := [
	{"id": "dmg", "name": "DAMAGE", "max": 30, "base": 400, "grow": 1.3, "desc": "Every gun you have hits harder."},
	{"id": "coin", "name": "COIN MULTI", "max": 25, "base": 500, "grow": 1.32, "desc": "More Jarvis coins from everything."},
	{"id": "speed", "name": "SPEED", "max": 15, "base": 300, "grow": 1.5, "desc": "You walk faster."},
	{"id": "aim", "name": "AIM SPEED", "max": 10, "base": 300, "grow": 1.6, "desc": "Shots go straighter, the gun settles sooner, and what it throws flies faster."},
	{"id": "reload", "name": "RELOAD", "max": 15, "base": 350, "grow": 1.5, "desc": "Reloading takes less time."},
	{"id": "rate", "name": "FIRE RATE", "max": 15, "base": 600, "grow": 1.55, "desc": "Less waiting between shots."},
	{"id": "mag", "name": "MAGAZINE", "max": 10, "base": 400, "grow": 1.7, "desc": "More bullets before a reload."},
	{"id": "hp", "name": "HEALTH", "max": 20, "base": 250, "grow": 1.4, "desc": "More health."},
	{"id": "regen", "name": "HEALING", "max": 10, "base": 400, "grow": 1.7, "desc": "Health comes back sooner and faster."},
]

# Jarv a Punch (the machine in the hall): a gun you own, made stronger, up to
# ten times. Each time: damage x1.25 and a tenth more in the magazine. It costs
# a quarter of the gun's price (of 2,000 at least), and x1.35 more each time.
const PUNCH_MAX := 10
const PUNCH_DMG := 1.25
const ROMAN := ["", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]

static func upgrade(id: String) -> Dictionary:
	for u in UPGRADES:
		if u.id == id:
			return u
	return UPGRADES[0]

# a price with two leading digits and the rest noughts (12,345 -> 12,000)
static func _round_price(v: float) -> int:
	var e := 1.0
	while v / e >= 100.0:
		e *= 10.0
	return int(round(v / e) * e)

static func up_price(id: String, level: int) -> int:
	var u := upgrade(id)
	return _round_price(float(u.base) * pow(float(u.grow), level))

static func punch_price(gun_id: String, level: int) -> int:
	var g := gun(gun_id)
	return _round_price(max(2000.0, float(g.get("worth", g.price))) * 0.25 * pow(1.35, level))

# what an upgrade is worth at a level (a multiplier; for "hp" the health added)
static func up_value(id: String, level: int) -> float:
	match id:
		"dmg":
			return pow(1.1, level)
		"coin":
			return pow(1.2, level)
		"speed":
			return 1.0 + 0.04 * level
		"aim":
			return pow(0.88, level)
		"reload":
			return pow(0.95, level)
		"rate":
			return pow(0.97, level)
		"mag":
			return 1.0 + 0.1 * level
		"hp":
			return 15.0 * level
		"regen":
			return 1.0 + 0.3 * level
	return 1.0

static func avatar(id: String) -> Dictionary:
	for a in AVATARS:
		if a.id == id:
			return a
	for a in SHARD_AVATARS:
		if a.id == id:
			return a
	return AVATARS[0]

# The five worlds, in the order of their portals (and of their locks).
#   kei / kei_sat   the colour of that world's kei
#   gravity         of a jump (1 = the hall's)
#   slip            how much the ground is ice (0 none)
#   diff            how much tougher its enemies are
#   hazard          what the place itself does to you
const PLANETS := [
	{
		"id": "mercury", "name": "MERCURY", "title": "the scorched rock", "kei": Color("cfd8e6"), "kei_sat": 0.14,
		"sky": Color("04050a"), "fog": Color("120e0c"), "fog_far": 120.0,
		"ground": [Color("2e2b29"), Color("6d675f"), Color("191716")], "crack": Color(0, 0, 0, 0),
		"light": Color("fff0cf"), "light_e": 1.5, "ambient": Color("3c3540"), "rock": Color("5a544e"),
		"gravity": 0.45, "slip": 0.0, "diff": 1.0, "hazard": "flare",
		"enemy": [Color("2b2422"), Color("ff7a1f")],
		"roster": ["grunt", "runner", "spitter", "bomber", "brute"],
		"boss": {"name": "SOLARIS", "sub": "the scorched colossus", "hp": 6800, "r": 2.6, "h": 6.0, "spd": 3.0, "fly": 0.0,
			"col": [Color("3a2a22"), Color("ffb02e")],
			"phases": [
				{"to": 0.66, "gap": 1.5, "atk": ["ring", "aim", "summon", "charge"]},
				{"to": 0.33, "gap": 1.2, "atk": ["ring2", "sweep", "aim", "charge", "summon"]},
				{"to": 0.0, "gap": 0.9, "atk": ["sweep", "ring2", "zones", "charge", "aim", "summon"]}],
			"summon": ["runner", "grunt"]},
	},
	{
		"id": "venus", "name": "VENUS", "title": "the acid furnace", "kei": Color("ffd23c"), "kei_sat": 1.0,
		"sky": Color("c98a2b"), "fog": Color("b9772a"), "fog_far": 62.0,
		"ground": [Color("2a1c12"), Color("5b3a1c"), Color("17100b")], "crack": Color("ff7a18"),
		"light": Color("ffc56b"), "light_e": 1.0, "ambient": Color("7a4a22"), "rock": Color("3b2616"),
		"gravity": 0.9, "slip": 0.0, "diff": 1.12, "hazard": "acid",
		"enemy": [Color("3c4a16"), Color("c8ff2e")],
		"roster": ["grunt", "splitter", "spitter", "floater", "brute"],
		"boss": {"name": "ACIDIA", "sub": "queen of the sulfur hive", "hp": 5800, "r": 2.4, "h": 4.0, "spd": 3.6, "fly": 3.2,
			"col": [Color("4a5a14"), Color("d8ff3a")],
			"phases": [
				{"to": 0.66, "gap": 1.5, "atk": ["pools", "aim", "summon", "ring"]},
				{"to": 0.33, "gap": 1.2, "atk": ["pools", "fan", "summon", "ring2", "aim"]},
				{"to": 0.0, "gap": 0.9, "atk": ["rain", "fan", "pools", "summon", "ring2"]}],
			"summon": ["mite", "floater"]},
	},
	{
		"id": "mars", "name": "MARS", "title": "the red war", "kei": Color("ff4a36"), "kei_sat": 1.0,
		"sky": Color("c7895a"), "fog": Color("b06a3e"), "fog_far": 95.0,
		"ground": [Color("7a2f1a"), Color("b5522a"), Color("54200f")], "crack": Color(0, 0, 0, 0),
		"light": Color("ffd9b0"), "light_e": 1.15, "ambient": Color("6a3a2a"), "rock": Color("8a3a20"),
		"gravity": 0.5, "slip": 0.0, "diff": 1.25, "hazard": "dust",
		"enemy": [Color("4a4a50"), Color("ff2a2a")],
		"roster": ["grunt", "runner", "sniper", "bomber", "spitter", "brute"],
		"boss": {"name": "PHOBOS & DEIMOS", "sub": "the twin war machines", "hp": 4200, "r": 2.2, "h": 4.4, "spd": 3.4, "fly": 0.0, "twin": true, "dmg": 0.62,
			"col": [Color("55555c"), Color("ff3a2a")],
			"phases": [
				{"to": 0.66, "gap": 2.4, "atk": ["aim", "rockets", "charge", "summon"]},
				{"to": 0.33, "gap": 2.2, "atk": ["rockets", "aim", "charge", "zones", "summon"]},
				{"to": 0.0, "gap": 2.0, "atk": ["rockets", "ring2", "charge", "fan", "zones", "aim"]}],
			"summon": ["runner", "bomber"]},
	},
	{
		"id": "uranus", "name": "URANUS", "title": "the tilted ice", "kei": Color("4fe6ea"), "kei_sat": 0.95,
		"sky": Color("7fd6d8"), "fog": Color("a4e6e4"), "fog_far": 85.0,
		"ground": [Color("7fbccb"), Color("d6f4f6"), Color("4f8fa6")], "crack": Color(0, 0, 0, 0),
		"light": Color("e6ffff"), "light_e": 1.1, "ambient": Color("5f8f9a"), "rock": Color("bfeaf0"),
		"gravity": 0.85, "slip": 0.85, "diff": 1.4, "hazard": "wind",
		"enemy": [Color("dff6ff"), Color("2a8cff")],
		"roster": ["grunt", "floater", "sniper", "splitter", "runner", "brute"],
		"boss": {"name": "CRYOTHANE", "sub": "the tilted titan", "hp": 5400, "r": 2.8, "h": 6.5, "spd": 3.2, "fly": 0.0,
			"col": [Color("cfefff"), Color("3aa0ff")],
			"phases": [
				{"to": 0.66, "gap": 1.5, "atk": ["spikes", "aim", "charge", "summon"]},
				{"to": 0.33, "gap": 1.2, "atk": ["spikes", "sweep", "fan", "charge", "summon"]},
				{"to": 0.0, "gap": 0.9, "atk": ["spikes", "sweep", "ring2", "charge", "zones", "summon"]}],
			"summon": ["floater", "runner"]},
	},
	{
		"id": "jupiter", "name": "JUPITER", "title": "the endless storm", "kei": Color("b872ff"), "kei_sat": 1.0,
		"sky": Color("d9a26e"), "fog": Color("c98f66"), "fog_far": 75.0,
		"ground": [Color("3b3340"), Color("6a5f70"), Color("231e27")], "crack": Color("a070ff"),
		"light": Color("ffe2c4"), "light_e": 1.0, "ambient": Color("6a4a55"), "rock": Color("4a4050"),
		"gravity": 1.7, "slip": 0.0, "diff": 1.55, "hazard": "lightning",
		"enemy": [Color("3a2440"), Color("ff5ad6")],
		"roster": ["grunt", "runner", "spitter", "floater", "bomber", "splitter", "sniper", "brute"],
		"boss": {"name": "SIAMESE", "sub": "it was him all along", "hp": 9200, "r": 3.2, "h": 5.0, "spd": 2.6, "fly": 4.5,
			"col": [Color("7a1f16"), Color("ff3b1f")],
			"phases": [
				{"to": 0.7, "gap": 1.4, "atk": ["zones", "aim", "pull", "summon", "ring"]},
				{"to": 0.4, "gap": 1.1, "atk": ["zones", "fan", "pull", "ring2", "summon", "sweep"]},
				{"to": 0.0, "gap": 0.8, "atk": ["rain", "pull", "ring2", "sweep", "fan", "summon", "rockets"]}],
			"summon": ["floater", "bomber", "runner"]},
	},
]

# --- the second base (past the rocket behind the gate) ---------------------------------
#
# All five locks open: behind the gate is a rocket. It leaves the Milky Way for
# the second base (SdHub with base 2: Siamese is there, and he is not happy),
# whose portals go to five more worlds: Saturn, Neptune, Pluto, Ceres and
# Orcus. Their worlds are 6..10 (5 is endless mode); each has 20 stages, its
# own enemies on every one, and a boss at the end. Every wave cleared there
# pays Savvys Shards, the second base's money, spent at the Shard Shop (shard
# guns, abilities, avatars, and GODJARVIS).

const BASE2 := 6 # the first of the second base's worlds
const STAGES2 := 20

# the second base's own kinds (the same ways of fighting, much tougher)
const KINDS2 := {
	"stalker": {"ai": "zig", "hp": 70, "spd": 7.8, "dmg": 9, "r": 0.45, "h": 1.2, "shape": "prism"},
	"gunner": {"ai": "shoot", "hp": 110, "spd": 3.6, "dmg": 10, "r": 0.6, "h": 1.6, "shape": "sphere", "shot": 18.0, "cd": 1.5},
	"drone": {"ai": "fly", "hp": 80, "spd": 6.6, "dmg": 8, "r": 0.5, "h": 0.9, "shape": "saucer", "shot": 19.0, "cd": 2.0},
	"titan": {"ai": "brute", "hp": 900, "spd": 2.3, "dmg": 30, "r": 1.3, "h": 3.4, "shape": "cube"},
	"hive": {"ai": "chase", "hp": 170, "spd": 3.5, "dmg": 9, "r": 0.85, "h": 1.7, "shape": "blob", "split": "stalker", "n": 3},
	"lancer": {"ai": "snipe", "hp": 90, "spd": 2.8, "dmg": 17, "r": 0.5, "h": 2.1, "shape": "tall", "shot": 40.0, "cd": 3.2},
	"crusher": {"ai": "charge", "hp": 190, "spd": 5.4, "dmg": 18, "r": 0.75, "h": 1.8},
	"howitzer": {"ai": "lob", "hp": 120, "spd": 3.0, "dmg": 16, "r": 0.7, "h": 1.5, "cd": 2.6},
	"wraith": {"ai": "blink", "hp": 95, "spd": 5.8, "dmg": 11, "r": 0.5, "h": 1.6},
}
const COINS2 := {"stalker": 8, "gunner": 10, "drone": 10, "titan": 45, "hive": 14, "lancer": 13, "crusher": 14, "howitzer": 13, "wraith": 12}
const KIND_NAMES2 := {"stalker": "stalkers", "gunner": "gunners", "drone": "drones", "titan": "titans", "hive": "hives", "lancer": "lancers",
	"crusher": "crushers", "howitzer": "howitzers", "wraith": "wraiths"}

# Each of the twenty stages its own mix: no two the same, old kinds and new
const STAGE_MIX2 := [
	["stalker", "grunt"],
	["gunner", "runner"],
	["drone", "spitter"],
	["stalker", "bomber", "gunner"],
	["hive", "floater"],
	["lancer", "charger"],
	["crusher", "stalker"],
	["howitzer", "drone", "runner"],
	["wraith", "gunner"],
	["titan", "stalker", "spitter"],
	["hive", "lancer", "healer"],
	["crusher", "howitzer", "bomber"],
	["wraith", "drone", "mortar"],
	["titan", "gunner", "blinker"],
	["lancer", "wraith", "hive"],
	["crusher", "drone", "healer", "sniper"],
	["howitzer", "titan", "stalker"],
	["wraith", "hive", "gunner", "splitter"],
	["lancer", "crusher", "drone", "brute"],
	["titan", "wraith", "howitzer", "gunner", "healer"],
]
const NATIVE2 := ["drone", "crusher", "wraith", "hive", "lancer"]

const PLANETS2 := [
	{
		"id": "saturn", "name": "SATURN", "title": "the ringed king", "kei": Color("ffe08a"), "kei_sat": 0.85,
		"sky": Color("2a2016"), "fog": Color("5a4630"), "fog_far": 90.0,
		"ground": [Color("6a5a40"), Color("b8a070"), Color("3a3020")], "crack": Color("ffd27a"),
		"light": Color("fff0c8"), "light_e": 1.2, "ambient": Color("6a5a48"), "rock": Color("8a7650"),
		"gravity": 1.1, "slip": 0.0, "diff": 1.8, "hazard": "dust",
		"enemy": [Color("3a2e1c"), Color("ffcf5a")],
		"boss": {"name": "DEAD CHROMIA", "sub": "the logo that stopped", "hp": 13000, "r": 2.8, "h": 6.0, "spd": 3.2, "fly": 2.0, "look": "saturn",
			"col": [Color("e8e8ee"), Color("ffcf5a")],
			"phases": [
				{"to": 0.7, "gap": 1.3, "atk": ["ring", "aim", "summon", "sweep"]},
				{"to": 0.4, "gap": 1.05, "atk": ["ring2", "sweep", "rockets", "summon", "aim"]},
				{"to": 0.0, "gap": 0.8, "atk": ["ring2", "sweep", "zones", "rockets", "fan", "summon"]}],
			"summon": ["stalker", "gunner"]},
	},
	{
		"id": "neptune", "name": "NEPTUNE", "title": "the deep blue gale", "kei": Color("3a7aff"), "kei_sat": 1.0,
		"sky": Color("0c1e52"), "fog": Color("1a3a8a"), "fog_far": 75.0,
		"ground": [Color("1a2a5a"), Color("3a5aa8"), Color("0c1838")], "crack": Color("5ad0ff"),
		"light": Color("c8dcff"), "light_e": 1.0, "ambient": Color("2a3a7a"), "rock": Color("2a3a6a"),
		"gravity": 1.15, "slip": 0.45, "diff": 2.0, "hazard": "wind",
		"enemy": [Color("0c1430"), Color("3ad0ff")],
		"boss": {"name": "THE GREEN STARE", "sub": "it never blinks", "hp": 14500, "r": 2.6, "h": 5.4, "spd": 4.0, "fly": 0.0, "look": "neptune",
			"col": [Color("2a6a2a"), Color("6aff5a")],
			"phases": [
				{"to": 0.7, "gap": 1.25, "atk": ["charge", "aim", "spikes", "summon"]},
				{"to": 0.4, "gap": 1.0, "atk": ["charge", "pull", "spikes", "fan", "summon"]},
				{"to": 0.0, "gap": 0.75, "atk": ["charge", "pull", "ring2", "spikes", "sweep", "summon"]}],
			"summon": ["crusher", "stalker"]},
	},
	{
		"id": "pluto", "name": "PLUTO", "title": "the frozen edge", "kei": Color("f0d8c8"), "kei_sat": 0.3,
		"sky": Color("04040a"), "fog": Color("1c1820"), "fog_far": 85.0,
		"ground": [Color("bca898"), Color("ece0d4"), Color("7a6a60")], "crack": Color(0, 0, 0, 0),
		"light": Color("d8d0e8"), "light_e": 0.9, "ambient": Color("4a4458"), "rock": Color("9a8a80"),
		"gravity": 0.4, "slip": 0.6, "diff": 2.2, "hazard": "lightning",
		"enemy": [Color("e8e0f0"), Color("b06aff")],
		"boss": {"name": "THE HOLY COIN", "sub": "it wants you to pay", "hp": 15500, "r": 2.6, "h": 5.0, "spd": 3.0, "fly": 4.0, "look": "pluto",
			"col": [Color("e0aa2a"), Color("fff0a0")],
			"phases": [
				{"to": 0.7, "gap": 1.2, "atk": ["rain", "aim", "ring", "summon"]},
				{"to": 0.4, "gap": 0.95, "atk": ["rain", "fan", "ring2", "zones", "summon"]},
				{"to": 0.0, "gap": 0.75, "atk": ["rain", "ring2", "fan", "pull", "rockets", "summon"]}],
			"summon": ["wraith", "drone"]},
	},
	{
		"id": "ceres", "name": "CERES", "title": "the salt belt", "kei": Color("9aa0a8"), "kei_sat": 0.1,
		"sky": Color("0a0a0c"), "fog": Color("2a2a2e"), "fog_far": 80.0,
		"ground": [Color("3a3a3e"), Color("6a6a70"), Color("1e1e22")], "crack": Color("e8f4ff"),
		"light": Color("f0f0f0"), "light_e": 1.15, "ambient": Color("4a4a50"), "rock": Color("4a4a50"),
		"gravity": 0.6, "slip": 0.0, "diff": 2.45, "hazard": "acid",
		"enemy": [Color("1a1a1c"), Color("e8e8e8")],
		"boss": {"name": "THE HOODIE", "sub": "black and white, all the way down", "hp": 17000, "r": 2.4, "h": 5.6, "spd": 3.6, "fly": 0.0, "twin": true, "dmg": 0.6, "look": "ceres",
			"col": [Color("5a5a5e"), Color("f0f0f0")],
			"phases": [
				{"to": 0.7, "gap": 2.2, "atk": ["aim", "rockets", "charge", "summon"]},
				{"to": 0.4, "gap": 2.0, "atk": ["rockets", "pools", "charge", "zones", "summon"]},
				{"to": 0.0, "gap": 1.8, "atk": ["rockets", "ring2", "pools", "charge", "fan", "aim"]}],
			"summon": ["hive", "howitzer"]},
	},
	{
		"id": "orcus", "name": "ORCUS", "title": "the underworld", "kei": Color("ff3a6a"), "kei_sat": 1.0,
		"sky": Color("12020a"), "fog": Color("3a0818"), "fog_far": 70.0,
		"ground": [Color("2a0a12"), Color("5a1424"), Color("14040a")], "crack": Color("ff2a4a"),
		"light": Color("ffb0c0"), "light_e": 1.0, "ambient": Color("5a1a2a"), "rock": Color("3a0c18"),
		"gravity": 1.3, "slip": 0.0, "diff": 2.75, "hazard": "flare",
		"enemy": [Color("1a0408"), Color("ff2a5a")],
		"boss": {"name": "WOW", "sub": "the last face you see", "hp": 21000, "r": 3.0, "h": 5.0, "spd": 3.0, "fly": 4.5, "look": "orcus",
			"col": [Color("e0a020"), Color("ff3a1f")],
			"phases": [
				{"to": 0.7, "gap": 1.1, "atk": ["zones", "aim", "pull", "summon", "ring2"]},
				{"to": 0.4, "gap": 0.85, "atk": ["zones", "fan", "pull", "ring2", "rockets", "summon", "sweep"]},
				{"to": 0.0, "gap": 0.65, "atk": ["rain", "pull", "ring2", "sweep", "fan", "rockets", "spikes", "summon"]}],
			"summon": ["titan", "wraith", "lancer"]},
	},
]

# Savvys Shards. Shard guns: paid in shards; `worth` is what Jarv a Punch
# counts them at (in coins).
const SHARD_LOOK := [Color("7af0ff"), Color("6a2aff")]
const SHARD_GUNS := [
	{"id": "shard_pistol", "name": "SHARD PISTOL", "price": 150, "worth": 14000000, "dmg": 1150.0, "gap": 0.16, "mag": 18, "reload": 0.9, "pierce": 1, "shards": true,
		"desc": "Cut from a shard. Goes through two of them.", "look": [0.2, 0.08, 0.02, 1, false, 1, false, SHARD_LOOK[0], SHARD_LOOK[1]]},
	{"id": "shard_smg", "name": "SHARD SMG", "price": 300, "worth": 16000000, "dmg": 470.0, "gap": 0.055, "mag": 54, "reload": 1.1, "spread": 0.022, "kick": 0.45, "shards": true,
		"desc": "A hose of glass. Fast.", "look": [0.26, 0.1, 0.018, 1, false, 1, false, SHARD_LOOK[0], SHARD_LOOK[1]]},
	{"id": "shard_scatter", "name": "SHARD SCATTER", "price": 500, "worth": 18000000, "dmg": 520.0, "pellets": 11, "gap": 0.55, "mag": 8, "reload": 1.5, "spread": 0.08, "range": 52.0, "kick": 2.0, "shards": true,
		"desc": "Eleven splinters a shot.", "look": [0.3, 0.3, 0.028, 2, true, 0, false, SHARD_LOOK[0], SHARD_LOOK[1]]},
	{"id": "shard_beam", "name": "SHARD BEAM", "price": 800, "worth": 21000000, "dmg": 320.0, "gap": 0.045, "mag": 150, "reload": 1.7, "kick": 0.1, "beam": Color(0.45, 0.95, 1.0), "shards": true,
		"desc": "Light through a shard: it never misses.", "look": [0.4, 0.2, 0.02, 1, true, 0, false, SHARD_LOOK[0], SHARD_LOOK[1]]},
	{"id": "shard_rifle", "name": "SHARD LONG RIFLE", "price": 1200, "worth": 25000000, "dmg": 6400.0, "gap": 0.85, "mag": 7, "reload": 1.8, "pierce": 5, "kick": 2.6, "shards": true,
		"desc": "One shot, through six of them.", "look": [0.42, 0.52, 0.016, 1, true, 1, true, SHARD_LOOK[0], SHARD_LOOK[1]]},
	{"id": "shard_launcher", "name": "SHARD LAUNCHER", "price": 1800, "worth": 30000000, "dmg": 4200.0, "gap": 0.7, "mag": 6, "reload": 2.0, "proj": 40.0, "grav": 0.0, "boom": 8.0, "kick": 2.4, "shards": true,
		"desc": "Flies straight and bursts very wide.", "look": [0.46, 0.2, 0.07, 1, false, 0, true, SHARD_LOOK[0], SHARD_LOOK[1]]},
	{"id": "shard_storm", "name": "SHARD STORM", "price": 2600, "worth": 35000000, "dmg": 1700.0, "gap": 0.32, "mag": 24, "reload": 1.6, "proj": 58.0, "grav": 0.0, "boom": 4.0,
		"volley": 4, "volley_spread": 0.06, "kick": 1.0, "shards": true,
		"desc": "Four bursting shards on every pull.", "look": [0.36, 0.24, 0.04, 2, true, 2, false, SHARD_LOOK[0], SHARD_LOOK[1]]},
	{"id": "shard_chaingun", "name": "SHARD CHAINGUN", "price": 4000, "worth": 40000000, "dmg": 340.0, "gap": 0.03, "mag": 320, "reload": 3.0, "spread": 0.035, "kick": 0.4, "shards": true,
		"desc": "Six glass barrels going round. The best there is.", "look": [0.3, 0.44, 0.015, 6, false, 2, false, SHARD_LOOK[0], SHARD_LOOK[1]]},
]

# Abilities: bought once with shards, on for good.
const ABILITIES := [
	{"id": "moon", "name": "MOON BOOTS", "price": 200, "desc": "You jump 30% higher."},
	{"id": "jump2", "name": "DOUBLE JUMP", "price": 250, "desc": "Jump again in the air."},
	{"id": "swift", "name": "SWIFT", "price": 300, "desc": "You walk 15% faster."},
	{"id": "lifesteal", "name": "LIFESTEAL", "price": 400, "desc": "Every enemy you destroy gives you 5 health back."},
	{"id": "lucky", "name": "LUCKY", "price": 500, "desc": "Enemies drop health and power-ups twice as often."},
	{"id": "magnet", "name": "SHARD MAGNET", "price": 650, "desc": "50% more Savvys Shards from every wave."},
	{"id": "golden", "name": "GOLDEN TOUCH", "price": 750, "desc": "25% more Jarvis coins from everything."},
	{"id": "second", "name": "SECOND WIND", "price": 900, "desc": "Once a minute, a hit that would take you down leaves you on 1 health with a shield instead."},
	{"id": "armor", "name": "SHARD ARMOUR", "price": 1100, "desc": "You take 20% less damage."},
]

const SHARD_AVATARS := [
	{"id": "crystal", "name": "SAVVY CRYSTAL", "price": 200, "suit": Color("7af0ff"), "trim": Color("6a2aff"), "visor": Color("6a2aff"), "head": "helmet", "pack": true, "glow": true,
		"desc": "A suit made of shard."},
	{"id": "ringed", "name": "RING KING", "price": 400, "suit": Color("c9a860"), "trim": Color("fff0c8"), "visor": Color("3a2e1c"), "head": "knight", "cape": true, "crown": true,
		"desc": "Saturn's own."},
	{"id": "deepsea", "name": "DEEP BLUE", "price": 600, "suit": Color("1a3a8a"), "trim": Color("3ad0ff"), "visor": Color("3ad0ff"), "head": "box", "glow": true,
		"desc": "From the bottom of Neptune."},
	{"id": "frost", "name": "FROST WARDEN", "price": 900, "suit": Color("ece0d4"), "trim": Color("b06aff"), "visor": Color("b06aff"), "head": "helmet", "wings": Color("d8c8ff"), "halo": true,
		"desc": "Pluto's cold angel."},
	{"id": "underlord", "name": "UNDERLORD", "price": 1400, "suit": Color("1a0408"), "trim": Color("ff2a5a"), "visor": Color("ff2a5a"), "head": "ball", "horns": true, "wings": Color("2a0410"), "robe": true, "glow": true,
		"desc": "The one who runs Orcus."},
	{"id": "evil_siamese", "name": "EVIL SIAMESE", "price": 2500, "suit": Color("3a0a0a"), "trim": Color("ff2a1a"), "visor": Color("ff2a1a"), "head": "pic:face", "horns": true, "wings": Color("1a0a0a"),
		"desc": "Him, but mad."},
]

# GODJARVIS: 1e999 Jarvis coins. You'll never be able to.
const GODJARVIS := {"id": "godjarvis", "name": "GODJARVIS", "price_words": "1e999",
	"desc": "The one above every Jarvis. Costs 1e999 Jarvis coins. It is the best thing in the dungeon."}

# a world by its index: 0..4 the first base's, 5 endless mode, 6..10 the second base's
static func world(i: int) -> Dictionary:
	if i >= BASE2 and i < BASE2 + PLANETS2.size():
		return PLANETS2[i - BASE2]
	if i >= 0 and i < PLANETS.size():
		return PLANETS[i]
	return ENDLESS

static func stages(i: int) -> int:
	return STAGES2 if i >= BASE2 else STAGES

# the kinds a stage of a world has (from the fourth stage, the world's own kind too)
static func roster(i: int, stage: int) -> Array:
	var two := i >= BASE2
	var mix: Array = STAGE_MIX2 if two else STAGE_MIX
	var ro: Array = mix[stage % mix.size()].duplicate()
	var native: String = NATIVE2[i - BASE2] if two else NATIVE[int(clamp(i, 0, NATIVE.size() - 1))]
	if stage >= 3 and not ro.has(native):
		ro.append(native)
	return ro

static func kind(k: String) -> Dictionary:
	return KINDS2[k] if KINDS2.has(k) else KINDS.get(k, KINDS.grunt)

static func is_kind(k: String) -> bool:
	return KINDS.has(k) or KINDS2.has(k)

static func kind_coins(k: String) -> int:
	return int(COINS2.get(k, COINS.get(k, 2)))

static func kind_name(k: String) -> String:
	return String(KIND_NAMES2.get(k, KIND_NAMES.get(k, k)))

static func ability(id: String) -> Dictionary:
	for a in ABILITIES:
		if a.id == id:
			return a
	return {}

# Savvys Shards for a wave cleared in a world of the second base (stage: 0..19)
static func wave_shards(i: int, stage: int) -> int:
	return 2 + stage / 3 + (i - BASE2)

# The door: called by the Settings window when it is built.
static func add_door(ui: Control, tc: TabContainer):
	if ui == null or tc == null:
		return
	# (over the whole Settings page, after its scrolling list: put in the new
	# look's own node, the list was over it and took the touches meant for it)
	var host: Node = ui.get_parent() if ui.get_parent() is Control else ui
	if host.has_node("SdDoor"):
		return
	var d = load(DIR + "SdDoor.gd").new()
	d.name = "SdDoor"
	d.tc = tc
	host.call_deferred("add_child", d)

static func is_open(tree: SceneTree) -> bool:
	return tree != null and not tree.get_nodes_in_group("siamese").empty()

# The bomb, and then the dungeon. `from`: any node of the menu.
static func open(from: Node, with_nuke: bool = true):
	var tree := from.get_tree()
	if is_open(tree):
		return null
	var layer := CanvasLayer.new()
	layer.layer = 119
	layer.name = "SiameseLayer"
	layer.add_to_group("siamese")
	var game = load(DIR + "SdGame.gd").new()
	game.name = "Game"
	if load(DIR + "SdVr.gd").can(tree):
		with_nuke = false # (the bomb is drawn flat on the screen: not seen in a headset)
	if with_nuke:
		var nuke = load(DIR + "SdNuke.gd").new()
		nuke.name = "Nuke"
		nuke.game = game
		layer.add_child(nuke)
	else:
		layer.add_child(game)
	tree.root.call_deferred("add_child", layer)
	return game
