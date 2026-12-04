extends Spatial
class_name SongPlayerManager

signal hit
signal miss

var rawMapData: String
var notes: Array
var last_ms: float = 0
onready var colors: Array = Rhythia.selected_colorset.colors
onready var speed_multi = Globals.speed_multi[Rhythia.mod_speed_level]

var score: int = 0
var combo: int = 0
var combo_level: int = 1
var lvl_progress: int = 0
var song_has_failed: bool = false

export(StyleBox) var timer_fg_done

func comma_sep(number):
	var string = str(number)
	var mod = string.length() % 3
	var res = ""

	for i in range(0, string.length()):
		if i != 0 and i % 3 == mod:
			res += ","
		res += string[i]

	return res

func loadMapFile():
	var map: Song = Rhythia.selected_song
	last_ms = map.last_ms

	if map.should_reload_on_play:
		map.setup_from_file(map.initFile, map.musicFile)
	Rhythia.lock_song_notes(map) # the star rater may be reading this map
	var got = map.read_notes()
	Rhythia.unlock_song_notes(map) # (unlocked before anything that could fail on a broken map)
	notes = got if got is Array else []
	var file: File = File.new()
	var song: AudioStream = map.stream()
	if Rhythia.mod_reverse and notes.size() > 0:
		# Reverse: each note at (length - time), with the song backwards
		# (made on the loading screen: ReverseSong.gd)
		var total: float = Rhythia.reverse_length_ms
		if total <= 0.0 or Rhythia.reverse_song_id != String(map.id):
			total = preload("res://scripts/game/ReverseSong.gd").total_ms(map, song)
		var rev := []
		var first := INF
		for n in notes:
			var r: Array = n.duplicate()
			r[2] = total - float(n[2])
			first = min(first, float(n[2]))
			rev.append(r)
		notes = rev
		last_ms = total - first
		if Rhythia.reverse_stream != null and Rhythia.reverse_song_id == String(map.id):
			song = Rhythia.reverse_stream


	# (a .sspm map's notes as read are already in the order the song wants)
	$Spawn.spawn_notes(notes, map.songType == Globals.MAP_SSPM2 and notes == got)

	get_node("Spawn/Music").stream = song

onready var head: Spatial = get_node("Avatar/Head")

var hits: float = 0
var misses: float = 0
var total_notes: float = 0
var energy: float = 6
var max_energy: float = 6
var energy_per_hit: float = 1
var max_combo: int = 0

# The HUD's numbers are redrawn once a frame however many notes were hit or
# missed in it (each redraw sets a dozen texts; on a map with thousands of
# notes a second, one per note froze the game). The score, combo and the
# rest are still counted note by note, right away: only the drawing waits for
# the end of the same frame.
var _hud_pending := false
func update_hud():
	if _hud_pending:
		return
	_hud_pending = true
	call_deferred("_draw_hud")

func _draw_hud():
	_hud_pending = false
	$HUD.update_static_values()

