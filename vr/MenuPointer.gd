extends Area

# The VR menu screen: the normal menu drawn into Viewport and shown on a big
# curved screen around you (or a flat one), pointed at with the controller.
# Size, distance and curve are in Settings > VR (Rhythia.vr_menu_size /
# vr_menu_distance / vr_menu_curve); rebuild() applies them.
#
# The menu is laid out like a 1600x900 window (sized by Settings > VR > Text
# and buttons: smaller text = a bigger layout, so more fits), but drawn at
# 1920x1080 or more so its text stays sharp on the big screen. last_screen_pos
# is in the layout's pixels (Rhythia.menu_mouse uses it), and so are the events
# sent to the viewport: Viewport.input() takes them as they are (only events
# coming through a ViewportContainer get scaled), so sending drawn pixels put
# every click further right and lower than the pointer.
#
# The icon in the screen's bottom right corner (MenuResize.gd) resizes it: drag
# it to make the screen bigger or smaller, tap it for the size buttons.

onready var viewport: Viewport = get_node("Viewport")
export(Vector2) var size

var last_screen_pos: Vector2 = Vector2(0, 0)
var active: bool = false

const BASE_LAYOUT := Vector2(1600, 900) # at 100 % text size
const MIN_RENDER := Vector2(1920, 1080)
var LAYOUT := BASE_LAYOUT
const UNITS_PER_M := 2.0 # the VR world scale
const SEGMENTS := 48
var _radius := 2.86   # game units; the curve's centre is where you stand
var _arc := 1.0       # radians the curved screen spans
var _curved := true
var _scroll_left := 0.0
var _scroll_carry := 0.0
var _scroll_target = null
var _scroll_target_ms := 0
var _resize = null # [start width, start pointer width, start time] while dragging the corner icon
var _resize_moved := false
var _resize_icon = null
# Performance: the menu is redrawn every frame only while you use it (pointer
# moving on it, clicking, scrolling, typing) and for a second after; otherwise
# every other frame (its animations at half rate; the screen itself, your
# head and the pointer dot stay at full rate)
const BUSY_MS := 1200
var _busy_until := 0
var _frame := 0

func busy():
	_busy_until = OS.get_ticks_msec() + BUSY_MS

# How often the menu screen is drawn again. Drawing the whole menu is the
# costly part of the VR menu, so it isn't done every headset frame: about 60
# times a second while you use it and 40 otherwise. (The pointer, the dot and
# your view are 3D and stay at the headset's full rate.)
#
# It goes by the headset's own rate (120 Hz: every 2nd / 3rd frame), and when
# frames come late it is drawn one step less often, a step more often again
# once frames have been on time for a while.
#
# But never slower than MIN_BUSY_HZ / MIN_IDLE_HZ, counted in what the game
# really manages. That was missing: on a headset set to 120 Hz that only makes
# 60 frames a second, every frame counted as late, the menu went to "every
# fourth frame" and stayed there: 15 pictures a second, a menu that crawled.
# Leaving redraws out also only helps when the menu is what makes frames
# late; when a step changed nothing, the steps are taken back and left alone
# for a minute.
const MIN_BUSY_HZ := 36.0
const MIN_IDLE_HZ := 28.0
const NO_HELP_MS := 60000
var _slow := 0 # redraws left out on top of the usual ones (0 to 2)
var _win := 0
var _late := 0
var _good := 0
var _need_good := 180
var _eased_at := -100000
var _dt_min := 1.0
var _dt_avg := 0.0
var _hz_seen := 0.0
var _step_wins := 0 # windows since the last step slower, and how many were late all the same
var _step_late_wins := 0
var _no_slow_until := 0

# the headset's refresh rate (0 when it doesn't say: then the shortest frame lately stands in)
func _display_hz() -> float:
	var cfg = Rhythia.vr_xr_config
	if cfg != null and cfg.has_method("get_refresh_rate"):
		var hz := float(cfg.get_refresh_rate())
		if hz > 30.0:
			return hz
	return 0.0

