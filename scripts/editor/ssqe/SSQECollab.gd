extends Node
# Mapping together in the map editor (Chromia's take on SSQE+'s collab), over
# the Chromia server's connection and Chromia accounts.
#
# A shared map lives on the server (savia_web server/src/collabmaps.js): its
# song, its notes, its timing points, bookmarks and extra objects, and the
# people in it. Everyone edits that one copy: each editor sends its changes
# to the server, which keeps them and passes them on to whoever else has the
# map open. Nobody's game keeps a copy of its own: only the song is kept
# (once, in user://editor_collab/, so it isn't downloaded every time), and
# the notes come from the server each time it opens.
#
# COLLABORATE on the editor's start screen: your shared maps (OPEN, PEOPLE,
# LEAVE / DELETE) and SHARE for any of your own maps (its song goes up, then
# it opens as a shared map). Shared maps are also at the top of the start
# screen's list. Adding someone is for good: it's in their list (and yours)
# until they leave it or whoever made it deletes it, after the game closes too.
#
# While editing: each person has a color; you see where the others are in the
# song (a line on the track and the timeline), their mouse over the grid, and
# the notes they placed in their color. Notes go out as changes (what's been
# added and removed since what the server last had), so people editing at
# once don't overwrite each other. The server sends a fingerprint of its notes
# every few seconds; if this side's doesn't match twice running, it asks for
# the whole map again.

const SSQEMap = preload("res://scripts/editor/ssqe/SSQEMap.gd")
const F = preload("res://scripts/editor/ssqe/SSQEFormats.gd")
const SSQESettings = preload("res://scripts/editor/ssqe/SSQESettings.gd")
const EditorProject = preload("res://scripts/editor/EditorProject.gd")

const TICK := 0.033
const UP_PER_TICK := 3 # song pieces going up a tick (about 4 MB a second)
const MAX_DIFF := 2000 # notes in one change sent (a big paste goes out over a few ticks)
const COLORS := [Color8(255, 160, 0), Color8(0, 200, 255), Color8(130, 255, 90), Color8(255, 90, 200), Color8(255, 230, 60),
	Color8(170, 120, 255), Color8(255, 110, 90), Color8(60, 230, 190), Color8(240, 240, 240), Color8(120, 170, 255)]
const TEXT := Color(0.898039, 0.94902, 1, 1)
const DIM := Color(0.62, 0.6, 0.68, 1)
const ACCENT := Color(1, 0.756863, 0.960784)

var page # EditorPage
var lm # LobbyManager
var s = null # the shared map open now (null: none)
var projects := [] # the shared maps you're in (the server's cmap_projects), newest first
var projects_known := false
var up = null # one of your maps being shared: its song going up
var _asked_list := -100000
var _acc := 0.0
var _moving := false # (being moved to or from the root for a playtest: not closing it)
var _armed := "" # a LEAVE / DELETE / REMOVE pressed once (pressed again: done)

# UI
var layer: CanvasLayer
var overlay: Control
var bar: PanelContainer
var bar_label: Label
var waiting: ColorRect
var waiting_label: Label
var popup: PanelContainer
var popup_label: Label
var _popup_added = null # {id, title, at}
var list_panel: PanelContainer
var list_title: Label
var list_sub: Label
var list_box: VBoxContainer
var add_row: HBoxContainer
var add_edit: LineEdit
var back_btn: Button
var panel_mode := "hub" # "hub": your shared maps / "people": who's in one
var panel_id := ""
var f_reg: DynamicFont
var f_bold: DynamicFont
var f_title: DynamicFont
var _shown := {} # number -> Vector2 (their mouse, eased)

func _ready():
	pause_mode = PAUSE_MODE_PROCESS
	lm = get_node_or_null("/root/LobbyManager")
	if lm and lm.has_signal("collab_event"):
		lm.connect("collab_event", self, "_on_event")
	_build_ui()
	call_deferred("ask_list")

# the editor went away (another scene, the game closing) with a shared map
# open: closed on the server (a playtest isn't this: keep_for_playtest)
func _exit_tree():
	if _moving or s == null:
		return
	_send_server({"type": "cmap_close"})
	s = null

# ================================================================== a playtest

# EditorPage.playtest: the game's scene is about to replace the editor's. The
# shared map stays open (here, under the root) and keeps taking in the others'
# changes; back in the editor, the map that opens is brought up to date.
func keep_for_playtest():
	if s == null:
		return
	s.away = true
	s.back_at = 0
	page = null
	popup.visible = false
	list_panel.visible = false
	move_to(get_tree().root, "KeptCollab")
	_refresh_ui()
	overlay.update()

# EditorPage._ready, back from the playtest
func adopt(new_page):
	page = new_page
	move_to(new_page, "Collab")
	if s:
		s.back_at = OS.get_ticks_msec()
	_refresh_ui()

func move_to(parent: Node, new_name: String):
	_moving = true
	if get_parent():
		get_parent().remove_child(self)
	name = new_name
	parent.add_child(self)
	_moving = false

func _come_back(ed):
	var old = s.map
	s.away = false
	if old != null and ed.map != old:
		# the map as it was saved for the playtest, plus what the others did meanwhile
		var map = ed.map
		map.notes.items = old.notes.items.duplicate()
		map.notes.sort()
		map.notes.set_selected([])
		s.map = map
		s.extra = ""
		_apply_extra(extra_of(old))
		ed.on_map_changed()
		_index_all()
		s.version = -1
	_send_server({"type": "cmap_resync"})
	_toast("Back to the shared map")
	_refresh_ui()

# ================================================================== helpers

func me() -> int:
	return int(lm.my_player_number) if lm else -1

func active() -> bool:
	return s != null

func _ed():
	return page.ed if page else null

func _toast(text: String, kind := "info"):
	var ed = _ed()
	if ed and ed.is_visible_in_tree() and ed.has_method("toast"):
		ed.toast(text.to_upper(), kind)
	else:
		Globals.notify(Globals.NOTIFY_WARN if kind == "warn" else Globals.NOTIFY_INFO, text, "Map Together")

func _message(text: String):
	Globals.notify(Globals.NOTIFY_INFO, text, "Map Together")

func _send_server(payload: Dictionary):
	if lm:
		lm.collab_send(payload)

# to the others editing it (or one person)
func send(d: Dictionary, to := -1):
	var m := {"type": "cmap_send", "id": s.id, "d": d}
	if to > 0:
		m["to"] = to
	_send_server(m)

static func _r3(v: float) -> String:
	return "%.3f" % (round(v * 1000.0) / 1000.0)

# a note as the others get it: "x|y|ms", then "|style|direction" when it eases,
# "|g" for a ghost note and "|v<speed>" for its own SV (Chromia's, SSQEMap)
static func key_of(n) -> String:
	var v := Vector3(n.x, n.y, n.ms)
	var nsv_k := int(round(float(n.nsv) * 1000.0))
	var e: int = ((1 + n.style * 64 + n.direction) if n.enable_easing else 0) + (4096 if n.ghost else 0) + nsv_k * 8192
	if n._ck_v == v and n._ck_e == e and n._ck != "":
		return n._ck
	var k := "%s|%s|%d" % [_r3(n.x), _r3(n.y), int(round(n.ms))]
	if n.enable_easing:
		k += "|%d|%d" % [n.style, n.direction]
	if n.ghost:
		k += "|g"
	if nsv_k != 1000:
		k += "|v" + _r3(float(n.nsv))
	n._ck = k
	n._ck_h = k.hash()
	n._ck_v = v
	n._ck_e = e
	return k

