extends Node

# Maps that stopped Rhythia Nightly (and other older clients) from opening.
#
# Some .sspm files (from map editors, not Chromia) have a "custom data" block
# that is missing (its position is 0) or in a format older clients don't know.
# Chromia checks and skips it (Song.load_from_sspm). Older clients read it
# without checking: they run on through the rest of the file taking what they
# find as names and sizes, ask for gigabytes, keep hundreds of megabytes of it,
# and can die before they've opened. They share the maps folder (DataFolder.gd,
# and StorageMove.gd leaves a link there), so moving the maps didn't help.
#
# So, where an old shared folder is there: each map such a client would run
# wild on gets an empty custom data block added at its end, and the header
# points to that. Nothing else in the file changes (its notes, sound and cover
# stay where they are), and where the old block was is kept behind the new one:
#   00 00  "ChromiaCDB1"  the header's old 16 bytes (position, length)
# Every start, on a thread, only for files not looked at before (or changed
# since): user://chromia/map_repair.json.

const OLD_NAME := "SoundSpacePlus"
const SEEN := "user://chromia/map_repair.json"
const VERSION := 1
const TAG := "ChromiaCDB1"
const CDB_AT := 48 # (0x30: the block's position, then its length, 8 bytes each)
const HEADER := 128
const MAX_OPS := 5000
const SETTLE_S := 60 # (a file just written may still be being written)

var _thread: Thread = null
var _args := {}
var _stop := false

# (Savia.gd, at startup)
static func start(parent: Node):
	if not (OS.has_feature("Windows") or OS.has_feature("X11") or OS.has_feature("OSX")) or OS.has_feature("editor"):
		return
	if not OS.can_use_threads():
		return
	var own: String = OS.get_user_data_dir()
	var old_root: String = own if own.get_file() == OLD_NAME else own.get_base_dir().plus_file(OLD_NAME)
	if not Directory.new().dir_exists(old_root.plus_file("maps")):
		return
	var n = load("res://scripts/MapRepair.gd").new()
	n.name = "MapRepair"
	n._args = {root = old_root, seen = Globals.p(SEEN), now = OS.get_unix_time()}
	parent.call_deferred("add_child", n) # (the game is still starting up)

func _ready():
	_thread = Thread.new()
	if _thread.start(self, "_job", _args) != OK:
		_thread = null
		queue_free()

func _process(_d):
	if _thread != null and not _thread.is_alive():
		var res = _thread.wait_to_finish()
		_thread = null
		if res is Dictionary and int(res.get("fixed", 0)) > 0:
			print("[map repair] %d of %d new map files repaired for older clients" % [int(res.fixed), int(res.looked)])
		queue_free()

func _exit_tree():
	_stop = true
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null

func _job(args) -> Dictionary:
	var seen := {}
	var f := File.new()
	if f.file_exists(args.seen) and f.open(args.seen, File.READ) == OK:
		var parsed = JSON.parse(f.get_as_text())
		f.close()
		if parsed.error == OK and parsed.result is Dictionary and int(parsed.result.get("v", 0)) == VERSION and parsed.result.get("files") is Dictionary:
			seen = parsed.result.files
	var list := []
	_list(String(args.root).plus_file("maps"), 0, list)
	# (the extra map folders it was given)
	if f.file_exists(String(args.root).plus_file("map_folders.txt")) and f.open(String(args.root).plus_file("map_folders.txt"), File.READ) == OK:
		for line in f.get_as_text().split("\n", false):
			var extra: String = line.strip_edges()
			if extra != "":
				_list(extra, 0, list)
		f.close()
	var now_seen := {}
	var looked := 0
	var fixed := 0
	for path in list:
		# (not while a map is played: thousands of files asked about and
		# opened, with the virus scanner behind each, is felt in a song)
		while Rhythia.in_map and not _stop:
			OS.delay_msec(250)
		if _stop:
			break
		var mt: int = f.get_modified_time(path)
		if int(seen.get(path, 0)) == mt:
			now_seen[path] = mt
			continue
		if int(args.now) - mt < SETTLE_S and int(args.now) >= mt:
			continue # (next time)
		looked += 1
		if repair(path):
			fixed += 1
			mt = f.get_modified_time(path)
		now_seen[path] = mt
	if _stop: # (what wasn't reached stays as it was)
		for path in seen:
			if not now_seen.has(path):
				now_seen[path] = seen[path]
	if fixed > 0:
		# (an older client's list of maps has the junk it read from these: it
		# makes a new one)
		var cache: String = String(args.root).plus_file("map_cache.json")
		var d := Directory.new()
		if String(args.root).get_file() == OLD_NAME and OS.get_user_data_dir() != String(args.root) and d.file_exists(cache):
			d.remove(cache)
	if looked > 0 or now_seen.size() != seen.size():
		Directory.new().make_dir_recursive(String(args.seen).get_base_dir())
		if f.open(args.seen, File.WRITE) == OK:
			f.store_string(JSON.print({v = VERSION, files = now_seen}))
			f.close()
	return {looked = looked, fixed = fixed}

