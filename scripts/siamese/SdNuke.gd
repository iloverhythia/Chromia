extends Control

# Siamese Dungeon: the bomb. A click on the hidden face and a bomb with that
# face on it whistles down onto the menu: a white flash, a fireball, a
# mushroom cloud that climbs while the picture shakes, then everything goes
# white, and when the white clears you are standing in the dungeon. The
# dungeon is built behind the cloud meanwhile (its pictures and sounds a few
# each frame, so nothing stops).

const FALL := 1.15
const WHITE_AT := 3.7
const SHOW_AT := 4.5
const END := 5.4

var game
var art
var t := 0.0
var _started := false
var _a: AudioStreamPlayer
var _b: AudioStreamPlayer
var _bits := []
var _rng := RandomNumberGenerator.new()

func _ready():
	anchor_right = 1.0
	anchor_bottom = 1.0
	mouse_filter = MOUSE_FILTER_STOP
	pause_mode = PAUSE_MODE_PROCESS
	art = load("res://scripts/siamese/SdArt.gd").new()
	_a = AudioStreamPlayer.new()
	_b = AudioStreamPlayer.new()
	add_child(_a)
	add_child(_b)
	_a.stream = art.sound("whistle")
	_a.volume_db = -6.0
	_a.play()
	art.sound("boom")
	_rng.randomize()
	for i in 46:
		var a := _rng.randf_range(-PI, 0.0)
		_bits.append([a, _rng.randf_range(0.25, 1.0), _rng.randf_range(2.0, 6.0)])

func _process(delta: float):
	var before := t
	t += delta
	art.make_some()
	if before < FALL and t >= FALL:
		_b.stream = art.sound("boom")
		_b.volume_db = 0.0
		_b.pitch_scale = 0.8
		_b.play()
	if not _started and t >= WHITE_AT + 0.25:
		_started = true
		art.make_all()
		game.art = art
		game.set("from_nuke", true)
		get_parent().add_child(game)
		get_parent().move_child(game, 0)
	if t >= END:
		queue_free()
		return
	update()

func _input(ev):
	# (nothing gets to the menu while this plays)
	if ev is InputEventKey:
		get_tree().set_input_as_handled()

static func _ease(x: float) -> float:
	x = clamp(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)

func _cloud(c: Vector2, r: float, col: Color):
	draw_circle(c, r, col)

