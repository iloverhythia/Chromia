extends Reference

# Chromia maps (.chrm): a Sound Space map file (SSPM v2) with Chromia's own
# extras kept in it. A .chrm is a .sspm through and through (notes, song,
# cover and details where SSPM keeps them), so everything that takes a map
# takes it: the map list, multiplayer, sharing, the editor. The extras sit in
# the SSPM's "custom data" block under the key "chromia", as JSON:
#
#   {"version": 2,
#    "lyrics": [[ms, "text", fade_in, fade_out, {style}], ...],
#    "sv": [[ms, speed, transition_ms, easing_style, easing_direction], ...],
#    "ghost": [[ms, x, y, speed?], ...],
#    "note_sv": [[ms, x, y, speed], ...],
#    "arrows": [[ms, {arrow}], ...]}
#
# (version 1 had only the lyrics, without a style.) Other SSPM readers skip a
# custom data field they don't know, so a .chrm renamed to .sspm still plays
# elsewhere, without the extras. Maps the editor saves into the map list
# carry the extras the same way.
#
# Lyrics work as in Novastra (and SSQE's Nova lyrics, SSQEEditor.lyric_preview):
#   - each lyric adds its text to the line shown, after a space;
#   - "-" at the start of a lyric starts a new line in place of the shown one;
#   - "-" at the end joins the next lyric on without a space (a syllable);
#   - an empty lyric clears the line (with Fade Out: the line fades out first);
#   - Fade In: the line fades in from the lyric's time; Fade Out: it fades out.
# Each lyric can have a style (STYLE_DEFAULTS: where the line is, its turn,
# size, font, colors, how long it stays, and how it pops in and goes away).
# The line shown takes the style of the newest lyric in it; a style keeps only
# what differs from the defaults. Lyrics on different layers (style "layer")
# are textboxes of their own, shown at the same time: each layer follows the
# rules above with its own lyrics only (lyric_layers).
#
# Ghost notes: notes that look exactly like the map's notes (the same mesh,
# colors, approach, fade, SV and mods) but are never judged: no hit, no miss,
# no damage, no score, and not part of the map's notes (its note count, length,
# hash and leaderboard are the real notes only). x, y as the notes' (0..2).
# NoteManager draws them on a layer of their own.
#
# A note's own SV (note_sv; a ghost note's: its 4th number): that one note
# comes this much faster or slower than the map's SV has the others, and is
# still hit at its time. The note is the one at that time and place.
#
# Arrows: an arrow shown on the screen from its time, for a while (ARROW_DEFAULTS:
# where it is, which way it points, its size, color, how long it stays and
# fades). Only to look at: the game's Arrows.gd draws them, the editor's grid too.
#
# SV (scroll velocity, as in osu!mania): how fast the notes come at you from
# a time on. 1 is normal, 2 twice as fast, 0.5 half, 0 stops them where they
# are. A change can ease in over a time (transition_ms, with an easing from
# SSQEMap.EASING_STYLES / EASING_DIRECTIONS). Only how the notes are drawn
# changes: when to hit them stays the same. SvCurve.gd works out where
# a time is along the way (the speed added up), for the game and the editor.

const KEY := "chromia"
const VERSION := 2
const EXT := "chrm"
const FADE_MS := 1000.0
const SV_MIN := 0.0
const SV_MAX := 10.0
const MAX_SV_POINTS := 20000
const MAX_GHOSTS := 200000
const SSQE_MAP := "res://scripts/editor/ssqe/SSQEMap.gd"
const SSQEMapScript = preload("res://scripts/editor/ssqe/SSQEMap.gd") # (its easing)