func _list(path: String, depth: int, out: Array):
	var d := Directory.new()
	if d.open(path) != OK:
		return
	d.list_dir_begin(true, false)
	var name := d.get_next()
	while name != "" and not _stop:
		if d.current_is_dir():
			if depth < 5:
				_list(path.plus_file(name), depth + 1, out)
		elif name.to_lower().ends_with(".sspm"):
			out.append(path.plus_file(name))
		name = d.get_next()
	d.list_dir_end()

# -> true when the file was changed
static func repair(path: String) -> bool:
	var f := File.new()
	if f.open(path, File.READ) != OK:
		return false
	var size: int = f.get_len()
	if size < HEADER or f.get_buffer(4) != PoolByteArray([83, 83, 43, 109]) or f.get_16() != 2 or f.get_32() != 0:
		f.close()
		return false
	var bad: bool = runs_wild(f, size)
	f.seek(CDB_AT)
	var old: PoolByteArray = f.get_buffer(16)
	f.close()
	if not bad or old.size() != 16:
		return false
	if f.open(path, File.READ_WRITE) != OK:
		return false # (in use, or read-only)
	# the new block first: cut off before the header changes, the file is as good as it was
	f.seek_end(0)
	var at: int = f.get_position()
	if at != size:
		f.close()
		return false
	var tail := PoolByteArray([0, 0])
	tail.append_array(TAG.to_ascii())
	tail.append_array(old)
	f.store_buffer(tail)
	f.flush()
	if f.get_error() != OK or f.get_len() != size + tail.size():
		f.close()
		return false # (the drive is full)
	f.seek(CDB_AT)
	f.store_64(at)
	f.store_64(2)
	f.close()
	return true

# would a client that doesn't check read out of the custom data block?
static func runs_wild(f: File, size: int) -> bool:
	f.seek(CDB_AT)
	var at: int = f.get_64()
	var length: int = f.get_64()
	if at < HEADER or length < 2 or at > size - length:
		return true
	var end: int = at + length
	f.seek(at)
	var n: int = f.get_16()
	var ops := [0]
	for _i in range(n):
		if not _skip(f, f.get_16(), end):
			return true
		if not _value(f, f.get_8(), end, 0, ops):
			return true
	return f.get_position() > end

static func _skip(f: File, n: int, end: int) -> bool:
	var to: int = f.get_position() + n
	if to > end:
		return false
	f.seek(to)
	return true

# past one value, as older clients read it (a type they don't know: nothing)
static func _value(f: File, type: int, end: int, depth: int, ops: Array) -> bool:
	ops[0] += 1
	if ops[0] > MAX_OPS or depth > 8:
		return false
	match type:
		1: return _skip(f, 1, end)
		2: return _skip(f, 2, end)
		3, 5, 6: return _skip(f, 4, end) # (6, a double, they read as 4 bytes: get_real)
		4: return _skip(f, 8, end)
		7:
			var t: int = f.get_8()
			return _skip(f, 2 if t == 0 else 8 if t == 1 else 0, end)
		8, 9: return _skip(f, f.get_16(), end)
		10, 11: return _skip(f, f.get_32(), end)
		12:
			var sub: int = f.get_8()
			var n: int = f.get_16()
			for _i in range(n):
				if not _value(f, sub, end, depth + 1, ops):
					return false
	return f.get_position() <= end
