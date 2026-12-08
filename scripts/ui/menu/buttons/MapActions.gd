extends MenuButton

var sd = false

var options = []
var target
var current_sel: int
var copy_submenu = PopupMenu.new()
var difficulty_submenu = PopupMenu.new()
var export_submenu = PopupMenu.new()
const MapFile = preload("res://scripts/content/MapFile.gd")
const MapFolders = preload("res://scripts/MapFolders.gd")

















var audio_data: PoolByteArray

var _publish_status_song_id: String = ""
var _publish_status_published: bool = false
var _publishing: bool = false

func _get_lobby_manager():
	return get_node_or_null("/root/LobbyManager")

func _refresh_publish_item():
	if Rhythia.selected_song == null:
		return
	var map: Song = Rhythia.selected_song
	var eligible = not map.is_builtin and not map.is_online and not map.is_broken
	var already_published = _publish_status_song_id == map.id and _publish_status_published
	var i6: int = get_popup().get_item_index(6)
	get_popup().set_item_disabled(i6, not eligible or _publishing or already_published)
	if _publishing:
		get_popup().set_item_text(i6, "Uploading...")
	elif already_published:
		get_popup().set_item_text(i6, "Already on Server")
	else:
		get_popup().set_item_text(i6, "Add to Server")

func _on_publish_pressed():
	if not Rhythia.selected_song or _publishing:
		return
	var lobby_manager = _get_lobby_manager()
	if lobby_manager == null:
		return
	_publishing = true
	_refresh_publish_item()
	lobby_manager.publish_map_to_server(Rhythia.selected_song.id)

func _on_map_publish_status_received(song_id: String, published: bool):
	_publish_status_song_id = song_id
	_publish_status_published = published
	if Rhythia.selected_song != null and Rhythia.selected_song.id == song_id:
		_refresh_publish_item()

func _on_map_publish_complete(song_id: String):
	_publishing = false
	_publish_status_song_id = song_id
	_publish_status_published = true
	_refresh_publish_item()

func _on_lobby_error_for_publish(_reason):
	if _publishing:
		_publishing = false
		_refresh_publish_item()

func save_song_txt(path: String):
	if path:
		Rhythia.selected_song.export_text(path)

func save_song_audio(path: String):
	if path:
		var file: File = File.new()
		var err: int = file.open(path, File.WRITE)
		if err == OK:
			file.store_buffer(audio_data)
			file.close()
			Globals.notify(Globals.NOTIFY_SUCCEED, "Succesfully saved audio data!", "Success")
		else:
			Globals.notify(Globals.NOTIFY_ERROR, "Failed to save file (error code %s)" % err, "Error")

func diff_item_selected(idx: int):
	if not sd:
		disabled = true
		var res = Rhythia.selected_song.change_difficulty(idx - 1)
		if res == OK:
			Globals.notify(Globals.NOTIFY_SUCCEED, "Successfully updated difficulty!", "Success")
			Rhythia.emit_signal("favorite_songs_changed")
			upd()
		else:
			Globals.notify(Globals.NOTIFY_ERROR, "Could not update difficulty", "Error")
		disabled = false

func copy_item_selected(idx: int):
	match idx:
		0:
			OS.clipboard = Rhythia.selected_song.id
			Globals.notify(Globals.NOTIFY_SUCCEED, "Copied map ID to clipboard.", "Copied")
		1:
			if Rhythia.selected_song.songType == Globals.MAP_SSPM or Rhythia.selected_song.songType == Globals.MAP_SSPM2:
				OS.clipboard = Rhythia.selected_song.filePath
				Globals.notify(Globals.NOTIFY_SUCCEED, "Copied map path to clipboard.", "Copied")
		2:
			OS.clipboard = Rhythia.selected_song.name
			Globals.notify(Globals.NOTIFY_SUCCEED, "Copied map name to clipboard.", "Copied")

# Opens the selected map in the in-game Map Editor (sidebar page).
func _open_in_editor():
	var ed = Rhythia.menu_node("Main/MapEditor")
	var sidebar = Rhythia.menu_node("Sidebar")
	if ed == null or Rhythia.selected_song == null:
		return
	if sidebar and sidebar.has_method("press_page"):
		sidebar.press_page(ed)
	ed.edit_song(Rhythia.selected_song)

