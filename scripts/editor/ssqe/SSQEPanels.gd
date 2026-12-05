extends Reference
# The map editor's controls: Sound Space Quantum Editor Plus's editor window
# (Web Editor/js/editorwindow.js, from GuiWindowEditor.Controls.cs) with the
# same positions, sizes and text sizes on the 1920x1080 stage, made of
# Chromia's own buttons, checkboxes, text boxes and drop-downs.

const SSQEMap = preload("res://scripts/editor/ssqe/SSQEMap.gd")
const F = preload("res://scripts/editor/ssqe/SSQEFormats.gd")
const SSQESettings = preload("res://scripts/editor/ssqe/SSQESettings.gd")
const SSQESlider = preload("res://scripts/editor/ssqe/SSQESlider.gd")
const L = preload("res://scripts/editor/ssqe/SSQELegacy.gd")
const RM = SSQEMap.RenderMode

const CAMERA_MODES = ["half lock", "full lock", "spin"]
# the Playtest panel's speed ("Selected": the one picked in the game's mods; EditorPage.PLAYTEST_SPEEDS)
const PLAYTEST_SPEEDS = ["Selected", "0.69x", "0.74x", "0.8x", "0.87x", "1x", "1.15x", "1.25x", "1.35x", "1.45x"]
const EXPORT_TYPES = ["Nightly (SSPM)", "Rhythia (RHM)", "Rewrite (PHXM)", "Novastra (NPK)", "SSQE (QEMZ)", "Chromia (CHRM)"]
const GAMES = ["Rhythia", "Novastra", "Chromia"]
const LEFT_NAVS = ["OPTIONS", "TIMING", "PATTERNS", "PLAYTEST"]
const RIGHT_NAVS = ["SNAPPING", "GRAPHICS", "EXPORT"]
const TEXT = Color(0.898039, 0.94902, 1)

var ed # SSQEEditor
var items: Array = [] # {node, x, y, w, h, ts, stretch, group, bind, kind}
var theme: Theme
var left_nav := "TIMING"
var right_nav := "SNAPPING"
var nav_buttons := {}
var special_on := false
var special_mode := "" # Beats, Mines, Glides, Lyrics, Fevers, Modify Notes
var special_buttons := {}
var lyric_fade_in := false
var lyric_fade_out := false
var easing_on := false
var easing_style := 0
var easing_direction := 0
var _player_dirty := false

# controls the editor reads or updates
var toast_label: Label
var toast_t := 0.0
var copy_button: Button
var back_button: Button
var click_mode_label: Label
var zoom_value_label: Label
var beat_div_label: Label
var snapping_label: Label
var qx_label: Label
var qy_label: Label
var qx_slider
var qy_slider
var ar_label: Label
var player_ar_label: Label
var cursor_pos_label: Label
var grid3d_label: Label
var grid_zoom_label: Label
var note_size_label: Label
var tempo_label: Label
var music_value_label: Label
var sfx_value_label: Label
var current_time_label: Label
var current_ms_label: Label
var total_time_label: Label
var notes_label: Label
var sr_label: Label
var replace_id_box: LineEdit
var lyric_box: LineEdit
# Chromia: Extra Objects > SV, what the next SV is (or the selected ones become)
var sv_mult := 1.0
var sv_dur := 0
var sv_style := 0
var sv_dir := 0
var sv_create: Button
var note_sv := 1.0 # (Extra Objects > Note SV's box)
var note_sv_count: Label
var last_selected_sv = null
# Chromia: Extra Objects > Arrows, what the next arrow is (or the selected ones become)
var arrow_dur := 2000
var arrow_fade := 150
var arrow_x := 0.0
var arrow_y := 0.0
var arrow_rot := 0.0
var arrow_size := 1.0
var arrow_color := "ffffffff"
var arrow_color_box: LineEdit
var arrow_create: Button
var last_selected_arrow = null
# (each box and the arrow part it changes)
const ARROW_PARTS := {"arrowDur": "dur", "arrowFade": "fade", "arrowX": "x", "arrowY": "y", "arrowRot": "rot", "arrowSize": "size", "arrowColor": "color"}
var gfx_lyric_box: LineEdit # (GRAPHICS > Lyrics: Chromia's lyrics in the main panel)
# PATTERNS has two pages (it ran past the bottom of the screen): the nodes of
# page 2 (the rest are page 1). Page 2 only for Chromia maps (its tools are theirs)
var patterns_page := 1
var _page2 := {}
func _p2(n):
	_page2[n] = true
	return n

var _chromia_nodes := [] # (GRAPHICS > Lyrics: shown for Chromia maps, chromia_map())

# a Chromia map (made as one, opened from a .chrm, or with lyrics): its own tools show
func chromia_map() -> bool:
	if ed != null and ed.page != null and ed.page.project != null and bool(ed.page.project.get("chromia")):
		return true
	return ed != null and ed.map != null and _has_lyrics()
var lyric_create: Button
var lyric_preview: Label
var fever_preview: ColorRect
var background: ColorRect
var settings_button: Button
var touch_bar: Array = []
# Phones, tablets and headsets have no keyboard, wheel or right mouse button:
# the bar's buttons do what those do. CTRL and SHIFT stay on until pressed
# again (they count as held: SSQEEditor._update_modifiers); RANGE makes a drag
# along the track select the notes it passes, as a right-button drag does.
var hold_ctrl := false
var hold_shift := false
var range_mode := false
var _hold_buttons := {}
var _drawer_left: Panel
var _drawer_right: Panel

# no keyboard: the shortcut bar is there
static func no_keys() -> bool:
	return Rhythia.device("mobile") or Rhythia.vr

# a phone or tablet: the layout made for fingers (T_* below). A headset keeps
# the usual layout: its pointer is as exact as a mouse.
static func touch_layout() -> bool:
	return Rhythia.device("mobile")
var am_stars_label: Label
var am_quantum_label: Label
var am_similar_label: Label
var am_stats_label: Label
var play_pause
var music_mute
var sfx_mute

# ================================================================== widgets

func _add(node: Control, x: float, y: float, w: float, h: float, ts: float, group := "", stretch := "XY", kind := "") -> Dictionary:
	ed.add_child(node)
	var it := {"node": node, "x": x, "y": y, "w": w, "h": h, "ts": ts, "stretch": stretch, "group": group, "kind": kind, "bind": {}}
	items.append(it)
	return it

func _btn(x: float, y: float, w: float, h: float, text: String, ts: float, method: String, args: Array = [], group := "") -> Button:
	var b := Button.new()
	b.theme = theme
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.clip_text = true
	if method != "":
		b.connect("pressed", self, method, args)
	SSQESettings.add_gradient(b, bool(ed.s.get("controlGradients", true)), ed)
	_add(b, x, y, w, h, ts, group)
	return b

func _check(x: float, y: float, text: String, ts: float, key: String, group := "", width := 515.0) -> CheckBox:
	var c := CheckBox.new()
	c.theme = theme
	c.text = text
	c.flat = true
	c.focus_mode = Control.FOCUS_NONE
	for k in ["font_color", "font_color_hover", "font_color_pressed", "font_color_hover_pressed", "font_color_focus"]:
		c.add_color_override(k, TEXT)
	c.connect("toggled", self, "_on_check", [key])
	var it := _add(c, x, y, max(width - x, 120), 30, ts, group, "XY", "check")
	it.bind = {"key": key}
	return c

func _label(x: float, y: float, w: float, h: float, text: String, ts: float, group := "", center := true, color_key := "color1") -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.clip_text = false
	if center:
		l.align = Label.ALIGN_CENTER
		l.valign = Label.VALIGN_CENTER
	l.add_color_override("font_color", SSQESettings.color(ed.s, color_key))
	var it := _add(l, x, y, w, h, ts, group, "XY", "label")
	it.color_key = color_key
	return l

func _numeric(x: float, y: float, w: float, h: float, ts: float, key: String, group := "", is_float := false) -> LineEdit:
	var e := LineEdit.new()
	e.theme = theme
	e.align = LineEdit.ALIGN_CENTER
	e.connect("text_entered", self, "_on_numeric_entered", [e, key, is_float])
	e.connect("focus_exited", self, "_on_numeric_left", [e, key, is_float])
	var it := _add(e, x, y, w, h, ts, group, "XY", "numeric")
	it.bind = {"key": key, "float": is_float}
	return e

# GuiNumberBox: a number box with arrows that step it by `increment`
func _number_box(x: float, y: float, w: float, h: float, ts: float, key: String, increment: float, group := "", minv := -1e9, maxv := 1e9) -> LineEdit:
	var aw := h * 0.6
	var e := _numeric(x, y, w - aw, h, ts, key, group, true)
	items[-1].bind.min = minv
	items[-1].bind.max = maxv
	for it in [["\u25b2", increment, 0.0], ["\u25bc", -increment, h / 2]]:
		var b := Button.new()
		b.theme = theme
		b.text = it[0]
		b.focus_mode = Control.FOCUS_NONE
		b.connect("pressed", self, "_bump", [key, it[1], minv, maxv])
		_add(b, x + w - aw, y + it[2], aw, h / 2, ts * 0.45, group)
	return e

var ghost_button: Button = null
func _toggle_ghost_placing():
	ed.ghost_placing = not ed.ghost_placing
	ghost_button.text = "GHOST NOTES: ON" if ed.ghost_placing else "GHOST NOTES: OFF"
	ed.toast("NEW NOTES ARE GHOST NOTES" if ed.ghost_placing else "NEW NOTES ARE REAL NOTES")

func _toggle_selected_ghost():
	ed.toggle_selected_ghost()

func _bump(key: String, d: float, minv: float, maxv: float):
	set_value(key, clamp(float(get_value(key)) + d, minv, maxv))
	_sv_value_changed(key)
	refresh_values()

func _slider(x: float, y: float, w: float, h: float, key: String, maxv: float, step: float, def: float, group := "", reverse := false):
	var sl = SSQESlider.new()
	sl.max_value = maxv
	sl.step = step
	sl.default = def
	sl.reverse = reverse
	sl.connect("changed", self, "_on_slider", [key])
	var it := _add(sl, x, y, w, h, 0, group, "XY", "slider")
	it.bind = {"key": key}
	return sl

func _dropdown(x: float, y: float, w: float, h: float, ts: float, options: Array, key: String, group := "", prefix := "") -> OptionButton:
	var o := OptionButton.new()
	o.theme = theme
	o.focus_mode = Control.FOCUS_NONE
	o.clip_text = true
	for opt in options:
		o.add_item(prefix + SSQEMap.ss(opt))
	o.connect("item_selected", self, "_on_dropdown", [key, options])
	var it := _add(o, x, y, w, h, ts, group, "XY", "dropdown")
	it.bind = {"key": key, "options": options}
	return o

func _textbox(x: float, y: float, w: float, h: float, ts: float, group := "") -> LineEdit:
	var e := LineEdit.new()
	e.theme = theme
	_add(e, x, y, w, h, ts, group)
	return e

# ================================================================== values (bound keys)
# "s:name" an editor setting, "p:name" a player setting (Chromia's), anything
# else a getter/setter pair here: get_<key> / set_<key>

func get_value(key: String):
	if key.begins_with("s:"):
		return ed.s.get(key.substr(2))
	if key.begins_with("p:"):
		return _player_get(key.substr(2))
	return call("get_" + key)

func set_value(key: String, v):
	if key.begins_with("s:"):
		var k := key.substr(2)
		if typeof(ed.s[k]) == TYPE_INT:
			v = int(round(float(v)))
		ed.s[k] = v
		ed.settings_changed()
		if k == "gridZoom":
			ed._layout()
		return
	if key.begins_with("p:"):
		_player_set(key.substr(2), v)
		return
	call("set_" + key, v)

func _on_check(on: bool, key: String):
	if _refreshing:
		return
	set_value(key, on)

func _on_numeric_entered(_t, e: LineEdit, key: String, is_float: bool):
	_on_numeric_left(e, key, is_float)
	e.release_focus()

func _on_numeric_left(e: LineEdit, key: String, is_float: bool):
	# (a decimal comma, "1,5", and a unit typed after it, "1.5x" / "200 ms",
	# are taken: they used to be dropped without a word, so a box like SV's
	# Speed seemed not to take typing at all)
	var t := e.text.strip_edges().replace(",", ".")
	while t.length() > 0 and not (t[t.length() - 1] in "0123456789."):
		t = t.left(t.length() - 1).strip_edges()
	if t.is_valid_float() or t.is_valid_integer():
		var v := float(t)
		for it in items:
			if it.node == e and it.bind.has("min"):
				v = clamp(v, it.bind.min, it.bind.max)
		set_value(key, v if is_float else int(v))
		_sv_value_changed(key)
	call_deferred("refresh_values") # (what was taken, shown in the box)

