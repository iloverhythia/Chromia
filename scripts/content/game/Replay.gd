extends Resource
class_name Replay

const file_sig: PoolByteArray = PoolByteArray([83, 115, 42, 82])
const current_sv: int = 4
var debug: bool = false

var dance: DanceMover
var song: Song
var past_cursor_positions: Array = []
var cursor_positions: Array = []
var past_triggers: Array = []
var triggers: Array = []
var note_results: Dictionary = {}
var hit_rms: Dictionary = {} # note id -> replay ms of the cursor sample just before its hit (_lead_in_from_hits)
var miss_rms: Array = [] # replay ms of each miss (the cursor sample just before it), for the red marks on the replay bar (ReplayControls.gd)
var settings: Dictionary = {}

var id: String
var sv: int = 2

var file: File = File.new()
var recording: bool = false
var loaded: bool = false
var autoplayer: bool = false
var end_ms: float = 0
# The player's lead-in (ms; 0 = not known). The replay's clock starts with it,
# so it plays with this one, not the watcher's (Savia.gd lead_in_ms): with
# another, the cursor, pauses and skips were off the notes. Saved in the
# header's spare 8 bytes (other readers skip them); older replays: worked out
# from the hits (_guess_lead_in).
var lead_in_ms: float = 0

var read_start_offset: int = 0

# Fingers on the screen (phones), for the touch indicator when watching:
# [rms, kind, finger, x, y] with x/y in screen pixels of the recording
# (touch_screen). Saved after RS_END, where other replay readers stop, so
# replays with touches still open everywhere.
const TOUCH_SIG := PoolByteArray([67, 84, 67, 72]) # "CTCH"
const TOUCH_DOWN := 0
const TOUCH_MOVE := 1
const TOUCH_UP := 2
var touches: Array = []
var touch_screen: Vector2 = Vector2.ZERO

func replay_error(txt: String):
	Rhythia.get_tree().paused = true
	Globals.confirm_prompt.s_alert.play()
	Globals.confirm_prompt.open(txt, "Error", [{text = "OK"}])
	yield(Globals.confirm_prompt, "option_selected")
	Globals.confirm_prompt.s_back.play()
	Globals.confirm_prompt.close()
	yield(Globals.confirm_prompt, "done_closing")
	Rhythia.just_ended_song = false
	Rhythia.get_tree().change_scene("res://scenes/loaders/menuload.tscn")

var debug_label: Label

var debug_txt = {}

signal progress
signal done_loading

func update_debug_text():
	if debug:
		var txt: String = "-- replay debug --"
		for k in debug_txt.keys():
			txt += "\n%s: %s" % [k, String(debug_txt[k])]
		debug_label.text = txt
		debug_label.raise()

