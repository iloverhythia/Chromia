extends Node

var leaving: bool = false

var target: String = "res://scenes/song.tscn"
var target2: String = _world_path()

# Settings > VR > Graphics > Simple background: VR songs use the plain VOID
# background (the fastest) whatever background is picked
static func _world_path() -> String:
	var p: String = load("res://scripts/game/SoundSpaceMode.gd").space_path(Rhythia.selected_space.path)
	# (passthrough: the song's background isn't shown at all, so the plain one,
	# the quickest to load, stands in for it)
	if Rhythia.vr and (Rhythia.vr_simple_bg or Rhythia.vr_passthrough_active) and p == Rhythia.selected_space.path:
		return "res://assets/worlds/void/void.tscn"
	return p

var black_fade_target: bool = false
var black_fade: float = 0


func _enter_tree():
	Rhythia.trail("song loader: entering (the screen before it is gone)")

func _ready():
	Rhythia.trail("song loader: ready")
	# your own settings for a normal play (someone else's stay on only when
	# this load goes straight into spectating them)
	var lm = get_node_or_null("/root/LobbyManager")
	if lm == null or not lm.lobby_active or not lm.coop_on():
		Rhythia.coop_now = false # (co-op only in a co-op lobby's round)
	if Rhythia.has_meta("coop_half"):
		Rhythia.remove_meta("coop_half") # (NoteManager sets it again in a co-op round)
	if Rhythia.has_meta("coop_column"):
		Rhythia.remove_meta("coop_column")
	var spec = load("res://scripts/SpectateSettings.gd")
	if spec.active() and (lm == null or not lm.spectate_load_pending()) and not (Rhythia.replaying and Rhythia.has_meta("board_replay")):
		spec.restore()
		target2 = _world_path() # your background, not theirs
	load("res://scripts/game/SoundSpaceMode.gd").begin_song() # Sound Space Mode: its look for this song
	Rhythia.begin_forced_replay() # ranked passes need the play's replay
	print("song loading")
	Rhythia.start_log("loading screen", true)
	Rhythia.pick_random_colorset()
	Rhythia._star_paused = true # background star rating waits until back in the menu
	get_tree().paused = false
	if Rhythia.vr:
		Rhythia.vr_player.transform.origin = Vector3(0, -2.5, Rhythia.vr_grid_distance * 2.0) # Settings > VR: grid distance (2 game units a metre)
	$BlackFade.visible = true
	black_fade = 1
	$BlackFade.color = Color(0, 0, 0, black_fade)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var _s = Globals.error_sound







	var res = RQueue.queue_resource(target)
	var res2 = RQueue.queue_resource(target2)
	if res != OK:
		Rhythia.errorstr = "song.tscn queue_resource returned %s" % res
		get_tree().change_scene("res://scenes/errors/songload.tscn")
	elif res2 != OK:
		Rhythia.errorstr = "bg world queue_resource returned %s" % res2
		get_tree().change_scene("res://scenes/errors/songload.tscn")

	Rhythia.refresh_active_sound_streams()
	Rhythia.fail_snd = Rhythia.get_stream_with_default("user://fail", Rhythia.def_fail_snd)
	Rhythia.pb_snd = Rhythia.get_stream_with_default("user://new_best", Rhythia.def_pb_snd)
	Rhythia.menu_bgm = Rhythia.get_stream_with_default("user://menu", Rhythia.def_menu_bgm)
	Rhythia.was_replay = false

var result
var result2
var left: bool = false

var finishing = false
func warning_menu_exit():
	Globals.confirm_prompt.s_back.play()
	yield(Globals.confirm_prompt, "done_closing")
	get_tree().change_scene("res://scenes/loaders/menuload.tscn")