func item_selected(idx: int):
	match idx:
		7:
			_open_in_editor()
		8:
			_pick_new_audio()
		9:
			_perma_delete()
		0:
			if (
				(Rhythia.selected_song.songType == Globals.MAP_SSPM or
				Rhythia.selected_song.songType == Globals.MAP_SSPM2) and
				not Rhythia.single_map_mode
			):
				Globals.confirm_prompt.open(
					"Are you sure you want to delete this map? You might not be able to get it back.",
					"Delete Map",
					[
						{text = "Cancel"},
						{text = "OK", wait = 1}
					]
				)
				Globals.confirm_prompt.s_alert.play()
				var response: int = yield(Globals.confirm_prompt, "option_selected")
				Globals.confirm_prompt.close()
				if response == 1:
					Globals.confirm_prompt.s_next.play()
					Rhythia.selected_song.delete()
				else:
					Globals.confirm_prompt.s_back.play()
		1:
			if not (
				Rhythia.selected_song.is_broken or

				Rhythia.selected_song.converted or
				Rhythia.selected_song.songType == Globals.MAP_SSPM2 or
				Rhythia.selected_song.is_online or
				Rhythia.single_map_mode
			):
				var res = Rhythia.selected_song.convert_to_sspm(Rhythia.selected_song.songType == Globals.MAP_SSPM)
				if res == "Converted!":
					if fmod(randf(), 1) > 0.97:
						Globals.notify(Globals.NOTIFY_SUCCEED, "Map converted successfully! you have earned one lacuna thumbs up emoji", "Converted")
					else:
						Globals.notify(Globals.NOTIFY_SUCCEED, "Map converted successfully!", "Converted")
				else:
					Globals.notify(Globals.NOTIFY_ERROR, res, "Failed to convert")
		4:
			Globals.file_sel.save_file(
				self,
				"save_song_txt",
				["*.txt ; Text map data"],

				OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS) + "/%s.txt" % [Rhythia.selected_song.id]
			)
		5:
			if not (
				Rhythia.selected_song.is_broken or

				Rhythia.selected_song.is_online
			):
				audio_data = Rhythia.selected_song.get_music_buffer()
				var format = Globals.audioLoader.get_format(audio_data)
				if format == "mp3":
					Globals.file_sel.save_file(
						self,
						"save_song_audio",
						["*.mp3 ; mp3 audio file"],

						OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS) + "/%s.mp3" % [Rhythia.selected_song.id]
					)
				elif format == "ogg":
					Globals.file_sel.save_file(
						self,
						"save_song_audio",
						["*.ogg ; ogg audio file"],

						OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS) + "/%s.ogg" % [Rhythia.selected_song.id]
					)
				else:
					Globals.notify(Globals.NOTIFY_ERROR, "Unable to determine audio format", "Error")
		6:
			_on_publish_pressed()



func upd(_s = null):
	visible = true
	get_popup().set_item_disabled(get_popup().get_item_index(0), (
		Rhythia.single_map_mode or

		Rhythia.selected_song.is_online or not (
			Rhythia.selected_song.songType == Globals.MAP_SSPM or
			Rhythia.selected_song.songType == Globals.MAP_SSPM2
		)
	))
	get_popup().set_item_disabled(get_popup().get_item_index(1), (
		Rhythia.single_map_mode or
		Rhythia.selected_song.is_broken or

		Rhythia.selected_song.converted or
		Rhythia.selected_song.songType == Globals.MAP_SSPM2 or
		Rhythia.selected_song.is_online
	))

	get_popup().set_item_disabled(get_popup().get_item_index(3), (
		Rhythia.single_map_mode or

		Rhythia.selected_song.is_online or not (
			Rhythia.selected_song.songType == Globals.MAP_SSPM or
			Rhythia.selected_song.songType == Globals.MAP_SSPM2
		)
	))

	get_popup().set_item_disabled(get_popup().get_item_index(5), (
		Rhythia.selected_song.is_broken or

		Rhythia.selected_song.is_online
	))

	copy_submenu.set_item_disabled(1, (

		Rhythia.selected_song.is_online
	))

	var own_file: bool = not (
		Rhythia.single_map_mode or Rhythia.selected_song.is_online or Rhythia.selected_song.is_builtin or
		Rhythia.selected_song.is_broken
	) and (Rhythia.selected_song.songType == Globals.MAP_SSPM or Rhythia.selected_song.songType == Globals.MAP_SSPM2)
	get_popup().set_item_disabled(get_popup().get_item_index(9), not own_file)
	get_popup().set_item_disabled(get_popup().get_item_index(8), not own_file or _replacing)
	get_popup().set_item_disabled(get_popup().get_item_index(10), Rhythia.selected_song.is_broken or Rhythia.selected_song.is_online)

	for i in range(6):
		difficulty_submenu.set_item_checked(i, Rhythia.selected_song.difficulty == i - 1)

	if Rhythia.selected_song.id != _publish_status_song_id:
		_publishing = false
		var lobby_manager = _get_lobby_manager()
		if lobby_manager != null and not Rhythia.selected_song.is_builtin and not Rhythia.selected_song.is_online:
			lobby_manager.get_map_publish_status(Rhythia.selected_song.id)
	_refresh_publish_item()