var ending: bool = false
var _desync_to_restore = null
func end(end_type: int):
	if ending: return
	print("My god, what are you doing!?")
	Rhythia.trail("song ended (%s) at %s ms" % [["pass", "fail", "give up", "?"][clamp(end_type, 0, 3)] if typeof(end_type) == TYPE_INT else str(end_type), int($Spawn.ms)])
	ending = true
	if end_type == Globals.END_GIVEUP and Rhythia.record_replays and not Rhythia.replaying:
		Rhythia.replay.store_sig($Spawn.rms, Globals.RS_GIVEUP)
	if end_type != Globals.END_PASS:
		Rhythia.fail_asp.play()
	if end_type == Globals.END_FAIL and Rhythia.death_slowdown_enabled and not Rhythia.replaying:
		var spawn = $Spawn
		var music = $Spawn/Music
		var normal_speed = spawn.speed_multi
		var prev_disable_desync = Rhythia.disable_desync
		_desync_to_restore = prev_disable_desync # put back in _exit_tree if the song is left mid-slowdown (retry key)
		Rhythia.disable_desync = true
		var start_ticks = OS.get_ticks_msec()
		while true:
			var elapsed_sec = (OS.get_ticks_msec() - start_ticks) / 1000.0
			if elapsed_sec >= Rhythia.DEATH_SLOWDOWN_DURATION_SEC:
				break
			var t = elapsed_sec / Rhythia.DEATH_SLOWDOWN_DURATION_SEC
			var cur_speed = lerp(normal_speed, 0.0, t)
			spawn.speed_multi = cur_speed
			music.pitch_scale = max(cur_speed, 0.05)
			yield(get_tree(), "idle_frame")
		spawn.speed_multi = 0.0
		music.pitch_scale = normal_speed
		Rhythia.disable_desync = prev_disable_desync
		_desync_to_restore = null
	get_tree().paused = true
	if total_notes == 0: total_notes = 1
	_draw_hud() # (now: the end screen reads the accuracy text this sets)
	Rhythia.just_ended_song = true
	Rhythia.song_end_hits = hits
	Rhythia.song_end_misses = misses
	Rhythia.song_end_total_notes = total_notes
	Rhythia.song_end_position = min($Spawn.ms, last_ms)
	Rhythia.song_end_length = last_ms
	Rhythia.song_end_type = end_type
	Rhythia.song_end_coop = Rhythia.coop_now # (a co-op play: never your best, do_pb_check_and_set)
	Rhythia.song_end_combo = max_combo
	print("song max combo: ", max_combo)
	# (each step in the crash log: a crash after a song names the step)
	if not Rhythia.replaying:
		Rhythia.record_play_stats()
	Rhythia.trail("song end: stats saved")
	if not Rhythia.coop_now: # (a co-op play isn't one of yours)
		load("res://scripts/ScoreHistory.gd").record_attempt() # skips replays/autoplay itself
	var tracker = get_node_or_null("Spawn/PlayTracker")
	if tracker != null:
		tracker.finish(end_type) # Settings Generator data
	Rhythia.trail("song end: history saved")

	if Rhythia.record_replays and not Rhythia.replaying:
		Rhythia.replay.end_recording()
		Rhythia.trail("song end: replay saved")

	# (Reverse: never ranked. No Fail and Visual Map Mode: not sent at all, not even as unranked.
	# A playtest from an outside editor (SSQE's Playtest: the game opened with
	# --txt / --map, single map mode) isn't a pass either: its map is a temporary
	# file the server can't have, and sending it crashed the game on the menu)
	var playtest: bool = Rhythia.single_map_mode
	if playtest and end_type == Globals.END_PASS:
		Rhythia.trail("song end: playtest, not sent")
	if end_type == Globals.END_PASS and not playtest and not Rhythia.replaying and Rhythia.selected_song != null and not Rhythia.mod_reverse and not Rhythia.mod_nofail and not Rhythia.visual_mode:
		Rhythia.report_map_completion(String(Rhythia.selected_song.id))
		Rhythia.award_offline_rp()
	elif end_type == Globals.END_FAIL and not playtest and not Rhythia.replaying and Rhythia.selected_song != null and not Rhythia.mod_reverse and not Rhythia.mod_nofail and not Rhythia.visual_mode and Rhythia.song_end_length > 0:
		# how far you got, for the Discord defeats feed (the server posts a new best on a hard map)
		Rhythia.report_progress(String(Rhythia.selected_song.id), Rhythia.song_end_position / Rhythia.song_end_length)

	var lobby_manager = get_node_or_null("/root/LobbyManager")
	if lobby_manager != null and not lobby_manager.lobby_active and lobby_manager.watchers_count > 0:
		# watched from the Spectate tab (not in a lobby): they see how it ended
		# (giving up shows as "stopped playing" once you're back in the menu)
		if end_type == Globals.END_PASS:
			lobby_manager.notify_passed()
		elif end_type == Globals.END_FAIL:
			lobby_manager.notify_failed()
	if lobby_manager != null and lobby_manager.lobby_active:
		if end_type == Globals.END_PASS:
			lobby_manager.notify_passed()
		else:
			lobby_manager.notify_failed()
			$Spawn.active = false
			# (co-op: one health bar, so you fail together: your partner's game
			# ends with yours (_on_lobby_player_failed) and the round's results
			# come, no watching them)
			if not (lobby_manager.has_method("coop_on") and lobby_manager.coop_on()):
				var first_peer_id = lobby_manager.get_first_place_peer_id()
				var hud = get_node("HUD")
				if hud != null and first_peer_id != -1:
					hud.enter_spectate_mode(first_peer_id)
		get_tree().paused = false
		return

	if Rhythia.queue_active and end_type == Globals.END_PASS:
		if Rhythia.do_pb_check_and_set():
			Globals.notify(Globals.NOTIFY_SUCCEED, "new best!")
		var next = Rhythia.get_next()
		$Spawn.ms_offset += max($Spawn.ms - (Rhythia.start_offset - (Rhythia.lead_in_ms * $Spawn.speed_multi)), 0)
		if Rhythia.queue_active and next:
			$Spawn.ms = Rhythia.start_offset - (Rhythia.lead_in_ms * $Spawn.speed_multi)
			Rhythia.select_song(next)
			$HUD.set_song_name(Rhythia.selected_song.name)
			Rhythia.update_rpc_song()
			if Rhythia.record_replays and not Rhythia.replaying:
				Rhythia.replay = Replay.new()
				Rhythia.replay.start_recording(Rhythia.selected_song)
				Rhythia.note_replay_started()

			$Spawn.notes_loaded = false
			$Spawn.chaos_rng = RandomNumberGenerator.new()
			$Spawn.earthquake_rng = RandomNumberGenerator.new()
			$Spawn.chaos_rng.seed = hash(Rhythia.selected_song.id)
			$Spawn.earthquake_rng.seed = hash(Rhythia.selected_song.id)
			$Spawn.music_started = false
			$Spawn.out_of_notes = false
			$Spawn.note_count = 0

			$Spawn.prev_ms = (Rhythia.start_offset - (Rhythia.lead_in_ms * $Spawn.speed_multi))
			$Spawn.next_ms = 0
			get_tree().paused = false
			$Spawn.emit_signal("ms_change", $Spawn.ms)
			loadMapFile()
			ending = false
			return
	elif Rhythia.restart_on_death and end_type == Globals.END_FAIL and not Rhythia.replaying:
		if Rhythia.do_pb_check_and_set():
			print("Logging PB, restarting death")
		"""
		Change this func and one in EndInfo.gd to display PB when giving up with restart_on_death (since its the only escape outside of passing)
		It saves the PB yet it shows you failed until you reload the song in the menu
		My poor brain is fuming with this code lmao

		- helmeto
		"""

		# Through the song loader, like starting the song from the menu. Going
		# straight from this song scene to a new one (while paused) crashed
		# phones on every retry; the loader path never did.
		Rhythia.trail("auto retry after fail")
		if Rhythia.vr:
			# VR: the Quest crashed here on every death (crash reports end at
			# the line above). The song was swapped for the loader in the very
			# frame of the fail, with the notes still running and the music
			# and note effects still playing. Now it's left the way going back
			# to the menu leaves it: everything in the song stopped, a short
			# wait with the game still paused, then the loader.
			_quiet_song()
			Rhythia.trail("auto retry: song stopped")
			yield(get_tree().create_timer(0.2), "timeout")
			Rhythia.trail("auto retry: to the loader")
		get_tree().paused = false
		get_tree().change_scene("res://scenes/loaders/songload.tscn")
	else:
		black_fade_target = true
		yield(get_tree().create_timer(0.35), "timeout")
		Rhythia.arm_post_death_quick_restart()
		# Back to the menu the same way as an auto retry: the song stopped and
		# the game unpaused first. Leaving this song scene while paused crashed
		# phones after a fail (the retry did the same until it was changed).
		Rhythia.trail("song end: going to the menu")
		$Spawn.active = false
		if $Spawn.has_node("Music"):
			$Spawn/Music.stop()
		get_tree().paused = false
		get_tree().change_scene("res://scenes/loaders/menuload.tscn")

