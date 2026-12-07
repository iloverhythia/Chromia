extends VBoxContainer

const MapFolders = preload("res://scripts/MapFolders.gd")
const MapGrid = preload("res://scripts/ui/menu/MapGrid.gd")

# the grid view (MapGrid.gd) while Rhythia.map_grid is on, else null
var grid = null

signal search_updated
signal reset_filters
signal lock_type

var thread: Thread

var songs: Array = Rhythia.registry_song.get_items()
var btns: Array = []

var search_text: String = ""
var author_search_text: String = ""
var difficulty_filter: Array = Rhythia.last_difficulty_filter
var show_broken_maps: bool = false
var show_online_maps: bool = true
var xp_only_maps: bool = false
var embossed_only: bool = false # Filters > Show > embossed: only Embossed's maps (same sort)
var unranked_only: bool = false # Filters > Show > unranked: only maps that aren't ranked
# Filters > Show > completed / uncompleted: 0 every map, 1 only the maps you
# have passed, 2 only the ones you haven't
var completed_filter: int = 0
var ranked_song_ids: Dictionary = {}
var flip_display: bool = false
var flip_name: bool = false

var cur_map: int = 0
var page_size: int = 10

var favorite: Array = []
var easy: Array = []
var medium: Array = []
var hard: Array = []
var logic: Array = []
var amogus: Array = []
var unknown: Array = []

var disp: Array = []

var folders = MapFolders.get_store()
# song id -> true for the active map folder, or null when showing all maps
var folder_filter = null

var ready: bool = false

var scroll_up: bool = false
var scroll_down: bool = false
var scroll_target: int = 0
var scrolling_to: bool = false

var check_drag: bool = false
var dragged: bool = false
var drag_cur_map: int = 0
var drag_start: Vector2 = Vector2()
var drag_offset: Vector2 = Vector2()

var momentum: float = 0

var size_x: int = 0

func next_index():
	return cur_map + int(floor(((page_size + 1) / 2) * 1.2))

func prev_index():
	return cur_map - int(floor(((page_size + 1) / 2) * 1.2))

var _fav_set: Dictionary = {}
func is_fav(s: Song): return _fav_set.has(s)

# Lowercased search text, worked out once per list rebuild instead of per map.
var _st: String = ""
var _at: String = ""

# Sort & Filter: ranges and show / hide; all off by default
var mf := {"min_stars": 0.0, "max_stars": 0.0, "min_len": 0, "max_len": 0, "hide_ranked": false, "hide_unranked": false, "played": 0}
func _mf_ok(s: Song) -> bool:
	if mf.min_stars > 0 or mf.max_stars > 0:
		var r: float = s.star_rating_shown() # (the stars as shown: at your speed)
		if mf.min_stars > 0 and r < mf.min_stars: return false
		if mf.max_stars > 0 and r > mf.max_stars: return false
	if mf.min_len > 0 and s.last_ms < mf.min_len * 1000: return false
	if mf.max_len > 0 and s.last_ms > mf.max_len * 1000: return false
	if mf.hide_ranked or mf.hide_unranked:
		var rk: bool = ranked_song_ids.has(_canon(s.id))
		if rk and mf.hide_ranked: return false
		if not rk and mf.hide_unranked: return false
	if int(mf.played) != 0:
		var n := int(Rhythia.get_lifetime_stats().get("map_plays", {}).get(String(s.id), 0))
		if int(mf.played) == 1 and n == 0: return false # only played
		if int(mf.played) == 2 and n > 0: return false # only not played
	return true

func search_matches(s: Song):
	return (
		_mf_ok(s) and
		difficulty_filter.has(s.difficulty) and
		(not s.is_online or show_online_maps) and
		(not s.is_broken or show_broken_maps) and
		(_st == "" or s.lname().find(_st) != -1) and
		(_at == "" or s.creator.to_lower().find(_at) != -1) and
		(not xp_only_maps or ranked_song_ids.has(_canon(s.id))) and
		(not unranked_only or not ranked_song_ids.has(_canon(s.id))) and
		# (the map you're on stays in the list: passing a map with "uncompleted"
		# on would take it out from under you, and a selected map that isn't in
		# the list makes every filter reset)
		(completed_filter == 0 or (Rhythia.selected_song != null and s.id == Rhythia.selected_song.id) or s.is_completed() == (completed_filter == 1)) and
		(not embossed_only or String(s.creator).to_lower().find("embossed") != -1) and
		(folder_filter == null or folder_filter.has(s.id))
	)

var has_been_pressed = false

func play_song():
	if not Rhythia.selected_song: return
	if has_been_pressed: return
	# The Play button's own way in, when it is there: its checks (a lobby's
	# rules, controllers), its line in the crash trail, and the song loader
	# straight away. This used to be a second way into a song, with a wait of
	# its own in which the just-picked map's preview and song check started.
	var run = get_viewport().get_node_or_null("Menu/Main/Maps/Results/Results/RS/H1/Info/Run")
	if run != null and run.has_method("_pressed") and "has_been_pressed" in run:
		Rhythia.trail("play from the map list (a quick second click)")
		run._pressed()
		if run.has_been_pressed:
			has_been_pressed = true
			emit_signal("lock_type")
		return
	emit_signal("lock_type")
	has_been_pressed = true
	get_viewport().get_node("Menu").black_fade_target = true
	yield(get_tree().create_timer(0.35), "timeout")
	get_tree().change_scene("res://scenes/loaders/songload.tscn")

var pt = 1
func on_pressed(i, s: Song):
	if dragged:
		dragged = false
		return
	if i < 0: return
	$Press.play()
	scroll_to(i)

	if s != Rhythia.selected_song:
		Rhythia.select_song(s)
	else:
		# (a second click: not the same click arriving twice, which comes
		# within a frame or two)
		if pt < 0.25 and pt >= 0.06:

			check_drag = false
			dragged = false
			scrolling_to = false
			momentum = 0
			play_song()
	pt = 0
	get_viewport().get_node("Menu/Main/Maps/Results").visible = true

