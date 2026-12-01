extends Control

# The Christmas menu's scenery (Seasonal.gd puts it in: just in front of the
# winter night that WaveMenuBG.gd shows, behind everything else). A snowy
# rise with pines, a log cabin with lit windows and smoke from its chimney, a
# big decorated tree whose lights twinkle with the music, a snowman, presents,
# and Santa's sleigh crossing the sky now and then.
#
# Everything is drawn here (no pictures), in a 720-high picture scaled to the
# screen. What holds still is drawn once (_base); only the lights, the smoke
# and the sleigh are drawn again each frame (_live).

const REF_H := 720.0
const BULBS := [Color(1.0, 0.25, 0.25), Color(1.0, 0.82, 0.3), Color(0.3, 0.92, 0.45), Color(0.4, 0.65, 1.0), Color(1.0, 0.5, 0.88)]
const NIGHT := Color(0.02, 0.03, 0.08, 0.95)
const TREE_X := 520.0
const TREE_H := 300.0
const CABIN_X := 235.0
const SNOWMAN_X := 392.0
const SANTA_EVERY := 55.0
const SANTA_FLIGHT := 11.0

var _base: Control
var _live: Control
var _t := 0.0
var _k := 1.0        # screen pixels per picture pixel
var _wref := 1280.0  # the picture's width at that scale
var _lights := []    # on the tree: [place (from the tree's foot), colour, phase]
var _seasonal = null

func _ready():
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_margins_preset(PRESET_WIDE)
	_seasonal = load("res://scripts/ui/menu/Seasonal.gd")
	_base = _layer("_draw_base")
	_live = _layer("_draw_live")
	_tree_lights()
	_logo(true)
	connect("resized", self, "_resized")
	Rhythia.connect("wave_menu_changed", self, "_on_setting")
	_resized()

func _layer(method: String) -> Control:
	var c := Control.new()
	c.mouse_filter = MOUSE_FILTER_IGNORE
	c.set_anchors_and_margins_preset(PRESET_WIDE)
	add_child(c)
	c.connect("draw", self, method)
	return c

# the Chromia logo beside the version number, in its red and green for the month
var _logo_was := {} # TextureRect -> the texture it had
func _logo(on: bool):
	if not on:
		for r in _logo_was:
			if is_instance_valid(r):
				r.texture = _logo_was[r]
		_logo_was.clear()
		return
	var path := "res://assets/images/seasonal/logo_xmas.png"
	if not ResourceLoader.exists(path):
		return
	var tex = load(path)
	for n in ["VersionNumber/TextureRect", "VersionNumberB/TextureRect"]:
		var r = get_parent().get_node_or_null(n)
		if tex != null and r is TextureRect and not _logo_was.has(r):
			_logo_was[r] = r.texture
			r.texture = tex

func _exit_tree():
	_logo(false)

func _on_setting(_v = null):
	if not _seasonal.christmas():
		queue_free()

func _resized():
	_k = max(0.1, rect_size.y / REF_H)
	_wref = rect_size.x / _k
	_base.update()

func _process(delta):
	if not is_visible_in_tree():
		return
	_t += delta
	_live.update()

# the snowy rise everything stands on
func _ground(x: float) -> float:
	return 628.0 + 10.0 * sin(x * 0.006 + 0.8) + 6.0 * sin(x * 0.0021)

# draw at "at" (in the picture), in picture pixels
func _origin(c: Control, at: Vector2):
	c.draw_set_transform(at * _k, 0.0, Vector2(_k, _k))