static func note_of(k: String):
	var p := k.split("|")
	if p.size() < 3:
		return null
	var nums := []
	var ghost := false
	var nsv := 1.0
	for i in range(3, p.size()):
		var t: String = p[i]
		if t == "g":
			ghost = true
		elif t.begins_with("v"):
			nsv = float(t.substr(1))
		else:
			nums.append(int(t))
	var easing := nums.size() >= 2
	var n = SSQEMap.note(float(p[0]), float(p[1]), int(p[2]), easing, int(nums[0]) if easing else 0, int(nums[1]) if easing else 0)
	n.ghost = ghost
	if nsv > 0.0:
		n.nsv = nsv
	return n

static func count_keys(items: Array) -> Dictionary:
	var m := {}
	for n in items:
		var k := key_of(n)
		m[k] = int(m.get(k, 0)) + 1
	return m

# a fingerprint of the notes, the same whatever order they're in
static func hash_notes(items: Array) -> int:
	var h := items.size()
	for n in items:
		key_of(n)
		h = (h + n._ck_h) & 0x7fffffff
	return h

static func extra_of(map) -> String:
	var t := []
	for p in map.timing_points:
		t.append([p.bpm, p.ms])
	var b := []
	for x in map.bookmarks:
		b.append([x.text, x.ms, x.end_ms])
	var v := []
	for o in map.vfx_objects.items:
		v.append("%d|%s" % [o.id, o.to_text()])
	var sp := []
	for o in map.special_objects.items:
		sp.append("%d|%s" % [o.id, o.to_text()])
	return to_json({"t": t, "b": b, "v": v, "s": sp, "o": int(map.props.get("exportOffset", 0))})


# ================================================================== your shared maps

func can_collab(quiet := false) -> bool:
	if lm == null or not bool(lm.get("collab_maps_supported")):
		if not quiet:
			_message("Mapping together needs the updated Chromia server (connect to the internet and try again in a moment).")
		return false
	if me() <= 0:
		if not quiet:
			_message("Go online first (the game connects by itself; give it a moment).")
		return false
	return true

# the list from the server again (at most every few seconds)
func ask_list(force := false):
	if lm == null or not bool(lm.get("collab_maps_supported")):
		return
	if not force and OS.get_ticks_msec() - _asked_list < 4000:
		return
	_asked_list = OS.get_ticks_msec()
	_send_server({"type": "cmap_list"})

func project_of(id: String):
	for p in projects:
		if p is Dictionary and String(p.get("id", "")) == id:
			return p
	return null

func _names(list) -> String:
	var out := []
	for m in (list if list is Array else []):
		if m is Dictionary:
			out.append(Globals.s(m.get("name", "")))
	return PoolStringArray(out).join(", ")

static func cache_dir(id: String) -> String:
	return EditorProject.collab_root().plus_file("collab_" + id)

# what's kept here of one that's gone (deleted, or you're out of it)
static func forget_cache(id: String):
	if id != "" and id.is_valid_hex_number():
		EditorProject.delete_project("collab_" + id)

func _on_event(msg: Dictionary):
	# (the server says who you are: a game that hasn't had the online list doesn't know)
	if lm and int(msg.get("you", -1)) > 0 and int(lm.my_player_number) <= 0:
		lm.my_player_number = int(msg.get("you", -1))
	var t := Globals.s(msg.get("type", ""))
	var id := Globals.s(msg.get("id", ""))
	var mine: bool = s != null and id == String(s.id)
	match t:
		"cmap_projects":
			projects = msg.get("projects", []) if msg.get("projects") is Array else []
			projects_known = true
			_fill_list()
			if page and page.has_method("collab_list_changed"):
				page.collab_list_changed()
		"cmap_new_ok":
			if up != null and String(up.id) == "":
				up.id = id
				up.n = int(msg.get("n", 0))
				up.chunk = int(msg.get("chunk", 48 * 1024))
				up.i = 0
		"cmap_ready":
			if up != null and String(up.id) == id:
				var got: Dictionary = up
				up = null
				_fill_list()
				open_shared(id, got)
		"cmap_added":
			var st: Dictionary = page.ed.s if page and page.ed else SSQESettings.load_settings()
			var text := "%s added you to \"%s\"." % [Globals.s(msg.get("name", "Someone")), Globals.s(msg.get("title", "a map"))]
			if not bool(st.get("allowCollabInvites", true)) or s != null or Rhythia.in_map:
				_message(text + " It's in COLLABORATE in the Map Editor.")
			else:
				_popup_added = {"id": id, "at": OS.get_ticks_msec()}
				popup_label.text = text + " It stays in your list in the Map Editor."
				popup.visible = true
		"cmap_gone":
			var why := Globals.s(msg.get("why", ""))
			if why != "missing":
				forget_cache(id)
			if mine:
				var title: String = s.title
				leave(true)
				if page and page.project != null:
					page.close_project()
				_message(("\"%s\" was deleted by whoever made it." if why == "deleted" else ("You were taken out of \"%s\"." if why == "removed" else "\"%s\" isn't there anymore.")) % title)
			elif why == "removed":
				_message("You were taken out of \"%s\"." % Globals.s(msg.get("title", "a shared map")))
			ask_list(true)
		"cmap_state":
			if mine:
				s.title = Globals.s(msg.get("title", s.title))
				s.mine = bool(msg.get("mine", false))
				s.ext = Globals.s(msg.get("ext", "mp3"))
				s.size = int(msg.get("size", 0))
				s.v = Globals.s(msg.get("v", ""))
				s.n = int(msg.get("n", 0))
				s.got_state = true
				_check_song()
		"cmap_snap":
			if mine:
				_got_snap_part(msg)
		"cmap_chunk":
			if mine:
				_got_chunk(msg)
		"cmap_room":
			if mine:
				_on_room(msg)
		"cmap_msg":
			if mine and msg.get("d") is Dictionary:
				var d: Dictionary = msg.d
				d["f"] = int(msg.get("from", -1))
				d["nm"] = Globals.s(msg.get("name", "Someone"))
				_receive(d)
		"cmap_sum":
			if mine:
				_on_sum(int(msg.get("h", 0)))
		"cmap_left":
			if mine:
				var who := int(msg.get("from", -1))
				if s.peers.has(who):
					_toast("%s closed the map" % Globals.s(msg.get("name", "Someone")))
				_drop_peer(who)
		"cmap_error":
			_message(Globals.s(msg.get("text", "Something went wrong.")))
			if up != null and String(up.id) == "":
				up = null # (the server said no to sharing it)
				_fill_list()
			# (couldn't open it)
			if s != null and s.phase == "loading" and not s.got_state:
				leave(true)
		"collab_invited":
			# an older game asking to map together the old way: this one can't
			_send_server({"type": "collab_reply", "room": Globals.s(msg.get("room", "")), "accept": false, "busy": false})

func _answer_added(open_it: bool):
	popup.visible = false
	var a = _popup_added
	_popup_added = null
	if a != null and open_it:
		open_shared(String(a.id))

# ------------------------------------------------------------------ sharing one of your maps

func share_project(pid: String):
	if not can_collab():
		return
	if up != null:
		_message("One of your maps is being shared already. Give it a moment.")
		return
	var pr = EditorProject.load_project(pid)
	if pr == null:
		_message("Couldn't open that map.")
		return
	if page and page.project != null and page.project.pid == pid and page.has_method("autosave"):
		page.autosave() # (what's open now, as it is)
		pr = EditorProject.load_project(pid)
	var bytes: PoolByteArray = pr.audio_bytes()
	var ext := String(pr.audio_file).get_extension().to_lower()
	if bytes.empty() or not (ext in ["mp3", "ogg"]):
		_message("That map has no .mp3 or .ogg song stored, so it can't be shared.")
		return
	up = {"id": "", "pid": pid, "bytes": bytes, "ext": ext, "title": String(pr.title), "map": pr.build_map(), "i": 0, "n": 0, "chunk": 48 * 1024}
	_send_server({"type": "cmap_new", "title": String(pr.title), "ext": ext, "size": bytes.size()})
	_fill_list()