func switch_to_play_screen():
	size_list()
	if Rhythia.menu_target == "res://scenes/menu/menu.tscn": return
	if (xp_only_maps or unranked_only) and ranked_song_ids.empty():
		var lobby_manager = get_node_or_null("/root/LobbyManager")
		if lobby_manager != null:
			lobby_manager.list_ranked_maps()
			# wait at most 3 s: with the server down the answer never comes, and
			# waiting on the signal left the map list empty after every song
			var waited := 0.0
			while ranked_song_ids.empty() and waited < 3.0 and is_inside_tree():
				yield(get_tree(), "idle_frame")
				waited += get_process_delta_time()
			if not is_inside_tree():
				return
	# (the map you played isn't in the list: the search and the other filters are
	# cleared, but the difficulties you turned off stay off. Still not in the list:
	# it stays selected, and the list starts at the top)
	if disp.find(Rhythia.registry_song.get_item(Rhythia.selected_song.id)) == -1:
		reset_filters(true)
		build_list()
	get_viewport().get_node("Menu/Sidebar").press(0, true)
	cur_map = disp.find(Rhythia.registry_song.get_item(Rhythia.selected_song.id))
	load_pg(cur_map != -1)

var was_maximized = OS.window_maximized
var was_fullscreen = OS.window_fullscreen
func _process(delta):
	if check_drag or dragged:
		drag_offset = Rhythia.menu_mouse(self)
		var diff = drag_offset - drag_start
		if abs(diff.y) > 40:
			check_drag = false
			dragged = true
			if cur_map + int(diff.y / 80) < drag_cur_map:
				call_deferred("pg_down")
			elif cur_map + int(diff.y / 80) > drag_cur_map:
				call_deferred("pg_up")

	pt += delta
	# (asking the window system is slow on some PCs, about a millisecond on
	# Linux: twice a second is enough to notice a resize)
	_win_check += delta
	if _win_check < 0.5:
		return
	_win_check = 0.0
	if OS.window_maximized != was_maximized or OS.window_fullscreen != was_fullscreen:
		was_maximized = OS.window_maximized
		was_fullscreen = OS.window_fullscreen
		handle_window_resize()

func _physics_process(delta):

	if momentum != 0:
		momentum = lerp(momentum, 0, 0.3)
		if abs(momentum) < 0.3:
			momentum = 0
		else:
			if momentum < 0:
				call_deferred("pg_up")
			else:
				call_deferred("pg_down")

	if scrolling_to:
		if scroll_target < cur_map:
			call_deferred("pg_up")
		elif scroll_target > cur_map:
			call_deferred("pg_down")
		else:
			scrolling_to = false
			if disp[cur_map] != Rhythia.selected_song:
				Rhythia.select_song(disp[cur_map])
	if scroll_down:
		call_deferred("pg_down")
	if scroll_up:
		call_deferred("pg_up")
	tween_length()

func check_drag_on():
	momentum = 0
	dragged = false
	check_drag = true
	drag_start = Rhythia.menu_mouse(self)
	drag_offset = drag_start
	drag_cur_map = cur_map

func check_drag_off():
	check_drag = false
	dragged = false
	momentum = (drag_offset - Rhythia.menu_mouse(self)).y

func select_random():
	if disp.size() == 0: return
	cur_map = randi() % disp.size()
	load_pg(true)

func load_pg(select_cur: bool = false):
	# The list jumps to cur_map now, so an unfinished click-scroll is stale (it
	# would scroll all the way back to the clicked map and select it again).
	scrolling_to = false
	size_list()
	for n in btns: n.queue_free()
	btns.clear()
	_tl_settled = false

	if grid != null:
		cur_map = int(clamp(cur_map, 0, max(disp.size() - 1, 0)))
		if select_cur and cur_map < disp.size() and disp[cur_map] != Rhythia.selected_song:
			Rhythia.select_song(disp[cur_map])
		grid.refresh(select_cur)
		return
	if disp.size() == 0: return
	page_size = ((get_parent().rect_size.y) / 90) * 1.5
	if page_size % 2 != 0:
		page_size += 1

	cur_map = clamp(cur_map, 0, disp.size() - 1)
	for i in range(prev_index(), next_index() + 1):
		var btn: Panel = make_song_button(i)
		btn.rect_min_size = Vector2(350, 90)
		btns.append(btn)
		add_child(btn)
		btn.visible = true
		if i == cur_map and select_cur:
			if btn.song != Rhythia.selected_song:
				Rhythia.select_song(btn.song)
				btn.get_node("Select").pressed = true

func append_filtering_favorites(to: Array, from: Array):
	for s in from:
		if not is_fav(s) and search_matches(s):
			to.append(s)

# Sorting thousands of maps with a script compare function is slow, so sort
# text keys with the engine's built-in sort instead.
func _sorted_by_keys(arr: Array, keys: Array, desc: bool) -> Array:
	var by_key := {}
	var sk := []
	for i in range(arr.size()):
		var k: String = keys[i] + "\u0001%08d" % i
		by_key[k] = arr[i]
		sk.append(k)
	sk.sort()
	if desc: sk.invert()
	var out := []
	out.resize(sk.size())
	for i in range(sk.size()):
		out[i] = by_key[sk[i]]
	return out

func _sorted_by_name(arr: Array, desc: bool) -> Array:
	var keys := []
	keys.resize(arr.size())
	for i in range(arr.size()):
		keys[i] = arr[i].lname() + "\u0001" + String(arr[i].id)
	return _sorted_by_keys(arr, keys, desc)

func _sorted_by_stars(arr: Array, desc: bool) -> Array:
	var rated := []
	var unrated := []
	var keys := []
	for s in arr:
		var r: float = s.star_rating_cached()
		if r < 0.0:
			unrated.append(s)
		else:
			rated.append(s)
			keys.append("%012.4f\u0001%s" % [r, s.lname()])
	var out := _sorted_by_keys(rated, keys, desc)
	out.append_array(_sorted_by_name(unrated, false))
	return out

