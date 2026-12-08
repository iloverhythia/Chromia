extends Control

# The Christmas menu's background (Seasonal.gd puts it in, just in front of
# the menu's usual background and behind everything else).
#
# Nearly all of it holds still, so it is worked out ONCE and kept as a
# picture: the night (assets/shaders/winter_bake.shader: sky, moon,
# mountains, a frozen lake, snow) with the scenery painted over it
# (ChristmasPainter.gd: cabin, tree, snowman ...). It is painted at twice the
# screen's size and shown at half, which smooths every edge. A second, plain
# picture says where the sky, the ice and the stars are.
#
# The northern lights move, but slowly and softly: they are a third, small
# picture (winter_aurora.shader) redrawn 30 times a second.
#
# Each frame then costs next to nothing, however fast the menu runs:
# winter_live.shader lays the three pictures together (the lights over the
# open sky and mirrored in the ice, the stars twinkling); on top come a
# handful of soft dots (the lights on the tree and the fence,
# the fire's glow in the windows, the lamp, smoke) and, now and then, Santa's
# sleigh. The lights follow the menu's music (Seasonal.gd listens).

const Painter = preload("res://scripts/ui/menu/ChristmasPainter.gd")
const NIGHT := Color(0.02, 0.03, 0.08, 0.95)
const SANTA_EVERY := 55.0
const SANTA_FLIGHT := 11.0
const MAX_BAKE := 4096.0
const AURORA_FPS := 30.0
const DIM := 0.62    # the whole background at this strength: the menu in front must stay easy to read

var _t := 0.0
var _k := 1.0        # screen pixels per picture pixel (the picture is 720 high)
var _wref := 1280.0
var _light := false  # headsets and phones: the picture at the screen's own size, two curtains of light
var _vp_night: Viewport
var _vp_masks: Viewport
var _vp_aurora: Viewport
var _aurora_mat: ShaderMaterial
var _aurora_wait := 0.0
var _show: ColorRect
var _mat: ShaderMaterial
var _live: Control   # smoke, the lights' bright centres, the sleigh
var _glow: Control   # light: added to what is behind it
var _tree_lights := []
var _fence_lights := []
var _cabin_lights := []
var _bush_lights := []
var _rebake := 0.0
var _keep_in := 0    # frames until the pictures just painted are taken out of their viewports
var _keep_as := ""
# The pictures, kept from one visit of the menu to the next (painting them takes a moment;
# coming back from a song must not). One size's worth: "width x height" -> [night, masks].
const _KEPT := {}
var _seasonal = null
var _soft: Texture
var _disc: Texture

func _ready():
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_margins_preset(PRESET_WIDE)
	_seasonal = load("res://scripts/ui/menu/Seasonal.gd")
	_light = Rhythia.vr or Rhythia.device("mobile")
	_soft = _seasonal.dot_texture("soft")
	_disc = _seasonal.dot_texture("disc")
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://assets/shaders/winter_live.shader")
	_aurora()
	_show = ColorRect.new()
	_show.mouse_filter = MOUSE_FILTER_IGNORE
	_show.set_anchors_and_margins_preset(PRESET_WIDE)
	_show.color = Color(0.02, 0.03, 0.08)
	_show.material = _mat
	add_child(_show)
	_mat.set_shader_param("dim", DIM)
	_glow = _layer("_draw_glow")
	_glow.modulate = Color(DIM, DIM, DIM)
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = add
	_live = _layer("_draw_live")
	_live.modulate = Color(DIM, DIM, DIM)
	_tree_lights = Painter.tree_lights()
	_cabin_lights = Painter.cabin_lights()
	_bush_lights = Painter.bush_lights()
	_logo(true)
	connect("resized", self, "_resized")
	Rhythia.connect("wave_menu_changed", self, "_on_setting")
	_resized()
	_rebake = 0.0
	_bake()

func _layer(method: String) -> Control:
	var c := Control.new()
	c.mouse_filter = MOUSE_FILTER_IGNORE
	c.set_anchors_and_margins_preset(PRESET_WIDE)
	add_child(c)
	c.connect("draw", self, method)
	return c

