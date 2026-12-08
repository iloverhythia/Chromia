extends Resource
class_name Song

# The covers' DXT reader. (Read in with this script, on the main thread: a script loaded from a
# worker thread while the main thread loads a scene or scripts of its own, as
# when a song starts, brings the game down)
const DxtDecodeScript = preload("res://scripts/content/DxtDecode.gd")

signal downloaded

var id: String
var name: String
var song: String
var creator: String

var difficulty: int = Globals.DIFF_UNKNOWN
var rating: int = 0

var markers: Dictionary = {}
var marker_types: Array = []
var custom_data: Dictionary = {}

var rawData: String = ""
var notes: Array
var note_count: int
var marker_count: int
var musicFile: String = ""
var last_ms: float = 0
var source_registry: String = "[unknown]"
var warning: String = ""

var marker_hash: PoolByteArray

var should_reload_on_play: bool = false
var songType: int = -1
var initFile: String = ""

var filePath: String

var cover: Texture setget , _get_cover
var has_cover: bool = false
var cover_offset: int = -1
var cover_length: int = -1
var is_broken: bool = false
var converted: bool = false

var is_builtin: bool = false

var is_online: bool = false
var download_url: String = ""
var web_blocked: bool = false # its host doesn't allow downloads from the browser version
var has_combo: bool

var sspm_song_stored: bool = false

var pbs_loaded: bool = false
var pb_data: Dictionary = {}

const hash_chunk_size = 1024

enum {
	DT_UNKNOWN = 0
	DT_INT_8 = 1
	DT_INT_16 = 2
	DT_INT_32 = 3
	DT_INT_64 = 4
	DT_FLOAT_32 = 5
	DT_FLOAT_64 = 6
	DT_POSITION = 7
	DT_BUFFER = 8
	DT_STRING = 9
	DT_BUFFER_LONG = 10
	DT_STRING_LONG = 11
	DT_ARRAY = 12
}

# Reads `length` bytes, or nothing if the file claims more data than it has.
# Damaged/odd map files can contain garbage sizes; trying to read gigabytes
# crashes the game.
static func _safe_buf(f: File, length: int) -> PoolByteArray:
	if length <= 0 or length > f.get_len() - f.get_position():
		if length != 0:
			print("[map] skipped a bad data block (size %d) in %s" % [length, f.get_path()])
		return PoolByteArray()
	return f.get_buffer(length)

# --- GIF covers: they move in the map list and on the map's screen ------------
# A map's cover can be a GIF (the SSPM keeps the file as it is). Its frames are
# made on the cover thumbnail builder's thread (Savia._thumb_builder_worker),
# small ones for the map list and medium ones for the map's screen, and turned
# into AnimatedTextures here when shown. A new map given a .gif cover
# (cover_gif) writes the GIF itself instead of a still picture of it.
const GIF_MAX_FRAMES := 48
const GIF_COVER_W := 360
var cover_gif := PoolByteArray()
var _gif_state := 0 # 0 not looked at yet, 1 not a GIF, 2 a GIF
var _gif_thumb_frames = null # [Images, fps] (from the builder thread)
var _gif_cover_frames = null
var _thumb_anim = null
var _cover_anim = null

func _raw_cover_bytes() -> PoolByteArray:
	if not has_cover or is_online:
		return PoolByteArray()
	if cover_gif.size() > 0:
		return cover_gif
	var file = File.new()
	if file.open(filePath, File.READ) != OK:
		return PoolByteArray()
	file.seek(cover_offset)
	var out := PoolByteArray()
	if songType == Globals.MAP_SSPM:
		if file.get_8() == 2:
			out = _safe_buf(file, file.get_64())
	elif songType == Globals.MAP_SSPM2:
		out = _safe_buf(file, cover_length)
	file.close()
	return out

func cover_is_gif() -> bool:
	if _gif_state == 0:
		_gif_state = 1
		if cover_gif.size() > 0:
			_gif_state = 2
		elif has_cover and not is_online and (songType == Globals.MAP_SSPM or songType == Globals.MAP_SSPM2):
			var f = File.new()
			if f.open(filePath, File.READ) == OK:
				f.seek(cover_offset)
				if songType == Globals.MAP_SSPM and f.get_8() == 2:
					f.get_64()
				if f.get_buffer(4) == PoolByteArray([71, 73, 70, 56]): # "GIF8"
					_gif_state = 2
				f.close()
	return _gif_state == 2

# (the builder's thread) the GIF's frames, small and medium
func build_gif_frames():
	if _gif_thumb_frames != null or not cover_is_gif():
		return
	var res: Dictionary = GifDecoder.decode(_raw_cover_bytes())
	if res.empty():
		_gif_state = 1
		return
	var n: int = int(min(res.frames.size(), GIF_MAX_FRAMES))
	var total := 0.0
	for i in range(n):
		total += float(res.delays[i])
	var fps: float = clamp(n / max(total, 0.01), 1.0, 30.0)
	var small := []
	var medium := []
	for i in range(n):
		var img := Image.new()
		img.create_from_data(res.width, res.height, false, Image.FORMAT_RGBA8, res.frames[i])
		var m: Image = img.duplicate()
		if m.get_width() > GIF_COVER_W:
			m.resize(GIF_COVER_W, int(max(1, round(float(m.get_height()) * GIF_COVER_W / m.get_width()))), Image.INTERPOLATE_BILINEAR)
		medium.append(m)
		var t = _make_thumb_image(img)
		if t != null:
			small.append(t)
	_gif_cover_frames = [medium, fps]
	_gif_thumb_frames = [small, fps]

static func _anim_from(fr) -> Texture:
	if not (fr is Array) or fr[0].empty():
		return null
	var a := AnimatedTexture.new()
	a.frames = fr[0].size()
	a.fps = fr[1]
	for i in range(fr[0].size()):
		var t := ImageTexture.new()
		t.create_from_image(fr[0][i], Texture.FLAG_FILTER)
		a.set_frame_texture(i, t)
	return a

func _decode_cover_pixels() -> Image:
	if not has_cover:
		return null
	var file = File.new()
	var err = file.open(filePath, File.READ)
	if err != OK:
		print(err)
		return null
	file.seek(cover_offset)
	var img: Image = null
	if songType == Globals.MAP_SSPM:
		var ct = file.get_8()
		if ct == 1:
			var h: int = file.get_16()
			var w: int = file.get_16()
			var mip: bool = bool(file.get_8())
			var format: int = file.get_8()
			var clen: int = file.get_64()
			var cbuf: PoolByteArray = _safe_buf(file, clen)
			img = Image.new()
			img.create_from_data(w, h, mip, format, cbuf)
		elif ct == 2:
			var clen: int = file.get_64()
			var cbuf: PoolByteArray = _safe_buf(file, clen)
			img = Globals.imageLoader.load_buffer_image(cbuf)
	elif songType == Globals.MAP_SSPM2:
		var cbuf: PoolByteArray = _safe_buf(file, cover_length)
		img = Globals.imageLoader.load_buffer_image(cbuf)
	file.close()
	return img

# --- Cover thumbnails -------------------------------------------------------
# The map list shows a wide strip of each cover. Decoding full covers for every
# map on every launch is slow (and keeping them all in memory can run out of
# memory with thousands of maps), so each cover is turned into a small strip
# once and saved in user://caches/covers. After that it loads in well under a
# millisecond, and only the maps on screen keep theirs in memory.
const THUMB_DIR = "user://caches/covers"
const THUMB_W = 512
const THUMB_H = 96
const THUMB_VERSION = 2
var _thumb: Texture = null
var _thumb_img: Image = null # (read by the thumbnail thread, made a texture on the next ask; Rhythia._thumb_mutex)
var _thumb_failed := false # (its cover couldn't be read: not asked for again)

# Keyed on where the cover sits in the map file (no disk access needed).
func _thumb_path() -> String:
	var key := "%d|%s|%d|%d" % [THUMB_VERSION, filePath, cover_offset, cover_length]
	return Globals.p(THUMB_DIR).plus_file(key.md5_text() + ".png")

static func _make_thumb_image(img: Image) -> Image:
	if img == null or img.is_empty():
		return null
	if img.is_compressed():
		var raw: Image = img.duplicate()
		if img.decompress() != OK or img.is_compressed():
			# (the Quest and phones can't unpack DXT covers some older maps have)
			img = DxtDecodeScript.decode(raw)
			if img == null:
				print("[covers] a cover in format %d couldn't be read" % raw.get_format())
				return null
	img.convert(Image.FORMAT_RGB8)
	# Center crop to the strip's aspect ratio, then shrink.
	var w := img.get_width()
	var h := img.get_height()
	var want_h := int(round(float(w) * THUMB_H / THUMB_W))
	if want_h <= h:
		img = img.get_rect(Rect2(0, (h - want_h) / 2, w, max(want_h, 1)))
	else:
		var want_w := int(round(float(h) * THUMB_W / THUMB_H))
		img = img.get_rect(Rect2((w - want_w) / 2, 0, max(want_w, 1), h))
	if img.get_width() > THUMB_W:
		img.resize(THUMB_W, THUMB_H, Image.INTERPOLATE_BILINEAR)
	return img

# Makes sure the thumbnail file exists (safe to call from a thread).
# Returns the thumbnail image, or null if the map has no usable cover.
func build_thumb_file(load_existing: bool = false) -> Image:
	if not has_cover or is_online:
		return null
	var path := _thumb_path()
	var f := File.new()
	if f.file_exists(path):
		if not load_existing:
			return null
		var ex := Image.new()
		if ex.load(path) == OK:
			return ex
	var full: Image = _decode_cover_pixels()
	var thumb := _make_thumb_image(full)
	if thumb == null:
		return null
	Directory.new().make_dir_recursive(Globals.p(THUMB_DIR))
	thumb.save_png(path)
	return thumb

# Small strip texture for the map list. Loads from the thumbnail cache.
func get_cover_thumb() -> Texture:
	if not has_cover:
		return null
	if cover_is_gif():
		if _thumb_anim != null:
			Rhythia.touch_thumb(self)
			return _thumb_anim
		if _gif_thumb_frames != null:
			_thumb_anim = _anim_from(_gif_thumb_frames)
			if _thumb_anim != null:
				Rhythia.touch_thumb(self)
				return _thumb_anim
		else:
			Rhythia.request_thumb(self) # (the frames get made; until then the still one)
	if _thumb != null:
		Rhythia.touch_thumb(self)
		return _thumb
	if is_online:
		# Online maps keep using the normal cover path.
		return cover
	# The thumbnail thread reads the kept file (or makes it) and leaves the
	# picture here; nothing is read from disk on the main thread (that made
	# scrolling stutter, most of all on the Quest). Until then: none
	# (thumbs_ready asks again).
	Rhythia._thumb_mutex.lock()
	var img: Image = _thumb_img
	_thumb_img = null
	Rhythia._thumb_mutex.unlock()
	if img == null:
		if not _thumb_failed:
			Rhythia.request_thumb(self)
		return null
	var tex := ImageTexture.new()
	tex.create_from_image(img, Texture.FLAG_FILTER)
	_thumb = tex
	Rhythia.touch_thumb(self)
	return _thumb