# The menu is drawn on every Nth frame: N from the headset's rate (hz), one
# more per step (slow), and lowered again until the menu still gets its
# least pictures a second at the rate the game is really running at (fps).
static func redraw_every(hz: float, fps: float, busy: bool, slow: int) -> int:
	var least: float = MIN_BUSY_HZ if busy else MIN_IDLE_HZ
	# (90 / 120 Hz: every 2nd frame in use, every 3rd otherwise; 72 Hz: every frame, every 2nd)
	var fast: bool = hz > 80.0
	var every: int = (2 if fast else 1) if busy else (3 if fast else 2)
	every = int(min(every + slow, 4))
	while every > 1 and fps / float(every) < least:
		every -= 1
	return every

func _pace_redraw(delta: float = 0.0):
	_frame += 1
	if _frame % 120 == 1:
		_hz_seen = _display_hz()
	if delta > 0.0:
		_dt_min = min(_dt_min * 1.003, delta) # (a little longer every frame, so an old best is forgotten)
		var d: float = clamp(delta, 0.002, 0.1)
		_dt_avg = d if _dt_avg <= 0.0 else _dt_avg + (d - _dt_avg) * 0.08
	var interval: float = (1.0 / _hz_seen) if _hz_seen > 30.0 else _dt_min
	# late frames, 30 frames at a time
	if delta > 0.0:
		_win += 1
		if delta > interval * 1.45:
			_late += 1
			_good = 0
		else:
			_good += 1
		if _win >= 30:
			var late_win: bool = _late >= 8
			if _slow > 0:
				_step_wins += 1
				if late_win:
					_step_late_wins += 1
				# (three windows on: still late in all of them, so it isn't the menu's drawing)
				if _step_wins >= 3 and _step_late_wins >= 3:
					_slow = 0
					_no_slow_until = OS.get_ticks_msec() + NO_HELP_MS
					Rhythia.trail("VR menu: drawing it less often didn't bring the frames back on time, so it's drawn as usual again")
			if late_win and _slow < 2 and OS.get_ticks_msec() >= _no_slow_until:
				# (late again right after easing off: it is given longer before the next try)
				if _frame - _eased_at < 240:
					_need_good = int(min(_need_good * 3, 5400))
				_slow += 1
				_step_wins = 0
				_step_late_wins = 0
				Rhythia.trail("VR menu: frames are late, the menu is redrawn less often (step %d)" % _slow)
			_win = 0
			_late = 0
		if _slow > 0 and _good >= _need_good:
			_slow -= 1
			_good = 0
			_eased_at = _frame
	var fps: float = (1.0 / _dt_avg) if _dt_avg > 0.0 else (1.0 / interval)
	var every := redraw_every(1.0 / interval, fps, OS.get_ticks_msec() < _busy_until or _resize != null, _slow)
	if every == 1:
		if viewport.render_target_update_mode != Viewport.UPDATE_ALWAYS:
			viewport.render_target_update_mode = Viewport.UPDATE_ALWAYS
		return
	viewport.render_target_update_mode = Viewport.UPDATE_ONCE if _frame % every == 0 else Viewport.UPDATE_DISABLED

# Lays the menu out for the text size setting (and draws it at least 1920x1080).
func apply_layout():
	var pct: float = clamp(float(Rhythia.get("vr_menu_ui")), 60.0, 140.0)
	var lay := (BASE_LAYOUT * 100.0 / pct).round()
	var render := Vector2(max(lay.x, MIN_RENDER.x), max(lay.y, MIN_RENDER.y))
	if lay == LAYOUT and viewport.size == render:
		return
	LAYOUT = lay
	viewport.size = render
	viewport.set_size_override(true, LAYOUT)
	viewport.size_override_stretch = true
	last_screen_pos = LAYOUT / 2

func _px(p: Vector2) -> Vector2:
	return p # events go in layout pixels (see the top)

