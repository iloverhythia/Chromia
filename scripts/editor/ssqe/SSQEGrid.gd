extends Control
# The map editor's grid (SSQE's GuiGrid, ported from Sound Space Quantum
# Editor Plus's editor.js renderGrid): the notes coming up fading in on their
# cells, approach squares, grid numbers and letters, the note to be placed
# under the mouse, the bezier preview, the autoplay cursor and (3D Mode) the
# notes flying out from the middle. This control is the grid plus a cell all
# round (where the mouse still places notes on the edge cells); input is
# handled by the editor.

const SSQEMap = preload("res://scripts/editor/ssqe/SSQEMap.gd")
const SSQESettings = preload("res://scripts/editor/ssqe/SSQESettings.gd")
const RM = SSQEMap.RenderMode

var ed
# the notes drawn on the grid this frame and where: [[note, Rect2]] (the
# editor's box selection picks from them: SSQEEditor.grid_box_update)
var pick_rects := []
var _bez_key := ""
var _bez_pts := []
var _sb := StyleBoxFlat.new()

func _ready():
	mouse_filter = MOUSE_FILTER_IGNORE

func col(i: int, a := 1.0) -> Color:
	return ed.track.col(i, a) if ed.track else Color(1, 1, 1, a)

func note_col(i, a := 1.0) -> Color:
	return ed.track.note_col(i, a)

func _squircle(r: Rect2, fill, stroke, w := 2.0):
	var s: Dictionary = ed.s
	if s.gridSquircles:
		var sb := _sb
		# GLVerts.Squircle: radius as a share of the size, at most half of it
		# (x1.5 so Godot's corner curve looks like SSQE+'s at the same setting)
		var mn: float = min(r.size.x, r.size.y)
		var rad := int(min(float(s.get("gridSquircleRadius", 0.125)) * mn * 1.5, mn / 2.0))
		sb.set_corner_radius_all(rad)
		sb.corner_detail = int(clamp(float(s.get("gridSquircleDetail", 8)), 1, 20))
		sb.anti_aliasing = true
		sb.draw_center = fill is Color
		sb.bg_color = fill if fill is Color else Color(0, 0, 0, 0)
		if stroke is Color:
			sb.border_color = stroke
			sb.set_border_width_all(int(max(1, round(w))))
		else:
			sb.set_border_width_all(0)
		draw_style_box(sb, r)
	else:
		if fill is Color:
			draw_rect(r, fill)
		if stroke is Color:
			draw_rect(r, stroke, false, w)

func _diamond(cx: float, cy: float, r: float, fill, stroke, w := 2.0):
	var pts := PoolVector2Array([Vector2(cx, cy - r), Vector2(cx + r, cy), Vector2(cx, cy + r), Vector2(cx - r, cy)])
	if fill is Color:
		draw_colored_polygon(pts, fill)
	if stroke is Color:
		pts.append(pts[0])
		draw_polyline(pts, stroke, w, true)

func _vline(x: float, y0: float, y1: float, c: Color):
	x = floor(x) + 0.5
	draw_line(Vector2(x, y0), Vector2(x, y1), c, 1.0)

func _hline(y: float, x0: float, x1: float, c: Color):
	y = floor(y) + 0.5
	draw_line(Vector2(x0, y), Vector2(x1, y), c, 1.0)