# The song brought to a stop before its scene is left: no more notes, the
# music off, and the hit / miss effects hidden and no longer emitting.
func _quiet_song():
	$Spawn.active = false
	if $Spawn.has_node("Music"):
		$Spawn/Music.stop()
	for holder in [self, $Spawn]:
		for c in holder.get_children():
			var parts = c.get_node_or_null("Particles") if c is Spatial else null
			if parts != null and "emitting" in parts:
				parts.emitting = false
				c.visible = false

func update_timer(ms: float, canSkip: bool = false):
	var qms = ms + $Spawn.ms_offset
	var lms = last_ms

	if Rhythia.queue_active:
		lms = Rhythia.queue_end_length + (Rhythia.lead_in_ms * (Rhythia.song_queue.size() - 1))

	var s = clamp(floor(qms / 1000), 0, lms / 1000)
	var _m = floor(s / 60)
	var _rs = fmod(s, 60)

	var ls = floor(lms / 1000)
	var _lm = floor(ls / 60)
	var _lrs = fmod(ls, 60)

	$HUD.update_timer(ms, canSkip)

	if Rhythia.queue_active:
		if ms >= last_ms + $Spawn.hit_window:
			get_node("Spawn/Music").volume_db -= (17 * get_process_delta_time())
		else:
			get_node("Spawn/Music").volume_db = Rhythia.music_volume_db

	if ms >= last_ms + $Spawn.hit_window:
		if Rhythia.queue_active and ms >= last_ms + max($Spawn.hit_window, Rhythia.lead_in_ms):
			get_node("Spawn/Music").stop()
			end(Globals.END_PASS)
		elif not Rhythia.queue_active and (not get_node("Spawn/Music").playing or _song_over(ms)):
			end(Globals.END_PASS)

# after the last note, the pass waits for the song to finish. Not when making a
# video (Save video): 2 seconds after the last note is the end of it, not the
# song's whole outro. And not past the song's end: when the sound didn't play
# (a browser that hadn't let it start, a sound device gone), the music never
# stopped "playing", and the video went on until you held give up.
const VIDEO_TAIL_MS := 2000.0
func _song_over(ms: float) -> bool:
	if Rhythia.render_fps > 0 or _web_recording():
		if ms >= last_ms + $Spawn.hit_window + VIDEO_TAIL_MS:
			return true
	var m = get_node("Spawn/Music")
	if m.stream == null:
		return true
	var length: float = float(m.stream.get_length()) * 1000.0
	return length > 0.0 and ms + Rhythia.music_offset >= length + 500.0

func _web_recording() -> bool:
	var wr = get_node_or_null("/root/WebReplay")
	return wr != null and bool(wr.get("recording"))


var loaded = false

var giving_up: float = 0
var black_fade_target: bool = true
var black_fade: float = 1
var passed: bool = false

onready var lobby_score_canvas: CanvasLayer = $LobbyScoreUI
onready var lobby_score_panel: PanelContainer = $LobbyScoreUI/Panel
onready var lobby_score_rows_box: VBoxContainer = $LobbyScoreUI/Panel/Margin/Outer/Rows
onready var lobby_score_title: Label = $LobbyScoreUI/Panel/Margin/Outer/Title
var _lobby_score_row_nodes: Dictionary = {}
var lobby_score_label: Label
var lobby_score_timer: float = 0.0

var showing_round_results: bool = false
onready var _results_continue_button: Button = $LobbyScoreUI/Panel/Margin/Outer/Continue
onready var _results_countdown_label: Label = $LobbyScoreUI/Panel/Margin/Outer/Countdown
var _results_time_left: float = 0.0
const ROUND_RESULTS_AUTO_CONTINUE_SEC: float = 2.0

const _RANK_COLORS = [
	Color(1.0, 0.84, 0.0),
	Color(0.78, 0.82, 0.87),
	Color(0.8, 0.5, 0.2),
]
const _DEFAULT_RANK_COLOR = Color(0.55, 0.58, 0.65)