# a lyric's style: what each part is when the lyric doesn't say.
#   x, y: the middle of the line on the grid (-1 left / bottom edge, 1 right / top edge)
#   z: towards you (+) or away; rot: turned (degrees); rx, ry: tilted
#   size: 1 normal; width: how wide before it wraps (1 = the grid's width)
#   align: 0 left, 1 center, 2 right; font / weight: HudFont.FONTS
#   color, outline: html colors (aarrggbb); outline_size: 0 none .. 12
#   fin_ms / fout_ms: how long Fade In / Fade Out take
#   dur: the line goes away this long after the lyric (0: stays until the next)
#   out_ms, out_scale, out_ease, out_dir: how it goes away then (shrinks or grows,
#     fades). With a going-away of its own (out_ms or out_scale set), a line
#     the next lyric replaces or clears goes away like that too, as the new
#     one comes (lyric_state's leaving), instead of vanishing at once
#   pop_ms: how long it takes to pop in; from pop_scale (size), pop_rot (turn),
#     pop_dx / pop_dy (moved) and pop_alpha (see-through) to how it is, with
#     pop_ease / pop_dir; pop_each: every lyric pops (else only a new line)
#   layer: which textbox (0..9): each layer is a line of its own, on screen at the same time
const STYLE_DEFAULTS := {
	"x": 0.0, "y": -0.74, "z": 0.02, "rot": 0.0, "rx": 0.0, "ry": 0.0,
	"size": 1.0, "width": 0.92, "align": 1, "font": "noto_jp", "weight": "regular",
	"color": "ffffffff", "outline": "8c000000", "outline_size": 3,
	"fin_ms": 1000, "fout_ms": 1000,
	"dur": 0, "out_ms": 300, "out_scale": 1.0, "out_ease": 3, "out_dir": 0,
	"pop_ms": 0, "pop_scale": 1.0, "pop_rot": 0.0, "pop_dx": 0.0, "pop_dy": 0.0, "pop_alpha": 1.0,
	"pop_ease": 2, "pop_dir": 1, "pop_each": false, "layer": 0,
}
# number parts: [lowest, highest, whole numbers]
const STYLE_RANGES := {
	"x": [-4.0, 4.0, false], "y": [-4.0, 4.0, false], "z": [-30.0, 10.0, false],
	"rot": [-720.0, 720.0, false], "rx": [-89.0, 89.0, false], "ry": [-89.0, 89.0, false],
	"size": [0.05, 8.0, false], "width": [0.1, 5.0, false], "align": [0, 2, true], "outline_size": [0, 12, true],
	"fin_ms": [0, 20000, true], "fout_ms": [0, 20000, true],
	"dur": [0, 120000, true], "out_ms": [0, 20000, true], "out_scale": [0.0, 8.0, false], "out_ease": [0, 10, true], "out_dir": [0, 2, true],
	"pop_ms": [0, 20000, true], "pop_scale": [0.0, 8.0, false], "pop_rot": [-720.0, 720.0, false],
	"pop_dx": [-4.0, 4.0, false], "pop_dy": [-4.0, 4.0, false], "pop_alpha": [0.0, 1.0, false],
	"pop_ease": [0, 10, true], "pop_dir": [0, 2, true], "layer": [0, 9, true],
}
const WEIGHTS := ["regular", "bold", "light", "black"]

# an arrow: what each part is when it doesn't say.
#   dur: how long it stays (ms; 0: until the song ends); fade: how long it
#     takes to fade in and out (ms)
#   x, y: its middle on the grid (-1 left / bottom edge, 1 right / top edge); z: towards you
#   rot: which way it points (degrees: 0 right, 90 up, 180 left, -90 down)
#   size: 1 = a quarter of the grid long
#   color, outline: html colors (aarrggbb)
const ARROW_DEFAULTS := {
	"dur": 2000, "fade": 150, "x": 0.0, "y": 0.0, "z": 0.03, "rot": 0.0, "size": 1.0,
	"color": "ffffffff", "outline": "b4000000",
}
const ARROW_RANGES := {
	"dur": [0, 600000, true], "fade": [0, 20000, true], "x": [-4.0, 4.0, false], "y": [-4.0, 4.0, false],
	"z": [-30.0, 10.0, false], "rot": [-720.0, 720.0, false], "size": [0.05, 8.0, false],
}
const MAX_ARROWS := 5000
const ARROW_LENGTH := 0.25 # (of the grid's width, at size 1)

# --- the extras from an editor map (SSQEMap) and back -------------------------------

