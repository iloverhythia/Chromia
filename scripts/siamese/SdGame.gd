extends Control

# Siamese Dungeon: the game itself (see Siamese.gd for what it is).
#
# This holds the 3D picture (a viewport with a world of its own, so nothing of
# the menu is in it), the player and the pistol, the keys / mouse / touch, the
# save, and whichever place is being walked in (`scene`: SdHub or SdPlanet).
#
# Everything that happens goes through step(dt), with nothing depending on the
# clock or on drawing, so a test can run the game many times faster than it is
# played and without a window: `bot` (set by the test) is asked each step what
# to press. That is how the length of the worlds was measured.

const Siamese = preload("res://scripts/siamese/Siamese.gd")

const EYE := 1.62
const PR := 0.42
const SPEED := 7.2
const JUMP := 9.0
const MAG := 12
const RELOAD := 1.0
const SHOT_GAP := 0.19
const BASE_DMG := 14.0

var art
var hud
var vpc: ViewportContainer
var vp: Viewport
var cam: Camera
var env: Environment
var scene = null
var scene_kind := ""
var planet_i := -1
var data := {}
var time := 0.0
var headless := false
var bot = null
var from_nuke := false # (the bomb's white clears off it: no fade from black)

# the player
var ppos := Vector3(0, 0, 4)
var pvel := Vector3()
var push := Vector3()
var yaw := 0.0
var pitch := 0.0
var vy := 0.0
var grounded := true
var hp := 100.0
var max_hp := 100.0
var alive := true
var dead_t := 0.0
var hurt_flash := 0.0
var unhurt_t := 0.0 # seconds since the last hit (health comes back slowly after a few)
var slow_t := 0.0
var bob := 0.0

# the pistol
var ammo := MAG
var reload_t := 0.0
var cool := 0.0
var recoil := 0.0
var rapid_t := 0.0
var double_t := 0.0
var shield_t := 0.0
var shots_fired := 0
var shots_hit := 0
var hurt_by := {}

# what is pressed
var in_move := Vector2()
var in_fire := false
var in_jump := false
var look := Vector2()
var paused := false
var touch_mode := false
var _keys := {}
var _fingers := {} # index -> ["stick", origin] / ["look"] / ["fire"] / ["jump"]
var _closing := false
var _hidden := []
var _mouse_was := 0
var _music_bus := -1
var _music_was_mute := false
var _menu_scene: Node = null

var _gun: Spatial
var _flash: MeshInstance
var _flash_light: OmniLight
var _tracers := []
var _tracer_i := 0
var _puffs := []
var _puff_i := 0
var _players := []
var _player_i := 0
var _drone: AudioStreamPlayer
var _fade := 0.0 # 1 = black
var _fade_dir := 0.0
var _goto = null
var _save_t := 0.0

func _ready():
	anchor_right = 1.0
	anchor_bottom = 1.0
	mouse_filter = MOUSE_FILTER_STOP
	pause_mode = PAUSE_MODE_PROCESS
	focus_mode = FOCUS_ALL
	if art == null:
		art = load(Siamese.DIR + "SdArt.gd").new()
	art.make_all()
	_load()
	touch_mode = OS.has_touchscreen_ui_hint() or OS.get_name() == "Android" or OS.get_name() == "iOS"

	vpc = ViewportContainer.new()
	vpc.anchor_right = 1.0
	vpc.anchor_bottom = 1.0
	vpc.stretch = true
	vpc.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(vpc)
	vp = Viewport.new()
	vp.own_world = true
	vp.world = World.new()
	vp.size = Vector2(1280, 720)
	vp.shadow_atlas_size = 0
	vp.render_target_update_mode = Viewport.UPDATE_ALWAYS
	vp.msaa = Viewport.MSAA_DISABLED if touch_mode else Viewport.MSAA_2X
	vp.gui_disable_input = true
	vpc.add_child(vp)
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.ambient_light_energy = 1.0
	env.fog_enabled = true
	env.fog_depth_enabled = true
	env.fog_depth_curve = 1.0
	if not touch_mode and not headless and OS.get_current_video_driver() == OS.VIDEO_DRIVER_GLES3:
		# (what shines by itself spills a little light around it)
		env.glow_enabled = true
		env.glow_intensity = 0.7
		env.glow_strength = 1.05
		env.glow_bloom = 0.0
		env.glow_hdr_threshold = 1.0
		env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
		env.set("glow_levels/3", true)
		env.set("glow_levels/5", true)
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	cam = Camera.new()
	cam.fov = 78.0
	cam.near = 0.06
	cam.far = 420.0
	cam.current = true
	vp.add_child(cam)
	_make_gun()
	_make_fx()

	hud = load(Siamese.DIR + "SdHud.gd").new()
	hud.game = self
	add_child(hud)

	for i in 10:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_players.append(p)
	_drone = AudioStreamPlayer.new()
	_drone.bus = "Master"
	_drone.volume_db = -15.0
	add_child(_drone)
	if headless:
		# (the timing test: nothing is drawn)
		vp.render_target_update_mode = Viewport.UPDATE_DISABLED
		vpc.visible = false
		hud.visible = false
	else:
		_drone.stream = art.sound("drone")
		_drone.play()
		_take_over()
	enter_hub(true)
	if not from_nuke:
		_fade = 1.0
		_fade_dir = -1.4

