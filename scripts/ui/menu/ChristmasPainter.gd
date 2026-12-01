extends Control

# The Christmas menu's scenery that holds still, painted once into a picture
# (ChristmasScene.gd keeps the picture and shows it every frame; nothing here
# runs again until the window changes size). Standing on the snow that
# winter_bake.shader draws: a log cabin, a lamp post, a snowman, the big
# Christmas tree with its presents, pines, a fence with lights.
#
# Everything is drawn here, no pictures, in a 720-high picture scaled to
# whatever size it is painted at. Shapes are kept simple (triangles, four-sided
# pieces, fans) so the engine always fills them; the shading comes from giving
# their corners different colours.

const REF_H := 720.0
const CABIN_X := 226.0
const CABIN_S := 1.14     # the cabin is drawn this much larger than its numbers
const LAMP_X := 368.0
const SNOWMAN_X := 426.0
const TREE_X := 558.0
const TREE_H := 310.0
const TREE_TIERS := 7
const BULBS := [Color(1.0, 0.25, 0.25), Color(1.0, 0.82, 0.3), Color(0.3, 0.92, 0.45), Color(0.4, 0.65, 1.0), Color(1.0, 0.5, 0.88)]
const SHADOW := Color(0.04, 0.1, 0.28, 0.42)
const SHADOW_0 := Color(0.04, 0.1, 0.28, 0.0)

var k := 1.0          # painted pixels per picture pixel
var wref := 1280.0    # the picture's width at that scale

# the line of the snow everything stands on (winter_bake.shader draws the same one)
static func ground(x: float) -> float:
	return 628.0 + 10.0 * sin(x * 0.006 + 0.8) + 6.0 * sin(x * 0.0021)

# where things stand
static func cabin_at() -> Vector2:
	return Vector2(CABIN_X, ground(CABIN_X) + 8.0)
static func lamp_at() -> Vector2:
	return Vector2(LAMP_X, ground(LAMP_X) + 14.0)
static func snowman_at() -> Vector2:
	return Vector2(SNOWMAN_X, ground(SNOWMAN_X) + 24.0)
static func tree_at() -> Vector2:
	return Vector2(TREE_X, ground(TREE_X) + 26.0)

# the big tree's boughs: [top, how far down, half its width], the top one first
static func tier(i: int) -> Array:
	return [-TREE_H + TREE_H * 0.118 * i, -TREE_H + TREE_H * (0.25 + 0.118 * i), TREE_H * (0.085 + 0.047 * i)]

# where the tree's lights hang (from its foot): [place, colour, phase]
static func tree_lights() -> Array:
	var out := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in range(TREE_TIERS):
		var t: Array = tier(i)
		var y: float = lerp(t[0], t[1], 0.4 if i > 0 else 0.62)
		var w: float = t[2] * (0.4 if i > 0 else 0.3)
		var n := 2 + i
		for j in range(n):
			var u: float = (j + 0.5) / float(n)
			out.append([Vector2(lerp(-w, w, u), y + 7.0 * 4.0 * u * (1.0 - u) + rng.randf_range(-2.5, 2.5)), BULBS[(i * 2 + j) % BULBS.size()], rng.randf() * TAU])
	return out

# the lamps along the cabin's eaves (in the cabin's own numbers): [place, colour, phase]
static func cabin_lights() -> Array:
	var out := []
	var x := -102.0
	var n := 0
	while x <= 102.0:
		out.append([Vector2(x, -79.0 + 2.5 * sin(n * 1.3)), BULBS[n % BULBS.size()], n * 2.1])
		x += 13.6
		n += 1
	return out

# the bushes by the path, and the little lamps in them: [place, colour, phase]
static func bush_lights() -> Array:
	var out := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 91
	for bx in [318.0, 470.0]:
		var at := Vector2(bx, ground(bx) + 30.0)
		for i in range(6):
			out.append([at + Vector2(rng.randf_range(-17.0, 17.0), rng.randf_range(-20.0, -5.0)), BULBS[(i + int(bx)) % BULBS.size()], rng.randf() * TAU])
	return out

# the fence's posts, right of the tree: their x in the picture
static func fence_posts(width: float) -> Array:
	var out := []
	var x := 690.0
	while x < width - 190.0:
		out.append(x)
		x += 58.0
	return out

func _draw():
	k = max(0.05, rect_size.y / REF_H)
	wref = rect_size.x / k
	_pine(88.0, ground(88.0) + 10.0, 168.0, 3)
	_pine(676.0, ground(676.0) + 8.0, 150.0, 5)
	_pine(wref - 64.0, ground(wref - 64.0) + 10.0, 178.0, 7)
	_pine(wref - 150.0, ground(wref - 150.0) + 6.0, 124.0, 9)
	_fence()
	_footprints()
	_cabin(cabin_at())
	_pine(58.0, ground(58.0) + 34.0, 118.0, 11)
	_extras()
	_lamp(lamp_at())
	_snowman(snowman_at())
	_tree(tree_at())
	_presents(tree_at() + Vector2(0, 10))
	_pine(wref - 236.0, ground(wref - 236.0) + 30.0, 96.0, 13)
	draw_set_transform(Vector2(), 0.0, Vector2(1, 1))

# --- pieces ---------------------------------------------------------------------------
func _at(at: Vector2, bigger: float = 1.0):
	draw_set_transform(at * k, 0.0, Vector2(k, k) * bigger)

func _tri(a: Vector2, b: Vector2, c: Vector2, ca: Color, cb = null, cc = null):
	draw_polygon(PoolVector2Array([a, b, c]), PoolColorArray([ca, ca if cb == null else cb, ca if cc == null else cc]))

# a four-sided piece, a colour at each corner (a, b, c, d go round it)
func _quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, ca: Color, cb: Color, cc: Color, cd: Color):
	draw_polygon(PoolVector2Array([a, b, c, d]), PoolColorArray([ca, cb, cc, cd]))

func _box(r: Rect2, top: Color, bottom = null):
	var b: Color = top if bottom == null else bottom
	_quad(r.position, r.position + Vector2(r.size.x, 0), r.end, r.position + Vector2(0, r.size.y), top, top, b, b)