func read_data(from_path: String = ""):
	print("reading data")
	if not loaded:
		if debug:
			if Globals.get_tree().root.has_node("ReplayDebug"):
				debug_label = Globals.get_tree().root.get_node("ReplayDebug")
			else:
				debug_label = Label.new()
				Globals.get_tree().root.add_child(debug_label)
				debug_label.set("custom_fonts/font", load("res://assets/font/debug.tres"))
				debug_label.name = "ReplayDebug"
				debug_label.rect_position = Vector2(10, 10)
				debug_label.rect_scale = Vector2(0.5, 0.5)
				debug_label.text = "-- replay debug --"
			debug_label.raise()

			debug_txt = {source_path = from_path}
			update_debug_text()

		if from_path:
			var err: int = file.open(from_path, File.READ)

			debug_txt.autoplayer = false
			update_debug_text()

			if err != OK:
				replay_error("The replay could not be read. You will now be returned to the main menu.\n(file open error %s)" % err)
				return
			if file.get_buffer(4) != file_sig:
				file.close()
				replay_error("The replay is corrupted. You will now be returned to the main menu.\n(check failed)")
				return

			sv = file.get_16()
			print(sv)
			print(sv)
			print(sv)
			print(sv)
			print(sv)
			print(sv)
			print(sv)
			print(sv)
			print(sv)
			print(sv)
			print(sv)
			print(sv)
			print(sv)
			print(sv)
			print(sv)
			print(sv)
			print(sv)
			print(sv)
			print(sv)
			print(sv)
			print(sv)
			print(sv)

			debug_txt.sv = sv
			update_debug_text()

			if sv > current_sv or sv == 0:
				file.close()
				replay_error("The replay is corrupted. You will now be returned to the main menu.\n(invalid file version)")
				return

			var reserved_1: int = file.get_64()
			debug_txt.reserved_1 = reserved_1
			if reserved_1 >= 100 and reserved_1 <= 60000:
				lead_in_ms = float(reserved_1)
			if sv >= 4: debug_txt.replay_hwid = file.get_line()
			id = file.get_line()
			var song_id = id.substr(0, id.find_last(".")).substr(0, id.find_last("."))
			# (loose: the same map can have another id on the player's computer)
			var fsong = Rhythia.registry_song.get_song_loose(song_id)
			# the website's game view: the map it downloaded for this replay
			if Engine.has_meta("web_replay_song") and Engine.get_meta("web_replay_song") != null:
				fsong = Engine.get_meta("web_replay_song")

			debug_txt.replay_id = id
			debug_txt.song_id = song_id
			update_debug_text()

			if not fsong:
				file.close()
				replay_error("Could not find the song used by this replay. You will now be returned to the main menu.\n(song id: %s)" % song_id)
				return

			song = fsong
			Rhythia.selected_song = fsong
			var state_str = file.get_line()
			var state = Rhythia.parse_pb_str(state_str)
			debug_txt.state_str_after_offset = file.get_position()
			Rhythia.apply_state(state)
			debug_txt.state_str = state_str
			debug_txt.state = state

			if sv >= 3:
				settings.approach_rate = file.get_float()
				settings.spawn_distance = file.get_float()
				settings.fade_length = file.get_float()
				settings.parallax = file.get_float()
				settings.ui_parallax = file.get_float()
				settings.grid_parallax = file.get_float()
				settings.fov = file.get_float()
				settings.cam_unlock = file.get_8() == 1
				settings.edge_drift = file.get_float()

			debug_txt.reserved_2 = file.get_8()
			end_ms = float(file.get_32())
			debug_txt.end_ms = end_ms
			update_debug_text()

			var sigcount = file.get_32()
			debug_txt.sigcount = sigcount
			update_debug_text()

			if sigcount == 0:
				file.close()
				replay_error("The replay is corrupted. You will now be returned to the main menu.\n(signal count is zero)")
				return

			read_start_offset = file.get_position()
			debug_txt.read_start_offset = read_start_offset
			update_debug_text()

			var kind: int = file.get_8()
			print(kind)
			var i = 0
			var cursor_unrev = []
			while kind != Globals.RS_END:
				# A cut-off file reads as endless zeros (= cursor signals): loading never finished
				if file.eof_reached():
					file.close()
					replay_error("The replay is corrupted. You will now be returned to the main menu.\n(file ends early)")
					return
				i += 1
				debug_txt.kind = kind
				debug_txt.i = i
				update_debug_text()
				if fmod(i, 70) == 0:
					emit_signal("progress", (float(i) / float(sigcount)) * 0.6)
					yield(Rhythia.get_tree(), "idle_frame")

				if kind == Globals.RS_CURSOR:
					var ms = file.get_32()
					_last_cursor_ms = int(ms)
					var c = Vector3(file.get_float(), file.get_float(), ms)
					debug_txt.c = c
					cursor_unrev.append(c)

				elif kind == Globals.RS_PAUSE and sv >= 2:
					var ms = file.get_32()
					triggers.append([ms, Globals.RS_PAUSE])

				elif kind == Globals.RS_START_UNPAUSE and sv >= 2:
					var ms = file.get_32()
					triggers.append([ms, Globals.RS_START_UNPAUSE])

				elif kind == Globals.RS_CANCEL_UNPAUSE and sv >= 2:
					var ms = file.get_32()
					triggers.append([ms, Globals.RS_CANCEL_UNPAUSE])

				elif kind == Globals.RS_SKIP and sv >= 2:
					var ms = file.get_32()
					triggers.append([ms, Globals.RS_SKIP])

				elif kind == Globals.RS_FINISH_UNPAUSE and sv >= 2:
					var ms = file.get_32()
					triggers.append([ms, Globals.RS_FINISH_UNPAUSE])

				elif kind == Globals.RS_GIVEUP and sv >= 2:
					var ms = file.get_32()
					triggers.append([ms, Globals.RS_GIVEUP])

				elif kind == Globals.RS_HIT and sv >= 2:
					var nid = file.get_32()
					note_results[nid] = true
					hit_rms[nid] = _last_cursor_ms

				elif kind == Globals.RS_MISS and sv >= 2:
					var nid = file.get_32()
					note_results[nid] = false
					miss_rms.append(_last_cursor_ms)

				else:
					file.close()
					replay_error("The replay is corrupted. You will now be returned to the main menu.\n(invalid signal type %s)" % kind)
					return
				kind = file.get_8()
			if sv != 1 and note_results.size() == 0:
				file.close()
				replay_error("The replay is corrupted. You will now be returned to the main menu.\n(no note data)")
				return

			cursor_positions = cursor_unrev
			# the hits say where the song was (each comes right after the cursor
			# sample it happened at): their lead-in, when there are enough of them.
			# It wins over a saved one that's clearly off, and over the guess.
			var from_hits: float = _lead_in_from_hits() if sv >= 2 else 0.0
			if from_hits > 0.0 and (lead_in_ms <= 0 or abs(from_hits - lead_in_ms) > 60.0):
				print("[replay] lead-in from the hits: %d ms (saved: %d)" % [from_hits, lead_in_ms])
				lead_in_ms = from_hits
			if lead_in_ms <= 0 and sv >= 2:
				lead_in_ms = _guess_lead_in()
			debug_txt.lead_in_ms = lead_in_ms
			var after_notes: int = file.get_position()
			_read_touches()
			if touches.empty():
				file.seek(after_notes) # (no touch block: the VR one may start here)
			_read_vr()
			emit_signal("progress", 1.0)

			debug_txt.noteres_amt = note_results.size()
			debug_txt.cur_amt = cursor_positions.size()
			debug_txt.trig_amt = triggers.size()
			update_debug_text()

			print("nr: ", note_results.size())
			print("cur: ", cursor_positions.size())
			print("tr: ", triggers.size())
			emit_signal("done_loading")
			loaded = true
		else:
			autoplayer = true
			debug_txt.autoplayer = true
			update_debug_text()
			song = Rhythia.selected_song
			Rhythia.lock_song_notes(song) # movers read the map's notes; the star rater may be too
			if Rhythia.get("realistic_autoplay") == true:
				dance = load("res://scripts/cursordance/Human.gd").new(song)
			else:
				dance = BouncyDanceMover.new(song)
			Rhythia.unlock_song_notes(song)


































			end_ms = Rhythia.selected_song.last_ms
			yield(Rhythia.get_tree(), "idle_frame")
			emit_signal("done_loading")
			loaded = true