func _send_up():
	for _i in range(UP_PER_TICK):
		if up == null or String(up.id) == "" or int(up.i) >= int(up.n):
			return
		var i := int(up.i)
		var c := int(up.chunk)
		var b: PoolByteArray = up.bytes.subarray(i * c, min((i + 1) * c, up.bytes.size()) - 1)
		_send_server({"type": "cmap_up", "id": up.id, "i": i, "d": Marshalls.raw_to_base64(b)})
		up.i = i + 1
	if list_panel.visible and panel_mode == "hub" and Engine.get_frames_drawn() % 10 == 0:
		_fill_list()

# ------------------------------------------------------------------ people

func add_person(number: int):
	if panel_id == "" or number <= 0:
		return
	if not can_collab():
		return
	_send_server({"type": "cmap_invite", "id": panel_id, "number": number})

func _on_add_typed(_t = null):
	var t := add_edit.text.strip_edges().trim_prefix("#")
	if t.is_valid_integer():
		add_person(int(t))
		add_edit.text = ""
	else:
		_message("Type their player number (the # on their profile).")

func _arm_or(key: String) -> bool:
	if _armed == key:
		_armed = ""
		return true
	_armed = key
	_fill_list()
	return false

func remove_person(id: String, number: int):
	if _arm_or("rm:%s:%d" % [id, number]):
		_send_server({"type": "cmap_remove", "id": id, "number": number})

func leave_project(id: String):
	if not _arm_or("leave:" + id):
		return
	if s != null and String(s.id) == id:
		leave()
		if page and page.project != null:
			page.close_project()
	_send_server({"type": "cmap_remove", "id": id})
	forget_cache(id)

func delete_project(id: String):
	if not _arm_or("del:" + id):
		return
	if s != null and String(s.id) == id:
		leave()
		if page and page.project != null:
			page.close_project()
	_send_server({"type": "cmap_delete", "id": id})
	forget_cache(id)

# ================================================================== opening one

func open_shared(id: String, first = null):
	if not can_collab():
		return
	if s != null:
		leave()
	if page == null:
		return
	if page.project != null:
		page.close_project()
	var p = project_of(id)
	s = {
		"id": id, "title": Globals.s(p.get("title", "Shared map")) if p is Dictionary else (String(first.title) if first is Dictionary else "Shared map"),
		"mine": false, "ext": "mp3", "size": 0, "v": "", "n": 0, "got_state": false,
		"phase": "loading", "seed": first, "song": null, "song_ok": false, "snap": null, "snap_done": null,
		"peers": {}, "order": [], # number -> peer; colors by order in the room
		"map": null, "synced": {}, "version": -1, "extra": "", "last_p": "", "last_sel": "",
		"last_send": 0, "last_local": 0, "last_full": 0, "misses": 0, "got_snap": false,
		"known": {}, "cur": {}, "by_key": {}, "hsum": 0, "items_hash": 0, "scan_i": 0, "dirty": {}, "last_d": 0,
	}
	list_panel.visible = false
	page.call("_ensure_built")
	var sb = Rhythia.menu_node("Sidebar")
	if sb and sb.has_method("press_page"):
		sb.press_page(page)
	_send_server({"type": "cmap_open", "id": id})
	_refresh_ui()

# the song: kept from last time, from the map being shared, or downloaded
func _check_song():
	var d := cache_dir(String(s.id))
	var audio := d.plus_file("audio." + String(s.ext))
	var f := File.new()
	var have := ""
	if f.open(d.plus_file("collab.json"), File.READ) == OK:
		var p := JSON.parse(f.get_as_text())
		f.close()
		if p.error == OK and p.result is Dictionary:
			have = Globals.s(p.result.get("v", ""))
	if have == String(s.v) and f.file_exists(audio):
		s.song_ok = true
		_try_open()
		return
	if s.seed is Dictionary:
		_store_song(s.seed.bytes)
		return
	s.song = {"parts": [], "got": 0, "next": 0, "at": OS.get_ticks_msec()}
	s.song.parts.resize(int(s.n))
	_ask_song()

func _ask_song():
	var g: Dictionary = s.song
	while int(g.next) < int(s.n) and int(g.next) - int(g.got) < 16:
		_send_server({"type": "cmap_song", "id": s.id, "from": int(g.next), "count": 8})
		g.next = int(g.next) + 8

func _got_chunk(msg: Dictionary):
	if s.song == null:
		return
	var g: Dictionary = s.song
	var i := int(msg.get("i", -1))
	if i < 0 or i >= g.parts.size() or g.parts[i] != null:
		return
	g.parts[i] = Marshalls.base64_to_raw(Globals.s(msg.get("d", "")))
	g.got = int(g.got) + 1
	g.at = OS.get_ticks_msec()
	if int(g.got) < g.parts.size():
		_ask_song()
		return
	var bytes := PoolByteArray()
	for b in g.parts:
		bytes.append_array(b)
	s.song = null
	_store_song(bytes)

func _store_song(bytes: PoolByteArray):
	var d := cache_dir(String(s.id))
	Directory.new().make_dir_recursive(d)
	var f := File.new()
	if f.open(d.plus_file("audio." + String(s.ext)), File.WRITE) != OK:
		_message("Couldn't save the shared map's song.")
		leave()
		return
	f.store_buffer(bytes)
	f.close()
	if f.open(d.plus_file("collab.json"), File.WRITE) == OK:
		f.store_string(to_json({"v": s.v}))
		f.close()
	s.song_ok = true
	_try_open()

func _got_snap_part(p: Dictionary):
	if s.snap == null or s.snap.id != String(p.get("snap", "")):
		s.snap = {"id": String(p.get("snap", "")), "parts": [], "got": 0}
		s.snap.parts.resize(int(p.get("parts", 1)))
	var q := int(p.get("part", 0))
	if q >= 0 and q < s.snap.parts.size() and s.snap.parts[q] == null:
		s.snap.parts[q] = p
		s.snap.got += 1
	if s.snap.got < s.snap.parts.size():
		return
	var ps: Array = s.snap.parts
	s.snap = null
	if s.phase == "mapping" and s.map != null:
		_apply_snapshot(ps)
	else:
		s.snap_done = ps
		_try_open()

# the song and the notes are both here: open it in the editor
func _try_open():
	if s == null or s.phase != "loading" or not s.song_ok or s.snap_done == null or page == null:
		return
	var pr = _cache_project()
	if pr == null:
		leave()
		return
	page._open(pr)
	var ed = _ed()
	if ed == null or ed.map == null:
		leave()
		return
	s.map = ed.map
	s.synced = {}
	_index_all()
	s.extra = ""
	s.version = -1
	var ps: Array = s.snap_done
	s.snap_done = null
	s.phase = "mapping"
	_apply_snapshot(ps)
	s.seed = null
	_toast("Shared map: " + String(s.title))
	_refresh_ui()