func _on_number_box(v: float, key: String):
	if _refreshing:
		return
	set_value(key, v)

func _on_slider(v: float, key: String):
	set_value(key, v)

func _on_dropdown(i: int, key: String, options: Array):
	if _refreshing:
		return
	set_value(key, options[i])
	_sv_value_changed(key)

# Extra Objects > SV: a value changed in its boxes changes the selected SVs
# too, at once (one undo step each change; with none selected it's what the
# next SV is made with)
func _sv_value_changed(key: String):
	if ARROW_PARTS.has(key):
		_arrow_changed(key)
		return
	if key == "noteSv" and ed.map != null and not ed.map.notes.selected.empty():
		ed.set_selected_note_sv(note_sv)
		return
	if not (key in ["svMult", "svDuration", "svStyle", "svDirection"]) or ed.map == null:
		return
	var sel := []
	for o in ed.map.special_objects.selected:
		if o.id == SSQEMap.OBJ_SV:
			sel.append(o)
	if sel.empty():
		return
	ed.map.special_objects.edit("EDIT SV", sel, self, "_edit_sv", [sv_mult, sv_dur, sv_style, sv_dir])

# --- custom values
func get_exportOffset():
	return int(ed.map.props.exportOffset) if ed.map else 0
func set_exportOffset(v):
	F.set_export_offset(ed.map, int(v))
	ed.on_map_changed()

func get_beatDivisor():
	return ed.map.beat_divisor if ed.map else 3.0
func set_beatDivisor(v):
	ed.map.beat_divisor = float(v)

func get_tempoSlider():
	return ed.map.tempo_slider if ed.map else 0.9
func set_tempoSlider(v):
	ed.set_tempo_slider(float(v))

func get_masterVolume():
	return ed.s.masterVolume
func set_masterVolume(v):
	ed.s.masterVolume = float(v)
	ed.settings_changed()

func get_autoMapStarsSlider():
	return (float(ed.s.autoMapStars) - 1.0) * 10.0
func set_autoMapStarsSlider(v):
	ed.s.autoMapStars = round(10.0 + float(v)) / 10.0
	ed.settings_changed()

func get_gridZoomSlider():
	return float(ed.s.gridZoom) - 50.0
func set_gridZoomSlider(v):
	ed.s.gridZoom = int(round(float(v) / 5.0) * 5 + 50)
	ed.settings_changed()
	ed._layout()

func get_noteSizeSlider():
	return float(ed.s.gridNoteSize) - 25.0
func set_noteSizeSlider(v):
	ed.s.gridNoteSize = int(round(float(v) / 5.0) * 5 + 25)
	ed.settings_changed()

func get_exportType():
	return ed.s.exportType
func set_exportType(v):
	ed.s.exportType = SSQEMap.ss(v)
	ed.settings_changed()

func get_cameraMode():
	if Rhythia.cam_unlock:
		return "spin"
	return CAMERA_MODES[1] if Rhythia.camera_mode == Globals.CAMERA_FULL_LOCK else CAMERA_MODES[0]
func set_cameraMode(v):
	match SSQEMap.ss(v):
		"spin":
			Rhythia.cam_unlock = true
		"full lock":
			Rhythia.cam_unlock = false
			Rhythia.camera_mode = Globals.CAMERA_FULL_LOCK
		_:
			Rhythia.cam_unlock = false
			Rhythia.camera_mode = Globals.CAMERA_HALF_LOCK
	_player_dirty = true

func get_approachFade():
	return float(Rhythia.fade_length) > 0
func set_approachFade(v):
	Rhythia.fade_length = 0.5 if v else 0.0
	_player_dirty = true

func get_playerAR():
	return float(Rhythia.approach_rate) - 1.0
func set_playerAR(v):
	Rhythia.approach_rate = round(float(v)) + 1.0
	_player_dirty = true

const PLAYER_KEYS = {
	"noteScale": "note_size", "cursorScale": "cursor_scale", "lockCursor": "lock_mouse", "gridGuides": "enable_grid",
	"sensitivity": "sensitivity", "parallax": "parallax", "fov": "fov", "approachDistance": "spawn_distance",
	"hitWindow": "hitwindow_ms",
}

func _player_get(k: String):
	return Rhythia.get(PLAYER_KEYS[k])

func _player_set(k: String, v):
	var name: String = PLAYER_KEYS[k]
	var cur = Rhythia.get(name)
	if typeof(cur) == TYPE_BOOL:
		v = bool(v)
	else:
		v = float(v)
		if k != "noteScale" and k != "cursorScale" and k != "sensitivity" and k != "parallax":
			v = max(v, 0.0)
	Rhythia.set(name, v)
	_player_dirty = true

func get_modchartGame():
	return ed.s.modchartGame
func set_modchartGame(v):
	ed.s.modchartGame = SSQEMap.ss(v)
	ed.settings_changed()

func get_lyricFadeIn():
	return lyric_fade_in
func set_lyricFadeIn(v):
	lyric_fade_in = bool(v)
	if lyric_fade_in:
		lyric_fade_out = false

func get_lyricFadeOut():
	return lyric_fade_out
func set_lyricFadeOut(v):
	lyric_fade_out = bool(v)
	if lyric_fade_out:
		lyric_fade_in = false

func get_easingOn():
	return easing_on
func set_easingOn(v):
	easing_on = bool(v)

func get_noteSv():
	return note_sv
func set_noteSv(v):
	note_sv = clamp(stepify(float(v), 0.001), SSQEMap.NOTE_SV_MIN, SSQEMap.NOTE_SV_MAX)

func get_svMult():
	return sv_mult
func set_svMult(v):
	sv_mult = clamp(stepify(float(v), 0.001), 0.0, 10.0)
func get_svDuration():
	return sv_dur
func set_svDuration(v):
	sv_dur = int(clamp(round(float(v)), 0, 600000))
func get_svStyle():
	return SSQEMap.EASING_STYLES[sv_style]
func set_svStyle(v):
	sv_style = max(0, SSQEMap.EASING_STYLES.find(SSQEMap.ss(v)))
func get_svDirection():
	return SSQEMap.EASING_DIRECTIONS[sv_dir]
func set_svDirection(v):
	sv_dir = max(0, SSQEMap.EASING_DIRECTIONS.find(SSQEMap.ss(v)))

func get_arrowDur():
	return arrow_dur
func set_arrowDur(v):
	arrow_dur = int(clamp(round(float(v)), 0, 600000))
func get_arrowFade():
	return arrow_fade
func set_arrowFade(v):
	arrow_fade = int(clamp(round(float(v)), 0, 20000))
func get_arrowX():
	return arrow_x
func set_arrowX(v):
	arrow_x = clamp(stepify(float(v), 0.001), -4.0, 4.0)
func get_arrowY():
	return arrow_y
func set_arrowY(v):
	arrow_y = clamp(stepify(float(v), 0.001), -4.0, 4.0)
func get_arrowRot():
	return arrow_rot
func set_arrowRot(v):
	arrow_rot = clamp(stepify(float(v), 0.001), -720.0, 720.0)
func get_arrowSize():
	return arrow_size
func set_arrowSize(v):
	arrow_size = clamp(stepify(float(v), 0.001), 0.05, 8.0)
func get_arrowColor():
	return arrow_color
func set_arrowColor(v):
	var c := SSQEMap.ss(v).strip_edges().lstrip("#").to_lower()
	if c.is_valid_html_color():
		arrow_color = Color(c).to_html(true)

func get_easingStyle():
	return SSQEMap.EASING_STYLES[easing_style]
func set_easingStyle(v):
	easing_style = max(0, SSQEMap.EASING_STYLES.find(SSQEMap.ss(v)))

func get_easingDirection():
	return ["In", "Out"][min(easing_direction, 1)]
func set_easingDirection(v):
	easing_direction = 0 if SSQEMap.ss(v) == "In" else 1

# ================================================================== build

