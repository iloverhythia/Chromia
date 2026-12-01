extends Node

# Text maps (Sound Space's "audioid,x|y|ms,..." .txt, the kind Roblox Sound
# Space games use) turned into a .sspm you can play. The song comes from an
# .mp3 / .ogg named after the map's file or its audio id (e.g. "1234567.mp3"
# for "rbxassetid://1234567"), dropped with it or kept in the same folder.
# If none is found, you're asked to pick it.

const SSQEMap = preload("res://scripts/editor/ssqe/SSQEMap.gd")
const F = preload("res://scripts/editor/ssqe/SSQEFormats.gd")

const AUDIO_EXTS := ["mp3", "ogg"]

var _waiting := [] # maps still waiting for their song (txt paths)

static func _read_text(path: String) -> String:
	var f := File.new()
	if f.open(path, File.READ) != OK:
		return ""
	var t := f.get_as_text()
	f.close()
	return t

static func _read_bytes(path: String) -> PoolByteArray:
	var f := File.new()
	if f.open(path, File.READ) != OK:
		return PoolByteArray()
	var b := f.get_buffer(f.get_len())
	f.close()
	return b

# the map in a .txt, or null when it isn't one (a colorset, notes, anything else)
static func read_map(path: String):
	var text := _read_text(path).strip_edges()
	if text.find("|") == -1 or text.find(",") == -1:
		return null
	var m = SSQEMap.new()
	if F.read_txt(m, text) != "" or m.notes.items.empty():
		return null
	var ini := path.get_basename() + ".ini"
	if File.new().file_exists(ini):
		F.read_ini(m, _read_text(ini))
	return m

static func is_map_file(path: String) -> bool:
	return path.get_extension().to_lower() == "txt" and read_map(path) != null

# "rbxassetid://123", "http://www.roblox.com/asset/?id=123", "123" -> "123"
static func audio_id(sound_id: String) -> String:
	var s := sound_id.strip_edges()
	var cut := max(s.find_last("="), s.find_last("/"))
	if cut != -1:
		s = s.substr(cut + 1)
	return s.strip_edges()

# the names the map's song may have (lower case, without the extension)
static func song_names(txt_path: String, m) -> Array:
	var names := [txt_path.get_file().get_basename().to_lower()]
	var sid := SSQEMap.ss(m.sound_id).strip_edges().to_lower()
	var aid := audio_id(sid)
	for n in [aid, sid, F.fix_id(sid)]:
		if n != "" and not names.has(n):
			names.append(n)
	return names

static func _matches(audio_path: String, names: Array) -> bool:
	var base := audio_path.get_file().get_basename().to_lower().strip_edges()
	if names.has(base):
		return true
	# (an id with the song's name after it: "1234567 - Song.mp3")
	for n in names:
		if n.is_valid_integer() and n.length() >= 5:
			var at := base.find(n)
			if at != -1:
				var before := base.substr(at - 1, 1) if at > 0 else " "
				var after := base.substr(at + n.length(), 1) if at + n.length() < base.length() else " "
				if not before.is_valid_integer() and not after.is_valid_integer():
					return true
	return false

# the song for a map: one of the audio files given with it, else one next to it
static func find_song(txt_path: String, m, audio_files: Array) -> String:
	var names := song_names(txt_path, m)
	for a in audio_files:
		if _matches(a, names):
			return a
	var dir := Directory.new()
	var folder := txt_path.get_base_dir()
	if dir.open(folder) == OK:
		dir.list_dir_begin(true, true)
		var f := dir.get_next()
		while f != "":
			if not dir.current_is_dir() and AUDIO_EXTS.has(f.get_extension().to_lower()) and _matches(f, names):
				dir.list_dir_end()
				return folder.plus_file(f)
			f = dir.get_next()
		dir.list_dir_end()
	return ""

# the map's name: the .ini's song name, else the file's name (or the song's, when
# the file is only named after the audio id)
static func map_title(txt_path: String, m, song_path: String) -> String:
	if SSQEMap.ss(m.props.songName).strip_edges() != "":
		return SSQEMap.ss(m.props.songName).strip_edges()
	var t := txt_path.get_file().get_basename()
	var s := song_path.get_file().get_basename()
	if (t.is_valid_integer() or t.to_lower() == audio_id(SSQEMap.ss(m.sound_id)).to_lower()) and s != "" and not s.is_valid_integer():
		return s
	return t