# Builds the screen for the settings: its shape, what the pointer hits, and how
# far in front of you it is.
func rebuild():
	apply_layout()
	var dist: float = clamp(float(Rhythia.get("vr_menu_distance")), 0.8, 4.0) * UNITS_PER_M
	var deg: float = clamp(float(Rhythia.get("vr_menu_size")), 40.0, 160.0)
	_curved = bool(Rhythia.get("vr_menu_curve"))
	_radius = dist
	var w: float
	if _curved:
		_arc = deg2rad(deg)
		w = _radius * _arc
	else:
		w = 2.0 * dist * tan(deg2rad(min(deg, 130.0)) / 2.0)
	var h: float = w * LAYOUT.y / LAYOUT.x
	size = Vector2(w, h)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n: int = SEGMENTS if _curved else 1
	for i in range(n):
		var u0: float = float(i) / n
		var u1: float = float(i + 1) / n
		var a := _edge(u0, w)
		var b := _edge(u1, w)
		var tl := Vector3(a.x, h / 2.0, a.y)
		var bl := Vector3(a.x, -h / 2.0, a.y)
		var tr := Vector3(b.x, h / 2.0, b.y)
		var br := Vector3(b.x, -h / 2.0, b.y)
		for v in [[tl, Vector2(u0, 0)], [tr, Vector2(u1, 0)], [br, Vector2(u1, 1)], [tl, Vector2(u0, 0)], [br, Vector2(u1, 1)], [bl, Vector2(u0, 1)]]:
			st.add_uv(v[1])
			st.add_normal(Vector3(0, 0, 1))
			st.add_vertex(v[0])
	var mesh: ArrayMesh = st.commit()
	var mat = _screen_material()
	mesh.surface_set_material(0, mat)
	$Screen.mesh = mesh
	var shape := ConcavePolygonShape.new()
	shape.set_faces(mesh.get_faces())
	$CollisionShape.shape = shape
	$CollisionShape.transform = Transform()
	var t := transform
	t.origin.z = -dist
	transform = t
	if has_meta("home"):
		var home: Transform = get_meta("home")
		home.origin.z = -dist
		set_meta("home", home)

# the screen's look: the menu picture through menu_screen.shader, which
# smooths it where the screen shows it smaller than it's drawn (jagged,
# shimmering text in the headset)
var _screen_mat: ShaderMaterial = null
func _screen_material() -> Material:
	if _screen_mat == null:
		_screen_mat = ShaderMaterial.new()
		_screen_mat.shader = load("res://vr/menu_screen.shader")
		var tex: ViewportTexture = viewport.get_texture()
		tex.flags = Texture.FLAG_FILTER
		_screen_mat.set_shader_param("menu", tex)
	return _screen_mat

# x and z of the screen's edge at u (0 left .. 1 right); the screen's centre is
# at the origin, the curve's centre at z = radius.
func _edge(u: float, w: float) -> Vector2:
	if not _curved:
		return Vector2((u - 0.5) * w, 0.0)
	var a: float = (u - 0.5) * _arc
	return Vector2(_radius * sin(a), _radius * (1.0 - cos(a)))

# Where on the menu (0..1) a point on the screen is, and the angle there.
func _uv(lp: Vector3) -> Vector3:
	var u: float
	var ang := 0.0
	if _curved:
		ang = atan2(lp.x, _radius - lp.z)
		u = ang / _arc + 0.5
	else:
		u = lp.x / size.x + 0.5
	var v: float = 0.5 - lp.y / size.y
	return Vector3(clamp(u, 0, 1), clamp(v, 0, 1), ang)

# Thumbstick up / down (either hand) scrolls whatever the pointer is on: the
# settings pages and other scrolling boxes are moved directly (a mouse wheel
# over a number box or slider would change its value instead), anything else
# (the map list) gets mouse wheel steps.
func _scroll(delta: float):
	var y := 0.0
	for hand in [Rhythia.vr_player.left_hand, Rhythia.vr_player.right_hand]:
		if hand != null and hand.has_method("get_joystick_axis"):
			var v: float = hand.get_joystick_axis(1)
			if abs(v) > abs(y):
				y = v
	scroll_by(y, delta)