func build():
	theme = L.make_theme(ed.s) if L.on(ed.s) else load("res://uitheme.tres")
	var s: Dictionary = ed.s
	# the background: the menu shows through, dimmed (SSQE's editor background)
	background = ColorRect.new()
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_add(background, 0, 0, 1920, 1080, 0)
	fever_preview = ColorRect.new()
	fever_preview.color = Color8(255, 0, 0, 23)
	fever_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fever_preview.visible = false
	_add(fever_preview, 0, 0, 1920, 1080, 0, "fever")

	# grid and track (drawn controls, behind the buttons)
	ed.grid = load("res://scripts/editor/ssqe/SSQEGrid.gd").new()
	ed.grid.ed = ed
	ed.add_child(ed.grid)
	ed.track = load("res://scripts/editor/ssqe/SSQETrack.gd").new()
	ed.track.ed = ed
	ed.add_child(ed.track)
	if touch_layout():
		# (the panels open over the grid there: something to stand on, that takes the taps)
		for side in ["left", "right"]:
			var bg := Panel.new()
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.075, 0.065, 0.11, 1.0) # (solid: what it lies over would read through it)
			sb.border_color = Color(0.78, 0.62, 1.0, 0.45)
			sb.set_border_width_all(2)
			sb.set_corner_radius_all(10)
			bg.add_stylebox_override("panel", sb)
			bg.mouse_filter = Control.MOUSE_FILTER_STOP
			_add(bg, 0, 0, 10, 10, 0, "drawer_" + side)
			if side == "left":
				_drawer_left = bg
			else:
				_drawer_right = bg

	# ------------------------------------------------ nav buttons
	for it in [["OPTIONS", 10, 172, 175], ["TIMING", 195, 172, 175], ["PATTERNS", 380, 172, 175], ["PLAYTEST", 10, 946, 545]]:
		nav_buttons[it[0]] = _btn(it[1], it[2], it[3], 50, it[0], 31, "_on_left_nav", [it[0]], "standard")
	for it in [["SNAPPING", 1365], ["GRAPHICS", 1550], ["EXPORT", 1735]]:
		nav_buttons[it[0]] = _btn(it[1], 172, 175, 50, it[0], 31, "_on_right_nav", [it[0]])
	left_nav = SSQEMap.ss(s.lastLeftNav) if SSQEMap.ss(s.lastLeftNav) in LEFT_NAVS else "TIMING"
	right_nav = SSQEMap.ss(s.lastRightNav) if SSQEMap.ss(s.lastRightNav) in RIGHT_NAVS else "SNAPPING"
	if touch_layout():
		# (a panel covers the grid while it's open: none to begin with)
		left_nav = ""
		right_nav = ""

	# ------------------------------------------------ Options (10, 222)
	var g := "OPTIONS"
	var X := 10
	var Y := 222
	_check(X + 0, Y + 10, "Use Numpad", 26, "s:numpad", g)
	_check(X + 0, Y + 50, "Separate Click Tools", 26, "s:separateClickTools", g)
	_btn(X + 0, Y + 90, 200, 40, "Swap Click mode", 26, "_kb", ["switchClickTool"], g)
	_check(X + 0, Y + 140, "Jump on Paste", 26, "s:jumpPaste", g)
	_check(X + 0, Y + 180, "Pause on Seek", 26, "s:pauseScroll", g)
	_check(X + 0, Y + 220, "Use Old Quantum Divisor", 26, "s:oldQuantumSnap", g)
	_btn(X + 0, Y + 290, 200, 40, "Edit Extra Objects", 26, "_set_special", [true], g)

	# ------------------------------------------------ Timing
	g = "TIMING"
	_numeric(X + 0, Y + 50, 130, 40, 31, "exportOffset", g)
	_numeric(X + 170, Y + 50, 130, 40, 31, "s:sfxOffset", g, true)
	_numeric(X + 340, Y + 50, 130, 40, 31, "s:musicOffset", g, true)
	_btn(X + 0, Y + 110, 210, 40, "OPEN BPM SETUP", 27, "_kb", ["openTimings"], g)
	_btn(X + 220, Y + 110, 210, 40, "DETECT BPM", 27, "_detect_bpm", [], g)
	_btn(X + 0, Y + 160, 210, 40, "IMPORT INI", 27, "_import_ini", [], g)
	_check(X + 0, Y + 210, "Metronome", 26, "s:metronome", g)
	_check(X + 0, Y + 250, "Scale Metronome With Divisor", 26, "s:scaleMetronome", g)
	_btn(X + 0, Y + 290, 210, 40, "EDIT BOOKMARKS", 27, "_kb", ["openBookmarks"], g)
	_btn(X + 0, Y + 340, 210, 40, "COPY BOOKMARKS", 27, "_copy_bookmarks", [], g)
	_btn(X + 0, Y + 390, 210, 40, "PASTE BOOKMARKS", 27, "_paste_bookmarks", [], g)
	_label(X + 0, Y + 20, 100, 30, "Export Offset:", 30, g, false)
	_label(X + 170, Y + 20, 100, 30, "SFX Offset:", 30, g, false)
	_label(X + 340, Y + 20, 100, 30, "Music Offset:", 30, g, false)

	# ------------------------------------------------ Patterns
	g = "PATTERNS"
	_btn(X + 0, Y + 20, 175, 40, "HORIZONTAL FLIP", 27, "_kb", ["hFlip"], g)
	_btn(X + 185, Y + 20, 175, 40, "VERTICAL FLIP", 27, "_kb", ["vFlip"], g)
	_number_box(X + 0, Y + 110, 100, 40, 31, "s:rotateBy", 5, g)
	_btn(X + 110, Y + 110, 100, 40, "ROTATE", 27, "_rotate", [], g)
	_number_box(X + 0, Y + 190, 100, 40, 31, "s:scaleBy", 5, g)
	_btn(X + 110, Y + 190, 100, 40, "SCALE", 27, "_scale", [], g)
	_btn(X + 220, Y + 190, 140, 40, "SCALE TIME", 27, "_scale_time", [], g)
	# the selected notes spread out between two times: even, exponential or eased (SSQEDialogs.space_notes)
	_btn(X + 220, Y + 110, 140, 40, "SPACE NOTES", 27, "_space_notes", [], g)
	_check(X + 0, Y + 250, "Apply Rotate/Scale on Paste", 27, "s:applyOnPaste", g, 370)
	_check(X + 0, Y + 290, "Clamp Rotate/Scale in Bounds", 27, "s:clampSR", g, 370)
	_check(X + 0, Y + 330, "Paste Reversed", 27, "s:pasteReversed", g, 370)
	_check(X + 0, Y + 370, "Move Selected on Grid Key Pressed", 27, "s:moveOnGridKey", g, 370)
	_btn(X + 0, Y + 430, 175, 40, "STORE NODES", 27, "_kb", ["storeNodes"], g)
	_btn(X + 185, Y + 430, 175, 40, "CLEAR NODES", 27, "_clear_nodes", [], g)
	_check(X + 0, Y + 490, "Curve Bezier", 27, "s:curveBezier", g, 370)
	_number_box(X + 0, Y + 560, 100, 40, 27, "s:bezierDivisor", 1, g, 1)
	_btn(X + 110, Y + 560, 100, 40, "DRAW", 27, "_kb", ["drawBezier"], g)
	_chromia_nodes.append(_btn(X + 220, Y + 560, 140, 40, "PAGE 2 >", 27, "_patterns_page", [2], g))
	# --- page 2
	_p2(_label(X + 0, Y + 20, 360, 30, "Patterns: page 2", 30, g, false))
	_p2(_btn(X + 370, Y + 20, 175, 40, "< PAGE 1", 27, "_patterns_page", [1], g))
	# Chromia's ghost notes: notes that look real in the game but are never
	# judged or counted. Placed like notes while this is on; the selected
	# notes made ghosts (or real again)
	_p2(_label(X + 0, Y + 80, 545, 30, "Ghost Notes", 30, g, false))
	ghost_button = _p2(_btn(X + 0, Y + 120, 265, 40, "GHOST NOTES: OFF", 26, "_toggle_ghost_placing", [], g))
	_p2(_btn(X + 280, Y + 120, 265, 40, "MAKE GHOST / REAL", 26, "_toggle_selected_ghost", [], g))
	var gh_help: Label = _p2(_label(X + 0, Y + 170, 545, 100, "Ghost notes look like real notes in the game, but they're never hit, missed or counted. With GHOST NOTES on, the notes you place are ghost notes. MAKE GHOST / REAL switches the selected notes.", 22, g, false))
	gh_help.valign = Label.VALIGN_TOP
	gh_help.autowrap = true
	_label(X + 0, Y + 80, 175, 30, "Rotate by Degrees:", 30, g, false)
	_label(X + 0, Y + 160, 100, 30, "Scale by Percent:", 30, g, false)
	_label(X + 0, Y + 530, 100, 30, "Draw Bezier with Divisor:", 30, g, false)
	# auto mapper
	_label(X + 370, Y + 20, 175, 30, "Auto Mapper:", 30, g, false)
	_btn(X + 370, Y + 50, 175, 40, "AUTO MAP", 27, "_auto_map", [], g)
	_label(X + 370, Y + 110, 175, 30, "Density %:", 30, g, false)
	_number_box(X + 370, Y + 140, 120, 40, 27, "s:autoMapDensity", 10, g, 10, 400)
	am_stars_label = _label(X + 370, Y + 200, 175, 30, "", 30, g, false)
	_slider(X + 370, Y + 230, 175, 32, "autoMapStarsSlider", 140, 1, 40, g)
	am_stats_label = _label(X + 370, Y + 280, 175, 90, "", 24, g, false)
	_btn(X + 370, Y + 380, 175, 40, "LEARN FROM MAPS", 27, "_auto_map_learn", [], g)
	_btn(X + 370, Y + 430, 175, 40, "RESET LEARNING", 27, "_auto_map_reset", [], g)
	_label(X + 370, Y + 480, 175, 30, "Notes (0 = Auto):", 26, g, false)
	_number_box(X + 370, Y + 510, 140, 40, 27, "s:autoMapCount", 10, g, 0, 100000)
	am_quantum_label = _label(X + 370, Y + 560, 175, 30, "", 30, g, false)
	_slider(X + 370, Y + 590, 175, 32, "s:autoMapQuantumPct", 100, 1, 0, g)
	_btn(X + 370, Y + 640, 175, 40, "MORE OPTIONS", 27, "_auto_map_options", [], g)
	am_similar_label = _label(X + 0, Y + 630, 175, 30, "", 30, g, false)
	_slider(X + 0, Y + 665, 210, 32, "s:autoMapSimilarity", 100, 1, 0, g)

	# ------------------------------------------------ Playtest (Chromia's own player settings)
	g = "PLAYTEST"
	_dropdown(X + 0, Y + 50, 150, 40, 27, CAMERA_MODES, "cameraMode", g)
	_numeric(X + 175, Y + 50, 100, 40, 31, "p:noteScale", g, true)
	_numeric(X + 300, Y + 50, 100, 40, 31, "p:cursorScale", g, true)
	_check(X + 0, Y + 110, "Lock Cursor Within Grid", 27, "p:lockCursor", g)
	_check(X + 0, Y + 160, "Grid Guides", 27, "p:gridGuides", g)
	_numeric(X + 0, Y + 240, 115, 40, 31, "p:sensitivity", g, true)
	_numeric(X + 135, Y + 240, 115, 40, 31, "p:parallax", g, true)
	_numeric(X + 270, Y + 240, 115, 40, 31, "p:fov", g, true)
	_numeric(X + 0, Y + 325, 150, 40, 31, "p:approachDistance", g, true)
	_numeric(X + 235, Y + 325, 150, 40, 31, "p:hitWindow", g, true)
	_slider(X + 0, Y + 410, 400, 32, "playerAR", 149, 1, 39, g)
	_check(X + 0, Y + 460, "Approach Fade", 27, "approachFade", g, X + 225)
	_label(X + 235, Y + 460, 70, 30, "Speed:", 30, g, false)
	_dropdown(X + 305, Y + 455, 105, 40, 27, PLAYTEST_SPEEDS, "s:playtestSpeed", g)
	_btn(X + 0, Y + 520, 200, 40, "PLAY FROM START", 27, "_playtest", [true], g)
	_btn(X + 210, Y + 520, 200, 40, "PLAY HERE", 27, "_playtest", [false], g)
	_label(X + 0, Y + 20, 100, 30, "Camera Mode:", 30, g, false)
	_label(X + 175, Y + 20, 100, 30, "Note Size:", 30, g, false)
	_label(X + 300, Y + 20, 100, 30, "Cursor Size:", 30, g, false)
	_label(X + 0, Y + 210, 100, 30, "Sensitivity:", 30, g, false)
	_label(X + 135, Y + 210, 100, 30, "Parallax:", 30, g, false)
	_label(X + 270, Y + 210, 100, 30, "FOV:", 30, g, false)
	_label(X + 0, Y + 295, 100, 30, "Approach Distance:", 30, g, false)
	_label(X + 235, Y + 295, 100, 30, "Hit Window:", 30, g, false)
	player_ar_label = _label(X + 0, Y + 380, 400, 32, "", 30, g)

	# ------------------------------------------------ Snapping (1365, 222)
	X = 1365
	g = "SNAPPING"
	_check(X + 245, Y + 10, "Quantum", 27, "s:enableQuantum", g, 545)
	_check(X + 245, Y + 50, "Snap to Grid", 27, "s:quantumGridSnap", g, 545)
	_check(X + 245, Y + 90, "Auto-Advance", 27, "s:autoAdvance", g, 545)
	var bd = _slider(X + 245, Y + 170, 250, 32, "beatDivisor", 31, 0.5, 3, g)
	bd.shift_increment = 0.5
	_slider(X + 245, Y + 240, 250, 32, "s:quantumSnapping", 57, 1, 0, g)
	beat_div_label = _label(X + 245, Y + 140, 250, 32, "", 30, g)
	snapping_label = _label(X + 245, Y + 210, 250, 32, "", 30, g)
	qx_slider = _slider(X + 245, Y + 310, 250, 32, "s:quantumXOffset", 2, 0.05, 1, g)
	qy_slider = _slider(X + 245, Y + 380, 250, 32, "s:quantumYOffset", 2, 0.05, 1, g)
	qx_label = _label(X + 245, Y + 280, 250, 32, "", 30, g)
	qy_label = _label(X + 245, Y + 350, 250, 32, "", 30, g)

	# ------------------------------------------------ Graphics
	g = "GRAPHICS"
	_check(X + 245, Y + 10, "Autoplay", 26, "s:autoplay", g, 545)
	_check(X + 245, Y + 90, "Approach Squares", 26, "s:approachSquares", g, 545)
	_check(X + 245, Y + 130, "Grid Numbers", 26, "s:gridNumbers", g, 545)
	_check(X + 245, Y + 170, "Grid Letters", 26, "s:gridLetters", g, 545)
	_check(X + 245, Y + 210, "Quantum Grid Lines", 26, "s:quantumGridLines", g, 545)
	_slider(X + 245, Y + 290, 250, 32, "s:approachRate", 29, 1, 14, g)
	_slider(X + 245, Y + 370, 250, 32, "s:cursorPos", 100, 1, 40, g)
	ar_label = _label(X + 245, Y + 260, 250, 32, "", 28, g)
	cursor_pos_label = _label(X + 245, Y + 340, 250, 32, "", 28, g)
	_check(X + 245, Y + 50, "Smooth Autoplay Cursor", 26, "s:smoothAutoplay", g, 545)
	_check(X + 0, Y + 10, "3D Mode", 26, "s:mode3D", g, 240)
	_check(X + 0, Y + 50, "3D Hit Effect", 26, "s:mode3DHitEffect", g, 240)
	grid3d_label = _label(X + 0, Y + 100, 230, 32, "", 26, g)
	_slider(X + 0, Y + 130, 230, 32, "s:grid3DOpacity", 255, 1, 80, g)
	grid_zoom_label = _label(X + 0, Y + 180, 230, 32, "", 26, g)
	_slider(X + 0, Y + 210, 230, 32, "gridZoomSlider", 150, 5, 50, g)
	note_size_label = _label(X + 0, Y + 260, 230, 32, "", 26, g)
	_slider(X + 0, Y + 290, 230, 32, "noteSizeSlider", 175, 5, 75, g)
	# Chromia's lyrics (they show in the game's songs; saved in .chrm maps and
	# maps saved to the game): typed here, placed at the song's position.
	# EDIT ON TIMELINE opens them as objects on the track to move or change.
	var n_chromia := items.size()
	# (400 wide: the SFX / Music volume sliders are at the right edge under it)
	_label(X + 0, Y + 420, 400, 32, "LYRICS (CHROMIA)", 28, g, false, "color2")
	gfx_lyric_box = _textbox(X + 0, Y + 456, 400, 34, 26, g)
	gfx_lyric_box.placeholder_text = "Lyric text, Enter places it"
	gfx_lyric_box.connect("text_entered", self, "_on_gfx_lyric_entered")
	_check(X + 0, Y + 498, "Fade In", 26, "lyricFadeIn", g, 190)
	_check(X + 205, Y + 498, "Fade Out", 26, "lyricFadeOut", g, 195)
	_btn(X + 0, Y + 540, 195, 36, "CREATE", 26, "_create_gfx_lyric", [], g)
	_btn(X + 205, Y + 540, 195, 36, "ON TIMELINE", 26, "_lyrics_on_timeline", [], g)
	# (the song's timed lyrics from the internet: SSQEDialogs.auto_lyrics)
	_btn(X + 0, Y + 584, 195, 36, "AUTO LYRICS", 26, "_auto_lyrics", [], g)
	# (where the line is, its turn, size, font, colors, how long it stays, how it pops in: SSQEDialogs.lyric_style)
	_btn(X + 205, Y + 584, 195, 36, "TEXTBOX", 26, "_lyric_style", [], g)
	gfx_lyric_box.hint_tooltip = "\"-\" in front: a new line   \"-\" at the end: joins the next one   empty: clears the line"
	# SV: how fast the notes come, changing over the song (SSQEDialogs.sv_editor)
	_btn(X + 0, Y + 628, 400, 36, "SCROLL SPEED (SV)", 26, "_open_sv_window", [], g)
	for i in range(n_chromia, items.size()):
		_chromia_nodes.append(items[i].node)

	# ------------------------------------------------ Export
	g = "EXPORT"
	_btn(X + 275, Y + 20, 100, 40, "SAVE", 27, "_kb", ["save"], g)
	_btn(X + 385, Y + 20, 100, 40, "SAVE AS", 27, "_kb", ["saveAs"], g)
	_dropdown(X + 255, Y + 90, 250, 40, 27, EXPORT_TYPES, "exportType", g, "Export: ")
	_btn(X + 275, Y + 140, 210, 40, "EXPORT MAP", 27, "_export_map", [], g)
	replace_id_box = _textbox(X + 275, Y + 230, 210, 40, 27, g)
	_btn(X + 275, Y + 280, 210, 40, "REPLACE", 27, "_replace_id", [], g)
	_btn(X + 275, Y + 350, 210, 40, "CONVERT TO MP3", 27, "_convert_mp3", [], g)
	_label(X + 275, Y + 190, 210, 40, "Replace Audio ID", 30, g)
	_btn(X + 0, Y + 20, 210, 40, "CALCULATE SR/RP", 27, "_calc_sr", [], g)
	sr_label = _label(X + 10, Y + 70, 190, 320, "", 28, g, false)
	sr_label.valign = Label.VALIGN_TOP
	sr_label.autowrap = true

	# ------------------------------------------------ extra objects
	g = "special"
	for it in [["Beats", 0], ["Mines", 40], ["Glides", 80], ["Lyrics", 120], ["Fevers", 160], ["SV", 200], ["Note SV", 240], ["Arrows", 280], ["Modify Notes", 668]]:
		# (Lyrics also for Chromia: they show in its songs, saved in .chrm maps;
		# SV only for Chromia. Ghost notes are notes: PATTERNS > GHOST NOTES)
		special_buttons[it[0]] = _btn(10, 232 + it[1], 150, 30, it[0], 26, "_on_special_mode", [it[0]], "special_lyrics" if it[0] == "Lyrics" else ("special_chromia" if it[0] in ["SV", "Note SV", "Arrows"] else "special_nova"))
	# Chromia's SV (scroll speed, as in osu!mania): from a time on the notes come
	# this much faster or slower, eased over a time if you like. Placed at the
	# song's position (or the grid's middle key); selected ones are changed.
	_label(175, 232, 370, 30, "SCROLL SPEED (SV)", 26, "svnav", true, "color2")
	_label(175, 272, 165, 30, "Speed (x)", 24, "svnav", false)
	_number_box(345, 272, 200, 30, 26, "svMult", 0.05, "svnav", 0.0, 10.0)
	_label(175, 312, 165, 30, "Ease over (ms)", 24, "svnav", false)
	_number_box(345, 312, 200, 30, 26, "svDuration", 50, "svnav", 0.0, 600000.0)
	_dropdown(175, 352, 370, 30, 26, SSQEMap.EASING_STYLES, "svStyle", "svnav", "Easing: ")
	_dropdown(175, 392, 370, 30, 26, SSQEMap.EASING_DIRECTIONS, "svDirection", "svnav", "Direction: ")
	sv_create = _btn(175, 432, 370, 30, "CREATE AT CURSOR", 26, "_create_sv", [], "svnav")
	_btn(175, 472, 370, 30, "SV EDITOR: GRAPH AND PATTERNS", 26, "_open_sv_window", [], "svnav")
	var sv_help := _label(175, 512, 370, 150, "1 = normal speed, 2 = twice as fast, 0.5 = half, 0 = the notes stop.\nOnly how the notes are drawn changes: when to hit them stays the same.\nThe grid's middle key places one too. The green line over the track is the speed.", 20, "svnav", false)
	sv_help.valign = Label.VALIGN_TOP
	sv_help.autowrap = true
	# Chromia: a note's own SV. Select notes on the grid or the track, then set
	# how fast each comes (changing the box changes the selected ones at once)
	_label(175, 232, 370, 30, "NOTE SPEED (SV)", 26, "notesvnav", true, "color2")
	note_sv_count = _label(175, 272, 370, 30, "", 22, "notesvnav", true)
	_label(175, 312, 165, 30, "Speed (x)", 24, "notesvnav", false)
	_number_box(345, 312, 200, 30, 26, "noteSv", 0.05, "notesvnav", SSQEMap.NOTE_SV_MIN, SSQEMap.NOTE_SV_MAX)
	_btn(175, 352, 370, 30, "SET FOR SELECTED NOTES", 26, "_apply_note_sv", [], "notesvnav")
	_btn(175, 392, 370, 30, "BACK TO 1 (AS THE MAP'S SV)", 26, "_reset_note_sv", [], "notesvnav")
	var nsv_help := _label(175, 432, 370, 170, "Only the selected notes come this much faster or slower (on top of the map's SV): 2 = twice as fast, 0.5 = half. They're still hit at their time.\nNotes with their own speed show it in their corner.", 20, "notesvnav", false)
	nsv_help.valign = Label.VALIGN_TOP
	nsv_help.autowrap = true
	# Chromia: arrows on the screen. Placed at the song's position with these
	# boxes (the grid's keys: pointing toward the key); selected ones are changed
	_label(175, 232, 370, 30, "ARROWS", 26, "arrownav", true, "color2")
	var ay := 272
	for row in [["Stays (ms)", "arrowDur", 100, 0.0, 600000.0], ["Fade (ms)", "arrowFade", 50, 0.0, 20000.0],
			["X", "arrowX", 0.05, -4.0, 4.0], ["Y", "arrowY", 0.05, -4.0, 4.0],
			["Points (deg)", "arrowRot", 15, -720.0, 720.0], ["Size", "arrowSize", 0.1, 0.05, 8.0]]:
		_label(175, ay, 165, 30, row[0], 24, "arrownav", false)
		_number_box(345, ay, 200, 30, 26, row[1], row[2], "arrownav", row[3], row[4])
		ay += 40
	_label(175, ay, 165, 30, "Color", 24, "arrownav", false)
	arrow_color_box = _textbox(345, ay, 200, 30, 24, "arrownav")
	arrow_color_box.placeholder_text = "ffffff"
	arrow_color_box.text = "ffffff"
	arrow_color_box.connect("text_entered", self, "_on_arrow_color")
	arrow_color_box.connect("focus_exited", self, "_on_arrow_color", [""])
	arrow_create = _btn(175, ay + 40, 370, 30, "CREATE AT CURSOR", 26, "_create_arrow", [], "arrownav")
	var ar_help := _label(175, ay + 80, 370, 230, "The grid's keys place one at X / Y pointing toward the key (the middle key: as Points says).\nPoints: 0 right, 90 up, 180 left, -90 down. X / Y: -1 to 1 across the grid.\nStays 0: until the song ends. Drag its end on the track to change it.\nColor: like ffffff or ff0000.", 20, "arrownav", false)
	ar_help.valign = Label.VALIGN_TOP
	ar_help.autowrap = true
	lyric_box = _textbox(175, 232, 370, 30, 26, "lyric")
	lyric_box.connect("text_entered", self, "_on_lyric_entered")
	_check(175, 232 + 40, "Fade In", 26, "lyricFadeIn", "lyric", 545)
	_check(175, 232 + 80, "Fade Out", 26, "lyricFadeOut", "lyric", 545)
	lyric_create = _btn(175, 232 + 120, 370, 30, "CREATE", 26, "_create_lyric", [], "lyric")
	var info := _label(175, 232 + 160, 370, 400, "Lyric usage:\n> \"-\" prefix: Replace previous line\n> \"-\" suffix: Apply next lyric as a syllable\n    (Without a space in between)\n> Press 'Enter' in the lyric textbox to quickly place a lyric", 20, "lyric", false)
	info.valign = Label.VALIGN_TOP
	_check(175, 232, "Enable Easing", 26, "easingOn", "notenav", 545)
	_dropdown(175, 232 + 80, 370, 30, 26, ["In", "Out"], "easingDirection", "notenav", "Easing Direction: ")
	_dropdown(175, 232 + 40, 370, 30, 26, SSQEMap.EASING_STYLES, "easingStyle", "notenav", "Easing Style: ")
	_btn(175, 232 + 160, 370, 30, "Apply Modifications", 26, "_apply_note_mods", [], "notenav")
	var gs := _btn(10, 946, 175, 50, "", 24, "_cycle_game", [], "special")
	# (the PLAYTEST button's place is the game switch's here: playing is still one click)
	_btn(195, 946, 175, 50, "PLAY FROM START", 24, "_playtest", [true], "special")
	_btn(380, 946, 175, 50, "PLAY HERE", 24, "_playtest", [false], "special")
	gs.set_meta("game_switch", true)
	_btn(10, 172, 545, 50, "CLOSE EXTRA OBJECTS", 31, "_set_special", [false], "special")
	lyric_preview = _label(0, 860, 1920, 56, "", 48, "lyricpreview", true, "color2")

	# ------------------------------------------------ main controls
	copy_button = _btn(810, 273, 300, 42, "COPY MAP DATA", 27, "_copy_map_data")
	back_button = _btn(810, 774, 147, 42, "BACK TO MENU", 22, "_back")
	settings_button = _btn(963, 774, 147, 42, "SETTINGS", 22, "_open_settings")
	var tempo = _slider(1408, 1016, 512, 64, "tempoSlider", 1.4, 0.05, 0.9)
	tempo.set_meta("tempo", true)
	ed.timeline = load("res://scripts/editor/ssqe/SSQETimeline.gd").new()
	ed.timeline.ed = ed
	_add(ed.timeline, 0, 1016, 1344, 64, 0)
	_slider(1856, 760, 40, 256, "masterVolume", 1, 0.01, 0.25, "", true)
	_slider(1792, 760, 40, 256, "s:sfxVolume", 1, 0.01, 0.25, "", true)
	var Icon = load("res://scripts/editor/ssqe/SSQEIcon.gd")
	music_mute = Icon.new()
	music_mute.kind = "mute"
	music_mute.key = "muteMusic"
	music_mute.ed = ed
	_add(music_mute, 1866, 744, 20, 20, 0, "", "")
	sfx_mute = Icon.new()
	sfx_mute.kind = "mute"
	sfx_mute.key = "muteSfx"
	sfx_mute.ed = ed
	_add(sfx_mute, 1802, 744, 20, 20, 0, "", "")
	play_pause = Icon.new()
	play_pause.kind = "play"
	play_pause.ed = ed
	_add(play_pause, 1344, 1016, 64, 64, 0, "", "")

	toast_label = _label(0, 1000, 1920, 64, "", 42)
	toast_label.modulate.a = 0
	_label(565, 172, 80, 30, "Zoom:", 32, "", false)
	zoom_value_label = _label(640, 172, 80, 30, "", 32, "", false, "color2")
	click_mode_label = _label(810, 816, 300, 42, "", 30)
	tempo_label = _label(1408, 1048, 512, 30, "", 30)
	_label(1856, 720, 40, 30, "Music", 24)
	music_value_label = _label(1856, 996, 40, 30, "", 24)
	_label(1792, 720, 40, 30, "SFX", 24)
	sfx_value_label = _label(1792, 996, 40, 30, "", 24)
	current_time_label = _label(0, 1048, 64, 32, "", 26)
	current_ms_label = _label(0, 1012, 32, 32, "", 26)
	total_time_label = _label(1280, 1048, 64, 32, "", 26)
	notes_label = _label(0, 1048, 1344, 32, "", 30)

	# no keyboard (phones, tablets, headsets): buttons for the shortcuts, and
	# for what the wheel, the modifier keys and the right button do
	if no_keys():
		var acts := [["UNDO", "undo"], ["REDO", "redo"], ["COPY", "copy"], ["CUT", "cut"], ["PASTE", "paste"],
			["DELETE", "delete"], ["SELECT ALL", "selectAll"], ["DESELECT", "t:deselect"], ["SAVE", "save"],
			["<", "t:back"], [">", "t:forward"], ["ZOOM -", "t:zoomOut"], ["ZOOM +", "t:zoomIn"],
			["DIV -", "t:divDown"], ["DIV +", "t:divUp"], ["RANGE", "t:range"], ["CTRL", "t:ctrl"], ["SHIFT", "t:shift"]]
		# (the usual layout: two rows under the grid; phones: one row, T_BAR_Y)
		var per := 9
		var tw := (790.0 - 6 * (per - 1)) / per
		for i in range(acts.size()):
			var b := _btn(565 + (i % per) * (tw + 6), 890 + (i / per) * 56, tw, 50, acts[i][0], 20, "_kb", [acts[i][1]], "touch")
			items[items.size() - 1]["act"] = acts[i][1]
			touch_bar.append(b)
			if acts[i][1] in ["t:range", "t:ctrl", "t:shift"]:
				_hold_buttons[acts[i][1]] = b
	if touch_layout():
		_build_portrait()
	_update_nav_text()
	refresh_values()

