extends Button
signal lock_type
var has_been_pressed: bool = false
var detected_controllers = Input.get_connected_joypads().size()

func _get_lobby_manager():
	return get_node_or_null("/root/LobbyManager")

func _is_settings_json(path: String) -> bool:
	var f := File.new()
	if f.open(path, File.READ) != OK:
		return false
	var parsed = JSON.parse(f.get_as_text())
	f.close()
	if parsed.error != OK or typeof(parsed.result) != TYPE_DICTIONARY:
		return false
	var data: Dictionary = parsed.result
	return data.has("approach_rate") and data.has("sensitivity") and data.has("hlm_converted")

func _import_settings_json(path: String):
	has_been_pressed = true
	get_viewport().get_node("Menu").black_fade_target = true
	yield(get_tree().create_timer(0.35), "timeout")
	get_tree().change_scene("res://scenes/init.tscn")
	Rhythia.load_saved_settings(path)
	Rhythia.save_settings()

func _force_focus_window():
	# (no hidden PowerShell any more: antivirus flags it)
	OS.request_attention()
	OS.move_window_to_foreground()

# .sspm maps are copied into the maps folder as they are (the game reads both
# .sspm versions), instead of being re-encoded. The copy goes to a temporary
# file first, so a failed import can never leave a half-written map behind.
func _import_sspm(file: String):
	var probe = Song.new()
	var res = probe.load_from_sspm(file)
	if res is String or probe.id == "":
		Globals.notify(Globals.NOTIFY_WARN, "%s isn't a valid map file%s" % [file.get_file(), (": " + res) if res is String else ""], "Map Import Failed")
		return null
	if probe.read_notes().size() == 0:
		Globals.notify(Globals.NOTIFY_WARN, "%s has no notes (the file may be damaged)." % file.get_file(), "Map Import Failed")
		return null
	probe.discard_notes()

	var safe_id: String = probe.id
	for ch in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]:
		safe_id = safe_id.replace(ch, "_")
	var dir = Directory.new()
	var maps_dir: String = Globals.p("user://maps")
	if not dir.dir_exists(maps_dir):
		dir.make_dir_recursive(maps_dir)
	var dest: String = maps_dir.plus_file(safe_id + ".sspm")

	if ProjectSettings.globalize_path(dest).replace("\\", "/") != ProjectSettings.globalize_path(file).replace("\\", "/"):
		var part: String = dest + ".part"
		if dir.copy(file, part) != OK:
			Globals.notify(Globals.NOTIFY_WARN, "Couldn't copy %s into your maps folder." % file.get_file(), "Map Import Failed")
			return null
		Rhythia.registry_song.check_and_remove_id(probe.id)
		if dir.file_exists(dest) and dir.remove(dest) != OK:
			dir.remove(part)
			Globals.notify(Globals.NOTIFY_WARN, "Couldn't replace the old copy of this map (is it in use?).", "Map Import Failed")
			return null
		if dir.rename(part, dest) != OK:
			Globals.notify(Globals.NOTIFY_WARN, "Couldn't save %s." % file.get_file(), "Map Import Failed")
			return null
	else:
		Rhythia.registry_song.check_and_remove_id(probe.id)
	return Rhythia.registry_song.add_sspm_map(dest)

# a .chrm / .sspm double-clicked (Chromia started with its path: FileTypes.gd):
# taken in like a dropped map, once
func _open_from_command_line():
	var p: String = load("res://scripts/FileTypes.gd").file_from_command_line()
	if p != "":
		files_dropped(PoolStringArray([p]), 0)

