extends Control

# Siamese Dungeon: the way in. A face a few pixels across in the bottom right
# corner of one Settings page (the bottom middle on a phone), so faint that it is only seen by someone who
# looks for it (it shows a little more with the mouse on it). A click drops
# the bomb (Siamese.open).

const Siamese = preload("res://scripts/siamese/Siamese.gd")
const SIZE := 16.0
const PAD_TOUCH := 30.0 # (phones and VR: a finger or a pointer needs more room than the face)

var tc: TabContainer
var _tex: Texture
var _over := false
var _pad := 0.0

func _ready():
	anchor_left = 1.0
	anchor_top = 1.0
	anchor_right = 1.0
	anchor_bottom = 1.0
	var r = get_node_or_null("/root/Rhythia")
	if r != null and (bool(r.get("vr")) or String(r.get("dev")) == "mobile"):
		_pad = PAD_TOUCH
	margin_left = -SIZE - 5.0 - _pad
	margin_top = -SIZE - 5.0 - _pad
	margin_right = -5.0
	margin_bottom = -5.0
	if r != null and String(r.get("dev")) == "mobile" and not bool(r.get("vr")):
		# (a phone: the bottom right corner is under the screen's rounded
		# corner and can't be touched, so it sits at the bottom middle there,
		# with room for a finger all round)
		anchor_left = 0.5
		anchor_right = 0.5
		margin_left = -SIZE * 0.5 - _pad
		margin_right = SIZE * 0.5 + _pad
		margin_top = -SIZE - _pad * 2.0 - 6.0
		margin_bottom = -6.0
	mouse_filter = MOUSE_FILTER_STOP
	mouse_default_cursor_shape = CURSOR_ARROW # (no hand: nothing gives it away)
	if ResourceLoader.exists("res://assets/images/siamese/face.png"):
		_tex = load("res://assets/images/siamese/face.png")
	connect("mouse_entered", self, "_hover", [true])
	connect("mouse_exited", self, "_hover", [false])
	if tc != null:
		tc.connect("tab_changed", self, "_on_tab")
	_on_tab(0)

func _on_tab(_i):
	var on := false
	if tc != null and tc.get_tab_count() > 0:
		on = Siamese.DOOR_PAGES.has(String(tc.get_tab_control(tc.current_tab).name))
	visible = on and _tex != null

func _hover(on: bool):
	_over = on
	update()

func _draw():
	if _tex != null:
		draw_texture_rect(_tex, Rect2(Vector2(_pad, _pad), Vector2(SIZE, SIZE)), false, Color(1, 1, 1, 0.5 if _over else 0.07))

func _gui_input(ev):
	var click: bool = (ev is InputEventMouseButton and ev.pressed and ev.button_index == BUTTON_LEFT) or (ev is InputEventScreenTouch and ev.pressed)
	if click:
		accept_event()
		Siamese.open(self)