func _convert_song():
	yield(get_tree(), "idle_frame") # (always a coroutine: the caller waits for "completed")
	var song = Rhythia.selected_song
	if song == null or song.stream() != Globals.error_sound:
		return
	var AudioConvert = load("res://scripts/content/AudioConvert.gd")
	var buf = song.get_music_buffer()
	if not AudioConvert.needed(buf):
		return
	Rhythia.trail("song load: converting the song (%s)" % AudioConvert.kind(buf))
	var msg := Label.new()
	msg.text = "Getting this map's song ready (only the first time)..."
	msg.align = Label.ALIGN_CENTER
	msg.anchor_right = 1
	msg.anchor_top = 0.5
	msg.anchor_bottom = 0.5
	msg.margin_top = -60
	add_child(msg)
	var job = AudioConvert.start(buf)
	var res = yield(job, "finished")
	msg.queue_free()
	if not res[0]:
		Rhythia.trail("song load: the song wasn't converted: %s" % String(res[1]))
		Globals.notify(Globals.NOTIFY_WARN, "This map's song is in a format the game can't play by itself, and it couldn't be converted: %s." % String(res[1]), "Song")

const ReverseSong = preload("res://scripts/game/ReverseSong.gd")
func _make_reverse():
	var song = Rhythia.selected_song
	var st: AudioStream = song.stream()
	var total: float = ReverseSong.total_ms(song, st)
	Rhythia.reverse_length_ms = total
	var c = ReverseSong.cached(song, total)
	if c == null:
		var msg := Label.new()
		msg.text = "Reversing the song..."
		msg.align = Label.ALIGN_CENTER
		msg.anchor_right = 1
		msg.anchor_top = 0.5
		msg.anchor_bottom = 0.5
		msg.margin_top = -60
		add_child(msg)
		var r = ReverseSong.new()
		add_child(r)
		r.connect("progress", self, "progress")
		r.start(song, st)
		c = yield(r, "done")
		r.queue_free()
		msg.queue_free()
		$P.visible = false
		if c == null:
			Globals.notify(Globals.NOTIFY_WARN, "Couldn't play this song backwards: the notes are reversed, the song isn't.", "Reverse")
	else:
		yield(get_tree(), "idle_frame")
	Rhythia.reverse_stream = c
	Rhythia.reverse_song_id = String(song.id)

func progress(v):
	$P.visible = true
	$P.value = v * 100

