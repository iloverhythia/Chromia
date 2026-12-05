extends PanelContainer

# Settings > Auto deafen: its window (game/AutoDeafen.gd keeps the settings
# and does the deafening). On / Off at the top, then "When" (the filters) and
# "How" (the Discord app on this PC and the Chromia bot, with what each can do
# right now, Connect Discord and a 4 second test). Styled like the Friends
# window (OnlineStyle.gd). AutoDeafen.gd tells it news through _ad_status().

const OnlineStyle = preload("res://scripts/ui/menu/OnlineStyle.gd")

var S
var ad # AutoDeafen.gd
var _on: Button
var _filters: VBoxContainer
var _app_line: Label
var _bot_line: Label
var _msg: Label
var _connect: Button
var _disconnect: Button

static func open_on(parent: Node, ad_node) -> Control:
	var tree = parent.get_tree()
	var old = tree.root.find_node("AutoDeafenLayer", true, false)
	if old != null:
		old.queue_free()
	var layer := CanvasLayer.new()
	layer.layer = 110
	layer.name = "AutoDeafenLayer"
	# (on the screen the button is on: in VR the menu screen)
	parent.get_viewport().add_child(layer)
	var dim := ColorRect.new()
	dim.add_to_group("wheel_blocker") # (the list behind it does not scroll)
	dim.color = Color(0, 0, 0, 0.55)
	dim.anchor_right = 1
	dim.anchor_bottom = 1
	layer.add_child(dim)
	var w = load("res://scripts/ui/AutoDeafenWindow.gd").new()
	w.name = "AutoDeafenWindow"
	w.ad = ad_node
	layer.add_child(w)
	dim.connect("gui_input", w, "_on_dim")
	return w

func _ready():
	S = OnlineStyle.new()
	add_stylebox_override("panel", OnlineStyle.flat(S.WINDOW_BG, 6, Color(1, 1, 1, 0.1), 1, 20, 16))
	var v := VBoxContainer.new()
	v.add_constant_override("separation", 10)
	add_child(v)

	var head := HBoxContainer.new()
	head.add_constant_override("separation", 8)
	v.add_child(head)
	var t: Label = S.heading("Auto deafen")
	t.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(t)
	_on = Button.new()
	_on.hint_tooltip = "Turn auto deafen on or off"
	_on.connect("pressed", self, "_toggle_on")
	head.add_child(_on)
	head.add_child(S.make_button("Close", self, "close", [], false, true))
	v.add_child(S.label("Deafens you in your Discord call while you play, and undeafens you when the map ends, you fail or you quit.", S.f_small, S.DIM, true))
	v.add_child(S.rule())

	var sc := ScrollContainer.new()
	sc.size_flags_vertical = SIZE_EXPAND_FILL
	S.scroll(sc)
	v.add_child(sc)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	body.add_constant_override("separation", 16)
	sc.add_child(body)

	# --- when ---
	_filters = VBoxContainer.new()
	_filters.add_constant_override("separation", 6)
	body.add_child(_filters)
	_filters.add_child(S.label("When", S.f_bold, S.LILAC))
	_spin("Start deafening at", "How far into the map, in %", "start_pct", 0, 100, 1)
	_spin("Shortest map", "In seconds, at your speed", "min_len_s", 0, 3600, 5)
	_spin("Lowest star rating", "0 means any", "min_stars", 0, 50, 0.1)
	_check("Ranked maps only", "ranked_only")
	_check("Only if I haven't missed yet when it starts", "no_misses")
	_check("In multiplayer lobbies too", "multiplayer")
	_check("Undeafen while paused", "undeafen_pause")

	# --- how ---
	var how := VBoxContainer.new()
	how.add_constant_override("separation", 6)
	body.add_child(how)
	how.add_child(S.label("How", S.f_bold, S.LILAC))
	var app := OS.has_feature("Windows") # (the Discord app's local connection: Windows only)
	var st = S.card(how)
	var lines := VBoxContainer.new()
	lines.size_flags_horizontal = SIZE_EXPAND_FILL
	lines.add_constant_override("separation", 4)
	st.add_child(lines)
	_app_line = S.label("", S.f_bold)
	_app_line.visible = app
	lines.add_child(_app_line)
	if app:
		lines.add_child(S.label("Works in any call: DMs, group calls, any server.", S.f_small, S.DIM, true))
	_bot_line = S.label("", S.f_bold)
	lines.add_child(_bot_line)
	lines.add_child(S.label("Works in voice channels on servers the Chromia bot is in.", S.f_small, S.DIM, true))

	if app:
		var mh = S.card(how)
		var ml: Label = S.label("Use", S.f_bold)
		ml.size_flags_horizontal = SIZE_EXPAND_FILL
		mh.add_child(ml)
		var mo := OptionButton.new()
		S.dropdown(mo)
		for i in range(ad.METHODS.size()):
			mo.add_item(ad.METHODS[i][1], i)
			if ad.METHODS[i][0] == ad.cfg.method:
				mo.select(i)
		mo.connect("item_selected", ad, "_ad_method")
		mh.add_child(mo)

	var bh := HBoxContainer.new()
	bh.add_constant_override("separation", 8)
	how.add_child(bh)
	_connect = S.make_button("Connect Discord", ad, "connect_app", [], true, true)
	_connect.visible = app
	bh.add_child(_connect)
	_disconnect = S.make_button("Disconnect", ad, "disconnect_app", [], false, true)
	_disconnect.visible = false
	bh.add_child(_disconnect)
	bh.add_child(S.spacer())
	var test: Button = S.make_button("Test (4 seconds)", ad, "test", [], false, true)
	test.hint_tooltip = "Deafens you for 4 seconds, the way it would in a map"
	bh.add_child(test)

	_msg = S.label("", S.f_small, S.WAITING, true)
	_msg.visible = false
	how.add_child(_msg)

	_show_on()
	get_viewport().connect("size_changed", self, "_place")
	call_deferred("_place")