# Lowercased name, cached for fast searching/sorting of big map lists.
var _lname_src: String = ""
var _lname: String = ""
func lname() -> String:
	if name != _lname_src:
		_lname_src = name
		_lname = name.to_lower()
	return _lname

const StarRatingCalc = preload("res://scripts/content/game/StarRating.gd")
# -1 = not rated yet, -2 = rated but no rating (no notes, or the map made the
# rater crash once): never tried again.
var _star_rating: float = -1.0

# The star rating if it has been calculated already, otherwise -1 (no work done).
func star_rating_cached() -> float:
	return _star_rating if _star_rating >= 0.0 else -1.0

# the stars as shown: the rating at your speed mod (10 stars at 0.74x shows
# 7.40); -1 when not rated yet. (RP works from the rating and the speed itself.)
func star_rating_shown() -> float:
	var r := star_rating_cached()
	if r < 0.0:
		return r
	var sp: float = Rhythia.current_speed_multiplier() if Rhythia.has_method("current_speed_multiplier") else 1.0
	return r * sp

func star_rating_known() -> bool:
	return _star_rating >= 0.0 or _star_rating <= -1.5

# Star rating (aim difficulty). Computed on first use and cached; returns -1
# when the notes aren't available (e.g. an online map that isn't downloaded).
func get_star_rating() -> float:
	if _star_rating >= 0.0:
		return _star_rating
	if _star_rating <= -1.5:
		return -1.0
	# Reading the notes from two threads at the same time could crash, so the
	# notes are copied under star_mutex. The rating itself (slow on big maps)
	# runs on the copy WITHOUT the lock, so starting a song never waits for it.
	if int(note_count) >= Rhythia.STAR_MAX_NOTES:
		_star_rating = -2.0 # huge map: not rated
		return -1.0
	Rhythia.lock_song_notes(self)
	if _star_rating >= 0.0 or _star_rating <= -1.5:
		Rhythia.unlock_song_notes(self)
		return _star_rating if _star_rating >= 0.0 else -1.0
	if is_online and (filePath == null or filePath == "" or not File.new().file_exists(filePath)):
		Rhythia.unlock_song_notes(self)
		return -1.0
	var had_notes := notes.size() > 0
	# A broken map file can make read_notes() fail (null): nothing here may stop
	# before the unlock below, or starting any song waits for star_mutex forever.
	var got = read_notes()
	var n: Array = got.duplicate() if got is Array else []
	if not had_notes and songType != Globals.MAP_RAW and songType != Globals.MAP_TXT:
		discard_notes()
	Rhythia.unlock_song_notes(self)
	if n.size() == 0:
		_star_rating = -2.0
		return -1.0
	var r: float = StarRatingCalc.calculate(n)
	if is_nan(r) or is_inf(r):
		r = 0.0
	_star_rating = r
	return r

# True once the cover texture exists (does not trigger loading it).
func cover_ready() -> bool:
	return cover != null

var _cover_mutex := Mutex.new()
var _decoded_cover_image: Image = null

func _get_cover():
	if not has_cover:
		return
	if cover_is_gif() and _gif_cover_frames != null and not (cover is AnimatedTexture):
		var a = _anim_from(_gif_cover_frames)
		if a != null:
			cover = a
			return cover
	if is_instance_valid(cover):
		if cover_is_gif() and _gif_cover_frames == null:
			Rhythia.request_thumb(self)
		return cover
	_cover_mutex.lock()
	var img := _decoded_cover_image
	_decoded_cover_image = null
	_cover_mutex.unlock()
	if img == null:
		Rhythia.doing("reading the cover of %s" % String(id))
		img = _decode_cover_pixels()
		Rhythia.doing("")
	img = _cpu_image(img)
	if img == null:
		return cover
	var imgtex: ImageTexture = ImageTexture.new()
	imgtex.create_from_image(img)
	cover = imgtex
	return cover

# A compressed (DXT) picture, as some older maps' covers are, unpacked on the
# CPU: the Quest and phones can't unpack them themselves.
static func _cpu_image(img: Image) -> Image:
	if img == null or img.is_empty():
		return null
	if img.is_compressed():
		var raw: Image = img.duplicate()
		if img.decompress() != OK or img.is_compressed():
			img = DxtDecodeScript.decode(raw)
	return img

# The cover as it goes into a converted (.sspm v2) file. A map that has a file
# gives its picture's own bytes (a PNG / JPG / GIF as it is), or its raw
# pixels unpacked on the CPU. It used to be read back from the cover's
# texture: on the Quest a compressed cover's texture can't be read back, so a
# map downloaded there (older maps are converted right after the download)
# lost its cover and had no icon. Covers made in memory (the editor,
# imports) still come from the texture.
func _cover_bytes_for_convert() -> PoolByteArray:
	var none := PoolByteArray()
	if not has_cover:
		return none
	if cover_gif.size() > 0:
		return cover_gif
	if not is_online and (songType == Globals.MAP_SSPM or songType == Globals.MAP_SSPM2) and String(filePath) != "":
		var raw := _raw_cover_bytes()
		if raw.size() > 8:
			return raw
		var img := _cpu_image(_decode_cover_pixels())
		if img != null and img.get_width() + img.get_height() >= 9:
			return img.save_png_to_buffer()
		return none
	var tex = self.cover
	if tex is Texture and tex.get_width() + tex.get_height() >= 9:
		var d: Image = _cpu_image(tex.get_data())
		if d != null:
			return d.save_png_to_buffer()
	return none

func is_valid_id(txt: String):
	return not (
		(txt.to_lower() != txt) or
		(txt.length() == 0) or
		txt.begins_with("_") or
		not (("n" + txt).replace("-", "")).is_valid_identifier()
	)

const db_builtin_difficulty_names = [
	"N/A",
	"Easy",
	"Medium",
	"Hard",
	"LOGIC?",
	"助 (Tasukete)"
]

func load_from_db_data(data: Dictionary = {
	"id": "INVALID_id_that_doesnt_exist",
	"download": "http://chedski.test/ssp/mapdb/api/download/INVALID_id_that_doesnt_exist",
	"audio": "http://chedski.test/ssp/mapdb/api/audio/INVALID_id_that_doesnt_exist",



	"cover": null,
	"version": 1,
	"name": "000000 net test map",
	"song": "Waterflame - Geometrical Dominator",
	"author": ["Azurlexx"],
	"difficulty": 3,
	"difficulty_name": "LOGIC?",
	"stars": -1,
	"length_ms": 96846,
	"note_count": 384,
	"has_cover": false,
	"broken": false,
	"tags": ["ss_archive"],
	"content_warnings": [],
	"note_data_offset": 1594212,
	"note_data_length": 2688,
	"music_format": "mp3",
	"music_offset": 117,
	"music_length": 1594095
	}):

	if not data.has("id"): return {success = false, error = "Missing id"}
	if not data.has("name"): return {success = false, error = "Missing name"}
	if not data.has("author"): return {success = false, error = "Missing author"}
	if not data.has("version"): return {success = false, error = "Missing version"}
	if not data.has("difficulty"): return {success = false, error = "Missing difficulty"}
	if not data.has("difficulty_name"): return {success = false, error = "Missing difficulty_name"}


	if not data.has("download"): return {success = false, error = "Missing download"}

	if typeof(data.id) != TYPE_STRING: return {success = false, error = "Invalid id"}
	if typeof(data.name) != TYPE_STRING: return {success = false, error = "Invalid name"}
	if typeof(data.author) != TYPE_ARRAY: return {success = false, error = "Invalid author"}
	if typeof(data.difficulty) != TYPE_INT and typeof(data.difficulty) != TYPE_REAL: return {success = false, error = "Invalid difficulty"}
	if typeof(data.version) != TYPE_INT and typeof(data.version) != TYPE_REAL: return {success = false, error = "Invalid version"}


	if typeof(data.download) != TYPE_STRING or not Globals.is_valid_url(data.download): return {success = false, error = "Invalid download"}

	if not is_valid_id(data.id): return {success = false, error = "Invalid id (2)"}
	if data.difficulty < -1 or data.difficulty > 4: return {success = false, error = "Difficulty out of bounds"}

	if not db_builtin_difficulty_names.has(data.difficulty_name):
		custom_data = {difficulty_name = data.difficulty_name}

	id = data.id
	name = data.name
	song = data.name
	var authorstr = ""
	for a in data.author:
		if a != data.author[0]: authorstr += " & "
		authorstr += a
	creator = authorstr
	difficulty = int(data.difficulty)
	last_ms = float(data.length_ms)
	note_count = int(data.note_count)
	download_url = data.download
	is_online = true
	is_broken = data.get("broken", false)
	web_blocked = bool(data.get("web_blocked", false))

	return {success = true}

# Your bests on this map (every mod / speed combination), user://chromia/bests/<id>.
# Saved safely (save_pbs): a new file, then swapped in, the last one kept as
# .bak. A file that can't be read is never written over: before, a crash while
# saving (or the file briefly locked) left it empty or unreadable, the next
# attempt was saved over it alone, and every other best on the map was gone.
var _pbs_unreadable := false

func load_pbs():
	if Rhythia.single_map_mode:
		return
	var path: String = Rhythia.user_best_dir + "/" + id
	var file := File.new()
	if not file.file_exists(path) and not file.file_exists(path + ".bak"):
		pbs_loaded = true # (none yet)
		return
	for p in [path, path + ".bak"]:
		if file.file_exists(p) and _read_pbs(p):
			pbs_loaded = true
			_pbs_unreadable = false
			return
	_pbs_unreadable = true
	print("[bests] couldn't read the bests of %s: they're kept as they are" % id)

func _read_pbs(path: String) -> bool:
	var file: File = File.new()
	if file.open(path, File.READ) != OK:
		return false
	if file.get_len() < 15 or file.get_buffer(5) != PoolByteArray([83, 83, 43, 112, 66]):
		print("invalid signature for pb file (%s)" % id)
		file.close()
		return false
	var sv: int = file.get_16()
	if sv > 4:
		print("invalid file version for pb file (%s)" % id)
		file.close()
		return false

	if sv < 3: has_combo = false
	else: has_combo = true

	var amt: int = file.get_64()

	for i in range(amt):
		if file.eof_reached():
			break # damaged file with a garbage count: don't loop (practically) forever
		var pb: Dictionary = {}
		var s: String = file.get_line()



		pb.has_passed = bool(file.get_8())
		pb.pauses = file.get_16()
		pb.hit_notes = file.get_32()
		pb.total_notes = file.get_32()
		pb.position = file.get_32()
		pb.length = file.get_32()

		if has_combo: pb.max_combo = file.get_16()
		else: pb.max_combo = -1

		if sv >= 4: pb.ts = file.get_64()
		else: pb.ts = 0

		pb_data[s] = pb

	file.close()
	return true