# a phone held upright (P_* below): the nine keys that place notes, as on a
# keyboard (top row for the grid's top row), the beat divisor next to its
# buttons, and a button that brings back the Extra Objects panel
var p_keys := []
var p_div_label: Label
var p_objects: Button
var p_objects_open := true
func _build_portrait():
	var gk = ed.s.get("gridKeys", SSQESettings.GRID_KEYS)
	for i in 9:
		var name := ""
		if gk is Array and i < gk.size():
			name = OS.get_scancode_string(int(gk[i])) if typeof(gk[i]) in [TYPE_INT, TYPE_REAL] else str(gk[i])
		var b := _btn(0, 0, 10, 10, name.to_upper(), 60, "_kb", ["gridKey%d|%d" % [i % 3, i / 3]], "portrait")
		p_keys.append(b)
	p_div_label = _label(0, 0, 10, 10, "", 40, "portrait", true, "color2")
	p_objects = _btn(0, 0, 10, 10, "PANEL", 31, "_toggle_objects_panel", [], "portrait_special")

# upright the menu behind the editor is squeezed into a third of its width:
# it is covered (sideways it shows through, dimmed); the zoom number stands in
# the middle of its place between its two buttons
func _portrait_look():
	if background == null:
		return
	var port: bool = ed.portrait
	if port:
		background.color = Color(0.055, 0.05, 0.075, 1.0)
	if zoom_value_label != null:
		zoom_value_label.align = Label.ALIGN_CENTER if port else Label.ALIGN_LEFT
		zoom_value_label.valign = Label.VALIGN_CENTER if port else Label.VALIGN_TOP