# --- taking the screen from the menu, and giving it back -------------------------

func _take_over():
	var tree := get_tree()
	_menu_scene = tree.current_scene
	if _menu_scene != null and _menu_scene != self and not _menu_scene.is_a_parent_of(self):
		# (nothing of the menu is drawn while it is covered)
		for c in _menu_scene.get_children():
			if c is CanvasItem and c.visible:
				c.visible = false
				_hidden.append(c)
	_music_bus = AudioServer.get_bus_index("Music")
	if _music_bus >= 0:
		_music_was_mute = AudioServer.is_bus_mute(_music_bus)
		AudioServer.set_bus_mute(_music_bus, true)
	_mouse_was = Input.get_mouse_mode()
	_grab(true)
	grab_focus()

func _grab(on: bool):
	if headless or touch_mode:
		return
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE)

func leave():
	if _closing:
		return
	_closing = true
	save_now()
	for c in _hidden:
		if is_instance_valid(c):
			c.visible = true
	_hidden.clear()
	if _music_bus >= 0:
		AudioServer.set_bus_mute(_music_bus, _music_was_mute)
	if not headless:
		Input.set_mouse_mode(_mouse_was)
	var layer = get_parent()
	if layer is CanvasLayer:
		layer.queue_free()
	else:
		queue_free()

func _exit_tree():
	if not _closing:
		_closing = true
		for c in _hidden:
			if is_instance_valid(c):
				c.visible = true
		if _music_bus >= 0:
			AudioServer.set_bus_mute(_music_bus, _music_was_mute)

# --- the save ---------------------------------------------------------------------

func _load():
	data = {}
	var f := File.new()
	if not headless and f.file_exists(Siamese.SAVE) and f.open(Siamese.SAVE, File.READ) == OK:
		var v = parse_json(f.get_as_text())
		f.close()
		if v is Dictionary:
			data = v
	for k in ["keis", "open"]:
		var a = data.get(k)
		if not (a is Array) or a.size() != 5:
			data[k] = [false, false, false, false, false]
	var st = data.get("stage")
	if not (st is Array) or st.size() != 5:
		data["stage"] = [0, 0, 0, 0, 0]
	for i in 5:
		data.stage[i] = int(clamp(int(data.stage[i]), 0, Siamese.STAGES))
		data.keis[i] = bool(data.keis[i])
		data.open[i] = bool(data.open[i])
	data["played"] = float(data.get("played", 0.0))
	data["sens"] = clamp(float(data.get("sens", 1.0)), 0.2, 4.0)
	data["intro"] = bool(data.get("intro", false))
	data["done"] = bool(data.get("done", false))
	data["kills"] = int(data.get("kills", 0))
	data["deaths"] = int(data.get("deaths", 0))

func save_now():
	if headless:
		return
	var f := File.new()
	if f.open(Siamese.SAVE, File.WRITE) == OK:
		f.store_string(to_json(data))
		f.close()

func keis_owned() -> int:
	var n := 0
	for k in data.keis:
		if k:
			n += 1
	return n

# --- going places -----------------------------------------------------------------