func _draw():
	if ed == null or ed.map == null:
		return
	var s: Dictionary = ed.s
	var map = ed.map
	# grid rect in this control's coordinates
	var G: Rect2 = Rect2(ed.GRID.position - rect_position, ed.GRID.size)
	var cell: float = G.size.x / 3.0
	var note_size: float = cell * 0.75 * clamp(float(s.gridNoteSize) / 100.0, 0.25, 2.0)
	var preview_size := cell * 0.65
	var note_gap := (cell - note_size) / 2
	var preview_gap := (cell - preview_size) / 2
	var t: float = ed.current_time()
	var ar := (float(s.approachRate) + 1.0) / 10.0
	var max_ms := t + 1000.0 / ar
	# a Chromia map's SV: notes come as fast as it says (as in the game: how far
	# along the way, not how long until)
	var svc = ed.sv_curve() if ed.has_method("sv_curve") else null
	var sv_now: float = svc.pos(t) if svc != null else 0.0
	if svc != null:
		max_ms = svc.time_at(sv_now + 1000.0 / ar, t, t + 30000.0)
	# (notes with their own SV, slower than the rest, come from further: looked for further ahead)
	var nsv_lo: float = ed.map.nsv_min() if ed.map != null and ed.map.has_method("nsv_min") else 1.0
	if nsv_lo < 1.0:
		max_ms = svc.time_at(sv_now + 1000.0 / ar / nsv_lo, t, t + 120000.0) if svc != null else t + 1000.0 / ar / nsv_lo
	var m: Vector2 = ed.mouse - rect_position
	var text_scale := G.size.x / 300.0
	var mode3d: bool = s.mode3D
	var gm := 1.0
	if mode3d:
		draw_rect(G, Color(0, 0, 0))
		gm = clamp(float(s.grid3DOpacity), 0, 255) / 255.0

	# background, outline and divisor lines
	draw_rect(G, Color8(39, 39, 39, int(float(s.gridOpacity) * gm)))
	draw_rect(Rect2(G.position + Vector2(0.5, 0.5), G.size - Vector2(1, 1)), Color(52 / 255.0, 52 / 255.0, 52 / 255.0, gm), false, 1.0)
	var dark := Color(13 / 255.0, 13 / 255.0, 13 / 255.0, gm)
	var lc := Color(52 / 255.0, 52 / 255.0, 52 / 255.0, gm)
	for i in range(1, 3):
		_vline(G.position.x + G.size.x / 3 * i, G.position.y, G.end.y, dark)
		_hline(G.position.y + G.size.y / 3 * i, G.position.x, G.end.x, dark)
	if s.oldQuantumSnap:
		var divisor: float = float(s.quantumSnapping) + 3 if s.quantumGridLines else 3.0
		var offset := 0.5 if int(round(divisor)) % 2 == 0 else 1.0
		var i := int(2 * offset)
		while i <= divisor:
			var x := G.position.x + G.size.x / divisor * (i - offset)
			var y := G.position.y + G.size.y / divisor * (i - offset)
			_vline(x, G.position.y, G.end.y, lc)
			_hline(y, G.position.x, G.end.x, lc)
			i += 1
	else:
		var inc: float = 2.0 / (float(s.quantumSnapping) + 2.0) if s.quantumGridLines else 1.0
		var gap := (1.0 - inc) / 2.0
		var gap_inc := floor(gap / inc) * inc
		var x := fmod(float(s.quantumXOffset) - 1.0, inc) - inc
		while x < 3:
			var pos := G.position.x + (x - gap_inc + gap) * cell
			if pos >= G.position.x - 0.001 and pos <= G.end.x + 0.001:
				_vline(pos, G.position.y, G.end.y, lc)
			x += inc
		var y := fmod(float(s.quantumYOffset) - 1.0, inc) - inc
		while y < 3:
			var pos2 := G.position.y + (y - gap_inc + gap) * cell
			if pos2 >= G.position.y - 0.001 and pos2 <= G.end.y + 0.001:
				_hline(pos2, G.position.x, G.end.x, lc)
			y += inc

	# grid letters
	if s.gridLetters:
		var keys: Array = SSQESettings.grid_keys(s)
		var f: DynamicFont = ed.font(int(round(38 * text_scale * 0.78)), true)
		for i in range(keys.size()):
			var gx := i % 3
			var gy := i / 3
			if map.render_mode != RM.NOTES and map.object_mode != SSQEMap.OBJ_NOTE and not ed.object_key_exists(map.object_mode, 2 - gx, 2 - gy):
				continue
			var name := SSQESettings.key_name(keys[i])
			var sz := f.get_string_size(name)
			draw_string(f, Vector2(G.position.x + gx * cell + cell / 2 - sz.x / 2, G.position.y + gy * cell + cell / 2 - sz.y / 2 + f.get_ascent()), name, Color(52 / 255.0, 52 / 255.0, 52 / 255.0, gm))

	# notes
	var notes = map.notes
	var r: Array = notes.search_range(t, max_ms)
	var low: int = r[0]
	var high: int = r[1]
	var is_special: bool = map.render_mode == RM.SPECIAL
	var show_notes: bool = ed.render_notes()
	ed.hovering_xy = null
	var drawn := []
	var depth := 5.0
	var passed_ms := 200.0
	var window3d: float = max(1.0, max_ms - t)
	var gc := G.position + G.size / 2
	if mode3d and s.mode3DHitEffect:
		var pr: Array = notes.search_range(t - passed_ms, t)
		for i in range(pr[0], low):
			var n = notes.items[i]
			var age: float = clamp((t - n.ms) / passed_ms, 0, 1)
			var pl := _place3d(n, 1 + age * 0.6, G, cell, note_size, gc)
			drawn.append([n, i, pl.x, pl.y, pl.z, 1.0 - age])
	for i in range(low, high):
		var n = notes.items[i]
		var x: float = G.position.x + (2 - n.x) * cell + note_gap
		var y: float = G.position.y + (2 - n.y) * cell + note_gap
		var size := note_size
		var progress: float = 1.0 - min(1.0, ((svc.pos(n.ms) - sv_now) if svc != null else (n.ms - t)) * n.nsv * ar / 750.0)
		if n.nsv < 1.0 and progress <= 0.0:
			continue # (its own SV: too far to see yet)
		if is_special and n.enable_easing:
			progress = SSQEMap.ease_value(0, 1, progress, n.style, n.direction)
		else:
			progress = min(1.0, progress * progress)
		progress = clamp(progress, 0, 1)
		if mode3d:
			var z: float = clamp((n.ms - t) / window3d, 0, 1)
			var pl2 := _place3d(n, 1.0 / (1.0 + z * depth), G, cell, note_size, gc)
			x = pl2.x
			y = pl2.y
			size = pl2.z
		elif ed.can_select() and show_notes and abs(m.x - note_size / 2 - x) <= note_size / 2 and abs(m.y - note_size / 2 - y) <= note_size / 2:
			if ed.hovering_xy == null:
				ed.hovering_xy = n
		drawn.append([n, i, x, y, size, progress])
	if mode3d:
		drawn.sort_custom(self, "_smaller_first")
	pick_rects = []
	if show_notes:
		for d in drawn:
			if d[5] > 0.0:
				pick_rects.append([d[0], Rect2(d[2], d[3], d[4], d[4])])
	for d in drawn:
		var c = d[0].by_color if d[0].by_color != null else d[1]
		var lw := max(1.0, 2.0 * d[4] / note_size) if mode3d else 2.0
		# (by_color: a colour index, or a colour itself: who placed it, mapping together)
		var nc: Color = c if c is Color else note_col(c, 1.0)
		var p: float = clamp(d[5], 0, 1)
		if d[0].ghost:
			# (a ghost note: the same note, see-through with dots across it)
			_squircle(Rect2(d[2], d[3], d[4], d[4]), Color(nc.r, nc.g, nc.b, 0.05 * p), Color(nc.r, nc.g, nc.b, 0.55 * p), lw)
			for k in range(3):
				draw_circle(Vector2(d[2] + d[4] * (0.3 + 0.2 * k), d[3] + d[4] / 2), max(1.5, d[4] * 0.045), Color(nc.r, nc.g, nc.b, 0.8 * p))
		else:
			_squircle(Rect2(d[2], d[3], d[4], d[4]), Color(nc.r, nc.g, nc.b, 0.15 * p), Color(nc.r, nc.g, nc.b, p), lw)
		if s.approachSquares and not mode3d:
			var asz := 4 + note_size + note_size * (1 - p) * 2 + 0.5
			_squircle(Rect2(d[2] - asz / 2 + note_size / 2, d[3] - asz / 2 + note_size / 2, asz, asz), null, Color(nc.r, nc.g, nc.b, p), max(1, asz * 0.0125))
	if show_notes:
		for d in drawn:
			if d[0].selected:
				_squircle(Rect2(d[2] - 4, d[3] - 4, d[4] + 8, d[4] + 8), null, col(6, d[5]), 2)
			if ed.hovering_xy == d[0]:
				_squircle(Rect2(d[2] - 4, d[3] - 4, d[4] + 8, d[4] + 8), null, col(5, 0.25), 2)
	# (a note's own SV: its speed in its corner)
	for d in drawn:
		if not is_equal_approx(float(d[0].nsv), 1.0) and d[5] > 0.05:
			var f3: DynamicFont = ed.font(int(max(10, round(18 * text_scale * d[4] / note_size * 0.78))))
			draw_string(f3, Vector2(d[2] + 3, d[3] + 2 + f3.get_ascent()), "%sx" % str(stepify(float(d[0].nsv), 0.01)), Color(0.55, 1.0, 0.6, clamp(d[5], 0, 1)))
	if s.gridNumbers:
		for d in drawn:
			var f2: DynamicFont = ed.font(int(round(28 * text_scale * d[4] / note_size * 0.78)))
			var txt: String = ed.track.comma(d[1] + 1)
			var ts := f2.get_string_size(txt)
			draw_string(f2, Vector2(d[2] + d[4] / 2 - ts.x / 2, d[3] + d[4] / 2 - ts.y / 2 + f2.get_ascent()), txt, col(4, d[5]))

	# extra objects
	if is_special:
		if map.object_mode != SSQEMap.OBJ_NOTE:
			ed.hovering_xy = null
		_draw_special(t, max_ms, ar, G, cell, m)

	# place preview
	if typeof(ed.hovering_cell) != TYPE_NIL and ed.hovering_xy == null and ed.can_place() and show_notes:
		var hc: Vector2 = ed.hovering_cell
		var px: float = G.position.x + (2 - hc.x) * cell + preview_gap
		var py: float = G.position.y + (2 - hc.y) * cell + preview_gap
		_squircle(Rect2(px, py, preview_size, preview_size), col(9, 0.125), col(9, 0.09375), 2)

	# bezier preview
	var nodes: Array = map.bezier_node_notes()
	if nodes.size() > 1:
		var div := int(float(s.bezierDivisor) + 0.5)
		var key := "%d|%s|%s" % [div, str(s.curveBezier), str(G)]
		for n in nodes:
			key += "|%s,%s,%d,%d" % [str(n.x), str(n.y), n.ms, 1 if n.anchored else 0]
		if key != _bez_key:
			_bez_key = key
			_bez_pts = []
			if div > 0:
				for segment in SSQEMap.bezier_segments(nodes, div, bool(s.curveBezier)):
					for n in segment:
						_bez_pts.append(Vector2(G.position.x + (2 - n.x) * cell + preview_gap, G.position.y + (2 - n.y) * cell + preview_gap))
		for p in _bez_pts:
			_squircle(Rect2(p.x, p.y, preview_size, preview_size), col(12, 0.125), col(12, 0.09375), 2)
		if _bez_pts.size() > 1:
			var line := PoolVector2Array()
			for p in _bez_pts:
				line.append(p + Vector2(preview_size, preview_size) / 2)
			draw_polyline(line, col(12), 1.0, true)

	# autoplay cursor
	if s.autoplay:
		_draw_autoplay(low, t, G, cell)

	# a Chromia map's lyrics, with their style, as the game shows them
	_draw_lyric(G, t)
	# and its arrows (the game's Arrows.gd)
	_draw_arrows(G, t)

	# the selection box being dragged (SSQEEditor.grid_box_start)
	if typeof(ed.grid_box_from) != TYPE_NIL and ed.grid_box_from.distance_to(ed.mouse) >= 4:
		var box := Rect2(ed.grid_box_from - rect_position, Vector2()).expand(ed.mouse - rect_position)
		draw_rect(box, col(6, 0.15))
		draw_rect(box, col(6, 0.9), false, 2)

