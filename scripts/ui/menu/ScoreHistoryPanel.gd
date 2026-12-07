extends Control
# "History" view on the map screen: your previous attempts on the selected map,
# best first. Sits in the same slot as the Best Attempt / PB box (EndInfo), with
# a small "Best | History" switch in the empty strip just above both (left of
# the "Modifiers" title).
#
# Hooked up from SongInfoScreen._ready() with ScoreHistoryPanel.attach(self).

const ScoreHistory = preload("res://scripts/ScoreHistory.gd")
const UI_THEME = preload("res://uitheme.tres")
const FONT_REGULAR = preload("res://assets/font/Lato/Lato-Regular.ttf")
const FONT_BOLD = preload("res://assets/font/Lato/Lato-Bold.ttf")
const FONT_BLACK = preload("res://assets/font/Lato/Lato-Black.ttf")
const FONT_JP = preload("res://assets/font/Noto_Sans_JP/NotoSansJP-Medium.otf")

const PREFS_PATH = "user://chromia/score_history/ui.cfg"
const MODE_BEST = 0
const MODE_HISTORY = 1
const MODE_BOARD = 2 # the map's leaderboard (ranked maps): everyone's best pass, from the server
const TAB_ORDER = [MODE_BEST, MODE_BOARD, MODE_HISTORY]
const SWITCH_H = 28
# The slot's rect is wider than what's visible: the sidebar covers its left
# edge and the Mods box's labels hang over its right edge.
const PAD_L = 19
const PAD_R = 40
# Header sits above the slot, in the gap between the separator and the PB box.
const HEAD_Y = -34
# Keep the list clear of the version label in the bottom left corner.
const BOTTOM_CLEAR = 76

const C_TEXT = Color(0.898039, 0.94902, 1, 1)
const C_DIM = Color(0.898039, 0.94902, 1, 0.6)
const C_ACCENT = Color(1, 0.756863, 0.960784)
const C_LILAC = Color(0.764706, 0.65098, 0.8)
const RANK_COLORS = [Color(1, 0.82, 0.36), Color(0.82, 0.86, 0.94), Color(0.9, 0.6, 0.38)]

var end_info: Control
var mode: int = MODE_BEST
var hide_failed: bool = false
var newest_first: bool = false # (History: your latest plays at the top, not your best)

var _rows: VBoxContainer
var _rows_wrap: MarginContainer
var _scroll: ScrollContainer
var _empty: Label
var _hide_box: CheckBox
var _newest_box: CheckBox
var _head: HBoxContainer
var _switches: Array = [] # [[best_btn, hist_btn], ...]

var _loaded_id: String = ""
var _entries: Array = []
var _dirty: bool = true

var _f_name: DynamicFont
var _f_small: DynamicFont
var _f_rank: DynamicFont
var _f_grade: DynamicFont
var _f_tab: DynamicFont
var _f_avatar: DynamicFont
var _f_acc: DynamicFont

static func attach(screen: Node) -> Node:
	var ei = screen.get_node_or_null("RS/H2/EndInfo")
	if ei == null or not is_instance_valid(ei):
		return null
	var p = load("res://scripts/ui/menu/ScoreHistoryPanel.gd").new()
	p.name = "ScoreHistory"
	p.end_info = ei
	var h2 = ei.get_parent()
	h2.add_child(p)
	h2.move_child(p, ei.get_index() + 1)
	return p

func _font(data, size: int) -> DynamicFont:
	var f := DynamicFont.new()
	f.font_data = data
	f.size = size
	f.use_filter = true
	f.add_fallback(FONT_JP)
	return f

func _ready():
	theme = UI_THEME
	_f_name = _font(FONT_BOLD, 19)
	_f_small = _font(FONT_REGULAR, 15)
	_f_rank = _font(FONT_BLACK, 15)
	_f_grade = _font(FONT_BLACK, 32)
	_f_tab = _font(FONT_BOLD, 15)
	_f_avatar = _font(FONT_BLACK, 19)
	_f_acc = _font(FONT_BOLD, 15)

	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	rect_min_size = Vector2(274, 280)
	size_flags_stretch_ratio = 30 # (the whole row's spare width, not the dividers')
	mouse_filter = MOUSE_FILTER_IGNORE

	_load_prefs()

	# Switch + "Hide failed" for this view.
	var head := HBoxContainer.new()
	_head = head
	head.add_constant_override("separation", 12)
	head.add_child(_make_switch())
	_hide_box = CheckBox.new()
	_hide_box.text = "Hide failed"
	_hide_box.pressed = hide_failed
	_hide_box.focus_mode = FOCUS_NONE
	_hide_box.add_font_override("font", _f_tab)
	_hide_box.hint_tooltip = "Only show passed attempts"
	_hide_box.connect("toggled", self, "_on_hide_failed")
	head.add_child(_hide_box)
	_newest_box = CheckBox.new()
	_newest_box.text = "Newest first"
	_newest_box.pressed = newest_first
	_newest_box.focus_mode = FOCUS_NONE
	_newest_box.add_font_override("font", _f_tab)
	_newest_box.hint_tooltip = "Your latest plays at the top (instead of your best)"
	_newest_box.connect("toggled", self, "_on_newest_first")
	head.add_child(_newest_box)
	# the leaderboard's device dropdown (LbModes.gd), only on the Leaderboard tab
	_dev_box = load("res://scripts/ui/LbModes.gd").make(self, "_on_board_device", _f_tab)
	_dev_box.visible = mode == MODE_BOARD
	head.add_child(_dev_box)
	add_child(head)

	_scroll = ScrollContainer.new()
	_scroll.scroll_horizontal_enabled = false
	add_child(_scroll)
	# Rows keep clear of the scrollbar's lane even when it's hidden, so the
	# grade letters never slide under the Mods box's labels.
	_rows_wrap = MarginContainer.new()
	_rows_wrap.size_flags_horizontal = SIZE_EXPAND_FILL
	_rows_wrap.mouse_filter = MOUSE_FILTER_IGNORE
	_scroll.add_child(_rows_wrap)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = SIZE_EXPAND_FILL
	_rows.add_constant_override("separation", 6)
	_rows_wrap.add_child(_rows)
	var vbar = _scroll.get_v_scrollbar()
	if vbar != null:
		vbar.connect("visibility_changed", self, "_on_vbar_visibility")
	_on_vbar_visibility()

	_empty = Label.new()
	_empty.align = Label.ALIGN_CENTER
	_empty.autowrap = true
	_empty.add_font_override("font", _f_name)
	_empty.add_color_override("font_color", C_DIM)
	_empty.size_flags_horizontal = SIZE_EXPAND_FILL
	_rows.add_child(_empty)

	connect("resized", self, "_layout")
	_layout()

	# Same switch, same spot, above the Best Attempt box.
	if is_instance_valid(end_info):
		var sw = _make_switch()
		sw.rect_position = Vector2(PAD_L, HEAD_Y)
		end_info.add_child(sw)
		end_info.connect("visibility_changed", self, "_on_end_info_visibility")

	Rhythia.connect("selected_song_changed", self, "_on_song_changed")
	set_process(false)

	# Coming back from a song: show the result box first, the attempt is
	# already in the history for when you switch.
	if ScoreHistory.take_just_ended() or Rhythia.just_ended_song:
		_set_mode(MODE_BEST, false)
	else:
		_set_mode(mode, false)

