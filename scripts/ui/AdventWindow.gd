extends PanelContainer

# The Christmas maps' calendar (menu2.gd's Christmas button, December): 25
# doors, one for each day from 1 to 25 December. A day's door opens at 10 PM
# Central the evening before (the server's, savia_web src/advent.js) and shows its map; press
# it to go to that map. Pass a day's map any time after its door has opened
# and the day is done; all 25 done before the year ends gives the Christmas
# 2026 badge and card, and the wreath frame that comes with the card.
#
# breck (player #3) picks the maps: for him each door also shows the map of a
# day that is still locked, and a bar at the bottom puts the selected map on a
# day, clears a day, or swaps two days.

const OnlineStyle = preload("res://scripts/ui/menu/OnlineStyle.gd")
const FD = preload("res://scripts/ui/FrameDraw.gd")
const RED := Color("#e2303f")
const GREEN := Color("#17a35a")
const GOLD := Color("#ffd66b")

var S
var lm
var _head: Label
var _grid: GridContainer
var _note: Label
var _picker: HBoxContainer
var _day: SpinBox
var _to: SpinBox
var _wreath: Control
var _test: HBoxContainer
var _test_day: SpinBox
var _test_note: Label

static func open_on(parent: Node):
	var old = parent.get_tree().root.find_node("AdventLayer", true, false)
	if old != null:
		old.queue_free()
	var layer := CanvasLayer.new()
	layer.layer = 110
	layer.name = "AdventLayer"
	# (on the screen the button is on: in VR the menu screen)
	parent.get_viewport().add_child(layer)
	var dim := ColorRect.new()
	dim.add_to_group("wheel_blocker") # (the map list behind it does not scroll: Savia.wheel_blocked)
	dim.color = Color(0, 0, 0, 0.6)
	dim.anchor_right = 1
	dim.anchor_bottom = 1
	layer.add_child(dim)
	var w = load("res://scripts/ui/AdventWindow.gd").new()
	w.name = "AdventWindow"
	layer.add_child(w)
	dim.connect("gui_input", w, "_on_dim")
	return w

func _init():
	S = OnlineStyle.new()
	add_stylebox_override("panel", OnlineStyle.flat(Color(0.05, 0.1, 0.08, 0.98), 8, Color(RED.r, RED.g, RED.b, 0.7), 2, 20, 16))
	var v := VBoxContainer.new()
	v.add_constant_override("separation", 10)
	add_child(v)
	var head := HBoxContainer.new()
	head.add_constant_override("separation", 12)
	v.add_child(head)
	_wreath = Control.new()
	_wreath.rect_min_size = Vector2(56, 56)
	_wreath.connect("draw", self, "_draw_wreath")
	head.add_child(_wreath)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = SIZE_EXPAND_FILL
	titles.add_constant_override("separation", 2)
	head.add_child(titles)
	_head = S.heading("Christmas maps")
	titles.add_child(_head)
	titles.add_child(S.label("A new map opens every day until Christmas. Pass all 25 before the year ends for the Christmas 2026 badge, card and wreath frame.", S.f_small, S.DIM, true))
	var x := Button.new()
	x.text = "Close"
	S.button(x, false, true)
	x.size_flags_vertical = SIZE_SHRINK_CENTER
	x.connect("pressed", self, "close")
	head.add_child(x)

	_grid = GridContainer.new()
	_grid.columns = 5
	_grid.size_flags_horizontal = SIZE_EXPAND_FILL
	_grid.size_flags_vertical = SIZE_EXPAND_FILL
	_grid.add_constant_override("hseparation", 8)
	_grid.add_constant_override("vseparation", 8)
	v.add_child(_grid)

	_note = S.label("", S.f_small, S.DIM, true)
	v.add_child(_note)

	# breck's bar
	_picker = HBoxContainer.new()
	_picker.add_constant_override("separation", 6)
	_picker.visible = false
	v.add_child(_picker)
	_picker.add_child(S.label("Day", S.f_small))
	_day = _spin()
	_picker.add_child(_day)
	_picker.add_child(S.make_button("Put the selected map on it", self, "_on_put", [], true, true))
	_picker.add_child(S.make_button("Clear it", self, "_on_clear", [], false, true))
	_picker.add_child(S.make_button("Swap with day", self, "_on_swap", [], false, true))
	_to = _spin()
	_to.value = 2
	_picker.add_child(_to)

	# the test server's bar (the pickers only): pretend it is any day of December, or not at
	# all; mark days done without playing them; start over
	_test = HBoxContainer.new()
	_test.add_constant_override("separation", 6)
	_test.visible = false
	v.add_child(_test)
	_test_note = S.label("Test server", S.f_small, GOLD)
	_test.add_child(_test_note)
	_test_day = _spin()
	_test_day.max_value = 31
	_test.add_child(_test_day)
	_test.add_child(S.make_button("Pretend it's this day", self, "_on_test", ["day"], true, true))
	_test.add_child(S.make_button("Pretend off", self, "_on_test", ["off"], false, true))
	_test.add_child(S.make_button("Mark day done", self, "_on_test", ["done"], false, true))
	_test.add_child(S.make_button("All done", self, "_on_test", ["all"], false, true))
	_test.add_child(S.make_button("Start over", self, "_on_test", ["reset"], false, true))