# Most played first (the difficulty arrow flips it); counts from user://stats.json.
func _sorted_by_plays(arr: Array, desc: bool) -> Array:
	var counts: Dictionary = Rhythia.get_lifetime_stats().get("map_plays", {})
	var keys := []
	keys.resize(arr.size())
	for i in range(arr.size()):
		keys[i] = "%08d\u0001%s" % [int(counts.get(String(arr[i].id), 0)), arr[i].lname()]
	# most played first unless the arrow is flipped (names A-Z within a count)
	var out := _sorted_by_keys(arr, keys, not desc)
	return out

# The Filters page's sorts (Rhythia.map_sort). Maps without the value (not
# ranked, never played, length unknown) go last, by name.
const MAP_SORTS := ["length_short", "length_long", "sp_high", "sp_low", "played", "unplayed",
		"recent_ranked", "recent_played", "notes_high", "notes_low"]
func _sorted_by_mode(arr: Array, mode: String) -> Array:
	var stats: Dictionary = Rhythia.get_lifetime_stats()
	var plays: Dictionary = stats.get("map_plays", {})
	var last = stats.get("map_last", {})
	if not (last is Dictionary):
		last = {}
	var lm = get_node_or_null("/root/LobbyManager")
	var ranked: Dictionary = {}
	if lm != null and lm.get("ranked_map_info") is Dictionary:
		for k in lm.ranked_map_info.keys():
			ranked[canon_key(String(k))] = lm.ranked_map_info[k]
	var have := []
	var keys := []
	var rest := []
	var desc := false
	for s in arr:
		var v = null
		match mode:
			"length_short", "length_long":
				if float(s.last_ms) > 0: v = float(s.last_ms)
			"notes_high", "notes_low":
				if int(s.note_count) > 0: v = float(s.note_count)
			"sp_high", "sp_low":
				var r = ranked.get(_canon(String(s.id)))
				if r is Dictionary and float(r.xp) > 0: v = float(r.xp)
			"recent_ranked":
				var r2 = ranked.get(_canon(String(s.id)))
				if r2 is Dictionary: v = float(r2.ranked_at)
			"recent_played":
				if last.has(String(s.id)): v = float(last[String(s.id)])
			"played":
				if int(plays.get(String(s.id), 0)) > 0: v = float(plays[String(s.id)])
			"unplayed":
				if int(plays.get(String(s.id), 0)) == 0: v = 0.0
		if v == null:
			rest.append(s)
		else:
			have.append(s)
			keys.append("%016.3f\u0001%s" % [v, s.lname()])
	desc = mode in ["length_long", "notes_high", "sp_high", "recent_ranked", "recent_played", "played"]
	if flip_display:
		desc = not desc # (the difficulty arrow flips it, like the other sorts)
	var out := _sorted_by_keys(have, keys, desc)
	out.append_array(_sorted_by_name(rest, false))
	return out

func build_list():
	disp = []
	favorite = []
	_fav_set = {}
	_st = search_text.to_lower()
	_at = author_search_text.to_lower()
	folder_filter = folders.active_set()
	for id in Rhythia.favorite_songs:
		var s = Rhythia.registry_song.get_item(id)
		if s and Rhythia.is_favorite(id) and search_matches(s):
			favorite.append(s)
	favorite.sort_custom(self, "sortsong")
	for s in favorite: _fav_set[s] = true
	disp.append_array(favorite)
	if String(Rhythia.map_sort) != "":
		var all := []
		for bucket in [easy, medium, hard, logic, amogus, unknown]:
			append_filtering_favorites(all, bucket)
		disp.append_array(_sorted_by_mode(all, String(Rhythia.map_sort)))
	elif Rhythia.sort_by_plays:
		var played := []
		for bucket in [easy, medium, hard, logic, amogus, unknown]:
			append_filtering_favorites(played, bucket)
		disp.append_array(_sorted_by_plays(played, flip_display))
	elif Rhythia.sort_by_stars:
		var rest := []
		for bucket in [easy, medium, hard, logic, amogus, unknown]:
			append_filtering_favorites(rest, bucket)
		disp.append_array(_sorted_by_stars(rest, flip_display))
	elif flip_display:
		append_filtering_favorites(disp, amogus)
		append_filtering_favorites(disp, logic)
		append_filtering_favorites(disp, hard)
		append_filtering_favorites(disp, medium)
		append_filtering_favorites(disp, easy)
		append_filtering_favorites(disp, unknown)
	else:
		append_filtering_favorites(disp, easy)
		append_filtering_favorites(disp, medium)
		append_filtering_favorites(disp, hard)
		append_filtering_favorites(disp, logic)
		append_filtering_favorites(disp, amogus)
		append_filtering_favorites(disp, unknown)
	_advent_first()
	if not christmas_view:
		_motd_first()

# The Christmas maps (LobbyManager.advent: December's 25 maps, one a day) are their own
# difficulty, "Christmas", in red and green. The Filters' C button (diffSort.gd, under the
# other difficulties) shows them and nothing else: all 25 days in order, the days that
# haven't come yet as locked rows. Without it, the maps whose day has come sit above every
# other map, in the order of their days.
var christmas_view := false
var _advent_songs := {} # Song -> its day
var _xmas_stubs := {}   # a row that is no map (a locked day, a map you don't have): what it says -> its Song
func _advent_first():
	_advent_songs = {}
	var lm = get_node_or_null("/root/LobbyManager")
	if lm == null or not lm.advent_shown():
		christmas_view = false
		return
	var by_day := {}
	for s in songs:
		if s == null:
			continue
		var day: int = lm.advent_day_of(String(s.id))
		if day > 0 and not by_day.has(day) and (not s.is_broken or show_broken_maps):
			by_day[day] = s
	if christmas_view:
		disp = []
		for d in lm.advent.get("days", []):
			if not (d is Dictionary):
				continue
			var day: int = int(d.get("day", 0))
			if by_day.has(day):
				_advent_songs[by_day[day]] = day
				disp.append(by_day[day])
			else:
				disp.append(_xmas_stub(d))
		return
	var found := []
	for day in by_day:
		var s = by_day[day]
		if (_st != "" or _at != "") and not ((_st == "" or s.lname().find(_st) != -1) and (_at == "" or s.creator.to_lower().find(_at) != -1)):
			continue
		_advent_songs[s] = day
		found.append([day, s])
	found.sort_custom(self, "_by_day_desc")
	for f in found:
		disp.erase(f[1])
		disp.push_front(f[1])