var last_ms: float = -100000000000
var last_pos_offset: int = 0

# A replay from before the lead-in was saved: the lead-in (the setting's
# steps, 500 - 10000 ms) that puts the recorded cursor on the most hit notes,
# before anything (a pause, a skip) moves the clock. 0 when it can't tell
# (then the watcher's own plays, as before).
func _guess_lead_in() -> float:
	if cursor_positions.size() < 2 or song == null or Rhythia.mod_360 or Rhythia.mod_reverse:
		return 0.0
	Rhythia.lock_song_notes(song)
	var got = song.read_notes()
	Rhythia.unlock_song_notes(song)
	if not (got is Array) or got.empty():
		return 0.0
	var all: Array = got.duplicate()
	all.sort_custom(self, "_by_note_ms") # (the order NoteManager numbers them in)
	var first_trigger: float = INF
	for t in triggers:
		first_trigger = min(first_trigger, float(t[0]))
	var speed: float = Globals.speed_multi[Rhythia.mod_speed_level]
	var spread: float = Rhythia.hr_spread() if Rhythia.hr_on() else 1.0
	var hbs: float = Rhythia.note_hitbox_size / 2.0 * 1.25
	# the hit notes: map time and where they are, as the cursor is recorded
	var hits := []
	var nid := 0
	for n in all:
		if float(n[2]) < Rhythia.start_offset:
			continue
		if note_results.get(nid, false):
			var p := Vector2(float(n[0]), float(n[1]))
			p = (p - Vector2(1, 1)) * spread + Vector2(1, 1)
			if Rhythia.mod_mirror_x: p.x = 2 - p.x
			if Rhythia.mod_mirror_y: p.y = 2 - p.y
			p = Rhythia.flip_note_xy(p.x, p.y)
			hits.append([(float(n[2]) - Rhythia.start_offset) / speed, p])
			if hits.size() >= 400:
				break
		nid += 1
	var best_l := 0.0
	var best := 0
	var checked := 0
	var l := 500.0
	while l <= 10000.0:
		var score := 0
		var count := 0
		for h in hits:
			var t: float = l + h[0]
			if t >= first_trigger:
				break
			count += 1
			var c: Vector2 = _cursor_at(t)
			if abs(c.x - h[1].x) <= hbs and abs(c.y - h[1].y) <= hbs:
				score += 1
		if score > best:
			best = score
			best_l = l
			checked = count
		l += 100.0
	if best < 8 or best < checked * 0.3:
		return 0.0
	print("[replay] lead-in worked out: %d ms (%d of %d hits)" % [best_l, best, checked])
	return best_l