# ---- Chromia's lyrics on the grid (ChromiaMap.lyric_state, the game's Lyrics.gd)
# Where the line is, its turn (tilts squash it), size, font, colors, outline,
# popping in and going away, as in the song. While the Lyric Style window is
# open and no lyric shows, a sample line shows its style (SSQEDialogs.lyric_sample).
const CM_PATH := "res://scripts/content/ChromiaMap.gd"
const GAME_GRID := 3.04 # (the game's grid width, Lyrics.gd GRID)
var _lyr_key := ""
var _lyr := []
var _lyr_fonts := {}

func _lyrics_now() -> Array:
	var key := "%d|%d" % [ed.map.version, ed.map.special_objects.items.size()]
	if key != _lyr_key:
		_lyr_key = key
		_lyr = []
		for o in ed.map.special_objects.items:
			if o.id == 15:
				_lyr.append([float(o.ms), String(o.text), bool(o.fade_in), bool(o.fade_out), o.lstyle])
	return _lyr

# ---- Chromia's arrows on the grid (ChromiaMap.arrows_of, the game's Arrows.gd).
# In Extra Objects > Arrows the selected ones show even when it isn't their time.
var _arr_key := ""
var _arr := [] # [[ms, every part, the object, fill Color, outline Color]], in time order
var _arr_longest := 0.0 # (the longest stay; INF when one stays to the end)
var _arr_shapes := []