# an oval fading from its middle to its edge: shadows, light on the snow, snow clumps
func _fan(mid: Vector2, rx: float, ry: float, inner: Color, outer: Color, n := 22):
	var prev := mid + Vector2(rx, 0)
	for i in range(1, n + 1):
		var a := TAU * i / n
		var p := mid + Vector2(cos(a) * rx, sin(a) * ry)
		_tri(mid, prev, p, inner, outer, outer)
		prev = p

# a ball lit from the upper left
func _ball(mid: Vector2, r: float, light: Color, dark: Color, n := 22):
	var hi := mid + Vector2(-0.36, -0.4) * r
	var prev := mid + Vector2(r, 0)
	var prev_c := light.linear_interpolate(dark, 0.35 + 0.65 * clamp(0.5 + 0.5 * 0.64, 0.0, 1.0))
	for i in range(1, n + 1):
		var a := TAU * i / n
		var d := Vector2(cos(a), sin(a))
		var p := mid + d * r
		var c := light.linear_interpolate(dark, 0.35 + 0.65 * clamp(0.5 + 0.5 * d.dot(Vector2(0.64, 0.77)), 0.0, 1.0))
		_tri(hi, prev, p, light, prev_c, c)
		prev = p
		prev_c = c

# a clump of snow: white above, blue in its own shade below
func _clump(mid: Vector2, rx: float, ry: float):
	_fan(mid + Vector2(0, ry * 0.35), rx, ry, Color(0.62, 0.74, 0.93), Color(0.62, 0.74, 0.93), 14)
	_fan(mid, rx * 0.96, ry * 0.86, Color(1, 1, 1), Color(0.9, 0.95, 1.0), 14)

# snow lying along a slope from a to b: bright above, its own shade under it
func _drift(a: Vector2, b: Vector2, thick: float, top: Color, under: Color):
	var n := (b - a).normalized().tangent() * thick
	if n.y > 0:
		n = -n
	var mid := (a + b) * 0.5
	_tri(a, b, mid - n * 0.9, under)
	_tri(a, b, mid + n, top, top, Color(1, 1, 1))
	_tri(a, mid + n, a.linear_interpolate(mid, 0.4) + n * 0.9, top)
	_tri(b, mid + n, b.linear_interpolate(mid, 0.4) + n * 0.9, top)

# a row of points hanging from a line: the lower edge of a bough
func _fringe(left: float, right: float, y: float, depth: float, teeth: int, col: Color, col_tip = null):
	var w := (right - left) / teeth
	var tip: Color = col if col_tip == null else col_tip
	for j in range(teeth):
		var x := left + j * w
		_tri(Vector2(x - w * 0.15, y - 0.5), Vector2(x + w * 1.15, y - 0.5), Vector2(x + w * 0.5, y + depth), col, col, tip)

# --- a pine deep in snow -------------------------------------------------------------
func _pine(x: float, base: float, h: float, pick: int):
	_at(Vector2(x, base))
	var rng := RandomNumberGenerator.new()
	rng.seed = pick
	_fan(Vector2(h * 0.2, 1.0), h * 0.42, h * 0.04, SHADOW, SHADOW_0)
	_box(Rect2(-h * 0.03, -h * 0.1, h * 0.06, h * 0.1), Color(0.2, 0.12, 0.08), Color(0.12, 0.07, 0.05))
	var tiers := 6
	for i in range(tiers - 1, -1, -1):
		var top := -h + h * 0.134 * i
		var bot := -h + h * (0.27 + 0.134 * i)
		var half := h * (0.075 + 0.045 * i)
		var lit := Color(0.09, 0.33, 0.24)
		var mid := Color(0.045, 0.2, 0.16)
		var dark := Color(0.02, 0.1, 0.1)
		_tri(Vector2(0, top), Vector2(half, bot - 7.0), Vector2(-half, bot - 7.0), mid, dark, lit)
		_fringe(-half, 0.0, bot - 7.0, 9.0, 3 + i / 2, lit.linear_interpolate(mid, 0.4), mid)
		_fringe(0.0, half, bot - 7.0, 9.0, 3 + i / 2, mid.linear_interpolate(dark, 0.6), dark)
		# snow lying on the bough: heavier on the side the moon is on
		var tip := Vector2(0, top)
		var l := Vector2(-half, bot - 7.0)
		var r := Vector2(half, bot - 7.0)
		# (long thin drifts along the bough's upper edge, turned to lie on its slope)
		for j in range(2):
			var u := 0.36 + 0.36 * j + rng.randf_range(-0.05, 0.05)
			_drift(tip.linear_interpolate(l, u) + Vector2(half * 0.1, 1.5), tip.linear_interpolate(l, u + 0.22) + Vector2(half * 0.16, 2.5), 2.2 + 0.5 * i, Color(0.97, 0.99, 1.0), Color(0.68, 0.79, 0.95))
		var ur := 0.5 + rng.randf_range(-0.1, 0.15)
		_drift(tip.linear_interpolate(r, ur) + Vector2(-half * 0.1, 1.5), tip.linear_interpolate(r, ur + 0.2) + Vector2(-half * 0.16, 2.5), 1.8 + 0.4 * i, Color(0.74, 0.83, 0.97), Color(0.56, 0.68, 0.9))
	_clump(Vector2(0, -h + 2.0), h * 0.022, h * 0.016)
	_clump(Vector2(0, 1.0), h * 0.16, 4.0)

