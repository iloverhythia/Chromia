extends Node

# Phones and tablets: when the last start ended while the menu was opening, the
# menu opens without its heaviest extras this time, so the game can't be stuck
# closing at every start (an Honor phone, Adreno 610, December 2026: every
# start ended about two seconds after the menu's first frame, before anything
# of the menu was on the screen; clearing the data and reinstalling changed
# nothing, and there was no way to reach a setting).
#
# What is left out grows by one step each time the menu still doesn't stay up:
#   1  the seasonal theme (the Christmas scenery, snow and lights)
#   2  and the menu's moving background (a plain colour instead)
#   3  and the menu's music
# The step that worked is kept (user://menu_guard.json), so the next start
# doesn't have to end first. The trail says which step is in use: a crash
# report from such a phone shows what it took.
#
# Whether the last start ended that way is read from its trail (Savia.gd):
# the menu opened once, the game never left it, and the "stayed up" line
# below (written once the menu has been up for a while) isn't there.

const FILE := "user://menu_guard.json"
const TRY := 1          # raised when a fix is in: every phone tries the full menu once more
const MAX_LEVEL := 3
const STAY := 12.0      # s the menu has to stay up
const OPEN_SPAN := 15.0 # s: an older version's trail has no "stayed up" line; it ended this soon after "menu open"
const STAYED := "menu guard: the menu stayed up"
# This session's answer is kept on the Engine (a script that nothing holds on
# to is read afresh at every load(): what it kept itself was gone each time).
const META := "menu_guard" # [the level, raised at this start, begun]

static func applies() -> bool:
	return OS.get_name() == "Android" and not OS.has_feature("quest") and not Rhythia.vr

# what is left out this session: 0 nothing
static func level() -> int:
	return int(_state()[0])

static func _state() -> Array:
	if not Engine.has_meta(META):
		var st := [0, false, false]
		Engine.set_meta(META, st)
		if applies():
			st[0] = _decide(st)
	return Engine.get_meta(META)

static func _decide(st: Array) -> int:
	var lvl := 0
	var f := File.new()
	if f.open(FILE, File.READ) == OK:
		var d = parse_json(f.get_as_text())
		f.close()
		if d is Dictionary and int(d.get("try", 0)) == TRY:
			lvl = int(clamp(int(d.get("level", 0)), 0, MAX_LEVEL))
	if lvl < MAX_LEVEL and Rhythia.last_session_crashed and died_opening(String(Rhythia.last_session_trail)):
		lvl += 1
		st[1] = true
		if f.open(FILE, File.WRITE) == OK:
			f.store_string(to_json({"try": TRY, "level": lvl}))
			f.close()
	return lvl

# trail: a session's trail ("[   13.8s | objs 10216 | vram 36 MB] menu open" ...)
static func died_opening(trail: String) -> bool:
	var re := RegEx.new()
	re.compile("^\\[\\s*([0-9.]+)s[^\\]]*\\] (.*)$")
	var opens := 0
	var opened := -1.0
	var last := -1.0
	for l in trail.strip_edges().split("\n"):
		var m := re.search(l)
		if m == null:
			continue
		last = float(m.get_string(1))
		var what := m.get_string(2)
		if what == "menu open":
			opens += 1
			opened = last
		elif opens > 0 and (what.begins_with(STAYED) or what.begins_with("menu: out of the tree")
				or what.begins_with("play pressed") or what.begins_with("map screen")):
			return false # (it stayed up, or the player was already using it)
	return opens == 1 and last - opened <= OPEN_SPAN

static func left_out(lvl: int) -> String:
	match lvl:
		1: return "the seasonal theme"
		2: return "the seasonal theme and the moving background"
		3: return "the seasonal theme, the moving background and the menu music"
	return "nothing"

# menu2.gd, each time the menu opens (the first time counts)
static func begin(tree: SceneTree):
	var st := _state()
	if st[2] or tree == null or not applies():
		return
	st[2] = true
	var g = load("res://scripts/MenuGuard.gd").new()
	g.name = "MenuGuard"
	tree.root.call_deferred("add_child", g)

var _frames := 0
var _t := 0.0

func _ready():
	pause_mode = PAUSE_MODE_PROCESS
	var lvl := level()
	if lvl > 0:
		Rhythia.trail("menu guard: step %d, the menu opens without %s%s" % [lvl, left_out(lvl),
			" (the last start ended while the menu was opening)" if _state()[1] else " (kept from an earlier start)"])
	if _state()[1]:
		Globals.call_deferred("notify", Globals.NOTIFY_WARN,
			"Chromia closed while opening the menu last time, so the menu opens without %s on this device for now." % left_out(lvl),
			"Menu effects off", 9.0)

func _process(delta):
	_frames += 1
	if _frames == 3:
		Rhythia.trail("menu: running (3 frames since it opened)")
	_t += delta
	if _t >= STAY:
		Rhythia.trail("%s for %d s (step %d)" % [STAYED, int(STAY), level()])
		set_process(false)
		queue_free()