func _layout():
	if _scroll == null: return
	_head.rect_position = Vector2(PAD_L, HEAD_Y)
	_head.rect_size = Vector2(0, SWITCH_H)
	var mods = get_parent().get_node_or_null("Mods") if get_parent() != null else null
	var pad_r = PAD_R if (mods is Control and mods.visible) else 12 # (nothing hangs over with the Modifiers box hidden)
	var w = max(rect_size.x - PAD_L - pad_r, 120)
	if not (mods is Control and mods.visible):
		w = max(w * 2.0 / 3.0, 274 - PAD_L - PAD_R) # (the whole row was too wide: two thirds of it)
	var h = rect_size.y
	var vp = get_viewport()
	if vp != null:
		var bottom = vp.get_visible_rect().size.y - BOTTOM_CLEAR
		h = min(h, bottom - get_global_rect().position.y)
	_scroll.rect_position = Vector2(PAD_L, 0)
	_scroll.rect_size = Vector2(w, max(h, 120))

func _on_vbar_visibility():
	if _rows_wrap == null: return
	var vbar = _scroll.get_v_scrollbar()
	var bar_w = 0.0
	if vbar != null and not vbar.visible:
		bar_w = max(vbar.get_combined_minimum_size().x, 10)
	_rows_wrap.add_constant_override("margin_right", int(bar_w) + 2)

func _make_switch() -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_constant_override("separation", 2)
	var group := ButtonGroup.new()
	var pair := {} # mode -> button
	for i in TAB_ORDER:
		var b := Button.new()
		b.text = ["Best", "History", "Leaderboard"][i]
		b.toggle_mode = true
		b.group = group
		b.focus_mode = FOCUS_NONE
		b.rect_min_size = Vector2([58, 76, 108][i], SWITCH_H)
		b.add_font_override("font", _f_tab)
		b.connect("pressed", self, "_set_mode", [i, true])
		h.add_child(b)
		pair[i] = b
	_switches.append(pair)
	return h

func _set_mode(m: int, save: bool = true):
	mode = m
	for pair in _switches:
		for i in pair:
			if is_instance_valid(pair[i]):
				pair[i].pressed = (i == mode)
				pair[i].modulate = Color(1, 1, 1, 1) if i == mode else Color(1, 1, 1, 0.5)
	if is_instance_valid(end_info):
		var want_end = (mode == MODE_BEST)
		if end_info.visible != want_end:
			end_info.visible = want_end
	visible = (mode != MODE_BEST)
	_show_mods(mode == MODE_BEST)
	if is_instance_valid(_hide_box):
		_hide_box.visible = mode == MODE_HISTORY
	if is_instance_valid(_newest_box):
		_newest_box.visible = mode == MODE_HISTORY
	if is_instance_valid(_dev_box):
		_dev_box.visible = mode == MODE_BOARD
		load("res://scripts/ui/LbModes.gd").sync(_dev_box)
	if mode != MODE_BEST:
		_refresh()
		call_deferred("_layout")
	if save:
		_save_prefs()

# History uses the whole row: the Modifiers box (and its divider and title)
# hide while it shows, and come back with Best.
func _show_mods(on: bool):
	var h2 = get_parent()
	if h2 == null:
		return
	for n in ["Mods", "VSeparator"]:
		var c = h2.get_node_or_null(n)
		if c is Control:
			c.visible = on
	var title = h2.get_parent().get_node_or_null("HBoxContainer/ModsTitle") if h2.get_parent() != null else null
	if title is CanvasItem:
		title.modulate.a = 1.0 if on else 0.0 # (hidden without moving the row)

# SongInfoScreen / EndInfo turn the PB box on whenever they update; keep it
# hidden while History is showing.
func _on_end_info_visibility():
	if mode != MODE_BEST and is_instance_valid(end_info) and end_info.visible:
		end_info.call_deferred("hide")

func _on_song_changed(_s = null):
	_dirty = true
	if mode != MODE_BEST:
		_refresh()

func _on_hide_failed(on: bool):
	hide_failed = on
	_save_prefs()
	_rebuild()

func _on_newest_first(on: bool):
	newest_first = on
	_save_prefs()
	_rebuild()

# (Newest first: entries are [entry, best rank], the latest first)
func _by_time(a, b) -> bool:
	return int(a[0].get("t", 0)) > int(b[0].get("t", 0))

func _refresh():
	var song = Rhythia.selected_song
	var id := String(song.id) if song != null else ""
	if mode == MODE_BOARD:
		_refresh_board(id)
		return
	if id != _loaded_id or _dirty:
		_loaded_id = id
		_entries = ScoreHistory.load_entries(id)
		_dirty = false
	_rebuild()

# Rows not built yet: [entry, rank]. The first screenful is built right away,
# the rest a few per frame so a long history doesn't hitch map selection.
var _pending: Array = []
const ROWS_NOW = 8
const ROWS_PER_FRAME = 6

