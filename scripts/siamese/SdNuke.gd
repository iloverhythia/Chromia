extends Control

# Siamese Dungeon: the bomb. A click on the hidden face and a bomb with that
# face on it whistles down onto the menu. Where it lands: a white flash, a
# shock wave that bends the menu itself as it passes over it, the menu
# scorching, a fireball, and a mushroom cloud of rolling smoke with fire
# showing through it, lit from below, with rings of mist around its stem and
# sparks thrown out of it. Then everything goes white, and when the white
# clears you are standing in the dungeon. The dungeon is built behind the
# cloud meanwhile (its pictures and sounds a few each frame, so nothing
# stops).
#
# The cloud is one shader over the whole screen (FX below): it reads what is
# on the screen behind it (the menu), so it works the same on every device the
# game runs on. The bomb, the sparks and the white are drawn by hand.

const FALL := 1.25
const WHITE_AT := 4.5
const SHOW_AT := 5.3
const END := 6.3

const FX := """
shader_type canvas_item;
uniform float e = 0.0;
uniform float aspect = 1.777;
uniform float white = 0.0;
uniform vec2 shake = vec2(0.0);
uniform sampler2D noise : hint_white;

float fbm(vec2 p) {
	float v = texture(noise, p).r * 0.5;
	v += texture(noise, p * 2.03 + vec2(0.31, 0.17)).r * 0.25;
	v += texture(noise, p * 4.01 + vec2(0.73, 0.59)).r * 0.125;
	v += texture(noise, p * 8.07 + vec2(0.11, 0.93)).r * 0.0625;
	return clamp((v / 0.9375 - 0.5) * 2.1 + 0.5, 0.0, 1.0);
}

void fragment() {
	// p: from where it hit, up is +y, one screen height is 1
	vec2 p = vec2((UV.x - 0.5) * aspect, 0.8 - UV.y) + shake;
	float r = length(p);
	vec2 dir = p / max(r, 0.001);

	// the menu behind: pushed outwards as the shock wave passes, its colours pulled apart
	float ring = e * 1.05;
	float d = r - ring;
	float wave = exp(-d * d * 70.0) * exp(-e * 0.8);
	vec2 push = dir * wave * 0.05 + shake * 0.6;
	vec2 off = vec2(push.x / aspect, push.y);
	vec3 scene = texture(SCREEN_TEXTURE, SCREEN_UV - off).rgb;
	scene.r = texture(SCREEN_TEXTURE, SCREEN_UV - off * 1.6).r;
	scene.b = texture(SCREEN_TEXTURE, SCREEN_UV - off * 0.5).b;
	scene += wave * vec3(1.0, 0.9, 0.75) * 0.5;

	// it scorches: what was bright glows like embers, the rest goes dark
	float burn = clamp(e * 0.75, 0.0, 1.0);
	float lum = dot(scene, vec3(0.3, 0.6, 0.1));
	float char_n = fbm(UV * vec2(aspect, 1.0) * 1.3);
	vec3 ember = mix(vec3(0.05, 0.012, 0.008), vec3(1.0, 0.42, 0.1), smoothstep(0.15, 0.9, lum * (0.6 + char_n)));
	vec3 col = mix(scene, ember, burn * 0.9);
	// the sky above takes the fire's light, the ground under it goes black
	float sky = smoothstep(-0.02, 0.5, p.y);
	col = mix(col, vec3(0.5, 0.12, 0.03), sky * burn * 0.55);
	col *= mix(1.0, 0.35, (1.0 - smoothstep(-0.3, 0.0, p.y)) * burn);

	// light from the burst, and rays of it
	float glow = exp(-r * (2.4 - min(e, 1.5) * 0.7)) * (1.5 * exp(-e * 0.6) + 0.45);
	col += vec3(1.0, 0.55, 0.2) * glow;
	float ang = atan(p.y - 0.1, p.x);
	float rays = pow(texture(noise, vec2(ang * 0.32, 0.37 + e * 0.02)).r, 3.0);
	col += vec3(1.0, 0.7, 0.35) * rays * exp(-r * 1.5) * (exp(-e * 0.7) * 1.6 + 0.2) * step(0.0, p.y + 0.02);

	// the cloud: a cap that climbs, a stem, a ring of dust rolling out along the ground
	float rise = smoothstep(0.0, 2.8, e);
	float grow = smoothstep(0.0, 0.5, e);
	vec2 c = vec2(0.0, 0.1 + 0.5 * rise);
	vec2 cr = vec2(0.09 + 0.25 * rise, 0.065 + 0.12 * rise) * grow;
	vec2 q = (p - c) / max(cr, vec2(0.001));
	// (the smoke rolls: out and over at the top of the cap, back in underneath, up the stem)
	vec2 roll = vec2(q.x * 0.03, -0.11) * e * (0.6 + 0.4 * step(0.0, q.y));
	vec2 sp = p * 2.3 + roll;
	float n = fbm(sp);
	float nl = fbm(sp + vec2(0.0, 0.05));
	float n2 = fbm(p * 5.6 + roll * 2.0 + vec2(0.37, 0.0));
	q.y *= q.y < 0.0 ? 1.6 : 1.0; // (flat underneath)
	float capd = 1.0 - length(q) + (n - 0.5) * 0.5 + (n2 - 0.5) * 0.22;
	float cap = smoothstep(-0.03, 0.06, capd);
	float sw = (0.03 + 0.035 * rise + 0.1 * exp(-p.y * 13.0)) * grow;
	float stem = smoothstep(0.0, 0.012, sw - abs(p.x) + (n2 - 0.5) * 0.035) * step(0.0, p.y) * (1.0 - smoothstep(c.y - 0.03, c.y + cr.y * 0.4, p.y));
	vec2 br = vec2(0.08 + e * 0.3, 0.035 + 0.03 * rise);
	float base = smoothstep(-0.1, 0.15, 1.0 - length(p / br) + (n2 - 0.5) * 0.7) * step(-0.012, p.y);
	float dens = max(cap, max(stem, base * 0.95));

	// what it is made of: lumps of smoke lit from the fire below them, fire in the cracks between
	float lump = clamp((n - nl) * 3.2 + 0.45, 0.0, 1.0);
	float under = clamp(0.5 - q.y * 0.6, 0.0, 1.0);
	vec3 smoke = mix(vec3(0.035, 0.022, 0.02), vec3(0.42, 0.25, 0.17), lump * (0.45 + 0.55 * n2));
	smoke += vec3(0.95, 0.36, 0.08) * lump * under * cap * (exp(-e * 0.3) + 0.3);
	smoke += vec3(0.6, 0.2, 0.04) * base * lump * exp(-e * 0.4);
	float core = clamp(1.0 - length(q) * 1.1, 0.0, 1.0);
	float vein = pow(1.0 - abs(n2 * 2.0 - 1.0), 4.0);
	float heat = vein * (0.35 + core * 1.3 + under * 0.3) * (1.7 * exp(-e * 0.45) + 0.4) + core * core * 1.3 * exp(-e * 0.6);
	float mid = 1.0 - abs(p.x) / max(sw, 0.001);
	heat = max(heat, stem * (mid * 1.2 * exp(-e * 0.25) + vein * 0.5));
	heat = clamp(heat, 0.0, 1.6);
	vec3 fire = mix(vec3(0.9, 0.17, 0.02), vec3(1.0, 0.88, 0.5), clamp(heat - 0.5, 0.0, 1.0));
	col = mix(col, mix(smoke, fire, clamp(heat, 0.0, 1.0)), dens);
	// (its edge catches the light)
	col += vec3(1.0, 0.5, 0.15) * (smoothstep(-0.16, -0.03, capd) - cap) * 0.3;

	// rings of mist around the stem
	for (int i = 0; i < 2; i++) {
		float fi = float(i);
		float ry = c.y - cr.y * (1.7 + fi * 1.5) - 0.02;
		float rr = (0.11 + 0.1 * fi + e * 0.05) * smoothstep(0.5 + fi * 0.5, 1.6 + fi * 0.5, e);
		float rd = abs(length((p - vec2(0.0, ry)) / vec2(max(rr, 0.001), max(rr, 0.001) * 0.2)) - 1.0);
		float mist = exp(-rd * rd * 60.0) * 0.4 * step(0.02, ry) * step(0.001, rr);
		// (the half behind the stem is hidden by it)
		mist *= mix(1.0, 1.0 - stem, step(ry, p.y));
		col = mix(col, vec3(0.95, 0.85, 0.78), mist);
	}

	// the fireball of the first moment, and the bright line of the wave along the ground
	float fr = 0.04 + 0.34 * smoothstep(0.0, 0.45, e);
	float fb = smoothstep(fr, fr * 0.35, length(p - vec2(0.0, fr * 0.55))) * exp(-e * 2.0) * 2.4;
	col += vec3(1.0, 0.82, 0.5) * fb;
	float gl = exp(-pow((abs(p.x) - ring * 1.1) * 26.0, 2.0)) * exp(-p.y * p.y * 1200.0) * exp(-e * 1.3) * 0.7;
	col += vec3(1.0, 0.85, 0.6) * gl;
	col += vec3(1.0, 0.5, 0.15) * exp(-abs(p.y) * 55.0) * (0.5 * exp(-e * 0.4) + 0.12) * smoothstep(ring * 1.2, 0.0, abs(p.x));

	// darker at the corners; then the white
	vec2 vg = UV - 0.5;
	col *= 1.0 - dot(vg, vg) * 0.9 * burn;
	col = mix(col, vec3(1.0), clamp(white, 0.0, 1.0));
	COLOR = vec4(col, 1.0);
}
"""