func enter_hub(first: bool = false):
	_set_scene(load(Siamese.DIR + "SdHub.gd").new(), "hub", -1)
	ppos = Vector3(0, 0, 5)
	yaw = 0.0
	pitch = 0.0
	if first and scene.has_method("arrive"):
		scene.arrive()

func enter_planet(i: int):
	var s = load(Siamese.DIR + "SdPlanet.gd").new()
	s.index = i
	_set_scene(s, "planet", i)
	ppos = Vector3(0, 0, 0)
	yaw = 0.0
	pitch = 0.0

func _set_scene(s, kind: String, i: int):
	if scene != null:
		scene.leaving()
		vp.remove_child(scene)
		scene.queue_free()
	scene = s
	scene_kind = kind
	planet_i = i
	s.game = self
	s.art = art
	vp.add_child(s)
	pvel = Vector3()
	push = Vector3()
	vy = 0.0
	max_hp = 100.0 + 10.0 * keis_owned()
	hp = max_hp
	alive = true
	ammo = MAG
	reload_t = 0.0
	rapid_t = 0.0
	double_t = 0.0
	shield_t = 0.0
	slow_t = 0.0
	if _drone != null and not headless:
		_drone.pitch_scale = 1.0 if kind == "hub" else [1.19, 0.89, 1.0, 1.33, 0.75][i]

# with the screen going black in between
func go(kind: String, i: int = -1):
	if _goto != null:
		return
	if headless:
		if kind == "hub":
			enter_hub()
		else:
			enter_planet(i)
		return
	_goto = [kind, i]
	_fade_dir = 3.0
	sfx("portal")

# --- each frame -------------------------------------------------------------------

func _process(delta: float):
	if _closing or headless:
		return
	# (pulled into a map or another screen by the game: this is over)
	var cs := get_tree().current_scene
	if cs != _menu_scene or (get_node_or_null("/root/Rhythia") != null and bool(get_node("/root/Rhythia").get("in_map"))):
		leave()
		return
	if _fade_dir != 0.0:
		_fade = clamp(_fade + _fade_dir * delta, 0.0, 1.0)
		if _fade >= 1.0 and _goto != null:
			var g = _goto
			_goto = null
			if g[0] == "hub":
				enter_hub()
			elif g[0] == "leave":
				leave()
				return
			else:
				enter_planet(g[1])
			_fade_dir = -2.0
		elif _fade <= 0.0 or _fade >= 1.0:
			_fade_dir = 0.0
	if not paused:
		_read_keys()
		step(min(delta, 0.05))
	_show(delta)
	_save_t += delta
	if _save_t > 20.0:
		_save_t = 0.0
		save_now()

func step(dt: float):
	time += dt
	data.played += dt
	if bot != null:
		bot.think(self, dt)
	yaw -= look.x
	pitch = clamp(pitch - look.y, -1.45, 1.45)
	look = Vector2()
	hurt_flash = max(0.0, hurt_flash - dt * 1.8)
	slow_t = max(0.0, slow_t - dt)
	rapid_t = max(0.0, rapid_t - dt)
	double_t = max(0.0, double_t - dt)
	shield_t = max(0.0, shield_t - dt)
	recoil = max(0.0, recoil - dt * 7.0)
	if alive:
		_move(dt)
		_gun_step(dt)
		unhurt_t += dt
		if unhurt_t > 5.0 and hp < max_hp:
			hp = min(max_hp, hp + 4.0 * dt)
	else:
		dead_t += dt
		if dead_t > 2.6:
			alive = true
			hp = max_hp
			if scene != null and scene.has_method("restart"):
				scene.restart()
	if scene != null:
		scene.step(dt)

func forward() -> Vector3:
	return Vector3(-sin(yaw), 0, -cos(yaw))

func aim_dir() -> Vector3:
	return Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))

func eye() -> Vector3:
	return ppos + Vector3(0, EYE, 0)