# the editor map's lyrics and SV, times as the game plays them (with the map's export offset)
static func extras_from_map(m) -> Dictionary:
	var off := int(m.props.get("exportOffset", 0)) if m.props is Dictionary else 0
	var lyrics := []
	var sv := []
	var ghost := []
	var arrows := []
	for o in m.special_objects.items:
		if o.id == 15:
			var l := [int(max(0, o.ms + off)), String(o.text), bool(o.fade_in), bool(o.fade_out)]
			var st: Dictionary = clean_style(o.get("lstyle"))
			if not st.empty():
				l.append(st)
			lyrics.append(l)
		elif o.id == 30:
			sv.append([int(o.ms + off), sv_value(o.get("mult")), int(max(0, o.duration)), int(o.style), int(o.direction)])
		elif o.id == 31:
			# (the editor's x, y run 2..0 left to right; the map's 0..2)
			ghost.append(_with_nsv([int(max(0, o.ms + off)), stepify(2.0 - float(o.x), 0.0001), stepify(2.0 - float(o.y), 0.0001)], o))
		elif o.id == 33:
			# (the editor keeps how long it stays as the object's duration)
			var ast: Dictionary = o.lstyle.duplicate() if o.lstyle is Dictionary else {}
			ast["dur"] = int(o.duration)
			arrows.append([int(max(0, o.ms + off)), clean_arrow(ast)])
	# (while the map is edited its ghost notes are notes: SSQEMap.ghosts_out)
	var note_sv := []
	for n in m.notes.items:
		if bool(n.get("ghost")):
			ghost.append(_with_nsv([int(max(0, n.ms + off)), stepify(2.0 - float(n.x), 0.0001), stepify(2.0 - float(n.y), 0.0001)], n))
		elif n.get("nsv") != null and not is_equal_approx(float(n.nsv), 1.0):
			note_sv.append([int(max(0, n.ms + off)), stepify(2.0 - float(n.x), 0.0001), stepify(2.0 - float(n.y), 0.0001), note_sv_value(n.nsv)])
	lyrics.sort_custom(_ByMs, "less")
	sv.sort_custom(_ByMs, "less")
	ghost.sort_custom(_ByMs, "less")
	note_sv.sort_custom(_ByMs, "less")
	arrows.sort_custom(_ByMs, "less")
	if lyrics.empty() and sv.empty() and ghost.empty() and note_sv.empty() and arrows.empty():
		return {}
	var out := {"version": VERSION}
	if not lyrics.empty():
		out["lyrics"] = lyrics
	if not sv.empty():
		out["sv"] = sv
	if not ghost.empty():
		out["ghost"] = ghost
	if not note_sv.empty():
		out["note_sv"] = note_sv
	if not arrows.empty():
		out["arrows"] = arrows
	return out

# a ghost note's entry, with its own SV when it has one
static func _with_nsv(g: Array, o) -> Array:
	if o.get("nsv") != null and not is_equal_approx(float(o.nsv), 1.0):
		g.append(note_sv_value(o.nsv))
	return g

static func add_to_map(m, extras: Dictionary):
	var SSQEMap = load(SSQE_MAP)
	var off := int(m.props.get("exportOffset", 0)) if m.props is Dictionary else 0
	for l in lyrics_of(extras):
		var o = SSQEMap.lyric(int(l[0]) - off, String(l[1]), bool(l[2]), bool(l[3]))
		if l.size() > 4 and l[4] is Dictionary and not l[4].empty():
			o.lstyle = l[4].duplicate(true)
		m.special_objects.add(o)
	for p in sv_of(extras):
		m.special_objects.add(SSQEMap.sv(int(p[0]) - off, float(p[1]), int(p[2]), int(p[3]), int(p[4])))
	for g in ghosts_of(extras):
		var go = SSQEMap.ghost(2.0 - float(g[1]), 2.0 - float(g[2]), int(g[0]) - off)
		go.nsv = float(g[3])
		m.special_objects.add(go)
	# (put on their notes when the map is opened: SSQEMap.ghosts_to_notes)
	for p in note_svs_of(extras):
		m.special_objects.add(SSQEMap.note_sv(2.0 - float(p[1]), 2.0 - float(p[2]), int(p[0]) - off, float(p[3])))
	for a in arrows_of(extras):
		m.special_objects.add(SSQEMap.arrow(int(a[0]) - off, a[1]))
	m.special_objects.sort()

class _ByMs:
	static func less(a, b) -> bool:
		return float(a[0]) < float(b[0])

static func to_text(extras: Dictionary) -> String:
	return to_json(extras) if not extras.empty() else ""