var _last_cursor_ms := 0

# The lead-in from the hits before anything (a pause, a skip) moves the clock:
# the song is at (start - lead-in x speed) + replay ms x speed, and a hit is
# within the hit window of its note, so the middle of (start + rms x speed -
# note time) / speed over the hits is the lead-in. 0 when there are too few.
func _lead_in_from_hits() -> float:
	if hit_rms.size() < 8 or song == null or Rhythia.mod_reverse:
		return 0.0
	Rhythia.lock_song_notes(song)
	var got = song.read_notes()
	Rhythia.unlock_song_notes(song)
	if not (got is Array) or got.empty():
		return 0.0
	var all: Array = got.duplicate()
	all.sort_custom(self, "_by_note_ms") # (the order NoteManager numbers them in)
	var first_trigger: float = INF
	for t in triggers:
		first_trigger = min(first_trigger, float(t[0]))
	var speed: float = Globals.speed_multi[Rhythia.mod_speed_level]
	var leads := []
	var nid := 0
	for n in all:
		if float(n[2]) < Rhythia.start_offset:
			continue
		if hit_rms.has(nid):
			var rms: float = float(hit_rms[nid])
			if rms < first_trigger:
				leads.append((Rhythia.start_offset + rms * speed - float(n[2])) / speed)
		nid += 1
	if leads.size() < 8:
		return 0.0
	leads.sort()
	var mid: float = leads[leads.size() / 2]
	# (the cursor sample comes a little before the hit: about half a sample later)
	return mid if mid >= 50.0 and mid <= 60000.0 else 0.0

func _by_note_ms(a, b):
	if a[2] == b[2]:
		return String(a) < String(b)
	return a[2] < b[2]

# the recorded cursor at replay time t (between its two samples)
func _cursor_at(t: float) -> Vector2:
	var lo := 0
	var hi: int = cursor_positions.size() - 1
	if t <= cursor_positions[0].z:
		return Vector2(cursor_positions[0].x, cursor_positions[0].y)
	if t >= cursor_positions[hi].z:
		return Vector2(cursor_positions[hi].x, cursor_positions[hi].y)
	while hi - lo > 1:
		var mid: int = (lo + hi) / 2
		if cursor_positions[mid].z <= t: lo = mid
		else: hi = mid
	var a: Vector3 = cursor_positions[lo]
	var b: Vector3 = cursor_positions[hi]
	var v: float = clamp(inverse_lerp(a.z, b.z, t), 0, 1) if b.z > a.z else 1.0
	return Vector2(lerp(a.x, b.x, v), lerp(a.y, b.y, v))

func get_cursor_position(ms: float):
	if autoplayer:
		return Vector2(1, -1) * dance.update(ms)
	var n = cursor_positions.size()
	if n == 0:
		return Vector2(1, -1)
	var ap: Vector3
	var bp: Vector3
	if ms <= cursor_positions[0].z:
		ap = Vector3(1, -1, -3000 * Globals.speed_multi[Rhythia.mod_speed_level])
		bp = cursor_positions[0]
		last_pos_offset = 0
	elif ms >= end_ms:
		# (past the end the cursor stays where it was: it used to glide in a
		# straight line back to the middle, seen at the end of every video)
		ap = cursor_positions[n - 1]
		bp = ap
		last_pos_offset = n - 1
	else:
		var lo: int = 0
		var hi: int = n - 1
		if last_pos_offset >= 0 and last_pos_offset < n - 1 and cursor_positions[last_pos_offset].z <= ms and cursor_positions[last_pos_offset + 1].z >= ms:
			lo = last_pos_offset
			hi = last_pos_offset + 1
		else:
			while hi - lo > 1:
				var mid = (lo + hi) / 2
				if cursor_positions[mid].z <= ms: lo = mid
				else: hi = mid
		last_pos_offset = lo
		ap = cursor_positions[lo]
		bp = cursor_positions[hi]

	var a2 = Vector2(ap.x, ap.y)
	var b2 = Vector2(bp.x, bp.y)
	# a straight line between the recorded positions (they're samples in time:
	# easing in and out of each one put the cursor off its real path on fast
	# moves, most visibly at the hits)
	var v = clamp(inverse_lerp(ap.z, bp.z, ms), 0, 1) if bp.z > ap.z else 1.0
	return lerp(a2, b2, v)

