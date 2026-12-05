extends Control
# The map editor's track (SSQE's GuiTrack, ported from Sound Space Quantum
# Editor Plus's editor.js renderTrack): the notes or objects along the song,
# with their position on a mini grid, beat ticks for the beat divisor, timing
# points, the waveform and the labels under it. Input is handled by the editor
# (this only draws); the control is twice the track's height, so the labels
# and timing point boxes under it are drawn here too.

const SSQEMap = preload("res://scripts/editor/ssqe/SSQEMap.gd")
const SSQESettings = preload("res://scripts/editor/ssqe/SSQESettings.gd")
const RM = SSQEMap.RenderMode
const SSQEAudio = preload("res://scripts/editor/ssqe/SSQEAudio.gd")

var ed

func _ready():
	mouse_filter = MOUSE_FILTER_IGNORE
	# the background and the waveform: one quad drawn by a shader, behind the
	# notes (SSQEAudio works out the waveform's levels on its thread)
	_wave = WaveLayer.new()
	_wave.name = "Waveform"
	_wave.show_behind_parent = true
	_wave.mouse_filter = MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = WAVE_SHADER
	_wave.material = m
	add_child(_wave)

# palette: [color1, color2, color3, color4, white, green, blue, light grey, red, grey, color5,
# color6 (preview), color7 (stored nodes)]
func col(i: int, a := 1.0) -> Color:
	var s: Dictionary = ed.s
	match i:
		0: return SSQESettings.color(s, "color1", a)
		1: return SSQESettings.color(s, "color2", a)
		2: return SSQESettings.color(s, "color3", a)
		3: return SSQESettings.color(s, "color4", a)
		4: return Color(1, 1, 1, a)
		5: return Color8(0, 255, 64, int(a * 255))
		6: return Color8(0, 128, 255, int(a * 255))
		7: return Color8(191, 191, 191, int(a * 255))
		8: return Color8(255, 0, 0, int(a * 255))
		9: return Color8(128, 128, 128, int(a * 255))
		10: return SSQESettings.color(s, "color5", a)
		11: return SSQESettings.color(s, "color6", a)
		12: return SSQESettings.color(s, "color7", a)
	return Color(1, 1, 1, a)

# the notes' colours: SSQE+'s own list (Settings > Colors) or the game's colour set
func _note_cols() -> Array:
	var s: Dictionary = ed.s
	if s.get("customNoteColors", false) and s.get("noteColors") is Array and not s.noteColors.empty():
		var out := []
		for c in s.noteColors:
			if c is Array and c.size() >= 3:
				out.append(Color8(int(c[0]), int(c[1]), int(c[2])))
		if not out.empty():
			return out
	var cols: Array = Rhythia.selected_colorset.colors if Rhythia.selected_colorset else []
	return cols if not cols.empty() else [Color8(255, 0, 255), Color8(0, 255, 200)]

var _cols_frame := -1
var _cols_cache: Array = []

func note_col(i, a := 1.0) -> Color:
	# worked out once a frame (called for every object drawn)
	var fr := Engine.get_frames_drawn()
	if fr != _cols_frame:
		_cols_frame = fr
		_cols_cache = _note_cols()
	var cols: Array = _cols_cache
	var c: Color = cols[int(i) % int(max(cols.size(), 1))] if not cols.empty() else Color(1, 1, 1)
	return Color(c.r, c.g, c.b, a)

func _line(a: Vector2, b: Vector2, c: Color, w := 1.0):
	if a.x == b.x:
		a.x = floor(a.x) + 0.5
		b.x = a.x
	draw_line(a, b, c, w)

# pts plus a rectangle's outline as 4 line segments (for draw_multiline)
static func _outline_pts(pts: PoolVector2Array, x: float, y: float, w: float, h: float) -> PoolVector2Array:
	var a := Vector2(x, y)
	var b := Vector2(x + w, y)
	var d := Vector2(x + w, y + h)
	var e := Vector2(x, y + h)
	pts.append(a); pts.append(b)
	pts.append(b); pts.append(d)
	pts.append(d); pts.append(e)
	pts.append(e); pts.append(a)
	return pts

func _stroke_box(x: float, y: float, w: float, h: float, c: Color):
	draw_rect(Rect2(x + 0.5, y + 0.5, w - 1, h - 1), c, false, 1.0)