var game
var art
var t := 0.0
var _started := false
var _a: AudioStreamPlayer
var _b: AudioStreamPlayer
var _c: AudioStreamPlayer
var _bits := []
var _rng := RandomNumberGenerator.new()
var _fx: ColorRect
var _fx_mat: ShaderMaterial
var _top: Control
var _soft: Texture = null

func _ready():
	anchor_right = 1.0
	anchor_bottom = 1.0
	mouse_filter = MOUSE_FILTER_STOP
	pause_mode = PAUSE_MODE_PROCESS
	art = load("res://scripts/siamese/SdArt.gd").new()
	_soft = art.soft
	_a = AudioStreamPlayer.new()
	_b = AudioStreamPlayer.new()
	_c = AudioStreamPlayer.new()
	# (the dungeon's own volume, from its Settings)
	var bus_: String = load("res://scripts/siamese/Siamese.gd").bus()
	for p in [_a, _b, _c]:
		p.bus = bus_
		add_child(p)
	_a.stream = art.sound("whistle")
	_a.volume_db = -6.0
	_a.play()
	art.sound("boom")
	art.sound("roar")
	_rng.randomize()
	# sparks and bits: [angle, speed, size, how long it lives, is it a spark]
	for i in 110:
		var a := _rng.randf_range(-PI * 0.96, -PI * 0.04)
		_bits.append([a, _rng.randf_range(0.25, 1.0), _rng.randf_range(1.5, 5.0), _rng.randf_range(1.2, 3.4), _rng.randf() < 0.75])
	# the cloud (hidden until the bomb lands)
	_fx = ColorRect.new()
	_fx.anchor_right = 1.0
	_fx.anchor_bottom = 1.0
	_fx.mouse_filter = MOUSE_FILTER_IGNORE
	_fx.visible = false
	var sh := Shader.new()
	sh.code = FX
	_fx_mat = ShaderMaterial.new()
	_fx_mat.shader = sh
	_fx_mat.set_shader_param("noise", _noise())
	_fx.material = _fx_mat
	add_child(_fx)
	# what is drawn over the cloud: sparks (they add their light)
	_top = Control.new()
	_top.anchor_right = 1.0
	_top.anchor_bottom = 1.0
	_top.mouse_filter = MOUSE_FILTER_IGNORE
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_top.material = add
	_top.connect("draw", self, "_draw_top")
	add_child(_top)