# the northern lights' own small picture (the sky's part of the menu, a third of its size)
func _aurora():
	_vp_aurora = Viewport.new()
	_vp_aurora.disable_3d = true
	_vp_aurora.usage = Viewport.USAGE_2D
	_vp_aurora.hdr = false
	_vp_aurora.transparent_bg = false
	_vp_aurora.render_target_v_flip = true
	_vp_aurora.render_target_update_mode = Viewport.UPDATE_ONCE
	_vp_aurora.size = Vector2(64, 64)
	add_child(_vp_aurora)
	var sky := ColorRect.new()
	sky.name = "Sky"
	_aurora_mat = ShaderMaterial.new()
	_aurora_mat.shader = load("res://assets/shaders/winter_aurora.shader")
	_aurora_mat.set_shader_param("detail", 0.0 if _light else 1.0)
	sky.material = _aurora_mat
	_vp_aurora.add_child(sky)
	_vp_aurora.get_texture().flags = Texture.FLAG_FILTER
	_mat.set_shader_param("aurora", _vp_aurora.get_texture())

# a picture worked out only when asked (_bake): the night's shader, the scenery over it
func _bake_viewport(shader: Shader, mode: float, tint: Color) -> Viewport:
	var vp := Viewport.new()
	vp.disable_3d = true
	vp.usage = Viewport.USAGE_2D
	vp.hdr = false
	vp.transparent_bg = false
	vp.render_target_v_flip = true
	vp.render_target_update_mode = Viewport.UPDATE_DISABLED
	vp.size = Vector2(16, 16)
	add_child(vp)
	var night := ColorRect.new()
	night.name = "Night"
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_param("mode", mode)
	night.material = m
	vp.add_child(night)
	var scenery = Painter.new()
	scenery.name = "Scenery"
	scenery.modulate = tint
	vp.add_child(scenery)
	vp.get_texture().flags = Texture.FLAG_FILTER
	return vp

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
	_k = max(0.1, rect_size.y / Painter.REF_H)
	_wref = rect_size.x / _k
	_fence_lights = Painter.fence_lights(_wref)
	if rect_size.y > 0:
		_mat.set_shader_param("aspect", rect_size.x / rect_size.y)
		_aurora_mat.set_shader_param("aspect", rect_size.x / rect_size.y)
		var part := 4.0 if _light else 3.0
		var sz := Vector2(clamp(ceil(rect_size.x / part), 64, 1024), clamp(ceil(rect_size.y * 0.705 / part), 32, 512))
		_vp_aurora.size = sz
		_vp_aurora.get_node("Sky").rect_size = sz
	_rebake = 0.3 # (once the window has stopped changing size)

# The pictures for the size the menu is now: the ones kept from last time, or painted afresh.
# The night at twice that size (never beyond what a graphics card is sure to hold), the
# plain one at the menu's own size.
func _bake():
	var sz := rect_size.floor()
	if sz.x < 16 or sz.y < 16:
		_rebake = 0.3
		return
	var key := "%dx%d/%d" % [int(sz.x), int(sz.y), int(_light)]
	if _KEPT.has(key):
		_use(_KEPT[key][0], _KEPT[key][1])
		return
	if _vp_night == null:
		var bake: Shader = load("res://assets/shaders/winter_bake.shader")
		_vp_night = _bake_viewport(bake, 0.0, Color(1, 1, 1))
		_vp_masks = _bake_viewport(bake, 1.0, Color(0, 0, 0)) # (the scenery in black: no sky, ice or stars where it stands)
	var twice: float = 1.0 if _light else min(2.0, min(MAX_BAKE / sz.x, MAX_BAKE / sz.y))
	# (in the trail: a start that ends here says how far the painting got)
	Rhythia.trail("christmas menu: painting the scenery for %d x %d%s" % [int(sz.x), int(sz.y), " (light)" if _light else ""])
	_size_viewport(_vp_night, (sz * max(1.0, twice)).floor())
	_size_viewport(_vp_masks, sz)
	_use(_vp_night.get_texture(), _vp_masks.get_texture())
	_keep_as = key
	_keep_in = 3

func _use(night: Texture, masks: Texture):
	_mat.set_shader_param("night", night)
	_mat.set_shader_param("masks", masks)

