extends Reference

# Rhythia Nightly's folder ("SoundSpacePlus") put back as Nightly has it.
#
# Chromia used that folder too, before it had its own (DataFolder.gd), and left
# everything of its own in it: profiles, caches, skins, level and tree files...
# Worse, its saved map list (map_cache.json) has the same version number as
# Nightly's: Nightly took Chromia's entries as its own.
#
# So once, on a computer where Chromia has its own folder (and everything was
# copied into it): what only Chromia uses is moved out of SoundSpacePlus into
# user://chromia/old_folder. Moved, never deleted, and only names on the lists
# below: Nightly's own things, and anything else somebody put there, stay. Maps,
# replays, bests, colorsets, meshes, settings, favorites, sounds and pictures
# are where Nightly has them and stay. (The map files themselves: MapRepair.gd.)
# Something in use (Nightly or an older Chromia open) is tried again next start.
#
# Nightly's settings profiles are "Name.settings.json" in SoundSpacePlus itself.
# Chromia moved them into a "profiles" folder there, where Nightly doesn't look:
# they're copied back to where Nightly has them (Chromia has its own copies).

const DataFolder = preload("res://scripts/DataFolder.gd")
const OLD_NAME := "SoundSpacePlus"
const MARKER := "user://chromia/old_folder_clean.json"
const KEEP_DIR := "user://chromia/old_folder"
const VERSION := 2 # (1: test-nov30-793, without the settings profiles)
const TRIES := 5

const FOLDERS := [
	"badge_icons", "bg_layers", "borders", "cache", "caches", "chromia", "content_downloads", "editor", "hitsounds",
	"map_backups", "misssounds", "note_builder", "pack_update", "play_tracking", "profiles", "render", "savia", "score_history",
	"settings_backups", "skins", "soundsets", "spectate_cache", "spectate_cursors", "tools",
]
# (these, and these with something after a dot: "level.json.bak")
const FILES := [
	".mapdb_cache_0.json", ".mapdb_cache_1.json", ".mapdb_updated_0.txt", ".mapdb_updated_1.txt", ".sound_space_backup.json", ".spectate_backup.json", ".watch_only",
	"active_profile.txt", "ascend.json", "bg_layers.json", "furry_tree.json", "furry_tree.before_import.json", "furry_tree.before_sync.json",
	"github_maps.json", "hud_font.ttf", "hud_panel.png", "last_update.json", "level.json", "map_browser.json", "map_folders.json", "menu_style.json",
	"mesh_names.json", "pinned_settings.json", "rhythia_look.json", "rp_plays.json", "settings.before-channel-fix.json", "settings.json.before-sidetabs-fix",
	"settings_generator_applied.json", "spectate_view.txt", "stats.json", "ui_prefs.cfg", "update_channel.json", "update_snooze.json",
	"upgrade_tree.json", "upgrade_tree.before_import.json", "upgrade_tree.before_sync.json", "web_replay.sspre",
	"map_cache.json", # (Nightly makes its own again)
]

# what players make: added there after Chromia moved out (an older Chromia was
# still used), it's copied into Chromia's folder first, when it isn't there
const MADE := ["profiles", "skins", "borders", "hitsounds", "misssounds", "soundsets", "note_builder", "bg_layers", "editor"]
const LANGUAGES := 4 # (Nightly's: Chromia has a fifth, which Nightly has no text for)

# (Savia.gd, at startup, before anything is read from the linked folders)
static func run():
	if not (OS.has_feature("Windows") or OS.has_feature("X11") or OS.has_feature("OSX")) or OS.has_feature("editor"):
		return
	var own: String = OS.get_user_data_dir().replace("\\", "/")
	if own.get_file() == OLD_NAME:
		return # (a build still on the shared folder)
	var old: String = own.get_base_dir().plus_file(OLD_NAME)
	var d := Directory.new()
	var f := File.new()
	if not d.dir_exists(old) or not f.file_exists(own.plus_file(DataFolder.MARKER)):
		return # (Chromia was never in there)
	var tries := 0
	if f.file_exists(MARKER) and f.open(MARKER, File.READ) == OK:
		var p = JSON.parse(f.get_as_text())
		f.close()
		if p.error == OK and p.result is Dictionary and int(p.result.get("v", 0)) == VERSION:
			if bool(p.result.get("done", false)):
				return
			tries = int(p.result.get("tries", 0))
		elif p.error == OK and p.result is Dictionary and int(p.result.get("v", 0)) == 1 and bool(p.result.get("done", false)):
			_profiles(own.plus_file(KEEP_DIR.trim_prefix("user://")).plus_file("profiles"), old)
			p.result["v"] = VERSION
			if f.open(MARKER, File.WRITE) == OK:
				f.store_string(JSON.print(p.result))
				f.close()
			return
	var keep: String = own.plus_file(KEEP_DIR.trim_prefix("user://"))
	d.make_dir_recursive(keep)
	var moved_in := _moved_in_at(own)
	for name in MADE:
		if moved_in > 0 and d.dir_exists(old.plus_file(name)):
			_copy_newer(old.plus_file(name), own.plus_file(name), moved_in)
	_language(old, keep)
	_profiles(old.plus_file("profiles"), old)
	var moved := []
	var stuck := []
	for name in _ours(old):
		if name == "content_downloads":
			if _downloads(own, old, keep):
				moved.append(name)
			else:
				stuck.append(name)
		elif _move(old.plus_file(name), keep, name):
			moved.append(name)
		else:
			stuck.append(name)
	tries += 1
	if f.open(MARKER, File.WRITE) == OK:
		f.store_string(JSON.print({v = VERSION, done = stuck.empty() or tries >= TRIES, tries = tries, at = OS.get_unix_time(), from = old, moved = moved, stuck = stuck}))
		f.close()
	print("[old folder] %d of Chromia's own files and folders moved out of %s%s" % [moved.size(), OLD_NAME, (", in use: " + PoolStringArray(stuck).join(", ")) if not stuck.empty() else ""])