func _arrows_now() -> Array:
	var key := "%d|%d|%s" % [ed.map.version, ed.map.special_objects.items.size(), ed.drag_key()]
	if key != _arr_key:
		_arr_key = key
		_arr = []
		var CM = load(CM_PATH)
		for o in ed.map.special_objects.items:
			if o.id == SSQEMap.OBJ_ARROW:
				var st: Dictionary = o.lstyle.duplicate()
				st["dur"] = o.duration
				var full: Dictionary = CM.full_arrow(CM.clean_arrow(st))
				_arr.append([float(o.ms), full, o, CM.color_of(full.color, "ffffffff"), CM.color_of(full.outline, "b4000000")])
		_arr.sort_custom(self, "_arr_less")
		_arr_longest = 0.0
		for a in _arr:
			var d: float = float(a[1].dur)
			_arr_longest = INF if d <= 0.0 else max(_arr_longest, d)
	return _arr

func _arr_less(a, b) -> bool:
	return float(a[0]) < float(b[0])

# the first arrow in the list starting after ms
func _arr_after(ms: float) -> int:
	var lo := 0
	var hi := _arr.size()
	while lo < hi:
		var mid := (lo + hi) / 2
		if float(_arr[mid][0]) <= ms:
			lo = mid + 1
		else:
			hi = mid
	return lo

