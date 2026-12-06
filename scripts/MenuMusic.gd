extends Node

# The menu songs, from the Chromia server instead of inside every download
# (they were 15 MB of it): savia_web website/menu-music/ has the songs and
# list.json (file, size, sha256). The first time, they're downloaded one at a
# time into user://caches/menu_music/; after that they play from there, also
# offline. Savia.next_menu_track() plays whichever are here.
#
# A song of one month: an entry of the list can say "season": "december". In
# that month (by this device's clock) the menu plays the month's songs instead
# of the others; the rest of the year they aren't played, or downloaded.
#
# One of it under the scene tree's root (start()), so a download carries on
# while songs are played and the menu comes and goes.
#   "track_ready"(path)  a song finished downloading (the menu starts playing
#                        if it was waiting for one)

signal track_ready(path)

const BASE := "https://chromia.lol/menu-music/"
const CACHE := "user://caches/menu_music"
const MAX_BYTES := 16 * 1024 * 1024

const SEASONS := {"december": 12} # a season's name -> its month
# December's song is in the game itself too, so it plays whether or not it has been downloaded
const FESTIVE := "res://assets/music/festive_lobby.ogg"

var songs := [] # [{file, size, sha256, season}] from list.json (or the cache's copy); season "" for all year
var _queue := []
var _busy := false

static func get_or_start() -> Node:
	var root = Engine.get_main_loop().root
	var n = root.get_node_or_null("MenuMusic")
	if n == null:
		n = load("res://scripts/MenuMusic.gd").new()
		n.name = "MenuMusic"
		root.call_deferred("add_child", n)
	return n

static func cache_dir() -> String:
	return Globals.p(CACHE)

func _ready():
	Directory.new().make_dir_recursive(cache_dir())
	_load_saved_list()
	# (the website's Game view plays no menu music: downloading every song only
	# slowed the replay's own downloads down: WebReplay.gd)
	if load("res://scripts/WebReplay.gd").wanted():
		return
	_fetch_list()

# is it this song's time of year? (a song of every month: always)
static func in_season(s: Dictionary) -> bool:
	var season := String(s.get("season", ""))
	if season == "december":
		return load("res://scripts/ui/menu/Seasonal.gd").festive() # (also when the test server pretends it is December)
	return season == "" or int(SEASONS.get(season, 0)) == int(OS.get_date().month)

# is this file one of this month's own songs (December's festive one)?
func is_month_song(path: String) -> bool:
	if path == FESTIVE:
		return true
	for s in songs:
		if String(s.get("season", "")) != "" and in_season(s) and path.get_file() == String(s.file):
			return true
	return false

# the songs to play now, of those that are here (in the list's order): this
# month's own songs when it has any, otherwise the ones for all year
func ready_paths() -> Array:
	if load("res://scripts/ui/menu/Seasonal.gd").festive() and ResourceLoader.exists(FESTIVE):
		return [FESTIVE]
	var usual := []
	var months := []
	var f := File.new()
	for s in songs:
		if not in_season(s):
			continue
		var p := cache_dir().plus_file(String(s.file))
		if f.file_exists(p) and _size(p) == int(s.size):
			if String(s.get("season", "")) != "":
				months.append(p)
			else:
				usual.append(p)
	return usual if months.empty() else months

static func _size(p: String) -> int:
	var f := File.new()
	if f.open(p, File.READ) != OK:
		return -1
	var n := f.get_len()
	f.close()
	return n

static func _clean(v) -> Array:
	var out := []
	if not (v is Dictionary) or not (v.get("songs") is Array):
		return out
	for s in v.songs:
		if not (s is Dictionary):
			continue
		var file := String(s.get("file", ""))
		var size := int(s.get("size", 0))
		var sha := String(s.get("sha256", "")).to_lower()
		# (a plain .ogg name only: it's a file name in the cache)
		var season := String(s.get("season", "")).to_lower()
		if season != "" and not SEASONS.has(season):
			continue # (a season this version doesn't know: not played by mistake all year)
		if file.get_extension().to_lower() == "ogg" and file == file.get_file() and file.is_valid_filename() and size > 0 and size <= MAX_BYTES and sha.length() == 64:
			out.append({"file": file, "size": size, "sha256": sha, "season": season})
	return out

func _load_saved_list():
	var f := File.new()
	if f.open(cache_dir().plus_file("list.json"), File.READ) != OK:
		return
	var r := JSON.parse(f.get_as_text())
	f.close()
	if r.error == OK:
		songs = _clean(r.result)