func _ready():
	visible = false
	# (named before they go in: the popup looks its submenus up by name, and
	# for a frame it looked for "Copy" and "Difficulty" and found neither)
	copy_submenu.name = "Copy"
	difficulty_submenu.name = "Difficulty"
	export_submenu.name = "ExportAs"
	get_popup().call_deferred("add_child", export_submenu)
	export_submenu.connect("id_pressed", self, "_export_as")
	for i in MapFile.FORMATS.size():
		export_submenu.add_item(".%s (%s)" % MapFile.FORMATS[i], i)
	get_popup().call_deferred("add_child", copy_submenu)
	get_popup().call_deferred("add_child", difficulty_submenu)
	get_popup().connect("id_pressed", self, "item_selected")
	copy_submenu.connect("id_pressed", self, "copy_item_selected")
	difficulty_submenu.connect("id_pressed", self, "diff_item_selected")

	get_popup().add_item("Delete map", 0)
	get_popup().add_item("Permanently delete", 9)
	get_popup().add_item("Convert to sspm v2", 1)
	get_popup().add_submenu_item("Copy...", "Copy", 2)
	get_popup().add_submenu_item("Set difficulty", "Difficulty", 3)
	get_popup().add_item("Export .txt map data", 4)
	get_popup().add_item("Export audio data", 5)
	get_popup().add_submenu_item("Export as...", "ExportAs", 10)
	get_popup().add_item("Add to Server", 6)
	get_popup().add_item("Edit in Map Editor", 7)
	get_popup().add_item("Replace audio", 8)

	var lobby_manager = _get_lobby_manager()
	if lobby_manager != null:
		lobby_manager.connect("map_publish_status_received", self, "_on_map_publish_status_received")
		lobby_manager.connect("map_publish_complete", self, "_on_map_publish_complete")
		lobby_manager.connect("lobby_error", self, "_on_lobby_error_for_publish")

	copy_submenu.add_item("ID", 0)
	copy_submenu.add_item("Path", 1)
	copy_submenu.add_item("Name", 2)

	difficulty_submenu.add_radio_check_item("N/A", 0)
	difficulty_submenu.add_radio_check_item("Easy", 1)
	difficulty_submenu.add_radio_check_item("Medium", 2)
	difficulty_submenu.add_radio_check_item("Hard", 3)
	difficulty_submenu.add_radio_check_item("Logic?", 4)
	difficulty_submenu.add_radio_check_item("助 (Tasukete)", 5)

	if Rhythia.selected_song: upd()
	Rhythia.connect("selected_song_changed", self, "upd")
	yield(get_tree(), "idle_frame")
	copy_submenu.name = "Copy"
	difficulty_submenu.name = "Difficulty"
	export_submenu.name = "ExportAs"

# ---- Export as... (another map file type: MapFile.gd)
var _export_bytes := PoolByteArray()

func _export_as(i: int):
	var s = Rhythia.selected_song
	if s == null or i < 0 or i >= MapFile.FORMATS.size():
		return
	var fmt: Array = MapFile.FORMATS[i]
	var res = MapFile.export_as(s, fmt[0])
	if res is String:
		Globals.notify(Globals.NOTIFY_ERROR, res, "Couldn't export the map")
		return
	_export_bytes = res[0]
	Globals.file_sel.save_file(
		self,
		"_save_export",
		["*.%s ; %s" % fmt],
		OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS) + "/" + res[1]
	)

func _save_export(path: String):
	if not path:
		return
	var f := File.new()
	var err := f.open(path, File.WRITE)
	if err != OK:
		Globals.notify(Globals.NOTIFY_ERROR, "Failed to save file (error code %s)" % err, "Error")
		return
	f.store_buffer(_export_bytes)
	f.close()
	_export_bytes = PoolByteArray()
	Globals.notify(Globals.NOTIFY_SUCCEED, "Saved %s" % path.get_file(), "Exported")

# ---- Replace audio (the map keeps its notes, cover, lyrics and details)
var _replacing := false
var _replace_song = null

func _pick_new_audio():
	if Rhythia.selected_song == null or _replacing:
		return
	_replace_song = Rhythia.selected_song
	Globals.file_sel.open_file(self, "_on_new_audio_picked", PoolStringArray([
		"*.mp3, *.ogg, *.oga, *.wav, *.flac, *.m4a, *.aac, *.opus, *.wma, *.aif, *.aiff, *.webm, *.mp4 ; Songs",
		"*.mp3 ; MP3", "*.ogg ; OGG"]), false, OS.get_system_dir(OS.SYSTEM_DIR_MUSIC))