func _draw():
	var W := rect_size.x
	var H := rect_size.y
	var k := H / 720.0
	var ground := H * 0.8
	var hit := Vector2(W * 0.5, ground)
	if t < FALL:
		# the bomb coming down
		var u := t / FALL
		draw_rect(Rect2(0, 0, W, H), Color(0, 0, 0, 0.45 * u))
		var y: float = lerp(-90.0 * k, ground - 40.0 * k, u * u)
		var s: float = (1.1 + 1.5 * u) * k
		var c := Vector2(W * 0.5, y)
		draw_colored_polygon(PoolVector2Array([c + Vector2(-26, -70) * s, c + Vector2(26, -70) * s, c + Vector2(12, -40) * s, c + Vector2(-12, -40) * s]), Color("3a3d46"))
		draw_rect(Rect2(c + Vector2(-4, -86) * s, Vector2(8, 46) * s), Color("2a2c33"))
		var pts := PoolVector2Array()
		for i in 24:
			var a: float = i * TAU / 24.0
			pts.append(c + Vector2(cos(a) * 30.0, sin(a) * 52.0) * s)
		draw_colored_polygon(pts, Color("565a66"))
		draw_rect(Rect2(c + Vector2(-30, -30) * s, Vector2(60, 7) * s), Color("d9a93a"))
		if art.face != null:
			draw_texture_rect(art.face, Rect2(c + Vector2(-25, -18) * s, Vector2(50, 50) * s), false)
		return
	if t > SHOW_AT:
		# (the cloud is gone: only the white is left, clearing off the dungeon)
		draw_rect(Rect2(0, 0, W, H), Color(1, 1, 1, 1.0 - _ease((t - SHOW_AT) / (END - SHOW_AT))))
		return
	var e := t - FALL
	var shake := Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * 22.0 * k * exp(-e * 1.1)
	draw_set_transform(shake, 0.0, Vector2.ONE)
	# the sky, burning
	var top := Color("1a0503").linear_interpolate(Color("7a1a06"), _ease(e / 1.2))
	var low := Color("ff8a1e").linear_interpolate(Color("ffd27a"), exp(-e * 1.5))
	draw_polygon(PoolVector2Array([Vector2(-60, -60), Vector2(W + 60, -60), Vector2(W + 60, ground), Vector2(-60, ground)]), PoolColorArray([top, top, low, low]))
	draw_rect(Rect2(-60, ground, W + 120, H - ground + 60), Color("0c0503"))
	# the ring along the ground
	var ring := e * 620.0 * k
	draw_arc(hit, ring, PI, TAU, 48, Color(1, 0.9, 0.7, clamp(1.0 - e / 2.2, 0.0, 1.0)), 10.0 * k)
	for i in 14:
		var x: float = hit.x + (i - 6.5) * ring * 0.16
		draw_circle(Vector2(x, ground - 6.0 * k), (18.0 + 10.0 * sin(i * 2.1)) * k * min(1.0, e * 2.0), Color(0.35, 0.2, 0.12, 0.85))
	# the stem and the cap
	var rise := _ease(e / 2.4)
	var cap := hit + Vector2(0, -(80.0 + 330.0 * rise) * k)
	var stem_w: float = (34.0 + 26.0 * rise) * k
	draw_colored_polygon(PoolVector2Array([hit + Vector2(-stem_w * 1.7, 0), hit + Vector2(stem_w * 1.7, 0), cap + Vector2(stem_w, 20 * k), cap + Vector2(-stem_w, 20 * k)]), Color("5a2a12"))
	draw_colored_polygon(PoolVector2Array([hit + Vector2(-stem_w * 0.8, 0), hit + Vector2(stem_w * 0.8, 0), cap + Vector2(stem_w * 0.5, 20 * k), cap + Vector2(-stem_w * 0.5, 20 * k)]), Color("ff7a1a"))
	var capr: float = (60.0 + 150.0 * rise) * k
	for i in 9:
		var a2: float = i * TAU / 9.0 + e * 0.3
		_cloud(cap + Vector2(cos(a2) * capr * 0.75, sin(a2) * capr * 0.34), capr * 0.52, Color("4a2210"))
	_cloud(cap, capr * 0.9, Color("6a3214"))
	for i in 7:
		var a3: float = i * TAU / 7.0 - e * 0.5
		_cloud(cap + Vector2(cos(a3) * capr * 0.5, sin(a3) * capr * 0.2 - capr * 0.1), capr * 0.42, Color("c8501a"))
	_cloud(cap + Vector2(0, -capr * 0.12), capr * 0.5, Color("ff9a2a"))
	_cloud(cap + Vector2(0, -capr * 0.16), capr * 0.28, Color("fff0b0"))
	# the fireball at the bottom
	var fb: float = (40.0 + 240.0 * _ease(e / 0.5)) * k * exp(-e * 0.45)
	_cloud(hit + Vector2(0, -fb * 0.5), fb, Color(1.0, 0.55, 0.12, 0.9))
	_cloud(hit + Vector2(0, -fb * 0.5), fb * 0.62, Color(1.0, 0.9, 0.55, 0.95))
	# bits thrown up
	for b in _bits:
		var d: float = e * 300.0 * b[1] * k
		var p := hit + Vector2(cos(b[0]), sin(b[0])) * d + Vector2(0, e * e * 160.0 * k)
		if p.y < ground:
			draw_rect(Rect2(p, Vector2(b[2], b[2]) * k), Color(1.0, 0.75, 0.3, clamp(1.4 - e * 0.5, 0.0, 1.0)))
	draw_set_transform(Vector2(), 0.0, Vector2.ONE)
	# white: at the hit, and over everything at the end
	var white := exp(-e * 3.0)
	if t > WHITE_AT:
		white = max(white, _ease((t - WHITE_AT) / 0.6))
	if white > 0.003:
		draw_rect(Rect2(-60, -60, W + 120, H + 120), Color(1, 1, 1, white))