# a day's row when there is no map to show for it: its day is still to come, no map has
# been picked, or you don't have the map. It can't be selected (Savia.select_song says why).
func _xmas_stub(d: Dictionary) -> Song:
	var day: int = int(d.get("day", 0))
	var name: String = Globals.s(d.get("song_name", ""))
	var lm = get_node_or_null("/root/LobbyManager")
	var opens: String = lm.advent_opens(day) if lm != null else ""
	var title: String = ("Locked  -  opens " + opens) if opens != "" else "Locked"
	var why: String = ("Day %d opens %s." % [day, opens]) if opens != "" else ("Day %d isn't open yet." % day)
	var locked := true
	if bool(d.get("unlocked", false)):
		locked = false
		if name == "":
			title = "No map picked yet"
			why = "No map has been picked for day %d yet." % day
		else:
			title = name
			why = "You don't have \"%s\" yet: get it from the Content Browser's maps or the website's Maps page." % name
	var key := "%d|%s|%s" % [day, title, str(locked)]
	if _xmas_stubs.has(key):
		return _xmas_stubs[key]
	var s := Song.new("christmas_day_%d" % day, title, "Christmas")
	s.set_meta("xmas_stub", why)
	s.set_meta("xmas_day", day)
	s.set_meta("xmas_locked", locked)
	_xmas_stubs[key] = s
	return s

func _by_day_desc(a, b) -> bool:
	return a[0] > b[0]

func _on_advent_changed():
	if is_inside_tree():
		reload_to_current_page()

# a Christmas map's button: red or green by its day, "CHRISTMAS" and the day on it
const XMAS_RED := Color(0.89, 0.19, 0.25)
const XMAS_GREEN := Color(0.09, 0.64, 0.35)
func _mark_christmas(btn: Panel, day: int, locked: bool = false):
	# red and green together: the button's own outline goes red, a green one sits just
	# inside it, and the two colours share the tag
	var red: Color = XMAS_RED.darkened(0.5) if locked else XMAS_RED
	var green: Color = XMAS_GREEN.darkened(0.5) if locked else XMAS_GREEN
	btn.self_modulate = red
	var inner := Panel.new()
	inner.name = "ChristmasGreen"
	inner.mouse_filter = MOUSE_FILTER_IGNORE
	inner.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	inner.margin_left = 6
	inner.margin_top = 6
	inner.margin_right = -6
	inner.margin_bottom = -6
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_color = green
	sb.set_border_width_all(5)
	inner.add_stylebox_override("panel", sb)
	btn.add_child(inner)
	btn.move_child(inner, 0)
	var lm = get_node_or_null("/root/LobbyManager")
	var state := "  -  LOCKED" if locked else ("  -  DONE" if lm != null and lm.advent_done(day) else "")
	var row := HBoxContainer.new()
	row.name = "ChristmasTag"
	row.mouse_filter = MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGN_END
	row.add_constant_override("separation", 0)
	row.anchor_left = 1
	row.anchor_right = 1
	row.margin_left = -320
	row.margin_right = -16
	row.margin_top = 12
	var font = null
	var nf = btn.get_node("Name").get_font("font")
	if nf is DynamicFont:
		font = nf.duplicate()
		font.size = int(max(12, nf.size * 0.7))
	var parts := [["CHRIST", red.lightened(0.4)], ["MAS", green.lightened(0.45)], ["  -  DAY %d" % day, red.lightened(0.4)], [state, green.lightened(0.45)]]
	for p in parts:
		if String(p[0]) == "":
			continue
		var l := Label.new()
		l.text = p[0]
		l.mouse_filter = MOUSE_FILTER_IGNORE
		l.add_color_override("font_color", p[1])
		l.add_color_override("font_color_shadow", Color(0, 0, 0, 0.8))
		if font != null:
			l.add_font_override("font", font)
		row.add_child(l)
	btn.add_child(row)

# The Map of the Day (LobbyManager.motd_song_id) at the very top, whatever the
# sort and filters (only a search for something else leaves it out)
var _motd_song = null
func _motd_first():
	_motd_song = null
	var lm = get_node_or_null("/root/LobbyManager")
	if lm == null or String(lm.motd_song_id) == "":
		return
	var found = null
	for s in songs:
		if s != null and canon_key(String(s.id)) == lm.motd_song_id:
			found = s
			break
	if found == null:
		return
	if (_st != "" or _at != "") and not search_matches(found):
		return
	disp.erase(found)
	disp.push_front(found)
	_motd_song = found

func _on_motd_changed():
	if is_inside_tree():
		reload_to_current_page()

func reload_to_current_page(_a = null):
	scrolling_to = false
	build_list()
	load_pg()

# Typing in the search boxes waits for a short pause before rebuilding the
# list, so big libraries don't lag on every key press.
const SEARCH_DELAY = 0.15
var _search_timer: SceneTreeTimer = null

func _queue_search():
	if not ready: return
	# (VR: typed a key at a time with the pointer, and the rebuild costs a few
	# headset frames: once when the typing stops, not after every key)
	_search_timer = get_tree().create_timer(0.5 if Rhythia.vr else SEARCH_DELAY)
	_search_timer.connect("timeout", self, "_run_queued_search", [_search_timer])

func _run_queued_search(t):
	if t != _search_timer or not is_inside_tree(): return
	_search_timer = null
	reload_to_current_page()
	emit_signal("search_updated")