# Once painted, the pictures are taken out of their viewports as plain textures and the
# viewports go: nothing is left that could be worked out again by accident.
func _keep():
	if _vp_night == null:
		return
	Rhythia.trail("christmas menu: scenery painted, taking the pictures out")
	var night_img: Image = _vp_night.get_texture().get_data()
	var masks_img: Image = _vp_masks.get_texture().get_data()
	if night_img == null or masks_img == null or night_img.is_empty() or masks_img.is_empty():
		return
	night_img.convert(Image.FORMAT_RGB8)
	masks_img.convert(Image.FORMAT_RGB8)
	var night := ImageTexture.new()
	night.create_from_image(night_img, Texture.FLAG_FILTER)
	var masks := ImageTexture.new()
	masks.create_from_image(masks_img, Texture.FLAG_FILTER)
	_KEPT.clear()
	_KEPT[_keep_as] = [night, masks]
	_use(night, masks)
	_vp_night.queue_free()
	_vp_masks.queue_free()
	_vp_night = null
	_vp_masks = null
	Rhythia.trail("christmas menu: pictures kept")

func _size_viewport(vp: Viewport, sz: Vector2):
	vp.size = sz
	var night: ColorRect = vp.get_node("Night")
	night.rect_size = sz
	night.material.set_shader_param("aspect", sz.x / sz.y)
	var scenery: Control = vp.get_node("Scenery")
	scenery.rect_size = sz
	scenery.update()
	vp.render_target_update_mode = Viewport.UPDATE_ONCE

func _process(delta):
	if _rebake > 0.0:
		_rebake -= delta
		if _rebake <= 0.0:
			_bake()
	elif _keep_in > 0:
		_keep_in -= 1
		if _keep_in == 0:
			_keep()
	if not is_visible_in_tree():
		return
	_t += delta
	_aurora_wait += delta
	if _aurora_wait >= 1.0 / AURORA_FPS:
		_aurora_wait = fmod(_aurora_wait, 1.0 / AURORA_FPS)
		_vp_aurora.render_target_update_mode = Viewport.UPDATE_ONCE
	_mat.set_shader_param("beat", _seasonal.get_beat())
	_glow.update()
	_live.update()

# draw at "at" (in the picture), in picture pixels
func _origin(c: Control, at: Vector2):
	c.draw_set_transform(at * _k, 0.0, Vector2(_k, _k))

func _dot(c: Control, tex: Texture, p: Vector2, r: float, col: Color):
	c.draw_texture_rect(tex, Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), false, col)