# --- the cabin -----------------------------------------------------------------------
func _cabin(at: Vector2):
	_at(at, CABIN_S)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var dark := Color(0.17, 0.09, 0.055)
	var warm := Color(1.0, 0.76, 0.34)
	# its shadow, and the windows' and the door's light on the snow
	_fan(Vector2(64, 4), 160.0, 14.0, SHADOW, SHADOW_0)
	for wx in [-56.0, 56.0]:
		_quad(Vector2(wx - 19.0, 2), Vector2(wx + 19.0, 2), Vector2(wx + 62.0, 58.0), Vector2(wx - 62.0, 58.0), Color(1.0, 0.78, 0.36, 0.34), Color(1.0, 0.78, 0.36, 0.34), Color(1.0, 0.75, 0.3, 0.0), Color(1.0, 0.75, 0.3, 0.0))
	_fan(Vector2(4, 10), 46.0, 12.0, Color(1.0, 0.78, 0.4, 0.3), Color(1.0, 0.78, 0.4, 0.0))
	# the woodpile under its own little roof of snow, at the side
	for row in range(3):
		for n in range(4 - row):
			var c := Vector2(104.0 + n * 11.0 + row * 5.5, -6.0 - row * 9.5)
			_ball(c, 5.6, Color(0.62, 0.42, 0.26), Color(0.3, 0.17, 0.1), 12)
			draw_arc(c, 2.6, 0.0, TAU, 10, Color(0.36, 0.22, 0.13), 1.0, true)
	_clump(Vector2(120.5, -31.0), 20.0, 5.0)
	# the walls, log by log: each rounder for a light line above and a shadow below, bark along it
	for n in range(9):
		var y := -94.5 + n * 10.5
		_box(Rect2(-90, y, 180, 10.5), Color(0.52, 0.32, 0.2), Color(0.29, 0.16, 0.095))
		draw_line(Vector2(-90, y + 0.6), Vector2(90, y + 0.6), Color(0.64, 0.43, 0.28, 0.75), 1.0)
		draw_line(Vector2(-90, y + 10.2), Vector2(90, y + 10.2), dark, 1.2)
		for b in range(5):
			var bx := rng.randf_range(-84.0, 70.0)
			draw_line(Vector2(bx, y + 3.0 + rng.randf() * 4.0), Vector2(bx + rng.randf_range(6.0, 16.0), y + 3.0 + rng.randf() * 4.0), Color(0.2, 0.11, 0.07, 0.5), 1.0)
		for sx in [-90.0, 90.0]:
			_ball(Vector2(sx, y + 5.25), 5.6, Color(0.68, 0.48, 0.32), Color(0.32, 0.19, 0.11), 12)
			draw_arc(Vector2(sx, y + 5.25), 2.4, 0.0, TAU, 10, Color(0.4, 0.25, 0.15), 1.0, true)
	# a foundation of fieldstones
	_box(Rect2(-94, -9, 188, 9), Color(0.34, 0.35, 0.4), Color(0.2, 0.21, 0.26))
	var fx := -93.0
	while fx < 90.0:
		var fw := rng.randf_range(9.0, 16.0)
		_box(Rect2(fx, -8.0, fw - 1.5, 7.0), Color(0.5, 0.51, 0.57).darkened(rng.randf() * 0.35), Color(0.3, 0.31, 0.37))
		fx += fw
	# the eaves' shadow on the wall, the firelight spilling onto the logs round the windows
	_box(Rect2(-90, -94.5, 180, 18), Color(0.03, 0.02, 0.05, 0.55), Color(0.03, 0.02, 0.05, 0.0))
	for wx in [-56.0, 56.0]:
		_fan(Vector2(wx, -49.0), 44.0, 38.0, Color(warm.r, warm.g, warm.b, 0.3), Color(warm.r, warm.g, warm.b, 0.0))
	# the stone chimney
	_box(Rect2(46, -190, 26, 50), Color(0.44, 0.44, 0.49), Color(0.3, 0.3, 0.36))
	for n in range(12):
		var sp := Vector2(48.0 + rng.randf() * 16.0, -187.0 + rng.randf() * 40.0)
		_box(Rect2(sp, Vector2(rng.randf_range(6.0, 9.0), rng.randf_range(4.0, 6.0))), Color(0.54, 0.54, 0.59).darkened(rng.randf() * 0.3))
	_box(Rect2(43, -194, 32, 6), Color(0.25, 0.25, 0.3))
	_fan(Vector2(59, -196), 14.0, 8.0, Color(1.0, 0.7, 0.35, 0.35), Color(1.0, 0.7, 0.35, 0.0), 14)
	_clump(Vector2(59, -196.5), 18.0, 5.0)
	# the roof, deep in snow: brightest along the ridge, a bluer band where it slopes away,
	# hanging over the eaves in soft lumps
	_quad(Vector2(-86, -158), Vector2(86, -158), Vector2(114, -90), Vector2(-114, -90), Color(1, 1, 1), Color(0.93, 0.96, 1.0), Color(0.58, 0.71, 0.93), Color(0.78, 0.87, 0.99))
	_quad(Vector2(-100, -124), Vector2(100, -124), Vector2(107, -108), Vector2(-107, -108), Color(0.45, 0.6, 0.9, 0.0), Color(0.45, 0.6, 0.9, 0.0), Color(0.45, 0.6, 0.9, 0.3), Color(0.45, 0.6, 0.9, 0.3))
	_fan(Vector2(0, -158), 86.0, 8.5, Color(1, 1, 1), Color(0.97, 0.985, 1.0))
	draw_line(Vector2(-84, -158.5), Vector2(84, -158.5), Color(1, 1, 1, 0.9), 2.0, true)
	_box(Rect2(-112, -92, 224, 7), Color(0.28, 0.16, 0.1), dark)
	var ex := -112.0
	while ex < 110.0:
		var er := rng.randf_range(7.0, 11.0)
		_clump(Vector2(ex + er, -92.0), er + 1.0, rng.randf_range(4.5, 6.5))
		ex += er * 1.7
	# icicles, clear at their tips, and the string of lamps along the eaves (ChristmasScene.gd lights them)
	var ix := -108.0
	while ix < 106.0:
		var ln := rng.randf_range(6.0, 20.0)
		_tri(Vector2(ix, -85.5), Vector2(ix + 4.6, -85.5), Vector2(ix + 2.3, -85.5 + ln), Color(0.92, 0.97, 1.0, 0.95), Color(0.8, 0.9, 1.0, 0.95), Color(0.75, 0.9, 1.0, 0.35))
		ix += rng.randf_range(6.0, 14.0)
	var wire := PoolVector2Array()
	for l in cabin_lights():
		wire.append(l[0] + Vector2(0, -3.0))
	draw_polyline(wire, Color(0.05, 0.1, 0.07), 1.2, true)
	for l in cabin_lights():
		var lc: Color = l[1]
		_ball(l[0], 2.6, lc.lightened(0.3), lc.darkened(0.45), 8)
	# the windows: firelight inside, something to see in each, shutters, a box of pine below
	for wx in [-56.0, 56.0]:
		for sd in [-1.0, 1.0]:
			var sh := Rect2(wx + sd * 23.0 - (9.0 if sd < 0 else 0.0), -70, 9, 42)
			_box(sh, Color(0.16, 0.44, 0.27), Color(0.08, 0.26, 0.16))
			for q in range(1, 5):
				draw_line(Vector2(sh.position.x + 1.0, -70.0 + q * 8.4), Vector2(sh.position.x + 8.0, -70.0 + q * 8.4), Color(0.05, 0.19, 0.11), 1.0)
		_box(Rect2(wx - 23.0, -72, 46, 46), dark)
		_quad(Vector2(wx - 20.0, -69), Vector2(wx + 20.0, -69), Vector2(wx + 20.0, -29), Vector2(wx - 20.0, -29), Color(1.0, 0.96, 0.7), Color(1.0, 0.9, 0.56), Color(1.0, 0.62, 0.24), Color(1.0, 0.7, 0.3))
		if wx < 0:
			# a little tree indoors, its own lights on
			for q in range(3):
				_tri(Vector2(wx - 4.0, -62.0 + q * 8.0), Vector2(wx + 5.0 + q * 2.5, -47.0 + q * 7.0), Vector2(wx - 13.0 - q * 2.5, -47.0 + q * 7.0), Color(0.1, 0.36, 0.2, 0.9))
			for q in range(6):
				draw_circle(Vector2(wx - 4.0 + rng.randf_range(-9.0, 9.0), rng.randf_range(-52.0, -34.0)), 1.2, BULBS[q % BULBS.size()])
			draw_circle(Vector2(wx - 4.0, -63.0), 1.8, Color(1.0, 0.9, 0.5))
		else:
			# the hearth: stones round a fire
			_box(Rect2(wx - 12.0, -50, 24, 21), Color(0.3, 0.2, 0.18, 0.9))
			_fan(Vector2(wx, -33.0), 9.0, 12.0, Color(1.0, 0.9, 0.5), Color(1.0, 0.45, 0.1, 0.9), 10)
			_box(Rect2(wx - 15.0, -53, 30, 3.5), Color(0.24, 0.14, 0.1))
		_tri(Vector2(wx - 20.0, -69), Vector2(wx - 10.0, -69), Vector2(wx - 20.0, -36), Color(0.75, 0.16, 0.16, 0.9), Color(0.6, 0.1, 0.12, 0.9), Color(0.6, 0.1, 0.12, 0.9))
		_tri(Vector2(wx + 20.0, -69), Vector2(wx + 10.0, -69), Vector2(wx + 20.0, -36), Color(0.75, 0.16, 0.16, 0.9), Color(0.6, 0.1, 0.12, 0.9), Color(0.6, 0.1, 0.12, 0.9))
		draw_line(Vector2(wx, -69), Vector2(wx, -29), dark, 2.4)
		draw_line(Vector2(wx - 20.0, -49), Vector2(wx + 20.0, -49), dark, 2.4)
		_fan(Vector2(wx - 20.0, -29), 9.0, 7.0, Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.0), 10)
		_fan(Vector2(wx + 20.0, -29), 9.0, 7.0, Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.0), 10)
		_box(Rect2(wx - 24.0, -26, 48, 8), Color(0.3, 0.17, 0.1), dark)
		for q in range(7):
			_ball(Vector2(wx - 21.0 + q * 7.0, -27.0), 4.2, Color(0.2, 0.58, 0.3), Color(0.04, 0.22, 0.11), 8)
		_tri(Vector2(wx, -24), Vector2(wx - 6.0, -28), Vector2(wx - 6.0, -20), Color(0.92, 0.16, 0.2))
		_tri(Vector2(wx, -24), Vector2(wx + 6.0, -28), Vector2(wx + 6.0, -20), Color(0.75, 0.1, 0.15))
		_clump(Vector2(wx, -31.5), 22.0, 3.0)
	# the porch: two posts, a little snowy roof with a garland, a step
	_quad(Vector2(-34, -70), Vector2(0, -98), Vector2(0, -90), Vector2(-28, -66), Color(0.3, 0.17, 0.1), Color(0.36, 0.21, 0.13), dark, dark)
	_quad(Vector2(34, -70), Vector2(0, -98), Vector2(0, -90), Vector2(28, -66), Color(0.22, 0.12, 0.08), Color(0.3, 0.17, 0.1), dark, dark)
	_quad(Vector2(-37, -72), Vector2(0, -103), Vector2(0, -96), Vector2(-33, -68), Color(0.95, 0.98, 1.0), Color(1, 1, 1), Color(0.86, 0.92, 1.0), Color(0.75, 0.84, 0.98))
	_quad(Vector2(37, -72), Vector2(0, -103), Vector2(0, -96), Vector2(33, -68), Color(0.78, 0.86, 0.98), Color(0.92, 0.96, 1.0), Color(0.7, 0.8, 0.96), Color(0.6, 0.72, 0.93))
	for sd in [-1.0, 1.0]:
		_quad(Vector2(sd * 28.0 - 2.5, -68), Vector2(sd * 28.0 + 2.5, -68), Vector2(sd * 28.0 + 2.5, 0), Vector2(sd * 28.0 - 2.5, 0), Color(0.42, 0.26, 0.16), dark, dark, Color(0.42, 0.26, 0.16))
		for q in range(6):
			var u := (q + 0.5) / 6.0
			_ball(Vector2(sd * 31.0 * (1.0 - u), -69.0 - 25.0 * u + 4.0), 3.0, Color(0.2, 0.58, 0.3), Color(0.04, 0.22, 0.11), 8)
			if q % 2 == 0:
				draw_circle(Vector2(sd * 31.0 * (1.0 - u), -69.0 - 25.0 * u + 6.0), 1.4, Color(0.92, 0.16, 0.2))
	_box(Rect2(-32, -2, 64, 5), Color(0.9, 0.95, 1.0), Color(0.66, 0.77, 0.94))
	# the door: planks, a small lit window, a wreath with a bow, a lantern beside it
	_box(Rect2(-17, -60, 34, 60), dark)
	_box(Rect2(-14, -57, 28, 57), Color(0.42, 0.21, 0.12), Color(0.27, 0.13, 0.08))
	for n in range(1, 4):
		draw_line(Vector2(-14.0 + n * 7.0, -57), Vector2(-14.0 + n * 7.0, 0), Color(0.2, 0.1, 0.06), 1.0)
	_box(Rect2(-7, -53, 14, 11), Color(1.0, 0.92, 0.6), Color(1.0, 0.68, 0.28))
	draw_line(Vector2(0, -53), Vector2(0, -42), dark, 1.2)
	_ball(Vector2(9, -22), 2.0, Color(1.0, 0.86, 0.4), Color(0.6, 0.42, 0.1), 10)
	for n in range(12):
		var wa := TAU * n / 12.0
		_ball(Vector2(0, -31) + Vector2(cos(wa), sin(wa)) * 7.5, 3.2, Color(0.2, 0.6, 0.3), Color(0.05, 0.25, 0.12), 8)
	_tri(Vector2(0, -24), Vector2(-6, -28), Vector2(-6, -20), Color(0.92, 0.16, 0.2))
	_tri(Vector2(0, -24), Vector2(6, -28), Vector2(6, -20), Color(0.75, 0.1, 0.15))
	_box(Rect2(34, -54, 8, 11), Color(0.1, 0.1, 0.12))
	_box(Rect2(35.5, -52.5, 5, 8), Color(1.0, 0.92, 0.6), Color(1.0, 0.7, 0.3))
	# snow drifted up against the walls
	_clump(Vector2(-72, 3), 46.0, 9.0)
	_clump(Vector2(70, 4), 36.0, 8.0)

