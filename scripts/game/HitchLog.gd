extends Node

# Slow frames while playing a map go to the trail (logs/trail.txt), with what
# was going on, so a stutter can be traced: how long the frame took, the
# scripts' share of it, draw calls, objects, and the web requests running.
# At most MAX_LOGGED a song (a slow PC isn't flooded).

const SLOW_SEC := 0.05
const MAX_LOGGED := 40

var _logged := 0
var _skip := 30 # (the first frames of a song are slow anyway)

# The whole song in one line when it's left ("song perf: ..."): how many
# frames, the average rate, how many were slow and the slowest, the scripts'
# share, and what was on (VR, its refresh rate, the trail). With Settings >
# Experimental > Always show crash logs, the next start shows it with a Copy
# report button, so "it lags" comes with numbers.
var _frames := 0
var _time := 0.0
var _over_20 := 0
var _over_33 := 0
var _over_50 := 0
var _worst := 0.0
var _script_sum := 0.0
var _script_n := 0
var _script_at := 0.0
# frames that came late for the rate the device is at (over one and a half
# frames long), for Frame Smoothing's steady rate (SteadyRate.song_done)
const SteadyRate = preload("res://scripts/game/SteadyRate.gd")
var _hz := 0.0
var _late := 0
var _hz_frames := 0

# Small stutters: frames well over the usual one that are still under
# SLOW_SEC (at a thousand frames a second, a frame of 6 ms is one you feel,
# and nothing wrote it down). Counted for the whole song, with what can be
# told about each without costing anything: whether the game's own scripts
# took the time (this node runs first in a frame and its End child last) or
# it was outside them (drawing, the graphics driver, Windows, another
# program), and whether a message from the server was read in that frame
# (LobbyManager.last_msg). The song's line carries the count and the worst
# few, so a report of "small stutters" says where they come from.
const MINI_MIN_MS := 4.0
const MINI_KEPT := 5
var _usual := 0.0     # the usual frame (ms), slow ones left out
var _start_us := 0
var _end_us := 0
var _mini := 0
var _mini_scripts := 0
var _mini_msg := 0
var _mini_worst := [] # [ms, song s, scripts ms, note]
var _spawn = null

class End extends Node:
	var top
	func _ready():
		pause_mode = PAUSE_MODE_PROCESS
		process_priority = 90000
	func _process(_d):
		top._end_us = OS.get_ticks_usec()

func _mini_frame(delta: float, script_ms: float):
	var ms := delta * 1000.0
	if _usual <= 0.0:
		_usual = ms
		return
	if ms < max(MINI_MIN_MS, _usual * 2.5 + 2.0):
		_usual += (ms - _usual) * 0.02
		return
	_mini += 1
	var note := ""
	if script_ms >= ms * 0.5:
		_mini_scripts += 1
		note = "scripts"
	var lm = get_node_or_null("/root/LobbyManager")
	if lm != null and lm.get("last_msg") is Array and int(lm.last_msg[3]) == Engine.get_frames_drawn() - 1:
		_mini_msg += 1
		note += "%sserver message %s, %.1f KB, %.1f ms" % ["; " if note != "" else "", String(lm.last_msg[0]).left(60), int(lm.last_msg[1]) / 1024.0, int(lm.last_msg[2]) / 1000.0]
	if _mini_worst.size() >= MINI_KEPT and ms <= float(_mini_worst[_mini_worst.size() - 1][0]):
		return
	if _spawn == null or not is_instance_valid(_spawn):
		_spawn = get_parent().get_node_or_null("Spawn")
	var at: float = float(_spawn.ms) / 1000.0 if _spawn != null and "ms" in _spawn else -1.0
	var row := [ms, at, script_ms, note]
	var i := 0
	while i < _mini_worst.size() and float(_mini_worst[i][0]) >= ms:
		i += 1
	_mini_worst.insert(i, row)
	if _mini_worst.size() > MINI_KEPT:
		_mini_worst.pop_back()

func _mini_text() -> String:
	if _mini == 0:
		return "no small stutters (usual frame %.2f ms)" % _usual
	var worst := PoolStringArray()
	for r in _mini_worst:
		worst.append("%.0f ms at %.0f s (scripts %.1f ms%s)" % [r[0], r[1], r[2], ("; " + String(r[3])) if String(r[3]) != "" and String(r[3]) != "scripts" else ""])
	return "small stutters (4 ms or more and well over the usual %.2f ms): %d, the game's scripts in %d of them, a server message read in %d; worst: %s" % [_usual, _mini, _mini_scripts, _mini_msg, worst.join(", ")]