func files_dropped(files: PoolStringArray, _screen: int):
	if has_been_pressed: return
	if files.size() == 1 and files[0].get_extension() == "sspre":
		has_been_pressed = true
		_force_focus_window()
		Rhythia.replay = Replay.new()
		Rhythia.replaying = true
		Rhythia.replay_path = files[0]
		get_viewport().get_node("Menu").black_fade_target = true
		get_tree().change_scene("res://scenes/loaders/songload.tscn")
	else:
		# settings profiles, colorsets and note meshes: added like Settings >
		# Import Content (a profile is added as a new one, not loaded over yours)
		var content := PoolStringArray()
		var rest := PoolStringArray()
		# text maps ("audioid,x|y|ms,...", like Roblox's) and the songs dropped with
		# them: made into .sspm maps (the song is found by its name: TxtMapImport.gd)
		var TxtMaps = load("res://scripts/content/TxtMapImport.gd")
		var txt_maps := []
		var audio := []
		for f in files:
			var e: String = f.get_extension().to_lower()
			if e == "txt" and TxtMaps.is_map_file(f):
				txt_maps.append(f)
			elif e == "mp3" or e == "ogg":
				audio.append(f)
			elif e == "json" or e == "txt" or e == "obj" or e == "mtl" or e == "glb":
				content.append(f)
			elif e == "cskin":
				# a Chromia skin: shown in Settings > Skins to put on
				if not load("res://scripts/ui/settings/SkinsTab.gd").import_dropped(get_tree(), f):
					Globals.notify(Globals.NOTIFY_WARN, "Open Settings once, then drop the skin again.", "Import")
			else:
				rest.append(f)
		if not content.empty():
			if not load("res://scripts/ui/settings/Profiles.gd").import_dropped(get_tree(), content):
				Globals.notify(Globals.NOTIFY_WARN, "Open Settings once, then drop the file again.", "Import")
		files = rest
		var song
		if not txt_maps.empty():
			song = TxtMaps.import_maps(get_tree(), txt_maps, audio)
		elif not audio.empty():
			Globals.notify(Globals.NOTIFY_WARN, "Drop the song together with its .txt map (or use Content Manager > Add Song).", "Import")
		for file in files:
			var ext = file.get_extension().to_lower()
			if ext == "sspm" or ext == "chrm": # (a Chromia map is a .sspm with its extras in it: ChromiaMap.gd)
				var imported = _import_sspm(file)
				if imported != null:
					song = imported
			elif ext == "rhm":
				var importer = RhmImporter.new()
				add_child(importer)
				var import_result = yield(importer.import_rhm(file), "completed")
				importer.queue_free()
				if import_result.song != null:
					song = import_result.song
				elif import_result.error != "":
					Globals.notify(Globals.NOTIFY_WARN, import_result.error, "Map Import Failed")
			elif ext == "rhs":
				# all of it (the song looks as it does in Rhythia), or only the settings and pictures
				Globals.confirm_prompt.open(
					"Full: your settings, skin pictures and Rhythia's look in a song (its HUD, camera and background).\nSettings only: the settings and skin pictures, with Chromia's own HUD.",
					"Import Rhythia skin",
					[{ text = "Cancel" }, { text = "Settings only" }, { text = "Full" }]
				)
				var skin_choice: int = yield(Globals.confirm_prompt, "option_selected")
				Globals.confirm_prompt.close()
				yield(Globals.confirm_prompt, "done_closing")
				if skin_choice == 0:
					continue
				var skin_importer = RhsImporter.new()
				add_child(skin_importer)
				var skin_result = yield(skin_importer.import_rhs(file, skin_choice == 2), "completed")
				skin_importer.queue_free()
				if skin_result.errors.size() > 0:
					Globals.notify(Globals.NOTIFY_WARN, PoolStringArray(skin_result.errors).join(", "), "Skin Import", 8)
				# (a part that failed doesn't hold back the parts that were imported)
				if skin_result.imported.size() > 0:
					var skin_msg: String = "Skin imported: %d settings and pictures." % skin_result.imported.size()
					var left: Array = skin_result.get("unmatched", [])
					if not left.empty():
						skin_msg += " %d of Rhythia's settings have no match in Chromia (%s%s)." % [left.size(), PoolStringArray(left.slice(0, 3)).join(", "), "..." if left.size() > 4 else ""]
					Globals.notify(Globals.NOTIFY_SUCCEED, skin_msg, "Skin Import", 8)
					Rhythia.trail("rhs import: %d imported, no match: %s" % [skin_result.imported.size(), PoolStringArray(left).join(" ")])
					# The menu again, from the saved settings (like putting on a
					# Chromia skin): right now, in this frame. Once Settings has
					# been opened its boxes write their own values back over the
					# imported ones (parallax, approach rate ...) on the next frame.
					# (and nothing is saved until the settings have been read
					# again: a box's old value would go into the file)
					Rhythia.set("_settings_read", false)
					Rhythia.is_init = true
					get_tree().change_scene("res://scenes/init.tscn")
					return
				elif skin_result.errors.empty():
					Globals.notify(Globals.NOTIFY_WARN, "Nothing found to import.", "Skin Import")
		var list = Rhythia.menu_node("Main/Maps/MapRegistry/S/VBoxContainer")
		if list: list.refresh_songs()
		if song:
			Rhythia.select_song(song)
			list.switch_to_play_screen()