func _move(dt: float):
	var f := forward()
	var r := Vector3(cos(yaw), 0, -sin(yaw))
	var want := f * in_move.y + r * in_move.x
	if want.length() > 1.0:
		want = want.normalized()
	want *= SPEED * (0.7 if slow_t > 0.0 else 1.0)
	var acc: float = lerp(70.0, 7.0, scene.slip) if grounded else 16.0
	pvel = pvel.move_toward(want, acc * dt)
	if grounded and in_jump:
		# (enough to clear what has to be jumped, however heavy the world)
		vy = max(JUMP, sqrt(2.0 * Siamese.G * scene.gravity * 1.5))
		grounded = false
		sfx("step", -8.0, 0.7)
	vy -= Siamese.G * scene.gravity * dt
	var np := ppos + (pvel + push) * dt
	np.y = ppos.y + vy * dt
	var fl: float = scene.floor_under(Vector3(np.x, ppos.y, np.z))
	if np.y <= fl:
		np.y = fl
		vy = 0.0
		grounded = true
	else:
		grounded = false
	ppos = scene.resolve(np, PR)
	push = push.move_toward(Vector3(), 26.0 * dt)
	if grounded and pvel.length() > 1.0:
		bob += dt * pvel.length() * 1.5

func damage() -> float:
	return BASE_DMG * (1.0 + 0.15 * keis_owned()) * (2.0 if double_t > 0.0 else 1.0)

func _gun_step(dt: float):
	cool = max(0.0, cool - dt)
	if reload_t > 0.0:
		reload_t -= dt
		if reload_t <= 0.0:
			ammo = MAG
	if hud != null and hud.talking():
		return
	if in_fire and cool <= 0.0 and reload_t <= 0.0:
		if ammo <= 0:
			reload()
		else:
			_fire()

func reload():
	if reload_t <= 0.0 and ammo < MAG:
		reload_t = RELOAD
		sfx("reload", -6.0)

func _fire():
	var o := eye()
	var d := aim_dir()
	# (in the hall a click on the locks or on the face is a click, not a shot)
	if scene.use_at(o, d):
		cool = 0.3
		return
	ammo -= 1
	cool = 0.1 if rapid_t > 0.0 else SHOT_GAP
	shots_fired += 1
	var res: Dictionary = scene.raycast(o, d, 220.0)
	if res.target != null:
		shots_hit += 1
		res.target.shot(damage(), res.point)
		if hud != null:
			hud.hitmark()
	recoil = 1.0
	if not headless:
		sfx("shot", -7.0, rand_range(0.94, 1.06))
		_tracer(res.point)
		puff(res.point, Color(1.0, 0.9, 0.5), 0.35, 0.15)
	if ammo <= 0:
		reload()

# why: what did it (kept in hurt_by, which the balance test reads)
func hurt(dmg: float, from: Vector3 = Vector3(), knock: float = 0.0, why: String = ""):
	if not alive or scene_kind != "planet":
		return
	if shield_t > 0.0:
		dmg *= 0.3
	hp -= dmg
	unhurt_t = 0.0
	hurt_by[why] = float(hurt_by.get(why, 0.0)) + dmg
	hurt_flash = min(1.0, hurt_flash + 0.35 + dmg * 0.02)
	if knock > 0.0:
		var k := ppos - from
		k.y = 0.0
		if k.length() > 0.01:
			push += k.normalized() * knock
	if hud != null:
		hud.hurt_from(from)
	sfx("hurt", -5.0)
	if hp <= 0.0:
		hp = 0.0
		alive = false
		dead_t = 0.0
		in_fire = false
		data.deaths += 1
		if hud != null:
			hud.banner("YOU DIED", scene.death_note() if scene != null and scene.has_method("death_note") else "", 2.4)

func heal(n: float):
	hp = min(max_hp, hp + n)

# --- what is seen and heard -------------------------------------------------------

func sfx(name: String, db: float = 0.0, pitch_: float = 1.0):
	if headless or _players.empty():
		return
	var p: AudioStreamPlayer = _players[_player_i]
	_player_i = (_player_i + 1) % _players.size()
	p.stream = art.sound(name)
	p.volume_db = db - 4.0
	p.pitch_scale = pitch_
	p.play()