# grey clouds that repeat without a seam (what the smoke is shaped by)
func _noise() -> ImageTexture:
	var ns := OpenSimplexNoise.new()
	ns.seed = 77
	ns.octaves = 4
	ns.period = 44.0
	ns.persistence = 0.55
	var img: Image = ns.get_seamless_image(256)
	var tx := ImageTexture.new()
	tx.create_from_image(img, Texture.FLAG_FILTER | Texture.FLAG_REPEAT)
	return tx

func _process(delta: float):
	var before := t
	t += delta
	art.make_some()
	if before < FALL and t >= FALL:
		_b.stream = art.sound("boom")
		_b.volume_db = 0.0
		_b.pitch_scale = 0.8
		_b.play()
		_fx.visible = true
	if before < FALL + 0.18 and t >= FALL + 0.18:
		# (the rumble that comes after the crack)
		_c.stream = art.sound("boom")
		_c.volume_db = -2.0
		_c.pitch_scale = 0.42
		_c.play()
		_a.stream = art.sound("roar")
		_a.volume_db = -9.0
		_a.pitch_scale = 0.5
		_a.play()
	if not _started and t >= WHITE_AT + 0.3:
		_started = true
		art.make_all()
		game.art = art
		game.set("from_nuke", true)
		get_parent().add_child(game)
		get_parent().move_child(game, 0)
	if t >= END:
		queue_free()
		return
	if _fx.visible:
		if t > SHOW_AT:
			_fx.visible = false
		else:
			var e := t - FALL
			var k: float = exp(-e * 1.3) * 0.022
			_fx_mat.set_shader_param("e", e)
			_fx_mat.set_shader_param("aspect", rect_size.x / max(rect_size.y, 1.0))
			_fx_mat.set_shader_param("shake", Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * k)
			var white: float = exp(-e * 7.0)
			if t > WHITE_AT:
				white = max(white, _ease((t - WHITE_AT) / 0.6))
			_fx_mat.set_shader_param("white", white)
	update()
	_top.update()