# [[ms, text, fade_in, fade_out, style], ...] from the extras (checked: odd
# entries are left out; style is {} for the defaults)
static func lyrics_of(extras) -> Array:
	var out := []
	if not (extras is Dictionary) or not (extras.get("lyrics") is Array):
		return out
	for l in extras.lyrics:
		if l is Array and l.size() >= 2 and (l[0] is float or l[0] is int):
			out.append([float(l[0]), String(l[1]).substr(0, 500), bool(l[2]) if l.size() > 2 else false, bool(l[3]) if l.size() > 3 else false,
				clean_style(l[4]) if l.size() > 4 else {}])
		if out.size() >= 20000:
			break
	out.sort_custom(_ByMs, "less")
	return out

# [[ms, speed, transition_ms, style, direction], ...] from the extras (checked)
static func sv_of(extras) -> Array:
	var out := []
	if not (extras is Dictionary) or not (extras.get("sv") is Array):
		return out
	for p in extras.sv:
		if p is Array and p.size() >= 2 and (p[0] is float or p[0] is int) and (p[1] is float or p[1] is int):
			out.append([float(p[0]), sv_value(p[1]), int(clamp(float(p[2]) if p.size() > 2 and (p[2] is float or p[2] is int) else 0.0, 0, 600000)),
				int(clamp(float(p[3]) if p.size() > 3 and (p[3] is float or p[3] is int) else 0.0, 0, 10)),
				int(clamp(float(p[4]) if p.size() > 4 and (p[4] is float or p[4] is int) else 0.0, 0, 2))])
		if out.size() >= MAX_SV_POINTS:
			break
	out.sort_custom(_ByMs, "less")
	return out

# [[ms, x, y, speed], ...] from the extras (checked), in time order (speed:
# its own SV, 1 when it has none)
static func ghosts_of(extras) -> Array:
	var out := []
	if not (extras is Dictionary) or not (extras.get("ghost") is Array):
		return out
	for g in extras.ghost:
		if g is Array and g.size() >= 3 and (g[0] is float or g[0] is int) and (g[1] is float or g[1] is int) and (g[2] is float or g[2] is int):
			out.append([float(g[0]), clamp(float(g[1]), -10.0, 12.0), clamp(float(g[2]), -10.0, 12.0), note_sv_value(g[3]) if g.size() > 3 else 1.0])
		if out.size() >= MAX_GHOSTS:
			break
	out.sort_custom(_ByMs, "less")
	return out

# notes' own SV: [[ms, x, y, speed], ...] from the extras (checked), in time order
static func note_svs_of(extras) -> Array:
	var out := []
	if not (extras is Dictionary) or not (extras.get("note_sv") is Array):
		return out
	for p in extras.note_sv:
		if p is Array and p.size() >= 4 and (p[0] is float or p[0] is int) and (p[1] is float or p[1] is int) and (p[2] is float or p[2] is int):
			out.append([float(p[0]), clamp(float(p[1]), -10.0, 12.0), clamp(float(p[2]), -10.0, 12.0), note_sv_value(p[3])])
		if out.size() >= MAX_GHOSTS:
			break
	out.sort_custom(_ByMs, "less")
	return out

# [[ms, {arrow: every part}], ...] from the extras (checked), in time order
static func arrows_of(extras) -> Array:
	var out := []
	if not (extras is Dictionary) or not (extras.get("arrows") is Array):
		return out
	for a in extras.arrows:
		if a is Array and a.size() >= 1 and (a[0] is float or a[0] is int):
			out.append([float(a[0]), full_arrow(clean_arrow(a[1] if a.size() > 1 else {}))])
		if out.size() >= MAX_ARROWS:
			break
	out.sort_custom(_ByMs, "less")
	return out

# an arrow with only what differs from the defaults (checked, numbers in their range)
static func clean_arrow(st) -> Dictionary:
	var out := {}
	if not (st is Dictionary):
		return out
	for k in st:
		if not ARROW_DEFAULTS.has(k):
			continue
		var d = ARROW_DEFAULTS[k]
		var v = st[k]
		if ARROW_RANGES.has(k):
			if not (v is float or v is int):
				continue
			var r: Array = ARROW_RANGES[k]
			var f: float = clamp(float(v), float(r[0]), float(r[1]))
			v = int(round(f)) if r[2] else stepify(f, 0.001)
			if float(v) == float(d):
				continue
		else:
			v = String(v).lstrip("#").to_lower()
			if not v.is_valid_html_color() or v == d:
				continue
		out[k] = v
	return out

