extends VBoxContainer

# Settings > VR (only while playing in VR / on the Meta Quest app):
#  - Menu screen: how big and far the menu screen is, and whether it curves
#    around you (vr/MenuPointer.gd rebuilds it).
#  - Controller grip: the pointer's angle and offset on your hand, like the
#    controller settings of other VR rhythm games. The beam moves as you change
#    it. Set for the right hand; the left hand gets the mirror image.
#  - Controller buttons: which button does what (up to two each).
#
# menu2.gd adds it (add_tab). Saved with the other settings (Savia.gd
# vr_grip_rot / vr_grip_pos / vr_binds).

const TEXT := Color(0.898039, 0.94902, 1, 1)
const DIM := Color(0.62, 0.6, 0.68, 1)
const ACCENT := Color(1, 0.756863, 0.960784)
const NONE_ID := 1000 # the "(none)" item (an id of -1 would become 0)

# the hand model's direction (Rhythia.vr_hand_rot), same layout
const HAND_ROWS := [
	["Hand tilt (nose up / down)", "hand", 0, -90.0, 90.0, 1.0, "°"],
	["Hand turn (left / right)", "hand", 1, -90.0, 90.0, 1.0, "°"],
	["Hand roll", "hand", 2, -180.0, 180.0, 1.0, "°"],
]
# [label, which value, axis, min, max, step, unit]
const GRIP_ROWS := [
	["Tilt (up / down)", "rot", 0, -90.0, 90.0, 1.0, "°"],
	["Turn (left / right)", "rot", 1, -60.0, 60.0, 1.0, "°"],
	["Roll", "rot", 2, -90.0, 90.0, 1.0, "°"],
	["Move left / right", "pos", 0, -15.0, 15.0, 0.5, " cm"],
	["Move up / down", "pos", 1, -15.0, 15.0, 0.5, " cm"],
	["Move forward / back", "pos", 2, -15.0, 15.0, 0.5, " cm"],
]

var f_body: DynamicFont
var f_bold: DynamicFont
var f_title: DynamicFont
var box: VBoxContainer
var _sliders := [] # [slider, value label, row]
var _pickers := {} # action -> [OptionButton, OptionButton]
var _loading := false
# [label, setting, min, max, step, unit]
const SCREEN_ROWS := [
	["Size", "vr_menu_size", 50.0, 150.0, 5.0, "°"],
	["Distance", "vr_menu_distance", 1.0, 3.0, 0.1, " m"],
	["Text and buttons", "vr_menu_ui", 60.0, 140.0, 10.0, " %"],
]
# how far the note grid (where the notes come from) is in songs
const GRID_ROW := ["Grid distance", "vr_grid_distance", 0.75, 5.0, 0.05, " m"]
var _screen := [] # [slider, value label, row]
var _curve_box: CheckBox
var _screen_t: SceneTreeTimer = null

static func wanted() -> bool:
	return Rhythia.vr or OS.has_feature("quest")

static func add_tab(tab_container) -> void:
	if tab_container == null or not is_instance_valid(tab_container) or tab_container.has_node("VR") or not wanted():
		return
	var t = load("res://scripts/ui/settings/VRTab.gd").new()
	t.name = "VR"
	tab_container.add_child(t)
	var after = tab_container.get_node_or_null("Generator")
	if after == null:
		after = tab_container.get_node_or_null("Gameplay")
	if after:
		tab_container.move_child(t, after.get_index() + 1)

func _font(path: String, size: int) -> DynamicFont:
	var f := DynamicFont.new()
	f.font_data = load(path)
	f.size = size
	f.use_filter = true
	return f