func _diamond(cx: float, cy: float, r: float, fill, stroke, w := 2.0):
	var pts := PoolVector2Array([Vector2(cx, cy - r), Vector2(cx + r, cy), Vector2(cx, cy + r), Vector2(cx - r, cy)])
	if fill is Color:
		draw_colored_polygon(pts, fill)
	if stroke is Color:
		pts.append(pts[0])
		draw_polyline(pts, stroke, w, true)

static func comma(n: int) -> String:
	var neg := n < 0
	var s := str(abs(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if neg else "") + s + out

func _draw():
	if ed == null or ed.map == null:
		return
	var s: Dictionary = ed.s
	var map = ed.map
	var H: float = rect_size.y / 2
	var W: float = rect_size.x
	var note_size: float = H * 0.52
	var cell_gap: float = H * 0.14
	var ms_to_px: float = ed.ms_to_px()
	var px_to_ms: float = ed.px_to_ms()
	var current_time: float = ed.current_time()
	var total_time: float = ed.total_time()
	var current_pos := current_time * ms_to_px
	var cursor_pos: float = W * float(s.cursorPos) / 100.0
	var end_pos := cursor_pos - current_pos + total_time * ms_to_px + 1
	var min_ms := (-cursor_pos - note_size) * px_to_ms + current_time
	var max_ms := (W - cursor_pos) * px_to_ms + current_time
	var base_x := cursor_pos - current_pos
	ed.track_start_rel = max(0.0, (-cursor_pos * px_to_ms + current_time) / max(total_time, 1))
	ed.track_end_rel = min(1.0, ((W - cursor_pos) * px_to_ms + current_time) / max(total_time, 1))

	# background and waveform (their own layer, behind this one), and the edge
	_sync_wave(ed.waveform if s.waveform else null, base_x, ms_to_px, W, H)
	_stroke_box(0, 0, W, H, Color8(52, 52, 52))

	ed.hovering_object = null
	ed.hovering_duration = null
	var mx: float = ed.mouse.x
	var my: float = ed.mouse.y
	var labels := []
	var last_text := -1e9

	if ed.selecting:
		var xs: float = base_x + ed.select_ms_start * ms_to_px
		var xe: float = base_x + ed.select_ms_end * ms_to_px
		draw_rect(Rect2(min(xs, xe), 0, abs(xe - xs), H), col(5, 0.04))

	var dragging: bool = not ed.dragging_objects.empty() and ed.dragging_objects[0].id != 1
	var cell := note_size * 0.3
	var mark := note_size * 0.2

	if ed.render_notes():
		var notes = map.notes
		var r: Array = notes.search_range(min_ms, max_ms)
		var low: int = r[0]
		var high: int = r[1]
		var items: Array = notes.items
		for i in range(low, high):
			var x: float = base_x + items[i].ms * ms_to_px
			if not dragging and mx > x and mx < x + note_size and my > cell_gap and my < cell_gap + note_size:
				if ed.hovering_object == null:
					ed.hovering_object = items[i]
		var last_box := -1e9
		var any_hover: bool = ed.hovering_object != null
		# zoomed out, notes overlap: the small 3x3 grid inside a box is only
		# drawn when the box has room to show, and labels need room to be read
		# (every note's box, grid and label used to be drawn on top of each
		# other: 60 ms a frame zoomed out on a 2,000 note map)
		var box_gap: float = max(1.0, note_size * 0.35)
		var lf: DynamicFont = ed.font(int(round(H / 4 * 0.95)))
		var label_gap: float = max(8.0, lf.get_string_size("Note 00,000").x + 6.0) # (labels side by side, not on top of each other)
		var line_pts_on := PoolVector2Array()
		var line_pts_dim := PoolVector2Array()
		# a note's box and its 3x3 mini grid are two ready-made outlines, each
		# drawn with one call where the note is: an outlined draw_rect is slow
		# (10 a note were 50 ms a frame zoomed out)
		var tmpl_box := PoolVector2Array()
		tmpl_box = _outline_pts(tmpl_box, 0.5, 0.5, note_size - 1, note_size - 1)
		var tmpl_cells := PoolVector2Array()
		for k in range(9):
			tmpl_cells = _outline_pts(tmpl_cells, (2 - k % 3) * cell + note_size * 0.1 + 0.5, (k / 3) * cell + note_size * 0.1 + 0.5, mark - 1, mark - 1)
		var cols: Array = _note_cols()
		var ncols: int = cols.size()
		var last_drawn := -1e9
		for i in range(low, high):
			var n = items[i]
			var is_hovering: bool = ed.hovering_object == n
			var x: float = base_x + n.ms * ms_to_px
			# several notes on one pixel: only the first is drawn (selected and
			# hovered ones always are)
			if x - last_drawn < 1.0 and not is_hovering and not n.selected:
				continue
			last_drawn = x
			var a: float = 0.35 if n.ms < current_time - 1 else 1.0
			var c0: Color = cols[i % ncols]
			var c := Color(c0.r, c0.g, c0.b, a)
			var roomy: bool = x - last_box >= box_gap
			var spacious: bool = x - last_box >= note_size # (the mini grid only shows on a box of its own)
			if roomy or is_hovering or n.selected:
				draw_rect(Rect2(x, cell_gap, note_size, note_size), Color(c.r, c.g, c.b, a / 20.0))
				draw_set_transform(Vector2(x, cell_gap), 0, Vector2.ONE)
				draw_multiline(tmpl_box, c)
				if spacious or is_hovering:
					draw_multiline(tmpl_cells, Color(c.r, c.g, c.b, a * 0.45))
				draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
				last_box = x
			draw_rect(Rect2(x + (2 - n.x) * cell + note_size * 0.1, cell_gap + (2 - n.y) * cell + note_size * 0.1, mark, mark), c)
			if n.ghost:
				# (a ghost note: dots along its bottom)
				for k in range(3):
					draw_circle(Vector2(x + note_size * (0.3 + 0.2 * k), cell_gap + note_size * 0.92), max(1.0, note_size * 0.05), c)
			# the line under each note: all drawn at once below
			var lx: float = floor(x) + 0.5
			var lpts: PoolVector2Array = line_pts_on if (a >= 1.0 and (not any_hover or is_hovering)) else line_pts_dim
			lpts.append(Vector2(lx, H + 2))
			lpts.append(Vector2(lx, H * 1.4))
			if a >= 1.0 and (not any_hover or is_hovering):
				line_pts_on = lpts
			else:
				line_pts_dim = lpts
			if is_hovering:
				_stroke_box(x - 4, cell_gap - 4, note_size + 8, note_size + 8, col(5))
			elif n.selected:
				if dragging:
					var dx: float = base_x + n.drag_start_ms * ms_to_px
					_line(Vector2(dx, 0), Vector2(dx, H), col(7))
				else:
					_stroke_box(x - 4, cell_gap - 4, note_size + 8, note_size + 8, col(6))
			is_hovering = is_hovering or (dragging and n.selected)
			if x - label_gap > last_text or is_hovering:
				labels.append([x + 3, "Note " + comma(i + 1), comma(n.ms) + "ms", is_hovering])
				last_text = x
		if line_pts_dim.size() > 0:
			draw_multiline(line_pts_dim, col(4, 0.35))
		if line_pts_on.size() > 0:
			draw_multiline(line_pts_on, col(4, 1.0))
		# Chromia's lyrics (GRAPHICS > Lyrics): a small "T" over the track at each
		# one (they're moved and changed on the timeline in Extra Objects > Lyrics)
		var lr: float = max(4.0, cell_gap * 0.42)
		for o in map.special_objects.items:
			if (o.id != 15 and o.id != 30) or o.ms < min_ms:
				continue
			if o.ms > max_ms:
				break
			_draw_object_icon(o, Vector2(base_x + o.ms * ms_to_px + note_size / 2, cell_gap * 0.5), lr, col(2, 0.9))
	else:
		# Extra Objects: the notes stay in view (faint, under the objects), to
		# place SV, lyrics and the rest against them. Only to see: they can't
		# be picked or dragged here
		if map.render_mode == RM.SPECIAL:
			_draw_notes_faint(min_ms, max_ms, base_x, ms_to_px, cell_gap, note_size, cell, mark, current_time)
		var list = map.vfx_objects if map.render_mode == RM.VFX else map.special_objects
		var check_id: bool = map.render_mode == RM.SPECIAL and map.object_mode != SSQEMap.OBJ_DISABLED
		var indices := {}
		for o in list.items:
			if o.duration + o.ms < min_ms:
				continue
			if o.ms > max_ms:
				break
			if check_id and o.id != map.object_mode:
				continue
			var x: float = base_x + o.ms * ms_to_px
			if mx > x and mx < x + note_size and my > cell_gap and my < cell_gap + note_size and ed.hovering_object == null:
				ed.hovering_object = o
		var any_hover2: bool = ed.hovering_object != null
		for i in range(list.items.size()):
			var o = list.items[i]
			indices[o.id] = int(indices.get(o.id, 0)) + 1
			if o.duration + o.ms < min_ms:
				continue
			if o.ms > max_ms:
				break
			if check_id and o.id != map.object_mode:
				continue
			var is_hov: bool = ed.hovering_object == o or ed.hovering_duration == o
			var x: float = base_x + o.ms * ms_to_px
			var a: float = 0.35 if o.ms < current_time - 1 else 1.0
			var ci: int = (indices[o.id] - 1) if check_id else i
			var cc := note_col(ci, a)
			var cx := x + note_size / 2
			var cy := cell_gap + note_size / 2
			if o.has_duration:
				var width: float = o.duration * ms_to_px
				_line(Vector2(x + note_size, cy), Vector2(x + note_size + max(width - note_size, 0), cy), cc, 4)
				_diamond(x + width, cy, note_size / 4, cc, null)
				if abs(mx - x - width) < note_size / 4 and abs(my - cy) < note_size / 4 and ed.hovering_duration == null:
					ed.hovering_duration = o
				if ed.hovering_duration == o:
					_diamond(x + width, cy, note_size / 4 + 4, null, col(5), 1)
				elif ed.dragging_duration == o:
					_diamond(x + width, cy, note_size / 4 + 4, null, col(6), 1)
			draw_circle(Vector2(cx, cy), note_size / 2, Color(cc.r, cc.g, cc.b, a / 20.0))
			draw_arc(Vector2(cx, cy), note_size / 2, 0, TAU, 32, cc, 2, true)
			_draw_object_icon(o, Vector2(cx, cy), note_size * 0.38, cc)
			_line(Vector2(x + 0.5, H + 2), Vector2(x + 0.5, H * 1.4), col(4, a if (not any_hover2 or is_hov) else 0.35))
			if is_hov:
				draw_arc(Vector2(cx, cy), note_size / 2 + 4, 0, TAU, 32, col(5), 1, true)
			elif o.selected:
				if dragging:
					var dx2: float = base_x + o.drag_start_ms * ms_to_px
					_line(Vector2(dx2, 0), Vector2(dx2, H), col(7))
				else:
					draw_arc(Vector2(cx, cy), note_size / 2 + 4, 0, TAU, 32, col(6), 1, true)
			is_hov = is_hov or (dragging and o.selected)
			if x - 8 > last_text or is_hov:
				labels.append([x + 3, "%s %s" % [o.name, comma(indices[o.id])], comma(o.ms) + "ms", is_hov])
				last_text = x

	# Chromia's SV: the speed over the track, a green line (higher: faster; the
	# dotted line is normal speed)
	var svc = ed.sv_curve() if ed.has_method("sv_curve") else null
	if svc != null:
		var top: float = max(2.0, float(ed.sv_top))
		var pts := PoolVector2Array()
		var step := 3.0
		var x := 0.0
		while x <= W + step:
			var ms_at: float = (x - base_x) * px_to_ms
			pts.append(Vector2(x, _sv_y(svc.speed(ms_at), top, H)))
			x += step
		var one_y := _sv_y(1.0, top, H)
		var dx := 0.0
		while dx < W:
			_line(Vector2(dx, one_y), Vector2(min(dx + 6, W), one_y), Color(0.35, 1.0, 0.55, 0.3))
			dx += 12
		draw_polyline(pts, Color(0.35, 1.0, 0.55, 0.85), 2.0, true)

	# timing points and beat ticks
	var beat_div: float = map.beat_divisor + 1.0
	var multiplier := 1.0 if fmod(beat_div, 1.0) == 0 else 1.0 / fmod(beat_div, 1.0)
	var divisor := int(round(beat_div * multiplier))
	var multiple_of_two := divisor % 2 == 0
	var divisor_reset := int((divisor - 1) / 2) * 2
	var tick_gap := H - note_size - cell_gap
	var points: Array = map.timing_points
	var bpm_labels := []
	for i in range(points.size()):
		var point = points[i]
		if point.bpm <= 0:
			continue
		var start_x: float = base_x + point.ms * ms_to_px
		var ms_inc: float = 60000.0 / point.bpm * multiplier
		var half_inc := ms_inc / 2
		var sub_inc := ms_inc / divisor
		if mx > start_x and mx < start_x + H and my > H and my < H * 2 and ed.hovering_object == null:
			ed.hovering_object = point
		if point.ms <= total_time:
			var next_ms: float = min(points[i + 1].ms, total_time) if i + 1 < points.size() else total_time
			var total_ms: float = next_ms - point.ms
			var vis_start: float = max(0, min_ms - point.ms)
			var vis_end: float = min(total_ms, max_ms - point.ms)
			if vis_end > vis_start - ms_inc:
				var num_beats := int(total_ms / ms_inc)
				var num_half := int(total_ms / half_inc - num_beats) if multiple_of_two else 0
				var num_sub := int(total_ms / sub_inc - num_beats - num_half)
				var j0 := int(max(0, floor(vis_start / ms_inc) - 1))
				var j1 := int(min(num_beats, ceil(vis_end / ms_inc) + 1))
				for j in range(j0, j1):
					var x := start_x + ms_inc * (j + 1) * ms_to_px
					_line(Vector2(x, H), Vector2(x, H - tick_gap), col(1))
				for j in range(j0, min(num_half, j1)):
					var x2 := start_x + (ms_inc * j + half_inc) * ms_to_px
					_line(Vector2(x2, H - 3 * tick_gap / 5), Vector2(x2, H), col(2))
				if num_sub > 0 and divisor_reset > 0:
					# (the original's instancing loop: tick j sits at sub_inc * j + an increment that grows by
					# sub_inc at every reset and at every half beat; worked out directly so only the ticks on
					# screen are visited)
					var d2 := divisor / 2 - 1
					var lo := 0
					var hi := num_sub
					while lo < hi:
						var mid := (lo + hi) >> 1
						if start_x + _sub_tick(mid, sub_inc, divisor_reset, d2, multiple_of_two) * ms_to_px < 0:
							lo = mid + 1
						else:
							hi = mid
					for j in range(lo, num_sub):
						var x3 := start_x + _sub_tick(j, sub_inc, divisor_reset, d2, multiple_of_two) * ms_to_px
						if x3 > W:
							break
						_line(Vector2(x3, H - 3 * tick_gap / 10), Vector2(x3, H), col(0))
		_line(Vector2(start_x, 0), Vector2(start_x, H * 1.95), col(8))
		if ed.hovering_object == point:
			_stroke_box(start_x - 4, H, H, H, col(5))
		elif map.selected_point == point:
			_stroke_box(start_x - 4, H, H, H, col(6))
		bpm_labels.append([start_x + 3, SSQEMap.fmt(stepify(point.bpm, 0.001)) + " BPM", comma(point.ms) + "ms"])

	# song start, song end, cursor
	_line(Vector2(base_x, 0), Vector2(base_x, H), col(1))
	_line(Vector2(end_pos, 0), Vector2(end_pos, H), col(8))
	_line(Vector2(cursor_pos, 0), Vector2(cursor_pos, H), col(4, 0.75))
	if ed.selecting:
		var a1: float = base_x + ed.select_ms_start * ms_to_px
		var a2: float = base_x + ed.select_ms_end * ms_to_px
		_line(Vector2(a1, 0), Vector2(a1, H), col(5))
		_line(Vector2(a2, 0), Vector2(a2, H), col(5))

	# labels (GuiTrack.PostRender)
	var f: DynamicFont = ed.font(int(round(H / 4 * 0.95)))
	var any_label_hover := false
	for l in labels:
		if l[3]:
			any_label_hover = true
			break
	var asc := f.get_ascent()
	for l in labels:
		var al := 0.2 if (any_label_hover and not l[3]) else 1.0
		draw_string(f, Vector2(l[0], H + asc), l[1], col(0, al))
		draw_string(f, Vector2(l[0], H * 1.2 + asc), l[2], col(1, al))
	for l in bpm_labels:
		draw_string(f, Vector2(l[0], H + H / 2 + asc), l[1], col(0))
		draw_string(f, Vector2(l[0], H * 1.2 + H / 2 + asc), l[2], col(1))

# where sub tick j is, in ms after its timing point
static func _sub_tick(j: int, sub_inc: float, reset: int, d2: int, two: bool) -> float:
	var count := 1 + j / reset
	if two and j >= d2:
		count += (j - d2) / reset + 1
	return sub_inc * j + sub_inc * count

func _draw_notes_faint(min_ms: float, max_ms: float, base_x: float, ms_to_px: float, cell_gap: float, note_size: float, cell: float, mark: float, now: float):
	var notes = ed.map.notes
	var r: Array = notes.search_range(min_ms, max_ms)
	var cols: Array = _note_cols()
	var ncols: int = max(1, cols.size())
	var box_gap: float = max(1.0, note_size * 0.35)
	var last := -1e9
	var last_box := -1e9
	for i in range(r[0], r[1]):
		var n = notes.items[i]
		var x: float = base_x + n.ms * ms_to_px
		if x - last < 1.0:
			continue
		last = x
		var a: float = 0.14 if n.ms < now - 1 else 0.32
		var c0: Color = cols[i % ncols] if not cols.empty() else Color(1, 1, 1)
		if x - last_box >= box_gap:
			draw_rect(Rect2(x, cell_gap, note_size, note_size), Color(c0.r, c0.g, c0.b, a * 0.15))
			draw_rect(Rect2(x + 0.5, cell_gap + 0.5, note_size - 1, note_size - 1), Color(c0.r, c0.g, c0.b, a), false, 1.0)
			last_box = x
		draw_rect(Rect2(x + (2 - n.x) * cell + note_size * 0.1, cell_gap + (2 - n.y) * cell + note_size * 0.1, mark, mark), Color(c0.r, c0.g, c0.b, a))

# the extra objects' symbols (Sprites.png in SSQE)
# where a speed is on the track's SV line (top: the fastest it shows)
static func _sv_y(speed: float, top: float, h: float) -> float:
	return h * 0.96 - clamp(speed / top, 0.0, 1.0) * h * 0.86

func _draw_object_icon(o, c: Vector2, r: float, color: Color):
	match o.id:
		12: # beat: a circle
			draw_arc(c, r * 0.7, 0, TAU, 24, color, 2, true)
		13: # glide: an arrow
			var ang: float = [-PI / 2, 0, PI / 2, PI][clamp(o.direction, 0, 3)]
			var d := Vector2(cos(ang), sin(ang))
			var p := Vector2(-d.y, d.x)
			draw_line(c - d * r * 0.7, c + d * r * 0.7, color, 2, true)
			draw_line(c + d * r * 0.7, c + d * r * 0.2 + p * r * 0.45, color, 2, true)
			draw_line(c + d * r * 0.7, c + d * r * 0.2 - p * r * 0.45, color, 2, true)
		14: # mine: a diamond
			_diamond(c.x, c.y, r * 0.75, null, color, 2)
		31: # ghost note: a note's square with dots in it
			draw_rect(Rect2(c - Vector2(r * 0.6, r * 0.6), Vector2(r * 1.2, r * 1.2)), color, false, 2)
			for k in [-1, 0, 1]:
				draw_circle(c + Vector2(k * r * 0.3, 0), max(1.0, r * 0.1), color)
		15: # lyric: "T"
			draw_line(c + Vector2(-r * 0.6, -r * 0.6), c + Vector2(r * 0.6, -r * 0.6), color, 2, true)
			draw_line(c + Vector2(0, -r * 0.6), c + Vector2(0, r * 0.7), color, 2, true)
		33: # arrow: one, pointing its way
			var ra: float = -deg2rad(float(o.lstyle.get("rot", 0.0)))
			var ad := Vector2(cos(ra), sin(ra))
			var ap := Vector2(-ad.y, ad.x)
			draw_line(c - ad * r * 0.7, c + ad * r * 0.7, color, 2, true)
			draw_line(c + ad * r * 0.7, c + ad * r * 0.2 + ap * r * 0.45, color, 2, true)
			draw_line(c + ad * r * 0.7, c + ad * r * 0.2 - ap * r * 0.45, color, 2, true)
		30: # SV: ">>" (faster) or "<<" (slower), "||" stopped
			var w := r * 0.35
			if float(o.mult) <= 0.0:
				draw_line(c + Vector2(-w, -r * 0.6), c + Vector2(-w, r * 0.6), color, 2, true)
				draw_line(c + Vector2(w, -r * 0.6), c + Vector2(w, r * 0.6), color, 2, true)
			else:
				var dirx := 1.0 if float(o.mult) >= 1.0 else -1.0
				for ox in [-w, w * 0.6]:
					var tip := c + Vector2(ox * dirx + w * 0.5 * dirx, 0)
					draw_line(tip - Vector2(w * dirx, r * 0.55), tip, color, 2, true)
					draw_line(tip + Vector2(-w * dirx, r * 0.55), tip, color, 2, true)
		16: # fever: a flame-ish triangle
			draw_colored_polygon(PoolVector2Array([c + Vector2(0, -r * 0.8), c + Vector2(r * 0.6, r * 0.6), c + Vector2(-r * 0.6, r * 0.6)]), Color(color.r, color.g, color.b, color.a * 0.6))
		_:
			draw_circle(c, r * 0.25, color)

# The waveform: a shader draws the track's background and the waveform's
# bars (one a pixel, from the lowest to the highest point there) straight
# from the levels SSQEAudio works out on its thread when the song loads, one
# level for each zoom. Each frame only says where the song is and how far it's
# zoomed: nothing is built while you play, scroll or zoom. (Building the bars,
# as lines and then as pictures of each piece as it scrolled into view, is
# what made the editor stutter.)
const WAVE_SHADER = preload("res://scripts/editor/ssqe/waveform.shader")

class WaveLayer extends Control:
	var _white: ImageTexture
	func _ready():
		var img := Image.new()
		img.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color(1, 1, 1, 1))
		_white = ImageTexture.new()
		_white.create_from_image(img, 0)
		connect("resized", self, "update")
	func _draw():
		draw_texture_rect(_white, Rect2(Vector2.ZERO, rect_size), false)