static func full_arrow(st) -> Dictionary:
	var out: Dictionary = ARROW_DEFAULTS.duplicate()
	if st is Dictionary:
		for k in st:
			if out.has(k):
				out[k] = st[k]
	return out

# how much an arrow ([ms, full_arrow]) shows at a time: 0 (not there) .. 1
static func arrow_alpha(a: Array, ms: float) -> float:
	var t: float = ms - float(a[0])
	if t < 0.0:
		return 0.0
	var st: Dictionary = a[1]
	var fade: float = float(st.fade)
	var dur: float = float(st.dur)
	var al := 1.0
	if fade > 0.0:
		al = min(1.0, t / fade)
	if dur > 0.0:
		if t >= dur:
			return 0.0
		if fade > 0.0:
			al = min(al, (dur - t) / fade)
	return clamp(al, 0.0, 1.0)

# the arrow's outline as points: 1 long, its middle at 0, pointing right (+x)
static func arrow_shape() -> PoolVector2Array:
	return PoolVector2Array([Vector2(-0.5, -0.085), Vector2(0.08, -0.085), Vector2(0.08, -0.26), Vector2(0.5, 0.0),
		Vector2(0.08, 0.26), Vector2(0.08, 0.085), Vector2(-0.5, 0.085)])

# the same shape grown by its outline (w: how much, in the same units)
static func arrow_outline_shape(w: float) -> PoolVector2Array:
	var grown: Array = Geometry.offset_polygon_2d(arrow_shape(), w, Geometry.JOIN_MITER)
	return grown[0] if not grown.empty() else arrow_shape()

# a note's own SV: 0.1 to 10 (never 0: a note that never came would never be seen)
static func note_sv_value(v) -> float:
	var f := float(v) if (v is float or v is int) else 1.0
	return stepify(clamp(f, 0.1, SV_MAX), 0.001)

static func sv_value(v) -> float:
	var f := float(v) if (v is float or v is int) else 1.0
	return stepify(clamp(f, SV_MIN, SV_MAX), 0.001)

# --- lyric styles ---------------------------------------------------------------------

# a style with only what differs from the defaults (checked: unknown parts and
# odd values are left out, numbers kept in their range)
static func clean_style(st) -> Dictionary:
	var out := {}
	if not (st is Dictionary):
		return out
	for k in st:
		if not STYLE_DEFAULTS.has(k):
			continue
		var d = STYLE_DEFAULTS[k]
		var v = st[k]
		if STYLE_RANGES.has(k):
			if not (v is float or v is int):
				continue
			var r: Array = STYLE_RANGES[k]
			var f: float = clamp(float(v), float(r[0]), float(r[1]))
			v = int(round(f)) if r[2] else stepify(f, 0.001)
			if float(v) == float(d):
				continue
		elif d is bool:
			v = bool(v)
			if v == d:
				continue
		elif k == "color" or k == "outline":
			v = String(v).lstrip("#").to_lower()
			if not v.is_valid_html_color() or v == d:
				continue
		elif k == "weight":
			v = String(v)
			if not (v in WEIGHTS) or v == d:
				continue
		elif k == "font":
			v = String(v).substr(0, 40)
			if v == d or v == "" or v == "custom":
				continue
		out[k] = v
	return out

# a style with every part (the defaults where it says nothing)
static func full_style(st) -> Dictionary:
	var out: Dictionary = STYLE_DEFAULTS.duplicate()
	if st is Dictionary:
		for k in st:
			if out.has(k):
				out[k] = st[k]
	return out

static func color_of(html, fallback: String) -> Color:
	var s := String(html).lstrip("#")
	return Color(s) if s.is_valid_html_color() else Color(fallback)