func save_pbs():
	if Rhythia.single_map_mode:
		return
	var path: String = Rhythia.user_best_dir + "/" + id
	var dir := Directory.new()
	if _pbs_unreadable and dir.file_exists(path):
		# (never over bests that couldn't be read: they're put aside first)
		dir.rename(path, "%s.unreadable-%d" % [path, OS.get_unix_time()])
		_pbs_unreadable = false
	var file: File = File.new()
	var err: int = file.open(path + ".tmp", File.WRITE)
	if err != OK:
		print("error writing pb file for %s:  %s" % [id, String(err)])
		return
	file.store_buffer(PoolByteArray([83, 83, 43, 112, 66]))
	file.store_16(4)
	file.store_64(pb_data.size())
	for k in pb_data.keys():
		var pb: Dictionary = pb_data[k]
		file.store_line(k)
		file.store_8(int(pb.has_passed))
		file.store_16(pb.pauses)

		file.store_32(pb.hit_notes)
		file.store_32(pb.total_notes)

		if pb.has_passed: file.store_32(floor(pb.length))
		else: file.store_32(floor(min(pb.length, pb.position)))
		file.store_32(floor(pb.length))

		file.store_16(pb.max_combo)
		file.store_64(int(pb.get("ts", 0)))

	file.close()
	# the new one in place (the last good one kept as .bak)
	if dir.file_exists(path):
		dir.remove(path + ".bak")
		dir.rename(path, path + ".bak")
	if dir.rename(path + ".tmp", path) != OK:
		print("[bests] couldn't put the new bests of %s in place" % id)

func get_pb(pb_str: String):
	if not pbs_loaded: load_pbs()
	var pb = pb_data.get(pb_str, {})
	if pb is Dictionary and not pb.empty() and _pb_is_old(pb_str, pb):
		return {} # (set on another version of the map: an edited one has a new best)
	return pb

# Which version of the map each best was set on: next to the bests file, in
# <id>.charts ({best's key: [the chart's fingerprint, the map file's time
# then]}), so older builds still read the bests file itself. The time makes
# the check quick: the notes are only fingerprinted when the file changed.
var _pb_charts := {}
var _pb_charts_loaded := false
var _pb_old_seen := {} # ("key|file time|fingerprint" -> old: _pb_is_old)

func _pb_charts_path() -> String:
	return Rhythia.user_best_dir + "/" + id + ".charts"

func _load_pb_charts():
	_pb_charts_loaded = true
	_pb_charts = {}
	var f := File.new()
	if f.open(_pb_charts_path(), File.READ) != OK:
		return
	var r := JSON.parse(f.get_as_text())
	f.close()
	if r.error == OK and r.result is Dictionary:
		_pb_charts = r.result

func _save_pb_charts():
	if Rhythia.single_map_mode:
		return
	var f := File.new()
	if f.open(_pb_charts_path(), File.WRITE) == OK:
		f.store_string(to_json(_pb_charts))
		f.close()

func _map_file_time() -> int:
	var p := String(filePath)
	var f := File.new()
	if p == "" or not f.file_exists(p):
		return 0
	return int(f.get_modified_time(p))

func _pb_is_old(pb_str: String, pb: Dictionary) -> bool:
	if Rhythia.single_map_mode:
		return false
	if not _pb_charts_loaded:
		_load_pb_charts()
	var c = _pb_charts.get(pb_str)
	if c is Array and c.size() >= 2:
		var t := _map_file_time()
		if t != 0 and int(c[1]) == t:
			return false
		# (worked out once per map file: the best panel asks on every mod change)
		var seen_key := "%s|%d|%s" % [pb_str, t, String(c[0])]
		if t != 0 and _pb_old_seen.has(seen_key):
			return bool(_pb_old_seen[seen_key])
		var h := _chart_hash_safely()
		if h == "":
			return false
		if h == String(c[0]):
			c[1] = t # (the same notes: quick again next time)
			_save_pb_charts()
			return false
		if _pb_old_seen.size() > 64:
			_pb_old_seen.clear()
		_pb_old_seen[seen_key] = true
		return true
	# a best from before versions were kept: on a map from the editor, one
	# set on a different number of notes is from another version
	# (note_count: known without reading the notes)
	if id.begins_with("chromia_editor_") and int(note_count) > 0:
		return int(pb.get("total_notes", -1)) != int(note_count)
	return false

# the chart's fingerprint, read the way the star rater does (its thread may be
# reading the same notes: reading them at the same time crashes the game);
# notes read only for this are let go again, as the menu keeps them
func _chart_hash_safely() -> String:
	Rhythia.lock_song_notes(self)
	var had_notes := notes.size() > 0
	var got = read_notes()
	var h := ""
	if got is Array and not got.empty():
		h = compute_chart_hash()
	if not had_notes and songType != Globals.MAP_RAW and songType != Globals.MAP_TXT:
		discard_notes()
	Rhythia.unlock_song_notes(self)
	return h

# Have you passed this map, with any mods or speed? (The map list's
# "completed" / "uncompleted" filters. The bests are read the first time it's
# asked, from this map's file if there is one.)
func is_completed() -> bool:
	if not pbs_loaded: load_pbs()
	for k in pb_data:
		var pb = pb_data[k]
		if pb is Dictionary and bool(pb.get("has_passed", false)):
			return true
	return false

func is_pb_better(ob: Dictionary, pb: Dictionary):

	ob.has_passed = ob.get("has_passed", false)
	ob.total_notes = ob.get("total_notes", 4294967295)
	ob.hit_notes = ob.get("hit_notes", 0)
	ob.pauses = ob.get("pauses", 65535)
	ob.position = ob.get("position", 0)
	ob.length = ob.get("length", 1)

	if int(pb.has_passed) < int(ob.has_passed): return false
	elif int(pb.has_passed) > int(ob.has_passed): return true

	if not pb.has_passed:
		if pb.position > ob.position: return true
		elif pb.position < ob.position: return false
	var pbm = pb.total_notes - pb.hit_notes
	var obm = ob.total_notes - ob.hit_notes

	if pbm < obm: return true
	elif pbm > obm: return false

	if pb.pauses < ob.pauses: return true
	elif pb.pauses > ob.pauses: return false

func set_pb_if_better(pb_str: String, pb: Dictionary, played_now: bool = false):
	if Rhythia.single_map_mode:
		return false
	if not pbs_loaded: load_pbs()
	var ob: Dictionary = get_pb(pb_str)

	if is_pb_better(ob, pb):
		pb_data[pb_str] = pb
		save_pbs()
		if played_now:
			# (which version of the map it was set on: get_pb)
			if not _pb_charts_loaded:
				_load_pb_charts()
			_pb_charts[pb_str] = [_chart_hash_safely(), _map_file_time()]
			_save_pb_charts()
		return true
	else: return false

# a new song for this map, waiting to be written into its file (the gear
# menu's Replace audio: MapActions.gd, then convert_to_sspm(true))
var replace_music := PoolByteArray()

func get_music_buffer():
	if replace_music.size() > 0:
		return replace_music
	var file2: File = File.new()
	if songType == Globals.MAP_SSPM:
		print("[sspm] %s: reading audio buffer" % id)
		var err = file2.open(filePath, File.READ)
		if err == OK:
			file2.seek(8)
			file2.get_line()
			file2.get_line()
			file2.get_line()
			file2.seek(file2.get_position() + 9)

			var ct = file2.get_8()
			if ct == 1:
				file2.seek(file2.get_position() + 6)
				var clen = file2.get_64()
				file2.seek(file2.get_position() + clen)
			elif ct == 2:
				var clen = file2.get_64()
				file2.seek(file2.get_position() + clen)

			if file2.get_8() != 1:
				file2.close()
				print("[sspm] %s: No music present!" % id)
				return null
			else:
				var blen: int = file2.get_64()
				var buf: PoolByteArray = _safe_buf(file2, blen)
				file2.close()
				print("[sspm] %s: music ok" % id)
				return buf
		else:
			print("[sspm] %s: Error while loading music! err was %s" % [id, err])
			return null
	elif songType == Globals.MAP_SSPM2:
		print("[sspm2] %s: reading audio buffer" % id)
		var err = file2.open(filePath, File.READ)
		if err == OK:
			file2.seek(45)

			if file2.get_8() != 1:
				file2.close()
				print("[sspm2] %s: No music present!" % id)
				return null
			else:
				file2.seek(64)
				var bpos: int = file2.get_64()
				var blen: int = file2.get_64()
				file2.seek(bpos)
				var buf: PoolByteArray = _safe_buf(file2, blen)
				file2.close()
				print("[sspm2] %s: music ok" % id)
				return buf
		else:
			print("[sspm2] %s: Error while loading music! err was %s" % [id, err])
			return null
	else:
		var err = file2.open(musicFile, File.READ)
		if err != OK:
			print("[file] %s: Failed to open music file!" % id)
			return null
		else:
			var mdata: PoolByteArray = file2.get_buffer(file2.get_len())
			file2.close()
			print("[file] %s: music ok" % id)
			return mdata

func stream() -> AudioStream:
	if sspm_song_stored or not musicFile.begins_with("res://"):
		Rhythia.doing("reading the song of %s" % String(id))
		var buf = get_music_buffer()
		Rhythia.doing("")
		if buf:
			Rhythia.doing("getting the song of %s ready to play" % String(id))
			var s = Globals.audioLoader.load_buffer(buf)
			Rhythia.doing("")
			if s is AudioStreamOGGVorbis or s is AudioStreamMP3: s.loop = false
			if s: return s
			else: return Globals.error_sound
		else:
			return Globals.error_sound




	else:
		var mf: AudioStream = load(musicFile) as AudioStream
		if mf is AudioStreamOGGVorbis or mf is AudioStreamMP3: mf.loop = false
		elif mf is AudioStreamSample: mf.loop_mode = AudioStreamSample.LOOP_DISABLED
		return mf

func loadFromFile(path: String):
	initFile = path
	var file: File = File.new()
	var err = file.open(path, File.READ)
	if err != OK:
		warning = "[txt map] File could not be opened - returned error " + String(err)
		return
	rawData = file.get_as_text()
	file.close()

