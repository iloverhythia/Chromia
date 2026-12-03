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
# Progress is kept in user://siamese_dungeon.json. Not in VR.

const DIR := "res://scripts/siamese/"
const SAVE := "user://siamese_dungeon.json"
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
}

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
