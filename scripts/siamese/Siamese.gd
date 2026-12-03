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
# the stage and wave each world was left at). Not in VR.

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
	for g in ADMIN_GUNS:
		if g.id == id:
			return g
	return GUNS[0]

static func avatar(id: String) -> Dictionary:
	for a in AVATARS:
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

# The door: called by the Settings window when it is built.
static func add_door(ui: Control, tc: TabContainer):
	if ui == null or tc == null or ui.has_node("SdDoor"):
		return
	if OS.has_feature("quest"):
		return
	var d = load(DIR + "SdDoor.gd").new()
	d.name = "SdDoor"
	d.tc = tc
	ui.add_child(d)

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
	if with_nuke:
		var nuke = load(DIR + "SdNuke.gd").new()
		nuke.name = "Nuke"
		nuke.game = game
		layer.add_child(nuke)
	else:
		layer.add_child(game)
	tree.root.call_deferred("add_child", layer)
	return game