func _ready():
	f_body = _font("res://assets/font/Lato/Lato-Regular.ttf", 17)
	f_bold = _font("res://assets/font/Lato/Lato-Bold.ttf", 18)
	f_title = _font("res://assets/font/Lato/Lato-Black.ttf", 26)
	var m := MarginContainer.new()
	m.size_flags_horizontal = SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		m.add_constant_override("margin_" + side, 18)
	add_child(m)
	box = VBoxContainer.new()
	box.size_flags_horizontal = SIZE_EXPAND_FILL
	box.add_constant_override("separation", 8)
	m.add_child(box)

	_label("Menu screen", f_title, ACCENT)
	_label("How big the menu screen is (how much of your view it fills), how far away, how big its text and buttons are (smaller fits more on it), and whether it curves around you so every part is just as far. You can also drag the icon in the screen's bottom right corner to resize it, or tap it for size buttons. Scroll lists and settings with the thumbstick while you point at them.", f_body, DIM, true)
	for row in SCREEN_ROWS:
		_screen_row(row)
	_curve_box = CheckBox.new()
	_curve_box.text = "Curved around you"
	_curve_box.theme = load("res://uitheme.tres")
	_curve_box.add_font_override("font", f_bold)
	_curve_box.connect("toggled", self, "_on_curve")
	box.add_child(_curve_box)
	_button(box, "Reset screen", "_reset_screen")
	box.add_child(HSeparator.new())
	_label("Play area", f_title, ACCENT)
	_label("Locked: nothing moves where the menu and the grid are (holding the recenter button or a view reset on the headset do nothing), and it stays the same after you reopen the game. Press the recenter button 5 times quickly to lock or unlock it.", f_body, DIM, true)
	_lock_area_box = CheckBox.new()
	_lock_area_box.text = "Lock the play area"
	_lock_area_box.theme = load("res://uitheme.tres")
	_lock_area_box.add_font_override("font", f_bold)
	_lock_area_box.connect("toggled", self, "_on_lock_area")
	box.add_child(_lock_area_box)
	box.add_child(HSeparator.new())
	_label("Menu environment", f_title, ACCENT)
	_label("What's around you in the menu: a built-in place, or any background from the background list (also your own custom ones).", f_body, DIM, true)
	var envs := []
	for b in load("res://vr/MenuEnvs.gd").BUILT_IN:
		envs.append([b[1], b[0]])
	envs.append(["A background...", BG_ITEM])
	_env_pick = _option_row("Environment", envs, "_on_env")
	box.add_child(HSeparator.new())
	_label("Height", f_title, ACCENT)
	_label("Raise or lower yourself: higher puts you above the menu screen and the grid, lower below them. Applies straight away, in the menu and in songs. 0 = where the game puts you.", f_body, DIM, true)
	_value_row(["Your height", "vr_height", -1.0, 1.0, 0.01, " cm", 100.0])
	_button(box, "Reset height", "_reset_height")
	box.add_child(HSeparator.new())
	_label("In songs", f_title, ACCENT)
	_label("How far away the grid is (where the notes come from and where you hit them). Closer fills more of your view, like a wider FOV; further fits it all in view. Changes from the next song you play. Default 2.25 m.", f_body, DIM, true)
	_screen_row(GRID_ROW)
	_label("How big the grid is: the grid, the notes and the cursor all grow around the grid's middle, at the same distance (from the default 100 % up to 200 %; never smaller). Changes from the next song you play (and the grip calibration grid).", f_body, DIM, true)
	_value_row(["Grid size", "vr_grid_size", 1.0, 2.0, 0.05, " %", 100.0])
	_button(box, "Reset grid", "_reset_grid")
	_label("Aim sensitivity: how far the cursor moves for how far you turn the controller. 1 = exactly where you point (like a laser); higher reaches the whole grid with smaller wrist turns, lower is steadier. The beam bends to end on the cursor.", f_body, DIM, true)
	_value_row(["Aim sensitivity", "vr_sensitivity", 0.5, 3.0, 0.05, "x", 1.0])
	box.add_child(HSeparator.new())
	_label("Haptics", f_title, ACCENT)
	_label("A short buzz in the pointing hand when you hit a note, a stronger one when you miss.", f_body, DIM, true)
	_value_row(["Strength", "vr_haptics", 0.0, 1.0, 0.05, " %", 100.0])
	_miss_box = _check("Buzz on misses", "vr_haptic_miss")
	box.add_child(HSeparator.new())
	_label("Pointer", f_title, ACCENT)
	_label("The beam from your hand: how thick it is, its color (and see-through-ness), or a rainbow.", f_body, DIM, true)
	_value_row(["Thickness", "vr_beam_width", 0.25, 4.0, 0.05, "x", 1.0])
	var ch := HBoxContainer.new()
	ch.add_constant_override("separation", 12)
	box.add_child(ch)
	var cl := _label("Color", f_bold, TEXT, false, ch)
	cl.rect_min_size = Vector2(230, 0)
	cl.size_flags_horizontal = 0
	_beam_color = ColorPickerButton.new()
	_beam_color.rect_min_size = Vector2(140, 34)
	_beam_color.edit_alpha = true
	_beam_color.connect("color_changed", self, "_on_beam_color")
	ch.add_child(_beam_color)
	_button(ch, "Reset", "_reset_beam")
	_rainbow_box = _check("Rainbow pointer", "vr_beam_rainbow")
	_hide_beam_box = _check("Hide the beam (pointing still works, the cursor shows where you aim)", "vr_hide_beam")
	_lock_box = _check("Lock the pointer to the grid in songs (the beam ends on the cursor and never goes past the grid's edges; a thin blue beam still shows where you really point)", "vr_lock_beam")
	_eyes_box = _check("Hitboxes feel like on PC (turning the controller moves the cursor as far as it looks from your eyes; off: exactly where the beam points)", "vr_aim_from_eyes")
	box.add_child(HSeparator.new())
	_label("Hands", f_title, ACCENT)
	_label("What your hands look like. Custom uses vr_hand.obj from the user folder (the right hand, in metres, controller at the middle, pointing along -Z; the left hand is mirrored).", f_body, DIM, true)
	_hand_pick = _option_row("Hands", [["Default", "default"], ["Furry paws", "paw"], ["Ball", "ball"], ["Cartoon glove", "glove"], ["Robot", "robot"], ["Skeleton", "skeleton"], ["Crystal", "crystal"], ["My own (Hand Creator)", "built"], ["Custom (vr_hand.obj)", "custom"]], "_on_hand")
	# (pressing it opens every hand as a picture, like the Background menu: _open_hand_picker)
	_hand_pick.get_popup().modulate = Color(1, 1, 1, 0)
	_hand_pick.get_popup().connect("about_to_show", self, "_open_hand_picker")
	# The Hand Creator: build your own hand out of parts (HandCreatorPanel.gd,
	# vr/HandCreator.gd), in a window of its own (PopupWindow.gd)
	_creator_btn = _button(box, "Open the Hand Creator", "_toggle_creator")
	_creator_btn.rect_min_size = Vector2(260, 36)
	_label("Hand direction: turn the hand itself on the controller (nose up or down, left or right, or roll it) so it lines up with your beam. The beam stays where it is (that's Controller grip, below). For the right hand; the left hand gets the mirror image.", f_body, DIM, true)
	for row in HAND_ROWS:
		_grip_row(row)
	_button(box, "Reset hand direction", "_reset_hand_rot")
	box.add_child(HSeparator.new())
	_label("Graphics", f_title, ACCENT)
	_label("Foveated rendering draws the edges of your view (blurry in the lenses anyway) at lower resolution: a big speed-up on the Meta Quest. Higher refresh rates look smoother but cost more. Render resolution applies the next time VR starts; above 140% is sharper but much heavier (200% draws four times the pixels), so lower it again if songs stutter. Glow (bloom) is a full-screen effect per eye; it's off on the Quest unless you turn it on.", f_body, DIM, true)
	if OS.has_feature("quest"):
		_fov_pick = _option_row("Foveated rendering", [["Auto (more as the render resolution goes up)", -1], ["Off", 0], ["Low", 1], ["Medium", 2], ["High", 3]], "_on_foveation")
		var rates: Array = load("res://vr/VRPlayer.gd").refresh_rates()
		var items := [["Headset default", 0.0]]
		var has_240 := false
		for r in rates:
			items.append(["%d Hz" % int(round(r)), float(r)])
			if abs(float(r) - 240.0) < 0.5:
				has_240 = true
		# (not a rate the headset lists for the game: asked for all the same,
		# and the game says what the headset made of it)
		if not has_240:
			items.append(["240 Hz (asked for anyway; the game says if the headset took it)", 240.0])
		_rate_pick = _option_row("Refresh rate", items, "_on_rate")
		_unlock_box = CheckBox.new()
		_unlock_box.text = "Unlock refresh rate (always the highest your headset can do, e.g. 120 Hz, kept on even after the headset sleeps)"
		_unlock_box.theme = load("res://uitheme.tres")
		_unlock_box.add_font_override("font", f_bold)
		_unlock_box.connect("toggled", self, "_on_unlock_rate")
		box.add_child(_unlock_box)
		if not rates.empty():
			_label("Highest here: %d Hz. Quest 2: turn on 120 Hz in the headset's Settings > System > Display (or Experimental) first." % int(round(rates[-1])), f_body, DIM, true)
		_auto_rate_box = CheckBox.new()
		_auto_rate_box.text = "Lower the refresh rate by itself when songs keep dropping frames (it goes back up after a few clean songs)"
		_auto_rate_box.theme = load("res://uitheme.tres")
		_auto_rate_box.add_font_override("font", f_bold)
		_auto_rate_box.connect("toggled", self, "_on_auto_rate")
		box.add_child(_auto_rate_box)
		_value_row(["Render resolution", "vr_render_scale", 0.6, 2.0, 0.05, " %", 100.0])
		_label("Frames dropping or stuttering in songs? This sets what costs the headset most to its lightest: foveated rendering High, glow off, the simple background, and render resolution back to 100% if it was higher (that one from the next start of the game).", f_body, DIM, true)
		_button(box, "Set up for the best frame rate", "_best_frame_rate")
	else:
		_label("Refresh rate: on PC VR it's set in SteamVR (or the Oculus app); the game never holds the frame rate back in VR.", f_body, DIM, true)
	_msaa_pick = _option_row("Anti-aliasing", [["Auto (off at a high render resolution)", -1], ["Off", 0], ["On", 1]], "_on_msaa")
	_label("A higher render resolution is that many more pixels to draw (150% is 2.25 times as many), so it always costs frames. On Auto, the two things that cost the same again for every extra pixel give way above 120%: anti-aliasing goes off (a picture drawn bigger than the lenses show is smoothed already) and foveated rendering goes up a step, two above 155% (the edges stay as detailed as they were at 100%). The middle of your view gets all of the extra sharpness.", f_body, DIM, true)
	_glow_pick = _option_row("Glow", [["Auto (off on Quest)", -1], ["Off", 0], ["On", 1]], "_on_glow")
	_simple_box = _check("Simple background in songs (fastest: the plain VOID background in VR, whatever background is picked)", "vr_simple_bg")
	# Passthrough (Savia.gd apply_vr_passthrough): the headsets that can
	if OS.has_feature("quest") or Rhythia.vr_passthrough_can():
		_pt_box = _check("Passthrough: play in your real room (the headset's cameras are the background, in the menu and in songs; the game's own backgrounds aren't drawn)", "vr_passthrough")
		if not Rhythia.vr_passthrough_can():
			_pt_box.disabled = true
			_pt_box.text = "Passthrough: this headset or this version of the app can't (it needs a Meta Quest with passthrough, and the app's newest version installed from its file, not only an in-app update)"
	box.add_child(HSeparator.new())
	_label("Controller grip", f_title, ACCENT)
	_label("Changes the angle and position of the pointer on your hand, so it points where feels natural to you. Watch the beam move while you change it. This is for the right hand; the left hand gets the mirror image.", f_body, DIM, true)
	_label("Easiest: Calibrate. The song grid shows in front of you; notes light up one at a time, and you move your hand to each one the way you would in a song (no careful aiming) and pull the trigger. The tilt and turn are fitted to how you hold it, then a dot follows your hand on the grid so you can check it (trigger keeps it, B / Y starts over).", f_body, DIM, true)
	var grip_btns := HBoxContainer.new()
	grip_btns.add_constant_override("separation", 10)
	box.add_child(grip_btns)
	_button(grip_btns, "Calibrate", "_calibrate_grip")
	for row in GRIP_ROWS:
		_grip_row(row)
	_button(box, "Reset grip", "_reset_grip")

	var sep := HSeparator.new()
	box.add_child(sep)
	_label("Controller buttons", f_title, ACCENT)
	_label("Pick which controller button does each thing (both controllers work the same). An action can have two buttons.", f_body, DIM, true)
	for a in Rhythia.VR_ACTIONS:
		_bind_row(a[0], a[1])
	_button(box, "Reset buttons", "_reset_binds")
	_load_values()
	# the corner icon on the screen changes the size too
	connect("visibility_changed", self, "_on_shown")