# the font file for a style's font and weight (HudFont.FONTS; Noto Sans JP when
# it has no such font)
static func font_path(font_id: String, weight: String) -> String:
	if font_id == "default":
		var lato := {"regular": "res://assets/font/Lato/Lato-Regular.ttf", "bold": "res://assets/font/Lato/Lato-Bold.ttf",
			"black": "res://assets/font/Lato/Lato-Black.ttf", "light": "res://assets/font/Lato/Lato-Light.ttf"}
		return lato.get(weight, lato.regular)
	for f in load("res://scripts/HudFont.gd").FONTS:
		if f[0] == font_id and f[2] is Dictionary and not f[2].empty():
			return f[2].get(weight, f[2].get("regular", ""))
	return "res://assets/font/Noto_Sans_JP/NotoSansJP-Medium.otf"

static func ease01(t: float, style: int, direction: int) -> float:
	return SSQEMapScript.ease_value(0.0, 1.0, clamp(t, 0.0, 1.0), style, direction)

# --- reading them from a map file ---------------------------------------------------

# the extras in an SSPM v2 / .chrm file ({} when it has none or isn't one)
static func read_file(path: String) -> Dictionary:
	if path == "":
		return {}
	var f := File.new()
	if f.open(path, File.READ) != OK:
		return {}
	var out := {}
	if f.get_len() > 128 and f.get_buffer(4) == PoolByteArray([83, 83, 43, 109]) and f.get_16() == 2:
		f.seek(48) # (after the header's fixed part: the offsets, custom data first)
		var at := f.get_64()
		var length := f.get_64()
		var end := at + length
		if at > 0 and length > 2 and end <= f.get_len():
			f.seek(at)
			var count := f.get_16()
			var reader = load("res://scripts/content/game/Song.gd").new()
			for i in range(min(count, 64)):
				var klen := f.get_16()
				if klen <= 0 or klen > 64 or f.get_position() + klen > end:
					break
				var key := f.get_buffer(klen).get_string_from_utf8()
				var v = reader.read_data_type(f, false, false)
				if f.get_position() > end:
					break
				if key == KEY and v is String:
					var p := JSON.parse(v)
					if p.error == OK and p.result is Dictionary:
						out = p.result
					break
	f.close()
	return out

static func read_song(song) -> Dictionary:
	if song == null:
		return {}
	var path := String(song.get("filePath")) if song.get("filePath") != null else ""
	if path == "" or not File.new().file_exists(path):
		return {}
	return read_file(path)

# --- what the lyrics show at a time (Nova's rules) ----------------------------------

# the lyrics split by layer: [[layer, [lyrics on it, in time order]], ...], layers in order
static func lyric_layers(lyrics: Array) -> Array:
	var by := {}
	for l in lyrics:
		var st = l[4] if l.size() > 4 else {}
		var k: int = int(clamp(int(st.get("layer", 0)), 0, 9)) if st is Dictionary else 0
		if not by.has(k):
			by[k] = []
		by[k].append(l)
	var keys := by.keys()
	keys.sort()
	var out := []
	for k in keys:
		out.append([k, by[k]])
	return out

# lyrics: lyrics_of(...); ms: the song's time -> [text, alpha]
static func lyric_at(lyrics: Array, ms: float) -> Array:
	var r := lyric_state(lyrics, ms)
	return [r.text, r.alpha]