# Makes the .sspm in the maps folder and adds it to the game.
# Returns the song, or an error (String).
static func make_sspm(txt_path: String, song_path: String):
	var m = read_map(txt_path)
	if m == null:
		return "%s isn't a map." % txt_path.get_file()
	var audio := _read_bytes(song_path)
	if audio.size() < 4:
		return "Couldn't read the song %s." % song_path.get_file()
	var ogg := audio[0] == 0x4f and audio[1] == 0x67 and audio[2] == 0x67 and audio[3] == 0x53 # "OggS"
	var mp3 := (audio[0] == 0x49 and audio[1] == 0x44 and audio[2] == 0x33) or (audio[0] == 0xff and (audio[1] & 0xe0) == 0xe0)
	if not ogg and not mp3:
		return "%s isn't an .mp3 or .ogg song." % song_path.get_file()
	var title := map_title(txt_path, m, song_path)
	var id := F.fix_id(title)
	if id.replace("_", "") == "":
		id = "txt_" + txt_path.get_file().md5_text().substr(0, 8)
	var mappers := SSQEMap.ss(m.props.mappers).strip_edges()
	var data: PoolByteArray = F.write_sspm(m, {
		songId = id,
		mapName = title,
		mappers = mappers if mappers != "" else "Unknown",
		difficulty = SSQEMap.ss(m.props.difficulty) if SSQEMap.ss(m.props.difficulty) != "" else "N/A",
		customDifficulty = SSQEMap.ss(m.props.get("customDifficulty", "")),
	}, audio, PoolByteArray())

	var dir := Directory.new()
	var maps_dir: String = Globals.p("user://maps")
	if not dir.dir_exists(maps_dir):
		dir.make_dir_recursive(maps_dir)
	var dest: String = maps_dir.plus_file(id + ".sspm")
	var part: String = dest + ".part"
	var out := File.new()
	if out.open(part, File.WRITE) != OK:
		return "Couldn't save the map."
	out.store_buffer(data)
	out.close()
	Rhythia.registry_song.check_and_remove_id(id)
	if dir.file_exists(dest) and dir.remove(dest) != OK:
		dir.remove(part)
		return "Couldn't replace the old copy of this map (is it in use?)."
	if dir.rename(part, dest) != OK:
		return "Couldn't save the map."
	var song = Rhythia.registry_song.add_sspm_map(dest)
	if song == null:
		return "The map was made but couldn't be opened."
	return song

static func _helper(tree: SceneTree) -> Node:
	var n = tree.root.get_node_or_null("TxtMapImport")
	if n == null:
		n = load("res://scripts/content/TxtMapImport.gd").new()
		n.name = "TxtMapImport"
		tree.root.add_child(n)
	return n

# Imports text maps (with the songs given alongside). Maps whose song can't be
# found ask for it, one at a time. Returns the last song added (or null).
static func import_maps(tree: SceneTree, txt_files: Array, audio_files: Array):
	var last = null
	var missing := []
	var added := 0
	var unused := audio_files.duplicate()
	var pairs := []
	for t in txt_files:
		var m = read_map(t)
		if m == null:
			continue
		var song_path := find_song(t, m, unused)
		if song_path == "":
			missing.append(t)
			continue
		unused.erase(song_path)
		pairs.append([t, song_path])
	# (the one map left and the one song left go together, whatever their names)
	if missing.size() == 1 and unused.size() == 1:
		pairs.append([missing[0], unused[0]])
		missing.clear()
	for p in pairs:
		var res = make_sspm(p[0], p[1])
		if res is String:
			Globals.notify(Globals.NOTIFY_WARN, res, "Map Import Failed")
		else:
			last = res
			added += 1
	if added > 0:
		Globals.notify(Globals.NOTIFY_SUCCEED, "%d text map(s) turned into playable maps." % added, "Maps Imported")
	if not missing.empty():
		var h = _helper(tree)
		h._waiting += missing
		h._ask_next()
	return last

func _ask_next():
	if _waiting.empty():
		return
	var t: String = _waiting[0]
	var m = read_map(t)
	var names: Array = song_names(t, m) if m != null else []
	var hint := ""
	if names.size() > 1:
		hint = " (name it \"%s.mp3\" next to the map to skip this)" % names[1]
	Globals.notify(Globals.NOTIFY_INFO, "Pick the song for %s%s." % [t.get_file(), hint], "Text Map", 8)
	Globals.file_sel.open_file(self, "_on_song_picked", PoolStringArray(["*.mp3, *.ogg ; Songs"]), false, "user://")

func _on_song_picked(files):
	if _waiting.empty():
		return
	var t: String = _waiting.pop_front()
	var path := ""
	if typeof(files) == TYPE_STRING:
		path = files
	elif files.size() > 0:
		path = files[0]
	if path != "":
		var res = make_sspm(t, path)
		if res is String:
			Globals.notify(Globals.NOTIFY_WARN, res, "Map Import Failed")
		else:
			Globals.notify(Globals.NOTIFY_SUCCEED, "%s is ready to play." % res.name, "Map Imported")
			var list = Rhythia.menu_node("Main/Maps/MapRegistry/S/VBoxContainer")
			if list:
				list.refresh_songs()
	_ask_next()