# --- small things about the yard: a sled, a mailbox, two bushes with lamps in them, the
# North Pole's post -------------------------------------------------------------------
func _extras():
	# bushes, round under their snow
	for bx in [318.0, 470.0]:
		_at(Vector2(bx, ground(bx) + 30.0))
		_fan(Vector2(8, 1), 30.0, 4.0, SHADOW, SHADOW_0, 12)
		_ball(Vector2(-9, -9), 12.0, Color(0.12, 0.42, 0.24), Color(0.02, 0.14, 0.1), 14)
		_ball(Vector2(9, -10), 13.0, Color(0.12, 0.42, 0.24), Color(0.02, 0.14, 0.1), 14)
		_ball(Vector2(0, -15), 12.0, Color(0.14, 0.46, 0.26), Color(0.03, 0.16, 0.11), 14)
		_clump(Vector2(-1, -25.0), 13.0, 4.0)
		_clump(Vector2(-12, -17.0), 7.0, 3.0)
		_clump(Vector2(12, -19.0), 7.5, 3.0)
	# a wooden sled leaning by the cabin, red runners
	_at(Vector2(338.0, ground(338.0) + 12.0))
	_fan(Vector2(10, 2), 26.0, 4.0, SHADOW, SHADOW_0, 12)
	for n in range(3):
		_quad(Vector2(-10.0 + n * 6.0, -48), Vector2(-5.5 + n * 6.0, -48), Vector2(-0.5 + n * 6.0, -2), Vector2(-5.0 + n * 6.0, -2), Color(0.66, 0.44, 0.26), Color(0.5, 0.32, 0.18), Color(0.34, 0.2, 0.11), Color(0.46, 0.29, 0.16))
	draw_polyline(PoolVector2Array([Vector2(-13, -44), Vector2(-9, -54), Vector2(-3, -56)]), Color(0.86, 0.14, 0.18), 2.6, true)
	draw_polyline(PoolVector2Array([Vector2(8, -44), Vector2(12, -54), Vector2(18, -56)]), Color(0.86, 0.14, 0.18), 2.6, true)
	draw_line(Vector2(-13, -44), Vector2(-5, 0), Color(0.86, 0.14, 0.18), 2.6, true)
	draw_line(Vector2(8, -44), Vector2(16, 0), Color(0.7, 0.09, 0.13), 2.6, true)
	_clump(Vector2(3, -49.0), 9.0, 3.0)
	_clump(Vector2(6, 1.0), 16.0, 3.4)
	# a mailbox on its post, a letter for the North Pole sticking out
	_at(Vector2(196.0, ground(196.0) + 36.0))
	_fan(Vector2(8, 1), 18.0, 3.0, SHADOW, SHADOW_0, 10)
	_quad(Vector2(-2, -40), Vector2(2, -40), Vector2(2, 0), Vector2(-2, 0), Color(0.42, 0.27, 0.17), Color(0.2, 0.12, 0.08), Color(0.2, 0.12, 0.08), Color(0.42, 0.27, 0.17))
	_quad(Vector2(-12, -54), Vector2(12, -54), Vector2(12, -40), Vector2(-12, -40), Color(0.9, 0.2, 0.24), Color(0.74, 0.1, 0.15), Color(0.5, 0.06, 0.1), Color(0.66, 0.1, 0.14))
	_fan(Vector2(0, -54), 12.0, 6.0, Color(0.92, 0.22, 0.26), Color(0.8, 0.13, 0.18), 12)
	_box(Rect2(4, -52, 9, 6), Color(0.98, 0.98, 1.0), Color(0.82, 0.86, 0.95))
	draw_line(Vector2(12, -52), Vector2(12, -62), Color(0.2, 0.2, 0.24), 1.4)
	_tri(Vector2(12, -62), Vector2(19, -59.5), Vector2(12, -57), Color(1.0, 0.82, 0.3))
	_clump(Vector2(-1, -60.5), 13.0, 3.6)
	_clump(Vector2(0, 1.0), 10.0, 3.0)
	# the North Pole's post: red and white stripes, a gold ball on top
	_at(Vector2(668.0, ground(668.0) + 34.0))
	_fan(Vector2(10, 1), 22.0, 3.4, SHADOW, SHADOW_0, 10)
	for n in range(9):
		var y0 := -90.0 + n * 10.0
		var red: bool = n % 2 == 0
		_quad(Vector2(-4, y0), Vector2(4, y0 - 4.0), Vector2(4, y0 + 6.0), Vector2(-4, y0 + 10.0), Color(0.95, 0.2, 0.24) if red else Color(1, 1, 1), Color(0.7, 0.1, 0.14) if red else Color(0.78, 0.84, 0.95), Color(0.7, 0.1, 0.14) if red else Color(0.78, 0.84, 0.95), Color(0.95, 0.2, 0.24) if red else Color(1, 1, 1))
	_ball(Vector2(0, -98), 7.0, Color(1.0, 0.92, 0.6), Color(0.72, 0.48, 0.1), 14)
	_box(Rect2(4, -80, 34, 13), Color(0.5, 0.32, 0.18), Color(0.34, 0.2, 0.11))
	_tri(Vector2(38, -80), Vector2(46, -73.5), Vector2(38, -67), Color(0.42, 0.26, 0.15))
	draw_line(Vector2(9, -75.5), Vector2(31, -75.5), Color(1, 1, 1, 0.75), 1.4)
	draw_line(Vector2(9, -71.5), Vector2(25, -71.5), Color(1, 1, 1, 0.75), 1.4)
	_clump(Vector2(21, -81.0), 18.0, 3.2)
	_clump(Vector2(0, 1.0), 11.0, 3.0)