func _on_shown():
	if is_visible_in_tree():
		_load_values()

func _label(text: String, f: Font, col: Color, wrap: bool = false, parent: Node = null) -> Label:
	var l := Label.new()
	l.autowrap = wrap
	l.text = text
	l.add_font_override("font", f)
	l.add_color_override("font_color", col)
	l.size_flags_horizontal = SIZE_EXPAND_FILL
	(parent if parent != null else box).add_child(l)
	return l

func _button(parent: Node, text: String, method: String) -> Button:
	var b := Button.new()
	b.text = text
	b.theme = load("res://uitheme.tres")
	b.add_font_override("font", f_bold)
	b.rect_min_size = Vector2(180, 36)
	b.size_flags_horizontal = 0
	b.connect("pressed", self, method)
	parent.add_child(b)
	return b

func _grip_row(row: Array):
	var h := HBoxContainer.new()
	h.add_constant_override("separation", 12)
	box.add_child(h)
	var name_l := _label(row[0], f_bold, TEXT, false, h)
	name_l.rect_min_size = Vector2(230, 0)
	name_l.size_flags_horizontal = 0
	var s := HSlider.new()
	s.min_value = row[3]
	s.max_value = row[4]
	s.step = row[5]
	s.size_flags_horizontal = SIZE_EXPAND_FILL
	s.size_flags_vertical = SIZE_SHRINK_CENTER
	s.rect_min_size = Vector2(300, 28)
	s.theme = load("res://uitheme.tres")
	h.add_child(s)
	_arrows(h, s)
	var val := _label("", f_body, TEXT, false, h)
	val.rect_min_size = Vector2(80, 0)
	val.size_flags_horizontal = 0
	_sliders.append([s, val, row])
	s.connect("value_changed", self, "_on_grip", [_sliders.size() - 1])

