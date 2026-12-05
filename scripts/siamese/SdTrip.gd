extends "res://scripts/siamese/SdScene.gd"

# Siamese Dungeon: the rocket's trip from one base to the other. You stand at
# its window: the stars streak past, the Milky Way shrinks to a smudge behind
# you, and (going out) the second base's red star grows ahead. About nine
# seconds, then the hall of the base it goes to (SdGame.landed). A click after
# the first couple of seconds lands at once.

const SECS := 9.0
const STARS := 320

var to := 2 # the base it lands at
var _t := 0.0
var _stars: MultiMesh
var _star_pos := []
var _galaxy: MeshInstance
var _goal: MeshInstance
var _said := 0
var _done := false
var _rng := RandomNumberGenerator.new()

func _ready():
	bound_r = 2.4
	gravity = 1.0
	_rng.seed = 4242
	var e: Environment = game.env
	e.background_mode = Environment.BG_COLOR
	e.background_sky = null
	e.background_color = Color("020208")
	e.ambient_light_color = Color("5a5a7a")
	e.ambient_light_energy = 1.0
	e.fog_color = Color("020208")
	e.fog_depth_begin = 200.0
	e.fog_depth_end = 400.0
	# the deck: a round floor, a low rail, a frame around the window
	var metal = art.mat(Color("3a3d46"))
	var trim = art.mat(Color("c82a1e"))
	add_child(art.part("cyl", metal, Vector3(0, -0.15, 0), Vector3(5.6, 0.3, 5.6)))
	add_child(art.part("cyl", art.mat(Color("ffd23c"), 0.8), Vector3(0, 0.01, 0), Vector3(5.0, 0.02, 5.0)))
	for k in 16:
		var a: float = k * TAU / 16.0
		add_child(art.part("cyl", metal, Vector3(cos(a) * 2.75, 0.55, sin(a) * 2.75), Vector3(0.08, 1.1, 0.08)))
	add_child(art.part("cyl", trim, Vector3(0, 1.1, 0), Vector3(5.6, 0.06, 5.6)))
	add_child(art.part("cyl", art.mat(Color("020208")), Vector3(0, 1.1, 0), Vector3(5.45, 0.08, 5.45)))
	var l := OmniLight.new()
	l.translation = Vector3(0, 3.0, 0)
	l.light_color = Color("cfe0ff")
	l.light_energy = 0.8
	l.omni_range = 8.0
	add_child(l)
	# the stars: long thin boxes, coming at you
	_stars = MultiMesh.new()
	_stars.transform_format = MultiMesh.TRANSFORM_3D
	_stars.mesh = art.mesh("cube")
	_stars.instance_count = STARS
	for i in STARS:
		var p := Vector3(_rng.randf_range(-60, 60), _rng.randf_range(-40, 50), _rng.randf_range(-300, 20))
		if abs(p.x) < 6.0 and abs(p.y) < 6.0:
			p.x += 12.0 * sign(p.x + 0.01)
		_star_pos.append(p)
	var mmi := MultiMeshInstance.new()
	mmi.multimesh = _stars
	mmi.material_override = art.mat(Color(0.85, 0.9, 1.0), 0.0, true)
	add_child(mmi)
	# the Milky Way: in front at first, huge, then smaller and smaller
	_galaxy = MeshInstance.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	_galaxy.mesh = q
	_galaxy.material_override = _glow_mat(_make_galaxy(Color("fff2d8"), Color("8a6aff")))
	add_child(_galaxy)
	# where it goes: the second base's red star (or the Milky Way, coming home)
	_goal = MeshInstance.new()
	_goal.mesh = q
	_goal.material_override = _glow_mat(_make_galaxy(Color("ffd0c0"), Color("ff2a3a")) if to == 2 else _make_galaxy(Color("fff2d8"), Color("8a6aff")))
	_goal.visible = false
	add_child(_goal)
	game.sfx("roar", -6.0, 0.5)
	_place(0.0)

func _glow_mat(tex: Texture) -> SpatialMaterial:
	var m := SpatialMaterial.new()
	m.albedo_texture = tex
	m.flags_unshaded = true
	m.flags_transparent = true
	m.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
	m.params_billboard_mode = SpatialMaterial.BILLBOARD_ENABLED
	m.params_billboard_keep_scale = true
	m.params_cull_mode = SpatialMaterial.CULL_DISABLED
	return m