# --- a lamp post ---------------------------------------------------------------------
func _lamp(at: Vector2):
	_at(at)
	_fan(Vector2(0, 2), 86.0, 15.0, Color(1.0, 0.8, 0.4, 0.26), Color(1.0, 0.8, 0.4, 0.0))
	_fan(Vector2(16, 2), 30.0, 4.0, SHADOW, SHADOW_0)
	_box(Rect2(-5, -10, 10, 10), Color(0.1, 0.11, 0.14))
	_quad(Vector2(-2.4, -124), Vector2(2.4, -124), Vector2(2.4, -8), Vector2(-2.4, -8), Color(0.2, 0.22, 0.27), Color(0.07, 0.08, 0.11), Color(0.07, 0.08, 0.11), Color(0.2, 0.22, 0.27))
	_box(Rect2(-9, -127, 18, 4), Color(0.1, 0.11, 0.14))
	_quad(Vector2(-7, -127), Vector2(7, -127), Vector2(10, -150), Vector2(-10, -150), Color(1.0, 0.75, 0.32), Color(1.0, 0.75, 0.32), Color(1.0, 0.95, 0.7), Color(1.0, 0.95, 0.7))
	draw_line(Vector2(0, -127), Vector2(0, -150), Color(0.1, 0.11, 0.14), 1.4)
	draw_line(Vector2(-7, -127), Vector2(-10, -150), Color(0.1, 0.11, 0.14), 1.6, true)
	draw_line(Vector2(7, -127), Vector2(10, -150), Color(0.1, 0.11, 0.14), 1.6, true)
	_tri(Vector2(-13, -150), Vector2(13, -150), Vector2(0, -161), Color(0.1, 0.11, 0.14))
	_clump(Vector2(0, -156.0), 12.0, 5.0)
	_clump(Vector2(0, 1.0), 13.0, 4.0)
	# a wreath of pine and a bow half-way up
	for i in range(8):
		var a := TAU * i / 8.0
		_ball(Vector2(0, -96) + Vector2(cos(a), sin(a)) * 6.0, 2.8, Color(0.2, 0.6, 0.3), Color(0.05, 0.25, 0.12), 8)
	_tri(Vector2(0, -90), Vector2(-5, -93), Vector2(-5, -87), Color(0.92, 0.16, 0.2))
	_tri(Vector2(0, -90), Vector2(5, -93), Vector2(5, -87), Color(0.75, 0.1, 0.15))