func _rebuild():
	if _rows == null: return
	for c in _rows.get_children():
		if c != _empty:
			_rows.remove_child(c)
			c.queue_free()
	_pending.clear()
	var rank := 0
	for e in _entries:
		rank += 1
		if hide_failed and Globals.s(e.get("r", "")) != ScoreHistory.RESULT_PASS:
			continue
		_pending.append([e, rank])
	if newest_first:
		_pending.sort_custom(self, "_by_time") # (each keeps its place among your best: its number)
	var shown := _pending.size()
	_empty.visible = shown == 0
	if shown == 0:
		if _entries.empty():
			_empty.text = "\nNo attempts yet.\nPlay this map and your scores show up here."
		else:
			_empty.text = "\nNo passes yet.\n(%d failed attempt%s hidden)" % [_entries.size(), "" if _entries.size() == 1 else "s"]
	_build_some(ROWS_NOW)
	_scroll.scroll_vertical = 0

func _build_some(n: int):
	var show_fc: bool = Rhythia.show_fc_grade
	while n > 0 and not _pending.empty():
		var p = _pending.pop_front()
		_rows.add_child(_make_row(p[0], p[1], show_fc))
		n -= 1
	set_process(not _pending.empty())

func _process(_d):
	if _pending.empty():
		set_process(false)
		return
	_build_some(ROWS_PER_FRAME)

func _label(text: String, font: Font, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_font_override("font", font)
	l.add_color_override("font_color", col)
	l.valign = Label.VALIGN_CENTER
	l.mouse_filter = MOUSE_FILTER_IGNORE
	return l

static func _time_str(ms: float) -> String:
	var s = max(floor(ms / 1000.0), 0)
	return "%d:%02d" % [floor(s / 60), fmod(s, 60)]

# Compact age ("now", "5m", "3h", "2d", "4w", "6mo", "1y"); the tooltip has the date.
static func _ago(ts: int) -> String:
	if ts <= 0: return ""
	var d = OS.get_unix_time() - ts
	if d < 60: return "now"
	if d < 3600: return "%dm" % int(d / 60)
	if d < 86400: return "%dh" % int(d / 3600)
	if d < 604800: return "%dd" % int(d / 86400)
	if d < 2629800: return "%dw" % int(d / 604800)
	if d < 31557600: return "%dmo" % int(d / 2629800)
	return "%dy" % int(d / 31557600)

static func _speed_str(spd: float) -> String:
	var t := "%.2f" % spd
	while t.ends_with("0"): t = t.substr(0, t.length() - 1)
	if t.ends_with("."): t = t.substr(0, t.length() - 1)
	return t + "x"

static func _date_str(ts: int) -> String:
	if ts <= 0: return ""
	var dt = OS.get_datetime_from_unix_time(ts)
	return "%d-%02d-%02d %02d:%02d" % [dt.year, dt.month, dt.day, dt.hour, dt.minute]

func _make_row(e: Dictionary, rank: int, show_fc: bool) -> Control:
	var result := Globals.s(e.get("r", ""))
	var passed := result == ScoreHistory.RESULT_PASS
	var misses := int(e.get("m", 0))
	var acc := ScoreHistory.accuracy(e)
	var top := rank <= 3
	var rank_col: Color = RANK_COLORS[rank - 1] if top else C_DIM

	var panel := PanelContainer.new()
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.mouse_filter = MOUSE_FILTER_PASS
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.07, 0.11, 0.92)
	if top:
		sb.bg_color = sb.bg_color.linear_interpolate(rank_col, 0.12)
		sb.border_color = rank_col
		sb.border_width_left = 3
	else:
		sb.border_color = Color(1, 1, 1, 0.07)
		sb.border_width_left = 3
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 12
	sb.content_margin_right = 10
	sb.content_margin_top = 9
	sb.content_margin_bottom = 9
	panel.add_stylebox_override("panel", sb)
	# hover: a little lighter, and a click watches the replay
	var sbh: StyleBoxFlat = sb.duplicate()
	sbh.bg_color = sb.bg_color.lightened(0.12)
	panel.set_meta("sb", sb)
	panel.set_meta("sbh", sbh)
	panel.connect("mouse_entered", self, "_row_hover", [panel, true])
	panel.connect("mouse_exited", self, "_row_hover", [panel, false])
	panel.connect("gui_input", self, "_row_input", [e])
	panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var h := HBoxContainer.new()
	h.add_constant_override("separation", 9)
	h.mouse_filter = MOUSE_FILTER_IGNORE
	panel.add_child(h)

	# Avatar: their picture (Discord, or their Chromia profile picture), else
	# their initial in a round badge. The top three get a ring in their colour.
	var nm := Globals.s(e.get("nm", "You"))
	var av := Panel.new()
	av.rect_min_size = Vector2(AVATAR, AVATAR)
	av.size_flags_vertical = SIZE_SHRINK_CENTER
	av.mouse_filter = MOUSE_FILTER_IGNORE
	var avs := StyleBoxFlat.new()
	avs.bg_color = C_LILAC
	avs.set_corner_radius_all(AVATAR / 2)
	avs.anti_aliasing = true
	if top:
		avs.border_color = rank_col
		avs.set_border_width_all(2)
	av.add_stylebox_override("panel", avs)
	var ini := _label(nm.substr(0, 1).to_upper() if nm != "" else "?", _f_avatar, Color(0.12, 0.08, 0.16))
	ini.align = Label.ALIGN_CENTER
	ini.valign = Label.VALIGN_CENTER
	ini.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	av.add_child(ini)
	var pic := TextureRect.new()
	pic.expand = true
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.mouse_filter = MOUSE_FILTER_IGNORE
	pic.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	var inset := 3 if top else 0 # (inside the ring)
	pic.margin_left = inset
	pic.margin_top = inset
	pic.margin_right = -inset
	pic.margin_bottom = -inset
	pic.visible = false
	av.add_child(pic)
	var url := _avatar_url_for(e, nm)
	if url == "?me":
		_me_pics.append(pic)
		_ask_my_avatar()
	elif url != "":
		_show_avatar(url, pic)
	# the rank: a small tag across the bottom of the avatar (beside it, it
	# took the room the name needs)
	var tag := PanelContainer.new()
	tag.mouse_filter = MOUSE_FILTER_IGNORE
	var ts := StyleBoxFlat.new()
	ts.bg_color = Color(0.07, 0.05, 0.09, 0.95)
	ts.border_color = rank_col if top else Color(1, 1, 1, 0.18)
	ts.set_border_width_all(1)
	ts.set_corner_radius_all(3)
	ts.content_margin_left = 3
	ts.content_margin_right = 3
	ts.content_margin_top = 0
	ts.content_margin_bottom = 0
	tag.add_stylebox_override("panel", ts)
	tag.add_child(_label("#%d" % rank, _f_rank, rank_col if top else C_TEXT))
	av.add_child(tag)
	var tw: float = _f_rank.get_string_size("#%d" % rank).x + 8
	tag.rect_position = Vector2((AVATAR - tw) / 2, AVATAR - 10)
	h.add_child(av)

	var v := VBoxContainer.new()
	v.size_flags_horizontal = SIZE_EXPAND_FILL
	v.size_flags_vertical = SIZE_SHRINK_CENTER
	v.add_constant_override("separation", 0)
	v.mouse_filter = MOUSE_FILTER_IGNORE
	h.add_child(v)

	var name_l := _label(nm, _f_name, C_TEXT)
	name_l.clip_text = true
	name_l.size_flags_horizontal = SIZE_EXPAND_FILL
	v.add_child(name_l)

	# Line 2: how it ended, and when.
	var status := ""
	var status_col := C_DIM
	if passed:
		if misses == 0:
			status = "Full combo"
			status_col = Color("#fa6afa")
		else:
			status = "Passed"
			status_col = Color("#6ff1ff")
	else:
		var verb := "Gave up at " if result == ScoreHistory.RESULT_GIVEUP else "Failed at "
		status = verb + _time_str(float(e.get("p", 0)))
		status_col = Color("#ff8282")
	var l2 := HBoxContainer.new()
	l2.mouse_filter = MOUSE_FILTER_IGNORE
	var st_l := _label(status, _f_small, status_col)
	st_l.clip_text = true
	st_l.size_flags_horizontal = SIZE_EXPAND_FILL
	l2.add_child(st_l)
	v.add_child(l2)

	# Line 3: misses, speed, mods.
	var extra := PoolStringArray()
	extra.append("%d miss%s" % [misses, "" if misses == 1 else "es"])
	var spd := float(e.get("s", 1.0))
	if abs(spd - 1.0) > 0.001:
		extra.append(_speed_str(spd))
	var mods = e.get("mods", [])
	var mods_txt := ""
	if typeof(mods) == TYPE_ARRAY and mods.size() > 0:
		mods_txt = PoolStringArray(mods).join(" ")
		extra.append(mods_txt)
	if int(e.get("so", 0)) > 0:
		extra.append("from " + _time_str(float(e.get("so", 0))))
	var l3 := _label(extra.join(" · "), _f_small, C_DIM)
	l3.clip_text = true
	v.add_child(l3)

	# Save video: a video of this attempt on the website (VideoExport.gd)
	_video_button(h, "Save video of this attempt (opens your browser)", "_save_video", e)

	# right: the grade above the accuracy
	var right := VBoxContainer.new()
	right.mouse_filter = MOUSE_FILTER_IGNORE
	right.add_constant_override("separation", -4)
	right.size_flags_vertical = SIZE_SHRINK_CENTER
	h.add_child(right)
	var g = ScoreHistory.grade_for(acc, show_fc)
	var gl := _label(g[0], _f_grade, g[1])
	gl.align = Label.ALIGN_CENTER
	right.add_child(gl)
	var al := _label("%.2f%%" % (acc * 100.0), _f_acc, C_ACCENT)
	al.align = Label.ALIGN_CENTER
	right.add_child(al)

	panel.hint_tooltip = "%s  %s\n%d / %d notes hit, max combo %d%s%s" % [
		nm, _date_str(int(e.get("t", 0))), int(e.get("h", 0)), int(e.get("n", 0)), int(e.get("c", 0)),
		(", %d pause%s" % [int(e.get("pz", 0)), "" if int(e.get("pz", 0)) == 1 else "s"]) if int(e.get("pz", 0)) > 0 else "",
		("\nMods: " + mods_txt) if mods_txt != "" else ""
	] + "\nClick to watch the replay"
	return panel