# the editor project that opens it (user://editor_collab/collab_<id>): the song
# and this side's own settings for it; the notes and the rest are the server's
func _cache_project():
	var pid := "collab_" + String(s.id)
	var pr = EditorProject.load_project(pid)
	var m
	if s.seed is Dictionary:
		m = s.seed.map # (sharing it: your map's notes go up to the server as yours)
	else:
		m = pr.build_map() if pr != null else SSQEMap.new()
		m.notes.items = []
		m.notes.set_selected([])
		m.timing_points = []
		m.bookmarks = []
		m.vfx_objects.items = []
		m.vfx_objects.set_selected([])
		m.special_objects.items = []
		m.special_objects.set_selected([])
		m.selected_point = null
	if pr == null:
		pr = EditorProject.new()
		pr.pid = pid
		pr.map_id = "chromia_editor_" + pid
	pr.title = String(s.title)
	pr.audio_file = "audio." + String(s.ext)
	if SSQEMap.ss(m.props.songName) == "":
		m.props.songName = String(s.title)
	if SSQEMap.ss(m.sound_id) == "" or m.sound_id == "-1":
		m.sound_id = F.fix_id(String(s.title))
	pr.store_map(m)
	if not pr.save():
		_message("Couldn't open the shared map here.")
		return null
	return pr

func leave(quiet := false):
	if s == null:
		return
	if not quiet:
		_send_server({"type": "cmap_close"})
	if s.map:
		for n in s.map.notes.items:
			n.by_color = null
	s = null
	_shown.clear()
	_refresh_ui()
	# (the overlay only redraws while a shared map is open: cleared now, or the
	# others' last lines and names stayed on the screen)
	overlay.update()
	ask_list(true)

func close_map():
	if page and page.project != null:
		page.close_project() # (and the next tick closes it on the server)
	else:
		leave()


# ================================================================== who else has it open

func _color_of(number: int) -> Color:
	var i: int = s.order.find(number) if s else -1
	return COLORS[i % COLORS.size()] if i >= 0 else COLORS[(int(abs(number)) + 1) % COLORS.size()]

func _peer(number: int, name: String) -> Dictionary:
	if not s.peers.has(number):
		s.peers[number] = {"number": number, "name": name, "other": null, "heard": OS.get_ticks_msec(), "sel": []}
		_refresh_ui()
	var p: Dictionary = s.peers[number]
	if name != "":
		p.name = name
	p.heard = OS.get_ticks_msec()
	return p

func _on_room(msg: Dictionary):
	var order := []
	var names := {}
	for m in msg.get("members", []):
		if m is Dictionary:
			order.append(int(m.get("number", -1)))
			names[int(m.get("number", -1))] = Globals.s(m.get("name", ""))
	var before: Array = s.peers.keys()
	s.order = order
	for n in order:
		if n != me():
			if s.phase == "mapping" and not (n in before):
				_toast("%s opened the map" % names[n])
			_peer(n, names[n])
	for n in s.peers.keys():
		if not (n in order):
			_drop_peer(n)
	_recolor()
	_refresh_ui()

func _recolor():
	if s == null or s.map == null:
		return
	for n in s.map.notes.items:
		if n.has_meta("by"):
			var by := int(n.get_meta("by"))
			n.by_color = _color_of(by) if by != me() else null

func _drop_peer(number: int):
	if s and s.peers.has(number):
		s.peers.erase(number)
		_shown.erase(number)
		_refresh_ui()

# ================================================================== receiving

func _receive(p: Dictionary):
	if s == null or s.map == null or s.phase != "mapping":
		return
	var from := int(p.get("f", -1))
	if from == me() or from <= 0:
		return
	var peer := _peer(from, String(p.get("nm", "")))
	match String(p.get("k", "")):
		"d":
			_apply_diff(p.get("a", []), p.get("r", []), peer)
		"x":
			_apply_extra(String(p.get("x", "")))
		"p":
			peer.other = p
			peer.other["at"] = OS.get_ticks_msec()

# the server's fingerprint of the notes: this side's not matching twice
# running (with nothing of its own on the way), the whole map again
func _on_sum(h: int):
	if s.phase != "mapping" or s.map == null or s.get("away", false):
		return
	if not s.dirty.empty() or OS.get_ticks_msec() - int(s.last_local) < 1500:
		return
	if h != _notes_hash():
		s.misses += 1
		if s.misses >= 2:
			_send_server({"type": "cmap_resync"})
			s.misses = 0
	else:
		s.misses = 0

# ================================================================== sending this side's changes

func _process(delta):
	if up != null:
		_send_up()
	# (connected after the editor was made: the list now)
	if not projects_known and lm != null and bool(lm.get("collab_maps_supported")):
		ask_list()
	if s == null:
		if popup.visible and _popup_added != null and OS.get_ticks_msec() - int(_popup_added.at) > 30000:
			_answer_added(false)
		return
	_acc += delta
	if _acc < TICK:
		return
	_acc = 0.0
	_tick()
	if s != null:
		_refresh_ui()
	overlay.update()

func _tick():
	var ed = _ed()
	var now := OS.get_ticks_msec()
	# playtesting: the others' changes still come in (to s.map); back in the
	# editor, once the map has opened again, carry on with it
	if s.get("away", false):
		if page != null and page.project != null and ed and ed.map:
			_come_back(ed)
		elif page != null and int(s.back_at) > 0 and now - int(s.back_at) > 15000:
			leave()
			_toast("The shared map closed: it didn't open again after the playtest", "warn")
		return
	if page == null:
		return
	# the song coming down: what's stopped coming, asked for again
	if s.phase == "loading":
		if s.song != null and now - int(s.song.at) > 4000:
			var g: Dictionary = s.song
			g.at = now
			for i in range(g.parts.size()):
				if g.parts[i] == null:
					_send_server({"type": "cmap_song", "id": s.id, "from": i, "count": 8})
					break
		return
	# back to the start screen, or another map opened: done with it
	if s.map and (page.project == null or ed == null or ed.map != s.map):
		leave()
		return
	if s.map == null or s.phase != "mapping":
		return
	var map = s.map
	# the notes: what's been added and removed since the server last had them
	_check_local()
	if not s.dirty.empty() and now - int(s.get("last_d", 0)) >= 50:
		s.last_d = now
		var a := []
		var r := []
		for k in s.dirty.keys():
			var c := int(s.cur.get(k, 0))
			var y := int(s.synced.get(k, 0))
			for _q in range(y, c):
				a.append(k)
			for _q in range(c, y):
				r.append(k)
			if c > 0:
				s.synced[k] = c
			else:
				s.synced.erase(k)
			s.dirty.erase(k)
			if a.size() + r.size() >= MAX_DIFF:
				break # (the rest next tick)
		if not a.empty() or not r.empty():
			send({"k": "d", "a": a, "r": r})
			s.last_local = now
			var mine := {}
			for k in a:
				mine[k] = true
			for k in mine:
				for n in s.by_key.get(k, []):
					if not n.has_meta("by"):
						n.set_meta("by", me())
	# timing points, bookmarks and extra objects (looked at after an edit here)
	if map.version != s.version or now - int(s.last_full) > 2000:
		s.version = map.version
		s.last_full = now
		var x := extra_of(map)
		if x != s.extra:
			s.extra = x
			send({"k": "x", "x": x})
			s.last_local = now
	# where this side is: the song position, playing, the mouse over the grid
	if s.peers.empty():
		return
	var p := {"k": "p", "t": int(map.current_time), "pl": 1 if ed.playing else 0}
	var g2: Rect2 = ed.grid.get_global_rect() if ed.grid else Rect2()
	var mp: Vector2 = ed.get_global_mouse_position()
	if g2.size.x > 0:
		var gx: float = (mp.x - g2.position.x) / g2.size.x
		var gy: float = (mp.y - g2.position.y) / g2.size.y
		if gx > -0.25 and gx < 1.25 and gy > -0.25 and gy < 1.25:
			p["gx"] = stepify(gx, 0.001)
			p["gy"] = stepify(gy, 0.001)
	p["b"] = 1 if Input.is_mouse_button_pressed(BUTTON_LEFT) else 0
	var sig := "%s,%s,%s,%s,%s" % [p.t, p.pl, p.get("gx", ""), p.get("gy", ""), p.b]
	if (sig != s.last_p and now - int(s.last_send) >= 33) or now - int(s.last_send) > 2000:
		send(p)
		s.last_p = sig
		s.last_send = now

