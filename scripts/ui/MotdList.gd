extends PanelContainer

# The Map of the Day list (menu2.gd's MOTD list button, for staff who set the
# Map of the Day): the maps to come, the next one first. Each day's pick is the
# first on it. Add the selected map, drag or Up / Down to move one, sort them
# all, Set now, Remove. The list is the server's (savia_web src/motd.js); the
# website's admin panel has the same one.

const OnlineStyle = preload("res://scripts/ui/menu/OnlineStyle.gd")
const SORTS = [["", "Sort the list..."], ["name", "Name, A to Z"], ["name-", "Name, Z to A"], ["sp-", "SP, highest first"], ["sp", "SP, lowest first"],
	["length", "Length, shortest first"], ["length-", "Length, longest first"], ["added", "Added first"], ["added-", "Added last"], ["random", "Shuffle"]]

var S
var lm
var add_map: FuncRef = null # (menu2.gd: adds the selected map)
var _rows := []
var _got := false
var _list: VBoxContainer
var _scroll: ScrollContainer
var _head: Label
var _add: Button
var _sort: OptionButton
var _sure := "" # (Set now pressed once on this one)

static func open_on(parent: Node, adder: FuncRef):
	var old = parent.get_tree().root.find_node("MotdListLayer", true, false)
	if old != null:
		old.queue_free()
	var layer := CanvasLayer.new()
	layer.layer = 110
	layer.name = "MotdListLayer"
	# (on the screen the button is on: in VR the menu screen)
	parent.get_viewport().add_child(layer)
	var dim := ColorRect.new()
	dim.add_to_group("wheel_blocker") # (the map list behind it does not scroll: Savia.wheel_blocked)
	dim.color = Color(0, 0, 0, 0.55)
	dim.anchor_right = 1
	dim.anchor_bottom = 1
	layer.add_child(dim)
	var m = load("res://scripts/ui/MotdList.gd").new()
	m.name = "MotdList"
	m.add_map = adder
	layer.add_child(m)
	dim.connect("gui_input", m, "_on_dim")
	return m

func _init():
	S = OnlineStyle.new()
	add_stylebox_override("panel", OnlineStyle.flat(S.WINDOW_BG, 6, Color(1, 1, 1, 0.1), 1, 20, 16))
	var v := VBoxContainer.new()
	v.add_constant_override("separation", 10)
	add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	_head = S.heading("Map of the Day list")
	_head.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(_head)
	var x := Button.new()
	x.text = "Close"
	S.button(x, false, true)
	x.connect("pressed", self, "close")
	head.add_child(x)

	var bar := HBoxContainer.new()
	bar.add_constant_override("separation", 6)
	v.add_child(bar)
	_add = Button.new()
	_add.size_flags_horizontal = SIZE_EXPAND_FILL
	_add.clip_text = true
	S.button(_add, true, true)
	_add.connect("pressed", self, "_on_add")
	bar.add_child(_add)
	_sort = OptionButton.new()
	for s in SORTS:
		_sort.add_item(s[1])
	S.dropdown(_sort)
	_sort.connect("item_selected", self, "_on_sort")
	bar.add_child(_sort)

	v.add_child(S.label("Each day at 7 PM Central the first one becomes the Map of the Day. With nothing here, the server picks a random ranked map.", S.f_small, S.DIM, true))

	_scroll = ScrollContainer.new()
	_scroll.scroll_horizontal_enabled = false
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	S.scroll(_scroll)
	v.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_constant_override("separation", 6)
	_scroll.add_child(_list)

func _ready():
	lm = get_node_or_null("/root/LobbyManager")
	if lm != null:
		lm.connect("motd_list_received", self, "_on_list")
		lm.connect("admin_motd_result", self, "_on_set")
		lm.motd_list_op({})
	get_viewport().connect("size_changed", self, "_place")
	call_deferred("_place")
	_refill()
	# (a server without the list doesn't answer)
	var t := Timer.new()
	t.wait_time = 6.0
	t.one_shot = true
	t.autostart = true
	t.connect("timeout", self, "_no_answer")
	add_child(t)

func _no_answer():
	if not _got:
		_note_only("The server didn't answer. Try again in a moment.")

func _place():
	var vp := get_viewport_rect().size
	rect_size = Vector2(min(680.0, vp.x - 40.0), min(620.0, vp.y - 60.0))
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

func _selected_key() -> String:
	if Rhythia.selected_song == null:
		return ""
	return load("res://scripts/ui/menu/buttons/v3MapList.gd").canon_key(String(Rhythia.selected_song.id))

func _on_add():
	if add_map != null and add_map.is_valid():
		_add.disabled = true
		add_map.call_func()

func _on_sort(i: int):
	var k: String = SORTS[i][0]
	_sort.select(0)
	if k != "" and lm != null:
		lm.motd_list_op({op = "sort", by = k.trim_suffix("-"), desc = k.ends_with("-")})