func _draw_arrows(G: Rect2, t: float):
	if ed.panels == null or not ed.panels.chromia_map():
		return
	var list := _arrows_now()
	if list.empty():
		return
	var CM = load(CM_PATH)
	if _arr_shapes.empty():
		_arr_shapes = [CM.arrow_shape(), CM.arrow_outline_shape(0.06)]
	var editing: bool = ed.map.render_mode == RM.SPECIAL and ed.map.object_mode == SSQEMap.OBJ_ARROW
	# only the arrows that can show now (all of them while picking arrows, for
	# the selected ones)
	var first := 0
	var last := list.size()
	if not editing:
		last = _arr_after(t)
		if _arr_longest < INF:
			first = _arr_after(t - _arr_longest - 1.0)
	for k in range(first, last):
		var a: Array = list[k]
		var o = a[2]
		var al: float = CM.arrow_alpha(a, t)
		if al <= 0.003:
			if editing and o.selected:
				al = 0.35
			else:
				continue
		var st: Dictionary = a[1]
		var center: Vector2 = G.position + G.size / 2 + Vector2(float(st.x) * G.size.x / 2.0, -float(st.y) * G.size.y / 2.0)
		var length: float = G.size.x * CM.ARROW_LENGTH * float(st.size)
		var ang: float = -deg2rad(float(st.rot))
		var pts := []
		for shape in _arr_shapes:
			var p := PoolVector2Array()
			for v in shape:
				p.append(center + (v * length).rotated(ang))
			pts.append(p)
		var c: Color = a[3]
		var oc: Color = a[4]
		draw_colored_polygon(pts[1], Color(oc.r, oc.g, oc.b, oc.a * al))
		draw_colored_polygon(pts[0], Color(c.r, c.g, c.b, c.a * al))
		if editing and o.selected:
			var ring: PoolVector2Array = pts[1]
			ring.append(ring[0])
			draw_polyline(ring, col(6), 2.0, true)

func _lyr_font(st: Dictionary, px: int, outline: bool) -> DynamicFont:
	var key := "%s|%s|%d|%s" % [st.font, st.weight, px, str(int(st.outline_size)) if outline else "-"]
	if _lyr_fonts.has(key):
		return _lyr_fonts[key]
	if _lyr_fonts.size() > 40:
		_lyr_fonts.clear()
	var CM = load(CM_PATH)
	var f := DynamicFont.new()
	var data = load(CM.font_path(String(st.font), String(st.weight)))
	if data == null:
		data = load("res://assets/font/Noto_Sans_JP/NotoSansJP-Medium.otf")
	f.font_data = data
	var noto = load("res://assets/font/Noto_Sans_JP/NotoSansJP-Medium.otf")
	if noto != null and data != noto:
		f.add_fallback(noto)
	f.size = px
	f.use_filter = true
	if outline:
		f.outline_size = int(max(1, round(int(st.outline_size) * px / 48.0)))
		f.outline_color = Color(1, 1, 1)
	_lyr_fonts[key] = f
	return f

