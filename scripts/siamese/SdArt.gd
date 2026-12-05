extends Reference

# Siamese Dungeon: what is looked at and heard.
#
# Apart from the pictures (the face, the kei, the enemy and four bosses:
# assets/images/siamese) everything is made here
# when the dungeon opens: the five coloured keis (the kei's picture with its
# gold turned to another colour), the wings, the ground of each world, the
# materials and simple shapes everything is built of, and every sound (short
# waves worked out with sines and noise).

const FACE := "res://assets/images/siamese/face.png"
const KEI := "res://assets/images/siamese/kei.png"
const ENEMY := "res://assets/images/siamese/enemy.png"
const BOSS := "res://assets/images/siamese/boss%d.png"
const SR := 16000

var face: Texture
var kei: Texture
var keis := [] # the five coloured ones
var wing: ImageTexture
var enemy: Texture
var coin: Texture # a Jarvis coin
var dj: Texture # DJ's face (the staff's gun: Siamese.ADMIN_GUNS)
var brecken: Texture # the keeper of Breckens Upgrades (the hall's second stall)
var brecken_flat: Texture # (the same picture for the windows: one that is used in the world comes out dark on the flat screen)
var bosses := [] # the pictures of the first four worlds' bosses (the fifth is the face)
var bosses2 := [] # the second base's five bosses (boss5..9: Saturn, Neptune, Pluto, Ceres, Orcus)
var face_evil: ImageTexture # Siamese in the second base: red, and mad
var wing_evil: ImageTexture
var soft: ImageTexture # a round soft spot: shadows under things, glows around them
var _mats := {}
var _meshes := {}
var _sounds := {}
var _fonts := {}
var _grounds := {}
var _todo := [] # what make_some() still has to make

func _init():
	face = _load_tex(FACE, Color("c9a089"))
	kei = _load_tex(KEI, Color("f6cb76"))
	enemy = _load_tex(ENEMY, Color("f6cb76"))
	coin = _load_tex("res://assets/images/siamese/coin.png", Color("ffc53a"))
	dj = _load_tex("res://assets/images/siamese/dj.png", Color("ff3ad0"))
	brecken = _load_tex("res://assets/images/siamese/brecken.png", Color("8a8f9a"))
	var bi: Image = brecken.get_data()
	if bi != null:
		var bt := ImageTexture.new()
		bt.create_from_image(bi, Texture.FLAG_FILTER)
		brecken_flat = bt
	else:
		brecken_flat = brecken
	for i in 4:
		bosses.append(_load_tex(BOSS % (i + 1), Color("c9a089")))
	for i in 5:
		bosses2.append(_load_tex(BOSS % (i + 5), Color("c9a089")))
	soft = _make_soft()
	_todo = ["kei0", "kei1", "kei2", "kei3", "kei4", "wing", "kei6", "kei7", "kei8", "kei9", "kei10", "evil"]
	for s in ["shot", "hit", "kill", "hurt", "pickup", "boom", "whistle", "portal", "zap", "reload", "unlock", "roar", "blip", "spit", "drone", "siren", "step", "warn"]:
		_todo.append("snd:" + s)

static func _load_tex(path: String, fallback: Color) -> Texture:
	if ResourceLoader.exists(path):
		var t = load(path)
		if t is Texture:
			return t
	# (never expected: a plain disc in its place)
	var img := Image.new()
	img.create(64, 64, false, Image.FORMAT_RGBA8)
	img.lock()
	for y in 64:
		for x in 64:
			if Vector2(x - 31.5, y - 31.5).length() < 30.0:
				img.set_pixel(x, y, fallback)
	img.unlock()
	var it := ImageTexture.new()
	it.create_from_image(img)
	return it

# Makes one of the things that take a moment (a picture or a sound) and says
# whether there is more to make. Called once a frame while the bomb falls.
func make_some() -> bool:
	if _todo.empty():
		return false
	var what: String = _todo.pop_front()
	if what.begins_with("kei"):
		var i := int(what.substr(3))
		var W: Dictionary = load("res://scripts/siamese/Siamese.gd").world(i)
		while keis.size() <= i:
			keis.append(null)
		keis[i] = _tint_kei(W.kei, W.kei_sat)
	elif what == "wing":
		wing = _make_wing()
	elif what == "evil":
		face_evil = _times(face, Color(1.0, 0.42, 0.36))
		wing_evil = _times(wing, Color(0.28, 0.05, 0.06))
	elif what.begins_with("snd:"):
		sound(what.substr(4))
	return not _todo.empty()