# ------------------------------------------------------------------ applying the others' changes

func _attach():
	s.synced = count_keys(s.map.notes.items)
	_index_all()
	s.version = s.map.version
	s.extra = extra_of(s.map)

# ------------------------------------------------------------------ keeping track of the notes
# What the notes are, kept up to date as they change, instead of being worked
# out again from every note many times a second (on a big map that was most
# of the lag). s.known: note -> its key; s.cur: key -> how many; s.by_key:
# key -> the notes; s.hsum: their keys' hashes added up (the fingerprint);
# s.dirty: the keys whose count changed since the last change went out.
const SCAN := 100 # notes looked at again each tick, in case one changed some other way

func _index_all():
	var known := {}
	var cur := {}
	var by_key := {}
	var hs := 0
	for n in s.map.notes.items:
		var k := key_of(n)
		known[n] = k
		cur[k] = int(cur.get(k, 0)) + 1
		if by_key.has(k):
			by_key[k].append(n)
		else:
			by_key[k] = [n]
		hs = (hs + int(n._ck_h)) & 0x7fffffff
	s.known = known
	s.cur = cur
	s.by_key = by_key
	s.hsum = hs
	s.items_hash = s.map.notes.items.hash()
	s.scan_i = 0
	var dirty := {}
	for k in cur:
		dirty[k] = true
	for k in s.synced:
		dirty[k] = true
	s.dirty = dirty

func _track_add(n):
	var k := key_of(n)
	s.known[n] = k
	s.cur[k] = int(s.cur.get(k, 0)) + 1
	if s.by_key.has(k):
		s.by_key[k].append(n)
	else:
		s.by_key[k] = [n]
	s.hsum = (int(s.hsum) + int(n._ck_h)) & 0x7fffffff
	s.dirty[k] = true

func _track_remove(n):
	var k: String = s.known[n]
	s.known.erase(n)
	var c := int(s.cur.get(k, 0)) - 1
	if c > 0:
		s.cur[k] = c
	else:
		s.cur.erase(k)
	if s.by_key.has(k):
		var l: Array = s.by_key[k]
		l.erase(n)
		if l.empty():
			s.by_key.erase(k)
	s.hsum = (int(s.hsum) - int(k.hash())) & 0x7fffffff
	s.dirty[k] = true

# a note that may have been moved where it is (dragging moves them in place)
func _retrack(n):
	if s.known.has(n) and key_of(n) != s.known[n]:
		_track_remove(n)
		_track_add(n)

# this side's notes: what was added, removed or moved since the last look
func _check_local():
	var notes = s.map.notes
	var items: Array = notes.items
	var now := OS.get_ticks_msec()
	var h := items.hash() # (native: cheap; the same while nothing's added, removed or reordered)
	if h != int(s.items_hash):
		s.items_hash = h
		# quick: an edit's new notes are selected, and the ones it took away were
		# selected before it (placing, deleting, moving, pasting, undo)
		for n in notes.selected:
			if not s.known.has(n):
				_track_add(n)
		for n in s.get("prev_sel", []):
			if s.known.has(n) and items.find(n) == -1:
				_track_remove(n)
		if items.size() != s.known.size():
			_full_check(items)
		else:
			s.unverified = true # (looked at properly soon, in case it was something else)
	if s.get("unverified", false) and now - int(s.get("last_verify", 0)) > 1500:
		_full_check(items)
	for n in notes.selected:
		_retrack(n)
	s.prev_sel = notes.selected.duplicate()
	var cnt := items.size()
	for _i in range(min(SCAN, cnt)):
		if int(s.scan_i) >= cnt:
			s.scan_i = 0
		_retrack(items[int(s.scan_i)])
		s.scan_i = int(s.scan_i) + 1

# every note: which are new here and which have gone
func _full_check(items: Array):
	s.unverified = false
	s.last_verify = OS.get_ticks_msec()
	var added := false
	for n in items:
		if not s.known.has(n):
			_track_add(n)
			added = true
	if items.size() != s.known.size():
		var here := {}
		for n in items:
			here[n] = true
		for n in s.known.keys():
			if not here.has(n):
				_track_remove(n)

func _notes_hash() -> int:
	return (s.known.size() + int(s.hsum)) & 0x7fffffff

# of `free`, the note closest to n (taken out of free), or null
static func _closest(free: Array, n):
	var bi := -1
	var bd := INF
	for i in range(free.size()):
		var m = free[i]
		var d: float = abs(m.ms - n.ms) / 100.0 + Vector2(m.x - n.x, m.y - n.y).length()
		if d < bd:
			bd = d
			bi = i
	if bi < 0:
		return null
	var o = free[bi]
	free.remove(bi)
	return o

func _after_remote_change():
	var ed = _ed()
	if ed:
		ed.on_map_changed()
	s.version = s.map.version

func _apply_snapshot(parts: Array):
	var map = s.map
	var first: Dictionary = parts[0]
	var sel := {}
	for n in map.notes.selected:
		sel[key_of(n)] = true
	# what was done here and not sent yet: kept, on top of it
	var cur := count_keys(map.notes.items)
	var mine_add := []
	var mine_del := []
	for k in cur:
		for _q in range(int(s.synced.get(k, 0)), int(cur[k])):
			mine_add.append(k)
	for k in s.synced:
		for _q in range(int(cur.get(k, 0)), int(s.synced[k])):
			mine_del.append(k)
	# the notes already here that are in it stay the same notes (undo, selection)
	var pool := {}
	for n in map.notes.items:
		var k := key_of(n)
		if not pool.has(k):
			pool[k] = []
		pool[k].append(n)
	var authors: Array = first.get("authors", [])
	var items := []
	for part in parts:
		var keys: Array = String(part.get("notes", "")).split(",", false)
		var bi := String(part.get("bi", ""))
		for i in range(keys.size()):
			var k: String = keys[i]
			var n = pool[k].pop_front() if pool.has(k) and not pool[k].empty() else note_of(k)
			if n == null:
				continue
			var c: String = bi.substr(i, 1) if i < bi.length() else "."
			if c != "." and c != "":
				var ai := ord(c) - 48
				if ai >= 0 and ai < authors.size():
					var by := int(authors[ai])
					n.set_meta("by", by)
					n.by_color = _color_of(by) if by != me() else null
			items.append(n)
	var agreed := count_keys(items)
	for k in mine_del:
		for j in range(items.size()):
			if key_of(items[j]) == k:
				items.remove(j)
				break
	for k in mine_add:
		var n2 = pool[k].pop_front() if pool.has(k) and not pool[k].empty() else note_of(k)
		if n2:
			items.append(n2)
	map.notes.items = items
	map.notes.sort()
	var keep := []
	for n in map.notes.items:
		if sel.has(key_of(n)):
			keep.append(n)
	map.notes.set_selected(keep)
	_apply_extra(String(first.get("extra", "")))
	s.synced = agreed
	_index_all() # (and what was done here goes out next tick, on top of it)
	s.got_snap = true
	_after_remote_change()
	# (this side's own changes go out next tick, on top of it)
	s.version = -1