func finish():
	if finishing: return
	finishing = true
	Rhythia.start_log("scenes loaded")
	result = RQueue.get_resource(target)
	result2 = RQueue.get_resource(target2)
	Rhythia.loaded_world = result2
	# VR: their textures, meshes, sounds... stay loaded for the next song
	Rhythia.keep_deps(target)
	Rhythia.keep_deps(target2, "world")
	if not (result is Object):
		Rhythia.errorstr = "song.tscn get_resource returned non-object (probably null)"
		get_tree().change_scene("res://scenes/errors/songload.tscn")
		return
	if not (result2 is Object):
		Rhythia.errorstr = "bg world get_resource returned non-object (probably null)"

		get_tree().change_scene("res://scenes/errors/songload.tscn")
		return

	# (custom colorsets are reloaded when going back to the menu, not here:
	# reading hundreds of colorset files stuttered the start of the song)

	var lobby_manager = get_node_or_null("/root/LobbyManager")
	var in_lobby_round = lobby_manager != null and lobby_manager.lobby_active
	if Input.is_key_pressed(KEY_L) and not in_lobby_round:
		Rhythia.replaying = true
		Rhythia.replay = Replay.new()

	if Rhythia.replaying:
		# (a leaderboard replay switched to / from their settings with Tab starts
		# again: the mods kept from before the first start stay the ones put back,
		# not the replay's own: HUD.toggle_board_replay_view)
		if Rhythia.has_meta("keep_prev_state"):
			Rhythia.remove_meta("keep_prev_state")
		else:
			Rhythia.save_current_state()
		Rhythia.replay.connect("progress", self, "progress")
		Rhythia.replay.read_data(Rhythia.replay_path)
		# a short replay (< 70 signals) finishes reading without yielding, so
		# done_loading was already emitted: waiting for it would hang here forever
		if not Rhythia.replay.loaded:
			waiting_for = "the replay"
			yield(Rhythia.replay, "done_loading")

	# A song the engine can't decode (.m4a, FLAC...): made an Ogg by the
	# Chromia server, once, and kept (AudioConvert.gd)
	waiting_for = "the song (getting it ready)"
	yield(_convert_song(), "completed")

	# Reverse: the song backwards first (ReverseSong.gd; kept for next time)
	Rhythia.reverse_stream = null
	Rhythia.reverse_song_id = ""
	if Rhythia.mod_reverse and Rhythia.selected_song != null:
		yield(_make_reverse(), "completed")

	black_fade_target = true
	black_fade = 1
	$BlackFade.color = Color(0, 0, 0, black_fade)



	# (the star rater or a download may be reading this map: waited for a frame
	# at a time, not by stopping the game, and taken over after a while)
	waiting_for = "the map's notes (another job is reading them)"
	var lock_t0 := OS.get_ticks_msec()
	while not Rhythia.try_lock_song_notes(Rhythia.selected_song, OS.get_ticks_msec() - lock_t0 > Rhythia.NOTES_LOCK_WAIT_MS):
		yield(get_tree(), "idle_frame")
	waiting_for = "the map's notes"
	var _read = Rhythia.selected_song.read_notes()
	Rhythia.unlock_song_notes(Rhythia.selected_song) # (unlocked before anything that could fail on a broken map)
	var _n_notes: int = _read.size() if _read is Array else 0
	# (its fingerprint now, on the loading screen: the ranked check uses it
	# right after the song starts)
	if _n_notes > 0 and not Rhythia.replaying:
		Rhythia.selected_song.start_chart_hash() # (big maps: on a thread, the load goes on)
	# (VR: these questions are a flat-screen prompt the headset doesn't show, so
	# the load waited for an answer nobody could give: a black screen. VR takes
	# the answer that keeps going, or goes back to the menu.)
	if _n_notes == 0 and Rhythia.vr:
		Rhythia.trail("song load: no notes, back to the menu (VR)")
		Globals.notify(Globals.NOTIFY_WARN, "This map doesn't have any notes.", "Warning")
		get_tree().change_scene("res://scenes/loaders/menuload.tscn")
		return
	if _n_notes == 0:
		Globals.confirm_prompt.open(
			"This map doesn't have any notes.",
			"Warning",
			[{text = "Return to menu"}]
		)
		var option = yield(Globals.confirm_prompt, "option_selected")
		Globals.confirm_prompt.close()
		warning_menu_exit()
		return

	waiting_for = "you (a box on screen)"
	Rhythia.start_log("notes read, checking audio")
	var broken_audio: bool = Rhythia.selected_song.stream() == Globals.error_sound
	if broken_audio and Rhythia.vr:
		Rhythia.trail("song load: broken audio, playing without music (VR)")
		Globals.notify(Globals.NOTIFY_WARN, "This map's audio appears to be broken: no music.", "Warning")
	elif broken_audio:
		Globals.confirm_prompt.open(
			"This map's audio appears to be broken. You can still play the map, but there won't be any music.",
			"Warning",
			[{text = "Return to menu"}, {text = "Continue"}]
		)
		var option = yield(Globals.confirm_prompt, "option_selected")
		Globals.confirm_prompt.close()
		if option == 0:
			warning_menu_exit()
			return
		else:
			Globals.confirm_prompt.s_next.play()
			yield(Globals.confirm_prompt, "done_closing")


	var _lmw = get_node_or_null("/root/LobbyManager")
	# (watching someone: the warnings are about their settings, not yours, and
	# would hold the watch until clicked)
	if Rhythia.show_warnings and not Rhythia.vr and not (_lmw != null and _lmw.watch_mode):
		if (
			(
				Rhythia.smart_trail and
				(Rhythia.trail_detail > 100 or
				(Rhythia.trail_detail * Rhythia.trail_time) > 10)
			) or (Rhythia.trail_detail >= 350)
		):
			var warn_txt = "Your trail detail is set very high. This can cause significant performance issues and possibly crashes."
			if Rhythia.smart_trail:
				warn_txt = "Your trail detail/time is set very high. This can cause significant performance issues and possibly crashes."
			Globals.confirm_prompt.open(
				warn_txt,
				"Warning",
				[{text = "Return to menu"}, {text = "Continue"}]
			)
			var option = yield(Globals.confirm_prompt, "option_selected")
			Globals.confirm_prompt.close()
			if option == 0:
				warning_menu_exit()
				return
			else:
				Globals.confirm_prompt.s_next.play()
				yield(Globals.confirm_prompt, "done_closing")

		if Rhythia.get("approach_rate") <= 0:
			Globals.confirm_prompt.open(
				"You are using a non-standard approach rate. Some things might not work correctly.",
				"Warning",
				[{text = "Return to menu"}, {text = "Continue"}]
			)
			var option = yield(Globals.confirm_prompt, "option_selected")
			Globals.confirm_prompt.close()
			if option == 0:
				warning_menu_exit()
				return
			else:
				Globals.confirm_prompt.s_next.play()
				yield(Globals.confirm_prompt, "done_closing")

		if Rhythia.hitwindow_ms <= 18:
			Globals.confirm_prompt.open(
				"Your hitwindow is set very low. This may lead to some notes being impossible to hit.",
				"Warning",
				[{text = "Return to menu"}, {text = "Continue"}]
			)
			var option = yield(Globals.confirm_prompt, "option_selected")
			Globals.confirm_prompt.close()
			if option == 0:
				warning_menu_exit()
				return
			else:
				Globals.confirm_prompt.s_next.play()
				yield(Globals.confirm_prompt, "done_closing")

	leaving = true