# --- light (added to what is behind it) ------------------------------------------------
func _draw_glow():
	var c := _glow
	var beat: float = _seasonal.get_beat()
	# the fire's light in the windows and on the snow before them, the lantern by the door
	c.draw_set_transform(Painter.cabin_at() * _k, 0.0, Vector2(_k, _k) * Painter.CABIN_S)
	var fire: float = 0.72 + 0.14 * sin(_t * 7.3) + 0.09 * sin(_t * 12.1 + 1.0) + 0.05 * sin(_t * 23.0)
	for wx in [-56.0, 56.0]:
		_dot(c, _soft, Vector2(wx, -49.0), 60.0, Color(1.0, 0.62, 0.22, 0.3 * fire))
		_dot(c, _soft, Vector2(wx, 28.0), 64.0, Color(1.0, 0.62, 0.22, 0.16 * fire))
	_dot(c, _soft, Vector2(38.0, -48.0), 26.0, Color(1.0, 0.75, 0.35, 0.45 * (0.8 + 0.2 * sin(_t * 9.0 + 2.0))))
	_dot(c, _soft, Vector2(0.0, -47.0), 18.0, Color(1.0, 0.75, 0.35, 0.3 * fire))
	# the lamps along its eaves, each in its own time
	for l in _cabin_lights:
		var col: Color = l[1]
		var tw: float = clamp(0.55 + 0.4 * sin(_t * 1.7 + l[2]) + beat * 0.6, 0.15, 1.0)
		_dot(c, _soft, l[0], 11.0, Color(col.r, col.g, col.b, 0.6 * tw))
	# the lamp post
	_origin(c, Painter.lamp_at())
	var lamp: float = 0.88 + 0.07 * sin(_t * 5.1) + 0.05 * sin(_t * 13.0)
	_dot(c, _soft, Vector2(0, -139.0), 90.0, Color(1.0, 0.72, 0.3, 0.38 * lamp))
	_dot(c, _soft, Vector2(0, -139.0), 30.0, Color(1.0, 0.85, 0.5, 0.6 * lamp))
	_dot(c, _soft, Vector2(0, 4.0), 80.0, Color(1.0, 0.7, 0.3, 0.12 * lamp))
	# the tree's lights and its star
	_origin(c, Painter.tree_at())
	for l in _tree_lights:
		var col: Color = l[1]
		var tw: float = clamp(0.5 + 0.45 * sin(_t * 1.9 + l[2]) + beat * 0.7, 0.15, 1.0)
		_dot(c, _soft, l[0], 15.0 + 5.0 * beat, Color(col.r, col.g, col.b, 0.55 * tw))
	var star := Vector2(0, -Painter.TREE_H - 9.0)
	var shine: float = 0.6 + 0.25 * sin(_t * 2.3) + 0.5 * beat
	_dot(c, _soft, star, 58.0 + 14.0 * beat, Color(1.0, 0.8, 0.35, 0.3 * shine))
	_dot(c, _soft, star, 22.0, Color(1.0, 0.92, 0.6, 0.5 * shine))
	for i in range(4):
		var d := Vector2(1, 0).rotated(i * PI / 2.0)
		c.draw_line(star + d * 13.0, star + d * (26.0 + 16.0 * shine), Color(1.0, 0.9, 0.55, 0.5 * shine), 1.5, true)
	# the fence's lamps
	_origin(c, Vector2())
	for l in _fence_lights:
		var col: Color = l[1]
		var tw: float = clamp(0.55 + 0.4 * sin(_t * 1.5 + l[2]) + beat * 0.6, 0.15, 1.0)
		_dot(c, _soft, l[0], 12.0, Color(col.r, col.g, col.b, 0.6 * tw))
	for l in _bush_lights:
		var col: Color = l[1]
		var tw: float = clamp(0.5 + 0.45 * sin(_t * 2.1 + l[2]) + beat * 0.6, 0.1, 1.0)
		_dot(c, _soft, l[0], 9.0, Color(col.r, col.g, col.b, 0.65 * tw))
		_dot(c, _disc, l[0], 1.6, Color(col.r, col.g, col.b, 0.9).lightened(0.4 * tw))
	c.draw_set_transform(Vector2(), 0.0, Vector2(1, 1))

# --- what moves ------------------------------------------------------------------------
func _draw_live():
	var c := _live
	var beat: float = _seasonal.get_beat()
	_santa(c)
	# smoke from the chimney
	_origin(c, Painter.cabin_at() + Vector2(59.0, -198.0) * Painter.CABIN_S)
	for i in range(10):
		var ph := fmod(_t * 0.09 + i / 10.0, 1.0)
		var p := Vector2(34.0 * ph * ph + sin(ph * 5.0 + i * 2.0) * 8.0 * ph, -140.0 * ph)
		var a: float = (1.0 - ph) * min(1.0, ph * 8.0)
		_dot(c, _soft, p, 16.0 + 46.0 * ph, Color(0.95, 0.97, 1.0, 0.85 * a))
		_dot(c, _soft, p + Vector2(7.0, -5.0) * (0.4 + ph), 12.0 + 34.0 * ph, Color(0.95, 0.97, 1.0, 0.7 * a))
	# the bright centres of the tree's and the fence's lamps
	_origin(c, Painter.tree_at())
	for l in _tree_lights:
		var col: Color = l[1]
		var tw: float = clamp(0.5 + 0.45 * sin(_t * 1.9 + l[2]) + beat * 0.7, 0.15, 1.0)
		_dot(c, _disc, l[0], 3.3, col.lightened(0.15 + 0.5 * tw))
	_origin(c, Vector2())
	for l in _fence_lights:
		var col: Color = l[1]
		_dot(c, _disc, l[0], 2.8, col.lightened(0.3))
	c.draw_set_transform(Vector2(), 0.0, Vector2(1, 1))