func _apply_diff(adds: Array, removes: Array, peer: Dictionary):
	var map = s.map
	var items: Array = map.notes.items
	for n in map.notes.selected:
		_retrack(n) # (where this side's own notes are now, before taking theirs)
	var gone := {}
	for k in removes:
		if s.by_key.has(k):
			for n in s.by_key[k]:
				if not gone.has(n):
					gone[n] = true
					break
	var col := _color_of(int(peer.number))
	var added := []
	for k in adds:
		var n = note_of(String(k))
		if n:
			n.set_meta("by", int(peer.number))
			n.by_color = col
			added.append(n)
	var was_sel: Array = map.notes.selected
	var lost := []
	if not gone.empty():
		if gone.size() > 32:
			var keep := []
			for n in items:
				if not gone.has(n):
					keep.append(n)
			map.notes.items = keep
		else:
			for n in gone:
				items.erase(n) # (native: quicker than going through every note here)
		for n in was_sel:
			if gone.has(n):
				lost.append(n)
		for n in gone:
			_track_remove(n)
	map.notes.insert_sorted(added) # (where they go, in order: no sorting the whole map)
	for n in added:
		_track_add(n)
	# notes someone else moved that were selected here: still selected, where they went
	var sel := []
	for n in was_sel:
		if not gone.has(n):
			sel.append(n)
	if not lost.empty() and added.size() >= lost.size():
		var free := added.duplicate()
		for n in lost:
			var to = _closest(free, n)
			if to != null:
				sel.append(to)
	map.notes.set_selected(sel)
	# (stored bezier nodes are this side's own: the notes as you stored them,
	# whatever the others do to the map: SSQEMap.ObjList.bezier_nodes)
	# what all agree on now, so these don't go straight back
	for k in removes:
		var c := int(s.synced.get(k, 0))
		if c > 1:
			s.synced[k] = c - 1
		else:
			s.synced.erase(k)
	for k in adds:
		s.synced[k] = int(s.synced.get(k, 0)) + 1
	s.items_hash = map.notes.items.hash()
	_after_remote_change()

func _apply_extra(x: String):
	if x == "" or x == s.extra:
		return
	var p := JSON.parse(x)
	if p.error != OK or not (p.result is Dictionary):
		return
	var j: Dictionary = p.result
	var map = s.map
	var point = [map.selected_point.bpm, map.selected_point.ms] if map.selected_point else null
	var tps := []
	for t in j.get("t", []):
		if t is Array and t.size() >= 2:
			tps.append(SSQEMap.timing_point(float(t[0]), int(float(t[1]))))
	map.timing_points = tps
	var bms := []
	for b in j.get("b", []):
		if b is Array and b.size() >= 3:
			bms.append(SSQEMap.bookmark(Globals.s(b[0]), int(float(b[1])), int(float(b[2]))))
	map.bookmarks = bms
	for pair in [["v", map.vfx_objects], ["s", map.special_objects]]:
		var list = pair[1]
		var was_sel := {}
		for o in list.selected:
			was_sel["%d|%s" % [o.id, o.to_text()]] = true
		list.items = []
		for str_o in j.get(pair[0], []):
			var objs: Array = F.read_objects(SSQEMap.ss(str_o))
			var o = SSQEMap.parse_object(-1, objs[0]) if not objs.empty() else null
			if o:
				list.add(o)
		list.sort()
		var keep := []
		for o in list.items:
			if was_sel.has("%d|%s" % [o.id, o.to_text()]):
				keep.append(o)
		list.set_selected(keep)
	# (taken as it is: reading it the usual way moves every note by the change,
	# and the notes have come already moved)
	map.props.exportOffset = int(j.get("o", 0))
	map.sort_timings()
	map.sort_bookmarks()
	map.selected_point = null
	if point:
		for t in map.timing_points:
			if t.bpm == point[0] and t.ms == point[1]:
				map.selected_point = t
	s.extra = extra_of(map)
	_after_remote_change()

func peer_time(p: Dictionary) -> float:
	var o = p.other
	if o == null:
		return -1.0
	var t := float(o.get("t", 0))
	if int(o.get("pl", 0)) == 1:
		var ed = _ed()
		t += (OS.get_ticks_msec() - int(o.at)) * (ed.tempo() if ed and ed.has_method("tempo") else 1.0)
	return t

# ================================================================== the UI

func _font(path: String, size: int) -> DynamicFont:
	var f := DynamicFont.new()
	f.font_data = load(path)
	f.size = size
	f.use_filter = true
	f.add_fallback(load("res://assets/font/Noto_Sans_JP/NotoSansJP-Medium.otf"))
	return f