# Nothing of this starts or is finished off while a song is being played: a
# request made on the game's own thread, a downloaded song's check (its whole
# file is read and hashed) and the notes in the log are each a moment the song
# doesn't get, a small stutter. It waits for the song to be over.
func _wait_out_song():
	yield(get_tree(), "idle_frame")
	while Rhythia.in_map and is_inside_tree():
		yield(get_tree().create_timer(1.0), "timeout")

func _fetch_list():
	if Rhythia.in_map:
		yield(_wait_out_song(), "completed")
	var http := HTTPRequest.new()
	http.use_threads = OS.can_use_threads() # (the connection is made off the game's own thread; the browser version has none)
	http.timeout = 20
	add_child(http)
	http.connect("request_completed", self, "_on_list", [http])
	# (?d: a new list at most a day late, whatever caches it on the way. v=2: this
	# version knows about songs of one month; an older one is sent only what plays now)
	if http.request(BASE + "list.json?d=%d&v=2" % int(OS.get_unix_time() / 86400)) != OK:
		http.queue_free()
		_retry_later()

# no connection yet (offline, server restarting): asked again later
const RETRY_S := [15, 60, 300]
var _tries := 0

func _retry_later():
	var wait: int = RETRY_S[min(_tries, RETRY_S.size() - 1)]
	_tries += 1
	yield(get_tree().create_timer(wait), "timeout")
	_fetch_list()

func _on_list(result, code, _h, body: PoolByteArray, http: HTTPRequest):
	http.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		Rhythia.trail("menu music: list not reached (%s), %d songs here" % [str(code), ready_paths().size()])
		_retry_later()
		return
	var r := JSON.parse(body.get_string_from_utf8())
	var got := _clean(r.result) if r.error == OK else []
	if got.empty():
		return
	songs = got
	var f := File.new()
	if f.open(cache_dir().plus_file("list.json"), File.WRITE) == OK:
		f.store_string(JSON.print({"v": 1, "songs": songs}))
		f.close()
	_tidy()
	_queue.clear()
	var first := []
	for s in songs:
		if not in_season(s):
			continue # (not its month: fetched when it is)
		var p := cache_dir().plus_file(String(s.file))
		if _size(p) != int(s.size):
			if String(s.get("season", "")) != "":
				first.append(s)
			else:
				_queue.append(s)
	# (a random one first: the menu has music sooner, and not always the same;
	# this month's own songs before the others)
	randomize()
	_queue.shuffle()
	_queue = first + _queue
	_next()

# songs no longer in the list go
func _tidy():
	var keep := {"list.json": true}
	for s in songs:
		keep[String(s.file)] = true
	var d := Directory.new()
	if d.open(cache_dir()) != OK:
		return
	d.list_dir_begin(true, true)
	var n := d.get_next()
	while n != "":
		if not d.current_is_dir() and not keep.has(n):
			d.remove(n)
		n = d.get_next()
	d.list_dir_end()

func _next():
	if _busy or _queue.empty():
		return
	var s: Dictionary = _queue.pop_front()
	_busy = true
	var part := cache_dir().plus_file(String(s.file) + ".part")
	var http := HTTPRequest.new()
	http.use_threads = OS.can_use_threads() # (the browser version: none)
	http.timeout = 120
	http.download_file = part
	http.body_size_limit = MAX_BYTES
	add_child(http)
	http.connect("request_completed", self, "_on_song", [http, s, part])
	if http.request(BASE + String(s.file)) != OK:
		http.queue_free()
		_busy = false

func _on_song(result, code, _h, _b, http: HTTPRequest, s: Dictionary, part: String):
	http.queue_free()
	if Rhythia.in_map:
		yield(_wait_out_song(), "completed") # (_busy stays on: the next download waits too)
	_busy = false
	var d := Directory.new()
	var ok: bool = result == HTTPRequest.RESULT_SUCCESS and code == 200 and _size(part) == int(s.size) and File.new().get_sha256(part) == String(s.sha256)
	if ok:
		var p := cache_dir().plus_file(String(s.file))
		d.remove(p)
		ok = d.rename(part, p) == OK
		if ok:
			emit_signal("track_ready", p)
	if not ok:
		d.remove(part)
		Rhythia.trail("menu music: %s didn't download (%s)" % [String(s.file), str(code)])
		if result != HTTPRequest.RESULT_SUCCESS and _queue.empty():
			_retry_later() # (the connection went: the list again, then what's missing)
	_next()
