extends Node

# Siamese Dungeon in VR (SdGame.vr): you stand in the dungeon yourself.
#
# The dungeon's world goes into the headset's own world (no picture of its
# own, as on a screen), the VR menu around you is hidden while you are inside,
# and the VR player (vr/VRPlayer.tscn) is moved each frame so your head is
# where the player is:
#   - real steps walk you (room scale); the other hand's stick walks too, and
#     the gun hand's stick turns you in steps (no smooth turning: kinder to
#     the stomach)
#   - the gun is in your hand and shoots where it points (a thin laser shows where)
#   - the HUD is drawn into a picture that hangs in front of your eyes; the
#     shops, the pause window and the solo / multiplayer choice hang still in
#     front of you instead, and are clicked with the gun hand's trigger
#
# Controls (the gun hand is the pointing hand: Settings > VR, or the menu button):
#   gun hand    trigger: fire / click / next line    grip: next gun
#               B or Y: reload    stick left / right: turn    stick up: jump
#   other hand  stick: walk    trigger: jump    grip: previous gun
#               B or Y: pause (or close a shop)
#   A or X held: recenter (the game's own)
# Fake VR (desktop) keeps the keys and the mouse.

const PANEL := Vector2(1.2, 0.675) # metres, the HUD's picture
const HUD_SIZE := Vector2(1280, 720)
const TURN := 0.5236 # 30 degrees a step
const LASER := 60.0
const DEAD := 0.18 # (stick dead zone)