func _make_gun():
	_gun = Spatial.new()
	cam.add_child(_gun)
	var dark = art.mat(Color("1d1f25"))
	var steel = art.mat(Color("9aa0ad"))
	var grip = art.mat(Color("3a2a1e"))
	# the slide, the frame under it, the grip, the trigger guard, the sights
	_gun.add_child(art.part("cube", steel, Vector3(0, 0.022, -0.05), Vector3(0.036, 0.042, 0.23)))
	_gun.add_child(art.part("cube", dark, Vector3(0, -0.008, -0.04), Vector3(0.032, 0.026, 0.2)))
	_gun.add_child(art.part("cube", dark, Vector3(0, 0.024, -0.17), Vector3(0.018, 0.018, 0.02)))
	_gun.add_child(art.part("cube", grip, Vector3(0, -0.075, 0.045), Vector3(0.034, 0.12, 0.052), Vector3(0.3, 0, 0)))
	_gun.add_child(art.part("cube", dark, Vector3(0, -0.04, -0.02), Vector3(0.012, 0.012, 0.07)))
	_gun.add_child(art.part("cube", dark, Vector3(0, 0.048, 0.05), Vector3(0.03, 0.012, 0.012)))
	_gun.add_child(art.part("cube", art.mat(Color("ffd23c"), 1.5), Vector3(0, 0.048, -0.155), Vector3(0.008, 0.012, 0.01)))
	_flash = art.part("quad", art.halo_mat(Color(1.0, 0.8, 0.35, 1.0)), Vector3(0, 0.026, -0.2), Vector3(0.3, 0.3, 0.3))
	_flash.add_child(art.part("quad", art.halo_mat(Color(1.0, 0.95, 0.8, 1.0)), Vector3(), Vector3.ONE * 0.45))
	_flash.visible = false
	_gun.add_child(_flash)
	_flash_light = OmniLight.new()
	_flash_light.light_color = Color(1.0, 0.8, 0.45)
	_flash_light.omni_range = 9.0
	_flash_light.light_energy = 0.0
	_flash_light.translation = Vector3(0, 0.05, -0.5)
	_gun.add_child(_flash_light)

func _make_fx():
	for i in 6:
		var m := SpatialMaterial.new()
		m.flags_unshaded = true
		m.flags_transparent = true
		m.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
		m.albedo_color = Color(1.0, 0.85, 0.45, 0.8)
		var t = art.part("cube", m)
		t.visible = false
		t.set_meta("t", 0.0)
		vp.add_child(t)
		_tracers.append(t)
	for i in 28:
		# (a soft round light that faces the eye)
		var m2: SpatialMaterial = art.halo_mat(Color(1, 1, 1, 1)).duplicate()
		var s = art.part("quad", m2)
		s.visible = false
		vp.add_child(s)
		_puffs.append([s, 0.0, 1.0, 1.0, m2]) # node, age, life, size, material

func _tracer(to: Vector3):
	var t: MeshInstance = _tracers[_tracer_i]
	_tracer_i = (_tracer_i + 1) % _tracers.size()
	var from: Vector3 = _gun.global_transform.origin + aim_dir() * 0.22
	var d := to - from
	var l := d.length()
	if l < 0.5:
		return
	t.visible = true
	t.set_meta("t", 0.06)
	t.look_at_from_position(from + d * 0.5, to, Vector3.UP if abs(d.normalized().y) < 0.98 else Vector3.RIGHT)
	t.scale = Vector3(0.018, 0.018, l)
	_flash.visible = true
	_flash_light.light_energy = 2.2

# a ball of light that swells and fades (a hit, a death, a blast)
func puff(pos: Vector3, col: Color, size: float, life: float):
	if headless:
		return
	var p = _puffs[_puff_i]
	_puff_i = (_puff_i + 1) % _puffs.size()
	p[0].translation = pos
	p[0].visible = true
	p[1] = 0.0
	p[2] = life
	p[3] = size
	p[4].albedo_color = col
	p[0].scale = Vector3.ONE * size * 0.6

func _show(delta: float):
	var e := eye()
	if not alive:
		e.y = max(0.35, e.y - dead_t * 1.6)
	e.y += sin(bob) * 0.035
	cam.translation = e
	cam.rotation = Vector3(pitch + recoil * 0.018, yaw, 0.2 * min(1.0, dead_t) if not alive else 0.0)
	var dip: float = sin(clamp(reload_t / RELOAD, 0.0, 1.0) * PI)
	_gun.translation = Vector3(0.15, -0.135 - dip * 0.2 + sin(bob) * 0.005, -0.36 + recoil * 0.05)
	_gun.rotation = Vector3(recoil * 0.25 - dip * 0.9, 0.05, 0)
	_gun.visible = alive
	if _flash.visible and recoil < 0.72:
		_flash.visible = false
	_flash_light.light_energy = max(0.0, _flash_light.light_energy - delta * 22.0)
	for t in _tracers:
		if t.visible:
			var left: float = t.get_meta("t") - delta
			t.set_meta("t", left)
			if left <= 0.0:
				t.visible = false
	for p in _puffs:
		if p[0].visible:
			p[1] += delta
			var k: float = p[1] / p[2]
			if k >= 1.0:
				p[0].visible = false
			else:
				p[0].scale = Vector3.ONE * p[3] * (0.6 + 1.4 * k)
				var c: Color = p[4].albedo_color
				c.a = 1.0 - k
				p[4].albedo_color = c
	hud.fade = _fade
	hud.update()