func _make_lobby_score_row() -> Dictionary:
	var ui_theme = load("res://uitheme.tres")

	var row = PanelContainer.new()
	row.theme = ui_theme
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.connect("gui_input", self, "_on_lobby_score_row_input", [row])

	var row_style = StyleBoxFlat.new()
	row_style.bg_color = Color(1, 1, 1, 0.05)
	row_style.corner_radius_top_left = 6
	row_style.corner_radius_top_right = 6
	row_style.corner_radius_bottom_left = 6
	row_style.corner_radius_bottom_right = 6
	row_style.content_margin_left = 10
	row_style.content_margin_right = 10
	row_style.content_margin_top = 6
	row_style.content_margin_bottom = 6
	row.add_stylebox_override("panel", row_style)


	var you_style = row_style.duplicate()
	you_style.bg_color = Color(1.0, 0.85, 0.2, 0.28)

	var hbox = HBoxContainer.new()
	hbox.add_constant_override("separation", 8)
	row.add_child(hbox)

	var rank_label = Label.new()
	rank_label.rect_min_size = Vector2(22, 0)
	rank_label.add_font_override("font", load("res://assets/font/Lato/Lato-Bold.ttf"))
	hbox.add_child(rank_label)

	var name_vbox = VBoxContainer.new()
	name_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_vbox.add_constant_override("separation", 2)
	hbox.add_child(name_vbox)

	var name_row = HBoxContainer.new()
	name_row.add_constant_override("separation", 6)
	name_vbox.add_child(name_row)

	var name_label = Label.new()
	name_label.add_font_override("font", load("res://assets/font/Lato/Lato-Bold.ttf"))
	name_label.clip_text = true
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(name_label)

	var tag_label = Label.new()
	tag_label.visible = false
	name_row.add_child(tag_label)

	var acc_bar_bg = PanelContainer.new()
	acc_bar_bg.rect_min_size = Vector2(0, 4)
	var bar_bg_style = StyleBoxFlat.new()
	bar_bg_style.bg_color = Color(1, 1, 1, 0.08)
	bar_bg_style.corner_radius_top_left = 2
	bar_bg_style.corner_radius_top_right = 2
	bar_bg_style.corner_radius_bottom_left = 2
	bar_bg_style.corner_radius_bottom_right = 2
	acc_bar_bg.add_stylebox_override("panel", bar_bg_style)
	name_vbox.add_child(acc_bar_bg)

	var acc_bar_fill = ColorRect.new()
	acc_bar_fill.rect_min_size = Vector2(0, 4)
	acc_bar_fill.color = Color(0.4, 0.85, 0.55)
	acc_bar_fill.anchor_top = 0
	acc_bar_fill.anchor_bottom = 1
	acc_bar_fill.anchor_left = 0
	acc_bar_bg.add_child(acc_bar_fill)

	var stats_vbox = VBoxContainer.new()
	stats_vbox.alignment = BoxContainer.ALIGN_CENTER
	hbox.add_child(stats_vbox)

	var score_label = Label.new()
	score_label.align = Label.ALIGN_RIGHT
	stats_vbox.add_child(score_label)

	var meta_label = Label.new()
	meta_label.align = Label.ALIGN_RIGHT
	meta_label.add_color_override("font_color", Color(0.6, 0.63, 0.7))
	stats_vbox.add_child(meta_label)

	return {
		"root": row,
		"rank_label": rank_label,
		"name_label": name_label,
		"tag_label": tag_label,
		"acc_bar_bg": acc_bar_bg,
		"acc_bar_fill": acc_bar_fill,
		"score_label": score_label,
		"meta_label": meta_label,
		"default_style": row_style,
		"you_style": you_style,
	}

func _sort_lobby_player_stats(a, b):
	if a.alive != b.alive:
		return a.alive
	if a.accuracy > b.accuracy:
		return true
	if a.accuracy < b.accuracy:
		return false
	if a.score > b.score:
		return true
	if a.score < b.score:
		return false
	return a.name < b.name

func _on_lobby_score_row_input(event: InputEvent, row: Control):
	if not (event is InputEventMouseButton and event.pressed and event.button_index == BUTTON_LEFT):
		return
	var hud = get_node_or_null("HUD")
	if hud == null or not hud.spectating:
		return
	var peer_id = int(row.get_meta("peer_id", -1))
	if peer_id == -1:
		return
	hud.spectate_specific_player(peer_id)

# (no scan while the song plays: it made the game stand still for a moment a
# couple of seconds in, on PC and PC VR. The menu's scan and the one made when
# the score is sent are what counts: ProcessScan.gd)
func _scan_processes():
	if not load("res://scripts/ProcessScan.gd").supported():
		return
	load("res://scripts/ProcessScan.gd").song_started()

func _get_lobby_manager():
	return get_node_or_null("/root/LobbyManager")

func _watching_from_tab() -> bool:
	var lm = _get_lobby_manager()
	return lm != null and lm.watch_mode

# back to the menu from watching someone (Spectate tab)
func leave_watching():
	var lm = _get_lobby_manager()
	if lm != null:
		lm.stop_watching()
	get_tree().paused = false
	black_fade_target = true
	get_tree().change_scene("res://scenes/loaders/menuload.tscn")

# in a lobby's match, out of the song (gave up, failed or passed: watching the
# others or the results)
func _in_lobby_match() -> bool:
	var lm = _get_lobby_manager()
	return lm != null and lm.lobby_active and not lm.watch_mode

# leaves the lobby mid-match and goes back to the menu: the round goes on for
# the others (the server takes you off its scoreboard)
var _leaving_lobby := false
var _leave_armed := false # (the give up key let go of after the hold that ended the song)
func leave_lobby_match():
	if _leaving_lobby:
		return
	_leaving_lobby = true
	var hud = get_node_or_null("HUD")
	# (watching stops first: otherwise the lobby closing looks like the round
	# ending, and the results would show)
	if hud != null and hud.spectating:
		hud.exit_spectate_mode()
	showing_round_results = false
	var lm = _get_lobby_manager()
	if lm != null and lm.lobby_active:
		lm.close_lobby()
	Globals.notify(Globals.NOTIFY_INFO, "The round goes on without you.", "You left the lobby")
	get_tree().paused = false
	black_fade_target = true
	get_tree().change_scene("res://scenes/loaders/menuload.tscn")