func _input(event: InputEvent):
	if not is_visible_in_tree(): return
	var focused = get_focus_owner()
	if focused is LineEdit or focused is TextEdit: return
	if get_viewport().get_node("Menu/Main/Maps/Results").visible == true:
		if not disabled and not has_been_pressed and event is InputEventJoypadButton:
			if event.button_index == JOY_XBOX_A and event.pressed:
				grab_focus()
				grab_click_focus()
				pressed = true
		if not disabled and not has_been_pressed and event is InputEventKey:
			# Space, or the retry key (start the map again right after leaving it)
			var retry_key: bool = InputMap.has_action("retry") and event.is_action("retry")
			if event.pressed and not event.echo and (event.scancode == KEY_SPACE or retry_key):
				grab_focus()
				grab_click_focus()
				pressed = true
				# Space presses the focused button by itself (ui_accept); the
				# retry key doesn't, so it presses it here
				if retry_key and event.scancode != KEY_SPACE:
					get_tree().set_input_as_handled()
					Rhythia.disarm_post_death_quick_restart() # (that one would load the map a second time)
					_pressed()

func _pressed():
	if not Rhythia.selected_song: return
	if has_been_pressed: return

	var lobby_manager = _get_lobby_manager()
	var in_lobby = lobby_manager != null and lobby_manager.lobby_active

	if in_lobby and not lobby_manager.is_host:
		return

	emit_signal("lock_type")


	if detected_controllers >= 1 and not Rhythia.ignore_controller_detection:
		var sel = 1
		if sel:
			Rhythia.ignore_controller_detection = true
			_begin_start(in_lobby, lobby_manager)
			return
	else:
		_begin_start(in_lobby, lobby_manager)

func _begin_start(in_lobby: bool, lobby_manager):
	has_been_pressed = true
	# (crash reports: several end with a map picked in the menu and nothing
	# after. Between here and the song loader the whole menu is taken down)
	Rhythia.trail("play pressed: %s" % String(Rhythia.selected_song.id))
	if in_lobby:
		if lobby_manager.has_method("push_current_mods"):
			lobby_manager.push_current_mods()
		lobby_manager.start_game()
	else:
		get_viewport().get_node("Menu").black_fade_target = true
		get_tree().change_scene("res://scenes/loaders/songload.tscn")

func _ready():
	get_tree().connect("files_dropped", self, "files_dropped")
	call_deferred("_open_from_command_line")
	var lobby_manager = _get_lobby_manager()
	if lobby_manager != null:
		lobby_manager.connect("game_started", self, "_on_lobby_game_started")

func _on_lobby_game_started():
	if has_been_pressed:
		return
	has_been_pressed = true
	var menu = get_viewport().get_node_or_null("Menu")
	if menu:
		menu.black_fade_target = true