# a galaxy: a bright core and two arms wound around it
func _make_galaxy(core: Color, arm: Color) -> ImageTexture:
	var n := 128 if game.touch_mode or game.vr != null else 192
	var img := Image.new()
	img.create(n, n, false, Image.FORMAT_RGBA8)
	img.lock()
	var c := (n - 1) * 0.5
	for y in n:
		for x in n:
			var dx: float = (x - c) / c
			var dy: float = (y - c) / c * 1.6 # (seen a little from the side)
			var r: float = sqrt(dx * dx + dy * dy)
			if r > 1.0:
				continue
			var a: float = atan2(dy, dx)
			var spiral: float = 0.5 + 0.5 * cos(2.0 * (a - log(max(r, 0.02)) * 2.6))
			var arms: float = pow(spiral, 3.0) * exp(-r * 2.6) * 1.3
			var mid: float = exp(-r * r * 40.0) * 1.4
			var dust: float = 0.06 * (1.0 - r)
			var col: Color = arm * (arms + dust) + core * mid
			img.set_pixel(x, y, Color(min(col.r, 1.0), min(col.g, 1.0), min(col.b, 1.0), 1.0))
	img.unlock()
	img.generate_mipmaps()
	var t := ImageTexture.new()
	t.create_from_image(img, Texture.FLAG_FILTER | Texture.FLAG_MIPMAPS)
	return t

func _place(dt: float):
	var k: float = clamp(_t / SECS, 0.0, 1.0)
	# faster and faster, then slowing as it arrives
	var speed: float = 40.0 + 520.0 * sin(k * PI)
	for i in STARS:
		var p: Vector3 = _star_pos[i]
		p.z += speed * dt
		if p.z > 30.0:
			p.z -= 330.0
		_star_pos[i] = p
		var len_: float = 0.3 + speed * 0.03
		_stars.set_instance_transform(i, Transform(Basis().scaled(Vector3(0.12, 0.12, len_)), p))
	# the Milky Way: from filling the window to a small smudge behind the stars
	var g: float = lerp(160.0, 6.0, smoothstep(0.0, 0.65, k))
	_galaxy.translation = Vector3(-10.0 * k, 6.0 + 8.0 * k, -150.0)
	_galaxy.scale = Vector3.ONE * g
	var fade: float = 1.0 - smoothstep(0.55, 0.8, k)
	_galaxy.visible = fade > 0.01
	(_galaxy.material_override as SpatialMaterial).albedo_color = Color(fade, fade, fade)
	# ...and where it is going, growing ahead
	var gk: float = smoothstep(0.6, 1.0, k)
	_goal.visible = gk > 0.0
	_goal.translation = Vector3(8.0 * (1.0 - gk), 4.0, -150.0)
	_goal.scale = Vector3.ONE * lerp(4.0, 120.0, gk * gk)
	(_goal.material_override as SpatialMaterial).albedo_color = Color(gk, gk, gk)
	if game.cam != null and game.vr == null and not game.headless:
		# (a little shake: it is a rocket)
		game.cam.h_offset = rand_range(-1.0, 1.0) * 0.012 * sin(k * PI)
		game.cam.v_offset = rand_range(-1.0, 1.0) * 0.012 * sin(k * PI)

func step(dt: float):
	_t += dt
	_place(dt)
	if _said == 0 and _t > 0.8:
		_said = 1
		game.hud.banner("LEAVING THE MILKY WAY" if to == 2 else "LEAVING THE SECOND BASE", "hold on", 3.0)
	elif _said == 1 and _t > SECS * 0.62:
		_said = 2
		game.hud.banner("THE SECOND BASE" if to == 2 else "THE MILKY WAY", "landing" if to == 2 else "home, more or less", 3.0)
		game.sfx("whistle", -6.0, 0.8)
	if _t >= SECS:
		_land()

func _land():
	if _done:
		return
	_done = true
	if game.cam != null:
		game.cam.h_offset = 0.0
		game.cam.v_offset = 0.0
	game.landed(to)

func use_at(_o: Vector3, _d: Vector3) -> bool:
	if _t > 2.0:
		_land()
	return true

func prompt() -> String:
	return "click: skip" if _t > 2.0 else ""

func hud_info() -> Dictionary:
	return {"title": "THE ROCKET", "line": "to the second base" if to == 2 else "to the first base", "boss": null}

func leaving():
	if game.cam != null:
		game.cam.h_offset = 0.0
		game.cam.v_offset = 0.0
	game.env.background_color = Color("050408")