static func _ours(old: String) -> Array:
	var out := []
	var d := Directory.new()
	if d.open(old) != OK:
		return out
	d.list_dir_begin(true, false)
	var name := d.get_next()
	while name != "":
		if d.current_is_dir():
			if name in FOLDERS:
				out.append(name)
		else:
			for n in FILES:
				if name == n or name.begins_with(n + "."):
					out.append(name)
					break
		name = d.get_next()
	d.list_dir_end()
	return out

static func _moved_in_at(own: String) -> int:
	var f := File.new()
	if f.open(own.plus_file(DataFolder.MARKER), File.READ) != OK:
		return 0
	var lines: PoolStringArray = f.get_as_text().split("\n")
	f.close()
	return int(lines[1]) if lines.size() > 1 else 0

static func _copy_newer(from: String, to: String, since: int):
	var d := Directory.new()
	if d.open(from) != OK:
		return
	d.list_dir_begin(true, false)
	var name := d.get_next()
	while name != "":
		var src: String = from.plus_file(name)
		var dst: String = to.plus_file(name)
		if d.current_is_dir():
			_copy_newer(src, dst, since)
		elif not name.ends_with(".bak") and not name.ends_with(".tmp") and not File.new().file_exists(dst) and File.new().get_modified_time(src) > since:
			Directory.new().make_dir_recursive(to)
			d.copy(src, dst)
		name = d.get_next()
	d.list_dir_end()

# settings saved by Chromia with its fifth language, as Nightly can use them:
# English again (that one line). -> the text, "" when it needs no change
static func _with_language(text: String) -> String:
	var p = JSON.parse(text)
	if p.error != OK or not (p.result is Dictionary) or not (typeof(p.result.get("language")) in [TYPE_REAL, TYPE_INT]):
		return ""
	if int(p.result.language) >= 0 and int(p.result.language) < LANGUAGES:
		return ""
	var re := RegEx.new()
	re.compile("(\"language\"[ \t]*:[ \t]*)-?[0-9.]+")
	var fixed: String = re.sub(text, "${1}0")
	var q = JSON.parse(fixed)
	if q.error != OK or not (q.result is Dictionary) or q.result.size() != p.result.size() or int(q.result.get("language", -1)) != 0:
		return ""
	return fixed

static func _read(path: String) -> String:
	var f := File.new()
	if not f.file_exists(path) or f.open(path, File.READ) != OK:
		return ""
	var text: String = f.get_as_text()
	f.close()
	return text

static func _write(path: String, text: String):
	var f := File.new()
	if f.open(path, File.WRITE) == OK:
		f.store_string(text)
		f.close()

# Nightly's settings (the file as it was is kept)
static func _language(old: String, keep: String):
	var path: String = old.plus_file("settings.json")
	var fixed: String = _with_language(_read(path))
	if fixed != "" and Directory.new().copy(path, keep.plus_file("settings.json")) == OK:
		_write(path, fixed)

# Nightly's settings profiles back where it has them (never over one that's there)
static func _profiles(from: String, old: String):
	var d := Directory.new()
	if d.open(from) != OK:
		return
	d.list_dir_begin(true, false)
	var name := d.get_next()
	while name != "":
		if not d.current_is_dir() and name.ends_with(".settings.json") and not _there(old.plus_file(name)):
			var fixed: String = _with_language(_read(from.plus_file(name)))
			if fixed != "":
				_write(old.plus_file(name), fixed)
			else:
				d.copy(from.plus_file(name), old.plus_file(name))
		name = d.get_next()
	d.list_dir_end()

static func _there(path: String) -> bool:
	return Directory.new().dir_exists(path) or File.new().file_exists(path)

static func _move(from: String, keep: String, name: String) -> bool:
	var to: String = keep.plus_file(name)
	var k := 2
	while _there(to):
		to = keep.plus_file("%s (%d)" % [name, k])
		k += 1
	# (a rename: at once, and all or nothing)
	return Directory.new().rename(from, to) == OK

# The downloaded content: Chromia's folder has a link to the one here, or (moved
# to another drive, StorageMove.gd) both are links to where it is.
static func _downloads(own: String, old: String, keep: String) -> bool:
	var here: String = old.plus_file("content_downloads")
	var mine: String = own.plus_file("content_downloads")
	if File.new().file_exists(own.plus_file("chromia/storage.json")):
		# (only a link goes: a real folder with something in it is left alone)
		_unlink(here)
		return not Directory.new().dir_exists(here)
	if not Directory.new().dir_exists(mine):
		return Directory.new().rename(here, mine) == OK
	_unlink(mine)
	if Directory.new().dir_exists(mine):
		return _move(here, keep, "content_downloads") # (Chromia has a folder of its own)
	if Directory.new().rename(here, mine) == OK:
		return true
	DataFolder._link(mine, here) # (in use: linked again, as it was)
	return false

# takes a link away without touching what it points at; a real folder with
# something in it stays (neither of these removes one)
static func _unlink(path: String):
	var out := []
	if OS.has_feature("Windows"):
		OS.execute("cmd.exe", PoolStringArray(["/c", "rmdir", path.replace("/", "\\")]), true, out)
	else:
		OS.execute("unlink", PoolStringArray([path]), true, out)