func _update_lobby_score_ui():
	var lobby_manager = _get_lobby_manager()
	if lobby_score_canvas == null or lobby_manager == null:
		return
	var show = showing_round_results or (lobby_manager.lobby_active and lobby_manager.lobby_state.get("started", false) and not lobby_manager.watch_mode)
	# (A headset on its own has no window for the flat board: only the panel in
	# the headset is kept up to date there. It was built and laid out a few
	# times a second all the same.)
	var flat: bool = not (Rhythia.vr and OS.has_feature("quest"))
	lobby_score_canvas.visible = show and flat
	if not show:
		if _board_vr_shown:
			_board_vr_shown = false
			var hud0 = get_node_or_null("HUD")
			if hud0 != null and hud0.has_method("update_leaderboard_vr"):
				hud0.update_leaderboard_vr([], "", "", false)
		return
	_board_vr_shown = true
	# the rows a few times a second, not every frame (with the board's in-place
	# updates this keeps multiplayer smooth)
	var now := OS.get_ticks_msec()
	# (in VR half as often: each change draws the headset's board panel again)
	var every: int = BOARD_EVERY_MS * (2 if Rhythia.vr else 1)
	if now - _board_built_at < every and (not flat or (_board != null and is_instance_valid(_board))):
		return
	_board_built_at = now
	lobby_score_title.text = "RESULTS" if showing_round_results else "LEADERBOARD"

	var rows = []
	if lobby_manager.players.size() > 0:
		for p in lobby_manager.players:
			rows.append({
				"name": Globals.s(p.get("name", "Player")),
				"score": int(p.get("score", 0)),
				"misses": int(p.get("misses", 0)),
				"accuracy": float(p.get("accuracy", 0.0)),
				"is_host": bool(p.get("is_host", false)),
				"is_you": int(p.get("peer_id", -1)) == lobby_manager.local_peer_id,
				"peer_id": int(p.get("peer_id", -1)),
				"alive": not bool(p.get("failed", false)),
				"tag_text": Globals.s(p.get("tag_text", "")),
				"tag_color": Globals.s(p.get("tag_color", "")),
				"avatar_url": Globals.s(p.get("avatar_url", "")),
				"finished": bool(p.get("finished", false)),
				"trophies": int(p.get("trophies", 0)) if (p.get("trophies") is int or p.get("trophies") is float) else 0,
			})
	else:
		rows.append({
			"name": "You", "score": score, "misses": misses,
			"accuracy": (float(hits) / float(total_notes)) if total_notes > 0 else 0.0,
			"is_host": false, "is_you": true, "peer_id": -1, "alive": not ending,
			"tag_text": "", "tag_color": "", "avatar_url": "", "finished": false,
		})

	rows.sort_custom(self, "_sort_lobby_player_stats")
	# a big lobby (up to 100): the top BOARD_ROWS and you, each with their real place
	var more := 0
	if rows.size() > BOARD_ROWS:
		var top := []
		for i in rows.size():
			rows[i]["rank"] = i + 1
			if i < BOARD_ROWS or rows[i].is_you:
				top.append(rows[i])
		more = rows.size() - top.size()
		rows = top

	# the board in the Online menu's look (LobbyBoard.gd); in VR also on a
	# panel beside the left grid panel (HUD.gd)
	var title := "Results" if showing_round_results else "Leaderboard"
	var footer := _results_countdown_label.text if showing_round_results else ""
	if more > 0:
		var more_text := "and %d more player%s" % [more, "" if more == 1 else "s"]
		footer = more_text if footer == "" else more_text + "  ·  " + footer
	if flat:
		_ensure_board()
		_board.set_board(rows, title, footer, showing_round_results and not Rhythia.vr)
		_layout_lobby_score_ui()
	var hud = get_node_or_null("HUD")
	if hud != null and hud.has_method("update_leaderboard_vr"):
		hud.update_leaderboard_vr(rows, title, footer, true)

var _board = null # LobbyBoard.gd (on the screen)
const BOARD_EVERY_MS := 150
const BOARD_ROWS := 10 # (a bigger lobby shows these and you)
var _board_built_at := -100000
# Tab hides / shows the board while playing (when not watching someone: then
# Tab switches the view, HUD.gd)
var board_hidden := false
func _unhandled_input(event):
	if event is InputEventKey and event.pressed and not event.echo and event.scancode == KEY_TAB \
			and _board != null and is_instance_valid(_board) and lobby_score_canvas != null and lobby_score_canvas.visible:
		board_hidden = not board_hidden
		_layout_lobby_score_ui()
		get_tree().set_input_as_handled()
var _board_vr_shown := false
func _ensure_board():
	if _board != null and is_instance_valid(_board):
		return
	lobby_score_panel.visible = false # (the old one: replaced)
	_board = load("res://scripts/game/LobbyBoard.gd").new()
	_board.name = "Board"
	lobby_score_canvas.add_child(_board)
	_board.continue_button.connect("pressed", self, "_finish_round_results")
	_board.connect("row_clicked", self, "_on_board_row")
	_board.connect("changed", self, "_layout_lobby_score_ui")

func _on_board_row(peer_id: int):
	var hud = get_node_or_null("HUD")
	if hud != null and hud.spectating and peer_id != -1:
		hud.spectate_specific_player(peer_id)

const LOBBY_SCORE_WIDTH_NORMAL: float = 220.0
const LOBBY_SCORE_WIDTH_SPIN: float = 190.0

func _layout_lobby_score_ui():
	if _board == null or not is_instance_valid(_board):
		return
	var viewport_size = get_viewport().size
	var target_width = LOBBY_SCORE_WIDTH_SPIN if Rhythia.spin_now() else LOBBY_SCORE_WIDTH_NORMAL
	_board.rect_min_size.x = target_width
	var panel_size = _board.get_combined_minimum_size()
	panel_size.x = target_width
	_board.rect_size = panel_size
	# small, in the top left corner, out of the way of the HUD panels (the
	# results stay in the middle of the left side)
	_board.visible = showing_round_results or not board_hidden
	if showing_round_results:
		_board.rect_position = Vector2(16, (viewport_size.y - panel_size.y) / 2.0)
	else:
		_board.rect_position = Vector2(10, 10)

func _accuracy_color(acc: float) -> Color:
	if acc >= 0.95: return Color(0.4, 0.9, 0.6)
	if acc >= 0.85: return Color(0.95, 0.85, 0.3)
	if acc >= 0.7: return Color(0.95, 0.6, 0.3)
	return Color(0.9, 0.35, 0.35)

func _sync_lobby_stats():
	var lobby_manager = _get_lobby_manager()
	if lobby_manager == null or not lobby_manager.broadcasting():
		return
	lobby_manager.update_player_stats(score, hits, misses, total_notes)

func show_round_results():
	if showing_round_results:
		return
	showing_round_results = true
	_results_time_left = ROUND_RESULTS_AUTO_CONTINUE_SEC
	_results_continue_button.visible = true
	_results_countdown_label.visible = true
	get_tree().paused = false