# the HUD's picture: drawn over everything (it never goes into a wall), in the
# colours it was drawn in (like vr/menu_screen.shader)
const HUD_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disable, shadows_disabled, blend_mix;
uniform sampler2D hud : hint_albedo;
vec3 to_linear(vec3 c) {
	return mix(pow((c + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), c * (1.0 / 12.92), lessThan(c, vec3(0.04045)));
}
void fragment() {
	vec4 c = texture(hud, UV);
	ALBEDO = to_linear(c.rgb);
	ALPHA = c.a;
}
"""

var game
var vrp
var fake := false
var hud_vp: Viewport
var fixed := false # (the HUD's picture is standing still: a window is open)
var _panel: MeshInstance
var _laser: MeshInstance
var _laser_mat: SpatialMaterial
var _dot: MeshInstance
var _fade_q: MeshInstance
var _fade_mat: SpatialMaterial
var _glove: MeshInstance
var _head_y0 := 0.0
var _origin_was := Transform()
var _last_local = null # (Vector3: where the head was over the floor, last frame)
var _turn := 0.0
var _turn_armed := true
var _yaw_set := 0.0
var _was := {} # what was changed outside the dungeon, to put back
var _held := {}
var _down := false
var _scroll_t := 0.0
var _px := Vector2(-1, -1)
var _on := false

static func can(tree: SceneTree) -> bool:
	var r = tree.root.get_node_or_null("Rhythia")
	if r == null or not bool(r.get("vr")):
		return false
	var p = r.get("vr_player")
	return p != null and is_instance_valid(p) and p.is_inside_tree() and p.get("head") != null

# --- in and out --------------------------------------------------------------------

func begin(g):
	game = g
	var r = get_node("/root/Rhythia")
	vrp = r.vr_player
	fake = bool(r.get("fake_vr"))
	_on = true
	# the menu around you: hidden while you are inside
	var cs = get_tree().current_scene
	if cs is Spatial and cs.visible:
		cs.visible = false
		_was["scene"] = cs
	var screen = r.get("vr_menu")
	if screen != null and is_instance_valid(screen):
		_was["screen"] = [screen, screen.is_processing(), screen.is_physics_processing(), screen.is_processing_input(), screen.is_processing_unhandled_input()]
		screen.set_process(false)
		screen.set_physics_process(false)
		screen.set_process_input(false)
		screen.set_process_unhandled_input(false)
		var svp = screen.get("viewport")
		if svp is Viewport:
			_was["screen_vp"] = [svp, svp.render_target_update_mode]
			svp.render_target_update_mode = Viewport.UPDATE_DISABLED
	# (metres: your arms and steps are their real size in here)
	if "world_scale" in vrp.origin:
		_was["scale"] = vrp.origin.world_scale
		vrp.origin.world_scale = 1.0
	var head: Camera = vrp.head
	_was["env"] = head.environment
	_was["far"] = head.far
	_was["near"] = head.near
	head.environment = game.env
	head.far = 420.0
	head.near = 0.05
	_was["vrp"] = vrp.global_transform
	_was["hands"] = []
	for h in [vrp.left_hand, vrp.right_hand]:
		var m = h.get_node_or_null("Mesh")
		if m != null and m.visible:
			m.visible = false
			_was.hands.append(m)
	_beams(false)
	_make()
	_head_y0 = _head_local().origin.y
	_origin_was = vrp.origin.transform
	_yaw_set = game.yaw
	_turn = 0.0

func end():
	if not _on:
		return
	_on = false
	if _was.has("scene") and is_instance_valid(_was.scene):
		_was.scene.visible = true
	if _was.has("screen") and is_instance_valid(_was.screen[0]):
		var s = _was.screen
		s[0].set_process(s[1])
		s[0].set_physics_process(s[2])
		s[0].set_process_input(s[3])
		s[0].set_process_unhandled_input(s[4])
	if _was.has("screen_vp") and is_instance_valid(_was.screen_vp[0]):
		_was.screen_vp[0].render_target_update_mode = _was.screen_vp[1]
	if vrp != null and is_instance_valid(vrp):
		if _was.has("scale") and "world_scale" in vrp.origin:
			vrp.origin.world_scale = _was.scale
		var head: Camera = vrp.head
		head.environment = _was.get("env")
		head.far = float(_was.get("far", head.far))
		head.near = float(_was.get("near", head.near))
		vrp.global_transform = _was.get("vrp", Transform())
		for m in _was.get("hands", []):
			if is_instance_valid(m):
				m.visible = true
		_beams(true)
		if _fade_q != null and is_instance_valid(_fade_q):
			_fade_q.queue_free()
		if vrp.has_method("recenter_to_head") and not fake:
			vrp.recenter_to_head() # (the menu in front of you again)
	_was.clear()

func _exit_tree():
	end()

# the pointers' beams: hidden while inside (the pointer redraws them every
# frame, so this is done every frame too), shown as they were on the way out
func _beams(on: bool):
	if on:
		for b in _was.get("beams", []):
			if is_instance_valid(b):
				b.visible = true
		return
	if not _was.has("beams"):
		_was["beams"] = []
		for ray in [vrp.left_ray, vrp.right_ray]:
			var b0 = ray.get_node_or_null("Beam")
			if b0 != null and b0.visible:
				_was.beams.append(b0)
	for ray in [vrp.left_ray, vrp.right_ray]:
		for c in ray.get_children():
			if c is Spatial:
				c.visible = false

# the HUD's picture, the laser, the dark over your eyes, the glove
func _make():
	hud_vp = Viewport.new()
	hud_vp.name = "HudVP"
	hud_vp.size = HUD_SIZE
	hud_vp.transparent_bg = true
	hud_vp.render_target_v_flip = true
	hud_vp.render_target_update_mode = Viewport.UPDATE_ALWAYS
	hud_vp.usage = Viewport.USAGE_2D
	hud_vp.disable_3d = true
	hud_vp.msaa = Viewport.MSAA_DISABLED
	add_child(hud_vp)
	_panel = MeshInstance.new()
	var q := QuadMesh.new()
	q.size = PANEL
	_panel.mesh = q
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = HUD_SHADER
	sm.shader = sh
	sm.render_priority = 100
	var tex: ViewportTexture = hud_vp.get_texture()
	tex.flags = Texture.FLAG_FILTER
	sm.set_shader_param("hud", tex)
	_panel.material_override = sm
	_panel.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	game.vp.add_child(_panel)

	_laser_mat = SpatialMaterial.new()
	_laser_mat.flags_unshaded = true
	_laser_mat.flags_transparent = true
	_laser_mat.albedo_color = Color(1.0, 0.25, 0.2, 0.45)
	_laser = MeshInstance.new()
	var cm := CubeMesh.new()
	cm.size = Vector3.ONE
	_laser.mesh = cm
	_laser.material_override = _laser_mat
	_laser.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	game.vp.add_child(_laser)
	_dot = MeshInstance.new()
	var sp := SphereMesh.new()
	sp.radius = 0.5
	sp.height = 1.0
	sp.radial_segments = 10
	sp.rings = 6
	_dot.mesh = sp
	var dm := SpatialMaterial.new()
	dm.flags_unshaded = true
	dm.flags_no_depth_test = true
	dm.render_priority = 99
	dm.albedo_color = Color(1.0, 0.3, 0.25)
	_dot.material_override = dm
	_dot.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	game.vp.add_child(_dot)

	# (black for the fades between places, red-dark when you are down)
	_fade_mat = SpatialMaterial.new()
	_fade_mat.flags_unshaded = true
	_fade_mat.flags_transparent = true
	_fade_mat.flags_no_depth_test = true
	_fade_mat.params_cull_mode = SpatialMaterial.CULL_DISABLED
	_fade_mat.render_priority = 127
	_fade_q = MeshInstance.new()
	var fq := QuadMesh.new()
	fq.size = Vector2(3, 3)
	_fade_q.mesh = fq
	_fade_q.material_override = _fade_mat
	_fade_q.translation = Vector3(0, 0, -0.12)
	_fade_q.visible = false
	vrp.head.add_child(_fade_q)

	var gm := SpatialMaterial.new()
	gm.albedo_color = Color(0.12, 0.1, 0.14)
	gm.roughness = 0.8
	_glove = MeshInstance.new()
	var gs := SphereMesh.new()
	gs.radius = 0.5
	gs.height = 1.0
	_glove.mesh = gs
	_glove.material_override = gm
	_glove.scale = Vector3(0.08, 0.06, 0.11)
	game.vp.add_child(_glove)

# --- each frame -----------------------------------------------------------------------

func gun_hand() -> Spatial:
	return vrp.left_hand if bool(get_node("/root/Rhythia").vr_left_handed) else vrp.right_hand

func off_hand() -> Spatial:
	return vrp.right_hand if gun_hand() == vrp.left_hand else vrp.left_hand

func gun_ray() -> Spatial:
	return vrp.left_ray if gun_hand() == vrp.left_hand else vrp.right_ray

# where the gun points from, and which way (shots, clicks in the hall)
func aim_from() -> Transform:
	var t: Transform = gun_ray().global_transform
	return Transform(t.basis.orthonormalized(), t.origin)

# the head, in the VR player's own space
func _head_local() -> Transform:
	return vrp.origin.transform * vrp.head.transform

func head_t() -> Transform:
	return vrp.head.global_transform

# your body follows your head; the game's yaw / pitch follow the head and the gun
func place(delta: float):
	if not _on or not is_instance_valid(vrp):
		return
	# (game code turned you: a new place, a spawn)
	if abs(wrapf(game.yaw - _yaw_set, -PI, PI)) > 0.0001:
		_turn += wrapf(game.yaw - _yaw_set, -PI, PI)
	var H := _head_local()
	if not vrp.origin.transform.is_equal_approx(_origin_was):
		# (recentered: the head stays at the player's eye height)
		_origin_was = vrp.origin.transform
		_head_y0 = H.origin.y
		_last_local = null
	var local := Vector3(H.origin.x, 0, H.origin.z)
	var basis := Basis(Vector3.UP, _turn)
	if _last_local != null and game.alive and not game.paused and game.scene != null:
		var walk: Vector3 = basis.xform(local - _last_local)
		if walk.length() < 0.5:
			var np: Vector3 = game.scene.resolve(game.ppos + walk, game.PR)
			game.ppos.x = np.x
			game.ppos.z = np.z
	_last_local = local
	var lift: float = game.EYE - _head_y0
	vrp.global_transform = Transform(basis, game.ppos - basis.xform(local) + Vector3(0, lift, 0))
	var f: Vector3 = -vrp.head.global_transform.basis.z
	game.yaw = atan2(-f.x, -f.z)
	_yaw_set = game.yaw
	var a := aim_from()
	var d: Vector3 = -a.basis.z
	game.pitch = clamp(asin(clamp(d.y, -1.0, 1.0)), -1.45, 1.45)
	_beams(false)

# the gun in your hand, the laser, the glove, the HUD's picture, the dark
func frame(delta: float, dip: float, rc: float):
	if not _on:
		return
	var a := aim_from()
	var menu: bool = game.paused or game.shop_on or game.picking
	var g: Spatial = game._gun
	g.global_transform = a * Transform(Basis(Vector3.RIGHT, rc * 0.2 - dip * 0.9), Vector3(0, 0, rc * 0.04))
	g.visible = game.alive and not menu
	var oh := off_hand()
	_glove.global_transform = Transform(oh.global_transform.basis.orthonormalized().scaled(Vector3(0.08, 0.06, 0.11)), oh.global_transform.origin)
	_glove.visible = true
	_show_panel(menu)
	var o: Vector3 = a.origin
	var d: Vector3 = -a.basis.z
	if menu:
		_point(o, d, delta)
	elif game.alive and game.scene != null:
		var res: Dictionary = game.scene.raycast(o, d, LASER)
		_line(game._muzzle_at(), res.point)
		_dot.global_transform = Transform(Basis().scaled(Vector3.ONE * 0.035), res.point)
		_dot.visible = true
	else:
		_laser.visible = false
		_dot.visible = false
	var dim: float = 0.0
	var col := Color(0, 0, 0)
	if not game.alive:
		dim = min(0.55, game.dead_t * 0.4)
		col = Color(0.25, 0, 0)
	if game.hurt_flash > 0.0:
		dim = max(dim, game.hurt_flash * 0.22)
		col = Color(0.5, 0, 0)
	var fd: float = game._fade
	if fd > dim:
		col = col.linear_interpolate(Color(0, 0, 0), clamp((fd - dim) / max(0.01, 1.0 - dim), 0.0, 1.0))
		dim = fd
	_fade_q.visible = dim > 0.003
	col.a = dim
	_fade_mat.albedo_color = col

func _line(from: Vector3, to: Vector3):
	var d := to - from
	var l := d.length()
	if l < 0.05:
		_laser.visible = false
		return
	_laser.visible = true
	_laser.look_at_from_position(from + d * 0.5, to, Vector3.UP if abs(d.normalized().y) < 0.98 else Vector3.RIGHT)
	_laser.scale = Vector3(0.004, 0.004, l)

func _show_panel(menu: bool):
	var ht := head_t()
	if menu:
		if not fixed:
			# (standing still in front of you, level, a little further and bigger)
			fixed = true
			var f: Vector3 = -ht.basis.z
			f.y = 0.0
			if f.length() < 0.01:
				f = Vector3(0, 0, -1)
			f = f.normalized()
			var at: Vector3 = ht.origin + f * 1.5 - Vector3(0, 0.1, 0)
			var t := Transform().looking_at(f, Vector3.UP) # (its face, +Z, toward you)
			_panel.global_transform = Transform(t.basis.scaled(Vector3.ONE * 1.45), at)
	else:
		fixed = false
		_release()
		_panel.global_transform = ht * Transform(Basis(), Vector3(0, -0.04, -1.12))
	_panel.visible = true

# the gun hand points at the window: a dot where it is, and the trigger clicks
func _point(o: Vector3, d: Vector3, delta: float):
	var t: Transform = _panel.global_transform
	var n: Vector3 = t.basis.z.normalized()
	var den := d.dot(n)
	var hit := false
	var px := Vector2()
	var p := Vector3()
	if abs(den) > 0.0001:
		var s: float = (t.origin - o).dot(n) / den
		if s > 0.0 and s < 6.0:
			p = o + d * s
			var l: Vector3 = t.affine_inverse().xform(p)
			var uv := Vector2(l.x / PANEL.x + 0.5, 0.5 - l.y / PANEL.y)
			if uv.x >= 0.0 and uv.x <= 1.0 and uv.y >= 0.0 and uv.y <= 1.0:
				hit = true
				px = uv * HUD_SIZE
	if not hit:
		_line(o, o + d * 2.0)
		_dot.visible = false
		_release()
		return
	_line(o, p)
	_dot.global_transform = Transform(Basis().scaled(Vector3.ONE * 0.018), p)
	_dot.visible = true
	if px.distance_to(_px) > 0.5:
		var mm := InputEventMouseMotion.new()
		mm.position = px
		mm.global_position = px
		mm.relative = px - _px if _px.x >= 0.0 else Vector2()
		mm.button_mask = BUTTON_MASK_LEFT if _down else 0
		hud_vp.input(mm)
		_px = px
	var trig := _pressed(gun_hand(), 15, 2)
	if trig != _down:
		_down = trig
		_click(px, trig)
	# (the gun hand's stick up / down scrolls a list)
	_scroll_t = max(0.0, _scroll_t - delta)
	var sy := _axis(gun_hand(), 1)
	if abs(sy) > 0.5 and _scroll_t <= 0.0:
		_scroll_t = 0.07
		_wheel(px, BUTTON_WHEEL_UP if sy > 0.0 else BUTTON_WHEEL_DOWN)

func _click(px: Vector2, pressed: bool):
	var ev := InputEventMouseButton.new()
	ev.button_index = BUTTON_LEFT
	ev.pressed = pressed
	ev.position = px
	ev.global_position = px
	ev.button_mask = BUTTON_MASK_LEFT if pressed else 0
	hud_vp.input(ev)

func _wheel(px: Vector2, b: int):
	for pr in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = b
		ev.pressed = pr
		ev.position = px
		ev.global_position = px
		ev.factor = 1.0
		hud_vp.input(ev)

func _release():
	if _down:
		_down = false
		_click(_px, false)

# --- the controllers -------------------------------------------------------------------

func _axis(h, i: int) -> float:
	if h == null or not h.has_method("get_joystick_axis"):
		return 0.0
	var v: float = h.get_joystick_axis(i)
	return 0.0 if abs(v) < DEAD else v

func _pressed(h, button: int, axis: int = -1) -> bool:
	if fake:
		# (fake VR on a desktop: the left mouse button is the trigger)
		return button == 15 and Input.is_mouse_button_pressed(BUTTON_LEFT)
	if h == null or not h.has_method("is_button_pressed"):
		return false
	if h.is_button_pressed(button):
		return true
	return axis >= 0 and h.get_joystick_axis(axis) > 0.6

# true once when it goes down
func _tap(id: String, now: bool) -> bool:
	var was: bool = _held.get(id, false)
	_held[id] = now
	return now and not was

# what the hands do this frame (before the game's step)
func read(delta: float):
	if not _on or fake or game.bot != null:
		return
	var gh := gun_hand()
	var oh := off_hand()
	var menu: bool = game.paused or game.shop_on or game.picking
	var g_trig := _pressed(gh, 15, 2)
	var o_trig := _pressed(oh, 15, 2)
	var g_grip := _pressed(gh, 2, 4)
	var o_grip := _pressed(oh, 2, 4)
	var g_b := _pressed(gh, 1)
	var o_b := _pressed(oh, 1)
	var t_gt := _tap("gt", g_trig)
	var t_gg := _tap("gg", g_grip)
	var t_og := _tap("og", o_grip)
	var t_gb := _tap("gb", g_b)
	var t_ob := _tap("ob", o_b)
	if t_ob:
		if game.shop_on:
			game.open_shop(false)
		elif not game.picking:
			game.set_paused(not game.paused)
		return
	if menu:
		game.in_fire = false
		game.in_move = Vector2()
		game.in_jump = false
		return
	# walking: the other hand's stick, the way your head faces
	var mv := Vector2(_axis(oh, 0), _axis(oh, 1))
	if mv.length() > 1.0:
		mv = mv.normalized()
	game.in_move = mv
	# turning in steps, and up to jump
	var sx := _axis(gh, 0)
	var sy := _axis(gh, 1)
	if _turn_armed and abs(sx) > 0.6:
		_turn_armed = false
		_turn -= TURN * sign(sx)
	elif abs(sx) < 0.3:
		_turn_armed = true
	game.in_jump = o_trig or sy > 0.6
	if game.hud.talking():
		game.in_fire = false
		if t_gt:
			game.hud.next_line()
		return
	# (the trigger is a click as on a screen: in the hall it opens what it points at: SdGame._fire)
	game.in_fire = g_trig and game.alive
	if t_gb:
		game.reload()
	if t_gg:
		game.next_gun(1)
	if t_og:
		game.next_gun(-1)

func buzz(strength: float, secs: float):
	if _on and not fake and vrp != null and vrp.has_method("_buzz"):
		vrp._buzz(strength, secs)