func _toggle_objects_panel():
	p_objects_open = not p_objects_open
	layout()

func on_map_opened():
	if replace_id_box:
		replace_id_box.text = ""
	# (Extra Objects closes on opening a map; also when it's the same map back
	# from a playtest, which still has its Extra Objects view on)
	if special_on or (ed.map != null and int(ed.map.render_mode) != 0):
		_set_special(false)
	refresh_values()

# ================================================================== layout

func layout():
	var mn: float = min(ed.wd, ed.hd)
	var touch := touch_layout()
	var port: bool = touch and ed.portrait
	if touch:
		_portrait_look()
	for it in items:
		var n: Control = it.node
		var g: Array = _portrait_geom(it) if port else (_touch_geom(it) if touch else [it.x, it.y, it.w, it.h, it.ts])
		it["p_hide"] = port and g[2] <= 0
		var r: Rect2 = ed.stage_rect(g[0], g[1], g[2], g[3], it.stretch)
		n.rect_position = r.position
		n.rect_size = r.size
		if g[4] > 0:
			var f: DynamicFont = ed.text_font(g[4], mn)
			# (a button's text shrinks to fit, as SSQE's narrower font would)
			if n is Button and not n is CheckBox and not n is OptionButton and n.text != "":
				var avail: float = r.size.x - 6
				var tw: float = f.get_string_size(n.text).x
				if tw > avail and tw > 0:
					f = ed.font(int(max(6, floor(f.size * avail / tw))))
			n.add_font_override("font", f)
			if n is CheckBox and L.on(ed.s):
				_legacy_check_icons(n, r.size.y)
			if n is OptionButton:
				n.get_popup().add_font_override("font", f)
			elif n is SpinBox:
				n.get_line_edit().add_font_override("font", f)
	if not touch:
		_layout_grid_buttons()
	_apply_visibility()
	if touch:
		_raise_drawers()

# phones: an open drawer lies over everything else (the shortcut row and the
# timeline were made after it), and the editor's windows over the drawer
func _raise_drawers():
	for it in items:
		if it.group == "drawer_left" or it.group == "drawer_right":
			if it.node.visible:
				it.node.raise()
	for it in items:
		var g: String = it.group
		if (g in LEFT_NAVS or g in RIGHT_NAVS or g in ["special_nova", "lyric", "notenav", "svnav", "arrownav"]) and it.node.visible:
			it.node.raise()
	if ed.dialogs:
		ed.dialogs.raise()

# ------------------------------------------------------------------ phones
# The same controls, placed for fingers on the same 1920x1080 stage:
#   the track on top and the timeline at the bottom are taller, the grid in
#   the middle is nearly twice as big (SSQEEditor._layout);
#   the panel buttons stand in a column on each side (OPTIONS ... on the
#   left with BACK TO MENU, SETTINGS and COPY MAP DATA; SNAPPING ... on the
#   right over the volume sliders);
#   a panel opens as a drawer over the grid, one and a half times the size,
#   and closes with its button;
#   the shortcut buttons are one row over the timeline.
const T_TRACK_H := 110.0
const T_GRID := 560.0
const T_BAR_Y := 878.0
const T_BAR_H := 98.0
const T_TL_Y := 990.0
const T_TL_H := 90.0
const T_STACK_W := 230.0
const T_SLOT_Y := 236.0
const T_SLOT_H := 80.0
const T_SLOT_STEP := 90.0
const T_DRAWER_K := 1.5
# where a panel's own controls end on the stage (they all start at 232)
const T_BOTTOM := {"OPTIONS": 552, "TIMING": 652, "PATTERNS": 919, "PLAYTEST": 782, "SNAPPING": 634, "GRAPHICS": 870, "EXPORT": 612, "special": 930}

func _slot(i: int, right := false) -> Array:
	return [1920.0 - 10.0 - T_STACK_W if right else 10.0, T_SLOT_Y + i * T_SLOT_STEP, T_STACK_W, T_SLOT_H]

# a drawer's [x, y, scale] (its controls' stage x / y of 10 or 1365 / 232 land there)
func _drawer(panel: String, right: bool) -> Array:
	var tall: float = float(T_BOTTOM.get(panel, 900)) - 232.0
	var k: float = T_DRAWER_K
	var y: float = T_SLOT_Y
	if tall * k > T_BAR_Y - 20.0 - y:
		# (too long for under the track: the whole height, as big as fits)
		y = 24.0
		k = min(T_DRAWER_K, (1080.0 - 2 * y) / tall)
	var x: float = 10.0 + T_STACK_W + 22.0
	if right:
		x = 1920.0 - 10.0 - T_STACK_W - 22.0 - 545.0 * k
	return [x, y, k]

func _touch_geom(it: Dictionary) -> Array:
	var n = it.node
	var g: String = it.group
	# the panels' own controls: in their drawer
	if g in LEFT_NAVS or g in ["special_nova", "lyric", "notenav", "svnav", "arrownav"]:
		var d: Array = _drawer(g if g in LEFT_NAVS else "special", false)
		return [d[0] + (it.x - 10.0) * d[2], d[1] + (it.y - 232.0) * d[2], it.w * d[2], it.h * d[2], it.ts * d[2]]
	if g in RIGHT_NAVS:
		var d2: Array = _drawer(g, true)
		return [d2[0] + (it.x - 1365.0) * d2[2], d2[1] + (it.y - 232.0) * d2[2], it.w * d2[2], it.h * d2[2], it.ts * d2[2]]
	if g == "drawer_left" or g == "drawer_right":
		var right: bool = g == "drawer_right"
		var open: String = right_nav if right else ("special" if special_on else left_nav)
		var d3: Array = _drawer(open, right)
		var tall: float = (float(T_BOTTOM.get(open, 900)) - 232.0) * d3[2]
		return [d3[0] - 14.0, d3[1] - 14.0, 545.0 * d3[2] + 28.0, tall + 28.0, 0]
	# the panel buttons: a column on each side
	for i in LEFT_NAVS.size():
		if nav_buttons.get(LEFT_NAVS[i]) == n:
			return _slot(i) + [34.0]
	for i in RIGHT_NAVS.size():
		if nav_buttons.get(RIGHT_NAVS[i]) == n:
			return _slot(i, true) + [34.0]
	if g == "special":
		# (Extra Objects: its two buttons take the column's first places)
		return _slot(0 if it.y < 500 else 1) + [30.0]
	if n == back_button:
		return _slot(4) + [30.0]
	if n == settings_button:
		return _slot(5) + [30.0]
	if n == copy_button:
		return _slot(6) + [30.0]
	if g == "touch":
		var i2: int = touch_bar.find(n)
		var w: float = (1900.0 - 6.0 * (touch_bar.size() - 1)) / max(1, touch_bar.size())
		return [10.0 + i2 * (w + 6.0), T_BAR_Y, w, T_BAR_H, 27.0]
	# the bottom row: timeline, play button, playback speed
	if n == ed.timeline:
		return [0, T_TL_Y, 1250, T_TL_H, 0]
	if n == play_pause:
		return [1255, T_TL_Y, T_TL_H, T_TL_H, 0]
	if n.has_meta("tempo"):
		return [1355, T_TL_Y, 555, T_TL_H, 0]
	if n == tempo_label:
		return [1355, 1042, 555, 34, 32]
	if n == current_time_label:
		return [4, 1042, 90, 34, 30]
	if n == current_ms_label:
		return [4, T_TL_Y, 90, 34, 30]
	if n == total_time_label:
		return [1156, 1042, 90, 34, 30]
	if n == notes_label:
		return [0, 1042, 1250, 34, 32]
	if n == toast_label:
		return [0, 2 * T_TRACK_H + 10, 1920, 64, 44]
	if n == click_mode_label:
		return [810, 540 + T_GRID / 2 + 8, 300, 42, 32]
	if n == lyric_preview:
		return [0, 540 + T_GRID / 2 - 60, 1920, 56, 48]
	if n == zoom_value_label:
		return [350, T_SLOT_Y - 2, 120, 40, 36]
	if n is Label and n.text == "Zoom:":
		return [264, T_SLOT_Y - 2, 90, 40, 36]
	# the two volume sliders with their icons and numbers: under the right column
	if g == "" and it.x >= 1780 and it.y >= 700 and it.y < 1010:
		var sx := T_STACK_W / 148.0
		var sy := (T_BAR_Y - 16.0 - 520.0) / 306.0
		return [1680.0 + (it.x - 1772.0) * sx, 520.0 + (it.y - 720.0) * sy, it.w * sx, it.h * (sy if it.h > 60 else 1.3), it.ts * 1.3]
	return [it.x, it.y, it.w, it.h, it.ts]

# ------------------------------------------------------------------ phones, upright
# The same controls again on a stage of 1080 x 1920 (SSQEEditor._layout):
#   a row of buttons on top (back, settings, copy map data, save);
#   the track under it, then the beat divisor and zoom;
#   the grid in the middle with the editing shortcuts in a column on its left
#   and the volumes on its right;
#   nine keys under the grid that place a note at the cursor, as the
#   keyboard's do; then scrolling and the held modifiers, the panels' tabs,
#   and the timeline with play and speed at the bottom.
#   A panel opens over the grid, nearly twice its size, and closes with its tab.
const P_W := 1080.0
const P_H := 1920.0
const P_M := 12.0 # the margin at the sides
const P_TOP_Y := 10.0
const P_TOP_H := 90.0
const P_TRACK_Y := 108.0
const P_TRACK_H := 130.0 # (the track is two of these high)
const P_ROW_Y := 378.0
const P_ROW_H := 86.0
const P_GRID_Y := 474.0
const P_GRID := 580.0
const P_PAD_Y := 1096.0
const P_PAD_H := 114.0
const P_MODE_Y := 1466.0
const P_TABS_Y := 1562.0
const P_TL_Y := 1660.0
const P_TL_H := 100.0
const P_TEMPO_Y := 1770.0
const P_TEMPO_H := 80.0
const P_LEFT := ["undo", "redo", "copy", "cut", "paste", "delete"]