func _screen_row(row: Array):
	var h := HBoxContainer.new()
	h.add_constant_override("separation", 12)
	box.add_child(h)
	var name_l := _label(row[0], f_bold, TEXT, false, h)
	name_l.rect_min_size = Vector2(230, 0)
	name_l.size_flags_horizontal = 0
	var sl := HSlider.new()
	sl.min_value = row[2]
	sl.max_value = row[3]
	sl.step = row[4]
	sl.size_flags_horizontal = SIZE_EXPAND_FILL
	sl.size_flags_vertical = SIZE_SHRINK_CENTER
	sl.rect_min_size = Vector2(300, 28)
	sl.theme = load("res://uitheme.tres")
	h.add_child(sl)
	_arrows(h, sl)
	var val := _label("", f_body, TEXT, false, h)
	val.rect_min_size = Vector2(80, 0)
	val.size_flags_horizontal = 0
	_screen.append([sl, val, row])
	sl.connect("value_changed", self, "_on_screen", [_screen.size() - 1])

static func _screen_fmt(v: float, row: Array) -> String:
	if row[4] < 0.1:
		return ("%.2f" % v) + row[5]
	return ("%.1f" % v if row[4] < 1.0 else str(int(round(v)))) + row[5]

func _on_screen(v: float, i: int):
	var e: Array = _screen[i]
	e[1].text = _screen_fmt(v, e[2])
	if _loading:
		return
	Rhythia.set(e[2][1], v)
	_apply_screen_soon()

func _on_curve(on: bool):
	if _loading:
		return
	Rhythia.vr_menu_curve = on
	_apply_screen_soon()

# --- Aim, haptics, hands, graphics --------------------------------------------
var _values := [] # [slider, value label, row [label, setting, min, max, step, unit, shown scale]]
var _miss_box: CheckBox
var _hand_pick: OptionButton
var _creator = null # the Hand Creator's editor (HandCreatorPanel.gd) while its window is open
var _creator_win = null
var _creator_btn: Button = null

func _creator_open() -> bool:
	return _creator_win != null and is_instance_valid(_creator_win) and not _creator_win.is_queued_for_deletion()

func _toggle_creator():
	if _creator_open():
		_creator_win.close()
		return
	_creator = load("res://scripts/ui/settings/HandCreatorPanel.gd").new()
	_creator.setup(self)
	_creator_win = load("res://scripts/ui/settings/PopupWindow.gd").new()
	_creator_win.title_text = "Hand Creator"
	_creator_win.content = _creator
	_creator_win.connect("closed", self, "_on_creator_closed")
	load("res://scripts/ui/settings/PopupWindow.gd").show_over(_creator_btn, _creator_win)

func _on_creator_closed():
	_creator = null
	_creator_win = null