func _on_new_audio_picked(files):
	var path: String = ""
	if files is String:
		path = files
	elif (files is Array or files is PoolStringArray) and files.size() > 0:
		path = String(files[0])
	if path == "" or _replace_song == null:
		return
	var f := File.new()
	if f.open(path, File.READ) != OK:
		Globals.notify(Globals.NOTIFY_ERROR, "Couldn't open %s" % path.get_file(), "Replace audio")
		return
	var buf: PoolByteArray = f.get_buffer(f.get_len())
	f.close()
	var fmt: String = Globals.audioLoader.get_format(buf)
	if fmt == "mp3" or fmt == "ogg":
		_replace_with(buf)
		return
	# (a FLAC, WAV, M4A... song: the Chromia server makes an Ogg of it first, as the Map Editor does)
	var AudioConvert = load("res://scripts/content/AudioConvert.gd")
	if not AudioConvert.needed(buf, true):
		Globals.notify(Globals.NOTIFY_ERROR, "%s isn't a song the game can play." % path.get_file(), "Replace audio")
		return
	_replacing = true
	upd()
	Globals.notify(Globals.NOTIFY_INFO, "Converting %s with the Chromia server. This takes a few seconds." % path.get_file(), "Replace audio")
	AudioConvert.start(buf).connect("finished", self, "_on_new_audio_converted")

func _on_new_audio_converted(ok: bool, text: String):
	_replacing = false
	if not ok:
		Globals.notify(Globals.NOTIFY_ERROR, "Couldn't convert the song: %s" % text, "Replace audio")
		upd()
		return
	var f := File.new()
	if f.open(text, File.READ) != OK:
		Globals.notify(Globals.NOTIFY_ERROR, "Couldn't read the converted song.", "Replace audio")
		upd()
		return
	var buf: PoolByteArray = f.get_buffer(f.get_len())
	f.close()
	_replace_with(buf)

func _replace_with(buf: PoolByteArray):
	var s = _replace_song
	_replace_song = null
	if s == null or not (s.songType == Globals.MAP_SSPM or s.songType == Globals.MAP_SSPM2):
		return
	_replacing = true
	s.replace_music = buf
	var res = s.convert_to_sspm(true) # (the map file written again, with this song in it)
	s.replace_music = PoolByteArray()
	_replacing = false
	if res != "Converted!":
		Globals.notify(Globals.NOTIFY_ERROR, "Couldn't save the map: %s" % res, "Replace audio")
	else:
		Globals.notify(Globals.NOTIFY_SUCCEED, "%s plays the new song now." % Globals.s(s.name), "Audio replaced")
	if Rhythia.selected_song == s:
		Rhythia.emit_signal("selected_song_changed")
	upd()

# ---- Permanently delete: the map file, and the map out of favorites and folders
func _perma_delete():
	var s = Rhythia.selected_song
	if s == null or not (s.songType == Globals.MAP_SSPM or s.songType == Globals.MAP_SSPM2):
		return
	Globals.confirm_prompt.open(
		"Permanently delete \"%s\"? Its file is erased from this device and it's taken out of your favorites and map folders. This can't be undone." % Globals.s(s.name),
		"Permanently Delete Map",
		[
			{text = "Cancel"},
			{text = "Delete forever", wait = 2}
		]
	)
	Globals.confirm_prompt.s_alert.play()
	var response: int = yield(Globals.confirm_prompt, "option_selected")
	Globals.confirm_prompt.close()
	if response != 1:
		Globals.confirm_prompt.s_back.play()
		return
	Globals.confirm_prompt.s_next.play()
	var id: String = Globals.s(s.id)
	var name: String = Globals.s(s.name)
	var path: String = Globals.s(s.filePath)
	# (the Ogg the server made of a FLAC/M4A song for it)
	var AudioConvert = load("res://scripts/content/AudioConvert.gd")
	var buf = s.get_music_buffer()
	var converted: String = AudioConvert.path_of(buf) if buf is PoolByteArray and AudioConvert.needed(buf, true) else ""
	s.delete()
	if s.id != "!DELETED":
		return # (delete() said why)
	var dir := Directory.new()
	if converted != "" and dir.file_exists(converted):
		dir.remove(converted)
	# other copies of it in the maps folder (another file name or type)
	for ext in ["sspm", "chrm"]:
		var other: String = Globals.p(Rhythia.user_map_dir.plus_file("%s.%s" % [id, ext]))
		if other != Globals.p(path) and dir.file_exists(other):
			dir.remove(other)
	Rhythia.remove_favorite(id)
	var store = MapFolders.get_store()
	for i in store.folders.size():
		store.remove_map(i, id)
	Globals.notify(Globals.NOTIFY_SUCCEED, "%s was permanently deleted." % name, "Deleted")