# A load that takes long doesn't sit on a black screen saying nothing (a player
# in a lobby was left on black): after a few seconds the screen says what it is
# waiting for, the log says it too (a report from them shows the step), and
# Esc goes back to the menu.
var waiting_for: String = "the song's files"
var _wait_t: float = 0.0
var _wait_label: Label = null
var _wait_logged: int = 0
var _aborted := false # (Esc: back to the menu, whatever the load does next)
func _waiting(delta: float):
	if leaving:
		return
	_wait_t += delta
	if _wait_t < 5.0:
		return
	if _wait_label == null:
		_wait_label = Label.new()
		_wait_label.align = Label.ALIGN_CENTER
		_wait_label.anchor_right = 1
		_wait_label.anchor_top = 0.5
		_wait_label.anchor_bottom = 0.5
		_wait_label.margin_top = 20
		add_child(_wait_label)
	var what: String = waiting_for
	if not finishing:
		what = "the song's files" if not RQueue.is_ready(target) else "the background"
	_wait_label.text = "Loading... waiting for %s (%d s)\nPress Esc to go back to the menu." % [what, int(_wait_t)]
	var mark: int = 10 if _wait_t < 30.0 else 60
	if int(_wait_t) >= mark and _wait_logged < mark:
		_wait_logged = mark
		Rhythia.trail("song loader: still waiting for %s after %d s" % [what, int(_wait_t)])

func _input(ev):
	if _wait_t >= 5.0 and not leaving and not _aborted and ev is InputEventKey and ev.pressed and ev.scancode == KEY_ESCAPE:
		Rhythia.trail("song loader: left with Esc after %d s (waiting for %s)" % [int(_wait_t), waiting_for])
		_aborted = true
		var lm = get_node_or_null("/root/LobbyManager")
		if lm != null and lm.lobby_active and not lm.watch_mode:
			Globals.notify(Globals.NOTIFY_INFO, "The round goes on without you.", "Lobby")
		get_tree().change_scene("res://scenes/loaders/menuload.tscn")

func _process(delta):
	if _aborted:
		return
	_waiting(delta)

	$Music.volume_db = -8 - (50 * black_fade)
	if black_fade_target and black_fade != 1:
		black_fade = min(black_fade + (delta / 0.6), 1)
		$BlackFade.color = Color(0, 0, 0, black_fade)
	elif not black_fade_target and black_fade != 0:
		black_fade = max(black_fade - (delta / 0.3), 0)
		$BlackFade.color = Color(0, 0, 0, black_fade)

	if not leaving and not finishing:
		if RQueue.is_ready(target) and RQueue.is_ready(target2):
			finish()

	if leaving and result and black_fade == 1:
		Rhythia.start_log("switching to song")

		get_tree().change_scene_to(result)