var trigger_cursor: int = 0
func get_signals(ms: float) -> Array:
	var out: Array = []
	while trigger_cursor < triggers.size() and triggers[trigger_cursor][0] <= ms:
		out.append(triggers[trigger_cursor])
		trigger_cursor += 1
	if out.size() != 0: print("out ", out)
	return out

func reset_signal_cursor_to(ms: float):
	trigger_cursor = 0
	while trigger_cursor < triggers.size() and triggers[trigger_cursor][0] <= ms:
		trigger_cursor += 1

func get_all_triggers() -> Array:
	return triggers

func should_hit(nid: int) -> bool:
	if autoplayer: return true
	if not note_results.has(nid): return false
	return note_results[nid]


var endms_offset: int = 0
var sig_count: int = 0

var max_usec = 0
func store_cursor_pos(ms: float, x: float, y: float):
	if not recording: return
	var a = OS.get_ticks_usec()
	sig_count += 1
	file.store_8(Globals.RS_CURSOR)
	file.store_32(floor(ms))
	last_ms = max(last_ms, floor(ms))
	file.store_float(x)
	file.store_float(y)
	if debug:
		max_usec = max(max_usec, OS.get_ticks_usec() - a)

func note_miss(nid: int):
	if not recording: return
	var a = OS.get_ticks_usec()
	sig_count += 1
	file.store_8(Globals.RS_MISS)
	file.store_32(nid)
	if debug:
		print("note %s miss saved @ #%s, took %s usec" % [nid, sig_count, Globals.comma_sep(OS.get_ticks_usec() - a)])

func note_hit(nid: int):
	if not recording: return
	var a = OS.get_ticks_usec()
	sig_count += 1
	file.store_8(Globals.RS_HIT)
	file.store_32(nid)
	if debug:
		print("note %s hit saved @ #%s, took %s usec" % [nid, sig_count, Globals.comma_sep(OS.get_ticks_usec() - a)])

func store_sig(ms: float, sig: int):
	if not recording: return
	var a = OS.get_ticks_usec()
	sig_count += 1
	file.store_8(sig)
	file.store_32(floor(ms))
	if debug:
		print("signal %s saved @ #%s, ms %s, took %s usec" % [sig, sig_count, ms, Globals.comma_sep(OS.get_ticks_usec() - a)])

func store_pause(ms: float):
	if not recording: return
	var a = OS.get_ticks_usec()
	sig_count += 1
	file.store_8(Globals.RS_PAUSE)
	file.store_32(floor(ms))
	if debug:
		print("pause saved @ #%s, ms %s, took %s usec" % [sig_count, ms, Globals.comma_sep(OS.get_ticks_usec() - a)])

func store_giveup(ms: float):
	if not recording: return
	var a = OS.get_ticks_usec()
	sig_count += 1
	file.store_8(Globals.RS_GIVEUP)
	file.store_32(floor(ms))
	if debug:
		print("giveup saved @ #%s, ms %s, took %s usec" % [sig_count, ms, Globals.comma_sep(OS.get_ticks_usec() - a)])