func _input(ev):
	# (nothing gets to the menu while this plays)
	if ev is InputEventKey:
		get_tree().set_input_as_handled()

static func _ease(x: float) -> float:
	x = clamp(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)

func _oval(c: Vector2, rx: float, ry: float, col: Color, from: float = 0.0, to: float = TAU):
	var pts := PoolVector2Array()
	for i in 29:
		var a: float = from + (to - from) * i / 28.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	draw_colored_polygon(pts, col)

func _draw():
	var W := rect_size.x
	var H := rect_size.y
	var k := H / 720.0
	var ground := H * 0.8
	if t < FALL:
		# the bomb coming down: the screen dims and reddens, a mark where it will land
		var u := t / FALL
		draw_rect(Rect2(0, 0, W, H), Color(0.12, 0.0, 0.0, 0.5 * u))
		var hit := Vector2(W * 0.5, ground)
		var pulse: float = 0.5 + 0.5 * sin(t * 26.0)
		for i in 3:
			var rr: float = (40.0 + i * 34.0 - u * 22.0) * k
			draw_arc(hit, rr, 0, TAU, 48, Color(1.0, 0.15, 0.1, (0.25 + 0.5 * pulse) * u * (1.0 - i * 0.25)), max(1.0, 2.5 * k))
		draw_line(hit - Vector2(150 * k, 0), hit + Vector2(150 * k, 0), Color(1.0, 0.2, 0.1, 0.5 * u), max(1.0, 1.5 * k))
		draw_line(hit - Vector2(0, 150 * k), hit + Vector2(0, 150 * k), Color(1.0, 0.2, 0.1, 0.5 * u), max(1.0, 1.5 * k))
		# its shadow gathering on the ground
		_oval(hit + Vector2(0, 6 * k), (30.0 + 130.0 * u) * k, (6.0 + 22.0 * u) * k, Color(0, 0, 0, 0.55 * u))
		var y: float = lerp(-140.0 * k, ground - 70.0 * k, u * u)
		var s: float = (1.0 + 1.9 * u) * k
		var c := Vector2(W * 0.5 + sin(t * 9.0) * 5.0 * k * (1.0 - u), y)
		# the air it tears through: streaks above it, a glow under its nose
		for i in 9:
			var sx: float = (i - 4) * 8.5 * s
			var ln: float = (120.0 + 90.0 * sin(i * 1.7 + t * 30.0)) * s * (0.4 + u)
			draw_line(c + Vector2(sx, -70 * s), c + Vector2(sx * 1.4, -70 * s - ln), Color(1, 1, 1, 0.1 + 0.1 * u), max(1.0, 2.0 * s))
		if _soft != null:
			var gs: float = (170.0 + 60.0 * pulse) * s
			draw_texture_rect(_soft, Rect2(c + Vector2(-gs * 0.5, 62 * s - gs * 0.5), Vector2(gs, gs)), false, Color(1.0, 0.5, 0.15, 0.5 * u))
		draw_set_transform(c, sin(t * 7.0) * 0.05, Vector2(s, s))
		# fins, tail, body (lit from the left), nose, stripes, the face
		for fx in [-1.0, 1.0]:
			draw_colored_polygon(PoolVector2Array([Vector2(fx * 8, -52), Vector2(fx * 34, -92), Vector2(fx * 34, -62), Vector2(fx * 14, -38)]), Color("2e3038"))
		draw_colored_polygon(PoolVector2Array([Vector2(-5, -50), Vector2(-5, -96), Vector2(5, -96), Vector2(5, -50)]), Color("3a3d46"))
		draw_colored_polygon(PoolVector2Array([Vector2(-22, -70), Vector2(22, -70), Vector2(14, -42), Vector2(-14, -42)]), Color("3a3d46"))
		_oval(Vector2(), 32, 56, Color("2b2d35"))
		_oval(Vector2(-2, -1), 29, 53, Color("4d515c"))
		_oval(Vector2(-7, -4), 20, 46, Color("666b78"))
		_oval(Vector2(-13, -12), 7, 30, Color(1, 1, 1, 0.16))
		_oval(Vector2(0, 40), 17, 17, Color("2b2d35"))
		_oval(Vector2(0, 50), 7, 8, Color("c8281e"))
		draw_rect(Rect2(-31, -33, 62, 6), Color("d9a93a"))
		draw_rect(Rect2(-31, -25, 62, 2), Color("15161a"))
		if art.face != null:
			draw_texture_rect(art.face, Rect2(-24, -20, 48, 48), false)
		draw_set_transform(Vector2(), 0.0, Vector2.ONE)
		return
	if t > SHOW_AT:
		# (the cloud is gone: only the white is left, clearing off the dungeon)
		draw_rect(Rect2(0, 0, W, H), Color(1, 1, 1, 1.0 - _ease((t - SHOW_AT) / (END - SHOW_AT))))