# --- avatars ----------------------------------------------------------------------
const AVATAR = 42
const AVATAR_CACHE_META = "score_history_avatars" # url -> texture (for the whole session)
const SITE = "https://chromia.lol"
var _avatar_waiting := {} # url -> [TextureRect]
# your own picture on the Chromia website (asked for once a session, for
# players without Discord: their attempts only had their first letter)
var _me_pics: Array = [] # TextureRects waiting for it
var _me_asked := false

static func _abs_url(url: String) -> String:
	return SITE + url if url.begins_with("/") else url

func _is_me(nm: String) -> bool:
	var n := nm.strip_edges().to_lower()
	if n == "" or n == "you":
		return true
	for k in [ScoreHistory.player_name(), Rhythia.website_name]:
		if String(k).strip_edges().to_lower() == n:
			return true
	var du = Rhythia.discord_user
	if typeof(du) == TYPE_DICTIONARY:
		for k in ["display_name", "username"]:
			if String(du.get(k, "")).strip_edges().to_lower() == n:
				return true
	var lm = get_node_or_null("/root/LobbyManager")
	return lm != null and String(lm.player_name).strip_edges().to_lower() == n

func _avatar_url_for(e: Dictionary, nm: String) -> String:
	var url := Globals.s(e.get("av", ""))
	if url != "":
		return _abs_url(url)
	var me := _is_me(nm)
	var du = Rhythia.discord_user
	if me and typeof(du) == TYPE_DICTIONARY and String(du.get("avatar_url", "")) != "":
		return _abs_url(String(du.get("avatar_url", "")))
	if me and Engine.has_meta("ss_my_site_avatar"):
		return String(Engine.get_meta("ss_my_site_avatar"))
	# someone online right now with that name (the server sends their picture)
	var lm = get_node_or_null("/root/LobbyManager")
	if lm != null:
		var n := nm.strip_edges().to_lower()
		for p in lm.online_players:
			if p is Dictionary and Globals.s(p.get("name", "")).strip_edges().to_lower() == n:
				var u := _abs_url(Globals.s(p.get("avatar_url", "")))
				if u != "":
					return u
				if int(p.get("number", -1)) == int(lm.my_player_number):
					me = true
	return "?me" if me else ""