func make_all():
	while make_some():
		pass

func _tint_kei(col: Color, sat: float) -> ImageTexture:
	var src: Image = kei.get_data()
	if src.is_compressed():
		src.decompress()
	src.convert(Image.FORMAT_RGBA8)
	var w := src.get_width()
	var h := src.get_height()
	var out := Image.new()
	out.create(w, h, false, Image.FORMAT_RGBA8)
	src.lock()
	out.lock()
	for y in h:
		for x in w:
			var c: Color = src.get_pixel(x, y)
			if c.a < 0.02:
				continue
			out.set_pixel(x, y, Color.from_hsv(col.h, clamp(c.s * sat * (0.6 + col.s * 0.6), 0.0, 1.0), min(1.0, c.v * (0.75 + col.v * 0.3)), c.a))
	src.unlock()
	out.unlock()
	out.generate_mipmaps()
	var t := ImageTexture.new()
	t.create_from_image(out, Texture.FLAG_FILTER | Texture.FLAG_MIPMAPS)
	return t

# a picture with every pixel times a colour
func _times(tex: Texture, col: Color) -> ImageTexture:
	var src: Image = tex.get_data()
	if src == null:
		return null
	if src.is_compressed():
		src.decompress()
	src.convert(Image.FORMAT_RGBA8)
	src.lock()
	for y in src.get_height():
		for x in src.get_width():
			var c: Color = src.get_pixel(x, y)
			src.set_pixel(x, y, Color(c.r * col.r, c.g * col.g, c.b * col.b, c.a))
	src.unlock()
	src.generate_mipmaps()
	var t := ImageTexture.new()
	t.create_from_image(src, Texture.FLAG_FILTER | Texture.FLAG_MIPMAPS)
	return t

# a wing: feathers fanned out from the lower left corner
func _make_wing() -> ImageTexture:
	var n := 96
	var img := Image.new()
	img.create(n, n, false, Image.FORMAT_RGBA8)
	img.lock()
	var root := Vector2(0.04, 0.7)
	var fe := []
	for i in 8:
		var k := float(i) / 7.0
		var a: float = lerp(-1.25, 0.42, k)
		var len_: float = lerp(0.62, 0.95, sin(k * PI) * 0.75 + 0.25) * (0.86 if i < 7 else 0.7)
		var d := Vector2(cos(a), sin(a))
		fe.append([root + d * len_ * 0.5, d, len_ * 0.5, 0.085 + 0.02 * sin(k * PI)])
	for y in n:
		for x in n:
			var p := Vector2((x + 0.5) / n, (y + 0.5) / n)
			var best := 9.0
			var bi := 0
			for i in fe.size():
				var f = fe[i]
				var q: Vector2 = p - f[0]
				var u: float = q.dot(f[1]) / f[2]
				var v: float = q.dot(Vector2(-f[1].y, f[1].x)) / f[3]
				var e := u * u + v * v
				if e < best:
					best = e
					bi = i
			if best < 1.0:
				var sh: float = 0.74 + 0.26 * (1.0 - best) - 0.02 * bi
				if best > 0.8:
					sh *= 0.8
				img.set_pixel(x, y, Color(sh, sh, min(1.0, sh * 1.06), 1.0))
	img.unlock()
	img.generate_mipmaps()
	var t := ImageTexture.new()
	t.create_from_image(img, Texture.FLAG_FILTER | Texture.FLAG_MIPMAPS)
	return t

func _make_soft() -> ImageTexture:
	var n := 64
	var img := Image.new()
	img.create(n, n, false, Image.FORMAT_RGBA8)
	img.lock()
	for y in n:
		for x in n:
			var d: float = Vector2(x - 31.5, y - 31.5).length() / 31.5
			var a: float = clamp(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a * (3.0 - 2.0 * a)))
	img.unlock()
	var t := ImageTexture.new()
	t.create_from_image(img, Texture.FLAG_FILTER)
	return t