func _finish_round_results():
	if not showing_round_results:
		return
	showing_round_results = false
	_results_continue_button.visible = false
	_results_countdown_label.visible = false
	var lobby_manager = _get_lobby_manager()
	if lobby_manager != null:
		lobby_manager.reset_lobby_round()
	get_tree().paused = false
	black_fade_target = true
	get_tree().change_scene("res://scenes/loaders/menuload.tscn")

func _process(delta):
	_update_lobby_score_ui()
	if showing_round_results:
		_results_time_left -= delta
		_results_countdown_label.text = "Returning to lobby in %d..." % int(max(0, ceil(_results_time_left)))
		if _results_time_left <= 0:
			_finish_round_results()

	if not Rhythia.queue_active and $Spawn.ms > last_ms:
		passed = true

		head.get_node("EyeL").visible = false
		head.get_node("HappyL").visible = true

		head.get_node("EyeR").visible = false
		head.get_node("HappyR").visible = true

	if passed:
		$Avatar/ArmR.translation.y += (1 - $Avatar/ArmR.translation.y) * 0.01

	if not ending:
		if Input.is_action_pressed("give_up"):
			giving_up += delta / 0.6
			if giving_up >= 1:
				if not Rhythia.queue_active and $Spawn.ms > last_ms: end(Globals.END_PASS)
				else: end(Globals.END_GIVEUP)
		else:
			giving_up = 0
	elif _watching_from_tab():
		# watching someone from the Spectate tab: holding give up stops watching
		if Input.is_action_pressed("give_up"):
			giving_up += delta / 0.6
			if giving_up >= 1:
				giving_up = 0
				leave_watching()
		else:
			giving_up = 0
	elif _in_lobby_match():
		# out of a lobby match: hold give up again to leave the lobby (once the
		# hold that gave up has been let go)
		if not Input.is_action_pressed("give_up"):
			_leave_armed = true
			giving_up = 0
		elif _leave_armed:
			giving_up += delta / 0.6
			if giving_up >= 1:
				giving_up = 0
				leave_lobby_match()

	# Replays with the scrub bar pause through NoteManager.set_viewer_paused on the
	# same key; toggling the tree too made space need 4 presses to pause and resume.
	if Rhythia.replaying and Input.is_action_just_pressed("pause") and (Rhythia.replay.autoplayer or Rhythia.replay.sv == 1):
		get_tree().paused = not get_tree().paused

	if get_tree().paused:
		$Spawn.last_usec = OS.get_ticks_usec()


	if black_fade_target and black_fade != 1:
		black_fade = min(black_fade + (delta / 0.3), 1)
		$BlackFade.color = Color(0, 0, 0, black_fade)
	elif not black_fade_target and black_fade != 0:
		black_fade = max(black_fade - (delta / (0.12 if _quick_in else (0.25 if _watching_from_tab() else 0.75))), 0) # (watching or a retry: in quickly)
		$BlackFade.color = Color(0, 0, 0, black_fade)
	$BlackFade.visible = (black_fade != 0)

	lobby_score_timer += delta
	if lobby_score_timer >= 0.25:
		lobby_score_timer = 0.0
		_sync_lobby_stats()

func linstep(a: float, b: float, x: float):
	if a == b: return float(x >= a)
	return clamp(abs((x - a) / (b - a)), 0, 1)

func get_point_amt() -> int:
	var spd = clamp(((speed_multi - 1) * 1.5) + 1, 0, 1.9)

	var hitbox_diff = Rhythia.note_hitbox_size - 1.14
	var hbo = clamp(linstep(1.14, 0, hitbox_diff), 0, 1)

	var hitwin_diff = Rhythia.note_hitbox_size - 55
	var hwi = clamp(linstep(55, 0, hitwin_diff), 0, 1)

	var mod = 1

	return int(floor((50 * spd * min(hbo, hwi) * mod) + 0.5) * combo_level)

func _recompute_score_state(all_notes: Array, resolved_count: int):
	score = 0
	combo = 0
	combo_level = 1
	lvl_progress = 0
	hits = 0
	misses = 0
	total_notes = 0
	max_combo = 0
	energy = max_energy
	song_has_failed = false
	for i in range(resolved_count):
		total_notes += 1
		if all_notes[i][2] == Globals.NSTATE_HIT:
			hits += 1
			if not Rhythia.mod_no_regen: energy = clamp(energy + energy_per_hit * (COOP_HEAL if Rhythia.coop_now else 1.0), 0, max_energy) # (co-op: half: COOP_HEAL)
			combo += 1
			if combo > max_combo: max_combo = combo
			if combo_level != 8:
				lvl_progress += 1
			if combo_level != 8 and lvl_progress == 10:
				lvl_progress = 0
				combo_level += 1
				if combo_level == 8: lvl_progress = 10
			score += get_point_amt()
		else:
			misses += 1
			energy = clamp(energy - 1, 0, max_energy)
			combo = 0
			lvl_progress = 0
			if combo_level != 1: combo_level -= 1
	update_hud()

# co-op: health back per hit, of what a solo hit gives. Either of you hitting
# a note is a hit, so only the notes you both miss cost health: with full
# healing as well it hardly ever ran out
const COOP_HEAL := 0.5