static func _wrap(f: DynamicFont, text: String, width: float) -> Array:
	var lines := []
	var cur := ""
	for w in text.split(" ", false):
		var next: String = w if cur == "" else cur + " " + w
		if cur != "" and f.get_string_size(next).x > width:
			lines.append(cur)
			cur = w
		else:
			cur = next
	if cur != "":
		lines.append(cur)
	return lines

func _draw_lyric(G: Rect2, t: float):
	var styling: bool = ed.dialogs != null and ed.dialogs.windows.has("lyric_style")
	if ed.panels == null or not (styling or ed.panels.chromia_map()):
		return
	var CM = load(CM_PATH)
	var key := "%d|%d" % [ed.map.version, ed.map.special_objects.items.size()]
	var all := _lyrics_now()
	if key != _lyr_layers_key:
		_lyr_layers_key = key
		_lyr_layers = CM.lyric_layers(all)
	# (each layer is a textbox of its own: ChromiaMap.lyric_layers)
	var states := []
	var any := false
	for layer in _lyr_layers:
		var r: Dictionary = CM.lyric_state(layer[1], t)
		states.append(r)
		if String(r.text).strip_edges() != "":
			any = true
	var sample = ed.dialogs.lyric_sample() if styling else null
	if sample != null and (bool(sample.playing) or not any):
		states = [sample]
	for r in states:
		# (a line going away while the next comes: lyric_state's leaving)
		var lv = r.get("leaving", {})
		if lv is Dictionary and not lv.empty():
			_draw_lyric_state(G, lv)
		_draw_lyric_state(G, r)

var _lyr_layers_key := ""
var _lyr_layers := []

func _draw_lyric_state(G: Rect2, r: Dictionary):
	var CM = load(CM_PATH)
	var text := String(r.text)
	if text.strip_edges() == "" or float(r.alpha) <= 0.003:
		return
	var st: Dictionary = r.style
	var unit: float = G.size.x / GAME_GRID # (pixels for one of the game's units)
	var px := int(clamp(round(48.0 * 0.0028 * float(st.size) * unit), 4, 400))
	var fill := _lyr_font(st, px, false)
	var outl: DynamicFont = _lyr_font(st, px, true) if int(st.outline_size) > 0 else null
	var wrap: float = GAME_GRID * float(st.width) * unit
	var lines := _wrap(fill, text, wrap)
	var lh: float = fill.get_height()
	var off: Vector2 = r.offset
	var center: Vector2 = G.position + G.size / 2 + Vector2((float(st.x) + off.x) * G.size.x / 2.0, -(float(st.y) + off.y) * G.size.y / 2.0)
	var sc: float = max(0.001, float(r.scale))
	draw_set_transform(center, -deg2rad(float(st.rot) + float(r.rot)), Vector2(sc * max(0.05, cos(deg2rad(float(st.ry)))), sc * max(0.05, cos(deg2rad(float(st.rx))))))
	var c: Color = CM.color_of(st.color, "ffffffff")
	c.a *= float(r.alpha)
	var oc: Color = CM.color_of(st.outline, "8c000000")
	oc.a *= float(r.alpha)
	if outl != null:
		# (Godot 3 colors a font's outline from the font's own outline_color, not
		# from the color it's drawn with: the outline was always white)
		outl.outline_color = oc
	var top: float = -lh * lines.size() / 2.0
	for i in range(lines.size()):
		var w: float = fill.get_string_size(lines[i]).x
		var x: float = -w / 2.0
		if int(st.align) == 0:
			x = -wrap / 2.0
		elif int(st.align) == 2:
			x = wrap / 2.0 - w
		var p := Vector2(x, top + i * lh + fill.get_ascent())
		if outl != null:
			draw_string(outl, p, lines[i], oc)
		draw_string(fill, p, lines[i], c)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

static func _smaller_first(a, b) -> bool:
	return a[4] < b[4]

# 3D Mode: notes in perspective, flying out from the middle towards their cell
func _place3d(n, scale: float, G: Rect2, cell: float, note_size: float, gc: Vector2) -> Vector3:
	var size := note_size * scale
	var cx: float = gc.x + (G.position.x + (2 - n.x + 0.5) * cell - gc.x) * scale
	var cy: float = gc.y + (G.position.y + (2 - n.y + 0.5) * cell - gc.y) * scale
	return Vector3(cx - size / 2, cy - size / 2, size)