# Hands: every hand as a picture in a grid (WorldPicker.gd, as the Background
# menu), in place of the dropdown's list. The OptionButton still holds the
# choices (and breck's own hand when it's added: _add_own_hand).
var _hand_picker = null
func _open_hand_picker():
	_hand_pick.get_popup().call_deferred("hide")
	if _hand_picker != null and is_instance_valid(_hand_picker):
		return
	var HP = load("res://scripts/ui/settings/HandPreviews.gd")
	var picker = preload("res://scripts/ui/settings/WorldPicker.gd").new()
	picker.title_text = "Hands"
	var items := []
	var cur = null
	var slow := []
	for i in range(_hand_pick.get_item_count()):
		var kind := str(_hand_pick.get_item_metadata(i))
		var item := {"id": kind, "index": i, "name": _hand_pick.get_item_text(i),
			"section": "Your own" if kind == "built" or kind == "custom" else "Hands",
			"cover": null, "has_cover": false}
		if kind != "custom" or File.new().file_exists(Globals.p("user://vr_hand.obj")):
			var vp: Viewport = HP.make_viewport()
			picker.add_child(vp) # (freed with the picker)
			item.cover = vp.get_texture()
			item.has_cover = true
			# (the selected hand straight away; the others one at a time once the
			# window shows: each new hand's look is made on its first picture,
			# and all of them in one frame was a long freeze in VR)
			if HP.is_ready(kind) and i == _hand_pick.selected:
				HP.fill(vp, kind)
			else:
				slow.append([vp, kind])
		items.append(item)
		if i == _hand_pick.selected:
			cur = item
	picker.worlds = items
	picker.selected = cur
	picker.connect("picked", self, "_on_hand_picked")
	_hand_picker = picker
	load("res://scripts/ui/settings/PopupWindow.gd").show_over(_hand_pick, picker)
	if not slow.empty():
		_fill_hand_previews(picker, slow)

# the hands that take a while to make: one at a time, once the picker shows
func _fill_hand_previews(picker, slow: Array):
	var gap := 3 if Rhythia.vr or OS.has_feature("quest") else 1
	for e in slow:
		for _k in gap + 1:
			yield(get_tree(), "idle_frame")
		if not is_instance_valid(picker) or not is_instance_valid(e[0]):
			return
		load("res://scripts/ui/settings/HandPreviews.gd").fill(e[0], e[1])

func _on_hand_picked(item):
	if item == null:
		return
	_hand_pick.select(int(item.index))
	_on_hand(int(item.index))
var _fov_pick: OptionButton
var _rate_pick: OptionButton
var _unlock_box: CheckBox = null
var _auto_rate_box: CheckBox = null
var _glow_pick: OptionButton
var _msaa_pick: OptionButton
var _hide_beam_box: CheckBox = null
var _simple_box: CheckBox
var _pt_box: CheckBox
var _beam_color: ColorPickerButton
var _rainbow_box: CheckBox
var _lock_box: CheckBox
var _eyes_box: CheckBox

func _on_beam_color(c: Color):
	if _loading:
		return
	Rhythia.vr_beam_color = c
	_save_soon()

func _reset_beam():
	Rhythia.vr_beam_width = 1.0
	Rhythia.vr_beam_color = Color(0, 1, 1, 0.63)
	Rhythia.vr_beam_rainbow = false
	Rhythia.vr_lock_beam = false
	_load_values()
	_save_soon()

func _value_row(row: Array):
	var h := HBoxContainer.new()
	h.add_constant_override("separation", 12)
	box.add_child(h)
	var name_l := _label(row[0], f_bold, TEXT, false, h)
	name_l.rect_min_size = Vector2(230, 0)
	name_l.size_flags_horizontal = 0
	var sl := HSlider.new()
	sl.min_value = row[2]
	sl.max_value = row[3]
	sl.step = row[4]
	sl.size_flags_horizontal = SIZE_EXPAND_FILL
	sl.size_flags_vertical = SIZE_SHRINK_CENTER
	sl.rect_min_size = Vector2(300, 28)
	sl.theme = load("res://uitheme.tres")
	h.add_child(sl)
	_arrows(h, sl)
	var val := _label("", f_body, TEXT, false, h)
	val.rect_min_size = Vector2(80, 0)
	val.size_flags_horizontal = 0
	_values.append([sl, val, row])
	sl.connect("value_changed", self, "_on_value", [_values.size() - 1])

static func _value_fmt(v: float, row: Array) -> String:
	var shown: float = v * float(row[6])
	if row[6] == 1.0:
		return "%.2f" % shown + row[5]
	return str(int(round(shown))) + row[5]

func _on_value(v: float, i: int):
	var e: Array = _values[i]
	e[1].text = _value_fmt(v, e[2])
	if _loading:
		return
	Rhythia.set(e[2][1], v)
	_save_soon()

func _check(text: String, setting: String) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.theme = load("res://uitheme.tres")
	c.add_font_override("font", f_bold)
	c.connect("toggled", self, "_on_check", [setting])
	box.add_child(c)
	return c

func _on_check(on: bool, setting: String):
	if _loading:
		return
	Rhythia.set(setting, on)
	if setting == "vr_passthrough":
		Rhythia.apply_vr_passthrough()
	_save_soon()

func _option_row(title: String, items: Array, method: String) -> OptionButton:
	var h := HBoxContainer.new()
	h.add_constant_override("separation", 12)
	box.add_child(h)
	var name_l := _label(title, f_bold, TEXT, false, h)
	name_l.rect_min_size = Vector2(230, 0)
	name_l.size_flags_horizontal = 0
	var o := OptionButton.new()
	o.theme = load("res://uitheme.tres")
	o.add_font_override("font", f_body)
	o.rect_min_size = Vector2(260, 34)
	for i in range(items.size()):
		o.add_item(items[i][0], i)
		o.set_item_metadata(i, items[i][1])
	o.connect("item_selected", self, method)
	h.add_child(o)
	return o

static func _select_meta(o: OptionButton, value):
	if o == null:
		return
	for i in range(o.get_item_count()):
		var m = o.get_item_metadata(i)
		if (typeof(m) == TYPE_REAL or typeof(m) == TYPE_INT) and (typeof(value) == TYPE_REAL or typeof(value) == TYPE_INT):
			if abs(float(m) - float(value)) < 0.5:
				o.select(i)
				return
		elif m == value:
			o.select(i)
			return
	o.select(0)