func loadRawData(data: String):
	rawData = data
	var blank = 0
	var invalid = 0
	var split: Array = rawData.split(",")
	split.remove(0)
	notes = []
	for s in split:
		if s != "":
			# "x|y|ms": three numbers between two bars. Each number is read from
			# where it starts (reading stops at the bar by itself), which is the
			# same number as cutting the text in three first, without the cutting.
			var p1: int = s.find("|")
			var p2: int = s.find("|", p1 + 1) if p1 != -1 else -1
			if p2 != -1 and s.find("|", p2 + 1) == -1:
				var x = 2 - float(s)
				var y = 2 - float(s.substr(p1 + 1))
				var ms = float(s.substr(p2 + 1))
				last_ms = ms
				notes.append([x, y, ms])
			else: invalid += 1
		else: blank += 1
	var file = File.new()
	if not file.file_exists(musicFile) and not musicFile.begins_with("res://"):
		warning = "[txt map] Audio file doesn't exist!"
		is_broken = true
	elif invalid != 0: warning = "[txt map] Song has %s invalid note(s)" % String(invalid)
	elif blank != 0: warning = "[txt map] Song has %s blank note(s)" % String(blank)
	else:
		warning = ""
		is_broken = false

	note_count = notes.size()

func loadVulnusNoteArray(vNotes: Array):
	notes = []
	var invalid = 0
	for n in vNotes:
		if n.get("_time") != null and n.get("_x") != null and n.get("_y") != null:
			var ms = n._time * 1000
			var x = 2 - (n._x + 1)
			var y = 2 - (n._y + 1)
			last_ms = ms
			notes.append([x, y, ms])
		else: invalid += 1
	var file = File.new()
	if not file.file_exists(musicFile) and not musicFile.begins_with("res://"):
		warning = "[vulnus map] Audio file doesn't exist!"
		is_broken = true
	elif invalid != 0: warning = "[vulnus map] Song has %s invalid note(s)" % String(invalid)

	note_count = notes.size()

func setup_from_file(mapFile: String, songFile: String):
	songType = Globals.MAP_TXT
	initFile = mapFile
	musicFile = songFile
	if songFile.begins_with("res://") or mapFile.begins_with("res://"):
		is_builtin = true
	loadFromFile(mapFile)
	if rawData: loadRawData(rawData)
	return self

func setup_from_data(mapData: String, songFile: String):
	songType = Globals.MAP_RAW
	musicFile = songFile
	if songFile.begins_with("res://"):
		is_builtin = true
	loadRawData(mapData)
	return self


func setup_from_vulnus_json(jsonPath: String, songFile: String, useDifficultyName: bool = false):
	print("PARSING VULNUS JSON: " + jsonPath)
	songType = Globals.MAP_VULNUS
	musicFile = songFile
	filePath = jsonPath
	var file = File.new()
	file.open(jsonPath, File.READ)
	var json = file.get_as_text()
	file.close()
	var dn = json.find("\"_name\":")
	if dn and dn > 0:
		var nq_open = json.find("\"", dn + 7)
		var nq_close = json.find("\",", nq_open)
		var diffname = json.substr(nq_open + 1, nq_close - (nq_open + 1))
		custom_data.difficulty_name = diffname

	note_count = json.count("\"_time\"")
	if note_count != 0:
		var last = json.find_last("\"_time\":")
		var comma = json.find(",", last)
		var time_str: String = json.substr(last + 8, comma - last - 8).trim_prefix(" ")
		if not time_str.is_valid_float():
			warning = "[vulnus map] Couldn't read final timestamp!"
			is_broken = true
			return self
		var ms = float(time_str) * 1000
		last_ms = ms
		return self
	else:
		warning = "[vulnus map] Song has no notes!"
		is_broken = true
		return self


const valid_chars = "0123456789abcdefghijklmnopqrstuvwxyz_-"
func generate_vmapimp_id(sname: String, dname: String, useDifficultyName: bool = false):
	var txt: String = "vmapimp_"
	for i in range(sname.length()):
		if sname.to_lower()[i].is_subsequence_of(valid_chars):
			txt += sname.to_lower()[i]
		elif sname[i] == " " and txt[txt.length() - 1] != "_": txt += "_"
	if useDifficultyName:
		txt += "_"
		for i in range(dname.length()):
			if dname.to_lower()[i].is_subsequence_of(valid_chars):
				txt += dname.to_lower()[i]
			elif dname[i] == " " and txt[txt.length() - 1] != "_": txt += "_"
	return txt.trim_prefix("_").trim_suffix("_")

func load_from_vulnus_map(folder_path: String, difficulty_id: int = 0):
	var file: File = File.new()
	if not file.file_exists(folder_path + "/meta.json"): return

	var err = file.open(folder_path + "/meta.json", File.READ)
	if err != OK: return
	var meta_json: String = file.get_as_text()
	file.close()
	var meta: Dictionary = parse_json(meta_json)

	var artist: String = meta.get("_artist", "Unknown Artist")
	var difficulties: Array = meta.get("_difficulties", [])
	var mappers: Array = meta.get("_mappers", [])
	var music_path: String = meta.get("_music", "**missing**")
	var title: String = meta.get("_title", "Unknown Song")

	song = "%s - %s" % [artist, title]

	if difficulties.size() <= difficulty_id: return
	if music_path == "**missing**" or not music_path.is_valid_filename(): return
	if mappers.size() == 0: mappers = ["Unknown"]

	if not file.file_exists(folder_path + "/" + music_path): return
	if not file.file_exists(folder_path + "/" + difficulties[difficulty_id]): return
	var diff = Globals.DIFF_UNKNOWN
	if difficulties[difficulty_id] == "official.json":
		var audioid = int(music_path.split(".")[0])
		diff = Globals.official_map_difficulties.get(audioid, Globals.DIFF_UNKNOWN)

	var conc: String = ""
	for i in range(mappers.size()):
		if i != 0: conc += ", "
		conc += mappers[i]
	creator = conc


	setup_from_vulnus_json(folder_path + "/" + difficulties[difficulty_id], folder_path + "/" + music_path)
	id = generate_vmapimp_id(title, custom_data.get("difficulty_name", String(difficulty_id)), difficulty_id != 0)

	if difficulties.size() != 1:
		name = "%s - %s [%s]" % [artist, title, custom_data.get("difficulty_name", String(difficulty_id))]
	else:
		name = song

	difficulty = diff

	var c = Globals.imageLoader.load_if_exists(folder_path + "/cover.png")
	if c:
		cover = c
		has_cover = true

	return self

func get_vulnus_map_difficulty_list(folder_path: String):
	var file: File = File.new()
	if not file.file_exists(folder_path + "/meta.json"): return []

	var err = file.open(folder_path + "/meta.json", File.READ)
	if err != OK: return []
	var meta_json: String = file.get_as_text()
	file.close()
	var meta: Dictionary = parse_json(meta_json)

	var difficulties: Array = meta.get("_difficulties", [])
	if difficulties.size() == 0: return []

	var names = []

	for i in range(difficulties.size()):
		var p = difficulties[i]
		file.open(folder_path + "/" + p, File.READ)
		var json = file.get_as_text()
		file.close()
		var dn = json.find("\"_name\":")
		if dn > 0:
			var nq_open = json.find("\"", dn + 7)
			var nq_close = json.find("\",", nq_open)
			var diffname = json.substr(nq_open + 1, nq_close - (nq_open + 1))
			names.append(diffname)
		else:
			names.append("NAMELESS_DIFFICULTY_%d" % i)

	return names


# Puts a list of notes / markers (each an Array with its time at index k) in
# the order `cmp` (a sort_custom comparer on `obj`) gives: by time, and its own
# rule among the ones at the same time. The result is the one sort_custom
# gives; it's just reached much faster on big maps, where sort_custom calls a
# script function millions of times (most of a 1,000,000-note map's loading):
#  - already in order with no two at the same time: nothing to do (one pass
#    to find out, or none when the caller says so with `state`),
#  - whole-number times: the engine's own sort on one number per note, made
#    of its time and its place in the list, then the notes are put in that
#    order,
#  - notes at the very same time: with `xy_text` (notes [x, y, time] whose
#    comparer puts them in the order of their text, "[x, y, time]") and x and
#    y both whole numbers from 0 to 9, that order is x then y, so it goes into
#    the number too; otherwise each such little group is sorted with `cmp`.
# state: -1 not known, 0 in order and no two at the same time, 1 in order with
# some at the same time, 2 out of order.
const _SORT_PLACE_BITS := 22
const BigNotes = preload("res://scripts/content/game/BigNotes.gd")
const BIG_NOTES := 20000 # from here on the bulk ways (BigNotes.gd) are worth it
static func _big(n: int) -> bool:
	# ("bignotes_off": the plain loops on purpose, to compare the two)
	return n >= BIG_NOTES and not Engine.has_meta("bignotes_off")
static func sort_timed(arr: Array, k: int, obj: Object, cmp: String, state: int = -1, xy_text: bool = false) -> void:
	var n := arr.size()
	if n < 2:
		return
	if state == -1:
		state = 0
		var prev = arr[0][k]
		for i in range(1, n):
			var v = arr[i][k]
			if v < prev:
				state = 2
				break
			if v == prev:
				state = 1
			prev = v
	if state == 0:
		return
	var ties_done := false
	if n <= 4194304 and (state == 2 or xy_text):
		# one whole number per note: time, then (xy_text) x and y, then its place
		var keys := []
		keys.resize(n)
		var ok := true
		var digits := xy_text
		if digits:
			for i in range(n):
				var e: Array = arr[i]
				var v = e[k]
				if typeof(v) != TYPE_INT or v < 0 or v > 4294967295 or e.size() != 3:
					ok = false
					break
				var x = e[0]
				var y = e[1]
				# ("0" to "9" as text: whole, not negative, and not the "-0" a
				# float can be, which pow tells apart)
				if x < 0 or x > 9 or y < 0 or y > 9 or x != floor(x) or y != floor(y) or (x == 0 and pow(float(x), -1.0) < 0.0) or (y == 0 and pow(float(y), -1.0) < 0.0):
					digits = false
					break
				keys[i] = ((v * 100 + int(x) * 10 + int(y)) << _SORT_PLACE_BITS) | i
		if ok and not digits and state == 2:
			for i in range(n):
				var v = arr[i][k]
				if typeof(v) != TYPE_INT or v < 0 or v > 1099511627775:
					ok = false
					break
				keys[i] = (v << _SORT_PLACE_BITS) | i
		if ok and (digits or state == 2):
			keys.sort()
			var out := []
			out.resize(n)
			for i in range(n):
				out[i] = arr[keys[i] & 4194303]
			arr.clear()
			arr.append_array(out) # (the same Array, as sort_custom leaves it)
			ties_done = digits
		elif state == 2:
			arr.sort_custom(obj, cmp) # (times with fractions: as before)
			return
	elif state == 2:
		arr.sort_custom(obj, cmp)
		return
	if ties_done:
		return
	if xy_text and _big(n) and BigNotes.order_ties_by_text(arr, k):
		return # (notes at the same time in their texts' order: the texts made in bulk)
	var run_start := 0
	var prev_t = arr[0][k]
	for i in range(1, n + 1):
		if i < n and arr[i][k] == prev_t:
			continue
		var count: int = i - run_start
		if count == 2:
			if obj.call(cmp, arr[run_start + 1], arr[run_start]):
				var first = arr[run_start]
				arr[run_start] = arr[run_start + 1]
				arr[run_start + 1] = first
		elif count > 2:
			var sub: Array = arr.slice(run_start, i - 1)
			sub.sort_custom(obj, cmp)
			for j in range(count):
				arr[run_start + j] = sub[j]
		if i < n:
			run_start = i
			prev_t = arr[i][k]