# a picture that always faces whoever looks at it (enemies, bosses); `hot` is the white of being hit
func sprite_mat(tex: Texture, tint: Color = Color(1, 1, 1), hot: bool = false) -> SpatialMaterial:
	var key := "spr|%d|%s|%s" % [tex.get_instance_id(), tint.to_html(false), hot]
	if _mats.has(key):
		return _mats[key]
	var m := SpatialMaterial.new()
	m.albedo_texture = tex
	m.albedo_color = tint
	m.flags_unshaded = true
	m.params_cull_mode = SpatialMaterial.CULL_DISABLED
	m.params_use_alpha_scissor = true
	m.params_alpha_scissor_threshold = 0.5
	m.params_billboard_mode = SpatialMaterial.BILLBOARD_FIXED_Y
	m.params_billboard_keep_scale = true
	if hot:
		m.flags_unshaded = false
		m.albedo_color = Color(0, 0, 0)
		m.emission_enabled = true
		m.emission = Color(1, 1, 1)
		m.emission_energy = 0.92
		m.emission_operator = SpatialMaterial.EMISSION_OP_ADD
		m.emission_texture = null
	_mats[key] = m
	return m

# a soft spot lying on the ground: dark (a shadow) or added light (a glow)
func spot_mat(col: Color, add: bool = false) -> SpatialMaterial:
	var key := "spot|%s|%s" % [col.to_html(true), add]
	if _mats.has(key):
		return _mats[key]
	var m := SpatialMaterial.new()
	m.albedo_texture = soft
	m.albedo_color = col
	m.flags_unshaded = true
	m.flags_transparent = true
	m.params_cull_mode = SpatialMaterial.CULL_DISABLED
	if add:
		m.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
	_mats[key] = m
	return m

# a glow that faces the eye (around shots, lights, pickups)
func halo_mat(col: Color) -> SpatialMaterial:
	var key := "halo|%s" % col.to_html(true)
	if _mats.has(key):
		return _mats[key]
	var m := SpatialMaterial.new()
	m.albedo_texture = soft
	m.albedo_color = col
	m.flags_unshaded = true
	m.flags_transparent = true
	m.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
	m.params_billboard_mode = SpatialMaterial.BILLBOARD_ENABLED
	m.params_billboard_keep_scale = true
	m.flags_no_depth_test = false
	_mats[key] = m
	return m

# the flat spot under something (a quad laid down)
func spot(col: Color, size: float, add: bool = false, y: float = 0.03) -> MeshInstance:
	return part("quad", spot_mat(col, add), Vector3(0, y, 0), Vector3(size, size, 1.0), Vector3(-PI * 0.5, 0, 0))

# rock: the world's rock colour with the same kind of noise on it, laid on from all sides
func rock_mat(key: String, col: Color, seed_: int) -> SpatialMaterial:
	if _mats.has("rock|" + key):
		return _mats["rock|" + key]
	var g: Array = ground("rock_" + key, [col, col.lightened(0.22), col.darkened(0.45)], Color(0, 0, 0, 0), seed_)
	var m := SpatialMaterial.new()
	m.albedo_texture = g[0]
	m.uv1_triplanar = true
	m.flags_world_triplanar = true
	m.uv1_scale = Vector3.ONE * 0.16
	m.uv1_triplanar_sharpness = 4.0
	m.roughness = 0.92
	_mats["rock|" + key] = m
	return m

# small lit specks in the air (snow, embers, dust, rain): for CPUParticles
func speck_mat(col: Color, add: bool) -> SpatialMaterial:
	var key := "speck|%s|%s" % [col.to_html(true), add]
	if _mats.has(key):
		return _mats[key]
	var m := SpatialMaterial.new()
	m.albedo_texture = soft
	m.albedo_color = col
	m.flags_unshaded = true
	m.flags_transparent = true
	m.params_billboard_mode = SpatialMaterial.BILLBOARD_PARTICLES
	m.params_billboard_keep_scale = true
	if add:
		m.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
	_mats[key] = m
	return m