var _lock_area_box: CheckBox

func _on_lock_area(on: bool):
	if _loading or on == Rhythia.vr_play_lock:
		return
	if Rhythia.vr_player != null and Rhythia.vr_player.has_method("set_play_lock"):
		Rhythia.vr_player.set_play_lock(on)
	else:
		Rhythia.vr_play_lock = on
		_save_soon()

# --- the - / + buttons beside each slider ---------------------------------------
# One step down / up each press (held: again and again). Dragging a slider
# with the VR pointer is fiddly (a shaky hand, or the trigger pulled with the
# beam on the bar jumps it to there): these are exact.
# The sliders also take no focus and ignore the scroll wheel: a slider that
# kept the focus after a drag was moved by the thumbstick (it sends left /
# right like the arrow keys), all the way to its end, and pointing at one
# while scrolling with the stick changed it instead of scrolling the page.
const HOLD_FIRST_MS := 400
const HOLD_EVERY_MS := 70
var _hold = null # [slider, direction, next time]

func _arrows(h: HBoxContainer, sl: HSlider):
	sl.focus_mode = FOCUS_NONE
	sl.set("scrollable", false)
	var at := sl.get_index()
	for d in [-1, 1]:
		var b := Button.new()
		b.text = "-" if d < 0 else "+"
		b.theme = load("res://uitheme.tres")
		b.add_font_override("font", f_title)
		b.rect_min_size = Vector2(40, 34)
		b.size_flags_horizontal = 0
		b.size_flags_vertical = SIZE_SHRINK_CENTER
		b.focus_mode = FOCUS_NONE
		b.hint_tooltip = "One step down" if d < 0 else "One step up"
		b.connect("button_down", self, "_arrow_down", [sl, d])
		b.connect("button_up", self, "_arrow_up")
		b.connect("mouse_exited", self, "_arrow_up")
		h.add_child(b)
		h.move_child(b, at if d < 0 else at + 2)

func _arrow_down(sl: HSlider, d: int):
	_step(sl, d)
	_hold = [sl, d, OS.get_ticks_msec() + HOLD_FIRST_MS]

func _arrow_up():
	_hold = null

static func _step(sl: HSlider, d: int):
	# (snapped, so a value off the step grid lands back on it)
	sl.value = clamp(stepify(sl.value + d * sl.step, sl.step), sl.min_value, sl.max_value)

# (the 5 presses can change it while this page is open)
func _process(_d):
	if _hold != null:
		if not is_instance_valid(_hold[0]) or not is_visible_in_tree():
			_hold = null
		elif OS.get_ticks_msec() >= int(_hold[2]):
			_step(_hold[0], int(_hold[1]))
			_hold[2] = OS.get_ticks_msec() + HOLD_EVERY_MS
	if _lock_area_box != null and _lock_area_box.pressed != Rhythia.vr_play_lock:
		var was := _loading
		_loading = true
		_lock_area_box.pressed = Rhythia.vr_play_lock
		_loading = was

const BG_ITEM := "__bg__"
var _env_pick: OptionButton
var _env_picker = null

func _on_env(i: int):
	if _loading:
		return
	var v = str(_env_pick.get_item_metadata(i))
	if v == BG_ITEM:
		_open_env_picker()
		return
	_set_env(v)

func _set_env(v: String):
	Rhythia.vr_menu_env = v
	var sc = get_tree().current_scene
	if sc != null and sc.has_method("apply_env"):
		sc.apply_env()
	_show_env()
	_save_soon()

# every background as a tile (the background setting's picker)
func _open_env_picker():
	if _env_picker != null and is_instance_valid(_env_picker):
		return
	_env_picker = preload("res://scripts/ui/settings/WorldPicker.gd").new()
	_env_picker.worlds = Rhythia.registry_world.get_items()
	var cur = null
	if Rhythia.vr_menu_env.begins_with("bg:"):
		cur = Rhythia.registry_world.get_item(Rhythia.vr_menu_env.substr(3))
	_env_picker.selected = cur
	_env_picker.connect("picked", self, "_on_env_bg_picked")
	_env_picker.connect("tree_exited", self, "_show_env")
	get_viewport().add_child(_env_picker)

func _on_env_bg_picked(w):
	if w != null:
		_set_env("bg:" + w.id)

func _show_env():
	if _env_pick == null or not is_instance_valid(_env_pick):
		return
	var last := _env_pick.get_item_count() - 1
	if Rhythia.vr_menu_env.begins_with("bg:"):
		_env_pick.set_item_text(last, load("res://vr/MenuEnvs.gd").name_of(Rhythia.vr_menu_env))
		_env_pick.select(last)
	else:
		_env_pick.set_item_text(last, "A background...")
		_select_meta(_env_pick, Rhythia.vr_menu_env)

func _on_hand(i: int):
	if _loading:
		return
	Rhythia.vr_hand = str(_hand_pick.get_item_metadata(i))
	if Rhythia.vr_hand == "built" and Rhythia.vr_hand_design.empty():
		# (nothing made yet: the first hand to start from, and the creator opened)
		var HC = load("res://vr/HandCreator.gd")
		Rhythia.vr_hand_design = HC.encode(HC.parse(HC.PRESETS[0][1]))
		if not _creator_open():
			_toggle_creator()
	if Rhythia.vr_player != null and Rhythia.vr_player.has_method("apply_hand"):
		Rhythia.vr_player.apply_hand()
		if Rhythia.vr_hand == "custom" and Rhythia.vr_player._hand_shown != "custom":
			Globals.notify(Globals.NOTIFY_ERROR, "No vr_hand.obj in the user folder (or it couldn't be read).", "VR hands")
	_save_soon()