func _marker_time_sort(a, b):
	return a[0] < b[0]

func notesort(a, b):
	if a[2] == b[2]:
		if a[1] == b[1]: return a[0] < b[0]
		return a[1] < b[1]
	return a[2] < b[2]

func markersort(a, b):
	if a[-1] == b[-1]:
		return String(a) < String(b)
	return a[-1] < b[-1]

func read_notes() -> Array:
	if songType == Globals.MAP_TXT:
		discard_notes()
	if notes.size() == 0:
		if (songType == Globals.MAP_RAW or songType == Globals.MAP_TXT):
			if songType == Globals.MAP_TXT:
				print("Reading: TXT")
				loadFromFile(initFile)
			else: print("Reading: RAW")
			loadRawData(rawData)
			print(notes.size())
			sort_timed(notes, 2, self, "notesort")
			markers.ssp_note = notes
			return notes
		elif songType == Globals.MAP_VULNUS:
			print("Reading: VULNUS")
			var file = File.new()
			file.open(filePath, File.READ)

			var json = file.get_as_text()
			file.close()
			var parsed = parse_json(json)
			var data: Dictionary = parsed if parsed is Dictionary else {} # broken JSON: no notes

			var n: Array = data.get("_notes", []) if data.get("_notes") is Array else []

			loadVulnusNoteArray(n)
			sort_timed(notes, 2, self, "notesort")
			markers.ssp_note = notes
			return notes
		elif songType == Globals.MAP_SSPM:
			var file: File = File.new()
			var err = file.open(filePath, File.READ)
			if err != OK:
				print("error opening file")
				return []

			file.seek(8)
			file.get_line()
			file.get_line()
			file.get_line()
			file.seek(file.get_position() + 4)
			note_count = file.get_32()
			file.seek(file.get_position() + 1)
			# Each note is at least 7 bytes; a bigger count means a broken file.
			if note_count < 0 or note_count * 7 > file.get_len():
				print("broken sspm (note count) ", filePath)
				file.close()
				return []

			var ct = file.get_8()
			if ct == 1:
				file.seek(file.get_position() + 6)
				var clen = file.get_64()
				file.seek(file.get_position() + clen)
			elif ct == 2:
				var clen = file.get_64()
				file.seek(file.get_position() + clen)

			if file.get_8() != 1:
				print("no music?")


			else:
				file.seek(file.get_position() + file.get_64() + 8)


			for i in range(note_count):
				if file.eof_reached():
					break
				var n = [0, 0, -1]
				n[2] = file.get_32()
				if file.get_8() == 1:

					n[0] = file.get_float()
					n[1] = file.get_float()
				else:

					n[0] = float(file.get_8())
					n[1] = float(file.get_8())
				notes.append(n)
			sort_timed(notes, 2, self, "notesort")

			file.close()
		elif songType == Globals.MAP_SSPM2:
			var markers = read_markers()
			notes = markers.get("ssp_note", [])
			return notes

	markers.ssp_note = notes
	return notes

# the chart's fingerprint (ranked maps: the server checks it). Worked out once
# per song (on the loading screen) and kept: it was built note by note on the
# main thread up to three times in a song's first seconds, a stall on Quest.
# Same text as before: every note, each followed by ";".
var _chart_hash := ""
var _chart_hash_notes = null
var _hash_thread: Thread = null
var _hash_thread_notes = null

static func _chart_hash_text(notes_arr: Array) -> String:
	if _big(notes_arr.size()):
		# (the same text, made the quick way for the kind of notes these are)
		var quick: String = BigNotes.chart_text_digits(notes_arr)
		return (quick if quick != "" else BigNotes.chart_text(notes_arr)).sha256_text()
	var parts := PoolStringArray()
	for n in notes_arr:
		parts.append(String(n))
	var s := ""
	if parts.size() > 0:
		s = parts.join(";") + ";"
	return s.sha256_text()

# The fingerprint started on the loading screen. On a big map it's worked out
# on a thread of its own (a second or more of the load otherwise) and is
# waited for only by whoever asks for it before it's done; small maps and
# builds without threads work it out right here, as before.
func start_chart_hash():
	var notes_arr = read_notes()
	if (_chart_hash != "" and _chart_hash_notes == notes_arr) or _hash_thread != null:
		return
	# Worked out right here now, also for big maps. It used to go on a thread
	# for those, but a thread making texts slows the main thread's own loops
	# over the notes (getting them ready to play) by more than the fingerprint
	# takes: the load was longer with the thread than without. And the
	# fingerprint itself is several times quicker than it was (BigNotes.gd).
	if true:
		compute_chart_hash()
		return
	_hash_thread_notes = notes_arr
	_hash_thread = Thread.new()
	# (its own copy of the list: the song may put the list itself in order
	# meanwhile; the notes in it are never changed)
	if _hash_thread.start(self, "_chart_hash_job", notes_arr.duplicate()) != OK:
		_hash_thread = null
		compute_chart_hash()

func _chart_hash_job(notes_copy: Array) -> String:
	return _chart_hash_text(notes_copy)

func _finish_chart_hash_thread():
	if _hash_thread == null:
		return
	var h = _hash_thread.wait_to_finish()
	_hash_thread = null
	if h is String and h != "":
		_chart_hash = h
		_chart_hash_notes = _hash_thread_notes
	_hash_thread_notes = null

func compute_chart_hash() -> String:
	_finish_chart_hash_thread()
	var notes_arr = read_notes()
	if _chart_hash != "" and _chart_hash_notes == notes_arr:
		return _chart_hash
	_chart_hash = _chart_hash_text(notes_arr)
	_chart_hash_notes = notes_arr
	return _chart_hash

func read_markers() -> Dictionary:
	if songType == Globals.MAP_SSPM2:
		markers = {}

		var mt_name: Array = []
		mt_name.resize(marker_types.size())

		var mt_type: Array = []
		mt_type.resize(marker_types.size())

		var mt_size: Array = []
		mt_size.resize(marker_types.size())

		for i in range(marker_types.size()):
			var mt: Array = marker_types[i]
			mt_name[i] = mt[0]
			mt_size[i] = 0
			markers[mt[0]] = []

			var mtt = []
			mtt.resize(mt.size() - 1)
			mt_type[i] = mtt
			for j in range(1, mt.size()):
				# (as a whole number: the saved map list gives these back as
				# 7.0 and 1.0, which the reader below didn't take for 7 and 1.
				# It then skipped a marker's value, and every note stored after
				# that marker in the file was lost: a map with a tempo marker
				# played with a part missing from the game's second start on)
				mtt[j - 1] = int(mt[j])

				if int(mt[j]) == DT_POSITION:
					mt_size[i] += 2
				else:
					mt_size[i] += 1

		var file: File = File.new()
		var err = file.open(filePath, File.READ)
		if err != OK:
			print("error opening file")
			return markers

		file.seek(112)
		var marker_pos = file.get_64()
		var marker_len = file.get_64()
		if marker_pos < 0 or marker_pos >= file.get_len() or marker_count < 0 or marker_count * 5 > file.get_len():
			print("broken sspm2 (markers) ", filePath)
			file.close()
			return markers
		file.seek(marker_pos)

		# Markers made of plain numbers and positions (every map's notes) are
		# read from the whole block at once; anything else (texts, lists) the
		# old way, value by value from the file.
		var simple := true
		for mtt in mt_type:
			for t in mtt:
				if not (t in [DT_INT_8, DT_INT_16, DT_INT_32, DT_INT_64, DT_FLOAT_32, DT_FLOAT_64, DT_POSITION]):
					simple = false
		var states := {} # list name -> its order as read (sort_timed's state)
		if simple:
			_read_markers_fast(file, marker_pos, marker_len, mt_name, mt_type, mt_size, states)
		else:
			_read_markers_slow(file, mt_name, mt_type, mt_size)
		file.close()

		for mi in range(mt_name.size()):
			# (notes: markersort puts the ones at the same time in their text's
			# order, see sort_timed's xy_text)
			var is_notes: bool = mt_type[mi].size() == 1 and mt_type[mi][0] == DT_POSITION
			sort_timed(markers[mt_name[mi]], -1, self, "markersort", int(states.get(mt_name[mi], -1)), is_notes)
		return markers
	else:
		markers = {
			ssp_note = read_notes()
		}
		marker_types = [
			["ssp_note", DT_POSITION]
		]
		return markers

# the markers one value at a time (as they were always read)
func _read_markers_slow(file: File, mt_name: Array, mt_type: Array, mt_size: Array):
	if true:
		for i in range(marker_count):
			if file.eof_reached():
				break
			var m: Array = []
			var ms = file.get_32()

			var type_id = file.get_8()
			if type_id >= mt_name.size():
				print("broken sspm2 (marker type) ", filePath)
				break
			var name: String = mt_name[type_id]
			var data: Array = mt_type[type_id]
			m.resize(mt_size[type_id] + 1)


			var offset = 0
			offset = 0
			m[mt_size[type_id]] = ms

			for ti in range(data.size()):
				var v = read_data_type(
					file,
					true,
					false,
					data[ti]
				)

				if data[ti] == DT_POSITION:
					m[ti + offset] = v.x
					offset += 1
					m[ti + offset] = v.y
				else:
					m[ti + offset] = v

			markers[name].append(m)