func _ellipse(c: Control, mid: Vector2, rx: float, ry: float, col: Color):
	var pts := PoolVector2Array()
	for i in range(20):
		var a := TAU * i / 20.0
		pts.append(mid + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_colored_polygon(pts, col)

# --- what holds still ---------------------------------------------------------------
func _draw_base():
	var c := _base
	_origin(c, Vector2())
	# pines standing behind the rise
	_pine(c, 96.0, _ground(96.0) + 6.0, 150.0)
	_pine(c, 346.0, _ground(346.0) + 4.0, 120.0)
	_pine(c, 640.0, _ground(640.0) + 6.0, 135.0)
	_pine(c, _wref - 70.0, _ground(_wref - 70.0) + 6.0, 165.0)
	_pine(c, _wref - 150.0, _ground(_wref - 150.0) + 4.0, 110.0)
	_origin(c, Vector2())
	# the rise: lighter along its crest, bluer towards the bottom of the screen
	var step := 32.0
	var x := -step
	var top := Color(0.6, 0.73, 0.9)
	var bottom := Color(0.2, 0.33, 0.54)
	while x < _wref + step:
		var y0 := _ground(x)
		var y1 := _ground(x + step)
		c.draw_polygon(PoolVector2Array([Vector2(x, y0), Vector2(x + step, y1), Vector2(x + step, REF_H + 2.0), Vector2(x, REF_H + 2.0)]), PoolColorArray([top, top, bottom, bottom]))
		c.draw_line(Vector2(x, y0), Vector2(x + step, y1), Color(0.9, 0.95, 1.0, 0.9), 2.0, true)
		x += step
	_cabin(c, Vector2(CABIN_X, _ground(CABIN_X) + 6.0))
	_origin(c, Vector2())
	_pine(c, 132.0, _ground(132.0) + 22.0, 105.0)
	_snowman(c, Vector2(SNOWMAN_X, _ground(SNOWMAN_X) + 20.0))
	_tree(c, Vector2(TREE_X, _ground(TREE_X) + 22.0))
	_presents(c, Vector2(TREE_X, _ground(TREE_X) + 30.0))
	_origin(c, Vector2())

# a pine with snow on its boughs
func _pine(c: Control, x: float, base: float, h: float):
	_origin(c, Vector2(x, base))
	c.draw_rect(Rect2(-h * 0.035, -h * 0.12, h * 0.07, h * 0.12), Color(0.2, 0.12, 0.08))
	var tiers := 4
	for i in range(tiers - 1, -1, -1):
		var top := -h + h * 0.2 * i
		var bot := -h + h * (0.36 + 0.2 * i)
		var half := h * (0.1 + 0.055 * i)
		c.draw_colored_polygon(PoolVector2Array([Vector2(0, top), Vector2(half, bot), Vector2(-half, bot)]), Color(0.05, 0.2, 0.16))
		c.draw_colored_polygon(PoolVector2Array([Vector2(0, top), Vector2(half, bot), Vector2(half * 0.15, bot)]), Color(0.03, 0.13, 0.12))
		# snow down its moonlit side
		c.draw_colored_polygon(PoolVector2Array([Vector2(0, top - 1.0), Vector2(-half * 0.72, top + (bot - top) * 0.74), Vector2(-half * 0.2, top + (bot - top) * 0.56), Vector2(half * 0.3, top + (bot - top) * 0.5)]), Color(0.88, 0.94, 1.0, 0.95))

func _cabin(c: Control, at: Vector2):
	_origin(c, at)
	var wood := Color(0.36, 0.21, 0.13)
	var dark := Color(0.2, 0.11, 0.07)
	var glass := Color(1.0, 0.82, 0.4)
	# warm light from the windows on the snow
	for wx in [-52.0, 50.0]:
		c.draw_colored_polygon(PoolVector2Array([Vector2(wx - 20.0, 0), Vector2(wx + 20.0, 0), Vector2(wx + 46.0, 46.0), Vector2(wx - 46.0, 46.0)]), Color(1.0, 0.8, 0.35, 0.13))
	# the walls, log by log
	c.draw_rect(Rect2(-85, -80, 170, 80), wood)
	for i in range(8):
		c.draw_line(Vector2(-85, -80 + i * 10.0), Vector2(85, -80 + i * 10.0), dark, 1.5)
		c.draw_circle(Vector2(-85, -75 + i * 10.0), 5.0, Color(0.44, 0.27, 0.17))
		c.draw_circle(Vector2(85, -75 + i * 10.0), 5.0, Color(0.3, 0.17, 0.1))
	# the chimney, behind the roof's snow
	c.draw_rect(Rect2(44, -158, 22, 40), Color(0.42, 0.2, 0.17))
	c.draw_line(Vector2(44, -146), Vector2(66, -146), Color(0.28, 0.12, 0.1), 1.0)
	c.draw_line(Vector2(44, -134), Vector2(66, -134), Color(0.28, 0.12, 0.1), 1.0)
	c.draw_rect(Rect2(40, -164, 30, 8), Color(0.95, 0.97, 1.0))
	# the roof, deep in snow; wood shows under its edge
	c.draw_colored_polygon(PoolVector2Array([Vector2(-100, -76), Vector2(-78, -134), Vector2(78, -134), Vector2(100, -76)]), Color(0.93, 0.96, 1.0))
	c.draw_colored_polygon(PoolVector2Array([Vector2(-100, -76), Vector2(-93, -94), Vector2(93, -94), Vector2(100, -76)]), Color(0.72, 0.82, 0.95))
	_ellipse(c, Vector2(0, -134), 80.0, 7.0, Color(0.97, 0.985, 1.0))
	c.draw_rect(Rect2(-98, -78, 196, 6), dark)
	# icicles along it
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var ix := -94.0
	while ix < 92.0:
		var ln := rng.randf_range(5.0, 17.0)
		c.draw_colored_polygon(PoolVector2Array([Vector2(ix, -72), Vector2(ix + 5.0, -72), Vector2(ix + 2.5, -72 + ln)]), Color(0.85, 0.93, 1.0, 0.9))
		ix += rng.randf_range(6.0, 13.0)
	# the door, a wreath on it
	c.draw_rect(Rect2(-15, -54, 30, 54), dark)
	c.draw_rect(Rect2(-12, -51, 24, 51), Color(0.3, 0.16, 0.09))
	c.draw_circle(Vector2(8, -24), 1.8, Color(1.0, 0.8, 0.3))
	c.draw_arc(Vector2(0, -36), 7.0, 0.0, TAU, 20, Color(0.12, 0.45, 0.2), 3.5, true)
	c.draw_circle(Vector2(0, -29.5), 2.2, Color(0.9, 0.15, 0.18))
	# the windows
	for wx in [-52.0, 50.0]:
		c.draw_rect(Rect2(wx - 20.0, -60, 40, 36), dark)
		c.draw_rect(Rect2(wx - 17.0, -57, 34, 30), glass)
		c.draw_rect(Rect2(wx - 17.0, -57, 34, 10), Color(1.0, 0.92, 0.62))
		c.draw_line(Vector2(wx, -57), Vector2(wx, -27), dark, 2.0)
		c.draw_line(Vector2(wx - 17.0, -42), Vector2(wx + 17.0, -42), dark, 2.0)
		c.draw_rect(Rect2(wx - 22.0, -26, 44, 5), Color(0.95, 0.97, 1.0))
	# snow drifted against the wall
	_ellipse(c, Vector2(-70, 2), 44.0, 9.0, Color(0.82, 0.9, 0.98))
	_ellipse(c, Vector2(66, 3), 50.0, 9.0, Color(0.78, 0.87, 0.97))

func _snowman(c: Control, at: Vector2):
	_origin(c, at)
	_ellipse(c, Vector2(10, 0), 44.0, 8.0, Color(0.1, 0.2, 0.4, 0.3))
	var shade := Color(0.66, 0.76, 0.92)
	var snow := Color(0.96, 0.98, 1.0)
	for b in [[Vector2(0, -27), 29.0], [Vector2(0, -68), 21.0], [Vector2(0, -100), 15.0]]:
		c.draw_circle(b[0], b[1], shade)
		c.draw_circle(b[0] + Vector2(-2.5, -2.5), b[1] * 0.88, snow)
	# arms
	var stick := Color(0.3, 0.18, 0.1)
	c.draw_line(Vector2(-18, -72), Vector2(-46, -90), stick, 2.5, true)
	c.draw_line(Vector2(-38, -85), Vector2(-44, -98), stick, 2.0, true)
	c.draw_line(Vector2(18, -72), Vector2(46, -92), stick, 2.5, true)
	c.draw_line(Vector2(38, -87), Vector2(48, -84), stick, 2.0, true)
	# scarf
	c.draw_rect(Rect2(-16, -90, 32, 8), Color(0.85, 0.16, 0.2))
	c.draw_rect(Rect2(6, -86, 9, 22), Color(0.72, 0.1, 0.15))
	c.draw_rect(Rect2(6, -70, 9, 3), Color(0.98, 0.98, 1.0))
	# face
	c.draw_circle(Vector2(-5.5, -104), 2.0, Color(0.06, 0.06, 0.08))
	c.draw_circle(Vector2(5.5, -104), 2.0, Color(0.06, 0.06, 0.08))
	c.draw_colored_polygon(PoolVector2Array([Vector2(0, -101), Vector2(0, -96), Vector2(16, -97)]), Color(1.0, 0.55, 0.15))
	for i in range(5):
		c.draw_circle(Vector2(-7.0 + i * 3.5, -92.0 + 2.2 * sin(i * PI / 4.0)), 1.1, Color(0.06, 0.06, 0.08))
	for i in range(3):
		c.draw_circle(Vector2(0, -76.0 + i * 11.0), 2.2, Color(0.06, 0.06, 0.08))
	# a top hat
	c.draw_rect(Rect2(-17, -116, 34, 4), Color(0.05, 0.05, 0.08))
	c.draw_rect(Rect2(-11, -138, 22, 23), Color(0.07, 0.07, 0.1))
	c.draw_rect(Rect2(-11, -121, 22, 5), Color(0.85, 0.16, 0.2))

# the big tree's boughs: [top, how far down, half its width], the top one first
func _tier(i: int) -> Array:
	return [-TREE_H + TREE_H * 0.165 * i, -TREE_H + TREE_H * (0.3 + 0.165 * i), TREE_H * (0.11 + 0.065 * i)]

func _tree(c: Control, at: Vector2):
	_origin(c, at)
	_ellipse(c, Vector2(14, -2), 120.0, 12.0, Color(0.08, 0.18, 0.38, 0.32))
	c.draw_rect(Rect2(-11, -TREE_H * 0.06, 22, TREE_H * 0.06 + 2.0), Color(0.24, 0.14, 0.09))
	var rng := RandomNumberGenerator.new()
	rng.seed = 24
	var balls := [Color(0.88, 0.14, 0.2), Color(1.0, 0.8, 0.3), Color(0.3, 0.55, 1.0), Color(0.9, 0.93, 1.0)]
	for i in range(4, -1, -1):
		var t: Array = _tier(i)
		var top: float = t[0]
		var bot: float = t[1]
		var half: float = t[2]
		# the bough, its lower edge in points
		# (one triangle, and a row of small ones hanging from it: a single shape with that edge
		# is more than the engine will always fill)
		var green := Color(0.07, 0.36, 0.2)
		var teeth := 6 + i
		var tooth := half / teeth
		c.draw_colored_polygon(PoolVector2Array([Vector2(0, top), Vector2(half - tooth, bot - 9.0), Vector2(tooth - half, bot - 9.0)]), green)
		for j in range(teeth + 1):
			var tx := half - j * 2.0 * tooth
			if j == 0:
				c.draw_colored_polygon(PoolVector2Array([Vector2(half - tooth, bot - 24.0), Vector2(half, bot), Vector2(half - tooth, bot - 9.5)]), green)
			elif j == teeth:
				c.draw_colored_polygon(PoolVector2Array([Vector2(tooth - half, bot - 24.0), Vector2(tooth - half, bot - 9.5), Vector2(-half, bot)]), green)
			else:
				c.draw_colored_polygon(PoolVector2Array([Vector2(tx - tooth, bot - 9.5), Vector2(tx, bot), Vector2(tx + tooth, bot - 9.5)]), green)
		c.draw_colored_polygon(PoolVector2Array([Vector2(0, top), Vector2(half * 0.94, bot - 8.0), Vector2(half * 0.1, bot - 8.0)]), Color(0.02, 0.14, 0.1, 0.5))
		# snow on its shoulders
		var left := Vector2(-half, bot)
		var tip := Vector2(0, top)
		c.draw_colored_polygon(PoolVector2Array([tip + Vector2(0, -2), tip.linear_interpolate(left, 0.62), tip.linear_interpolate(left, 0.5) + Vector2(12, 4), tip + Vector2(7, 14)]), Color(0.93, 0.97, 1.0, 0.95))
		var right := Vector2(half, bot)
		c.draw_colored_polygon(PoolVector2Array([tip + Vector2(0, -2), tip + Vector2(-3, 12), tip.linear_interpolate(right, 0.4) + Vector2(-9, 5), tip.linear_interpolate(right, 0.5)]), Color(0.72, 0.83, 0.97, 0.9))
		if i == 0:
			continue
		# a gold garland sagging across it, baubles hanging under
		var gy: float = lerp(top, bot, 0.66)
		var gw: float = half * 0.6
		var wire := PoolVector2Array()
		for j in range(13):
			var u := j / 12.0
			wire.append(Vector2(lerp(-gw, gw, u), gy + 10.0 * 4.0 * u * (1.0 - u)))
		c.draw_polyline(wire, Color(1.0, 0.8, 0.32, 0.9), 2.0, true)
		for j in range(i + 1):
			var u: float = (j + 0.5) / float(i + 1) + rng.randf_range(-0.06, 0.06)
			var p := Vector2(lerp(-gw, gw, u), gy + 10.0 * 4.0 * u * (1.0 - u) + 9.0)
			var col: Color = balls[(i + j) % balls.size()]
			c.draw_circle(p, 5.5, col.darkened(0.45))
			c.draw_circle(p + Vector2(-0.6, -0.6), 4.8, col)
			c.draw_circle(p + Vector2(-1.8, -1.9), 1.5, Color(1, 1, 1, 0.75))
	# the star
	c.draw_colored_polygon(_star(Vector2(0, -TREE_H - 8.0), 17.0, 7.0, 0.0), Color(1.0, 0.86, 0.35))
	c.draw_colored_polygon(_star(Vector2(0, -TREE_H - 8.0), 9.0, 4.0, 0.0), Color(1.0, 0.97, 0.75))

func _star(mid: Vector2, outer: float, inner: float, turn: float) -> PoolVector2Array:
	var pts := PoolVector2Array()
	for i in range(10):
		var a := turn - PI / 2.0 + i * PI / 5.0
		pts.append(mid + Vector2(cos(a), sin(a)) * (outer if i % 2 == 0 else inner))
	return pts

# where the tree's lights hang: along a second line across each bough
func _tree_lights():
	_lights.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in range(5):
		var t: Array = _tier(i)
		var y: float = lerp(t[0], t[1], 0.42 if i > 0 else 0.6)
		var w: float = t[2] * (0.36 if i > 0 else 0.3)
		var n := 2 + i
		for j in range(n):
			var u: float = (j + 0.5) / float(n)
			_lights.append([Vector2(lerp(-w, w, u), y + 7.0 * 4.0 * u * (1.0 - u) + rng.randf_range(-2.0, 2.0)), BULBS[(i * 2 + j) % BULBS.size()], rng.randf() * TAU])

func _presents(c: Control, at: Vector2):
	_origin(c, at)
	# [x, width, height, paper, ribbon]
	var boxes := [
		[-96.0, 44.0, 34.0, Color(0.82, 0.15, 0.2), Color(1.0, 0.85, 0.35)],
		[-48.0, 30.0, 24.0, Color(0.16, 0.5, 0.85), Color(0.95, 0.97, 1.0)],
		[26.0, 36.0, 40.0, Color(0.14, 0.58, 0.3), Color(0.9, 0.16, 0.2)],
		[66.0, 46.0, 28.0, Color(0.95, 0.75, 0.25), Color(0.75, 0.12, 0.18)],
		[112.0, 26.0, 22.0, Color(0.6, 0.25, 0.75), Color(1.0, 0.85, 0.35)],
	]
	for b in boxes:
		var x: float = b[0]
		var w: float = b[1]
		var h: float = b[2]
		var paper: Color = b[3]
		var ribbon: Color = b[4]
		c.draw_rect(Rect2(x, -h, w, h), paper)
		c.draw_rect(Rect2(x + w * 0.72, -h, w * 0.28, h), paper.darkened(0.3))
		c.draw_rect(Rect2(x + w * 0.4, -h, w * 0.14, h), ribbon)
		c.draw_rect(Rect2(x, -h * 0.6, w, h * 0.14), ribbon)
		var top := Vector2(x + w * 0.47, -h)
		c.draw_colored_polygon(PoolVector2Array([top, top + Vector2(-10, -9), top + Vector2(-11, -1)]), ribbon)
		c.draw_colored_polygon(PoolVector2Array([top, top + Vector2(10, -9), top + Vector2(11, -1)]), ribbon.darkened(0.15))
		c.draw_rect(Rect2(x - 1.0, -h - 1.5, w + 2.0, 3.0), Color(0.95, 0.98, 1.0, 0.85))
	_ellipse(c, Vector2(10, 2), 150.0, 7.0, Color(0.74, 0.84, 0.96))

# --- what moves ------------------------------------------------------------------------
func _draw_live():
	var c := _live
	var beat: float = _seasonal.get_beat()
	_santa(c)
	# smoke from the chimney
	var chimney := Vector2(CABIN_X + 55.0, _ground(CABIN_X) + 6.0 - 166.0)
	_origin(c, chimney)
	for i in range(7):
		var ph := fmod(_t * 0.11 + i / 7.0, 1.0)
		var p := Vector2(26.0 * ph * ph + sin(ph * 5.0 + i * 2.0) * 7.0 * ph, -120.0 * ph)
		c.draw_circle(p, 5.0 + 20.0 * ph, Color(0.8, 0.86, 0.96, 0.2 * (1.0 - ph) * min(1.0, ph * 7.0)))
	# the windows' light, flickering as a fire does
	_origin(c, Vector2(CABIN_X, _ground(CABIN_X) + 6.0))
	var fire: float = 0.72 + 0.14 * sin(_t * 7.3) + 0.09 * sin(_t * 12.1 + 1.0) + 0.05 * sin(_t * 23.0)
	for wx in [-52.0, 50.0]:
		c.draw_rect(Rect2(wx - 26.0, -66, 52, 48), Color(1.0, 0.72, 0.28, 0.1 * fire))
		c.draw_rect(Rect2(wx - 17.0, -57, 34, 30), Color(1.0, 0.6, 0.2, 0.22 * (1.0 - fire)))
	# the tree's lights and its star
	_origin(c, Vector2(TREE_X, _ground(TREE_X) + 22.0))
	for l in _lights:
		var p: Vector2 = l[0]
		var col: Color = l[1]
		var tw: float = clamp(0.5 + 0.45 * sin(_t * 1.9 + l[2]) + beat * 0.7, 0.15, 1.0)
		c.draw_circle(p, 9.0 + 3.0 * beat, Color(col.r, col.g, col.b, 0.2 * tw))
		c.draw_circle(p, 3.4, col.lightened(0.25 * tw))
		c.draw_circle(p, 1.4, Color(1, 1, 1, 0.8 * tw))
	var star := Vector2(0, -TREE_H - 8.0)
	var glow: float = 0.6 + 0.25 * sin(_t * 2.3) + 0.5 * beat
	c.draw_circle(star, 34.0 + 8.0 * beat, Color(1.0, 0.85, 0.4, 0.07 * glow))
	c.draw_circle(star, 22.0, Color(1.0, 0.88, 0.45, 0.12 * glow))
	for i in range(4):
		var d := Vector2(1, 0).rotated(i * PI / 2.0)
		c.draw_line(star + d * 14.0, star + d * (24.0 + 12.0 * glow), Color(1.0, 0.92, 0.6, 0.5 * glow), 1.5, true)
	_origin(c, Vector2())

# Santa, his sleigh and three reindeer, small and dark against the sky, going from one side
# to the other every so often (the first time soon after the menu opens)
func _santa(c: Control):
	var u := fmod(_t + SANTA_EVERY - 5.0, SANTA_EVERY) / SANTA_FLIGHT
	if u >= 1.0:
		return
	var at := Vector2(lerp(-220.0, _wref + 220.0, u), 185.0 - 70.0 * sin(u * PI) + 6.0 * sin(_t * 2.0))
	c.draw_set_transform(at * _k, -0.06 - 0.1 * cos(u * PI), Vector2(_k, _k) * 0.9)
	# a trail of sparks behind
	for j in range(10):
		var a := 1.0 - j / 10.0
		c.draw_circle(Vector2(-42.0 - j * 13.0, 8.0 + 5.0 * sin(_t * 6.0 + j * 1.3)), 1.2 + 1.6 * a, Color(1.0, 0.9, 0.55, 0.6 * a * (0.6 + 0.4 * sin(_t * 9.0 + j * 2.1))))
	# the sleigh
	c.draw_colored_polygon(PoolVector2Array([Vector2(-26, 4), Vector2(-31, -17), Vector2(-23, -17), Vector2(-18, -6), Vector2(8, -6), Vector2(15, -15), Vector2(22, -12), Vector2(17, 4)]), NIGHT)
	c.draw_polyline(PoolVector2Array([Vector2(-30, 11), Vector2(16, 11), Vector2(24, 7), Vector2(27, 1)]), NIGHT, 2.0, true)
	c.draw_line(Vector2(-18, 4), Vector2(-18, 11), NIGHT, 1.5)
	c.draw_line(Vector2(8, 4), Vector2(8, 11), NIGHT, 1.5)
	c.draw_circle(Vector2(-21, -17), 8.0, Color(0.16, 0.09, 0.06, 0.95))  # the sack
	c.draw_circle(Vector2(-5, -13), 8.0, Color(0.5, 0.05, 0.09))          # Santa
	c.draw_circle(Vector2(-2, -24), 4.6, Color(0.5, 0.36, 0.3))
	c.draw_colored_polygon(PoolVector2Array([Vector2(-7, -26), Vector2(2, -27), Vector2(-10, -37)]), Color(0.6, 0.07, 0.1))
	c.draw_circle(Vector2(-10, -37), 2.0, Color(0.9, 0.93, 1.0))
	# the reindeer, galloping
	for i in range(3):
		var x := 52.0 + i * 38.0
		var bob := 2.5 * sin(_t * 9.0 + i * 1.1)
		var body := Vector2(x, -6.0 + bob)
		_ellipse(c, body, 13.0, 5.5, NIGHT)
		c.draw_colored_polygon(PoolVector2Array([body + Vector2(8, -3), body + Vector2(16, -15), body + Vector2(20, -13), body + Vector2(13, 2)]), NIGHT)
		c.draw_circle(body + Vector2(19, -15), 3.6, NIGHT)
		c.draw_line(body + Vector2(18, -18), body + Vector2(15, -26), NIGHT, 1.3, true)
		c.draw_line(body + Vector2(16, -22), body + Vector2(12, -24), NIGHT, 1.2, true)
		c.draw_line(body + Vector2(19, -18), body + Vector2(21, -26), NIGHT, 1.3, true)
		var swing := sin(_t * 9.0 + i * 1.1)
		c.draw_line(body + Vector2(9, 3), body + Vector2(9.0 + 9.0 * swing, 15), NIGHT, 1.6, true)
		c.draw_line(body + Vector2(6, 3), body + Vector2(6.0 + 6.0 * swing, 14), NIGHT, 1.6, true)
		c.draw_line(body + Vector2(-9, 3), body + Vector2(-9.0 - 9.0 * swing, 15), NIGHT, 1.6, true)
		c.draw_line(body + Vector2(-6, 3), body + Vector2(-6.0 - 6.0 * swing, 14), NIGHT, 1.6, true)
		if i == 2:
			c.draw_circle(body + Vector2(23, -14), 1.8, Color(1.0, 0.2, 0.2))
			c.draw_circle(body + Vector2(23, -14), 5.0, Color(1.0, 0.2, 0.2, 0.25))
	c.draw_line(Vector2(18, -10), Vector2(52.0 + 2 * 38.0 + 16.0, -18), Color(NIGHT.r, NIGHT.g, NIGHT.b, 0.7), 1.0, true)