# The ground of a world: three colours mixed by noise that repeats without a
# seam, and glowing cracks where the world has them. Returns [albedo, emission or null].
func ground(key: String, cols: Array, crack: Color, seed_: int) -> Array:
	if _grounds.has(key):
		return _grounds[key]
	var n := 192
	var no := OpenSimplexNoise.new()
	no.seed = seed_
	no.octaves = 3
	no.period = 1.1
	no.persistence = 0.55
	var img := Image.new()
	img.create(n, n, false, Image.FORMAT_RGB8)
	var em: Image = null
	if crack.a > 0.0:
		em = Image.new()
		em.create(n, n, false, Image.FORMAT_RGB8)
		em.lock()
	img.lock()
	for y in n:
		var av: float = TAU * y / n
		var cz := cos(av)
		var sz := sin(av)
		for x in n:
			var au: float = TAU * x / n
			var v: float = no.get_noise_4d(cos(au), sin(au), cz, sz)
			var c: Color = cols[0].linear_interpolate(cols[1], clamp(v * 1.6 + 0.5, 0.0, 1.0))
			var v2: float = no.get_noise_4d(cos(au) * 2.3 + 7.0, sin(au) * 2.3, cz * 2.3, sz * 2.3 + 3.0)
			c = c.linear_interpolate(cols[2], clamp(abs(v2) * 2.2, 0.0, 1.0) * 0.6)
			# (fine grain, so it is not smooth close up)
			var v3: float = no.get_noise_4d(cos(au) * 9.0 + 3.0, sin(au) * 9.0, cz * 9.0 + 5.0, sz * 9.0)
			c = c.lightened(clamp(v3 * 0.35, 0.0, 0.2)).darkened(clamp(-v3 * 0.45, 0.0, 0.25))
			if em != null:
				var line: float = clamp(1.0 - abs(v2) * 16.0, 0.0, 1.0)
				em.set_pixel(x, y, Color(crack.r * line, crack.g * line, crack.b * line))
				c = c.linear_interpolate(Color(0, 0, 0), line * 0.5)
			img.set_pixel(x, y, c)
	img.unlock()
	img.generate_mipmaps()
	var t := ImageTexture.new()
	t.create_from_image(img, Texture.FLAG_FILTER | Texture.FLAG_MIPMAPS | Texture.FLAG_REPEAT)
	var te: ImageTexture = null
	if em != null:
		em.unlock()
		em.generate_mipmaps()
		te = ImageTexture.new()
		te.create_from_image(em, Texture.FLAG_FILTER | Texture.FLAG_MIPMAPS | Texture.FLAG_REPEAT)
	_grounds[key] = [t, te]
	return _grounds[key]

# --- materials and shapes -------------------------------------------------------------

# a plain colour (glow: how much of it shines by itself; solid 0..1 = see-through)
func mat(col: Color, glow: float = 0.0, unshaded: bool = false) -> SpatialMaterial:
	var key := "%s|%.2f|%s" % [col.to_html(true), glow, unshaded]
	if _mats.has(key):
		return _mats[key]
	var m := SpatialMaterial.new()
	m.albedo_color = col
	m.roughness = 0.85
	m.metallic = 0.0
	m.flags_unshaded = unshaded
	if col.a < 0.999:
		m.flags_transparent = true
	if glow > 0.0 and not unshaded:
		m.emission_enabled = true
		m.emission = Color(col.r, col.g, col.b)
		m.emission_energy = glow
	_mats[key] = m
	return m

# a picture standing in the world (the face, a kei, a wing), seen from both sides
func pic_mat(tex: Texture, glow: bool = true) -> SpatialMaterial:
	var m := SpatialMaterial.new()
	m.albedo_texture = tex
	m.flags_unshaded = glow
	m.params_cull_mode = SpatialMaterial.CULL_DISABLED
	m.params_use_alpha_scissor = true
	m.params_alpha_scissor_threshold = 0.5
	return m