# your picture from your Chromia profile (the one the website shows)
func _ask_my_avatar():
	if _me_asked:
		return
	_me_asked = true
	var lm = get_node_or_null("/root/LobbyManager")
	if lm == null or int(lm.my_player_number) <= 0:
		_me_asked = false # (not online yet: asked again next time the list is built)
		return
	var r := HTTPRequest.new()
	r.timeout = 15
	add_child(r)
	r.connect("request_completed", self, "_on_my_profile", [r])
	if r.request(SITE + "/savia-public/api/player/%d" % int(lm.my_player_number)) != OK:
		r.queue_free()

func _on_my_profile(result: int, code: int, _headers, body: PoolByteArray, r: HTTPRequest):
	r.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var p := JSON.parse(body.get_string_from_utf8())
	if p.error != OK or not (p.result is Dictionary):
		return
	var url := _abs_url(Globals.s(p.result.get("avatar_url", "")))
	if url == "":
		return
	Engine.set_meta("ss_my_site_avatar", url)
	var pics := _me_pics
	_me_pics = []
	for pic in pics:
		if is_instance_valid(pic):
			_show_avatar(url, pic)

static func _small_png(url: String) -> String:
	if url.find("cdn.discordapp.com") == -1 and url.find("media.discordapp.net") == -1:
		return url
	var base := url.split("?")[0]
	if base.get_extension().to_lower() in ["gif", "webp", "jpg", "jpeg", "png"]:
		base = base.get_basename() + ".png"
	return base + "?size=128"

func _show_avatar(url: String, pic: TextureRect):
	var cache: Dictionary = Engine.get_meta(AVATAR_CACHE_META) if Engine.has_meta(AVATAR_CACHE_META) else {}
	if cache.has(url):
		pic.texture = cache[url]
		pic.visible = true
		return
	if _avatar_waiting.has(url):
		_avatar_waiting[url].append(pic)
		return
	_avatar_waiting[url] = [pic]
	var r := HTTPRequest.new()
	r.timeout = 15
	add_child(r)
	r.connect("request_completed", self, "_on_avatar", [r, url])
	if r.request(_small_png(url)) != OK:
		r.queue_free()
		_avatar_waiting.erase(url)

func _on_avatar(result: int, code: int, _headers, body: PoolByteArray, r: HTTPRequest, url: String):
	r.queue_free()
	var waiting: Array = _avatar_waiting.get(url, [])
	_avatar_waiting.erase(url)
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or body.size() < 8:
		return
	var img := Image.new()
	var err := img.load_png_from_buffer(body)
	if err != OK:
		err = img.load_jpg_from_buffer(body)
	if err != OK or img.is_empty():
		return
	img.resize(96, 96, Image.INTERPOLATE_CUBIC)
	img.convert(Image.FORMAT_RGBA8)
	load("res://scripts/ui/menu/ProfilePage.gd")._round_mask(img)
	var tex := ImageTexture.new()
	tex.create_from_image(img, Texture.FLAG_FILTER | Texture.FLAG_MIPMAPS) # (mipmaps: smooth when drawn smaller than 96)
	var cache: Dictionary = Engine.get_meta(AVATAR_CACHE_META) if Engine.has_meta(AVATAR_CACHE_META) else {}
	cache[url] = tex
	Engine.set_meta(AVATAR_CACHE_META, cache)
	for pic in waiting:
		if is_instance_valid(pic):
			pic.texture = tex
			pic.visible = true

# --- watching an attempt's replay ----------------------------------------------------
func _row_hover(panel: Control, on: bool):
	if is_instance_valid(panel):
		panel.add_stylebox_override("panel", panel.get_meta("sbh") if on else panel.get_meta("sb"))

var _press_pos := Vector2()
func _row_input(ev, e: Dictionary):
	if ev is InputEventMouseButton and ev.button_index == BUTTON_LEFT:
		if ev.pressed:
			_press_pos = ev.global_position
		elif ev.global_position.distance_to(_press_pos) < 12: # (not a scroll drag)
			_watch(e)

func _watch(e: Dictionary):
	var song = Rhythia.selected_song
	if song == null:
		return
	var path := ScoreHistory.replay_path_for(String(song.id), e)
	if path == "":
		Globals.notify(Globals.NOTIFY_WARN, "There's no replay saved for this attempt (Settings > Record Replays was off, or the replay was deleted).", "No Replay")
		return
	var run = Rhythia.menu_node("Main/Maps/Results/Results/RS/H1/Info/Run")
	if run and run.has_method("files_dropped"):
		run.files_dropped(PoolStringArray([path]), 0)

# a small camera button in a row (not in the web version: it makes the video in a browser tab)
func _video_button(h: HBoxContainer, tip: String, method: String, e: Dictionary):
	if OS.has_feature("JavaScript"):
		return
	var vb := Button.new()
	vb.flat = true
	vb.focus_mode = FOCUS_NONE
	vb.rect_min_size = Vector2(34, 34)
	vb.size_flags_vertical = SIZE_SHRINK_CENTER
	vb.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	vb.hint_tooltip = tip
	var vi = Control.new()
	vi.set_script(load("res://scripts/ui/VideoIcon.gd"))
	vi.color = Color(C_TEXT.r, C_TEXT.g, C_TEXT.b, 0.75)
	vi.set_anchors_and_margins_preset(PRESET_WIDE)
	vb.add_child(vi)
	vb.connect("pressed", self, method, [e])
	h.add_child(vb)

# someone's pass on the leaderboard: its replay comes from the server first
func _save_board_video(e: Dictionary):
	_watch_board(e, true)