func hit(col):
	if ending: return
	emit_signal("hit", col)
	hits += 1
	total_notes += 1
	# (the lobby gets your stats 4 times a second from _process, not on every
	# note: one message per note, sent on to every player, lagged matches)
	if not Rhythia.mod_no_regen: energy = clamp(energy + energy_per_hit * (COOP_HEAL if Rhythia.coop_now else 1.0), 0, max_energy) # (co-op: half: COOP_HEAL)
	combo += 1

	if combo > max_combo: max_combo = combo

	var points = get_point_amt()
	if combo_level != 8:
		lvl_progress += 1
	if combo_level != 8 and lvl_progress == 10:
		lvl_progress = 0
		combo_level += 1
		if combo_level == 8: lvl_progress = 10
	update_hud()

	if Rhythia.hit_fov:
		# Camera only accepts 1..179 (anything else is rejected with an error,
		# e.g. on every hit in Exponential mode with the default amplifier)
		if Rhythia.hit_fov_instant:
			$"../Camera".fov = clamp(Rhythia.get("fov") - Rhythia.hit_fov_amplifier, 1, 179)
		elif Rhythia.hit_fov_additive:
			$"../Camera".fov = clamp($"../Camera".fov + Rhythia.hit_fov_amplifier, 1, 179)
		elif Rhythia.hit_fov_exponential:
			$"../Camera".fov = clamp($"../Camera".fov * Rhythia.hit_fov_amplifier, 1, 179)
		else:
			$"../Camera".fov = clamp(Rhythia.get("fov") - Rhythia.hit_fov_amplifier, 1, 179)

	score += points
	return points

# co-op: your partner failed (your shared health ran out on their screen
# first): you fail with them
func _on_lobby_player_failed(peer_id: int):
	var lm = get_node_or_null("/root/LobbyManager")
	if ending or lm == null or not lm.coop_on() or peer_id == lm.local_peer_id or Rhythia.replaying:
		return
	if not $Spawn.active or ($Spawn.Grid != null and $Spawn.Grid.spectating):
		return
	end(Globals.END_FAIL)

func miss(col):
	if ending: return
	emit_signal("miss", col)
	misses += 1
	total_notes += 1
	energy = clamp(energy - 1, 0, max_energy)
	combo = 0
	lvl_progress = 0
	if combo_level != 1: combo_level -= 1
	update_hud()
	if energy == 0:
		if Rhythia.mod_nofail:
			if not song_has_failed:
				song_has_failed = true
				Rhythia.fail_asp.play()
		elif _replay_went_on():
			pass # (watching a replay whose run didn't fail here: it plays on)
		else:
			end(Globals.END_FAIL)

# Watching a replay, health ran out, but the run it was recorded from went on:
# the replay has hits and misses for notes after this moment. (Very rarely the
# playback's health came out lower than the run's, and the replay "failed"
# halfway through a map that was passed.) A run that really failed here has
# nothing recorded after it, and the replay still fails where it did.
var _replay_last_note_ms = null
func _replay_went_on() -> bool:
	if not Rhythia.replaying or Rhythia.replay == null or Rhythia.replay.autoplayer or Rhythia.replay.sv == 1:
		return false
	if _replay_last_note_ms == null:
		_replay_last_note_ms = -1.0
		var spawn_notes = $Spawn.notes
		for nid in Rhythia.replay.note_results.keys():
			var i: int = int(nid)
			if i >= 0 and i < spawn_notes.size():
				_replay_last_note_ms = max(float(_replay_last_note_ms), float(spawn_notes[i][1]))
	return float(_replay_last_note_ms) > float($Spawn.ms)


func _exit_tree():
	Rhythia.trail("song scene: leaving") # (a crash while the song is torn down shows where)
	Rhythia.in_map = false
	Rhythia.no_delay_end() # (Experimental No Delay: your VSync and FPS cap back)
	if _desync_to_restore != null:
		# the death slowdown was cut short: don't leave desync correction off for the session
		Rhythia.disable_desync = _desync_to_restore
		_desync_to_restore = null