var _wave: WaveLayer
var _wave_tex: ImageTexture = null
var _wave_tex_id := -1

func _sync_wave(wave, base_x: float, ms_to_px: float, W: float, H: float):
	if _wave == null:
		return
	if _wave.rect_size != Vector2(W, H) or _wave.rect_position != Vector2.ZERO:
		_wave.rect_position = Vector2.ZERO
		_wave.rect_size = Vector2(W, H)
	var m: ShaderMaterial = _wave.material
	m.set_shader_param("bg", Color8(39, 39, 39, int(ed.s.trackOpacity)))
	m.set_shader_param("width", W)
	m.set_shader_param("height", H)
	if not (wave is Dictionary) or not wave.has("levels"):
		m.set_shader_param("on", 0.0)
		return
	# the levels, as a picture, once for each waveform (a new song or detail)
	if _wave_tex_id != wave.level_id:
		_wave_tex_id = wave.level_id
		var img := Image.new()
		img.create_from_data(SSQEAudio.LEVEL_W, int(wave.level_rows), false, Image.FORMAT_LA8, wave.level_data)
		_wave_tex = ImageTexture.new()
		_wave_tex.create_from_image(img, 0) # (no filtering: each texel is a bar)
		m.set_shader_param("data", _wave_tex)
		m.set_shader_param("tex_w", float(SSQEAudio.LEVEL_W))
		m.set_shader_param("tex_h", float(wave.level_rows))
	# one bar a pixel at most: the level for this zoom
	var step_ms: float = wave.res * 1000.0
	var levels: Array = wave.levels
	var li := 0
	while step_ms * ms_to_px * pow(2, li) < 1.0 and li < levels.size() - 1:
		li += 1
	var offset: float = ed.music_offset() - 15.0
	m.set_shader_param("on", 1.0)
	m.set_shader_param("row0", float(levels[li][0]))
	m.set_shader_param("count", float(levels[li][1]))
	m.set_shader_param("origin", base_x + offset * ms_to_px)
	m.set_shader_param("step", step_ms * ms_to_px * pow(2, li))
	m.set_shader_param("classic", 1.0 if ed.s.classicWaveform else 0.0)
	m.set_shader_param("tint", col(3)) # (Color 4: the waveform)