func update_search_text(txt: String):
	search_text = txt
	_queue_search()

func update_author_search_text(txt: String):
	author_search_text = txt
	_queue_search()

func update_search_dfil(dfil: Array):
	difficulty_filter = dfil
	Rhythia.last_difficulty_filter = dfil
	if ready: reload_to_current_page()
	emit_signal("search_updated")

func update_search_showbroken(show: bool):
	show_broken_maps = show
	if ready: reload_to_current_page()

func update_search_showonline(show: bool):
	show_online_maps = show
	if ready: reload_to_current_page()

func update_search_xponly(show: bool):
	xp_only_maps = show
	if ready: reload_to_current_page()

func update_search_embossed(show: bool):
	embossed_only = show
	if ready: reload_to_current_page()

func update_search_completed(mode: int):
	completed_filter = int(clamp(mode, 0, 2))
	if ready: reload_to_current_page()

# (the ranked list comes from the server: until it's here every map counts as
# unranked, and the list is made again when it arrives)
func update_search_unranked(show: bool):
	unranked_only = show
	if show and ranked_song_ids.empty():
		var lm = get_node_or_null("/root/LobbyManager")
		if lm != null and lm.has_method("list_ranked_maps"):
			lm.list_ranked_maps()
	if ready: reload_to_current_page()

# The server keeps ranked maps by a cleaned-up key (savia_web src/util.js
# canonSongKey): lowercase, anything but a-z 0-9 _ - made "_", "m" in front
# of an empty key or one starting with "_". A map's own id can have capitals,
# spaces or other signs, so comparing them as they were left those ranked
# maps out of the Ranked filter. Both sides are compared as keys now.
var _canon_cache := {}
func _canon(id: String) -> String:
	if _canon_cache.has(id):
		return _canon_cache[id]
	var k := canon_key(id)
	_canon_cache[id] = k
	return k