func _spin(text: String, hint: String, key: String, lo: float, hi: float, step: float):
	var h = S.card(_filters)
	var l := VBoxContainer.new()
	l.size_flags_horizontal = SIZE_EXPAND_FILL
	l.add_constant_override("separation", 0)
	h.add_child(l)
	l.add_child(S.label(text, S.f_bold))
	l.add_child(S.label(hint, S.f_small, S.DIM))
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = float(ad.cfg[key])
	s.rect_min_size = Vector2(110, 0)
	s.size_flags_vertical = SIZE_SHRINK_CENTER
	S.field(s.get_line_edit())
	s.connect("value_changed", ad, "_ad_set", [key])
	h.add_child(s)

func _check(text: String, key: String):
	var c := CheckBox.new()
	c.text = text
	c.pressed = bool(ad.cfg[key])
	S.check(c)
	c.size_flags_horizontal = SIZE_EXPAND_FILL
	c.connect("toggled", ad, "_ad_set", [key])
	_filters.add_child(c)

func _toggle_on():
	ad._ad_set(not bool(ad.cfg.enabled), "enabled")
	_show_on()

func _show_on():
	var on := bool(ad.cfg.enabled)
	_on.text = "On" if on else "Off"
	S.button(_on, on, true)
	_on.rect_min_size.x = 64
	_filters.modulate.a = 1.0 if on else 0.5

# AutoDeafen.gd's news (text: "" for none) and what each way can do now
func _ad_status(text: String):
	if ad == null:
		return
	var c: bool = ad.app_connected()
	_app_line.text = "●  Discord app: " + (("connected" + ((" as " + ad.who) if ad.who != "" else "")) if c else "not connected")
	_app_line.add_color_override("font_color", S.PLAYING if c else S.DIM)
	if _app_line.visible:
		_connect.visible = not c
		_disconnect.visible = c
	var bot_ready: bool = ad.bot_ok and ad.linked
	_bot_line.text = "●  Chromia bot: " + ("ready" if bot_ready else ("link your Discord account to Chromia first" if ad.bot_ok else "not available right now"))
	_bot_line.add_color_override("font_color", S.PLAYING if bot_ready else (S.WAITING if ad.bot_ok else S.DIM))
	_msg.text = text
	_msg.visible = text != ""
	_msg.add_color_override("font_color", S.BAD if text.begins_with("Auto deafen:") or text.begins_with("Not connected") or text.begins_with("Discord didn't") else S.WAITING)

func _place():
	var vp := get_viewport_rect().size
	rect_size = Vector2(min(560.0, vp.x - 40.0), min(700.0, vp.y - 60.0))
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