func _exit_tree():
	if _frames < 60 or _time <= 0.0:
		return
	var what := PoolStringArray()
	if Rhythia.vr:
		var hz := 0.0
		var cfg = Rhythia.get("vr_xr_config")
		if cfg != null and cfg.has_method("get_refresh_rate"):
			hz = float(cfg.get_refresh_rate())
		what.append("VR %s Hz%s, render scale %s, foveation %s" % [str(hz) if hz > 0 else "?", " (unlocked)" if Rhythia.vr_refresh_unlock else "", str(Rhythia.vr_render_scale), str(Rhythia.vr_foveation_now())])
	if Rhythia.cursor_trail:
		what.append("%s trail, detail %s, time %s" % ["smart" if Rhythia.smart_trail else "classic", str(Rhythia.trail_detail), str(Rhythia.trail_time)])
	else:
		what.append("no trail")
	var lm = get_node_or_null("/root/LobbyManager")
	if lm != null and bool(lm.get("watch_mode")):
		what.append("spectating")
	if Rhythia.replaying:
		what.append("replay")
	if _hz > 0.0 and _hz_frames > 0:
		what.append("%d Hz, late frames %.1f%%%s" % [int(round(_hz)), 100.0 * float(_late) / float(_hz_frames), (", held at %d Hz" % int(round(SteadyRate.cap()))) if SteadyRate.cap() > 0.0 else ""])
	Rhythia.trail("song perf: %d frames in %d s (%.0f fps), over 20 ms: %d, over 33 ms: %d, over 50 ms: %d, worst %d ms, scripts %.1f ms a frame; %s" % [
		_frames, int(_time), float(_frames) / _time, _over_20, _over_33, _over_50, int(_worst * 1000.0),
		(_script_sum / _script_n) if _script_n > 0 else 0.0, what.join("; ")])
	Rhythia.trail("song perf: " + _mini_text())
	SteadyRate.song_done(_hz_frames if _hz > 0.0 else _frames, _late, _time, _hz)

func _ready():
	pause_mode = PAUSE_MODE_PROCESS
	process_priority = -90000 # (first in the frame: see the small stutters above)
	var e := End.new()
	e.top = self
	add_child(e)

func _process(delta):
	var now_us := OS.get_ticks_usec()
	var script_ms: float = max(0.0, (_end_us - _start_us) / 1000.0)
	_start_us = now_us
	if _skip > 0:
		_skip -= 1
		return
	if not get_tree().paused:
		_mini_frame(delta, script_ms)
		_frames += 1
		_time += delta
		if delta > 0.02:
			_over_20 += 1
		if delta > 0.0333:
			_over_33 += 1
		if delta > SLOW_SEC:
			_over_50 += 1
		if delta > _worst:
			_worst = delta
		if _hz <= 0.0 and _frames == 1:
			_hz = SteadyRate.current_hz()
		if _hz > 0.0:
			_hz_frames += 1
			if delta > 1.5 / _hz:
				_late += 1
		# (the engine keeps the scripts' time as a reading renewed once a second)
		_script_at += delta
		if _script_at >= 1.0:
			_script_at = 0.0
			_hz = SteadyRate.current_hz()
			_script_sum += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
			_script_n += 1
	if delta < SLOW_SEC or _logged >= MAX_LOGGED or get_tree().paused:
		return
	_logged += 1
	var http := 0
	for n in [get_node_or_null("/root/LobbyManager"), get_node_or_null("/root/Rhythia"), get_node_or_null("/root/Online")]:
		if n != null:
			for c in n.get_children():
				if c is HTTPRequest and c.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
					http += 1
	Rhythia.trail("hitch %d ms (scripts %.1f ms, physics %.1f ms, draw calls %d, objects %d, web requests %d, fps %d)" % [
		int(delta * 1000.0),
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		-1, # (draw calls aren't read any more: the reading waits for the render thread, which made the frame after a slow one late as well)
		int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		http,
		int(Performance.get_monitor(Performance.TIME_FPS)),
	], false) # (not pushed to the disk now: that would be another wait right after a slow frame; it goes out with the next line)