# --- the snowman ---------------------------------------------------------------------
func _snowman(at: Vector2):
	_at(at)
	_fan(Vector2(26, 0), 54.0, 8.0, SHADOW, SHADOW_0)
	var stick := Color(0.3, 0.18, 0.1)
	draw_line(Vector2(-17, -74), Vector2(-48, -94), stick, 2.6, true)
	draw_line(Vector2(-38, -88), Vector2(-45, -102), stick, 2.0, true)
	draw_line(Vector2(-41, -90), Vector2(-52, -88), stick, 2.0, true)
	draw_line(Vector2(17, -74), Vector2(48, -96), stick, 2.6, true)
	draw_line(Vector2(39, -90), Vector2(50, -88), stick, 2.0, true)
	draw_line(Vector2(42, -92), Vector2(44, -104), stick, 2.0, true)
	var light := Color(1, 1, 1)
	var shade := Color(0.56, 0.68, 0.9)
	_ball(Vector2(0, -28), 30.0, light, shade)
	_ball(Vector2(0, -70), 22.0, light, shade)
	_ball(Vector2(0, -103), 16.0, light, shade)
	# coal buttons, eyes and smile; a carrot
	for i in range(3):
		_ball(Vector2(1, -78.0 + i * 11.0), 2.4, Color(0.25, 0.25, 0.3), Color(0.03, 0.03, 0.05), 10)
	_ball(Vector2(-5.5, -107), 2.1, Color(0.25, 0.25, 0.3), Color(0.03, 0.03, 0.05), 10)
	_ball(Vector2(5.5, -107), 2.1, Color(0.25, 0.25, 0.3), Color(0.03, 0.03, 0.05), 10)
	for i in range(5):
		draw_circle(Vector2(-7.0 + i * 3.5, -95.0 + 2.4 * sin(i * PI / 4.0)), 1.1, Color(0.05, 0.05, 0.08))
	_tri(Vector2(0, -104), Vector2(0, -98.5), Vector2(18, -99.5), Color(1.0, 0.62, 0.2), Color(0.85, 0.4, 0.08), Color(1.0, 0.5, 0.12))
	# a striped scarf
	_box(Rect2(-16, -93, 32, 8), Color(0.92, 0.18, 0.22), Color(0.68, 0.08, 0.14))
	_box(Rect2(7, -89, 9, 24), Color(0.86, 0.14, 0.18), Color(0.62, 0.07, 0.12))
	for i in range(4):
		_box(Rect2(-12.0 + i * 8.0, -93, 3, 8), Color(0.97, 0.97, 1.0, 0.9))
	_box(Rect2(7, -71, 9, 3), Color(0.97, 0.97, 1.0))
	# a top hat, snow on its brim
	_box(Rect2(-18, -120, 36, 4.5), Color(0.1, 0.1, 0.14), Color(0.03, 0.03, 0.05))
	_quad(Vector2(-11.5, -143), Vector2(11.5, -143), Vector2(11.5, -119), Vector2(-11.5, -119), Color(0.16, 0.16, 0.2), Color(0.04, 0.04, 0.06), Color(0.04, 0.04, 0.06), Color(0.16, 0.16, 0.2))
	_box(Rect2(-11.5, -126, 23, 5.5), Color(0.9, 0.18, 0.22), Color(0.66, 0.08, 0.13))
	_tri(Vector2(6, -126), Vector2(9, -134), Vector2(8, -126), Color(0.2, 0.6, 0.3))
	_clump(Vector2(-1, -144.0), 11.0, 3.2)
	_clump(Vector2(0, 0.0), 30.0, 5.0)