func mesh(kind: String) -> Mesh:
	if _meshes.has(kind):
		return _meshes[kind]
	var m: Mesh
	match kind:
		"sphere":
			var s := SphereMesh.new()
			s.radius = 0.5
			s.height = 1.0
			s.radial_segments = 14
			s.rings = 7
			m = s
		"ball": # (a rounder one, for big things)
			var s2 := SphereMesh.new()
			s2.radius = 0.5
			s2.height = 1.0
			s2.radial_segments = 28
			s2.rings = 14
			m = s2
		"cube":
			m = CubeMesh.new()
			m.size = Vector3.ONE
		"cyl":
			var c := CylinderMesh.new()
			c.top_radius = 0.5
			c.bottom_radius = 0.5
			c.height = 1.0
			c.radial_segments = 14
			c.rings = 1
			m = c
		"cone":
			var c2 := CylinderMesh.new()
			c2.top_radius = 0.0
			c2.bottom_radius = 0.5
			c2.height = 1.0
			c2.radial_segments = 10
			c2.rings = 1
			m = c2
		"disc":
			var c3 := CylinderMesh.new()
			c3.top_radius = 0.5
			c3.bottom_radius = 0.5
			c3.height = 0.02
			c3.radial_segments = 28
			c3.rings = 1
			m = c3
		"capsule":
			var k := CapsuleMesh.new()
			k.radius = 0.5
			k.mid_height = 1.0
			k.radial_segments = 12
			k.rings = 4
			m = k
		"prism":
			var p := PrismMesh.new()
			p.size = Vector3.ONE
			m = p
		"quad":
			var q := QuadMesh.new()
			q.size = Vector2.ONE
			m = q
		_:
			m = CubeMesh.new()
	_meshes[kind] = m
	return m

func part(kind: String, material: Material, pos: Vector3 = Vector3(), scale: Vector3 = Vector3.ONE, rot: Vector3 = Vector3()) -> MeshInstance:
	var mi := MeshInstance.new()
	mi.mesh = mesh(kind)
	mi.material_override = material
	mi.translation = pos
	mi.scale = scale
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	return mi

# the swirl inside a portal
func portal_mat(a: Color, b: Color) -> ShaderMaterial:
	var key := "portal_shader"
	if not _mats.has(key):
		var sh := Shader.new()
		sh.code = """shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec4 col : hint_color;
uniform vec4 col2 : hint_color;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	float s = sin(a * 3.0 + r * 9.0 - TIME * 3.0) * 0.5 + 0.5;
	float s2 = sin(a * 5.0 - r * 14.0 + TIME * 2.0) * 0.5 + 0.5;
	vec3 c = mix(col.rgb, col2.rgb, s) + s2 * 0.3 * (1.0 - r);
	c *= 0.5 + 0.7 * (1.0 - r);
	ALBEDO = c;
	ALPHA = smoothstep(1.0, 0.9, r);
}"""
		_mats[key] = sh
	var m := ShaderMaterial.new()
	m.shader = _mats[key]
	m.set_shader_param("col", a)
	m.set_shader_param("col2", b)
	return m

func font(size: int, heavy: bool = false) -> DynamicFont:
	var key := "%d|%s" % [size, heavy]
	if _fonts.has(key):
		return _fonts[key]
	var f := DynamicFont.new()
	var path := "res://assets/font/BlackOpsOne/BlackOpsOne-Regular.ttf" if heavy else "res://assets/font/Lato/Lato-Bold.ttf"
	if ResourceLoader.exists(path):
		f.font_data = load(path)
	f.size = size
	f.use_filter = true
	_fonts[key] = f
	return f

# --- sounds ---------------------------------------------------------------------------

const LENGTHS := {"shot": 0.16, "hit": 0.05, "kill": 0.22, "hurt": 0.22, "pickup": 0.2, "boom": 1.8, "whistle": 1.0, "portal": 0.7,
	"zap": 0.35, "reload": 0.3, "unlock": 0.5, "roar": 1.3, "blip": 0.045, "spit": 0.15, "drone": 3.0, "siren": 1.0, "step": 0.07, "warn": 0.3}