static func canon_key(id: String) -> String:
	var src := id.strip_edges().to_lower()
	var out := ""
	for i in src.length():
		var c := src.ord_at(i)
		if (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95 or c == 45:
			out += char(c)
		else:
			# (JavaScript counts a character outside the BMP as two)
			out += "__" if c > 0xFFFF else "_"
	if out == "" or out.begins_with("_"):
		out = "m" + out
	return out.left(200)

func _on_ranked_maps_received(song_ids: Array):
	ranked_song_ids = {}
	for id in song_ids: ranked_song_ids[canon_key(String(id))] = true
	if (xp_only_maps or unranked_only or String(Rhythia.map_sort) in ["sp_high", "sp_low", "recent_ranked"]) and ready: reload_to_current_page()

# the Filters page picked a sort
func update_search_sort_mode():
	if ready: reload_to_current_page()

func update_search_flipped(flip: bool):
	flip_display = flip
	if ready: reload_to_current_page()

func update_search_flip_name(flip: bool):
	flip_name = flip
	_sort_buckets()
	if ready: reload_to_current_page()

func sortab(a, b): return a < b

func update_search_sort_stars(_on: bool):
	if ready: reload_to_current_page()

# Maps without a rating (e.g. online maps not downloaded yet) go last.
func sortstars(a: Song, b: Song):
	var sa: float = a.star_rating_cached()
	var sb: float = b.star_rating_cached()
	if (sa < 0.0) != (sb < 0.0):
		return sb < 0.0
	if sa != sb:
		return sa > sb if flip_display else sa < sb
	return a.name.to_lower() < b.name.to_lower()

func sortsongsimple(a: Song, b: Song):
	if flip_name:
		if a.name != b.name: return a.name.to_lower() > b.name.to_lower()
		else: return a.id > b.id
	else:
		if a.name != b.name: return a.name.to_lower() < b.name.to_lower()
		else: return a.id < b.id

func sortsong(a: Song, b: Song):
	var ad = a.difficulty
	var bd = b.difficulty
	if ad == -1: ad = 255
	if bd == -1: bd = 255
	if ad != bd:
		if flip_display: return ad > bd
		else: return ad < bd
	else: return sortsongsimple(a, b)

func reset_filters(keep_difficulties: bool = false):
	print("resetting filters")
	emit_signal("reset_filters")
	if not keep_difficulties:
		update_search_dfil([Globals.DIFF_UNKNOWN, Globals.DIFF_EASY, Globals.DIFF_MEDIUM, Globals.DIFF_HARD, Globals.DIFF_LOGIC, Globals.DIFF_AMOGUS])
	update_search_showbroken(false)

	update_search_flipped(false)
	update_search_flip_name(false)
	update_search_xponly(false)
	update_search_embossed(false)
	Rhythia.last_search_embossed_only = false
	update_search_unranked(false)
	Rhythia.last_search_completed = 0
	update_search_completed(0)
	folders.set_active(-1)

# Groups maps by difficulty. The groups are rebuilt from scratch so maps that
# were removed or re-imported don't linger as duplicates.
func prepare_songs():
	easy = []; medium = []; hard = []; logic = []; amogus = []; unknown = []
	var seen := {}
	for i in range(songs.size()):
		var map: Song = songs[i]
		if seen.has(map): continue
		seen[map] = true
		match map.difficulty:
			Globals.DIFF_EASY: easy.append(map)
			Globals.DIFF_MEDIUM: medium.append(map)
			Globals.DIFF_HARD: hard.append(map)
			Globals.DIFF_LOGIC: logic.append(map)
			Globals.DIFF_AMOGUS: amogus.append(map)
			_: unknown.append(map)
	_sort_buckets()

func _sort_buckets():
	easy = _sorted_by_name(easy, flip_name)
	medium = _sorted_by_name(medium, flip_name)
	hard = _sorted_by_name(hard, flip_name)
	logic = _sorted_by_name(logic, flip_name)
	amogus = _sorted_by_name(amogus, flip_name)
	unknown = _sorted_by_name(unknown, flip_name)

func make_song_button(id: int = -1):
	if id < 0 or id >= disp.size():
		var btn: Panel = $EMPTY.duplicate()
		btn.rect_min_size = Vector2(int(size_x - (page_size / 2) * 10), 0)
		return btn
	var map: Song = disp[id]
	if map == null: return
	var btn: Panel
	match map.difficulty:
		Globals.DIFF_EASY: btn = $EASY.duplicate()
		Globals.DIFF_MEDIUM: btn = $MEDIUM.duplicate()
		Globals.DIFF_HARD: btn = $HARD.duplicate()
		Globals.DIFF_LOGIC: btn = $LOGIC.duplicate()
		Globals.DIFF_AMOGUS: btn = $AMOGUS.duplicate()
		_: btn = $NODIF.duplicate()
	btn.rect_min_size = Vector2(size_x - 50, 0)
	btn.get_node("Label").visible = false
	if map.has_cover:
		btn.get_node("Cover").visible = true
		btn.get_node("Cover").texture = map.get_cover_thumb()
	btn.get_node("Name").visible = true
	if map.name.length() > 55:
		btn.get_node("Name").text = strip_diacritics(map.name)
	else:
		btn.get_node("Name").text = map.name
	btn.song = map
	if map.warning != "" or map.is_broken:
		if map.is_broken: btn.get_node("Name").modulate = Color(1, 0.4, 0.4)
		else: btn.get_node("Name").modulate = Color(1, 1, 0.2)
	var rbtn: Button = btn.get_node("Select")
	if is_fav(map): btn.get_node("F").visible = true
	var fcol = folders.color_for(map.id)
	if fcol != null:
		var strip := ColorRect.new()
		strip.color = fcol
		strip.mouse_filter = MOUSE_FILTER_IGNORE
		strip.anchor_bottom = 1
		strip.margin_left = 6
		strip.margin_right = 12
		strip.margin_top = 6
		strip.margin_bottom = -6
		btn.add_child(strip)
	btn.get_node("Cloud").visible = map.is_online
	if map == _motd_song:
		_mark_motd(btn)
	elif _advent_songs.has(map):
		_mark_christmas(btn, _advent_songs[map])
	elif map.has_meta("xmas_stub"):
		_mark_christmas(btn, int(map.get_meta("xmas_day")), bool(map.get_meta("xmas_locked")))
		btn.get_node("Name").modulate = Color(1, 1, 1, 0.55 if bool(map.get_meta("xmas_locked")) else 0.85)
	rbtn.disabled = false
	rbtn.connect("pressed", self, "on_pressed", [id, map])

	rbtn.action_mode = 1
	rbtn.connect("button_down", self, "check_drag_on")
	rbtn.connect("button_up", self, "check_drag_off")
	rbtn.keep_pressed_outside = true
	if map == Rhythia.selected_song:
		btn.get_node("Select").pressed = true
	return btn

# the Map of the Day's button: a bright yellow outline (instead of its
# difficulty's colour) and its name on it, with a tick once you've passed it
const MOTD_YELLOW := Color(1, 0.9, 0.05)
func _mark_motd(btn: Panel):
	btn.self_modulate = MOTD_YELLOW
	var lm = get_node_or_null("/root/LobbyManager")
	var tag := Label.new()
	tag.name = "MotdTag"
	tag.text = "MAP OF THE DAY" + ("  -  DONE" if lm != null and lm.motd_completed else "")
	tag.add_color_override("font_color", MOTD_YELLOW)
	tag.add_color_override("font_color_shadow", Color(0, 0, 0, 0.8))
	var nf = btn.get_node("Name").get_font("font")
	if nf is DynamicFont:
		var f: DynamicFont = nf.duplicate()
		f.size = int(max(12, nf.size * 0.7))
		tag.add_font_override("font", f)
	tag.align = Label.ALIGN_RIGHT
	tag.anchor_left = 1
	tag.anchor_right = 1
	tag.margin_left = -260
	tag.margin_right = -12
	tag.margin_top = 8
	tag.mouse_filter = MOUSE_FILTER_IGNORE
	btn.add_child(tag)

func pg_up():
	if grid != null: return
	if cur_map < 0 or btns.empty(): return
	cur_map -= 1
	_tl_settled = false

	$Press.play()
	var out: Panel = btns.pop_back()
	tween_out(out)

	var btn: Panel = make_song_button(prev_index())
	btns.insert(0, btn)
	add_child(btn)
	move_child(btn, 0)
	btn.visible = true
	tween_in(btn)

func pg_down():
	if grid != null or btns.empty(): return
	if cur_map >= disp.size() - 1: return
	cur_map += 1
	_tl_settled = false

	$Press.play()
	var out: Panel = btns.pop_front()
	tween_out(out)
	var btn: Panel = make_song_button(next_index())
	btns.append(btn)
	add_child(btn)
	btn.visible = true
	tween_in(btn)

func tween_out(p: Panel):
	var tween = get_tree().create_tween()
	tween.tween_property(p, "rect_min_size", Vector2(size_x - (page_size / 2) * 10, 0), 0.2)
	tween.tween_callback(p, "queue_free")

func tween_in(p: Panel):
	var tween = get_tree().create_tween()
	tween.tween_property(p, "rect_min_size", Vector2(size_x - (next_index() - prev_index()) / 2 * 10, 90), 0.2)

# Runs every physics frame: eases each button toward its width. (It used to
# start a new tween per button per frame, thousands a second, many aimed at
# buttons that were already being freed when the list rebuilt.)
# (the buttons' widths ease to their place; once all are there it stops
# looking, 120 times a second, until the list moves or is built again)
var _tl_settled := false
var _win_check := 0.0
func tween_length():
	if _tl_settled:
		return
	var mid: int = (next_index() - prev_index()) / 2
	var moved := false
	for i in btns.size():
		var b = btns[i]
		if not is_instance_valid(b) or b.is_queued_for_deletion():
			continue
		var target := Vector2(size_x - 15 * abs(mid - i), 90)
		var cur: Vector2 = b.rect_min_size
		if cur.distance_squared_to(target) > 0.25:
			b.rect_min_size = cur.linear_interpolate(target, 0.25)
			moved = true
	_tl_settled = not moved


func _input(ev: InputEvent):
	if grid == null and is_visible_in_tree() and ev is InputEventMouseButton and ev.is_pressed():
		if (ev.button_index == BUTTON_WHEEL_UP or ev.button_index == BUTTON_WHEEL_DOWN) \
			and (Rhythia.alt_held(ev) or not get_global_rect().has_point(Rhythia.menu_mouse(self)) or Rhythia.wheel_blocked(self)):
			return
		if ev.button_index == BUTTON_WHEEL_UP:
			scrolling_to = false
			call_deferred("pg_up")
		elif ev.button_index == BUTTON_WHEEL_DOWN:
			scrolling_to = false
			call_deferred("pg_down")
	if ev is InputEventKey and ev.is_pressed():

		if ev.scancode == KEY_F2:
			print("F2")
			select_random()


func handle_window_resize():

	if ready: size_list()

func firstload():

	get_parent().get_parent().get_parent().get_node("ScrollControl/P").connect("button_down", self, "pg_down_cont")
	get_parent().get_parent().get_parent().get_node("ScrollControl/M").connect("button_down", self, "pg_up_cont")
	get_parent().get_parent().get_parent().get_node("ScrollControl/P").connect("button_up", self, "pg_down_stop")
	get_parent().get_parent().get_parent().get_node("ScrollControl/M").connect("button_up", self, "pg_up_stop")
	_make_top_button(get_parent().get_parent().get_parent().get_node("ScrollControl"))

	get_parent().get_parent().get_node("T/Random").connect("pressed", self, "select_random")
	_apply_grid()
	if not Rhythia.is_connected("map_grid_changed", self, "_apply_grid"):
		Rhythia.connect("map_grid_changed", self, "_apply_grid")
	prepare_songs()
	reload_to_current_page()
	ready = true
	Rhythia.connect("favorite_songs_changed", self, "reload_to_current_page")
	folders.connect("changed", self, "reload_to_current_page")
	Rhythia.connect("download_done", self, "update_clouds")
	Rhythia.connect("thumbs_ready", self, "update_clouds")
	get_viewport().connect("size_changed", self, "handle_window_resize")
	Rhythia.emit_signal("map_list_ready")

func update_clouds():
	if grid != null:
		# (the grid's covers come from CoverSq, not these thumbnails: only the
		# clouds; refilling every tile here each time a thumbnail was made
		# was what made the grid lag, worst in VR)
		grid.update_clouds()
		return
	for btn in btns:
		if is_instance_valid(btn) and btn.get("song"):
			var map: Song = btn.song
			if btn.has_node("Cloud"):
				btn.get_node("Cloud").visible = btn.song.is_online
			if map.has_cover and btn.has_node("Cover"):
				var cover_node = btn.get_node("Cover")
				cover_node.texture = map.get_cover_thumb()
				cover_node.visible = true


# The empty square above UP (it lines UP up with the filters) is a "back to
# the top" button: same look as UP / DOWN, a small TOP label. It jumps to the
# first map without changing which map is selected. A BOTTOM one, the same,
# under DOWN jumps to the last map.
func _make_top_button(sc: Node):
	# (what the strip's two long buttons and the Random button do, when you rest on them)
	for pair in [["M", "Scroll up (hold to keep going)"], ["P", "Scroll down (hold to keep going)"]]:
		var hold = sc.get_node_or_null(pair[0])
		if hold is Button and hold.hint_tooltip == "":
			hold.hint_tooltip = pair[1]
	var rnd = get_node_or_null("../../T/Random")
	if rnd is Button and rnd.hint_tooltip == "":
		rnd.hint_tooltip = "Picks a random map from the ones the list is showing now"
	var b = sc.get_node_or_null("bump")
	var up = sc.get_node_or_null("M")
	if not (b is Button) or not (up is Button):
		return
	if sc.get_node_or_null("bottom") == null:
		var bottom := Button.new()
		bottom.name = "bottom"
		bottom.rect_min_size = Vector2(0, b.rect_min_size.y)
		bottom.theme = b.theme
		bottom.action_mode = b.action_mode
		sc.add_child(bottom)
		_style_jump_button(bottom, up, "BOTTOM", "To the bottom of the map list", "go_to_bottom", 11)
		# (the map panel reaches past the bottom of the screen: a gap keeps
		# BOTTOM fully on it)
		var gap := Control.new()
		gap.name = "bottom_gap"
		gap.rect_min_size = Vector2(0, 28)
		gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sc.add_child(gap)
	_style_jump_button(b, up, "TOP", "Back to the top of the map list", "go_to_top", 14)

func _style_jump_button(b: Button, up: Button, text: String, tip: String, method: String, size: int):
	b.modulate = Color(1, 1, 1, 1)
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_stylebox_override(st, up.get_stylebox(st))
	b.focus_mode = Control.FOCUS_NONE
	b.hint_tooltip = tip
	var src: Label = up.get_node_or_null("Label")
	if src != null:
		var l: Label = src.duplicate()
		l.text = text
		l.margin_top = 0
		l.margin_bottom = 0
		var f = src.get_font("font")
		if f is DynamicFont:
			f = f.duplicate()
			f.size = size
			f.outline_size = 2
			f.extra_spacing_char = 0
			l.add_font_override("font", f)
		b.add_child(l)
	if not b.is_connected("pressed", self, method):
		b.connect("pressed", self, method)

func go_to_bottom():
	if disp.size() == 0:
		return
	if grid != null:
		grid.to_bottom()
		return
	scroll_up = false
	scroll_down = false
	momentum = 0
	cur_map = disp.size() - 1
	load_pg()

func go_to_top():
	if disp.size() == 0:
		return
	if grid != null:
		grid.to_top()
		return
	scroll_up = false
	scroll_down = false
	momentum = 0
	cur_map = 0
	load_pg()

func pg_up_cont():
	scrolling_to = false
	if grid != null:
		grid.hold_scroll(-1)
		return
	scroll_up = true

func pg_up_stop():
	scroll_up = false
	if grid != null:
		grid.hold_scroll(0)

func pg_down_cont():
	scrolling_to = false
	if grid != null:
		grid.hold_scroll(1)
		return
	scroll_down = true

func pg_down_stop():
	scroll_down = false
	if grid != null:
		grid.hold_scroll(0)

# A tile of the grid view was clicked: pick that map, or play it on a quick
# second click (like the list's buttons)
func grid_pressed(i: int):
	if i < 0 or i >= disp.size(): return
	$Press.play()
	cur_map = i
	var s: Song = disp[i]
	if s != Rhythia.selected_song:
		Rhythia.select_song(s)
	elif pt < 0.25 and pt >= 0.06:
		play_song()
	pt = 0
	get_viewport().get_node("Menu/Main/Maps/Results").visible = true

# Grid view on / off while the game runs (Settings > Grid Map List or the
# Filters page): swap the list's buttons for the grid or back, keeping the
# picked map in view
func _apply_grid(_v = null):
	var want: bool = bool(Rhythia.get("map_grid"))
	if want and grid == null:
		grid = MapGrid.new(self)
		get_parent().add_child(grid)
	elif not want and grid != null:
		grid.queue_free()
		grid = null
	else:
		return
	scroll_up = false
	scroll_down = false
	scrolling_to = false
	momentum = 0
	if not ready:
		return
	if Rhythia.selected_song != null:
		var i = disp.find(Rhythia.selected_song)
		if i != -1:
			cur_map = i
	load_pg()
	if grid != null:
		grid.call_deferred("show_index", cur_map, true)

func scroll_to(i: int):
	if i < 0 or i >= disp.size(): return
	scroll_target = i
	scrolling_to = true

func refresh_songs():
	songs = Rhythia.registry_song.get_items()
	prepare_songs()
	build_list()
	if grid != null:
		grid.refresh()

func scroll_to_song(id) -> bool:
	var song = Rhythia.registry_song.get_item(id) if Rhythia.registry_song else false
	if not song: return false
	var i = disp.find(song)
	if i == -1:
		refresh_songs()
		song = Rhythia.registry_song.get_item(id) if Rhythia.registry_song else false
		if not song: return false
		i = disp.find(song)
		if i == -1: return false
	cur_map = i
	load_pg(true)
	return true

func _ready():

	randomize()
	if not visible: return
	$EASY.visible = false
	$MEDIUM.visible = false
	$HARD.visible = false
	$LOGIC.visible = false
	$AMOGUS.visible = false
	$NODIF.visible = false
	$EMPTY.visible = false

	difficulty_filter = Rhythia.last_difficulty_filter

	if not Online.is_connected("db_maps_done", self, "refresh_songs"):
		Online.connect("db_maps_done", self, "refresh_songs")
	if not Rhythia.is_connected("local_maps_loaded", self, "refresh_songs"):
		Rhythia.connect("local_maps_loaded", self, "refresh_songs")

	var lobby_manager = get_node_or_null("/root/LobbyManager")
	if lobby_manager != null:
		if not lobby_manager.is_connected("ranked_maps_received", self, "_on_ranked_maps_received"):
			lobby_manager.connect("ranked_maps_received", self, "_on_ranked_maps_received")
		if not lobby_manager.is_connected("motd_changed", self, "_on_motd_changed"):
			lobby_manager.connect("motd_changed", self, "_on_motd_changed")
		if not lobby_manager.is_connected("advent_changed", self, "_on_advent_changed"):
			lobby_manager.connect("advent_changed", self, "_on_advent_changed")
		lobby_manager.list_ranked_maps()
		lobby_manager.get_motd()

	Engine.iterations_per_second = 60
	call_deferred("firstload")

	size_list()

var _stop_loading_covers: bool = false

func _exit_tree():
	_stop_loading_covers = true

func size_list():
	size_x = get_viewport_rect().size.x / 2.8
	_tl_settled = false
	$"..".rect_min_size.x = size_x

func _load_covers():
	var allmaps: Array = Rhythia.registry_song.get_items()
	for i in range(allmaps.size()):
		if _stop_loading_covers:
			return
		var song = allmaps[i]
		# Covers are normally all loaded during startup already.
		if song.has_cover and not song.cover_ready():
			var img = song._decode_cover_pixels()
			song._cover_mutex.lock()
			song._decoded_cover_image = img
			song._cover_mutex.unlock()

func strip_diacritics(s: String):








	var pool: PoolByteArray = s.to_utf8()

	var output_bytes: Array = []


	var byte_values_to_remove = [
		128, 129, 130, 131, 132, 133, 134,
		135, 136, 137, 138, 139, 140, 141,
		142, 143, 144, 145, 146, 147, 148,
		149, 150, 151, 152, 153, 154, 155,
		156, 157, 158, 159, 160, 161, 162,
		163, 164, 165, 166, 167, 168, 169,
		170, 171, 172, 173, 174, 175, 176,
		177, 178, 179, 180, 181, 182, 183,
		184, 185, 186, 187, 188, 189, 190,
		191, 128, 129, 130, 131, 132, 133,
		134, 135, 136, 137, 138, 139, 140,
		141, 142, 143, 144, 145, 146, 147,
		148, 149, 150, 151, 152, 153, 154,
		155, 156, 157, 158, 159, 160, 161
	]


	var removed: bool = false
	for i in range(pool.size() - 1, -1, -1):
		if removed:
			removed = false
			continue
		var byte_value = pool[i]
		var prev_byte = -1
		if i != 0:
			prev_byte = pool[i - 1]

		if byte_value in byte_values_to_remove:

			if prev_byte == 204 or prev_byte == 205:
				removed = true
				continue
		output_bytes.insert(0, byte_value)

	return PoolByteArray(output_bytes).get_string_from_utf8()