# the line at a time, with its style and how far it has popped in or gone away:
# {text, alpha, style (every part), scale, rot (added turn), offset (Vector2,
# grid units), index (the newest lyric in it, -1: none), leaving (the line
# before it while it goes away: {text, alpha, style, scale, rot, offset}, or {})}
static func lyric_state(lyrics: Array, ms: float) -> Dictionary:
	var out := {"text": "", "alpha": 0.0, "style": STYLE_DEFAULTS, "scale": 1.0, "rot": 0.0, "offset": Vector2.ZERO, "index": -1, "leaving": {}}
	if lyrics.empty() or ms < float(lyrics[0][0]):
		return out
	var prev = null
	var cur = null
	var text := ""
	var alpha := 1.0
	var fading_in := false
	var line_at := 0.0
	var idx := -1
	var leave := {} # (the last line replaced or cleared: {text, src (its newest lyric), at, alpha})
	for i in range(lyrics.size()):
		var l: Array = lyrics[i]
		if float(l[0]) > ms:
			break
		var text_was := text
		var alpha_was := alpha
		prev = cur
		cur = l
		idx = i
		var st: Dictionary = l[4] if l.size() > 4 and l[4] is Dictionary else {}
		var fin: float = max(1.0, float(st.get("fin_ms", FADE_MS)))
		var fout: float = max(1.0, float(st.get("fout_ms", FADE_MS)))
		var fi: bool = l[2]
		var fo: bool = l[3]
		if fo:
			alpha = 1.0 - clamp((ms - float(l[0])) / fout, 0.0, 1.0)
			fading_in = false
		elif fi:
			alpha = clamp((ms - float(l[0])) / fin, 0.0, 1.0)
			fading_in = true
		elif not fading_in:
			alpha = 1.0
		var ct: String = l[1]
		if ct.strip_edges() != "":
			if prev != null and String(prev[1]).strip_edges() == "":
				text = ct
				if text.begins_with("-"):
					text = text.substr(1)
				line_at = float(l[0])
			elif ct.begins_with("-"):
				text = ct.substr(1)
				line_at = float(l[0])
			elif text.ends_with("-"):
				text = text.substr(0, text.length() - 1) + ct
			elif text.strip_edges() != "":
				text += " " + ct
			else:
				text = ct
				line_at = float(l[0])
		elif not fo:
			text = ct
		# (a line the lyric ended: replaced by a new one, or cleared)
		if prev != null and text_was.strip_edges() != "" and (ct.begins_with("-") or (ct.strip_edges() == "" and not fo)):
			leave = {"text": text_was.trim_suffix("-"), "src": prev, "at": float(l[0]), "alpha": alpha_was}
	if not leave.empty():
		out.leaving = _leaving(leave, ms)
	if text.ends_with("-"):
		text = text.substr(0, text.length() - 1)
	var style := full_style(cur[4] if cur != null and cur.size() > 4 else {})
	out.style = style
	out.index = idx
	if text.strip_edges() == "":
		return out
	var scale := 1.0
	var rot := 0.0
	var offset := Vector2.ZERO
	# popping in: from its pop size, turn, place and see-through to how it is
	var pop_ms := float(style.pop_ms)
	if pop_ms > 0:
		var since: float = ms - (float(cur[0]) if style.pop_each else line_at)
		var e := ease01(since / pop_ms, int(style.pop_ease), int(style.pop_dir))
		scale = lerp(float(style.pop_scale), 1.0, e)
		rot = lerp(float(style.pop_rot), 0.0, e)
		offset = Vector2(float(style.pop_dx), float(style.pop_dy)) * (1.0 - e)
		alpha *= lerp(float(style.pop_alpha), 1.0, clamp(since / pop_ms, 0.0, 1.0))
	# its time up (dur): it goes away (shrinking or growing, fading)
	var dur := float(style.dur)
	if dur > 0:
		var gone: float = ms - (float(cur[0]) + dur)
		if gone >= 0:
			var q: float = gone / max(1.0, float(style.out_ms))
			if q >= 1.0:
				return out
			scale *= lerp(1.0, float(style.out_scale), ease01(q, int(style.out_ease), int(style.out_dir)))
			alpha *= 1.0 - q
	out.text = text
	out.alpha = clamp(alpha, 0.0, 1.0)
	out.scale = max(0.0, scale)
	out.rot = rot
	out.offset = offset
	return out

# a replaced or cleared line going away (lyric_state), or {}: it has no
# going-away of its own, it went already (its time up: dur), or it's over
static func _leaving(lv: Dictionary, ms: float) -> Dictionary:
	var src: Array = lv.src
	var raw: Dictionary = src[4] if src.size() > 4 and src[4] is Dictionary else {}
	if not (raw.has("out_ms") or raw.has("out_scale")):
		return {} # (as before: gone at once)
	var st := full_style(raw)
	var from: float = float(lv.at)
	var dur := float(st.dur)
	if dur > 0:
		var due: float = float(src[0]) + dur
		if due <= from:
			return {} # (gone already)
	var q: float = (ms - from) / max(1.0, float(st.out_ms))
	if q < 0.0 or q >= 1.0:
		return {}
	var e := ease01(q, int(st.out_ease), int(st.out_dir))
	return {"text": String(lv.text), "alpha": clamp(float(lv.alpha) * (1.0 - q), 0.0, 1.0), "style": st,
		"scale": max(0.0, lerp(1.0, float(st.out_scale), e)), "rot": 0.0, "offset": Vector2.ZERO}