# The markers from the block read in one piece (a StreamPeerBuffer over its
# bytes): the same values in the same types as the reader above gives, without
# a file call and a function call per value.
func _read_markers_fast(file: File, pos: int, length: int, mt_name: Array, mt_type: Array, mt_size: Array, states: Dictionary):
	var left: int = file.get_len() - pos
	if length <= 0 or length > left:
		length = left
	var bytes: PoolByteArray = file.get_buffer(length)
	# a map of notes only (nearly every one) with a great many of them, all
	# stored the same way: the bytes turned into numbers in bulk (BigNotes.gd)
	if mt_name.size() == 1 and mt_type[0].size() == 1 and mt_type[0][0] == DT_POSITION and _big(marker_count):
		var got: Array = BigNotes.decode(bytes, marker_count)
		if got.size() == 2:
			markers[mt_name[0]] = got[0]
			# (-1: already in the final order, nothing left to sort)
			states[mt_name[0]] = 0 if got[1] == -1 else got[1]
			return
	var sp := StreamPeerBuffer.new()
	sp.data_array = bytes
	var end: int = sp.get_size()
	var ntypes: int = mt_name.size()
	var lists := []
	var only_pos := [] # this type is one position and nothing else (notes)
	var prev := []
	var st := []
	for t in range(ntypes):
		lists.append(markers[mt_name[t]])
		only_pos.append(mt_type[t].size() == 1 and mt_type[t][0] == DT_POSITION)
		prev.append(-1)
		st.append(0)
	for _i in range(marker_count):
		if sp.get_position() + 5 > end:
			break
		var ms: int = sp.get_u32()
		var type_id: int = sp.get_u8()
		if type_id >= ntypes:
			print("broken sspm2 (marker type) ", filePath)
			break
		if ms <= prev[type_id] and st[type_id] != 2:
			st[type_id] = 2 if ms < prev[type_id] else 1
		prev[type_id] = ms
		if only_pos[type_id]:
			var kind: int = sp.get_u8()
			if kind == 0:
				lists[type_id].append([float(sp.get_u8()), float(sp.get_u8()), ms])
			elif kind == 1:
				lists[type_id].append([sp.get_float(), sp.get_float(), ms])
			else:
				lists[type_id].append([5.0, 3.0, ms])
			continue
		var data: Array = mt_type[type_id]
		var m: Array = []
		m.resize(mt_size[type_id] + 1)
		m[mt_size[type_id]] = ms
		var at := 0
		for ti in range(data.size()):
			match data[ti]:
				DT_INT_8:
					m[at] = sp.get_u8()
				DT_INT_16:
					m[at] = sp.get_u16()
				DT_INT_32:
					m[at] = sp.get_u32()
				DT_INT_64:
					m[at] = sp.get_64()
				DT_FLOAT_32:
					m[at] = sp.get_float()
				DT_FLOAT_64:
					m[at] = sp.get_double()
				DT_POSITION:
					var kind: int = sp.get_u8()
					if kind == 0:
						m[at] = float(sp.get_u8())
						at += 1
						m[at] = float(sp.get_u8())
					elif kind == 1:
						m[at] = sp.get_float()
						at += 1
						m[at] = sp.get_float()
					else:
						m[at] = 5.0
						at += 1
						m[at] = 3.0
			at += 1
		lists[type_id].append(m)
	for t in range(ntypes):
		states[mt_name[t]] = st[t]

func discard_notes():
	if songType != Globals.MAP_RAW:
		markers = {}
		notes = []
		rawData = ""

func change_difficulty(to: int):
	if songType == Globals.MAP_SSPM:
		if Globals.difficulty_names.get(to, null) == null:
			print("invalid difficulty")
			return ERR_INVALID_PARAMETER

		var file: File = File.new()
		var err = file.open(filePath, File.READ_WRITE)
		if err != OK:
			print("file open failed: ", err)
			return err

		if file.get_buffer(4) != PoolByteArray([83, 83, 43, 109]):
			print("invalid sspm file")
			return ERR_INVALID_DATA

		if file.get_16() != 1 or file.get_16() != 0:
			print("invalid version or reserved header")
			return ERR_INVALID_DECLARATION

		file.get_line()
		file.get_line()
		file.get_line()
		file.seek(file.get_position() + 8)

		difficulty = to
		file.store_8(difficulty + 1)
		file.close()
		Rhythia.update_map_cache_entry(self) # (else the old difficulty comes back next launch)
		return OK

	elif songType == Globals.MAP_SSPM2:
		if Globals.difficulty_names.get(to, null) == null:
			print("invalid difficulty")
			return ERR_INVALID_PARAMETER

		var file: File = File.new()
		var err = file.open(filePath, File.READ_WRITE)
		if err != OK:
			print("file open failed: ", err)
			return err

		if file.get_buffer(4) != PoolByteArray([83, 83, 43, 109]):
			print("invalid sspm file")
			return ERR_INVALID_DATA

		if file.get_16() != 2 or file.get_32() != 0:
			print("invalid version or reserved header")
			return ERR_INVALID_DECLARATION

		file.seek(42)
		difficulty = to
		file.store_8(difficulty + 1)
		file.close()
		Rhythia.update_map_cache_entry(self) # (else the old difficulty comes back next launch)
		return OK

	else:
		print("tried to change difficulty of a non .sspm map")
		return ERR_UNAVAILABLE

func convert_to_sspm_v1():
	var file: File = File.new()
	var dir: Directory = Directory.new()

	var path: String = Globals.p("user://maps/%s.sspm") % id
	if not dir.dir_exists(Globals.p("user://maps")): dir.make_dir(Globals.p("user://maps"))
	if file.file_exists(path): return "File already exists!"

	var err = file.open(path, File.WRITE)
	if err != OK: return "file.open errored - code " + String(err)


	file.store_buffer(PoolByteArray([83, 83, 43, 109]))
	file.store_16(1)
	file.store_16(0)


	file.store_line(id)
	file.store_line(name)
	file.store_line(creator)


	var notes: Array = read_notes()
	note_count = notes.size()
	if notes.size() != 0:
		last_ms = notes[notes.size() - 1][2]
	else: last_ms = 0
	file.store_32(last_ms)
	file.store_32(note_count)
	file.store_8(difficulty + 1)

	var file2: File = File.new()

	if has_cover and cover and (cover.get_height() + cover.get_width()) >= 9:
		file.store_8(2)
		var data: PoolByteArray = cover_gif if cover_gif.size() > 0 else cover.get_data().save_png_to_buffer()
		file.store_64(data.size())
		file.store_buffer(data)
	else: file.store_8(0)


	var musicBuffer = get_music_buffer()
	if not musicBuffer:
		file.store_8(0)
	else:
		file.store_8(1)
		file2.close()
		file.store_64(musicBuffer.size())
		file.store_buffer(musicBuffer)


	for n in notes:
		file.store_32(floor(n[2]))
		if floor(n[0]) != n[0] or floor(n[1]) != n[1]:
			file.store_8(1)
			file.store_float(n[0])
			file.store_float(n[1])
		else:
			file.store_8(0)
			file.store_8(n[0])
			file.store_8(n[1])

	file.close()
	converted = true
	return "Converted!"

# A difficulty the game knows (others hid the map from the list): else unknown.
static func _known_difficulty(d) -> int:
	if d == null:
		return Globals.DIFF_UNKNOWN
	var v := int(d)
	return v if v >= Globals.DIFF_UNKNOWN and v <= Globals.DIFF_AMOGUS else Globals.DIFF_UNKNOWN

func check_if_modded():

	return false

func auto_data_type(value) -> int:
	if typeof(value) == TYPE_INT:
		if value < 0: return DT_FLOAT_64
		elif value < 2 ^ 8: return DT_INT_8
		elif value < 2 ^ 16: return DT_INT_16
		elif value < 2 ^ 32: return DT_INT_32
		else: return DT_INT_64

	elif typeof(value) == TYPE_REAL:
		return DT_FLOAT_64

	elif typeof(value) == TYPE_STRING:
		if value.to_utf8().size() < 2 ^ 16: return DT_STRING
		else: return DT_STRING_LONG

	elif typeof(value) == TYPE_RAW_ARRAY:
		if value.size() < 2 ^ 16: return DT_BUFFER
		else: return DT_BUFFER_LONG

	elif typeof(value) == TYPE_VECTOR2:
		return DT_POSITION

	elif typeof(value) == TYPE_ARRAY:
		return DT_ARRAY

	return DT_UNKNOWN

func store_data_type(file: File, type: int, value, skip_type: bool = false, array_type: int = DT_UNKNOWN, skip_array_type: bool = true):
	match type:
		DT_INT_8:
			if not skip_type:
				file.store_8(type)
			file.store_8(value)
		DT_INT_16:
			if not skip_type:
				file.store_8(type)
			file.store_16(value)
		DT_INT_32:
			if not skip_type:
				file.store_8(type)
			file.store_32(value)
		DT_INT_64:
			if not skip_type:
				file.store_8(type)
			file.store_64(value)
		DT_FLOAT_32:
			if not skip_type:
				file.store_8(type)
			file.store_float(value)
		DT_FLOAT_64:
			if not skip_type:
				file.store_8(type)
			file.store_real(value)
		DT_POSITION:
			if not skip_type: file.store_8(type)
			if floor(abs(value.x)) == value.x and floor(abs(value.y)) == value.y and value.x < 256 and value.y < 256:
				file.store_8(0)
				file.store_8(value.x)
				file.store_8(value.y)
			else:
				file.store_8(1)
				file.store_float(value.x)
				file.store_float(value.y)
		DT_BUFFER:
			if not skip_type:
				file.store_8(type)
			file.store_16(value.size())
			file.store_buffer(value)
		DT_STRING:
			if not skip_type: file.store_8(type)
			var buf: PoolByteArray = value.to_utf8()
			file.store_16(buf.size())
			file.store_buffer(buf)
		DT_BUFFER_LONG:
			if not skip_type:
				file.store_8(type)
			file.store_32(value.size())
			file.store_buffer(value)
		DT_STRING_LONG:
			if not skip_type:
				file.store_8(type)
			var buf: PoolByteArray = value.to_utf8()
			file.store_32(buf.size())
			file.store_buffer(buf)
		DT_ARRAY:
			if not skip_type:
				file.store_8(type)
			if not skip_array_type:
				file.store_8(array_type)
			var p = file.get_position()
			file.store_32(0)
			file.store_16(value.size())
			for v in value:
				store_data_type(file, array_type, v, true)

func _is_valid_utf8(buf: PoolByteArray) -> bool:
	var i = 0
	var n = buf.size()
	while i < n:
		var b = buf[i]
		var extra = 0
		if b & 128 == 0:
			extra = 0
		elif b & 224 == 192:
			extra = 1
		elif b & 240 == 224:
			extra = 2
		elif b & 248 == 240:
			extra = 3
		else:
			return false
		if i + extra >= n:
			return false
		for j in range(1, extra + 1):
			if buf[i + j] & 192 != 128:
				return false
		i += extra + 1
	return true

func _safe_string_from_utf8(buf: PoolByteArray) -> String:
	if _is_valid_utf8(buf):
		return buf.get_string_from_utf8()
	return buf.get_string_from_ascii()

# Keeps only small, readable custom data entries (drops junk from old caches).
static func _sanitize_custom_data(d) -> Dictionary:
	var out := {}
	if not (d is Dictionary):
		return out
	for k in d.keys():
		if out.size() >= 64: break
		if k is String and _is_plain_key(k) and _is_small_value(d[k]):
			out[k] = d[k]
	return out

static func _is_plain_key(k: String) -> bool:
	if k == "" or k.length() > 64:
		return false
	for i in k.length():
		var c = k.ord_at(i)
		if c < 32 or c == 127:
			return false
	return true

