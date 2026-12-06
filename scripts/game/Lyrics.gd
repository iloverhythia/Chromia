extends Label3D

# A map's lyrics in a song (Chromia maps, .chrm: ChromiaMap.gd), shown as in
# Novastra: one line of text, by default white near the grid's bottom edge, in
# the grid's own space (it turns and moves with the grid, in VR too). The line
# is built from the lyrics up to the song's time by Nova's rules
# (ChromiaMap.lyric_state): words add on, "-" in front starts a new line, "-"
# at the end joins the next one as a syllable, Fade In / Fade Out.
#
# Each lyric can have a style (ChromiaMap.STYLE_DEFAULTS): where the line is,
# turned and tilted, its size, font, colors and outline, how long it stays,
# and how it pops in (from another size, turn, place, see-through, eased) and
# goes away. The line takes the style of the newest lyric in it. Each layer
# (ChromiaMap.lyric_layers) is a node of its own, so they show at the same time.

const CM = preload("res://scripts/content/ChromiaMap.gd")
const NOTO := "res://assets/font/Noto_Sans_JP/NotoSansJP-Medium.otf"
const GRID := 3.04 # (the grid's width, song.tscn's Outer)
const FONT_PX := 48
const PIXEL := 0.0028

var lyrics := []
var spawn: Spatial = null
var _shown := ""
var _fonts := {} # "font|weight|outline" -> DynamicFont
var _font_key := ""
var _look := "" # (what was last set from the style: set again only when it changes)
var _leave: Label3D = null # (a line going away while the next comes: lyric_state's leaving)

# added by the note spawner when the song's map has lyrics
static func attach(spawn_node: Spatial):
	var song = Rhythia.selected_song
	if song == null or spawn_node == null:
		return
	var list: Array = CM.lyrics_of(CM.read_song(song))
	if list.empty():
		return
	var script = load("res://scripts/game/Lyrics.gd")
	for layer in CM.lyric_layers(list):
		var l = script.new()
		l.name = "Lyrics" if int(layer[0]) == 0 else "Lyrics%d" % int(layer[0])
		l.lyrics = layer[1]
		l.spawn = spawn_node
		spawn_node.add_child(l)

func _ready():
	horizontal_alignment = ALIGN_CENTER
	vertical_alignment = VALIGN_CENTER
	autowrap = true
	modulate = Color(1, 1, 1, 0)
	text = ""
	# every letter the lyrics use is made now, in each font they use, while the
	# song loads, not the first time it shows (a new letter is a small stall)
	var chars_by_font := {}
	for l in lyrics:
		var k := _key_of(CM.full_style(l[4]))
		if not chars_by_font.has(k):
			chars_by_font[k] = {}
		for c in String(l[1]):
			chars_by_font[k][c] = true
	for k in chars_by_font:
		var f: DynamicFont = _font_for(k)
		if not chars_by_font[k].empty():
			f.get_string_size(PoolStringArray(chars_by_font[k].keys()).join(""))
	_apply_style(CM.full_style({}))
	load(CM.SSQE_MAP) # (its easing, for popping in: loaded now, not at the first pop)

static func _key_of(st: Dictionary) -> String:
	return "%s|%s|%d" % [st.font, st.weight, int(st.outline_size)]

func _font_for(k: String) -> DynamicFont:
	if _fonts.has(k):
		return _fonts[k]
	var p := k.split("|")
	var f := DynamicFont.new()
	var data = load(CM.font_path(p[0], p[1]))
	if data == null:
		data = load(NOTO)
	f.font_data = data
	if data != null and data.resource_path != NOTO:
		var fb = load(NOTO) # (Japanese and other letters the font doesn't have)
		if fb != null:
			f.add_fallback(fb)
	f.size = FONT_PX
	f.use_filter = true
	f.outline_size = int(p[2])
	f.outline_color = Color(1, 1, 1) # (its color is outline_modulate)
	_fonts[k] = f
	return f

# what stays the same while the style does: font, size, wrap width, alignment
func _apply_style(st: Dictionary):
	_style_node(self, st)

func _style_node(n: Label3D, st: Dictionary):
	n.font = _font_for(_key_of(st))
	n.pixel_size = PIXEL * float(st.size)
	n.width = GRID * float(st.width) / n.pixel_size
	n.horizontal_alignment = [ALIGN_LEFT, ALIGN_CENTER, ALIGN_RIGHT][int(clamp(int(st.align), 0, 2))]

func _process(_delta):
	if spawn == null or not is_instance_valid(spawn):
		return
	var ms: float = float(spawn.get("ms"))
	var r: Dictionary = CM.lyric_state(lyrics, ms)
	_show_on(self, r)
	var lv = r.get("leaving", {})
	if lv is Dictionary and not lv.empty():
		if _leave == null or not is_instance_valid(_leave):
			_leave = Label3D.new()
			_leave.name = "LyricsLeaving"
			_leave.vertical_alignment = VALIGN_CENTER
			_leave.autowrap = true
			get_parent().add_child(_leave)
		_leave.visible = true
		_show_on(_leave, lv)
	elif _leave != null and is_instance_valid(_leave):
		_leave.visible = false

# a line's state (ChromiaMap.lyric_state) on a label: this one, or the one going away
func _show_on(n: Label3D, r: Dictionary):
	var st: Dictionary = r.style
	var t: String = r.text
	var a: float = float(r.alpha) if t.strip_edges() != "" else 0.0
	var look := "%s|%s|%s|%s" % [_key_of(st), st.size, st.width, st.align]
	var had: String = String(n.get_meta("look")) if n.has_meta("look") else ""
	if look != had:
		n.set_meta("look", look)
		_style_node(n, st)
	if n.text != t:
		n.text = t
	# (the middle of the grid is (1, -1) in the spawner's space)
	var off: Vector2 = r.offset
	n.translation = Vector3(1.0 + (float(st.x) + off.x) * GRID / 2.0, -1.0 + (float(st.y) + off.y) * GRID / 2.0, float(st.z))
	n.rotation_degrees = Vector3(float(st.rx), float(st.ry), float(st.rot) + float(r.rot))
	var s: float = max(0.001, float(r.scale))
	n.scale = Vector3(s, s, s)
	var c: Color = CM.color_of(st.color, "ffffffff")
	var oc: Color = CM.color_of(st.outline, "8c000000")
	n.modulate = Color(c.r, c.g, c.b, c.a * a)
	n.outline_modulate = Color(oc.r, oc.g, oc.b, oc.a * a)