func _draw_ghosts(t: float, max_ms: float, ar: float, G: Rect2, cell: float, m: Vector2, note_size: float, note_gap: float, svc, sv_now: float, picking: bool):
	var objects = ed.map.special_objects
	var r: Array = objects.search_range(t, max_ms)
	var s: Dictionary = ed.s
	var gc := Color(0.82, 0.86, 1.0)
	for i in range(r[0], r[1]):
		var o = objects.items[i]
		if o.id != SSQEMap.OBJ_GHOST or o.ms < t:
			continue
		var x: float = G.position.x + (2 - o.x) * cell + note_gap
		var y: float = G.position.y + (2 - o.y) * cell + note_gap
		var p: float = 1.0 - min(1.0, ((svc.pos(o.ms) - sv_now) if svc != null else (o.ms - t)) * ar / 750.0)
		p = clamp(p * p, 0, 1)
		var a: float = p if picking else p * 0.6
		var rect := Rect2(x, y, note_size, note_size)
		_squircle(rect, Color(gc.r, gc.g, gc.b, 0.07 * a), Color(gc.r, gc.g, gc.b, a), 2.0)
		# (a ghost's mark: dots across its middle)
		for k in range(3):
			draw_circle(Vector2(x + note_size * (0.3 + 0.2 * k), y + note_size / 2), max(1.5, note_size * 0.04), Color(gc.r, gc.g, gc.b, a))
		if s.approachSquares:
			var asz := 4 + note_size + note_size * (1 - p) * 2 + 0.5
			_squircle(Rect2(x - asz / 2 + note_size / 2, y - asz / 2 + note_size / 2, asz, asz), null, Color(gc.r, gc.g, gc.b, a * 0.7), max(1, asz * 0.0125))
		if picking and ed.can_select() and ed.hovering_xy == null and abs(m.x - note_size / 2 - x) <= note_size / 2 and abs(m.y - note_size / 2 - y) <= note_size / 2:
			ed.hovering_xy = o
		if o.selected:
			_squircle(Rect2(x - 4, y - 4, note_size + 8, note_size + 8), null, col(6, p), 2)
		if picking and ed.hovering_xy == o:
			_squircle(Rect2(x - 4, y - 4, note_size + 8, note_size + 8), null, col(5, 0.25), 2)

func _draw_special(t: float, max_ms: float, ar: float, G: Rect2, cell: float, m: Vector2):
	var map = ed.map
	var s: Dictionary = ed.s
	var objects = map.special_objects
	var r: Array = objects.search_range(t, max_ms)
	var check_id: bool = map.object_mode != SSQEMap.OBJ_DISABLED
	var mine_size := cell * 0.6
	var mine_gap := (cell - mine_size) / 2
	var c5 := col(10)
	for i in range(0, r[1]):
		var o = objects.items[i]
		if o.ms < t:
			continue
		if check_id and o.id != map.object_mode:
			continue
		var progress: float = min(1.0, pow(1.0 - min(1.0, (o.ms - t) * ar / 750.0), 2))
		if o.id == 14:
			var x: float = G.position.x + (2 - o.x) * cell + mine_gap
			var y: float = G.position.y + (2 - o.y) * cell + mine_gap
			var cx := x + mine_size / 2
			var cy := y + mine_size / 2
			if ed.can_select() and abs(m.x - cx) <= mine_size / 2 and abs(m.y - cy) <= mine_size / 2 and ed.hovering_xy == null:
				ed.hovering_xy = o
			_diamond(cx, cy, mine_size / 2, col(8, 0.15 * progress), col(8, progress))
			if s.approachSquares:
				var size := 4 + mine_size + mine_size * (1 - progress) * 2 + 0.5
				_diamond(cx, cy, size / 2, null, col(8, progress), max(1, size * 0.0125))
			if o.selected:
				_diamond(cx, cy, mine_size / 2 + 4, null, col(6, progress))
			if ed.hovering_xy == o:
				_diamond(cx, cy, mine_size / 2 + 4, null, col(5, 0.25))
		elif o.id == 12:
			var cc := Color(c5.r, c5.g, c5.b, progress)
			draw_rect(Rect2(G.position - Vector2(5, 5), G.size + Vector2(10, 10)), cc, false, 3)
			if s.approachSquares:
				var size2 := 4 + G.size.x + G.size.x * (1 - progress) + 0.5
				draw_rect(Rect2(G.position + G.size / 2 - Vector2(size2, size2) / 2, Vector2(size2, size2)), cc, false, max(1, size2 * 0.0075))
		elif o.id == 13:
			var ctr := G.position + G.size / 2
			var ang: float = o.direction * PI / 2
			var cc2 := Color(c5.r, c5.g, c5.b, progress)
			var hw := G.size.x / 2 + 5
			var corners := [Vector2(-hw, -hw), Vector2(hw, -hw), Vector2(hw, hw), Vector2(-hw, hw), Vector2(-hw, -hw)]
			var pts := PoolVector2Array()
			for cpt in corners:
				pts.append(ctr + cpt.rotated(ang))
			draw_polyline(pts, cc2, 3, true)
			draw_line(ctr + Vector2(-G.size.x / 2 + 10, -G.size.y / 2 + 13).rotated(ang), ctr + Vector2(G.size.x / 2 - 10, -G.size.y / 2 + 13).rotated(ang), cc2, 6, true)
			for oy in [-G.size.y / 5, G.size.y / 5]:
				var tri := PoolVector2Array()
				var rr := G.size.x / 10
				for k in range(4):
					var a := deg2rad(-90 + k * 120)
					tri.append(ctr + Vector2(cos(a) * rr, oy + sin(a) * rr).rotated(ang))
				draw_polyline(tri, cc2, 8, true)