# n of `count` buttons in a row between the margins: [x, w]
func _p_cell(i: int, count: int, gap := 8.0) -> Array:
	var w: float = (P_W - 2 * P_M - gap * (count - 1)) / count
	return [P_M + i * (w + gap), w]

func _p_drawer(panel: String) -> Array:
	var tall: float = float(T_BOTTOM.get(panel, 900)) - 232.0
	var bottom: float = P_TABS_Y - 12.0
	var k: float = (P_W - 2 * P_M - 28.0) / 545.0
	if tall * k + 28.0 > bottom - 24.0:
		k = (bottom - 24.0 - 28.0) / tall
	var w: float = 545.0 * k
	return [(P_W - w) / 2.0, bottom - 14.0 - tall * k, k]

func _portrait_geom(it: Dictionary) -> Array:
	var n = it.node
	var g: String = it.group
	# the panels' own controls: in the drawer over the grid
	if g in LEFT_NAVS or g in ["special_nova", "special_lyrics", "special_chromia", "lyric", "notenav", "svnav", "arrownav"]:
		var d: Array = _p_drawer(g if g in LEFT_NAVS else "special")
		return [d[0] + (it.x - 10.0) * d[2], d[1] + (it.y - 232.0) * d[2], it.w * d[2], it.h * d[2], it.ts * d[2]]
	if g in RIGHT_NAVS:
		var d2: Array = _p_drawer(g)
		return [d2[0] + (it.x - 1365.0) * d2[2], d2[1] + (it.y - 232.0) * d2[2], it.w * d2[2], it.h * d2[2], it.ts * d2[2]]
	if g == "drawer_left" or g == "drawer_right":
		var open: String = right_nav if g == "drawer_right" else ("special" if special_on else left_nav)
		var d3: Array = _p_drawer(open)
		var tall: float = (float(T_BOTTOM.get(open, 900)) - 232.0) * d3[2]
		return [d3[0] - 14.0, d3[1] - 14.0, 545.0 * d3[2] + 28.0, tall + 28.0, 0]
	if n == background or n == fever_preview:
		return [0, -300, P_W, P_H + 600, 0] # (behind the notch and the home bar too)
	# the tabs: the seven panels in a row (Extra Objects: its own three take the left four places)
	var tabs: Array = LEFT_NAVS + RIGHT_NAVS
	for i in tabs.size():
		if nav_buttons.get(tabs[i]) == n:
			var c: Array = _p_cell(i, tabs.size(), 6.0)
			return [c[0], P_TABS_Y, c[1], P_ROW_H, 34.0]
	if g == "special":
		# (CLOSE EXTRA OBJECTS over two places, the game's name in the third)
		var close: bool = it.y < 500
		var c2: Array = _p_cell(0 if close else 2, 7, 6.0)
		return [c2[0], P_TABS_Y, c2[1] * 2 + 6.0 if close else c2[1], P_ROW_H, 30.0]
	if n == p_objects:
		var c3: Array = _p_cell(3, 7, 6.0)
		return [c3[0], P_TABS_Y, c3[1], P_ROW_H, 30.0]
	# the top row
	var top := [back_button, settings_button, copy_button]
	if n in top:
		var c4: Array = _p_cell(top.find(n), 4)
		return [c4[0], P_TOP_Y, c4[1], P_TOP_H, 34.0]
	# the nine keys
	var ki: int = p_keys.find(n)
	if ki != -1:
		var c5: Array = _p_cell(ki % 3, 3, 9.0)
		return [c5[0], P_PAD_Y + (ki / 3) * (P_PAD_H + 9.0), c5[1], P_PAD_H, 64.0]
	if n == p_div_label:
		return [166, P_ROW_Y, 200, P_ROW_H, 46.0]
	if g == "touch":
		var act: String = String(it.get("act", ""))
		var side: float = (P_W - P_GRID) / 2.0 - P_M - 12.0 # (the columns beside the grid)
		var li: int = P_LEFT.find(act)
		if li != -1:
			var sh: float = (P_GRID - 8.0 * (P_LEFT.size() - 1)) / P_LEFT.size()
			return [P_M, P_GRID_Y + li * (sh + 8.0), side, sh, 34.0]
		match act:
			"save":
				var c6: Array = _p_cell(3, 4)
				return [c6[0], P_TOP_Y, c6[1], P_TOP_H, 34.0]
			"selectAll":
				return [P_W - P_M - side, P_GRID_Y + P_GRID - 180.0, side, 86.0, 30.0]
			"t:deselect":
				return [P_W - P_M - side, P_GRID_Y + P_GRID - 86.0, side, 86.0, 30.0]
			"t:divDown":
				return [P_M, P_ROW_Y, 150, P_ROW_H, 34.0]
			"t:divUp":
				return [370, P_ROW_Y, 150, P_ROW_H, 34.0]
			"t:zoomOut":
				return [560, P_ROW_Y, 150, P_ROW_H, 30.0]
			"t:zoomIn":
				return [918, P_ROW_Y, 150, P_ROW_H, 30.0]
		var mi: int = ["t:back", "t:forward", "t:range", "t:ctrl", "t:shift"].find(act)
		if mi != -1:
			var c7: Array = _p_cell(mi, 5)
			return [c7[0], P_MODE_Y, c7[1], P_ROW_H, 36.0]
		return [0, 0, 0, 0, 0]
	# the bottom: play, the timeline, the speed
	if n == play_pause:
		return [P_M, P_TL_Y, P_TL_H, P_TL_H, 0]
	if n == ed.timeline:
		return [P_M + P_TL_H + 8.0, P_TL_Y, P_W - 2 * P_M - P_TL_H - 8.0, P_TL_H, 0]
	if n == current_ms_label:
		return [P_M + P_TL_H + 12.0, P_TL_Y, 130, 34, 30]
	if n == current_time_label:
		return [P_M + P_TL_H + 12.0, P_TL_Y + P_TL_H - 36.0, 130, 34, 30]
	if n == total_time_label:
		return [P_W - P_M - 134.0, P_TL_Y + P_TL_H - 36.0, 130, 34, 30]
	if n == notes_label:
		return [P_M + P_TL_H + 8.0, P_TL_Y + P_TL_H - 36.0, P_W - 2 * P_M - P_TL_H - 8.0, 34, 32]
	if n.has_meta("tempo"):
		return [P_M, P_TEMPO_Y, P_W - 2 * P_M, P_TEMPO_H, 0]
	if n == tempo_label:
		return [P_M, P_TEMPO_Y + P_TEMPO_H - 38.0, P_W - 2 * P_M, 36, 32]
	if n == toast_label:
		return [0, P_TEMPO_Y + P_TEMPO_H + 4.0, P_W, 60, 42]
	if n == click_mode_label:
		return [(P_W - P_GRID) / 2.0, P_GRID_Y + P_GRID + 2.0, P_GRID, 36, 34]
	if n == lyric_preview:
		return [0, P_GRID_Y + P_GRID - 70.0, P_W, 60, 46]
	if n == zoom_value_label:
		return [714, P_ROW_Y, 200, P_ROW_H, 46.0]
	# the two volume sliders with their icons and numbers: right of the grid
	if g == "" and it.x >= 1780 and it.y >= 700 and it.y < 1010:
		var side2: float = (P_W - P_GRID) / 2.0 - P_M - 12.0
		var sx: float = side2 / 148.0
		var sy: float = (P_GRID - 200.0) / 306.0
		return [P_W - P_M - side2 + (it.x - 1772.0) * sx, P_GRID_Y + (it.y - 720.0) * sy, it.w * sx, it.h * (sy if it.h > 60 else 1.3), it.ts * 1.5]
	# (anything else has no place upright: the "Zoom:" word, ...)
	return [0, 0, 0, 0, 0]

# Grid Zoom moves the buttons above and below the grid with it
func _layout_grid_buttons():
	var size := 300.0 * clamp(float(ed.s.gridZoom) / 100.0, 0.5, 2.0)
	var top := 540.0 - size / 2
	var bottom := 540.0 + size / 2
	var cy := top - 117
	var by := bottom + 84
	var ly := bottom + 126
	if top - 117 < 175:
		cy = bottom + 16
		by = bottom + 64
		ly = bottom + 108
	for it in items:
		if it.node == copy_button:
			it.y = cy
		elif it.node == back_button or it.node == settings_button:
			it.y = by
		elif it.node == click_mode_label:
			it.y = ly
		else:
			continue
		var r: Rect2 = ed.stage_rect(it.x, it.y, it.w, it.h, it.stretch)
		it.node.rect_position = r.position
		it.node.rect_size = r.size

func _group_visible(g: String) -> bool:
	match g:
		"":
			return true
		"standard":
			return not special_on
		"OPTIONS", "TIMING", "PATTERNS", "PLAYTEST":
			return not special_on and left_nav == g
		"SNAPPING", "GRAPHICS", "EXPORT":
			return right_nav == g
		"special":
			return special_on
		"special_nova":
			return special_on and SSQEMap.ss(ed.s.modchartGame) == "Novastra" and _objects_shown()
		"special_lyrics":
			return special_on and SSQEMap.ss(ed.s.modchartGame) in ["Novastra", "Chromia"] and _objects_shown()
		"special_chromia":
			return special_on and SSQEMap.ss(ed.s.modchartGame) == "Chromia" and _objects_shown()
		"svnav":
			return special_on and special_mode == "SV" and _objects_shown()
		"arrownav":
			return special_on and special_mode == "Arrows" and _objects_shown()
		"notesvnav":
			return special_on and special_mode == "Note SV" and _objects_shown()
		"lyric":
			return special_on and special_mode == "Lyrics" and _objects_shown()
		"notenav":
			return special_on and special_mode == "Modify Notes" and _objects_shown()
		"lyricpreview":
			# (also on the main screen while the map has lyrics: GRAPHICS > Lyrics)
			return (special_on and (special_mode == "Lyrics" or special_mode == "")) or (not special_on and _has_lyrics())
		"fever":
			return false
		"touch":
			return true
		"drawer_left":
			if ed.portrait and special_on:
				return p_objects_open
			return left_nav != "" or special_on
		"portrait":
			return ed.portrait
		"portrait_special":
			return ed.portrait and special_on
		"drawer_right":
			return right_nav != ""
	return true

# (upright, the Extra Objects panel lies over the grid: it can be put away, P_*)
func _objects_shown() -> bool:
	return not ed.portrait or p_objects_open

func _apply_visibility():
	for it in items:
		var vis := _group_visible(it.group)
		if it.get("p_hide", false) and ed.portrait:
			vis = false
		if it.node == qx_slider or it.node == qy_slider or it.node == qx_label or it.node == qy_label:
			vis = vis and not ed.s.oldQuantumSnap
		if vis and _chromia_nodes.has(it.node):
			vis = chromia_map()
		if vis and it.group == "PATTERNS":
			var pg: int = patterns_page if chromia_map() else 1
			vis = (pg == 2) == _page2.has(it.node)
		it.node.visible = vis

func _patterns_page(n: int):
	patterns_page = n
	_apply_visibility()

func _update_nav_text():
	for k in nav_buttons:
		var on: bool = k == left_nav or k == right_nav
		nav_buttons[k].text = ("[%s]" % k) if on else k
	for k in special_buttons:
		special_buttons[k].text = ("[%s]" % k) if k == special_mode else k

# ================================================================== per frame (GuiWindowEditor.Render)

var _refreshing := false
var _refresh_t := 0
func refresh_values():
	if ed.map == null:
		return
	_refreshing = true
	var focus = ed.get_focus_owner()
	for it in items:
		var key: String = it.bind.get("key", "")
		if key == "":
			continue
		var n = it.node
		match it.kind:
			"check":
				var v := bool(get_value(key))
				if n.pressed != v:
					n.pressed = v
			"numeric":
				if n != focus:
					var v2 = get_value(key)
					var t: String = SSQEMap.fmt(float(v2)) if it.bind.get("float", false) else str(int(v2))
					if n.text != t:
						n.text = t
			"numberbox":
				if n.get_line_edit() != focus:
					var v3 := float(get_value(key))
					if n.value != v3:
						n.value = v3
			"slider":
				if not n.dragging:
					var v4 := float(get_value(key))
					if n.value != v4:
						n.value = v4
						n.update()
			"dropdown":
				var v5 := SSQEMap.ss(get_value(key))
				var opts: Array = it.bind.options
				var i := opts.find(v5)
				if i >= 0 and n.selected != i:
					n.select(i)
	_refreshing = false