func _save_video(e: Dictionary):
	var song = Rhythia.selected_song
	if song == null:
		return
	var path := ScoreHistory.replay_path_for(String(song.id), e)
	if path == "":
		Globals.notify(Globals.NOTIFY_WARN, "There's no replay saved for this attempt (Settings > Record Replays was off, or the replay was deleted).", "No Replay")
		return
	var result := Globals.s(e.get("r", ""))
	var what := "%s · %s" % ["Passed" if result == ScoreHistory.RESULT_PASS else "Part of the map", _date_str(int(e.get("t", 0)))]
	load("res://scripts/VideoExport.gd").start(get_tree(), path, song, what)

func _load_prefs():
	var cfg := ConfigFile.new()
	if cfg.load(PREFS_PATH) == OK:
		var m := int(cfg.get_value("ui", "mode", MODE_BEST))
		mode = m if m in [MODE_BEST, MODE_HISTORY, MODE_BOARD] else MODE_BEST
		hide_failed = bool(cfg.get_value("ui", "hide_failed", false))
		newest_first = bool(cfg.get_value("ui", "newest_first", false))

func _save_prefs():
	var dir := Directory.new()
	if not dir.dir_exists(ScoreHistory.DIR):
		dir.make_dir_recursive(ScoreHistory.DIR)
	var cfg := ConfigFile.new()
	cfg.set_value("ui", "mode", mode)
	cfg.set_value("ui", "hide_failed", hide_failed)
	cfg.set_value("ui", "newest_first", newest_first)
	cfg.save(PREFS_PATH)

func _exit_tree():
	if Rhythia.is_connected("selected_song_changed", self, "_on_song_changed"):
		Rhythia.disconnect("selected_song_changed", self, "_on_song_changed")

# --- the map's leaderboard ------------------------------------------------------------
# Everyone's best pass on a ranked map (the server's list, the same as the
# website's map page): place, picture, name, SP, accuracy, misses and speed.
# Asked for again when it's a minute old. A click opens their profile.
const BOARD_TTL_MS = 60000
var _board_cache := {} # song id -> {at, rows, ranked}
var _board_req: HTTPRequest = null
var _board_for := ""

var _dev_box: OptionButton
func _on_board_device():
	var song = Rhythia.selected_song
	if mode == MODE_BOARD and song != null:
		_refresh_board(String(song.id))

func _refresh_board(id0: String):
	# (one list per map and device)
	var id := id0
	_clear_rows()
	if id == "":
		_board_message("\nPick a map to see its leaderboard.")
		return
	var dev: String = String(Rhythia.lb_device)
	var c = _board_cache.get(id + "|" + dev)
	if c != null and OS.get_ticks_msec() - int(c.at) < BOARD_TTL_MS:
		_show_board(id, c)
		return
	_board_message("\nLoading the leaderboard...")
	if _board_req != null and is_instance_valid(_board_req):
		_board_req.cancel_request()
		_board_req.queue_free()
	_board_for = id
	_board_req = HTTPRequest.new()
	_board_req.timeout = 15
	add_child(_board_req)
	_board_req.connect("request_completed", self, "_on_board", [_board_req, id, dev])
	if _board_req.request(SITE + "/savia-public/api/map/" + id.http_escape() + load("res://scripts/ui/LbModes.gd").query(true)) != OK:
		_board_message("\nCouldn't load the leaderboard.")

func _on_board(result: int, code: int, _headers, body: PoolByteArray, r: HTTPRequest, id: String, dev: String = ""):
	r.queue_free()
	if r != _board_req:
		return # (an older request: another map was picked since)
	_board_req = null
	var c := {"at": OS.get_ticks_msec(), "rows": [], "ranked": false, "ok": true}
	if result != HTTPRequest.RESULT_SUCCESS or (code != 200 and code != 404):
		c.ok = false
	elif code == 200:
		var j = parse_json(body.get_string_from_utf8())
		if j is Dictionary:
			c.ranked = true
			var lb = j.get("leaderboard", [])
			c.rows = lb if lb is Array else []
	if c.ok:
		_board_cache[id + "|" + dev] = c
	var song = Rhythia.selected_song
	if mode == MODE_BOARD and song != null and String(song.id) == id:
		if c.ok:
			_show_board(id, c)
		else:
			_board_message("\nCouldn't load the leaderboard (are you online?).")

func _show_board(_id: String, c: Dictionary):
	_clear_rows()
	if not c.ranked:
		_board_message("\nThis map isn't ranked, so it has no leaderboard.")
		return
	if c.rows.empty():
		if String(Rhythia.lb_device) != "":
			_board_message("\nNo %s passes yet." % load("res://scripts/ui/LbModes.gd").name_of(String(Rhythia.lb_device)))
		else:
			_board_message("\nNo passes yet.\nPass it to be first on the leaderboard!")
		return
	_empty.visible = false
	var me := -1
	var lm = get_node_or_null("/root/LobbyManager")
	if lm != null:
		me = int(lm.my_player_number)
	var show_fc: bool = Rhythia.show_fc_grade
	for e in c.rows:
		if e is Dictionary:
			_rows.add_child(_make_board_row(e, show_fc, me))
	_scroll.scroll_vertical = 0

func _clear_rows():
	if _rows == null: return
	for ch in _rows.get_children():
		if ch != _empty:
			_rows.remove_child(ch)
			ch.queue_free()
	_pending.clear()
	set_process(false)

func _board_message(t: String):
	if _empty == null: return
	_empty.text = t
	_empty.visible = true