func start_recording(with_song: Song):
	var a = OS.get_ticks_usec()
	var dt = OS.get_datetime()
	song = with_song
	id = "%s.%s-%s-%s_%s-%s-%s" % [song.id, dt.year, dt.month, dt.day, dt.hour, dt.minute, dt.second]
	var err: int = file.open(Globals.p("user://replays/%s.sspre" % id), File.WRITE)
	if err != OK:
		# (e.g. a map id that isn't a valid file name, or a path too long for
		# Windows) writing to the unopened file errored on every frame of the song
		print("[replay] couldn't create the replay file (error %s), this play isn't recorded" % err)
		return
	file.store_buffer(file_sig)
	file.store_16(current_sv)
	file.store_64(int(Rhythia.lead_in_ms)) # (the lead-in: the replay's clock starts with it)
	file.store_line(Rhythia.get_hardware_id()) # hashed (never the raw device id)
	file.store_line(id)
	file.store_line(Rhythia.generate_pb_str())

	file.store_float(Rhythia.approach_rate)
	file.store_float(Rhythia.spawn_distance)
	file.store_float(Rhythia.fade_length)
	file.store_float(Rhythia.parallax)
	file.store_float(Rhythia.ui_parallax)
	file.store_float(Rhythia.grid_parallax)
	file.store_float(Rhythia.fov)
	if Rhythia.cam_unlock: file.store_8(1)
	else: file.store_8(0)
	file.store_float(Rhythia.edge_drift)

	file.store_8(0)
	endms_offset = file.get_position()
	file.store_32(0)
	file.store_32(0)
	recording = true
	if debug:
		print("Recording startup took %s usec" % [Globals.comma_sep(OS.get_ticks_usec() - a)])

func store_touch(ms: float, kind: int, finger: int, pos: Vector2, screen: Vector2):
	if not recording: return
	touch_screen = screen
	touches.append([int(floor(ms)), kind, finger, pos.x, pos.y])

func _write_touches():
	if touches.empty() or touch_screen.x <= 0 or touch_screen.y <= 0:
		return
	file.store_buffer(TOUCH_SIG)
	file.store_16(1) # version
	file.store_float(touch_screen.x)
	file.store_float(touch_screen.y)
	file.store_32(touches.size())
	for t in touches:
		file.store_32(t[0])
		file.store_8(t[1])
		file.store_8(t[2])
		file.store_16(int(clamp(round(t[3] / touch_screen.x * 65535.0), 0, 65535)))
		file.store_16(int(clamp(round(t[4] / touch_screen.y * 65535.0), 0, 65535)))

# VR: the head and hands (the same pose spectators get: which hand points,
# then head, left hand, right hand as position + rotation), for the website's
# first-person replay view. Saved after the touches as "CVRP": u16 version 1,
# u32 count, then u32 replay ms, u8 flags (1 = left handed), 21 i16 (positions
# in mm, rotations * 32767). Read back (_read_vr) for the replay player's
# first-person view of a VR play (HUD.gd replay_vr_on).
const VR_SIG := PoolByteArray([67, 86, 82, 80]) # "CVRP"
const VR_SAMPLE_MS := 30 # (it was 50: the hands moved in steps on a fast map)
var vr_samples: Array = []
var _vr_last_ms := -100000

func wants_vr_sample(ms: float) -> bool:
	return recording and ms - _vr_last_ms >= VR_SAMPLE_MS

func store_vr(ms: float, pose: Array):
	if not recording or pose.size() < 22:
		return
	_vr_last_ms = int(ms)
	vr_samples.append([int(max(0, floor(ms))), pose])

# Which hands they had (Settings > VR > Hands), right after the VR block as
# "CVRH": u16 version 1, then three u8-length strings: the kind ("paw",
# "custom", ...) and, for custom, the sha256 of vr_hand.obj and
# vr_hand_left.obj (uploaded like a spectator's: LobbyManager.upload_spectate_assets).
# Only when the server takes it (server_hello "replay_vr_hand": older servers
# refuse a replay with anything after the VR block).
const VR_HAND_SIG := PoolByteArray([67, 86, 82, 72]) # "CVRH"
var vr_hand := "" # the hands in a replay read back ("" = not in it)
var vr_hand_files := ["", ""] # [right sha256, left sha256] for custom

func _write_vr_hand():
	var lm = Engine.get_main_loop().root.get_node_or_null("LobbyManager") if Engine.get_main_loop() is SceneTree else null
	# (written connected or not, like the head and hands themselves: _write_vr)
	var kind := String(Rhythia.vr_hand)
	var shas := ["", ""]
	if kind == "custom":
		var spec = load("res://scripts/SpectateSettings.gd")
		for hf in spec.own_hand_files():
			shas[0 if hf[0] == "vr_hand_file" else 1] = String(spec.sha_of(hf[1]))
		if lm != null and lm.has_method("upload_spectate_assets"):
			lm.upload_spectate_assets() # (sent once; also when nobody may spectate)
	file.store_buffer(VR_HAND_SIG)
	file.store_16(1)
	for s in [kind, shas[0], shas[1]]:
		var b: PoolByteArray = String(s).left(64).to_ascii()
		file.store_8(b.size())
		file.store_buffer(b)