func update():
	var s: Dictionary = ed.s
	var map = ed.map
	if map == null:
		return
	_refresh_t += 1
	if _refresh_t % 6 == 0:
		refresh_values()
		if _player_dirty:
			_player_dirty = false
			Rhythia.save_settings()
	var t: float = ed.current_time()
	var total: float = ed.total_time()
	zoom_value_label.text = "%d%%" % int(round(map.zoom * 100))
	var mode: String = ed.click_mode()
	click_mode_label.text = "Click: " + ("Select" if mode == "select" else "Place")
	click_mode_label.visible = mode != "both"
	beat_div_label.text = "Beat Divisor: " + SSQEMap.fmt(round(map.beat_divisor * 10) / 10 + 1)
	if p_div_label != null:
		p_div_label.text = "1/" + SSQEMap.fmt(round(map.beat_divisor * 10) / 10 + 1)
	snapping_label.text = "Quantum Divisor: %d" % int(round(float(s.quantumSnapping) + 3))
	qx_label.text = "Quantum X Offset: " + SSQEMap.fmt(round((float(s.quantumXOffset) - 1) * 100) / 100)
	qy_label.text = "Quantum Y Offset: " + SSQEMap.fmt(round((float(s.quantumYOffset) - 1) * 100) / 100)
	ar_label.text = "Approach Rate: %d" % int(round(float(s.approachRate) + 1))
	player_ar_label.text = "Player Approach Rate: %d" % int(round(float(Rhythia.approach_rate)))
	cursor_pos_label.text = "Cursor Position: %d%%" % int(abs(round(float(s.cursorPos))))
	grid3d_label.text = "3D Grid Opacity: %d%%" % int(round(float(s.grid3DOpacity) / 255.0 * 100))
	grid_zoom_label.text = "Grid Zoom: %d%%" % int(s.gridZoom)
	note_size_label.text = "Note Size: %d%%" % int(s.gridNoteSize)
	tempo_label.text = "PLAYBACK SPEED - %d%%" % int(round(map.tempo() * 100))
	music_value_label.text = str(int(abs(round(float(s.masterVolume) * 100))))
	sfx_value_label.text = str(int(abs(round(float(s.sfxVolume) * 100))))
	am_stars_label.text = "Stars: %.1f" % float(s.autoMapStars)
	am_quantum_label.text = "Quantum: %d%%" % int(round(float(s.autoMapQuantumPct)))
	am_similar_label.text = "Auto Map Like This Map: %d%%" % int(round(float(s.autoMapSimilarity)))
	am_stats_label.text = ed.page.auto_map_stats_text() if ed.page and ed.page.has_method("auto_map_stats_text") else ""
	current_time_label.text = _fmt_time(t)
	total_time_label.text = _fmt_time(total)
	# the ms label follows the timeline's marker
	var tr: Rect2 = ed.stage_rect(0, 1016, 1344, 64)
	var progress := t / total if total > 0 else 0.0
	current_ms_label.text = _comma(int(t)) + "ms"
	var mr: Vector2 = current_ms_label.rect_size
	current_ms_label.rect_position.x = tr.position.x + tr.size.y / 2 + (tr.size.x - tr.size.y) * progress - mr.x / 2
	match map.render_mode:
		RM.NOTES:
			notes_label.text = "%s Notes" % _comma(map.notes.items.size())
		RM.VFX:
			notes_label.text = "%s Objects" % _comma(map.vfx_objects.items.size())
		_:
			notes_label.text = "%s Objects" % _comma(map.special_objects.items.size())
	# game switch text
	for it in items:
		if it.node.has_meta("game_switch"):
			it.node.text = "GAME: " + SSQEMap.ss(s.modchartGame)
	# lyrics / fever previews
	if not special_on:
		var lp0 := _group_visible("lyricpreview")
		lyric_preview.visible = lp0
		if lp0:
			var r0: Array = ed.lyric_preview()
			lyric_preview.text = "" if chromia_map() else r0[0]
			lyric_preview.modulate.a = r0[1]
	if special_on:
		var lp := _group_visible("lyricpreview")
		lyric_preview.visible = lp
		if lp:
			var sel: Array = map.special_objects.selected
			lyric_create.text = "EDIT" if sel.size() == 1 else "CREATE"
			var r: Array = ed.lyric_preview()
			lyric_preview.text = "" if chromia_map() else r[0]
			lyric_preview.modulate.a = r[1]
		var sl = null
		if map.special_objects.selected.size() == 1 and map.special_objects.selected[0].id == 15:
			sl = map.special_objects.selected[0]
		if sl and sl != ed.last_selected_lyric:
			lyric_box.text = sl.text
			lyric_fade_in = sl.fade_in
			lyric_fade_out = sl.fade_out
		ed.last_selected_lyric = sl
		var ssv = null
		var sv_sel := 0
		for o in map.special_objects.selected:
			if o.id == 30:
				sv_sel += 1
				ssv = o
		if sv_sel != 1:
			ssv = null
		if ssv and ssv != last_selected_sv:
			sv_mult = ssv.mult
			sv_dur = ssv.duration
			sv_style = ssv.style
			sv_dir = ssv.direction
			refresh_values()
		last_selected_sv = ssv
		var sar = null
		var ar_sel := 0
		for o in map.special_objects.selected:
			if o.id == SSQEMap.OBJ_ARROW:
				ar_sel += 1
				sar = o
		if ar_sel != 1:
			sar = null
		if sar and sar != last_selected_arrow:
			var fa: Dictionary = load("res://scripts/content/ChromiaMap.gd").full_arrow(sar.lstyle)
			arrow_dur = int(sar.duration)
			arrow_fade = int(fa.fade)
			arrow_x = float(fa.x)
			arrow_y = float(fa.y)
			arrow_rot = float(fa.rot)
			arrow_size = float(fa.size)
			arrow_color = String(fa.color)
			_show_arrow_color()
			refresh_values()
		last_selected_arrow = sar
		if arrow_create:
			arrow_create.text = ("EDIT %d SELECTED" % ar_sel) if ar_sel > 0 else "CREATE AT CURSOR"
		if sv_create:
			sv_create.text = ("EDIT %d SELECTED" % sv_sel) if sv_sel > 0 else "CREATE AT CURSOR"
		var sn = null
		if map.object_mode == SSQEMap.OBJ_NOTE and not map.notes.selected.empty():
			sn = map.notes.selected[0]
		if special_mode == "Note SV" and note_sv_count:
			var ns: int = map.notes.selected.size()
			note_sv_count.text = ("%d NOTE%s SELECTED" % [ns, "" if ns == 1 else "S"]) if ns > 0 else "SELECT NOTES ON THE GRID OR TRACK"
			if sn and sn != ed.last_selected_note:
				note_sv = sn.nsv
				refresh_values()
		if sn and sn != ed.last_selected_note:
			easing_on = sn.enable_easing
			easing_style = sn.style
			easing_direction = min(sn.direction, 1)
		ed.last_selected_note = sn
		var fv := false
		if map.object_mode == SSQEMap.OBJ_DISABLED or map.object_mode == SSQEMap.OBJ_FEVER:
			for o in map.special_objects.items:
				if o.id == 16 and t >= o.ms and t <= o.ms + o.duration:
					fv = true
					break
		fever_preview.visible = fv
	else:
		fever_preview.visible = false
	# background
	background.color = Color(30 / 255.0, 30 / 255.0, 30 / 255.0, _bg_opacity(s))
	_portrait_look()
	# toast
	if toast_t > 0:
		toast_t -= ed.get_process_delta_time()
		toast_label.modulate.a = clamp(toast_t / 0.5, 0, 1)

# Legacy UI: SSQE's solid background unless you changed the opacity
static func _bg_opacity(s: Dictionary) -> float:
	var o := float(s.editorBGOpacity)
	if L.on(s) and int(o) == 170: # (Chromia's default; SSQE's is 255)
		o = 255.0
	return o / 255.0

# Chromia's look or Legacy UI (SSQE+'s): the theme, checkbox and label
# colours and the sliders' colours (fonts: ed.font)
func apply_look():
	var legacy := L.on(ed.s)
	ed._fonts.clear()
	theme = L.make_theme(ed.s) if legacy else load("res://uitheme.tres")
	var c1: Color = SSQESettings.color(ed.s, "color1")
	var c2: Color = SSQESettings.color(ed.s, "color2")
	for it in items:
		var n = it.node
		if not is_instance_valid(n):
			continue
		if n is Button or n is LineEdit or n is OptionButton:
			n.theme = theme
		if n is CheckBox:
			for k in ["font_color", "font_color_hover", "font_color_pressed", "font_color_hover_pressed", "font_color_focus"]:
				n.add_color_override(k, c1 if legacy else TEXT)
			if not legacy:
				for k in ["checked", "unchecked"]:
					n.add_icon_override(k, null) # (back to the theme's)
		elif n is Label and it.has("color_key"):
			n.add_color_override("font_color", SSQESettings.color(ed.s, it.color_key))
		elif n is SSQESlider:
			n.line_color = c2 if legacy else SSQESlider.ACCENT
			n.dot_color = c1 if legacy else SSQESlider.LILAC
			n.update()
	if toast_label:
		toast_label.add_font_override("font", ed.font(int(32 * ed.hd)))

var _check_icon_cache := {}
func _legacy_check_icons(c: CheckBox, h: float):
	var px := int(round(h))
	var c2: Color = SSQESettings.color(ed.s, "color2")
	var key := "%d|%s" % [px, c2.to_html()]
	if not _check_icon_cache.has(key):
		_check_icon_cache[key] = L.checkbox_icons(px, c2)
	var ic: Array = _check_icon_cache[key]
	c.add_icon_override("unchecked", ic[0])
	c.add_icon_override("checked", ic[1])
	c.add_constant_override("hseparation", int(px * 0.15))

func show_toast(text: String, c: Color):
	if toast_label == null:
		return
	toast_label.text = text
	toast_label.add_color_override("font_color", c)
	toast_t = 2.0
	toast_label.modulate.a = 1

static func _fmt_time(ms: float) -> String:
	var t := int(max(ms, 0))
	return "%d:%02d" % [t / 60000, (t % 60000) / 1000]