func _ellipse(c: Control, mid: Vector2, rx: float, ry: float, col: Color):
	var pts := PoolVector2Array()
	for i in range(16):
		var a := TAU * i / 16.0
		pts.append(mid + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_colored_polygon(pts, col)

# Santa's sleigh, drawn by reindeer in pairs with Rudolph in front, going from one side of
# the sky to the other every so often (the first time soon after the menu opens): a red
# sleigh on gold runners, Santa at the reins, a sack of presents behind him, a trail of
# gold sparks. Drawn in the moon's cold light: lit along the top, dark underneath.
const DEER := Color(0.42, 0.28, 0.17)
const DEER_DARK := Color(0.16, 0.1, 0.07)
const SLEIGH_RED := Color(0.78, 0.1, 0.14)
const SLEIGH_GOLD := Color(1.0, 0.8, 0.32)
func _santa(c: Control):
	var u := fmod(_t + SANTA_EVERY - 5.0, SANTA_EVERY) / SANTA_FLIGHT
	if u >= 1.0:
		return
	var at := Vector2(lerp(-300.0, _wref + 300.0, u), 190.0 - 75.0 * sin(u * PI) + 6.0 * sin(_t * 2.0))
	c.draw_set_transform(at * _k, -0.07 - 0.1 * cos(u * PI), Vector2(_k, _k) * 1.2)
	# the trail: soft gold dust, and stars that wink out
	for j in range(16):
		var a := 1.0 - j / 16.0
		var p := Vector2(-46.0 - j * 12.0, 9.0 + 6.0 * sin(_t * 5.0 + j * 1.3) - j * 0.8)
		var tw: float = 0.55 + 0.45 * sin(_t * 9.0 + j * 2.1)
		_dot(c, _soft, p, 5.0 + 9.0 * a, Color(1.0, 0.86, 0.45, a * tw))
		if j % 3 == 0:
			_spark(c, p + Vector2(4.0, -6.0 * tw), 3.0 + 5.0 * a * tw, Color(1.0, 0.97, 0.8, min(1.0, 1.4 * a * tw)))
	# the team: three pairs (the far one of each pair a little behind and darker), Rudolph leading
	var lead := Vector2(190.0, -16.0)
	c.draw_polyline(PoolVector2Array([Vector2(20, -13), Vector2(60, -9), Vector2(100, -12), Vector2(140, -12), lead + Vector2(-6, 2)]), Color(0.3, 0.16, 0.08), 1.2, true)
	for i in range(3):
		var x := 62.0 + i * 42.0
		_reindeer(c, Vector2(x + 7.0, -13.0), i * 1.1 + 0.6, 0.86, 0.55, false)
		_reindeer(c, Vector2(x, -8.0), i * 1.1, 1.0, 1.0, false)
	_reindeer(c, lead, 3.6, 1.0, 1.0, true)
	# the sleigh: runners with a curl in front, a red body with gold trim
	var run := PoolVector2Array()
	for j in range(9):
		var a := -PI * 0.5 + j * PI * 0.16
		run.append(Vector2(26.0 + cos(a) * 7.0, 5.0 + sin(a) * 7.0))
	c.draw_polyline(PoolVector2Array([Vector2(-36, 12), Vector2(26, 12)]), SLEIGH_GOLD, 2.2, true)
	c.draw_polyline(run, SLEIGH_GOLD, 2.0, true)
	c.draw_line(Vector2(-22, 4), Vector2(-22, 12), SLEIGH_GOLD.darkened(0.3), 1.6)
	c.draw_line(Vector2(10, 4), Vector2(10, 12), SLEIGH_GOLD.darkened(0.3), 1.6)
	# the sack behind Santa, presents sticking out of it
	c.draw_rect(Rect2(-33, -34, 7, 7), Color(0.2, 0.55, 0.9))
	c.draw_rect(Rect2(-25, -37, 8, 8), Color(0.95, 0.75, 0.25))
	c.draw_line(Vector2(-21, -37), Vector2(-21, -29), Color(0.8, 0.15, 0.2), 1.4)
	_ellipse(c, Vector2(-25, -19), 12.0, 11.0, Color(0.36, 0.22, 0.12))
	_ellipse(c, Vector2(-27, -22), 8.0, 6.5, Color(0.5, 0.33, 0.19))
	c.draw_polygon(PoolVector2Array([Vector2(-34, 5), Vector2(-39, -20), Vector2(-33, -24), Vector2(-27, -8), Vector2(6, -8), Vector2(14, -20), Vector2(24, -18), Vector2(21, -2), Vector2(14, 5)]),
		PoolColorArray([SLEIGH_RED.darkened(0.45), SLEIGH_RED, SLEIGH_RED.lightened(0.15), SLEIGH_RED, SLEIGH_RED, SLEIGH_RED.lightened(0.2), SLEIGH_RED.lightened(0.1), SLEIGH_RED.darkened(0.2), SLEIGH_RED.darkened(0.45)]))
	c.draw_polyline(PoolVector2Array([Vector2(-39, -20), Vector2(-33, -24), Vector2(-27, -8), Vector2(6, -8), Vector2(14, -20), Vector2(24, -18)]), SLEIGH_GOLD, 1.6, true)
	c.draw_polyline(PoolVector2Array([Vector2(-32, 1), Vector2(16, 1)]), SLEIGH_GOLD.darkened(0.2), 1.2, true)
	# Santa: red coat with white fur, a belt, an arm out to the reins, beard, hat streaming back
	_ellipse(c, Vector2(-7, -17), 9.5, 10.5, Color(0.8, 0.09, 0.13))
	_ellipse(c, Vector2(-9, -20), 6.0, 6.5, Color(0.93, 0.2, 0.22))
	c.draw_line(Vector2(-16, -12), Vector2(2, -12), Color(0.07, 0.07, 0.09), 2.4)
	c.draw_rect(Rect2(-8.5, -13.8, 3.6, 3.6), SLEIGH_GOLD)
	c.draw_line(Vector2(-3, -20), Vector2(14, -15), Color(0.8, 0.09, 0.13), 4.0, true)
	c.draw_line(Vector2(12.5, -15.5), Vector2(15.5, -14.5), Color(1, 1, 1), 4.6, true)
	_dot(c, _disc, Vector2(18.5, -13.5), 2.6, Color(0.1, 0.1, 0.12))
	_dot(c, _disc, Vector2(-3, -30), 5.2, Color(0.96, 0.78, 0.66))
	c.draw_colored_polygon(PoolVector2Array([Vector2(-7.5, -29), Vector2(2.5, -29.5), Vector2(1.5, -22), Vector2(-3, -19), Vector2(-7, -23)]), Color(0.97, 0.98, 1.0))
	_dot(c, _disc, Vector2(1.6, -30.5), 1.3, Color(0.95, 0.5, 0.45))
	_dot(c, _disc, Vector2(-0.6, -31.8), 0.8, Color(0.08, 0.08, 0.1))
	var flap: float = 2.0 * sin(_t * 7.0)
	c.draw_colored_polygon(PoolVector2Array([Vector2(-8, -33), Vector2(2, -34), Vector2(-6, -41), Vector2(-17, -40.0 + flap)]), Color(0.86, 0.1, 0.14))
	c.draw_line(Vector2(-8.5, -33), Vector2(2.5, -34), Color(1, 1, 1), 3.2, true)
	_dot(c, _disc, Vector2(-18, -40.0 + flap), 2.6, Color(1, 1, 1))

# a four-pointed spark
func _spark(c: Control, p: Vector2, s: float, col: Color):
	if s < 0.6:
		return
	var w := s * 0.22
	c.draw_colored_polygon(PoolVector2Array([p + Vector2(0, -s), p + Vector2(w, -w), p + Vector2(s, 0), p + Vector2(w, w), p + Vector2(0, s), p + Vector2(-w, w), p + Vector2(-s, 0), p + Vector2(-w, -w)]), col)

# one reindeer at a gallop, facing right. "shade": 1 the near one of a pair, less for the
# far one (darker, as in the other's shadow). Rudolph has the red nose, glowing.
func _reindeer(c: Control, at: Vector2, phase: float, size: float, shade: float, rudolph: bool):
	var run := _t * 9.5 + phase
	var body := at + Vector2(0, 2.2 * sin(run)) 
	var coat: Color = DEER_DARK.linear_interpolate(DEER, shade)
	var dark: Color = DEER_DARK.linear_interpolate(DEER.darkened(0.45), shade)
	# legs: the front pair reaches forward as the hind pair kicks back, then they gather
	var reach := sin(run)
	for leg in [[-9.0, -1.0, 0.0], [-6.5, -1.0, 0.5], [7.5, 1.0, 0.25], [10.0, 1.0, 0.75]]:
		var swing: float = sin(run + float(leg[2]) * 1.4) * float(leg[1])
		var hip: Vector2 = body + Vector2(float(leg[0]), 3.0) * size
		var knee: Vector2 = hip + Vector2(5.5 * swing * reach, 6.5) * size
		var hoof: Vector2 = knee + Vector2(6.5 * swing - 2.0 * float(leg[1]), 6.0 - 2.0 * abs(swing)) * size
		c.draw_polyline(PoolVector2Array([hip, knee, hoof]), dark, 2.0 * size, true)
		_dot(c, _disc, hoof, 1.3 * size, Color(0.05, 0.04, 0.04))
	# tail, body with a paler belly, neck and chest
	c.draw_colored_polygon(PoolVector2Array([body + Vector2(-12, -3) * size, body + Vector2(-17, -6) * size, body + Vector2(-13, 1) * size]), Color(0.9, 0.86, 0.78).darkened(0.4 * (1.0 - shade)))
	_ellipse(c, body, 13.5 * size, 6.0 * size, dark)
	_ellipse(c, body + Vector2(0, -1.2) * size, 12.5 * size, 4.6 * size, coat)
	var head := body + Vector2(19.0, -15.0 + 1.2 * sin(run + 0.6)) * size
	c.draw_polygon(PoolVector2Array([body + Vector2(6, -4) * size, head + Vector2(-3, -1) * size, head + Vector2(1.5, 3) * size, body + Vector2(13, 2) * size]), PoolColorArray([coat, coat, dark, dark]))
	c.draw_colored_polygon(PoolVector2Array([body + Vector2(9, -1) * size, body + Vector2(13.5, 2.5) * size, body + Vector2(8, 4) * size]), Color(0.9, 0.86, 0.78).darkened(0.4 * (1.0 - shade)))
	# the harness: a red collar with a gold bell
	c.draw_line(body + Vector2(9.5, -6.5) * size, body + Vector2(13.5, 1.5) * size, Color(0.85, 0.12, 0.16).darkened(0.4 * (1.0 - shade)), 2.2 * size, true)
	_dot(c, _disc, body + Vector2(13.0, 2.0) * size, 1.5 * size, SLEIGH_GOLD.darkened(0.4 * (1.0 - shade)))
	# antlers, ear, head with its muzzle
	var horn: Color = Color(0.78, 0.66, 0.46).darkened(0.45 * (1.0 - shade))
	for k in [0.0, 2.2]:
		var root: Vector2 = head + Vector2(-1.5 + float(k), -2.5) * size
		c.draw_polyline(PoolVector2Array([root, root + Vector2(-2.5, -6) * size, root + Vector2(-1.0, -11) * size]), horn, 1.3 * size, true)
		c.draw_line(root + Vector2(-2.5, -6) * size, root + Vector2(1.5, -8.5) * size, horn, 1.1 * size, true)
		c.draw_line(root + Vector2(-1.8, -3.5) * size, root + Vector2(-5.0, -6.0) * size, horn, 1.1 * size, true)
	c.draw_colored_polygon(PoolVector2Array([head + Vector2(-3.0, -2.0) * size, head + Vector2(-6.5, -4.5) * size, head + Vector2(-3.5, 0.5) * size]), dark)
	_ellipse(c, head, 4.2 * size, 3.2 * size, coat)
	_ellipse(c, head + Vector2(4.2, 1.2) * size, 3.2 * size, 2.2 * size, coat.lightened(0.12))
	_dot(c, _disc, head + Vector2(0.8, -0.8) * size, 0.8 * size, Color(0.03, 0.03, 0.04))
	if rudolph:
		_dot(c, _soft, head + Vector2(7.2, 1.0) * size, 9.0 + 2.0 * sin(_t * 6.0), Color(1.0, 0.2, 0.15, 0.85))
		_dot(c, _disc, head + Vector2(7.2, 1.0) * size, 1.9 * size, Color(1.0, 0.3, 0.25))
	else:
		_dot(c, _disc, head + Vector2(7.0, 1.0) * size, 1.1 * size, Color(0.05, 0.04, 0.04))
