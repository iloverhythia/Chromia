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
	_origin(c, Painter.cabin_at())
	var fire: float = 0.72 + 0.14 * sin(_t * 7.3) + 0.09 * sin(_t * 12.1 + 1.0) + 0.05 * sin(_t * 23.0)
	for wx in [-54.0, 54.0]:
		_dot(c, _soft, Vector2(wx, -44.0), 58.0, Color(1.0, 0.62, 0.22, 0.3 * fire))
		_dot(c, _soft, Vector2(wx, 26.0), 62.0, Color(1.0, 0.62, 0.22, 0.16 * fire))
	_dot(c, _soft, Vector2(27.0, -46.0), 26.0, Color(1.0, 0.75, 0.35, 0.45 * (0.8 + 0.2 * sin(_t * 9.0 + 2.0))))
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
	c.draw_set_transform(Vector2(), 0.0, Vector2(1, 1))

# --- what moves ------------------------------------------------------------------------
func _draw_live():
	var c := _live
	var beat: float = _seasonal.get_beat()
	_santa(c)
	# smoke from the chimney
	_origin(c, Painter.cabin_at() + Vector2(57.0, -182.0))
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

# Santa, his sleigh and three reindeer, small and dark against the sky, going from one side
# to the other every so often (the first time soon after the menu opens)
func _santa(c: Control):
	var u := fmod(_t + SANTA_EVERY - 5.0, SANTA_EVERY) / SANTA_FLIGHT
	if u >= 1.0:
		return
	var at := Vector2(lerp(-220.0, _wref + 220.0, u), 185.0 - 70.0 * sin(u * PI) + 6.0 * sin(_t * 2.0))
	c.draw_set_transform(at * _k, -0.06 - 0.1 * cos(u * PI), Vector2(_k, _k) * 0.9)
	# a trail of sparks behind
	for j in range(12):
		var a := 1.0 - j / 12.0
		_dot(c, _soft, Vector2(-42.0 - j * 13.0, 8.0 + 5.0 * sin(_t * 6.0 + j * 1.3)), 3.0 + 4.0 * a, Color(1.0, 0.9, 0.55, 0.8 * a * (0.6 + 0.4 * sin(_t * 9.0 + j * 2.1))))
	# the sleigh
	c.draw_colored_polygon(PoolVector2Array([Vector2(-26, 4), Vector2(-31, -17), Vector2(-23, -17), Vector2(-18, -6), Vector2(8, -6), Vector2(15, -15), Vector2(22, -12), Vector2(17, 4)]), NIGHT)
	c.draw_polyline(PoolVector2Array([Vector2(-30, 11), Vector2(16, 11), Vector2(24, 7), Vector2(27, 1)]), NIGHT, 2.0, true)
	c.draw_line(Vector2(-18, 4), Vector2(-18, 11), NIGHT, 1.5)
	c.draw_line(Vector2(8, 4), Vector2(8, 11), NIGHT, 1.5)
	_dot(c, _disc, Vector2(-21, -17), 8.0, Color(0.16, 0.09, 0.06, 0.95))  # the sack
	_dot(c, _disc, Vector2(-5, -13), 8.0, Color(0.5, 0.05, 0.09))          # Santa
	_dot(c, _disc, Vector2(-2, -24), 4.6, Color(0.5, 0.36, 0.3))
	c.draw_colored_polygon(PoolVector2Array([Vector2(-7, -26), Vector2(2, -27), Vector2(-10, -37)]), Color(0.6, 0.07, 0.1))
	_dot(c, _disc, Vector2(-10, -37), 2.0, Color(0.9, 0.93, 1.0))
	# the reindeer, galloping
	for i in range(3):
		var bob := 2.5 * sin(_t * 9.0 + i * 1.1)
		var body := Vector2(52.0 + i * 38.0, -6.0 + bob)
		_ellipse(c, body, 13.0, 5.5, NIGHT)
		c.draw_colored_polygon(PoolVector2Array([body + Vector2(8, -3), body + Vector2(16, -15), body + Vector2(20, -13), body + Vector2(13, 2)]), NIGHT)
		_dot(c, _disc, body + Vector2(19, -15), 3.6, NIGHT)
		c.draw_line(body + Vector2(18, -18), body + Vector2(15, -26), NIGHT, 1.3, true)
		c.draw_line(body + Vector2(16, -22), body + Vector2(12, -24), NIGHT, 1.2, true)
		c.draw_line(body + Vector2(19, -18), body + Vector2(21, -26), NIGHT, 1.3, true)
		var swing := sin(_t * 9.0 + i * 1.1)
		c.draw_line(body + Vector2(9, 3), body + Vector2(9.0 + 9.0 * swing, 15), NIGHT, 1.6, true)
		c.draw_line(body + Vector2(6, 3), body + Vector2(6.0 + 6.0 * swing, 14), NIGHT, 1.6, true)
		c.draw_line(body + Vector2(-9, 3), body + Vector2(-9.0 - 9.0 * swing, 15), NIGHT, 1.6, true)
		c.draw_line(body + Vector2(-6, 3), body + Vector2(-6.0 - 6.0 * swing, 14), NIGHT, 1.6, true)
		if i == 2:
			_dot(c, _soft, body + Vector2(23, -14), 7.0, Color(1.0, 0.2, 0.2, 0.7))
			_dot(c, _disc, body + Vector2(23, -14), 1.8, Color(1.0, 0.25, 0.25))
	c.draw_line(Vector2(18, -10), Vector2(52.0 + 2 * 38.0 + 16.0, -18), Color(NIGHT.r, NIGHT.g, NIGHT.b, 0.7), 1.0, true)