static func _is_small_value(v) -> bool:
	match typeof(v):
		TYPE_STRING: return v.length() <= 256
		TYPE_INT, TYPE_REAL, TYPE_BOOL, TYPE_VECTOR2: return true
	return false

func read_data_type(
	file: File,
	skip_type: bool = false,
	skip_array_type: bool = false,
	type: int = DT_UNKNOWN,
	array_type: int = DT_UNKNOWN
):
	if not skip_type:
		type = file.get_8()

	match type:
		DT_INT_8:
			return file.get_8()

		DT_INT_16:
			return file.get_16()

		DT_INT_32:
			return file.get_32()

		DT_INT_64:
			return file.get_64()

		DT_FLOAT_32:
			return file.get_float()

		DT_FLOAT_64:
			return file.get_real()

		DT_POSITION:
			var value: Vector2 = Vector2(5, 3)
			var t = file.get_8()
			if t == 0:
				var x = file.get_8()
				var y = file.get_8()
				value = Vector2(x, y)
			elif t == 1:
				var x = file.get_float()
				var y = file.get_float()
				value = Vector2(x, y)
			else:

				assert(true)
			return value

		DT_BUFFER:
			var size = file.get_16()
			if size < 0 or file.get_position() + size > file.get_len():
				return PoolByteArray()
			return _safe_buf(file, size)

		DT_STRING:
			var size = file.get_16()
			if size < 0 or file.get_position() + size > file.get_len():
				return ""
			var buf = _safe_buf(file, size)
			return _safe_string_from_utf8(buf)

		DT_BUFFER_LONG:
			var size = file.get_32()
			if size < 0 or file.get_position() + size > file.get_len():
				return PoolByteArray()
			return _safe_buf(file, size)

		DT_STRING_LONG:
			var size = file.get_32()
			if size < 0 or file.get_position() + size > file.get_len():
				return ""
			var buf = _safe_buf(file, size)
			return _safe_string_from_utf8(buf)

		DT_ARRAY:
			if not skip_array_type:
				array_type = file.get_8()

			var arr = []
			var size = file.get_16()
			if size < 0 or size > 65535:
				return arr
			arr.resize(size)
			for i in range(size):
				arr[i] = read_data_type(file, true, false, array_type)

			return arr

func convert_to_sspm(upgrade: bool = false):
	var file: File = File.new()
	var file2: File = File.new()
	var dir: Directory = Directory.new()

	var path: String = Globals.p("user://maps/%s.sspm") % id
	if not dir.dir_exists(Globals.p("user://maps")): dir.make_dir(Globals.p("user://maps"))

	var oldPath = filePath
	if upgrade:
		if songType == Globals.MAP_SSPM or songType == Globals.MAP_SSPM2:
			var res = dir.copy(filePath, Globals.p("user://upgrade_temp.sspm"))
			if res != OK:
				return "copy failed - err %s" % res
			path = filePath
			filePath = Globals.p("user://upgrade_temp.sspm")
	elif file.file_exists(path):
		return "File already exists!"

	var err: int
	var markers = read_markers()

	var cover_bytes: PoolByteArray = _cover_bytes_for_convert()
	var map_has_cover: bool = cover_bytes.size() > 0

	var map_has_music: bool = false
	var music_buffer = get_music_buffer() # null for a map without music (typed, that stopped the conversion here)
	var music_buffer_length: int = 0


	if music_buffer:
		map_has_music = true
		music_buffer_length = music_buffer.size()

	var author_regex = RegEx.new()
	author_regex.compile("(?:^|\\g'2')(.*?)(?=$|\\g'2')(?(DEFINE)([,\\s]*(?>(?<=[,\\s])&(?=\\s)|(?<=[,\\s])and(?=\\s)|\\+)\\s*|,\\s*+))")
	var author_matches = author_regex.search_all(creator)
	var authors = []
	for m in author_matches:
		authors.append(m.get_string(1))

	read_markers()

	# Write to a temporary file and only swap it in once it's complete, so a
	# crash or error part-way can never leave a map without its notes.
	var part_path: String = path + ".part"
	err = file.open(part_path, File.WRITE_READ)
	if err != OK: return "file.open errored - code " + String(err)





	file.store_buffer(PoolByteArray([83, 83, 43, 109]))
	file.store_16(2)
	file.store_buffer(PoolByteArray([0, 0, 0, 0]))



	file.store_buffer(PoolByteArray([
		0, 0, 0, 0, 0,
		0, 0, 0, 0, 0,
		0, 0, 0, 0, 0,
		0, 0, 0, 0, 0,
	]))


	file.store_32(last_ms)


	file.store_32(note_count)

	var marker_count: int = 0
	for array in read_markers().values():
		marker_count += array.size()


	file.store_32(marker_count)


	file.store_8(difficulty + 1)


	file.store_16(rating)


	file.store_8(int(map_has_music))

	file.store_8(int(map_has_cover))

	file.store_8(0)




	var point_cdb = file.get_position()
	print("cdb: %s" % String(point_cdb))


	file.store_64(0)


	file.store_64(0)

	var point_ab = file.get_position()
	print("ab: %s" % String(point_ab))


	file.store_64(0)


	file.store_64(0)


	var point_cb = file.get_position()
	print("cb: %s" % String(point_cb))


	file.store_64(0)


	file.store_64(0)

	var point_mdb = file.get_position()
	print("mdb: %s" % String(point_mdb))


	file.store_64(0)


	file.store_64(0)

	var point_mb = file.get_position()
	print("mb: %s" % String(point_mb))


	file.store_64(0)


	file.store_64(0)


	var start: int = file.get_position()


	var buf: PoolByteArray = id.to_utf8()
	file.store_16(buf.size())
	file.store_buffer(buf)


	buf = name.to_utf8()
	file.store_16(buf.size())
	file.store_buffer(buf)


	buf = song.to_utf8()
	file.store_16(buf.size())
	file.store_buffer(buf)


	file.store_16(authors.size())
	for n in authors:
		buf = n.to_utf8()
		file.store_16(buf.size())
		file.store_buffer(buf)



	start = file.get_position()

	file.store_16(custom_data.size())

	for n in custom_data.keys():
		buf = n.to_utf8()
		file.store_16(buf.size())
		file.store_buffer(buf)
		var v = custom_data[n]
		var t = auto_data_type(v)
		var at = DT_UNKNOWN
		if t == DT_ARRAY and t.size() != 0:
			at = auto_data_type(t[0])
		store_data_type(file, t, v, false, at, false)


	var end = file.get_position()
	file.seek(point_cdb)
	file.store_64(start)
	file.store_64(end - start)
	file.seek(end)



	print(map_has_music)
	if map_has_music:
		start = file.get_position()
		file.store_buffer(music_buffer)
		end = file.get_position()

		file.seek(point_ab)
		print("music block:")
		print(start)
		print(end - start, ", should equal ", music_buffer_length)
		file.store_64(start)
		file.store_64(end - start)
		file.seek(end)


	print(map_has_cover)
	if map_has_cover:
		start = file.get_position()
		file.store_buffer(cover_bytes)
		end = file.get_position()

		file.seek(point_cb)
		file.store_64(start)
		file.store_64(end - start)
		file.seek(end)

	var marker_td: Dictionary = {}


	var markers_start = file.get_position()
	start = file.get_position()
	file.store_8(marker_types.size())
	for i in range(marker_types.size()):
		var t = marker_types[i]
		buf = t[0].to_utf8()
		file.store_16(buf.size())
		file.store_buffer(buf)
		file.store_8(t.size() - 1)


		marker_td[t[0]] = [i, []]
		for j in range(1, t.size()):
			marker_td[t[0]][1].append(t[j])
			file.store_8(t[j])
		file.store_8(0)

	end = file.get_position()

	file.seek(point_mdb)
	file.store_64(start)
	file.store_64(end - start)
	file.seek(end)


	var allmarkers = []

	# A map whose markers are its notes only (nearly every map): the notes are
	# in order already (read_markers sorts them), so they're written as they
	# are, as one block made in memory (BigNotes.gd), instead of being copied
	# one by one into a second list, sorted and written a number at a time.
	var notes_only: bool = markers.size() == 1 and marker_types.size() == 1 and marker_types[0].size() == 2 and marker_types[0][1] == DT_POSITION and markers.has(marker_types[0][0])
	if not notes_only:
		for t in markers.keys():
			for d in markers[t]:
				var ms = d[-1]
				var v = [ms, t, []]

				for i in range(d.size() - 1):
					v[2].append(d[i])

				allmarkers.append(v)

		# (by time. This asked for a comparer called "marker_sort", which doesn't
		# exist: every comparison failed, which took a long time on a big map and
		# left the markers in the file back to front.)
		allmarkers.sort_custom(self, "_marker_time_sort")

	start = file.get_position()
	if notes_only:
		# (in the order they're played in: by time, and notes at the same time
		# by their text, as read_markers leaves them. A file written like that
		# needs no sorting when it's opened.)
		var in_order: Array = markers[marker_types[0][0]].duplicate()
		sort_timed(in_order, -1, self, "markersort", -1, true)
		file.store_buffer(BigNotes.encode(in_order, marker_td[marker_types[0][0]][0]))
	for m in allmarkers:
		var ms = m[0]
		var type = marker_td[m[1]]
		var type_id = type[0]
		var type_data = type[1]

		file.store_32(floor(m[0]))
		file.store_8(type_id)

		var offset = 0
		for i in range(type_data.size()):
			var dt = type_data[i]
			var v = m[2][i + offset]

			if dt == DT_POSITION:
				offset += 1
				v = Vector2(v, m[2][i + offset])

			store_data_type(
				file,
				type_data[i],
				v,
				true
			)
	end = file.get_position()

	file.seek(point_mb)
	file.store_64(start)
	file.store_64(end - start)
	file.seek(end)

	file.seek(markers_start)
	var ctx = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA1)

	var hash_end: int = file.get_len()
	while file.get_position() < hash_end:
		var chunk: PoolByteArray = file.get_buffer(min(hash_chunk_size, hash_end - file.get_position()))
		if chunk.size() == 0:
			break
		ctx.update(chunk)

	marker_hash = ctx.finish()

	file.seek(10)
	file.store_buffer(marker_hash)
	file.close()

	if dir.file_exists(path) and dir.remove(path) != OK:
		dir.remove(part_path)
		return "Couldn't replace the old map file (is it in use?)"
	if dir.rename(part_path, path) != OK:
		return "Couldn't save the converted map"

	songType = Globals.MAP_SSPM2
	filePath = path
	dir.remove(Globals.p("user://upgrade_temp.sspm"))

	load_from_sspm(path)

	return "Converted!"