var _quick_in := false # (a retry: the black fade goes quickly)
func _ready():
	Rhythia.start_log("game")
	if Rhythia.has_meta("quick_retry"):
		_quick_in = true
		Rhythia.remove_meta("quick_retry")
	# Settings > VR > Grid size: the grid, notes and cursor bigger (never
	# smaller than the default), around the grid's middle (the world's centre);
	# the VR cursor works in the grid's own space (NoteManager.do_vr_cursor),
	# so aiming still lines up
	if Rhythia.vr and float(Rhythia.vr_grid_size) > 1.001:
		scale = Vector3.ONE * min(2.0, float(Rhythia.vr_grid_size))
	Rhythia.in_map = true
	Rhythia.no_delay_begin() # (Experimental No Delay, PC)
	_results_continue_button.connect("pressed", self, "_finish_round_results")
	Rhythia.song_end_pause_count = 0
	Rhythia.song_end_misses = 0
	if Rhythia.selected_song != null:
		Rhythia.check_xp_eligibility_notice(String(Rhythia.selected_song.id))
	get_tree().paused = true
	get_node("Spawn/Music").volume_db = Rhythia.music_volume_db
	if Rhythia.mod_sudden_death:
		max_energy = 1
	elif Rhythia.health_model == Globals.HP_OLD:
		energy_per_hit = 1
		if Rhythia.mod_extra_energy: max_energy = 10
		else: max_energy = 6
	elif Rhythia.health_model == Globals.HP_SOUNDSPACE:
		energy_per_hit = 0.5
		if Rhythia.mod_extra_energy: max_energy = 8
		else: max_energy = 5

	energy = max_energy

	if Rhythia.mod_drunk:
		var dk = preload("res://scripts/game/Drunk.gd").new()
		dk.name = "Drunk"
		dk.spawn = $Spawn
		add_child(dk)

	if Rhythia.mod_rotate_right or Rhythia.mod_rotate_left:
		var rt = preload("res://scripts/game/Rotate.gd").new()
		rt.name = "Rotate"
		rt.game = self
		rt.spawn = $Spawn
		rt.cursor = $Spawn/Cursor
		rt.dir = -1.0 if Rhythia.mod_rotate_right else 1.0
		add_child(rt)
	if Rhythia.flashlight_on():
		var fl = preload("res://scripts/game/Flashlight.gd").new()
		fl.name = "Flashlight"
		fl.setup($Spawn/Cursor, $Spawn)
		add_child(fl)

	Rhythia.start_log("world: %s" % (Rhythia.selected_space.id if Rhythia.selected_space else "?"))
	var spinst = Rhythia.loaded_world.instance()
	get_parent().call_deferred("add_child", spinst)
	spinst.name = "Space"
	if not Rhythia.vr and preload("res://scripts/BgLayers.gd").has_visible_layers():
		add_child(preload("res://scripts/game/BgLayersGame.gd").new())

	$BlackFade.visible = true
	$BlackFade.color = Color(0, 0, 0, black_fade)
	get_tree().paused = false

	$Spawn.connect("timer_update", self, "update_timer")

	$Spawn.connect("miss", self, "miss")
	var lm_coop = get_node_or_null("/root/LobbyManager")
	if lm_coop != null and lm_coop.has_method("coop_on") and lm_coop.coop_on() and not lm_coop.is_connected("player_failed", self, "_on_lobby_player_failed"):
		lm_coop.connect("player_failed", self, "_on_lobby_player_failed")
	Rhythia.start_log("loading map")
	loadMapFile()
	Rhythia.start_log("map loaded")


	Rhythia.update_rpc_song()
	Rhythia.trail("song start: status set; world %s, bg layers %s, hud %s, cursor %s" % [
		Rhythia.selected_space.id if Rhythia.selected_space else "?",
		preload("res://scripts/BgLayers.gd").has_visible_layers(),
		"faraway" if Rhythia.faraway_hud else "default",
		"custom" if File.new().file_exists(Globals.p("user://cursor.png")) or File.new().file_exists(Globals.p("user://cursor.gif")) else "default"])
	Rhythia.trail_frames(8)

	for i in range(4):
		yield(get_tree(), "idle_frame")
		Rhythia.trail("song start: frame %d processed" % (i + 1))
	black_fade_target = false
	$ForceMatLoad.visible = false
	Rhythia.start_log("playing")
	add_child(load("res://scripts/game/HitchLog.gd").new()) # (slow frames go to the trail)
	if not Rhythia.replaying and not Rhythia.vr:
		add_child(load("res://scripts/game/StartCheck.gd").new()) # (what this song is played with, and whether the mouse and HUD work: to the trail)
	if not Rhythia.replaying:
		_scan_processes() # (Cheat Engine finds for this song start over; nothing is scanned now)

	var lobby_manager = get_node_or_null("/root/LobbyManager")
	var is_late_join = lobby_manager != null and lobby_manager.consume_late_join_pending()

	# someone else's settings are on but this isn't spectating (the watch ended
	# while this song was loading): never play it with their settings
	var spec = load("res://scripts/SpectateSettings.gd")
	# (a leaderboard replay watched with the player's settings is fine:
	# ScoreHistoryPanel puts them on, "board_replay")
	var board_replay: bool = Rhythia.replaying and Rhythia.has_meta("board_replay")
	if not is_late_join and not board_replay and spec.active() and (lobby_manager == null or not lobby_manager.lobby_active):
		Rhythia.trail("watch ended while its song loaded: back to the menu")
		spec.restore()
		black_fade_target = true
		get_tree().paused = false
		get_tree().change_scene("res://scenes/loaders/menuload.tscn")
		return

	if lobby_manager != null and lobby_manager.lobby_active and not is_late_join:
		lobby_manager.send_view_settings() # for anyone who spectates you
		_wait_for_all_players_loaded(lobby_manager)
	else:
		$Spawn.active = true
		if lobby_manager != null and not lobby_manager.lobby_active:
			lobby_manager.send_solo_view_settings() # for anyone who starts watching (Spectate tab)
			if not Rhythia.replaying:
				lobby_manager.send_play_started() # (a restart: whoever watches moves to this play)

	if is_late_join:
		$Spawn.active = false
		ending = true
		# the player picked before this load (switching settings), if still playing
		var target_peer_id = lobby_manager.consume_spectate_target()
		var still_there = false
		for p in lobby_manager.players:
			if int(p.get("peer_id", -1)) == target_peer_id and not bool(p.get("failed", false)):
				still_there = true
		if not still_there:
			target_peer_id = lobby_manager.get_first_place_peer_id()
		var hud = get_node("HUD")
		if hud != null:
			if target_peer_id != -1:
				hud.enter_spectate_mode(target_peer_id)
			else:
				hud._end_spectate_and_return_to_lobby() # nobody left to watch

var _waiting_for_players_canvas: CanvasLayer = null

func _wait_for_all_players_loaded(lobby_manager):
	var canvas = CanvasLayer.new()
	canvas.layer = 100
	var label = Label.new()
	label.text = "Waiting for players"
	label.anchor_left = 0.5
	label.anchor_right = 0.5
	label.anchor_top = 0.5
	label.anchor_bottom = 0.5
	label.margin_left = -200
	label.margin_right = 200
	label.margin_top = -20
	label.margin_bottom = 20
	label.align = Label.ALIGN_CENTER
	label.add_font_override("font", load("res://assets/font/Lato/Lato-Bold.ttf"))
	label.add_color_override("font_color_shadow", Color(0, 0, 0, 1))
	label.add_constant_override("shadow_offset_x", 2)
	label.add_constant_override("shadow_offset_y", 2)
	canvas.add_child(label)
	add_child(canvas)
	_waiting_for_players_canvas = canvas

	lobby_manager.connect("all_players_loaded", self, "_on_all_players_loaded")
	lobby_manager.report_round_loaded()
	var t = get_tree().create_timer(15.0)
	t.connect("timeout", self, "_on_wait_for_players_timeout")

func _on_all_players_loaded():
	_begin_round_after_wait()

func _on_wait_for_players_timeout():
	_begin_round_after_wait()

func _begin_round_after_wait():
	if $Spawn.active:
		return
	if is_instance_valid(_waiting_for_players_canvas):
		_waiting_for_players_canvas.queue_free()
	_waiting_for_players_canvas = null
	$Spawn.active = true