# --- the Christmas tree --------------------------------------------------------------
func _tree(at: Vector2):
	_at(at)
	var rng := RandomNumberGenerator.new()
	rng.seed = 24
	_fan(Vector2(36, 0), 150.0, 14.0, SHADOW, SHADOW_0)
	_box(Rect2(-11, -TREE_H * 0.06, 22, TREE_H * 0.06 + 2.0), Color(0.3, 0.18, 0.11), Color(0.16, 0.09, 0.06))
	var balls := [Color(0.95, 0.16, 0.22), Color(1.0, 0.8, 0.3), Color(0.3, 0.58, 1.0), Color(0.93, 0.95, 1.0), Color(0.75, 0.3, 0.9)]
	for i in range(TREE_TIERS - 1, -1, -1):
		var t: Array = tier(i)
		var top: float = t[0]
		var bot: float = t[1]
		var half: float = t[2]
		var lit := Color(0.12, 0.5, 0.26)
		var mid := Color(0.06, 0.34, 0.2)
		var dark := Color(0.02, 0.15, 0.12)
		_tri(Vector2(0, top), Vector2(half, bot - 10.0), Vector2(-half, bot - 10.0), mid, dark, lit)
		_fringe(-half, 0.0, bot - 10.0, 12.0, 3 + i / 2, lit.linear_interpolate(mid, 0.35), mid)
		_fringe(0.0, half, bot - 10.0, 12.0, 3 + i / 2, mid.linear_interpolate(dark, 0.6), dark)
		# shade under the bough above
		if i > 0:
			_quad(Vector2(-half * 0.55, top + (bot - top) * 0.36), Vector2(half * 0.55, top + (bot - top) * 0.36), Vector2(half * 0.75, top + (bot - top) * 0.62), Vector2(-half * 0.75, top + (bot - top) * 0.62), Color(0.0, 0.06, 0.06, 0.4), Color(0.0, 0.06, 0.06, 0.4), Color(0.0, 0.06, 0.06, 0.0), Color(0.0, 0.06, 0.06, 0.0))
		# a little snow on its shoulders
		var tip := Vector2(0, top)
		var l := Vector2(-half, bot - 10.0)
		var r := Vector2(half, bot - 10.0)
		_drift(tip.linear_interpolate(l, 0.62) + Vector2(half * 0.08, 1.0), tip.linear_interpolate(l, 0.9) + Vector2(half * 0.14, 2.0), 3.4, Color(0.97, 0.99, 1.0), Color(0.68, 0.79, 0.95))
		_drift(tip.linear_interpolate(r, 0.66) + Vector2(-half * 0.08, 1.0), tip.linear_interpolate(r, 0.86) + Vector2(-half * 0.12, 2.0), 2.6, Color(0.74, 0.83, 0.97), Color(0.56, 0.68, 0.9))
		if i == 0:
			continue
		# a gold garland sagging across it, baubles hanging under
		var gy: float = lerp(top, bot, 0.68)
		var gw: float = half * 0.66
		var wire := PoolVector2Array()
		for j in range(15):
			var u := j / 14.0
			wire.append(Vector2(lerp(-gw, gw, u), gy + 10.0 * 4.0 * u * (1.0 - u)))
		draw_polyline(wire, Color(0.55, 0.36, 0.08, 0.9), 3.4, true)
		draw_polyline(wire, Color(1.0, 0.84, 0.36), 1.8, true)
		for j in range(i + 1):
			var u: float = (j + 0.5) / float(i + 1) + rng.randf_range(-0.05, 0.05)
			var p := Vector2(lerp(-gw, gw, u), gy + 10.0 * 4.0 * u * (1.0 - u) + 10.0)
			var col: Color = balls[(i + j * 2) % balls.size()]
			draw_line(p + Vector2(0, -9), p + Vector2(0, -5), Color(0.9, 0.8, 0.5), 1.0)
			_ball(p, 6.0, col.lightened(0.35), col.darkened(0.55), 14)
			draw_circle(p + Vector2(-2.0, -2.2), 1.5, Color(1, 1, 1, 0.85))
	# the star
	var star := Vector2(0, -TREE_H - 9.0)
	_fan(star, 30.0, 30.0, Color(1.0, 0.86, 0.4, 0.4), Color(1.0, 0.86, 0.4, 0.0))
	var pts := _star(star, 18.0, 7.5)
	for i in range(10):
		_tri(star, pts[i], pts[(i + 1) % 10], Color(1.0, 0.98, 0.8), Color(1.0, 0.8, 0.28) if i % 2 == 0 else Color(0.9, 0.62, 0.12), Color(0.9, 0.62, 0.12) if i % 2 == 0 else Color(1.0, 0.8, 0.28))