func scroll_by(y: float, delta: float):
	if abs(y) >= 0.25:
		busy()
	if abs(y) < 0.25:
		_scroll_left = 0.0
		_scroll_carry = 0.0
		_scroll_target = null
		return
	var t: float = (abs(y) - 0.25) / 0.75
	var now := OS.get_ticks_msec()
	if _scroll_target == null or not is_instance_valid(_scroll_target) or now - _scroll_target_ms > 300:
		_scroll_target = _scroll_box_at(last_screen_pos)
		_scroll_target_ms = now
	if _scroll_target != null and is_instance_valid(_scroll_target):
		# about 1 to 5 screens a second, faster the further you push
		_scroll_carry += delta * lerp(250.0, 1400.0, t * t) * (LAYOUT.y / 720.0) * (-1.0 if y > 0 else 1.0)
		var step := int(_scroll_carry)
		if step != 0:
			_scroll_carry -= step
			_scroll_target.scroll_vertical += step
		return
	# a wheel step about 12 times a second at full tilt, sooner the further you push
	_scroll_left -= delta * lerp(3.0, 12.0, t)
	if _scroll_left > 0.0:
		return
	_scroll_left = 1.0
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.position = _px(last_screen_pos)
		ev.global_position = ev.position
		ev.button_index = BUTTON_WHEEL_UP if y > 0 else BUTTON_WHEEL_DOWN
		ev.pressed = pressed
		ev.factor = 1.0
		viewport.input(ev)

# The innermost (topmost) scroll box under a point of the menu (layout pixels)
# that has something to scroll.
func _scroll_box_at(p: Vector2):
	var found = [null]
	_find_scroll(viewport, p, found)
	return found[0]

func _find_scroll(n: Node, p: Vector2, found: Array):
	if n is CanvasItem and not n.visible:
		return
	if n is ScrollContainer and n.get_global_rect().has_point(p):
		var bar: VScrollBar = n.get_v_scrollbar()
		if n.scroll_vertical_enabled and bar.max_value - bar.page > 1.0:
			found[0] = n
	for c in n.get_children():
		if c is Viewport:
			continue
		_find_scroll(c, p, found)

# --- Resizing from the corner icon -------------------------------------------

# Where the pointer ray meets the screen's (endless) surface, as the width the
# screen would need for its bottom right corner to be there.
func _pointer_width():
	var ray: RayCast = Rhythia.vr_player.primary_ray
	var from: Vector3 = global_transform.xform_inv(ray.global_transform.origin)
	var dir: Vector3 = (global_transform.basis.inverse() * ray.global_transform.basis.xform(ray.cast_to)).normalized()
	var hit = null
	if _curved:
		# cylinder around (0, y, radius), the screen's curve
		var o := Vector2(from.x, from.z - _radius)
		var d := Vector2(dir.x, dir.z)
		var a: float = d.dot(d)
		var b: float = 2.0 * o.dot(d)
		var c: float = o.dot(o) - _radius * _radius
		var disc: float = b * b - 4.0 * a * c
		if a < 1e-6 or disc < 0.0:
			return null
		var tt: float = (-b - sqrt(disc)) / (2.0 * a)
		if tt < 0.0:
			tt = (-b + sqrt(disc)) / (2.0 * a)
		if tt < 0.0:
			return null
		hit = from + dir * tt
		var ang: float = atan2(hit.x, _radius - hit.z)
		var wx: float = 2.0 * abs(ang) * _radius
		var wy: float = 2.0 * abs(hit.y) * LAYOUT.x / LAYOUT.y
		return (wx + wy) / 2.0
	if abs(dir.z) < 1e-6:
		return null
	var tf: float = -from.z / dir.z
	if tf < 0.0:
		return null
	hit = from + dir * tf
	return (2.0 * abs(hit.x) + 2.0 * abs(hit.y) * LAYOUT.x / LAYOUT.y) / 2.0

func begin_resize(icon):
	_resize_icon = icon
	var pw = _pointer_width()
	if pw == null or pw < 0.01:
		return
	_resize = [size.x, pw, OS.get_ticks_msec()]
	_resize_moved = false

func _drag_resize():
	if _resize == null:
		return
	var held: bool = Input.is_action_pressed("vr_click") or Input.is_mouse_button_pressed(BUTTON_LEFT)
	if not held:
		var tapped: bool = not _resize_moved and OS.get_ticks_msec() - int(_resize[2]) < 600
		_resize = null
		if _resize_moved:
			Rhythia.save_settings()
		elif tapped and is_instance_valid(_resize_icon):
			_resize_icon.toggle_panel()
		return
	var pw = _pointer_width()
	if pw == null:
		return
	var w: float = float(_resize[0]) * pw / float(_resize[1])
	var deg: float
	if _curved:
		deg = rad2deg(w / _radius)
	else:
		deg = rad2deg(2.0 * atan(w / (2.0 * _radius)))
	deg = clamp(deg, 40.0, 160.0)
	if abs(deg - float(Rhythia.vr_menu_size)) >= 0.5:
		if abs(deg - float(Rhythia.vr_menu_size)) >= 1.5:
			_resize_moved = true
		if _resize_moved:
			Rhythia.vr_menu_size = deg
			rebuild()

