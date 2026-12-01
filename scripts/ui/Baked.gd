extends Control

# A piece of the menu shown as a picture of itself.
#
# What is put in here (set_content) is drawn into a small picture of its own,
# and that picture is what the menu shows: one thing to draw, however many
# labels, tags and buttons are in it. The picture is made again only when
# something in it changes (a text, an image that arrived, a button under the
# pointer), found out by listening to everything in it being redrawn.
#
# It is for the VR menu, where the whole menu screen is drawn again many times
# a second and every label and box on it is a separate order to the headset's
# graphics chip: a page of cards (the Map Browser, the Spectate window) was a
# few hundred of them, and the menu stuttered in the headset. A card that
# holds still now costs one.
#
# - forward_input: buttons inside still work (the pointer's moves and clicks
#   over this are handed on to what's inside).
# - gap_ms: at most one new picture in this long (for things inside that move
#   all the time).
# - sleep() / wake(): while it is scrolled out of sight the picture is let go.

var vp: Viewport
var content: Control = null
var gap_ms := 0
var forward_input := false setget set_forward_input

var _dirty := false
var _last := -100000
var _asleep := false
var _made := false
var _scale := 0.0
var _shot_frame := -1

func _init():
	mouse_filter = MOUSE_FILTER_IGNORE
	# (a picture with see-through parts comes out of a viewport with its
	# colours already multiplied by how solid they are)
	if not Engine.has_meta(MAT_KEY):
		var m := CanvasItemMaterial.new()
		m.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
		Engine.set_meta(MAT_KEY, m)
	material = Engine.get_meta(MAT_KEY)
	vp = _take()
	add_child(vp)
	connect("resized", self, "_fit")
	set_process(false)

# The viewports the pictures are drawn in are kept and used again. Making one
# waits for the graphics thread to finish what it is doing (up to a whole
# frame of the game), so a list that makes cards as it is scrolled would
# stutter on every new row: a few dozen are made at once when there is none to
# spare, and one that isn't needed any more (its card is gone) goes back.
const MAT_KEY := "baked_material"
const POOL_KEY := "baked_viewports"
const POOL_BATCH := 32
const POOL_KEEP := 96

static func _pool() -> Array:
	if not Engine.has_meta(POOL_KEY):
		Engine.set_meta(POOL_KEY, [])
	return Engine.get_meta(POOL_KEY)

static func _take() -> Viewport:
	var pool := _pool()
	while not pool.empty() and not is_instance_valid(pool[pool.size() - 1]):
		pool.pop_back()
	if pool.empty():
		for i in POOL_BATCH:
			var n := Viewport.new()
			n.transparent_bg = true
			n.usage = Viewport.USAGE_2D
			n.disable_3d = true
			n.render_target_v_flip = true
			n.render_target_clear_mode = Viewport.CLEAR_MODE_ALWAYS
			pool.append(n)
	var v: Viewport = pool.pop_back()
	v.size = Vector2(2, 2)
	v.set_size_override(false)
	v.render_target_update_mode = Viewport.UPDATE_DISABLED
	v.gui_disable_input = true
	return v

static func _give(v: Viewport):
	var pool := _pool()
	if pool.size() >= POOL_KEEP:
		v.free()
		return
	v.size = Vector2(2, 2)
	v.render_target_update_mode = Viewport.UPDATE_DISABLED
	pool.append(v)

# (back in the tree after being taken out: a viewport again, and a new picture)
func _enter_tree():
	if vp != null:
		return
	vp = _take()
	vp.gui_disable_input = not forward_input
	add_child(vp)
	if content != null and is_instance_valid(content) and content.get_parent() == null:
		vp.add_child(content)
	_made = false
	_dirty = true

# (out of the tree, most often for good: the viewport goes back to be used again)
func _exit_tree():
	if vp == null:
		return
	if content != null and is_instance_valid(content) and content.get_parent() == vp:
		vp.remove_child(content)
	remove_child(vp)
	_give(vp)
	vp = null
	_made = false

func set_forward_input(on: bool):
	forward_input = on
	mouse_filter = MOUSE_FILTER_PASS if on else MOUSE_FILTER_IGNORE
	if vp != null:
		vp.gui_disable_input = not on

# c: a control that isn't in the tree yet; it fills this one
func set_content(c: Control):
	content = c
	c.anchor_left = 0
	c.anchor_top = 0
	c.anchor_right = 0
	c.anchor_bottom = 0
	c.rect_position = Vector2()
	if vp != null:
		vp.add_child(c)
	_hook(c)
	c.connect("minimum_size_changed", self, "_inner_min")
	if is_inside_tree():
		_take_theme()
		_fit()
	minimum_size_changed()

func _get_minimum_size() -> Vector2:
	return content.get_combined_minimum_size() if content != null and is_instance_valid(content) else Vector2()

func _inner_min():
	minimum_size_changed()

func _ready():
	_take_theme()
	_fit()

# (the look handed down from the menu stops at the picture's edge: it is passed in by hand)
func _take_theme():
	if content == null or content.theme != null:
		return
	var p := get_parent()
	while p != null:
		if p is Control and p.theme != null:
			content.theme = p.theme
			return
		p = p.get_parent()

# how many of the screen's pixels one of the menu's is (the VR menu is drawn bigger than it's laid out)
func _menu_scale() -> float:
	var v := get_viewport()
	if v == null:
		return 1.0
	var s: Vector2 = v.get_final_transform().get_scale()
	return clamp(max(s.x, s.y), 1.0, 3.0)