func _on_msaa(i: int):
	if _loading:
		return
	Rhythia.vr_msaa = int(_msaa_pick.get_item_metadata(i))
	Rhythia.apply_vr_msaa()
	_save_soon()

func _on_foveation(i: int):
	if _loading:
		return
	Rhythia.vr_foveation = int(_fov_pick.get_item_metadata(i))
	_apply_xr()

func _on_unlock_rate(on: bool):
	if _loading:
		return
	Rhythia.vr_refresh_unlock = on
	load("res://scripts/game/SteadyRate.gd").let_go() # (picked by hand: Frame Smoothing starts over from it)
	if _rate_pick:
		_rate_pick.disabled = on
	_apply_xr()

func _on_auto_rate(on: bool):
	if _loading:
		return
	Rhythia.fs_auto_rate = on
	if not on:
		load("res://scripts/game/SteadyRate.gd").let_go() # (a rate it was holding: back to yours)
	_save_soon()

func _best_frame_rate():
	Rhythia.vr_foveation = 3
	Rhythia.vr_glow = 0
	Rhythia.vr_simple_bg = true
	var was: float = float(Rhythia.vr_render_scale)
	if was > 1.0:
		Rhythia.vr_render_scale = 1.0
	_load_values()
	_apply_xr()
	Globals.notify(Globals.NOTIFY_SUCCEED, "Foveated rendering High, glow off, simple background on%s." % (", render resolution %d%% -> 100%% from the next start of the game" % int(round(was * 100.0)) if was > 1.0 else ""), "VR", 8)

func _on_rate(i: int):
	if _loading:
		return
	Rhythia.vr_refresh = float(_rate_pick.get_item_metadata(i))
	load("res://scripts/game/SteadyRate.gd").let_go() # (picked by hand: Frame Smoothing starts over from it)
	_apply_xr()

func _on_glow(i: int):
	if _loading:
		return
	Rhythia.vr_glow = int(_glow_pick.get_item_metadata(i))
	_save_soon()

func _apply_xr():
	if Rhythia.vr_player != null and Rhythia.vr_player.has_method("apply_xr_settings"):
		Rhythia.vr_player.apply_xr_settings()
	_save_soon()

func _reset_height():
	Rhythia.vr_height = 0.0
	_load_values()
	_save_soon()

func _reset_grid():
	Rhythia.vr_grid_distance = 2.25
	Rhythia.vr_grid_size = 1.0
	_load_values()
	_save_soon()

func _reset_screen():
	Rhythia.vr_menu_size = 100.0
	Rhythia.vr_menu_distance = 1.6
	Rhythia.vr_menu_curve = true
	Rhythia.vr_menu_ui = 100.0
	_load_values()
	_apply_screen_soon()

# The screen you're pointing at changes shape: only once you let go of the
# slider for a moment.
func _apply_screen_soon():
	_screen_t = get_tree().create_timer(0.5)
	_screen_t.connect("timeout", self, "_apply_screen", [_screen_t])
	_save_soon()

func _apply_screen(t):
	if t != _screen_t:
		return
	if Input.is_mouse_button_pressed(BUTTON_LEFT) or Input.is_action_pressed("vr_click"):
		_apply_screen_soon() # still holding the slider
		return
	if is_instance_valid(Rhythia.vr_menu) and Rhythia.vr_menu.has_method("rebuild"):
		Rhythia.vr_menu.rebuild()

func _bind_row(action: String, title: String):
	var h := HBoxContainer.new()
	h.add_constant_override("separation", 12)
	box.add_child(h)
	var name_l := _label(title, f_bold, TEXT, false, h)
	name_l.rect_min_size = Vector2(230, 0)
	name_l.size_flags_horizontal = 0
	var pair := []
	for slot in range(2):
		var o := OptionButton.new()
		o.theme = load("res://uitheme.tres")
		o.add_font_override("font", f_body)
		o.rect_min_size = Vector2(200, 34)
		o.add_item("(none)", NONE_ID)
		for b in Rhythia.VR_BUTTONS:
			o.add_item(b[0], b[1])
		o.connect("item_selected", self, "_on_bind", [action])
		h.add_child(o)
		pair.append(o)
	_pickers[action] = pair

# breck's own hand (player #3 only: SnowLeopardPaw.gd). The game learns who
# you are a moment after it connects, which can be after this page was filled:
# it's looked at again every second until the hand is in the list.
var _own_hand_timer: Timer = null
func _add_own_hand():
	if _hand_pick == null:
		return
	for i in range(_hand_pick.get_item_count()):
		if str(_hand_pick.get_item_metadata(i)) == "snowleopard":
			return
	if not load("res://vr/SnowLeopardPaw.gd").allowed():
		if _own_hand_timer == null:
			_own_hand_timer = Timer.new()
			_own_hand_timer.wait_time = 1.0
			_own_hand_timer.connect("timeout", self, "_own_hand_tick")
			add_child(_own_hand_timer)
			_own_hand_timer.start()
		return
	_hand_pick.add_item("Snow leopard paw (yours, breck)")
	_hand_pick.set_item_metadata(_hand_pick.get_item_count() - 1, "snowleopard")
	if _own_hand_timer != null:
		_own_hand_timer.stop()