# The Map Browser saves another version of a map you already have (same map
# id inside the file) as "<map id>__rh<rhythia.com id>.sspm"; that file keeps
# its file name as its id so both versions can be installed.
func _version_id_from_path(path: String):
	if id == "":
		return
	var fn: String = path.get_file().get_basename()
	var safe: String = id.replace("/", "_").replace("\\", "_").replace(":", "_")
	if fn.begins_with(id + "__rh") or fn.begins_with(safe + "__rh"):
		id = fn

func load_from_sspm(path: String):
	is_online = false
	songType = Globals.MAP_SSPM
	filePath = path
	musicFile = path
	if path.begins_with("res://"):
		is_builtin = true
	var file: File = File.new()

	var err = file.open(path, File.READ)
	if err != OK: return "file.open errored - code " + String(err)


	if file.get_buffer(4) != PoolByteArray([83, 83, 43, 109]): return "File is not a valid .sspm (or header is borked)"

	var version: int = file.get_16()
	if version == 1:
		if file.get_16() != 0: return "Header reserved space is invalid (modded map?)"

		id = file.get_line()
		_version_id_from_path(path)
		name = file.get_line()
		song = name
		creator = file.get_line()


		last_ms = file.get_32()
		note_count = file.get_32()
		difficulty = _known_difficulty(file.get_8() - 1)


		cover_offset = file.get_position()
		var ct = file.get_8()
		if ct == 1 or ct == 2:

			if ct == 1:
				var h: int = file.get_16()
				var w: int = file.get_16()
				var mip: bool = bool(file.get_8())
				var format: int = file.get_8()
				var clen: int = file.get_64()
				var cbuf: PoolByteArray = _safe_buf(file, clen)

			elif ct == 2:
				var clen: int = file.get_64()
				var cbuf: PoolByteArray = _safe_buf(file, clen)





			has_cover = true

		if file.get_8() != 1:
			warning = "[sspm] Invalid music storage type!"
			is_broken = true
			file.close()
			return
		else:
			file.get_64()
			var buf: PoolByteArray = file.get_buffer(12)
			if Globals.audioLoader.get_format(buf) == "unknown":
				warning = "[sspm] Invalid music data!"
				is_broken = true
				file.close()
				return

		sspm_song_stored = true

		file.close()
		return self

	elif version == 2:
		songType = Globals.MAP_SSPM2
		if file.get_buffer(4) != PoolByteArray([0, 0, 0, 0]):
			return "Header reserved space is invalid"



		marker_hash = file.get_buffer(20)


		last_ms = file.get_32()


		note_count = file.get_32()


		marker_count = file.get_32()


		difficulty = _known_difficulty(file.get_8() - 1)


		rating = file.get_16()


		var map_has_music = bool(file.get_8())
		if not map_has_music:
			is_broken = true
		else:
			sspm_song_stored = true

		has_cover = bool(file.get_8())

		var mods_required = file.get_8()
		if mods_required and not check_if_modded():
			# (it used to be left out of the map list entirely)
			warning = "This map asks for mods, which Chromia doesn't have: it may not play exactly as its maker meant."




		var cdb_offset = file.get_64()


		var cdb_length = file.get_64()


		var ab_offset = file.get_64()


		var ab_length = file.get_64()


		var cb_offset = file.get_64()


		var cb_length = file.get_64()


		var mdb_offset = file.get_64()


		var mdb_length = file.get_64()


		var mb_offset = file.get_64()


		var mb_length = file.get_64()

		# A map file cut off part-way (e.g. the game closed while saving it)
		# has its notes missing; flag it instead of showing an empty map.
		var incomplete: bool = (note_count > 0 and (mb_length <= 0 or mb_offset <= 0 or mb_offset + mb_length > file.get_len()))



		id = _safe_string_from_utf8(file.get_buffer(file.get_16()))
		_version_id_from_path(path)


		name = _safe_string_from_utf8(file.get_buffer(file.get_16()))


		song = _safe_string_from_utf8(file.get_buffer(file.get_16()))


		var authors = []
		authors.resize(file.get_16())
		for i in range(authors.size()):
			authors[i] = _safe_string_from_utf8(file.get_buffer(file.get_16()))

		creator = ""
		for i in range(authors.size()):
			if i != 0:
				creator += " & "
			creator += authors[i]


		# Custom data (only "difficulty_name" is used). Some maps from newer
		# Rhythia versions store it in a format this reader doesn't know, which
		# used to produce ~100 KB of junk per map (slow loading, huge cache).
		# Stay inside the block and stop at the first thing that looks wrong.
		custom_data = {}
		var cdb_end: int = cdb_offset + cdb_length
		if cdb_offset > 0 and cdb_length > 2 and cdb_end <= file.get_len():
			file.seek(cdb_offset)
			var field_count = file.get_16()
			if field_count <= 64:
				for i in range(field_count):
					var klen = file.get_16()
					if klen <= 0 or klen > 64 or file.get_position() + klen > cdb_end:
						break
					var n = _safe_string_from_utf8(file.get_buffer(klen))
					if not _is_plain_key(n):
						break
					var v = read_data_type(file, false, false)
					if file.get_position() > cdb_end:
						break
					if _is_small_value(v):
						custom_data[n] = v




		cover_offset = cb_offset
		cover_length = cb_length











		file.seek(mdb_offset)
		marker_types = []
		var marker_type_count = file.get_8()
		marker_types.resize(marker_type_count)

		for i in range(marker_types.size()):
			var t = []
			marker_types[i] = t
			var buf = file.get_buffer(file.get_16())
			var name = _safe_string_from_utf8(buf)
			t.append(name)

			var typecount = file.get_8()


			for j in range(1, typecount + 1):
				var type = file.get_8()
				t.append(type)

			file.get_8()

		if incomplete:
			is_broken = true
			warning = "This map file is incomplete (its notes are missing). Import the map again to fix it."
		return self

	else:
		return "Unknown .sspm version (update your game?)"

func export_text(path: String):
	var txt = id + ","
	var notearr: Array = read_notes()
	if notearr.size() == 0:
		return "no notes"
	else:
		for n in read_notes():
			txt += "%s|%s|%s," % [2 - n[0], 2 - n[1], n[2]]

	var file: File = File.new()
	var err: int = file.open(path, File.WRITE)
	if err != OK: return "file.open errored - code " + String(err)
	file.store_string(txt.trim_suffix(","))
	file.close()
	return "OK"

func delete():
	if songType == Globals.MAP_SSPM or songType == Globals.MAP_SSPM2:
		var dir: Directory = Directory.new()
		var err = dir.remove(Globals.p(filePath))
		if err == OK:
			songType = -1
			difficulty = -1
			is_broken = true
			name = ""
			song = ""
			creator = ""
			Rhythia.registry_song.check_and_remove_id(id)
			id = "!DELETED"

			filePath = ""
			musicFile = ""
			initFile = ""
			Rhythia.emit_signal("selected_song_changed")
			Rhythia.emit_signal("favorite_songs_changed")
		else:
			Globals.notify(Globals.NOTIFY_ERROR, "Failed to delete map (error code %s)" % err, "Error")


func _init(idI: String = "SOMETHING IS VERY BROKEN", nameI: String = "SOMETHING IS VERY BROKEN", creatorI: String = "Unknown"):
	id = idI
	name = nameI
	song = nameI
	creator = creatorI

func _cache_safe_float(value: float):
	if is_nan(value):
		return {"__t": "f", "v": "nan"}
	elif is_inf(value):
		return {"__t": "f", "v": ("inf" if value > 0 else "-inf")}
	else:
		return value

func _cache_safe_value(value):
	if value is float:
		return _cache_safe_float(value)
	elif value is Vector2:
		return {"__t": "v2", "x": _cache_safe_float(value.x), "y": _cache_safe_float(value.y)}
	elif value is PoolByteArray:
		return {"__t": "buf", "d": ("" if value.size() == 0 else Marshalls.raw_to_base64(value))}
	elif value is Array:
		var out = []
		for v in value:
			out.append(_cache_safe_value(v))
		return out
	elif value is Dictionary:
		var out = {}
		for k in value:
			out[k] = _cache_safe_value(value[k])
		return out
	else:
		return value

func _cache_restore_float(value):
	if value is Dictionary and value.get("__t") == "f":
		var s = value.get("v", "nan")
		if s == "inf": return INF
		elif s == "-inf": return -INF
		else: return NAN
	return value

func _cache_restore_value(value):
	if value is Dictionary:
		if value.get("__t") == "v2":
			return Vector2(_cache_restore_float(value.get("x", 0)), _cache_restore_float(value.get("y", 0)))
		elif value.get("__t") == "buf":
			return Marshalls.base64_to_raw(value.get("d", ""))
		elif value.get("__t") == "f":
			return _cache_restore_float(value)
		var out = {}
		for k in value:
			out[k] = _cache_restore_value(value[k])
		return out
	elif value is Array:
		var out = []
		for v in value:
			out.append(_cache_restore_value(v))
		return out
	else:
		return value

func load_from_cache(cache: Dictionary):
	songType = int(cache.get("version", 0))
	var path = cache.get("path")
	filePath = path
	musicFile = path
	sspm_song_stored = true
	id = cache.get("id")
	name = cache.get("name")
	song = cache.get("song")
	creator = cache.get("creator")
	difficulty = _known_difficulty(cache.get("difficulty"))
	var raw_cd = _cache_restore_value(cache.get("custom_data", {}))
	custom_data = _sanitize_custom_data(raw_cd)
	if raw_cd is Dictionary and raw_cd.size() != custom_data.size():
		Rhythia.map_cache_dirty = true # junk was removed; save a slimmer cache
	last_ms = cache.get("last_ms")
	note_count = cache.get("note_count")
	has_cover = cache.get("cover")
	if has_cover:
		cover_offset = cache.get("cover_offset")
		cover_length = cache.get("cover_length")
	if songType == Globals.MAP_SSPM2:
		marker_types = _whole_marker_types(cache.get("marker_types"))
		marker_count = int(cache.get("marker_count", 0))

# The marker types as they are in the map file: a name, then whole numbers.
# (The saved map list is JSON, which hands every number back with a decimal
# point.)
static func _whole_marker_types(types) -> Array:
	var out := []
	if not (types is Array):
		return out
	for t in types:
		if not (t is Array) or t.size() < 1:
			continue
		var one := [String(t[0])]
		for j in range(1, t.size()):
			one.append(int(t[j]))
		out.append(one)
	return out

func make_cache():
	var cache = {
		version = songType,
		path = filePath,
		id = id,
		name = name,
		song = song,
		creator = creator,
		difficulty = difficulty,
		custom_data = _cache_safe_value(_sanitize_custom_data(custom_data)),
		last_ms = last_ms,
		note_count = note_count,
		cover = has_cover
	}
	if has_cover:
		cache["cover_offset"] = cover_offset
		cache["cover_length"] = cover_length
	if songType == Globals.MAP_SSPM2:
		cache["marker_types"] = marker_types
		cache["marker_count"] = marker_count
	return cache