func _fit():
	if content == null or vp == null or not is_inside_tree():
		return
	var s := rect_size
	if s.x < 1.0 or s.y < 1.0:
		return
	if content.rect_size != s:
		content.rect_size = s
	if _asleep:
		return
	_scale = _menu_scale()
	var px := (s * _scale).ceil()
	if vp.size != px:
		vp.size = px
	vp.set_size_override(true, s)
	vp.size_override_stretch = true
	_touch()

func _hook(n: Node):
	if n is CanvasItem:
		if not n.is_connected("draw", self, "_touch"):
			n.connect("draw", self, "_touch")
			n.connect("visibility_changed", self, "_touch")
			n.connect("item_rect_changed", self, "_touch")
	if not n.is_connected("child_entered_tree", self, "_child_in"):
		n.connect("child_entered_tree", self, "_child_in")
		n.connect("child_exiting_tree", self, "_child_out")
	for c in n.get_children():
		_hook(c)

func _child_in(n: Node):
	_hook(n)
	_touch()

func _child_out(_n: Node):
	_touch()

# something inside changed: a new picture (now, or when gap_ms allows)
func _touch():
	if _asleep:
		_dirty = true
		return
	if vp == null or not is_inside_tree() or rect_size.x < 1.0 or not is_visible_in_tree():
		_dirty = true # (made when it shows again)
		return
	# (several things changing in one frame are one new picture: it isn't taken until the frame is drawn)
	if _shot_frame == Engine.get_frames_drawn():
		return
	var now := OS.get_ticks_msec()
	if (gap_ms > 0 and now - _last < gap_ms) or not _turn():
		_dirty = true
		set_process(true)
		return
	_shoot(now)

# At most PER_FRAME new pictures in one frame of the game, over all of these:
# a row of cards scrolled into sight, or a list that changes many cards at
# once, is spread over the next frames instead of all landing in one.
const PER_FRAME := 2
const TURN_KEY := "baked_turns"
static func _turn() -> bool:
	var f := Engine.get_frames_drawn()
	var t = Engine.get_meta(TURN_KEY) if Engine.has_meta(TURN_KEY) else null
	if not (t is Array) or t[0] != f:
		Engine.set_meta(TURN_KEY, [f, 1])
		return true
	if t[1] >= PER_FRAME:
		return false
	t[1] += 1
	return true

func _shoot(now: int):
	_dirty = false
	_last = now
	_shot_frame = Engine.get_frames_drawn()
	vp.render_target_update_mode = Viewport.UPDATE_ONCE
	if not _made:
		_made = true
		var t := vp.get_texture()
		t.flags = Texture.FLAG_FILTER
		update()

func _process(_d):
	if not _dirty or _asleep or vp == null or not is_visible_in_tree():
		set_process(false)
		return
	var now := OS.get_ticks_msec()
	if now - _last >= gap_ms and _turn():
		set_process(false)
		_shoot(now)

func _draw():
	if _made and not _asleep and vp != null:
		draw_texture_rect(vp.get_texture(), Rect2(Vector2(), rect_size), false)

# out of sight: the picture is let go (and made again by wake)
func sleep():
	if _asleep:
		return
	_asleep = true
	if vp != null:
		vp.size = Vector2(2, 2)
	update()

func wake():
	if not _asleep:
		return
	_asleep = false
	_made = false
	_fit()

func asleep() -> bool:
	return _asleep

func _gui_input(ev):
	if not forward_input or _asleep or vp == null or not (ev is InputEventMouse):
		return
	# (the wheel is the list's, not the card's)
	if ev is InputEventMouseButton and ev.button_index >= BUTTON_WHEEL_UP and ev.button_index <= BUTTON_WHEEL_RIGHT:
		return
	var e: InputEventMouse = ev.duplicate()
	e.position = ev.position
	e.global_position = ev.position
	vp.input(e)
	if ev is InputEventMouseMotion and content != null:
		# (the tip of what's under the pointer in the picture: its meta "tip")
		var tip := _tip_at(content, ev.position)
		if hint_tooltip != tip:
			hint_tooltip = tip

static func _tip_at(n: Control, pos: Vector2) -> String:
	if not n.visible or not n.get_global_rect().has_point(pos):
		return ""
	for i in range(n.get_child_count() - 1, -1, -1):
		var c = n.get_child(i)
		if c is Control:
			var t := _tip_at(c, pos)
			if t != "":
				return t
	return String(n.get_meta("tip")) if n.has_meta("tip") else ""

func _notification(what):
	if what == NOTIFICATION_PREDELETE:
		# (what was in the picture goes with it)
		if content != null and is_instance_valid(content) and not content.is_inside_tree() and content.get_parent() == null:
			content.free()
		return
	if what == NOTIFICATION_VISIBILITY_CHANGED and _dirty and not _asleep and is_visible_in_tree():
		set_process(true)
	if what == NOTIFICATION_MOUSE_EXIT and forward_input and vp != null:
		# (nothing inside is under the pointer any more)
		var e := InputEventMouseMotion.new()
		e.position = Vector2(-10000, -10000)
		e.global_position = e.position
		vp.input(e)

# The ones of `list` (Baked controls) that are in sight of `scroll`, or nearly,
# are awake; the others asleep. Call it when the list is scrolled or laid out.
static func sweep(scroll: Control, list: Array, margin: float = 240.0):
	if scroll == null or not scroll.is_inside_tree():
		return
	var r := scroll.get_global_rect().grow(margin)
	for b in list:
		if not is_instance_valid(b) or not b.is_inside_tree():
			continue
		if r.intersects(b.get_global_rect()):
			b.wake()
		else:
			b.sleep()