func _input(event: InputEvent):
	# a release always reaches the menu (also when the pointer left the screen
	# while dragging), or what was held would stay pressed
	var release: bool = (event is InputEventMouseButton or event is InputEventJoypadButton) and not event.is_pressed()
	if active or release:
		if event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton:
			busy()
		if event is InputEventKey:
			viewport.input(event)
		elif event is InputEventMouseButton:
			var e: InputEventMouseButton = event as InputEventMouseButton
			if e.pressed:
				Rhythia.trail("VR click at %s" % last_screen_pos)
			if e.button_index == BUTTON_LEFT:
				_left(e.is_pressed())
			else:
				var ev: InputEventMouseButton = InputEventMouseButton.new()
				ev.position = _px(last_screen_pos)
				ev.button_index = e.button_index
				ev.button_mask = e.button_mask
				ev.pressed = e.is_pressed()
				viewport.input(ev)
		elif event is InputEventJoypadButton and (event as InputEventJoypadButton):
			var e: InputEventJoypadButton = event
			if e.is_action("vr_click"): # (the binds: a tracked hand's index pinch too, its other pinches not)
				if _keyboard_press(e):
					return # (typing: _hand_typing presses the key, for either hand)
				if e.pressed:
					Rhythia.trail("VR trigger at %s" % last_screen_pos)
				_left(event.is_pressed())

# The click sent to the menu. A Godot button stays held until it gets a
# release, and while one is held the next click goes to it: a lost release,
# or one click coming twice (trigger and mouse), left the Random button held
# and the click on Start picked another map. So: a 2nd press straight after
# the 1st is the same click (dropped); a press while one is still down lets go
# of the old one off the screen first (a release off a button doesn't press
# it); a release with nothing down is dropped.
var _left_down := false
var _left_down_at := 0
func _left(pressed: bool):
	var now := OS.get_ticks_msec()
	if pressed:
		if _left_down:
			if now - _left_down_at < 120:
				return
			_send_left(false, Vector2(-100000, -100000))
		_left_down = true
		_left_down_at = now
	else:
		if not _left_down:
			return
		_left_down = false
	_send_left(pressed, _px(last_screen_pos))

func _send_left(pressed: bool, pos: Vector2):
	var ev: InputEventMouseButton = InputEventMouseButton.new()
	ev.position = pos
	ev.global_position = pos
	ev.button_index = BUTTON_LEFT
	ev.button_mask = BUTTON_MASK_LEFT if pressed else 0
	ev.pressed = pressed
	viewport.input(ev)
	if pressed:
		# (crash reports: a crash inside the click's own code stops before this
		# line; one while drawing what it changed stops before "frame drawn")
		Rhythia.trail("VR click handled")
		Rhythia.trail("VR click lands on: %s" % _control_at(pos))
		Rhythia.trail_frames(2)

# (crash reports / session logs: the control a click at p lands on, the one
# drawn on top that takes the mouse; to find what's in the way when a button
# can't be clicked in VR)
func _control_at(p: Vector2) -> String:
	var best = null
	var best_key := -1.0
	var stack := [[viewport, 0]]
	var order := 0
	while not stack.empty():
		var it = stack.pop_back()
		var n: Node = it[0]
		var layer: int = it[1]
		if n is CanvasLayer:
			if not n.visible if n.get("visible") != null else false:
				continue
			layer = n.layer
		if n is CanvasItem and not n.visible:
			continue
		order += 1
		if n is Control and n.mouse_filter != Control.MOUSE_FILTER_IGNORE and n.get_global_rect().has_point(p):
			var key: float = layer * 1e7 + order
			if key > best_key:
				best_key = key
				best = n
		var kids := n.get_children()
		for i in range(kids.size() - 1, -1, -1):
			stack.append([kids[i], layer])
	if best == null:
		return "nothing"
	var path := String(viewport.get_path_to(best))
	return "%s (%s) %s" % [path.right(max(0, path.length() - 140)), best.get_class(), str(best.get("text")).left(30) if best.get("text") != null else ""]