func _make_board_row(e: Dictionary, show_fc: bool, me: int) -> Control:
	var rank := int(e.get("rank", 0))
	var number := int(e.get("number", -1))
	var mine := number > 0 and number == me
	var top := rank >= 1 and rank <= 3
	var rank_col: Color = RANK_COLORS[rank - 1] if top else C_DIM
	var acc := float(e.get("accuracy", 0.0))
	var misses := int(e.get("misses", 0))
	var spd := float(e.get("speed", 1.0))
	var nm := Globals.s(e.get("name", ""))
	if nm == "":
		nm = "Player #%d" % number

	var panel := PanelContainer.new()
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.mouse_filter = MOUSE_FILTER_PASS
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.07, 0.11, 0.92)
	if top:
		sb.bg_color = sb.bg_color.linear_interpolate(rank_col, 0.12)
	if mine:
		sb.bg_color = sb.bg_color.linear_interpolate(C_ACCENT, 0.14)
	sb.border_color = rank_col if top else (C_ACCENT if mine else Color(1, 1, 1, 0.07))
	sb.border_width_left = 3
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 12
	sb.content_margin_right = 10
	sb.content_margin_top = 9
	sb.content_margin_bottom = 9
	panel.add_stylebox_override("panel", sb)
	var sbh: StyleBoxFlat = sb.duplicate()
	sbh.bg_color = sb.bg_color.lightened(0.12)
	panel.set_meta("sb", sb)
	panel.set_meta("sbh", sbh)
	panel.connect("mouse_entered", self, "_row_hover", [panel, true])
	panel.connect("mouse_exited", self, "_row_hover", [panel, false])
	panel.connect("gui_input", self, "_board_row_input", [e])
	panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var h := HBoxContainer.new()
	h.add_constant_override("separation", 9)
	h.mouse_filter = MOUSE_FILTER_IGNORE
	panel.add_child(h)

	# picture with the place across its bottom, as in History
	var av := Panel.new()
	av.rect_min_size = Vector2(AVATAR, AVATAR)
	av.size_flags_vertical = SIZE_SHRINK_CENTER
	av.mouse_filter = MOUSE_FILTER_IGNORE
	var avs := StyleBoxFlat.new()
	avs.bg_color = C_LILAC
	avs.set_corner_radius_all(AVATAR / 2)
	avs.anti_aliasing = true
	if top:
		avs.border_color = rank_col
		avs.set_border_width_all(2)
	av.add_stylebox_override("panel", avs)
	var ini := _label(nm.substr(0, 1).to_upper(), _f_avatar, Color(0.12, 0.08, 0.16))
	ini.align = Label.ALIGN_CENTER
	ini.valign = Label.VALIGN_CENTER
	ini.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	av.add_child(ini)
	var pic := TextureRect.new()
	pic.expand = true
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.mouse_filter = MOUSE_FILTER_IGNORE
	pic.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	var inset := 3 if top else 0
	pic.margin_left = inset
	pic.margin_top = inset
	pic.margin_right = -inset
	pic.margin_bottom = -inset
	pic.visible = false
	av.add_child(pic)
	var url := Globals.s(e.get("avatar_url", ""))
	if url != "":
		_show_avatar(_abs_url(url), pic)
	var tag := PanelContainer.new()
	tag.mouse_filter = MOUSE_FILTER_IGNORE
	var ts := StyleBoxFlat.new()
	ts.bg_color = Color(0.07, 0.05, 0.09, 0.95)
	ts.border_color = rank_col if top else Color(1, 1, 1, 0.18)
	ts.set_border_width_all(1)
	ts.set_corner_radius_all(3)
	ts.content_margin_left = 3
	ts.content_margin_right = 3
	tag.add_stylebox_override("panel", ts)
	tag.add_child(_label("#%d" % rank, _f_rank, rank_col if top else C_TEXT))
	av.add_child(tag)
	var tw: float = _f_rank.get_string_size("#%d" % rank).x + 8
	tag.rect_position = Vector2((AVATAR - tw) / 2, AVATAR - 10)
	h.add_child(av)

	var v := VBoxContainer.new()
	v.size_flags_horizontal = SIZE_EXPAND_FILL
	v.size_flags_vertical = SIZE_SHRINK_CENTER
	v.add_constant_override("separation", 0)
	v.mouse_filter = MOUSE_FILTER_IGNORE
	h.add_child(v)
	var name_l := _label(nm + (" (you)" if mine else ""), _f_name, C_ACCENT if mine else C_TEXT)
	name_l.clip_text = true
	name_l.size_flags_horizontal = SIZE_EXPAND_FILL
	v.add_child(name_l)
	var sp_l := _label("%s SP" % Globals.comma_sep(int(e.get("sp_weighted", e.get("sp", 0)))), _f_small, Color("#6ff1ff"))
	sp_l.clip_text = true
	v.add_child(sp_l)
	var extra := PoolStringArray()
	extra.append("Full combo" if misses == 0 else "%d miss%s" % [misses, "" if misses == 1 else "es"])
	if abs(spd - 1.0) > 0.001:
		extra.append(_speed_str(spd))
	# (null for the oldest passes: not known when. float(null) failed, and the row showed "[50, es]")
	var ts_v = e.get("ts")
	var when := int(float(ts_v) / 1000.0) if typeof(ts_v) in [TYPE_REAL, TYPE_INT] else 0
	if when > 0:
		extra.append(_ago(when))
	var l3 := _label(extra.join(" · "), _f_small, C_DIM)
	l3.clip_text = true
	v.add_child(l3)

	if bool(e.get("has_replay", false)):
		_video_button(h, "Save video of this pass (with your settings; opens your browser)", "_save_board_video", e)

	var right := VBoxContainer.new()
	right.mouse_filter = MOUSE_FILTER_IGNORE
	right.add_constant_override("separation", -4)
	right.size_flags_vertical = SIZE_SHRINK_CENTER
	h.add_child(right)
	var g = ScoreHistory.grade_for(acc, show_fc and misses == 0)
	var gl := _label(g[0], _f_grade, g[1])
	gl.align = Label.ALIGN_CENTER
	right.add_child(gl)
	var al := _label("%.2f%%" % (acc * 100.0), _f_acc, C_ACCENT)
	al.align = Label.ALIGN_CENTER
	right.add_child(al)
	panel.hint_tooltip = "#%d %s\n%d SP, %.2f%%, %s\n%s" % [rank, nm, int(e.get("sp_weighted", e.get("sp", 0))), acc * 100.0, extra.join(", "),
		"Click to watch the replay; right-click for their profile" if bool(e.get("has_replay", false)) else "No replay was kept for this pass; right-click for their profile"]
	return panel

# A click on a row plays that pass's replay here in the game (it used to open
# their profile on the website; that is the right mouse button now). The
# replay is the one the server keeps with the pass, the same file the
# website's replay page plays.
func _board_row_input(ev, e: Dictionary):
	if not (ev is InputEventMouseButton):
		return
	var number := int(e.get("number", -1))
	if ev.button_index == BUTTON_RIGHT:
		if not ev.pressed and number > 0:
			OS.shell_open(SITE + "/profile?id=%d" % number)
	elif ev.button_index == BUTTON_LEFT:
		if ev.pressed:
			_press_pos = ev.global_position
		elif ev.global_position.distance_to(_press_pos) < 12: # (not a scroll drag)
			_watch_board(e)