func _on_test(what: String):
	if lm == null:
		return
	match what:
		"day": lm.advent_test({"op": "day", "day": int(_test_day.value)})
		"off": lm.advent_test({"op": "day", "day": 0})
		"done": lm.advent_test({"op": "done", "day": int(_day.value)})
		"all": lm.advent_test({"op": "done", "day": "all"})
		"reset": lm.advent_test({"op": "reset"})

func _spin() -> SpinBox:
	var sp := SpinBox.new()
	sp.min_value = 1
	sp.max_value = 25
	sp.value = 1
	sp.rect_min_size = Vector2(70, 0)
	return sp

func _ready():
	lm = get_node_or_null("/root/LobbyManager")
	if lm != null:
		lm.connect("advent_changed", self, "_fill")
		lm.connect("advent_pick_result", self, "_on_pick_result")
		lm.get_advent()
	get_viewport().connect("size_changed", self, "_place")
	call_deferred("_place")
	_fill()

func _process(_d):
	if _wreath != null and is_visible_in_tree():
		_wreath.update() # (its lights twinkle)

func _draw_wreath():
	FD.draw(_wreath, _wreath.rect_size * 0.5, _wreath.rect_size.x * 0.34, {"style": "wreath", "color": RED, "color2": GREEN})

func _place():
	var vp := get_viewport_rect().size
	rect_size = Vector2(min(900.0, vp.x - 40.0), min(680.0, vp.y - 40.0))
	rect_position = ((vp - rect_size) / 2.0).floor()

func _on_dim(ev):
	if ev is InputEventMouseButton and ev.pressed:
		close()

func _input(ev):
	if ev is InputEventKey and ev.pressed and ev.scancode == KEY_ESCAPE:
		close()
		get_tree().set_input_as_handled()

func close():
	var layer = get_parent()
	if layer is CanvasLayer:
		layer.queue_free()
	else:
		queue_free()

# --- the doors ---------------------------------------------------------------------
func _fill():
	for c in _grid.get_children():
		c.queue_free()
	var a: Dictionary = lm.advent if lm != null else {}
	var days: Array = a.get("days", [])
	if days.empty():
		_test.visible = false
		_head.text = "Christmas maps"
		_note.text = "Waiting for the server..." if lm != null else "Not connected."
		return
	var can_pick: bool = bool(a.get("can_pick", false))
	_picker.visible = can_pick
	_test.visible = can_pick and bool(a.get("test", false))
	if _test.visible:
		var td: int = int(a.get("test_day", 0))
		_test_note.text = ("Test server: pretending it's %d December" % td) if td > 0 else "Test server: pretending is off"
	_head.text = "Christmas maps   %d / %d" % [int(a.get("done", 0)), int(a.get("total", 25))]
	var today: int = int(a.get("today", 0))
	if bool(a.get("complete", false)):
		_note.text = "You passed all 25. The Christmas 2026 badge, card and wreath frame are yours: put them on in Inventory & Misc."
	elif can_pick:
		_note.text = "You pick the maps: select a map in the list, choose its day below and put it on. Players only see a day's map once its door opens."
	elif not bool(a.get("on", false)):
		var first: String = lm.advent_opens(1) if lm != null else ""
		_note.text = ("The first door opens %s, then one more every evening." % (("on " + first) if first != "" else "soon")) if today < 1 else "The Christmas maps are over for this year."
	else:
		_note.text = "Press an open door to go to its map. A pass counts any time after the door has opened."
	for d in days:
		if d is Dictionary:
			_grid.add_child(_door(d, today))