func _on_list(op: String, ok: bool, error: String, _name: String, list: Array):
	_got = true
	_sure = ""
	_rows = list
	if not ok and op != "add": # (menu2.gd says it for an add)
		Globals.notify(Globals.NOTIFY_WARN, error, "Map of the Day list")
	_refill()

func _on_set(_ok: bool, _reason: String):
	if lm != null:
		lm.motd_list_op({}) # (it left the list)

func _note_only(text: String):
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_list.add_child(S.label(text, S.f_small, S.DIM, true))

func _refill():
	var at := _scroll.scroll_vertical
	_head.text = "Map of the Day list" + (" (%d)" % _rows.size() if not _rows.empty() else "")
	var key := _selected_key()
	var on := false
	for r in _rows:
		if r is Dictionary and String(r.get("song_id", "")) == key:
			on = true
	_add.visible = key != ""
	_add.disabled = on or not _got
	_add.text = "This map is on the list" if on else "Add " + (String(Rhythia.selected_song.name) if Rhythia.selected_song != null else "this map")
	_sort.disabled = _rows.size() < 2
	if _rows.empty():
		_note_only("Nothing on the list." if _got else "Loading...")
		return
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	for i in _rows.size():
		if _rows[i] is Dictionary:
			_row(i, _rows[i])
	_scroll.set_deferred("scroll_vertical", at)

func _row(i: int, r: Dictionary):
	var id := String(r.get("song_id", ""))
	var h: HBoxContainer = S.card(_list)
	var card: Control = h.get_parent()
	card.get_stylebox("panel").content_margin_top = 6
	card.get_stylebox("panel").content_margin_bottom = 6
	card.mouse_default_cursor_shape = Control.CURSOR_DRAG
	card.set_meta("motd_i", i)
	card.set_drag_forwarding(self)
	h.mouse_filter = Control.MOUSE_FILTER_PASS
	h.add_constant_override("separation", 10)
	var n: Label = S.label(str(i + 1), S.f_bold, S.DIM)
	n.rect_min_size = Vector2(26, 0)
	n.align = Label.ALIGN_RIGHT
	h.add_child(n)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_PASS
	v.size_flags_horizontal = SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGN_CENTER
	v.add_constant_override("separation", 0)
	h.add_child(v)
	var l: Label = S.label(String(r.get("song_name", id)), S.f_bold, S.TEXT)
	l.clip_text = true
	v.add_child(l)
	var bits := []
	if String(r.get("day", "")) != "":
		bits.append(_day(String(r.day)))
	bits.append("%d SP%s" % [int(r.get("sp", 0)), "" if bool(r.get("ranked", false)) else " (not ranked yet)"])
	bits.append("added by " + String(r.get("added_by", "")))
	var sub: Label = S.label(PoolStringArray(bits).join(", "), S.f_small, S.DIM)
	sub.clip_text = true
	v.add_child(sub)
	for b in [["Up", "up", i > 0], ["Down", "down", i < _rows.size() - 1], ["Set now", "now", true], ["Remove", "remove", true]]:
		var bt := Button.new()
		bt.text = b[0]
		S.button(bt, false, true)
		bt.disabled = not b[2]
		bt.focus_mode = Control.FOCUS_NONE
		bt.size_flags_vertical = SIZE_SHRINK_CENTER
		bt.connect("pressed", self, "_act", [b[1], id, i, bt])
		h.add_child(bt)

func _act(what: String, id: String, i: int, bt: Button):
	if lm == null:
		return
	match what:
		"up": lm.motd_list_op({op = "move", song_id = id, to = i - 1})
		"down": lm.motd_list_op({op = "move", song_id = id, to = i + 1})
		"remove":
			bt.disabled = true
			lm.motd_list_op({op = "remove", song_id = id})
		"now":
			# (it replaces today's: pressed twice)
			if _sure != id:
				_sure = id
				bt.text = "Sure?"
				return
			bt.disabled = true
			lm.admin_set_motd(id, String(_rows[i].get("song_name", "")), 0, "")

# dragging one onto another: it takes that place
func get_drag_data_fw(_pos, from):
	if not from.has_meta("motd_i"):
		return null
	var i: int = from.get_meta("motd_i")
	if i >= _rows.size():
		return null
	var l: Label = S.label(String(_rows[i].get("song_name", "")), S.f_bold, S.TEXT)
	from.set_drag_preview(l)
	return {motd_song = String(_rows[i].get("song_id", "")), i = i}

func can_drop_data_fw(_pos, data, from) -> bool:
	return data is Dictionary and data.has("motd_song") and from.has_meta("motd_i") and from.get_meta("motd_i") != data.i

func drop_data_fw(_pos, data, from):
	if lm != null and from.has_meta("motd_i"):
		lm.motd_list_op({op = "move", song_id = String(data.motd_song), to = int(from.get_meta("motd_i"))})

const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
func _day(d: String) -> String:
	var p := d.split("-")
	if p.size() != 3:
		return d
	return "%s %d" % [MONTHS[int(clamp(int(p[1]), 1, 12)) - 1], int(p[2])]