const BOARD_REPLAY := "user://caches/leaderboard_replay.sspre"
const BOARD_VIDEO_REPLAY := "user://caches/leaderboard_video.sspre" # (its own file: watching another one doesn't swap it while it's sent)
var _replay_req: HTTPRequest = null
func _watch_board(e: Dictionary, video: bool = false):
	var song = Rhythia.selected_song
	var number := int(e.get("number", -1))
	if song == null or number <= 0:
		return
	var who := Globals.s(e.get("name", ""))
	if who == "":
		who = "Player #%d" % number
	if not bool(e.get("has_replay", false)):
		Globals.notify(Globals.NOTIFY_WARN, "The server has no replay for %s's pass." % who, "No Replay")
		return
	if _replay_req != null and is_instance_valid(_replay_req):
		return # (one is on its way)
	var id := String(song.id)
	_replay_req = HTTPRequest.new()
	_replay_req.timeout = 30
	_replay_req.body_size_limit = 32 * 1024 * 1024
	add_child(_replay_req)
	_replay_req.connect("request_completed", self, "_on_board_replay", [_replay_req, id, who, video, number])
	var url := SITE + "/savia-public/api/player/%d/replay/%s/%d" % [number, id.http_escape(), int(e.get("index", 0))]
	if _replay_req.request(url) != OK:
		_replay_req.queue_free()
		_replay_req = null
		Globals.notify(Globals.NOTIFY_WARN, "Couldn't ask the server for %s's replay." % who, "Replay")
		return
	Globals.notify(Globals.NOTIFY_INFO, "Getting %s's replay..." % who, "Replay", 3)

func _on_board_replay(result: int, code: int, _headers, body: PoolByteArray, r: HTTPRequest, id: String, who: String, video: bool = false, number: int = -1):
	r.queue_free()
	if r == _replay_req:
		_replay_req = null
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or body.size() < 16:
		Globals.notify(Globals.NOTIFY_WARN, ("The server has no replay for %s's pass." % who) if code == 404 else ("Couldn't get %s's replay (are you online?)." % who), "Replay")
		return
	# (another map was picked, or the menu was left, while it came)
	var song = Rhythia.selected_song
	if not is_inside_tree() or song == null or String(song.id) != id or Rhythia.in_map:
		return
	var path: String = Globals.p(BOARD_VIDEO_REPLAY if video else BOARD_REPLAY)
	Directory.new().make_dir_recursive(path.get_base_dir())
	var f := File.new()
	if f.open(path, File.WRITE) != OK:
		Globals.notify(Globals.NOTIFY_WARN, "Couldn't save the replay to play it.", "Replay")
		return
	f.store_buffer(body)
	f.close()
	if video:
		load("res://scripts/VideoExport.gd").start(get_tree(), path, song, "%s's pass" % who)
		return
	_their_sounds_then_play(number, path, who, id)

# The player's own settings for the replay (the ones they saved with their
# passes: what the website's Game view and a spectator see): their camera,
# notes, cursor, HUD, background and hit / miss sounds, put on like when you
# spectate them (SpectateSettings.apply) when you prefer theirs (Tab in the
# replay switches: HUD.toggle_board_replay_view). Kept in "board_replay" for
# that; yours are back in the menu (menuload: SpectateSettings.restore).
func _their_sounds_then_play(number: int, path: String, who: String, id: String):
	var spec = load("res://scripts/SpectateSettings.gd")
	spec.restore()
	var settings := {}
	if number > 0:
		var req := HTTPRequest.new()
		req.timeout = 6
		add_child(req)
		if req.request(SITE + "/savia-public/api/player/%d/settings" % number) == OK:
			var res = yield(req, "request_completed") # [result, code, headers, body]
			var j: JSONParseResult = JSON.parse(PoolByteArray(res[3]).get_string_from_utf8()) if int(res[0]) == HTTPRequest.RESULT_SUCCESS and int(res[1]) == 200 else null
			if j != null and j.error == OK and j.result is Dictionary:
				settings = j.result
		req.queue_free()
	Rhythia.set_meta("board_replay", {"settings": settings, "who": who})
	if not settings.empty() and spec.prefer_theirs():
		yield(board_put_on(self, settings), "completed")
	else:
		yield(get_tree(), "idle_frame")
	# (another map was picked, or the menu was left, meanwhile)
	var song = Rhythia.selected_song
	if not is_inside_tree() or song == null or String(song.id) != id or Rhythia.in_map:
		if not Rhythia.in_map:
			spec.restore() # (yours back: no replay after all)
			if Rhythia.has_meta("board_replay"):
				Rhythia.remove_meta("board_replay")
		return
	var run = Rhythia.menu_node("Main/Maps/Results/Results/RS/H1/Info/Run")
	if run and run.has_method("files_dropped"):
		Rhythia.trail("leaderboard replay: %s on %s" % [who, id])
		run.files_dropped(PoolStringArray([path]), 0)

# their settings on (their files downloaded first: a few seconds at most)
static func board_put_on(node: Node, settings: Dictionary):
	var spec = load("res://scripts/SpectateSettings.gd")
	var lm = node.get_node_or_null("/root/LobbyManager")
	yield(node.get_tree(), "idle_frame") # (always waits once: the caller yields on it)
	if lm != null and lm.has_method("fetch_spectate_assets"):
		lm.fetch_spectate_assets(settings)
		var waited := 0.0
		while waited < 5.0 and not lm.spectate_assets_ready():
			yield(node.get_tree().create_timer(0.2), "timeout")
			waited += 0.2
	spec.apply(settings, BOARD_PEER)
	# (they use the game's own sounds: the default ones, not yours)
	for kind in ["hit", "miss"]:
		if spec.sound_file_parts(String(settings.get(kind + "_sound_file", ""))).empty():
			Rhythia.set_meta("spec_%s_snd" % kind, "res://none")

const BOARD_PEER := -2 # (SpectateSettings.applied_for: a leaderboard replay's player)