func _door(d: Dictionary, today: int) -> Button:
	var day: int = int(d.get("day", 0))
	var open: bool = bool(d.get("unlocked", false))
	var done: bool = bool(d.get("done", false))
	var picked: bool = bool(d.get("picked", false))
	var name: String = Globals.s(d.get("song_name", ""))
	var b := Button.new()
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	b.size_flags_vertical = SIZE_EXPAND_FILL
	b.rect_min_size = Vector2(0, 72)
	b.clip_text = true
	b.focus_mode = Control.FOCUS_NONE
	var base: Color = RED if day % 2 == 1 else GREEN
	var line := "LOCKED"
	if open:
		line = (name if name != "" else ("no map yet" if not picked else "?"))
	elif name != "":
		line = name # (the picker sees what is coming)
	# the day's number in a corner, DONE opposite it, the map's name under them
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	box.margin_left = 9
	box.margin_right = -9
	box.margin_top = 5
	box.margin_bottom = -5
	box.add_constant_override("separation", 0)
	b.add_child(box)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(top)
	var num: Label = S.label(String(day), null, Color(1, 1, 1) if open else Color(1, 1, 1, 0.5))
	num.size_flags_horizontal = SIZE_EXPAND_FILL
	top.add_child(num)
	if done:
		top.add_child(S.label("DONE", S.f_small, GOLD))
	var what: Label = S.label(line, S.f_small, Color(1, 1, 1, 0.92) if open else Color(1, 1, 1, 0.4), true)
	what.size_flags_vertical = SIZE_EXPAND_FILL
	what.valign = Label.VALIGN_CENTER
	what.align = Label.ALIGN_CENTER
	what.clip_text = true
	what.max_lines_visible = 2
	box.add_child(what)
	var bg: Color = base.darkened(0.55) if open else Color(0.1, 0.12, 0.12)
	var edge: Color = GOLD if done else (base if open else Color(1, 1, 1, 0.12))
	var normal := OnlineStyle.flat(bg, 6, edge, 3 if day == today else (2 if open else 1), 8, 6)
	var hover := OnlineStyle.flat(bg.lightened(0.12), 6, edge.lightened(0.2), 3 if day == today else 2, 8, 6)
	b.add_stylebox_override("normal", normal)
	b.add_stylebox_override("hover", hover if open else normal)
	b.add_stylebox_override("pressed", hover if open else normal)
	b.add_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_color_override("font_color", Color(1, 1, 1) if open else Color(1, 1, 1, 0.45))
	b.add_color_override("font_color_hover", Color(1, 1, 1) if open else Color(1, 1, 1, 0.45))
	b.add_color_override("font_color_pressed", GOLD)
	if open:
		b.hint_tooltip = (name + "\n" if name != "" else "") + ("You passed it." if done else "Press to go to this map.")
		b.connect("pressed", self, "_on_door", [Globals.s(d.get("song_id", "")), name, day])
	else:
		var opens: String = lm.advent_opens(day) if lm != null else ""
		b.hint_tooltip = ("Opens " + opens) if opens != "" else "Not open yet"
		b.connect("pressed", self, "_on_locked", [day])
	return b

func _on_locked(day: int):
	if _picker.visible:
		_day.value = day
		return
	var opens: String = lm.advent_opens(day) if lm != null else ""
	Globals.notify(Globals.NOTIFY_INFO, ("Day %d opens %s." % [day, opens]) if opens != "" else ("Day %d isn't open yet." % day), "Christmas maps")

func _on_door(key: String, name: String, day: int):
	if _picker.visible:
		_day.value = day
	if key == "":
		Globals.notify(Globals.NOTIFY_INFO, "No map has been picked for day %d yet." % day, "Christmas maps")
		return
	var list = _list()
	var found = null
	if list != null:
		var keyer = load("res://scripts/ui/menu/buttons/v3MapList.gd")
		for s in list.songs:
			if s != null and keyer.canon_key(String(s.id)) == key:
				found = s
				break
	if found == null:
		Globals.notify(Globals.NOTIFY_WARN, "You don't have \"%s\" yet: get it from the Content Browser's maps or the website's Maps page, then press this door again." % name, "Christmas maps")
		return
	Rhythia.select_song(found)
	list.scroll_to_song(found.id)
	close()

func _list():
	var menu = get_tree().root.get_node_or_null("Menu")
	return menu.get_node_or_null("Main/Maps/MapRegistry/S/VBoxContainer") if menu != null else null

# --- breck's bar ---------------------------------------------------------------------
func _on_put():
	var song = Rhythia.selected_song
	if lm == null or song == null:
		Globals.notify(Globals.NOTIFY_WARN, "Select a map in the list first.", "Christmas maps")
		return
	var m := {"op": "set", "day": int(_day.value), "song_id": String(song.id), "song_name": String(song.name).substr(0, 200), "content_hash": song.compute_chart_hash()}
	var menu = get_tree().root.get_node_or_null("Menu")
	if menu != null and menu.has_method("_motd_xp"):
		var xp: int = int(menu.call("_motd_xp")) # (for a map that isn't ranked yet: Rank Map's SP, or the usual suggestion)
		if xp > 0:
			m["xp"] = xp
	lm.advent_pick(m)
	lm.publish_map_to_server(String(song.id)) # (everyone can then download it)

func _on_clear():
	if lm != null:
		lm.advent_pick({"op": "clear", "day": int(_day.value)})

func _on_swap():
	if lm != null:
		lm.advent_pick({"op": "swap", "day": int(_day.value), "to": int(_to.value)})

func _on_pick_result(ok: bool, error: String, song_name: String):
	if ok:
		Globals.notify(Globals.NOTIFY_SUCCEED, "Done%s." % ((": " + song_name) if song_name != "" else ""), "Christmas maps")
		if song_name != "":
			_day.value = min(25, _day.value + 1)
	else:
		Globals.notify(Globals.NOTIFY_WARN, error if error != "" else "That didn't work.", "Christmas maps")