func sound(name: String) -> AudioStreamSample:
	if _sounds.has(name):
		return _sounds[name]
	var dur: float = LENGTHS.get(name, 0.2)
	var rate := 11025 if name == "drone" else SR
	var n := int(dur * rate)
	var sp := StreamPeerBuffer.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name)
	var lp := 0.0
	var ph := 0.0
	var kind := ["shot", "hit", "kill", "hurt", "pickup", "boom", "whistle", "portal", "zap", "reload", "unlock", "roar", "blip", "spit", "drone", "siren", "step", "warn"].find(name)
	for i in n:
		var t := float(i) / rate
		var u := t / dur
		var s := 0.0
		match kind:
			0: # shot
				lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.6
				ph += TAU * (190.0 - 130.0 * u) / rate
				s = lp * exp(-t * 34.0) * 0.9 + sin(ph) * exp(-t * 20.0) * 0.75
			1: # hit
				s = (rng.randf_range(-1.0, 1.0) * 0.4 + sin(TAU * 1900.0 * t)) * exp(-t * 90.0) * 0.6
			2: # kill
				ph += TAU * (620.0 - 480.0 * u) / rate
				s = sign(sin(ph)) * exp(-t * 9.0) * 0.32 + rng.randf_range(-1.0, 1.0) * exp(-t * 30.0) * 0.3
			3: # hurt
				lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.2
				ph += TAU * (120.0 - 60.0 * u) / rate
				s = (sin(ph) * 0.8 + lp * 0.8) * exp(-t * 11.0)
			4: # pickup
				ph += TAU * (660.0 if u < 0.45 else 990.0) / rate
				s = sin(ph) * (1.0 - u) * 0.5
			5: # boom
				lp += (rng.randf_range(-1.0, 1.0) - lp) * (0.25 * exp(-t * 1.6) + 0.02)
				ph += TAU * (62.0 - 30.0 * u) / rate
				s = (lp * 2.6 + sin(ph) * 0.8) * exp(-t * 2.1) * min(1.0, t * 200.0)
			6: # whistle (a bomb coming down)
				ph += TAU * (2300.0 - 1700.0 * u * u) / rate
				s = sin(ph) * (0.15 + 0.35 * u) * min(1.0, (1.0 - u) * 30.0)
			7: # portal
				ph += TAU * (140.0 + 900.0 * u * u) / rate
				lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.1
				s = (sin(ph) * 0.4 + sin(ph * 1.5) * 0.25 + lp * 0.5) * sin(u * PI)
			8: # zap
				lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.85
				ph += TAU * (90.0 + 1400.0 * (1.0 - u)) / rate
				s = (lp * 0.8 + sign(sin(ph)) * 0.3) * exp(-t * 9.0)
			9: # reload: two clicks
				var tt := t if t < 0.16 else t - 0.16
				s = (rng.randf_range(-1.0, 1.0) * 0.6 + sin(TAU * (900.0 if t < 0.16 else 1300.0) * tt)) * exp(-tt * 110.0) * 0.5
			10: # unlock: a heavy clunk and a ring
				lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.3
				s = lp * exp(-t * 40.0) * 1.4 + sin(TAU * 96.0 * t) * exp(-t * 12.0) * 0.7 + sin(TAU * 1320.0 * t) * exp(-t * 7.0) * 0.18
			11: # roar
				ph += TAU * (70.0 + 22.0 * sin(t * 31.0) - 20.0 * u) / rate
				lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.12
				s = (fmod(ph / TAU, 1.0) * 2.0 - 1.0) * 0.5 * sin(u * PI) + lp * 1.2 * sin(u * PI)
			12: # blip (a letter being said)
				s = sin(TAU * 520.0 * t) * sin(u * PI) * 0.35
			13: # spit
				ph += TAU * (500.0 - 300.0 * u) / rate
				lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.4
				s = (sin(ph) * 0.4 + lp * 0.5) * exp(-t * 16.0)
			14: # drone: low notes that come round after three seconds
				s = sin(TAU * 55.0 * t) * 0.34 + sin(TAU * (82.0 + 1.0 / 3.0) * t) * 0.22 * (0.6 + 0.4 * sin(TAU * t / 3.0))
				s += sin(TAU * (110.0 + 1.0 / 3.0) * t) * 0.12 * (0.5 + 0.5 * sin(TAU * 2.0 * t / 3.0 + 1.0)) + sin(TAU * 165.0 * t) * 0.05
			15: # siren
				ph += TAU * (520.0 + 260.0 * sin(TAU * 2.0 * t)) / rate
				s = sin(ph) * 0.3 * min(1.0, min(u, 1.0 - u) * 12.0)
			16: # step
				lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.25
				s = lp * exp(-t * 60.0) * 1.2
			17: # warn
				s = sign(sin(TAU * 880.0 * t)) * 0.2 * (1.0 if fmod(t, 0.15) < 0.09 else 0.0)
		sp.put_16(int(clamp(s, -1.0, 1.0) * 30000.0))
	var st := AudioStreamSample.new()
	st.format = AudioStreamSample.FORMAT_16_BITS
	st.mix_rate = rate
	st.stereo = false
	st.data = sp.data_array
	if name == "drone":
		st.loop_mode = AudioStreamSample.LOOP_FORWARD
		st.loop_begin = 0
		st.loop_end = n
	_sounds[name] = st
	return st