# crash reports: what each click lands on (a pressed button takes the focus
# before its own code runs)
func _on_focus_changed(c):
	if c is Node:
		var path := String(viewport.get_path_to(c))
		Rhythia.trail("VR menu focus: %s" % path.right(max(0, path.length() - 160)))

func _process(delta):
	_pace_redraw(delta)
	_drag_resize()
	active = (Rhythia.vr_player.primary_ray.is_colliding() and (Rhythia.vr_player.primary_ray.get_collider() == self))
	if active:

		var p = Rhythia.vr_player.primary_ray.get_collision_point()

		var lp3 = global_transform.xform_inv(p)
		var uv := _uv(lp3)
		var screen_pos = Vector2(round(uv.x * LAYOUT.x), round(uv.y * LAYOUT.y))
		if screen_pos != last_screen_pos:
			var ev: InputEventMouseMotion = InputEventMouseMotion.new()
			var relative = _px(screen_pos - last_screen_pos)
			ev.relative = relative
			ev.speed = relative / delta
			ev.pressure = Input.get_action_raw_strength("vr_click")
			ev.position = _px(screen_pos)
			ev.global_position = ev.position

			viewport.input(ev)
			last_screen_pos = screen_pos
			busy()
		_scroll(delta)

		# the dot lies on the screen, facing you, just in front of it
		var face: Basis = global_transform.basis * Basis(Vector3.UP, -uv.z)
		$Pointer.global_transform = Transform(face.orthonormalized(), p + face.z.normalized() * 0.004)
		$PointerTrail.global_transform = $Pointer.global_transform
		$Pointer.visible = true
		$PointerTrail.emitting = Rhythia.cursor_trail
		$Pointer.scale = Vector3(Rhythia.cursor_scale, Rhythia.cursor_scale, Rhythia.cursor_scale) * 0.5
		var sc: CurveTexture = $PointerTrail.process_material.scale_curve
		sc.curve.set_point_value(0, Rhythia.cursor_scale * 0.5)

		# (about equal: the trail keeps its time less exactly than the setting
		# does, so 0.15 read back as 0.150000006 and never equalled 0.15. With
		# most Trail Times the amount and time were therefore set again every
		# frame, and setting the amount starts the trail over: it showed nothing
		# or flickered.)
		var target_detail: int = int(max(1.0, round(float(Rhythia.trail_detail) * (1 + float(Rhythia.smart_trail)))))
		var target_life: float = max(0.01, float(Rhythia.trail_time))
		if $PointerTrail.amount != target_detail or not is_equal_approx($PointerTrail.lifetime, target_life):
			$PointerTrail.amount = target_detail
			$PointerTrail.lifetime = target_life

		if Rhythia.cursor_color_type == Globals.CURSOR_RAINBOW:
			$Pointer.mesh.material.albedo_color = Color.from_hsv(Rhythia.rainbow_t * 0.1, 0.65, 1)
			$PointerTrail.draw_pass_1.material.albedo_color = Color.from_hsv(Rhythia.rainbow_t * 0.1, 0.65, 1)
		else:
			$Pointer.mesh.material.albedo_color = Rhythia.cursor_color
			$PointerTrail.draw_pass_1.material.albedo_color = Rhythia.cursor_color
	else:
		$Pointer.visible = false
		$PointerTrail.emitting = false
	_hand_typing()

# Both hands type: while the keyboard is up, both beams are on and each hand
# types on its own: its trigger presses the key it points at, straight away (a
# press, like Quest's keyboard), so one hand can hold its trigger while the
# other one types. Neither goes through the menu's one mouse click for keys
# (_input leaves keyboard presses to this); the rest of the menu (the
# keyboard's bar, Reset, the text box) still works with the main hand's click.
var _kb = null
var _dots := [null, null] # (the other hand's dot; the main hand uses $Pointer)
var _was_down := [false, false]
var _typing_on := false
const TRIGGER := 15 # (JOY_VR_TRIGGER)

func _keyboard_up() -> bool:
	if _kb == null or not is_instance_valid(_kb):
		_kb = viewport.find_node("VRKeyboard", true, false)
	return _kb != null and _kb.panel != null and _kb.panel.visible