func _read_vr_hand():
	vr_hand = ""
	vr_hand_files = ["", ""]
	if file.get_len() - file.get_position() < 9 or file.get_buffer(4) != VR_HAND_SIG or file.get_16() != 1:
		return
	var parts := []
	for i in range(3):
		var n := int(file.get_8())
		if file.get_len() - file.get_position() < n:
			return
		parts.append(file.get_buffer(n).get_string_from_ascii())
	vr_hand = String(parts[0])
	if vr_hand == "custom":
		vr_hand_files = [String(parts[1]).to_lower(), String(parts[2]).to_lower()]
		# their models, downloaded into the cache like a spectator's (HUD.gd)
		var lm = Engine.get_main_loop().root.get_node_or_null("LobbyManager") if Engine.get_main_loop() is SceneTree else null
		if lm != null and lm.has_method("fetch_spectate_assets"):
			lm.fetch_spectate_assets({"vr_hand_file": vr_hand_files[0], "vr_hand_left_file": vr_hand_files[1]})

func _write_vr():
	if vr_samples.empty():
		return
	file.store_buffer(VR_SIG)
	file.store_16(1) # version
	file.store_32(vr_samples.size())
	for s in vr_samples:
		var pose: Array = s[1]
		file.store_32(s[0])
		file.store_8(1 if float(pose[0]) > 0.5 else 0)
		for part in range(3):
			var o: int = 1 + part * 7
			for k in range(7):
				var v: float = float(pose[o + k])
				var q: int = int(round(v * 1000.0)) if k < 3 else int(round(v * 32767.0))
				file.store_16(int(clamp(q, -32767, 32767)) & 0xFFFF) # (two's complement)
	_write_vr_hand()

# the VR block, if there is one: vr_samples = [[replay ms, pose (22 floats, as sent to spectators)], ...]
func _read_vr():
	vr_samples = []
	vr_hand = ""
	vr_hand_files = ["", ""]
	if file.get_len() - file.get_position() < 10:
		return
	if file.get_buffer(4) != VR_SIG or file.get_16() != 1:
		return
	var n := int(file.get_32())
	if n <= 0 or file.get_len() - file.get_position() < n * 47:
		return
	for i in range(n):
		var ms := int(file.get_32())
		var pose := [1.0 if file.get_8() & 1 else 0.0]
		for part in range(3):
			for k in range(7):
				var v := int(file.get_16())
				if v >= 32768:
					v -= 65536
				pose.append(float(v) / 1000.0 if k < 3 else float(v) / 32767.0)
		vr_samples.append([ms, pose])
	_read_vr_hand()
	# watched in VR's own view (not in a headset): the VR player's view settings,
	# put on now, before the song scene reads them (HUD.gd)
	if not vr_samples.empty() and not Rhythia.vr:
		load("res://scripts/game/HUD.gd").apply_replay_vr_view()

func _read_touches():
	touches = []
	if file.get_len() - file.get_position() < 18:
		return
	if file.get_buffer(4) != TOUCH_SIG:
		return
	if file.get_16() != 1:
		return
	touch_screen = Vector2(file.get_float(), file.get_float())
	var n := int(file.get_32())
	if n <= 0 or file.get_len() - file.get_position() < n * 10 or touch_screen.x <= 0 or touch_screen.y <= 0:
		touches = []
		return
	for i in range(n):
		var ms := int(file.get_32())
		var kind := file.get_8()
		var finger := file.get_8()
		var x := float(file.get_16()) / 65535.0 * touch_screen.x
		var y := float(file.get_16()) / 65535.0 * touch_screen.y
		touches.append([ms, kind, finger, x, y])

func end_recording():
	var a = OS.get_ticks_usec()
	recording = false
	if not file.is_open(): return # the replay file couldn't be created
	sig_count += 1
	file.store_8(Globals.RS_END)
	_write_touches()
	_write_vr()
	file.seek(endms_offset)
	file.store_32(last_ms)
	file.store_32(sig_count)
	file.close()
	if debug:
		print("Recording end took %s usec. Highest cursor save time was %s usec." % [Globals.comma_sep(OS.get_ticks_usec() - a), max_usec])