# sparks and burning bits thrown out of it, and ash coming down later
func _draw_top():
	if t < FALL or t > SHOW_AT:
		return
	var W := rect_size.x
	var H := rect_size.y
	var k := H / 720.0
	var hit := Vector2(W * 0.5, H * 0.8)
	var e := t - FALL
	var fade: float = 1.0 - _ease((t - WHITE_AT) / 0.5)
	for b in _bits:
		var life: float = b[3]
		if e > life:
			continue
		var v: Vector2 = Vector2(cos(b[0]), sin(b[0])) * (520.0 * float(b[1]) + 120.0) * k
		var drag: float = (1.0 - exp(-e * 1.4)) / 1.4
		var p: Vector2 = hit + v * drag + Vector2(0, e * e * 95.0 * k)
		if p.y > hit.y + 4.0:
			continue
		var vel: Vector2 = v * exp(-e * 1.4) + Vector2(0, e * 190.0 * k)
		var a: float = clamp(1.0 - e / life, 0.0, 1.0) * fade
		if b[4]:
			_top.draw_line(p, p - vel * 0.035, Color(1.0, 0.72, 0.3, a), max(1.0, float(b[2]) * 0.6 * k))
		else:
			_top.draw_rect(Rect2(p, Vector2(float(b[2]), float(b[2])) * k), Color(1.0, 0.45, 0.12, a))
	# ash
	for i in 40:
		var fx: float = fmod(i * 0.61803 + 0.13, 1.0)
		var sp: float = 26.0 + 30.0 * fmod(i * 0.377, 1.0)
		var py: float = fmod(i * 97.0 + e * sp * k, H * 0.8)
		var px: float = fx * W + sin(e * 1.3 + i) * 14.0 * k
		_top.draw_rect(Rect2(px, py, 2.0 * k, 2.0 * k), Color(1.0, 0.6, 0.3, 0.35 * clamp(e - 0.8, 0.0, 1.0) * fade))