func _flat(bg: Color, border := Color(0, 0, 0, 0), bw := 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb

func _btn(text: String, method: String, args := []) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_font_override("font", f_bold)
	b.add_stylebox_override("normal", _flat(Color(0.1, 0.095, 0.125, 1), Color(1, 1, 1, 0.12), 1))
	b.add_stylebox_override("hover", _flat(Color(0.16, 0.15, 0.2, 1), Color(1, 1, 1, 0.2), 1))
	b.add_stylebox_override("pressed", _flat(Color(0.2, 0.17, 0.25, 1), ACCENT, 1))
	b.add_stylebox_override("disabled", _flat(Color(0.07, 0.065, 0.09, 1)))
	b.add_color_override("font_color", TEXT)
	b.add_color_override("font_color_disabled", DIM)
	b.connect("pressed", self, method, args)
	return b

func _label(text: String, f: Font, col := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_font_override("font", f)
	l.add_color_override("font_color", col)
	return l


func _build_ui():
	f_reg = _font("res://assets/font/Lato/Lato-Regular.ttf", 15)
	f_bold = _font("res://assets/font/Lato/Lato-Bold.ttf", 15)
	f_title = _font("res://assets/font/Lato/Lato-Black.ttf", 22)
	layer = CanvasLayer.new()
	layer.layer = 90
	add_child(layer)
	overlay = Control.new()
	overlay.anchor_right = 1
	overlay.anchor_bottom = 1
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.connect("draw", self, "_draw_overlay")
	layer.add_child(overlay)

	# while a shared map is opening (its song, its notes)
	waiting = ColorRect.new()
	waiting.color = Color(0.03, 0.025, 0.05, 0.85)
	waiting.anchor_right = 1
	waiting.anchor_bottom = 1
	waiting.visible = false
	layer.add_child(waiting)
	var wc := CenterContainer.new()
	wc.anchor_right = 1
	wc.anchor_bottom = 1
	waiting.add_child(wc)
	var wv := VBoxContainer.new()
	wv.add_constant_override("separation", 14)
	wc.add_child(wv)
	waiting_label = _label("", f_title)
	waiting_label.align = Label.ALIGN_CENTER
	wv.add_child(waiting_label)
	wv.add_child(_btn("Cancel", "leave"))

	# the bar in the editor: who's here, PEOPLE and CLOSE
	bar = PanelContainer.new()
	bar.add_stylebox_override("panel", _flat(Color(0, 0, 0, 0.75), Color(1, 0.63, 0, 0.6), 2))
	bar.anchor_left = 0.5
	bar.anchor_right = 0.5
	bar.anchor_top = 1
	bar.anchor_bottom = 1
	bar.visible = false
	layer.add_child(bar)
	var bh := HBoxContainer.new()
	bh.add_constant_override("separation", 10)
	bar.add_child(bh)
	bar_label = _label("", f_bold)
	bar_label.rect_min_size = Vector2(360, 0)
	bar_label.clip_text = true
	bar_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bh.add_child(bar_label)
	bh.add_child(_btn("PEOPLE", "_people_of_open"))
	bh.add_child(_btn("CLOSE", "close_map"))

	# added to one
	popup = PanelContainer.new()
	popup.add_stylebox_override("panel", _flat(Color(0.08, 0.075, 0.11, 0.97), ACCENT, 1))
	# (top center: the notifications stack up in the top right corner)
	popup.anchor_left = 0.5
	popup.anchor_right = 0.5
	popup.margin_left = -210
	popup.margin_right = 210
	popup.margin_top = 16
	popup.visible = false
	layer.add_child(popup)
	var pv := VBoxContainer.new()
	pv.add_constant_override("separation", 10)
	popup.add_child(pv)
	pv.add_child(_label("Map together", f_title, ACCENT))
	popup_label = _label("", f_reg)
	popup_label.autowrap = true
	popup_label.rect_min_size = Vector2(380, 0)
	pv.add_child(popup_label)
	var ph := HBoxContainer.new()
	ph.alignment = BoxContainer.ALIGN_END
	ph.add_constant_override("separation", 8)
	pv.add_child(ph)
	ph.add_child(_btn("Later", "_answer_added", [false]))
	ph.add_child(_btn("Open it", "_answer_added", [true]))

	# COLLABORATE: your shared maps, sharing one of yours, and who's in one
	list_panel = PanelContainer.new()
	list_panel.add_stylebox_override("panel", _flat(Color(0.07, 0.065, 0.1, 0.98), Color(1, 1, 1, 0.15), 1))
	list_panel.anchor_left = 0.5
	list_panel.anchor_right = 0.5
	list_panel.anchor_top = 0.5
	list_panel.anchor_bottom = 0.5
	list_panel.margin_left = -330
	list_panel.margin_right = 330
	list_panel.margin_top = -300
	list_panel.margin_bottom = 300
	list_panel.visible = false
	layer.add_child(list_panel)
	var lv := VBoxContainer.new()
	lv.add_constant_override("separation", 10)
	list_panel.add_child(lv)
	var lh := HBoxContainer.new()
	lh.add_constant_override("separation", 8)
	lv.add_child(lh)
	list_title = _label("Map together", f_title)
	list_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_title.clip_text = true
	lh.add_child(list_title)
	back_btn = _btn("Back", "open_hub")
	lh.add_child(back_btn)
	lh.add_child(_btn("Close", "close_list"))
	list_sub = _label("", f_reg, DIM)
	list_sub.autowrap = true
	list_sub.rect_min_size = Vector2(600, 0)
	lv.add_child(list_sub)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.scroll_horizontal_enabled = false
	lv.add_child(sc)
	list_box = VBoxContainer.new()
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_box.add_constant_override("separation", 6)
	sc.add_child(list_box)
	add_row = HBoxContainer.new()
	add_row.add_constant_override("separation", 8)
	lv.add_child(add_row)
	var al := _label("Player number  #", f_bold)
	al.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_row.add_child(al)
	add_edit = LineEdit.new()
	add_edit.add_font_override("font", f_reg)
	add_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_edit.placeholder_text = "e.g. 1234"
	add_edit.connect("text_entered", self, "_on_add_typed")
	add_row.add_child(add_edit)
	add_row.add_child(_btn("ADD", "_on_add_typed"))
	if lm and lm.has_signal("online_players_received"):
		lm.connect("online_players_received", self, "_on_online")

# COLLABORATE
func open_list():
	open_hub()

func open_hub():
	panel_mode = "hub"
	panel_id = ""
	_armed = ""
	if not can_collab():
		return
	ask_list(true)
	list_panel.visible = true
	_fill_list()

func open_people(id: String):
	if not can_collab():
		return
	panel_mode = "people"
	panel_id = id
	_armed = ""
	if lm.has_method("subscribe_online"):
		lm.subscribe_online()
	ask_list(true)
	list_panel.visible = true
	_fill_list()

func _people_of_open():
	if s != null:
		open_people(String(s.id))

func close_list():
	list_panel.visible = false

func _on_online(_list, _you):
	if list_panel.visible and panel_mode == "people":
		_fill_list()

func _row(title: String, sub: String, col := TEXT) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_constant_override("separation", 8)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_constant_override("separation", 0)
	row.add_child(v)
	var t := _label(title, f_bold, col)
	t.clip_text = true
	v.add_child(t)
	if sub != "":
		var l := _label(sub, f_reg, DIM)
		l.clip_text = true
		l.hint_tooltip = sub
		v.add_child(l)
	return row

func _section(text: String):
	var l := _label(text, f_bold, ACCENT)
	list_box.add_child(l)

func _hint(text: String):
	var l := _label(text, f_reg, DIM)
	l.autowrap = true
	list_box.add_child(l)

# one line about a shared map: who made it, how many, editing now
func describe(p: Dictionary) -> String:
	var people: int = (p.get("members", []) as Array).size()
	var t := "by %s · %d %s · %d notes" % [Globals.s(p.get("owner_name", "")), people, "person" if people == 1 else "people", int(p.get("notes", 0))]
	var live := _ints(p.get("live", []))
	if not live.empty():
		var names := []
		for m in p.get("members", []):
			if m is Dictionary and int(m.get("number", -1)) in live:
				names.append(Globals.s(m.get("name", "")))
		t += " · editing now: " + PoolStringArray(names).join(", ")
	return t

static func _ints(a) -> Array:
	var out := []
	for x in (a if a is Array else []):
		out.append(int(x))
	return out

func _fill_list():
	if list_box == null or not list_panel.visible:
		return
	for c in list_box.get_children():
		c.queue_free()
	back_btn.visible = panel_mode == "people"
	add_row.visible = panel_mode == "people"
	if panel_mode == "people":
		_fill_people()
		return
	list_title.text = "Map together"
	list_sub.text = "Shared maps are kept on the server: everyone edits the same one, live. People you add have it in their list for good, until they leave it."
	_section("SHARED MAPS")
	if not projects_known:
		_hint("Getting your shared maps...")
	elif projects.empty():
		_hint("None yet. SHARE one of your maps below, then add people to it.")
	for p in projects:
		if not (p is Dictionary):
			continue
		var id := String(p.get("id", ""))
		var row := _row(Globals.s(p.get("title", "")), describe(p))
		var ob := _btn("OPEN", "open_shared", [id])
		ob.disabled = s != null and String(s.id) == id
		row.add_child(ob)
		row.add_child(_btn("PEOPLE", "open_people", [id]))
		if bool(p.get("mine", false)):
			row.add_child(_btn("SURE?" if _armed == "del:" + id else "DELETE", "delete_project", [id]))
		else:
			row.add_child(_btn("SURE?" if _armed == "leave:" + id else "LEAVE", "leave_project", [id]))
		list_box.add_child(row)
	_section("SHARE ONE OF YOUR MAPS")
	if up != null:
		var pct: int = int(100.0 * float(up.i) / max(1.0, float(up.n))) if String(up.id) != "" else 0
		_hint("Sending the song of \"%s\"... %d%%" % [String(up.title), pct])
	var mine: Array = EditorProject.list_projects()
	if mine.empty():
		_hint("You have no maps in the editor yet.")
	for p in mine:
		var row2 := _row(Globals.s(p.get("title", "")), "%d notes" % int(p.get("notes", 0)))
		var b := _btn("SHARE", "share_project", [String(p.get("pid", ""))])
		b.disabled = up != null
		row2.add_child(b)
		list_box.add_child(row2)

func _fill_people():
	var p = project_of(panel_id)
	if not (p is Dictionary):
		list_title.text = "People"
		_hint("Getting the map...")
		return
	var owner := int(p.get("owner", -1))
	var mine := bool(p.get("mine", false))
	list_title.text = "People in \"%s\"" % Globals.s(p.get("title", ""))
	list_sub.text = "Anyone in it can add people. Someone added has it in their list for good, until they leave it%s." % (" or you take them out" if mine else "")
	var live := _ints(p.get("live", []))
	var in_it := {}
	_section("IN IT")
	for m in p.get("members", []):
		if not (m is Dictionary):
			continue
		var n := int(m.get("number", -1))
		in_it[n] = true
		var tags := []
		if n == owner:
			tags.append("made it")
		if n == me():
			tags.append("you")
		if n in live:
			tags.append("editing now")
		var row := _row("%s  #%d" % [Globals.s(m.get("name", "")), n], PoolStringArray(tags).join(" · "))
		if mine and n != owner:
			var key := "rm:%s:%d" % [panel_id, n]
			row.add_child(_btn("SURE?" if _armed == key else "REMOVE", "remove_person", [panel_id, n]))
		list_box.add_child(row)
	_section("ADD SOMEONE WHO'S ONLINE")
	var shown := 0
	for o in (lm.online_players if lm else []):
		if not (o is Dictionary):
			continue
		var n := int(o.get("number", -1))
		if n <= 0 or in_it.has(n):
			continue
		var row := _row("%s  #%d" % [Globals.s(o.get("name", "Player #%d" % n)), n], "")
		row.add_child(_btn("ADD", "add_person", [n]))
		list_box.add_child(row)
		shown += 1
	if shown == 0:
		_hint("Nobody else is online right now. You can still add anyone by their player number below.")

func _refresh_ui():
	var on: bool = s != null
	var ed = _ed()
	var editor_shown: bool = page != null and page.is_visible_in_tree() and ed != null and ed.visible
	bar.visible = on and editor_shown and s.phase == "mapping"
	waiting.visible = on and s.phase == "loading" and page != null and page.is_visible_in_tree()
	if not on:
		return
	var names := []
	for n in s.peers:
		names.append(s.peers[n].name)
	bar_label.text = "SHARED: %s · %s" % [String(s.title).to_upper(), ("WITH " + PoolStringArray(names).join(", ").to_upper()) if not names.empty() else "NOBODY ELSE HERE NOW"]
	if ed != null and ed.map != null and s.phase == "mapping":
		Rhythia.update_rpc_mapping(ed.map_title(), names) # (Discord: who you map with)
	if s.phase == "loading":
		var g = s.song
		if g is Dictionary:
			waiting_label.text = "Opening \"%s\"\n\nGetting the song... %d%%" % [s.title, int(100.0 * float(g.got) / max(1.0, float(g.parts.size())))]
		else:
			waiting_label.text = "Opening \"%s\"..." % s.title
	if bar.margin_left != -330: # (once: setting them again every tick laid the bar out again)
		bar.margin_left = -330
		bar.margin_right = 330
		bar.margin_top = -118
		bar.margin_bottom = -70

# the others: a line on the track and the timeline where they are, and their mouse over the grid
func _draw_overlay():
	if s == null or s.map == null or s.phase != "mapping":
		return
	var ed = _ed()
	if ed == null or not ed.is_visible_in_tree() or ed.map != s.map:
		return
	var now := OS.get_ticks_msec()
	var tr: Rect2 = ed.track.get_global_rect()
	var th: float = tr.size.y / 2.0
	var cursor_x: float = tr.position.x + tr.size.x * float(ed.s.cursorPos) / 100.0
	var ms_to_px: float = ed.ms_to_px()
	var cur: float = ed.current_time()
	var total: float = max(ed.total_time(), 1.0)
	var g: Rect2 = ed.grid.get_global_rect() if ed.grid else Rect2()
	var px_to_ms: float = ed.px_to_ms()
	var view_from: float = cur - (cursor_x - tr.position.x) * px_to_ms
	var view_to: float = cur + (tr.end.x - cursor_x) * px_to_ms
	var row := 0
	for n in s.peers:
		var p: Dictionary = s.peers[n]
		if p.other == null:
			continue
		var col := _color_of(n)
		var t := peer_time(p)
		var label := "%s  %s" % [p.name, _time_text(t)]
		# on the track: a line where they are, or (in another part of the song)
		# an arrow at the edge pointing their way, with where they are
		var x: float = cursor_x + (t - cur) * ms_to_px
		var ay: float = tr.position.y + 14 + row * 18
		if x >= tr.position.x and x <= tr.end.x:
			overlay.draw_line(Vector2(x, tr.position.y), Vector2(x, tr.position.y + th), col, 2.0)
			overlay.draw_string(f_bold, Vector2(x + 4, tr.position.y + th - 6), p.name, col)
		elif x < tr.position.x:
			var ax: float = tr.position.x + 4
			overlay.draw_colored_polygon(PoolVector2Array([Vector2(ax, ay), Vector2(ax + 9, ay - 6), Vector2(ax + 9, ay + 6)]), col)
			overlay.draw_string(f_bold, Vector2(ax + 13, ay + 5), label, col)
		else:
			var ax2: float = tr.end.x - 4
			var w: float = f_bold.get_string_size(label).x
			overlay.draw_colored_polygon(PoolVector2Array([Vector2(ax2, ay), Vector2(ax2 - 9, ay - 6), Vector2(ax2 - 9, ay + 6)]), col)
			overlay.draw_string(f_bold, Vector2(ax2 - 13 - w, ay + 5), label, col)
		# on the timeline: a marker on the song's bar, with their name
		if ed.timeline and ed.timeline.has_method("line_rect"):
			var lr: Rect2 = ed.timeline.line_rect()
			var lp: Vector2 = ed.timeline.get_global_transform().xform(lr.position)
			var tx: float = lp.x + lr.size.x * clamp(t / total, 0.0, 1.0)
			var ty: float = lp.y + lr.size.y / 2.0
			overlay.draw_line(Vector2(tx, ty - 9), Vector2(tx, ty + 9), col, 3.0)
			overlay.draw_colored_polygon(PoolVector2Array([Vector2(tx, ty - 9), Vector2(tx - 6, ty - 17), Vector2(tx + 6, ty - 17)]), col)
			overlay.draw_string(f_bold, Vector2(tx - f_bold.get_string_size(p.name).x / 2.0, ty - 21 - row * 16), p.name, col)
		row += 1
		# their mouse, while they're in the part of the song on this screen
		var o: Dictionary = p.other
		if o.has("gx") and g.size.x > 0 and now - int(o.at) < 10000 and t >= view_from and t <= view_to:
			var target := g.position + Vector2(float(o.gx) * g.size.x, float(o.gy) * g.size.y)
			var at: Vector2 = _shown[n].linear_interpolate(target, 0.5) if _shown.has(n) else target
			_shown[n] = at
			_draw_cursor(at, col, p.name, int(o.get("b", 0)) != 0)
		else:
			_shown.erase(n)

static func _time_text(ms: float) -> String:
	var sec := int(max(ms, 0.0) / 1000.0)
	return "%d:%02d" % [sec / 60, sec % 60]

func _draw_cursor(at: Vector2, col: Color, name: String, down: bool):
	var k := 1.0
	var c := 22.0 * k
	if down:
		overlay.draw_circle(at, 14 * k, Color(col.r, col.g, col.b, 0.4))
	var pts := PoolVector2Array([at, at + Vector2(0, c), at + Vector2(c * 0.28, c * 0.75), at + Vector2(c * 0.48, c * 1.15),
		at + Vector2(c * 0.62, c * 1.08), at + Vector2(c * 0.43, c * 0.7), at + Vector2(c * 0.75, c * 0.7)])
	overlay.draw_colored_polygon(pts, col)
	var outline := pts
	outline.append(at)
	overlay.draw_polyline(outline, Color(0, 0, 0), 1.5, true)
	overlay.draw_string(f_bold, at + Vector2(c * 0.8, c * 1.2), name, col)