static func _comma(n: int) -> String:
	var neg := n < 0
	var s := str(abs(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if neg else "") + s + out

# ================================================================== actions

func _kb(bind: String):
	if not bind.begins_with("t:"):
		ed.run_keybind(bind)
		return
	# the bar's own buttons (no keyboard, wheel or right button)
	match bind:
		"t:deselect":
			ed.map.selected_point = null
			ed.map.clear_selected()
		"t:back":
			ed.scroll(true)
		"t:forward":
			ed.scroll(false)
		"t:zoomOut":
			ed.map.increment_zoom(-1)
		"t:zoomIn":
			ed.map.increment_zoom(1)
		"t:divDown":
			ed.map.beat_divisor = clamp(ed.map.beat_divisor - 1.0, 0, 31)
		"t:divUp":
			ed.map.beat_divisor = clamp(ed.map.beat_divisor + 1.0, 0, 31)
		"t:range":
			range_mode = not range_mode
		"t:ctrl":
			hold_ctrl = not hold_ctrl
		"t:shift":
			hold_shift = not hold_shift
	for k in _hold_buttons:
		var on: bool = range_mode if k == "t:range" else (hold_ctrl if k == "t:ctrl" else hold_shift)
		var name: String = k.substr(2).to_upper()
		_hold_buttons[k].text = ("[%s]" % name) if on else name

func _on_left_nav(name: String):
	left_nav = "" if left_nav == name else name
	if touch_layout() and left_nav != "":
		right_nav = "" # (one drawer at a time: they would lie over each other)
	ed.s.lastLeftNav = left_nav
	ed.settings_changed()
	_update_nav_text()
	if touch_layout():
		layout()
	else:
		_apply_visibility()

func _on_right_nav(name: String):
	right_nav = "" if right_nav == name else name
	if touch_layout() and right_nav != "":
		left_nav = ""
	ed.s.lastRightNav = right_nav
	ed.settings_changed()
	_update_nav_text()
	if touch_layout():
		layout()
	else:
		_apply_visibility()

func _set_special(on: bool):
	special_on = on
	special_mode = ""
	ed.set_special(on)

func on_special_changed(on: bool):
	special_on = on
	special_mode = ""
	p_objects_open = true
	_update_nav_text()
	if touch_layout():
		layout()
	else:
		_apply_visibility()

const OBJ_MODES = {"Beats": 12, "Mines": 14, "Glides": 13, "Lyrics": 15, "Fevers": 16, "SV": 30, "Note SV": 1, "Arrows": 33, "Modify Notes": 1}
func _on_special_mode(name: String):
	special_mode = "" if special_mode == name else name
	ed.map.object_mode = OBJ_MODES.get(special_mode, SSQEMap.OBJ_DISABLED)
	ed.map.clear_selected()
	_update_nav_text()
	if ed.portrait:
		# (upright the panel lies over the grid: it steps aside once a kind is
		# picked, except for the two whose own boxes are in it)
		p_objects_open = special_mode in ["", "Lyrics", "SV", "Note SV", "Arrows", "Modify Notes"]
		layout()
		return
	_apply_visibility()

func _cycle_game():
	var i := GAMES.find(SSQEMap.ss(ed.s.modchartGame))
	ed.s.modchartGame = GAMES[(i + 1) % GAMES.size()]
	ed.settings_changed()
	_apply_visibility()

func _on_lyric_entered(text: String):
	_create_lyric()

# GRAPHICS > Lyrics (Chromia): the same lyric as Extra Objects > Lyrics makes,
# at the song's position
func _on_gfx_lyric_entered(_text: String):
	_create_gfx_lyric()

func _create_gfx_lyric():
	if gfx_lyric_box == null:
		return
	var map = ed.map
	var ms: float = ed.closest_beat(ed.current_time())
	ms = int(clamp(ms if ms >= 0 else ed.current_time(), 0, ed.total_time()))
	var gl = SSQEMap.lyric(int(ms), gfx_lyric_box.text, lyric_fade_in, lyric_fade_out)
	gl.lstyle = new_lyric_style(ms)
	map.special_objects.add_objects("ADD LYRIC", gl)
	if ed.s.autoAdvance:
		ed.advance()
	gfx_lyric_box.text = ""
	lyric_fade_in = false
	lyric_fade_out = false
	_apply_visibility()

# a new lyric's style: the Lyric Style window's, once something was set there
# for new lyrics; else the style of the lyric before it (a song keeps its look)
func new_lyric_style(ms: float) -> Dictionary:
	if ed.dialogs and ed.dialogs.lyric_brush_set:
		return ed.dialogs.lyric_brush.duplicate(true)
	var before = null
	for o in ed.map.special_objects.items:
		if o.ms > ms:
			break
		if o.id == 15:
			before = o
	return before.lstyle.duplicate(true) if before != null else {}

func _lyric_style():
	if ed.dialogs:
		ed.dialogs.lyric_style()

func _open_sv_window():
	if ed.dialogs:
		ed.dialogs.sv_editor()

# Extra Objects > SV: the selected SVs get the boxes' values, or a new one at the song's position
func _create_sv():
	var map = ed.map
	var sel := []
	for o in map.special_objects.selected:
		if o.id == 30:
			sel.append(o)
	if not sel.empty():
		map.special_objects.edit("EDIT SV", sel, self, "_edit_sv", [sv_mult, sv_dur, sv_style, sv_dir])
		return
	var ms: float = ed.closest_beat(ed.current_time())
	ms = int(clamp(ms if ms >= 0 else ed.current_time(), 0, ed.total_time()))
	map.special_objects.add_objects("ADD SV", SSQEMap.sv(int(ms), sv_mult, sv_dur, sv_style, sv_dir))
	map.clear_selected()
	if ed.s.autoAdvance:
		ed.advance()

func _edit_sv(n, mult: float, dur: int, st: int, di: int):
	n.mult = mult
	n.duration = dur
	n.style = st
	n.direction = di

# --- Extra Objects > Arrows ---
# the boxes' arrow (ChromiaMap's arrow parts)
func arrow_look() -> Dictionary:
	return {"dur": arrow_dur, "fade": arrow_fade, "x": arrow_x, "y": arrow_y, "rot": arrow_rot, "size": arrow_size, "color": arrow_color}

func _show_arrow_color():
	if arrow_color_box and not arrow_color_box.has_focus():
		var c := arrow_color
		arrow_color_box.text = c.substr(2) if c.length() == 8 and c.begins_with("ff") else c

func _on_arrow_color(_t):
	if arrow_color_box == null:
		return
	var before := arrow_color
	set_arrowColor(arrow_color_box.text)
	_show_arrow_color()
	if arrow_color != before:
		_arrow_changed("arrowColor")

# a box changed: that part of the selected arrows (only that part: each keeps its other parts)
func _arrow_changed(key: String):
	if ed.map == null:
		return
	var sel := []
	for o in ed.map.special_objects.selected:
		if o.id == SSQEMap.OBJ_ARROW:
			sel.append(o)
	if sel.empty():
		return
	var part: String = ARROW_PARTS[key]
	ed.map.special_objects.edit("EDIT ARROW", sel, self, "_edit_arrow_parts", [{part: get_value(key)}])

func _edit_arrow_parts(n, parts: Dictionary):
	var CM = load("res://scripts/content/ChromiaMap.gd")
	var st: Dictionary = n.lstyle.duplicate()
	st["dur"] = n.duration
	for k in parts:
		st[k] = parts[k]
	var full: Dictionary = CM.full_arrow(CM.clean_arrow(st))
	n.duration = int(full.dur)
	var look: Dictionary = CM.clean_arrow(st)
	look.erase("dur")
	n.lstyle = look

# CREATE AT CURSOR: an arrow as the boxes say at the song's position; with
# arrows selected, they all take every box's value
func _create_arrow():
	var map = ed.map
	var sel := []
	for o in map.special_objects.selected:
		if o.id == SSQEMap.OBJ_ARROW:
			sel.append(o)
	if not sel.empty():
		map.special_objects.edit("EDIT ARROW", sel, self, "_edit_arrow_parts", [arrow_look()])
		return
	var ms: float = ed.closest_beat(ed.current_time())
	ms = int(clamp(ms if ms >= 0 else ed.current_time(), 0, ed.total_time()))
	map.special_objects.add_objects("ADD ARROW", SSQEMap.arrow(int(ms), arrow_look()))
	map.clear_selected()
	if ed.s.autoAdvance:
		ed.advance()

# (a grid key in Arrows mode, SSQEEditor.grid_key: the boxes' arrow pointing
# toward the key from the middle; the middle key: as Points says. kx, ky: the
# editor's, 2 - column / 2 - row)
func fill_arrow(o, kx: int, ky: int):
	var st := arrow_look()
	var dx := 1 - kx
	var dy := ky - 1
	if dx != 0 or dy != 0:
		st["rot"] = stepify(rad2deg(atan2(float(dy), float(dx))), 0.001)
	_edit_arrow_parts(o, st)

# (the grid's middle key in SV mode: an SV with the boxes' values, SSQEEditor.grid_key)
func fill_sv(o):
	o.mult = sv_mult
	o.duration = sv_dur
	o.style = sv_style
	o.direction = sv_dir

func _auto_lyrics():
	if ed.dialogs:
		ed.dialogs.auto_lyrics()

# the lyrics as objects on the track (Extra Objects > Lyrics), to move, change or delete them
func _lyrics_on_timeline():
	if SSQEMap.ss(ed.s.modchartGame) != "Novastra":
		ed.s.modchartGame = "Chromia"
	_set_special(true)
	if special_mode != "Lyrics":
		_on_special_mode("Lyrics")
	lyric_box.grab_focus()

func _has_lyrics() -> bool:
	if ed == null or ed.map == null:
		return false
	for o in ed.map.special_objects.items:
		if o.id == 15:
			return true
	return false

func _create_lyric():
	var map = ed.map
	var text := lyric_box.text
	var sel: Array = map.special_objects.selected
	if sel.size() == 1 and sel[0].id == 15:
		map.special_objects.edit("EDIT LYRIC", [sel[0]], self, "_edit_lyric", [text, lyric_fade_in, lyric_fade_out])
	else:
		var ms: float = ed.closest_beat(ed.current_time())
		ms = int(clamp(ms if ms >= 0 else ed.current_time(), 0, ed.total_time()))
		var nl = SSQEMap.lyric(int(ms), text, lyric_fade_in, lyric_fade_out)
		nl.lstyle = new_lyric_style(ms)
		map.special_objects.add_objects("ADD LYRIC", nl)
		if ed.s.autoAdvance:
			ed.advance()
	map.clear_selected()
	lyric_box.text = ""
	lyric_fade_in = false
	lyric_fade_out = false

func _edit_lyric(n, text: String, fi: bool, fo: bool):
	n.text = text
	n.fade_in = fi
	n.fade_out = fo

func _apply_note_sv():
	ed.set_selected_note_sv(note_sv)

func _reset_note_sv():
	note_sv = 1.0
	refresh_values()
	ed.set_selected_note_sv(1.0)

func _apply_note_mods():
	ed.map.notes.edit("MODIFY NOTE[S]", null, self, "_mod_note", [easing_on, easing_style, easing_direction])

func _mod_note(n, on: bool, st: int, di: int):
	n.enable_easing = on
	n.style = st
	n.direction = di

func _rotate():
	ed.rotate_notes(float(ed.s.rotateBy))

func _scale():
	ed.scale_notes(float(ed.s.scaleBy))

func _space_notes():
	if ed.dialogs:
		ed.dialogs.space_notes()

func _scale_time():
	ed.scale_notes_time(float(ed.s.scaleBy))

func _clear_nodes():
	ed.clear_nodes()

func _copy_bookmarks():
	var text: String = ed.map.copy_bookmarks_text()
	if text != "":
		OS.clipboard = text
		ed.toast("COPIED TO CLIPBOARD", "other")

func _paste_bookmarks():
	var n: int = ed.map.paste_bookmarks_text(OS.clipboard)
	if n == 0:
		ed.toast("NO BOOKMARKS TO PASTE (\"ms ~ text\" PER LINE)", "warn")

func _open_settings():
	if L.on(ed.s) and ed.page and ed.page.has_method("open_legacy_settings"):
		ed.page.open_legacy_settings() # (SSQE+'s Settings screen, over the editor)
		return
	if ed.dialogs:
		ed.dialogs.settings()

func _copy_map_data():
	OS.clipboard = F.write_txt(ed.map, bool(ed.s.correctOnCopy))
	ed.toast("COPIED TO CLIPBOARD")

func _back():
	if ed.page:
		ed.page.close_project()

func _playtest(from_start: bool):
	if ed.page:
		ed.page.playtest(from_start)

func _detect_bpm():
	if ed.page:
		ed.page.detect_bpm_to_map()

func _import_ini():
	if ed.page:
		ed.page.import_ini()

func _export_map():
	var t := SSQEMap.ss(ed.s.exportType)
	if t == EXPORT_TYPES[0]:
		ed.dialogs.export_sspm("sspm")
	elif t == EXPORT_TYPES[1]:
		ed.dialogs.export_sspm("rhm")
	elif t == EXPORT_TYPES[2]:
		ed.dialogs.export_phxm()
	elif t == EXPORT_TYPES[3]:
		ed.dialogs.export_nova()
	elif t == EXPORT_TYPES[4]:
		ed.dialogs.export_qemz()
	elif t == EXPORT_TYPES[5]:
		ed.dialogs.export_sspm("chrm") # (a .sspm with Chromia's extras: lyrics...; ChromiaMap.gd)

func _replace_id():
	var id := replace_id_box.text.strip_edges()
	if id == "":
		return
	ed.dialogs.confirm("Are you sure you want to replace this ID?\nIf an asset exists with this ID, it will be overwritten.", self, "_do_replace_id", [id])

func _do_replace_id(answer: String, id: String):
	if answer != "yes":
		return
	ed.map.sound_id = id
	ed.on_map_changed()
	ed.toast("REPLACED AUDIO ID WITH " + id)

func _convert_mp3():
	if ed.page:
		ed.page.convert_to_mp3()

func _calc_sr():
	var SR = load("res://scripts/editor/ssqe/SSQEStarRating.gd")
	var notes := []
	for n in ed.map.notes.items:
		notes.append([n.x, n.y, n.ms])
	var sr: float = SR.rate(notes)
	sr_label.text = "SR: %s\n\n(worked out here, with Rhythia's formula; RP needs Rhythia's server)" % SSQEMap.fmt(sr)

func _auto_map():
	if ed.page:
		ed.page.auto_map()

func _auto_map_learn():
	if ed.page:
		ed.page.auto_map_learn()

func _auto_map_reset():
	if ed.page:
		ed.page.auto_map_reset()

func _auto_map_options():
	ed.dialogs.auto_map_options()