func _star(mid: Vector2, outer: float, inner: float) -> Array:
	var pts := []
	for i in range(10):
		var a := -PI / 2.0 + i * PI / 5.0
		pts.append(mid + Vector2(cos(a), sin(a)) * (outer if i % 2 == 0 else inner))
	return pts

func _presents(at: Vector2):
	_at(at)
	# [x, width, height, paper, ribbon]
	var boxes := [
		[-112.0, 46.0, 36.0, Color(0.86, 0.15, 0.2), Color(1.0, 0.86, 0.38)],
		[-60.0, 30.0, 24.0, Color(0.18, 0.52, 0.9), Color(0.96, 0.98, 1.0)],
		[30.0, 38.0, 42.0, Color(0.14, 0.6, 0.32), Color(0.92, 0.16, 0.2)],
		[72.0, 48.0, 28.0, Color(0.98, 0.76, 0.26), Color(0.78, 0.12, 0.18)],
		[124.0, 26.0, 22.0, Color(0.62, 0.26, 0.78), Color(1.0, 0.86, 0.38)],
	]
	_clump(Vector2(14, 3), 164.0, 8.0)
	for b in boxes:
		var x: float = b[0]
		var w: float = b[1]
		var h: float = b[2]
		var paper: Color = b[3]
		var ribbon: Color = b[4]
		_fan(Vector2(x + w * 0.8, 0), w * 0.8, 4.0, SHADOW, SHADOW_0, 12)
		_quad(Vector2(x, -h), Vector2(x + w, -h), Vector2(x + w, 0), Vector2(x, 0), paper.lightened(0.18), paper.darkened(0.1), paper.darkened(0.45), paper.darkened(0.15))
		_box(Rect2(x + w * 0.42, -h, w * 0.15, h), ribbon, ribbon.darkened(0.3))
		_box(Rect2(x, -h * 0.6, w, h * 0.15), ribbon, ribbon.darkened(0.2))
		var top := Vector2(x + w * 0.495, -h)
		_tri(top, top + Vector2(-11, -10), top + Vector2(-12, -1), ribbon, ribbon.lightened(0.2), ribbon.darkened(0.2))
		_tri(top, top + Vector2(11, -10), top + Vector2(12, -1), ribbon.darkened(0.1), ribbon, ribbon.darkened(0.35))
		_ball(top + Vector2(0, -1), 2.6, ribbon.lightened(0.2), ribbon.darkened(0.3), 8)
		_fan(Vector2(x + w * 0.5, -h - 0.5), w * 0.52, 2.2, Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.5), 12)

# --- a fence with lights, right of the tree ---------------------------------------
func _fence():
	_at(Vector2())
	var posts: Array = fence_posts(wref)
	if posts.size() < 2:
		return
	var wood := Color(0.36, 0.22, 0.14)
	var wood_d := Color(0.2, 0.11, 0.07)
	for i in range(posts.size() - 1):
		var a := Vector2(posts[i], ground(posts[i]) + 12.0)
		var b := Vector2(posts[i + 1], ground(posts[i + 1]) + 12.0)
		for rail in [-34.0, -18.0]:
			_quad(a + Vector2(0, rail - 2.5), b + Vector2(0, rail - 2.5), b + Vector2(0, rail + 2.5), a + Vector2(0, rail + 2.5), wood, wood, wood_d, wood_d)
			draw_line(a + Vector2(0, rail - 3.0), b + Vector2(0, rail - 3.0), Color(0.95, 0.98, 1.0), 2.0, true)
		# the wire between the posts, a small lamp at each third (ChristmasScene.gd lights them)
		var wire := PoolVector2Array()
		for j in range(9):
			var u := j / 8.0
			wire.append(a.linear_interpolate(b, u) + Vector2(0, -42.0 + 9.0 * 4.0 * u * (1.0 - u)))
		draw_polyline(wire, Color(0.05, 0.1, 0.08), 1.4, true)
	for x in posts:
		var p := Vector2(x, ground(x) + 12.0)
		_fan(p + Vector2(8, 1), 16.0, 3.0, SHADOW, SHADOW_0, 10)
		_quad(p + Vector2(-4, -46), p + Vector2(4, -46), p + Vector2(4, 0), p + Vector2(-4, 0), wood.lightened(0.12), wood_d, wood_d, wood)
		_clump(p + Vector2(0, -47.0), 6.5, 3.4)
		_clump(p + Vector2(0, 1.0), 9.0, 3.0)

# the fence's lamps: [place, colour, phase]
static func fence_lights(width: float) -> Array:
	var out := []
	var posts: Array = fence_posts(width)
	var n := 0
	for i in range(posts.size() - 1):
		var a := Vector2(posts[i], ground(posts[i]) + 12.0)
		var b := Vector2(posts[i + 1], ground(posts[i + 1]) + 12.0)
		for u in [0.2, 0.5, 0.8]:
			out.append([a.linear_interpolate(b, u) + Vector2(0, -39.0 + 9.0 * 4.0 * u * (1.0 - u)), BULBS[n % BULBS.size()], n * 1.7])
			n += 1
	return out

# footprints in the snow, from the cabin's door to the snowman
func _footprints():
	_at(Vector2())
	var from := cabin_at() + Vector2(4, 18)
	var to := snowman_at() + Vector2(-40, 18)
	for i in range(9):
		var u := (i + 0.5) / 9.0
		var p := from.linear_interpolate(to, u) + Vector2(0, 16.0 * sin(u * PI) + (4.0 if i % 2 == 0 else -4.0))
		_fan(p, 5.5, 2.6, Color(0.2, 0.32, 0.56, 0.55), Color(0.2, 0.32, 0.56, 0.0), 10)