# --- keys, mouse, touch -----------------------------------------------------------

func _read_keys():
	if touch_mode or bot != null:
		return
	var m := Vector2()
	if _keys.get(KEY_W, false) or _keys.get(KEY_UP, false):
		m.y += 1.0
	if _keys.get(KEY_S, false) or _keys.get(KEY_DOWN, false):
		m.y -= 1.0
	if _keys.get(KEY_D, false) or _keys.get(KEY_RIGHT, false):
		m.x += 1.0
	if _keys.get(KEY_A, false) or _keys.get(KEY_LEFT, false):
		m.x -= 1.0
	in_move = m
	in_jump = _keys.get(KEY_SPACE, false)

func set_paused(on: bool):
	if paused == on or _closing:
		return
	paused = on
	in_fire = false
	_keys.clear()
	hud.show_pause(on)
	_grab(not on)

func use():
	if hud.talking():
		hud.next_line()
	elif scene != null and alive:
		scene.use_at(eye(), aim_dir())

func _input(ev):
	if _closing or headless or bot != null:
		return
	if ev is InputEventKey:
		get_tree().set_input_as_handled()
		if ev.echo:
			return
		var sc: int = ev.physical_scancode if ev.physical_scancode != 0 else ev.scancode
		_keys[sc] = ev.pressed
		if not ev.pressed:
			return
		if sc == KEY_ESCAPE:
			set_paused(not paused)
		elif paused:
			return
		elif sc == KEY_E or sc == KEY_ENTER or sc == KEY_KP_ENTER or sc == KEY_F:
			use()
		elif sc == KEY_R:
			reload()
		elif sc == KEY_SPACE and hud.talking():
			hud.next_line()
		return
	if paused:
		return
	if touch_mode:
		_touch(ev)
		return
	if ev is InputEventMouseMotion:
		if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
			look += ev.relative * 0.0022 * data.sens
	elif ev is InputEventMouseButton and ev.button_index == BUTTON_LEFT:
		if ev.pressed:
			if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
				_grab(true)
			if hud.talking():
				hud.next_line()
				return
		in_fire = ev.pressed

func _touch(ev):
	if ev is InputEventScreenTouch:
		if ev.pressed:
			var role: String = hud.touch_role(ev.position)
			if role == "pause":
				set_paused(true)
				return
			if hud.talking():
				hud.next_line()
				return
			_fingers[ev.index] = [role, ev.position]
			if role == "fire":
				in_fire = true
			elif role == "jump":
				in_jump = true
			elif role == "use":
				use()
			elif role == "reload":
				reload()
		elif _fingers.has(ev.index):
			var f = _fingers[ev.index]
			_fingers.erase(ev.index)
			if f[0] == "stick":
				in_move = Vector2()
				hud.stick = Vector2()
			elif f[0] == "fire":
				in_fire = false
			elif f[0] == "jump":
				in_jump = false
	elif ev is InputEventScreenDrag and _fingers.has(ev.index):
		var f2 = _fingers[ev.index]
		if f2[0] == "stick":
			var v: Vector2 = (ev.position - f2[1]) / (hud.k * 70.0)
			if v.length() > 1.0:
				v = v.normalized()
			hud.stick = v
			hud.stick_at = f2[1]
			in_move = Vector2(v.x, -v.y)
		elif f2[0] == "look" or f2[0] == "fire":
			look += ev.relative * 0.0052 * data.sens / max(hud.k, 0.5)

func _notification(what):
	if what == MainLoop.NOTIFICATION_WM_FOCUS_OUT and not headless and not _closing and is_inside_tree() and hud != null:
		set_paused(true)