# the autoplay cursor (real notes only: a ghost note is never hit, so the
# cursor doesn't go to it. low: the first note in view, in map.notes.items)
func _draw_autoplay(low: int, t: float, G: Rect2, cell: float):
	var all: Array = ed.map.notes.items
	# (the two real notes before low and three from it, in time order)
	var before := []
	var k := low - 1
	while k >= 0 and before.size() < 2:
		if not all[k].ghost:
			before.push_front(all[k])
		k -= 1
	var notes: Array = before.duplicate()
	k = low
	while k < all.size() and notes.size() < before.size() + 3:
		if not all[k].ghost:
			notes.append(all[k])
		k += 1
	low = before.size()
	var def := Vector3(1, 1, 0) # x, y, ms
	var index := int(max(0, low - 1))
	var last_far := _xyms(notes[index - 1]) if index > 0 and index < notes.size() else def
	var last := _xyms(notes[index]) if index < notes.size() else def
	var nxt := _xyms(notes[index + 1]) if index + 1 < notes.size() else last
	var next_far := _xyms(notes[index + 2]) if index + 2 < notes.size() else nxt
	if t > nxt.z:
		last_far = last
		last = nxt
	if t < last.z:
		next_far = nxt
		nxt = last
	var diff := nxt.z - last.z
	var p := 1.0 if diff == 0 else (t - last.z) / diff
	var x := cell / 2 + G.position.x
	var y := cell / 2 + G.position.y
	if ed.s.smoothAutoplay:
		x += (2 - _cr(last_far.x, last.x, nxt.x, next_far.x, p)) * cell
		y += (2 - _cr(last_far.y, last.y, nxt.y, next_far.y, p)) * cell
	else:
		p = sin(p * PI / 2)
		var lx := (2 - last.x) * cell
		var ly := (2 - last.y) * cell
		var nx := (2 - nxt.x) * cell
		var ny := (2 - nxt.y) * cell
		x += lx + (nx - lx) * p
		y += ly + (ny - ly) * p
	var width := sin(p * PI) * 8 + 16
	width *= G.size.x / 300.0
	draw_rect(Rect2(x - width / 2, y - width / 2, width, width), Color(1, 1, 1, 0.25))
	draw_rect(Rect2(x - width / 2, y - width / 2, width, width), Color(1, 1, 1, 1), false, max(1, width * 0.075))

static func _xyms(n) -> Vector3:
	return Vector3(n.x, n.y, n.ms)

static func _cr(a: float, b: float, c: float, d: float, p: float) -> float:
	return 0.5 * (2 * b + (-a + c) * p + (2 * a - 5 * b + 4 * c - d) * p * p + (-a + 3 * b - 3 * c + d) * p * p * p)