func _own_hand_tick():
	_add_own_hand()
	# (it was your pick before the game knew you: shown as picked now)
	if _hand_pick != null and Rhythia.vr_hand == "snowleopard":
		_select_meta(_hand_pick, Rhythia.vr_hand)

func _load_values():
	_loading = true
	for e in _values:
		var v: float = float(Rhythia.get(e[2][1]))
		e[0].value = v
		e[1].text = _value_fmt(v, e[2])
	if _miss_box:
		_miss_box.pressed = bool(Rhythia.vr_haptic_miss)
	_add_own_hand()
	_select_meta(_hand_pick, Rhythia.vr_hand)
	_show_env()
	_select_meta(_fov_pick, Rhythia.vr_foveation)
	_select_meta(_rate_pick, Rhythia.vr_refresh)
	if _unlock_box:
		_unlock_box.pressed = bool(Rhythia.vr_refresh_unlock)
		_rate_pick.disabled = bool(Rhythia.vr_refresh_unlock)
	if _auto_rate_box:
		_auto_rate_box.pressed = bool(Rhythia.fs_auto_rate)
	_select_meta(_glow_pick, Rhythia.vr_glow)
	_select_meta(_msaa_pick, Rhythia.vr_msaa)
	if _simple_box:
		_simple_box.pressed = bool(Rhythia.vr_simple_bg)
	if _pt_box:
		_pt_box.pressed = bool(Rhythia.vr_passthrough)
	if _beam_color:
		_beam_color.color = Rhythia.vr_beam_color
	if _rainbow_box:
		_rainbow_box.pressed = bool(Rhythia.vr_beam_rainbow)
		if _hide_beam_box != null:
			_hide_beam_box.pressed = bool(Rhythia.vr_hide_beam)
	if _lock_box:
		_lock_box.pressed = bool(Rhythia.vr_lock_beam)
	if _eyes_box:
		_eyes_box.pressed = bool(Rhythia.vr_aim_from_eyes)
	for e in _screen:
		var v: float = float(Rhythia.get(e[2][1]))
		e[0].value = v
		e[1].text = _screen_fmt(v, e[2])
	if _curve_box:
		_curve_box.pressed = bool(Rhythia.vr_menu_curve)
	for e in _sliders:
		var row: Array = e[2]
		var v: Vector3 = Rhythia.vr_grip_rot if row[1] == "rot" else (Rhythia.vr_hand_rot if row[1] == "hand" else Rhythia.vr_grip_pos)
		e[0].value = v[row[2]]
		e[1].text = _fmt(v[row[2]], row)
	for action in _pickers:
		var bs: Array = Rhythia.vr_bind(action)
		for slot in range(2):
			var o: OptionButton = _pickers[action][slot]
			o.select(o.get_item_index(bs[slot]) if slot < bs.size() and o.get_item_index(bs[slot]) != -1 else 0)
	_loading = false

static func _fmt(v: float, row: Array) -> String:
	return (("%+.1f" if row[5] < 1.0 else "%+d") % (v if row[5] < 1.0 else int(round(v)))) + row[6]

func _on_grip(v: float, i: int):
	var e: Array = _sliders[i]
	var row: Array = e[2]
	e[1].text = _fmt(v, row)
	if _loading:
		return
	if row[1] == "rot":
		var r: Vector3 = Rhythia.vr_grip_rot
		r[row[2]] = v
		Rhythia.vr_grip_rot = r
	elif row[1] == "hand":
		var hr: Vector3 = Rhythia.vr_hand_rot
		hr[row[2]] = v
		Rhythia.vr_hand_rot = hr
	else:
		var p: Vector3 = Rhythia.vr_grip_pos
		p[row[2]] = v
		Rhythia.vr_grip_pos = p
	_save_soon()

func _on_bind(_idx: int, action: String):
	if _loading:
		return
	var out := []
	for o in _pickers[action]:
		var id: int = o.get_selected_id()
		if id != NONE_ID and id >= 0 and not out.has(id):
			out.append(id)
	var binds: Dictionary = Rhythia.vr_binds.duplicate()
	binds[action] = out
	Rhythia.vr_binds = binds
	if Rhythia.vr and not Rhythia.fake_vr:
		Rhythia.apply_vr_binds()
	_save_soon()

# (vr/GripCalibrate.gd: the grid in front of you, then the sliders show the result)
func _calibrate_grip():
	if not Rhythia.vr or Rhythia.vr_player == null or not is_instance_valid(Rhythia.vr_player):
		return
	if Rhythia.vr_player.has_node("GripCalibrate"):
		return
	var c = load("res://vr/GripCalibrate.gd").start(Rhythia.vr_player)
	c.connect("finished", self, "_on_calibrated")

func _on_calibrated(_applied: bool):
	if is_inside_tree():
		_load_values()

func _reset_grip():
	Rhythia.vr_grip_rot = Vector3.ZERO
	Rhythia.vr_grip_pos = Vector3.ZERO
	_load_values()
	_save_soon()

func _reset_hand_rot():
	Rhythia.vr_hand_rot = Vector3.ZERO
	_load_values()
	_save_soon()

func _reset_binds():
	Rhythia.vr_binds = {}
	if Rhythia.vr and not Rhythia.fake_vr:
		Rhythia.apply_vr_binds()
	_load_values()
	_save_soon()

# sliders send many changes while dragged: save once they stop
var _save_t: SceneTreeTimer = null
func _save_soon():
	_save_t = get_tree().create_timer(0.6)
	_save_t.connect("timeout", self, "_save", [_save_t])

func _save(t):
	if t == _save_t:
		Rhythia.save_settings()