func _hand_trigger(hand) -> bool:
	if not (hand is ARVRController):
		return false
	var buttons: Array = [VRPlayer.HAND_PINCH] if VRPlayer.is_tracked_hand(hand) else Rhythia.vr_bind("vr_click") + [TRIGGER]
	for b in buttons:
		if hand.is_button_pressed(int(b)):
			return true
	return false

func _hand_typing():
	var vp = Rhythia.vr_player
	if vp == null:
		return
	var up: bool = _keyboard_up()
	var rays: Array = [vp.left_ray, vp.right_ray]
	var hands: Array = [vp.left_hand, vp.right_hand]
	if up != _typing_on:
		_typing_on = up
		if not up:
			# (the other hand's beam goes off again, as before the keyboard)
			for i in 2:
				if rays[i] != null and rays[i] != vp.primary_ray:
					rays[i].enabled = false
				if _dots[i] != null:
					_dots[i].visible = false
				_was_down[i] = false
			if _kb != null and is_instance_valid(_kb):
				_kb.light_hand(0, null)
				_kb.light_hand(1, null)
	if not up:
		return
	for i in 2:
		var ray: RayCast = rays[i]
		if ray == null:
			continue
		var main: bool = ray == vp.primary_ray
		if not main:
			if not ray.enabled:
				ray.enabled = true
			ray.force_raycast_update()
			if ray.has_method("update_beam"):
				ray.update_beam()
		var key = null
		if ray.is_colliding() and ray.get_collider() == self:
			var p: Vector3 = ray.get_collision_point()
			var uv := _uv(global_transform.xform_inv(p))
			key = _kb.key_at(Vector2(round(uv.x * LAYOUT.x), round(uv.y * LAYOUT.y)))
			if not main:
				if _dots[i] == null:
					_dots[i] = $Pointer.duplicate(0)
					_dots[i].name = "HandPointer%d" % i
					add_child(_dots[i])
				var face: Basis = global_transform.basis * Basis(Vector3.UP, -uv.z)
				_dots[i].global_transform = Transform(face.orthonormalized(), p + face.z.normalized() * 0.004)
				_dots[i].scale = $Pointer.scale
				_dots[i].visible = true
				busy()
		elif not main and _dots[i] != null:
			_dots[i].visible = false
		if main and _dots[i] != null:
			_dots[i].visible = false
		_kb.light_hand(i, key)
		var down: bool = _hand_trigger(hands[i])
		if down and not _was_down[i] and key != null:
			_kb.press_key(key)
		_was_down[i] = down

# a trigger on the keyboard: typed by _hand_typing, not clicked (true = leave it)
func _keyboard_press(e: InputEventJoypadButton) -> bool:
	if not _keyboard_up():
		return false
	var vp = Rhythia.vr_player
	if vp == null:
		return false
	var main_hand = vp.left_hand if vp.primary_ray == vp.left_ray else vp.right_hand
	if main_hand is ARVRController and e.device != main_hand.get_joystick_id():
		return true # (the other hand: only ever types)
	return e.pressed and _kb.key_at(last_screen_pos) != null

func _ready():
	# the menu screen keeps its own "input handled" state: with the main
	# window's, a click or pointer move was dropped whenever something on the
	# window had used the last event
	viewport.handle_input_locally = true
	viewport.connect("gui_focus_changed", self, "_on_focus_changed")
	# laid out like a window, drawn sharper
	LAYOUT = Vector2.ZERO
	rebuild()
	var icon = load("res://vr/MenuResize.gd").new()
	icon.name = "MenuResize"
	icon.screen = self
	viewport.add_child(icon)
	# on top of the menu, under the boxes and keyboard moved here later
	viewport.move_child(icon, viewport.get_node("Menu").get_index() + 1)
	var img = Globals.imageLoader.load_if_exists("user://cursor")
	if img: $Pointer.mesh.material.albedo_texture = img

	var img2 = Globals.imageLoader.load_if_exists("user://trail")
	if img2: $PointerTrail.draw_pass_1.material.albedo_texture = img2
	elif img: $PointerTrail.draw_pass_1.material.albedo_texture = img
