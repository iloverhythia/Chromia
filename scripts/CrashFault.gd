extends Node

# What Windows itself wrote down about the end of the last session, for the
# crash report (Rhythia.how_it_ended). A crash report only says what the game
# was doing last; it can't tell a crash from the game being ended from
# outside (the PC shut down with the game open, Task Manager), and for a real
# crash it can't say where. Windows keeps both in its Application log: a
# crash is an "Application Error" record with the module it happened in (the
# graphics driver, the engine, a library) and the kind of fault; a freeze the
# player closed is an "Application Hang". No record at that time: the game
# didn't crash.
#
# Read once, at the start after a session that didn't close normally, with
# Windows' own wevtutil on a thread. Only the game's own records are looked
# at, and only the module's file name, the fault's code and offset leave
# this file (no paths, no computer name).

signal done

const WINDOW_BEFORE := 20        # s before the game was last seen alive
const WINDOW_AFTER := 3600       # s after (a frozen game is closed later)
const CODES := {
	"c0000005": "access violation",
	"c0000409": "stack buffer overrun",
	"c00000fd": "stack overflow",
	"c000001d": "illegal instruction",
	"c0000094": "division by zero",
	"c0000374": "heap corruption",
	"c0000006": "a file couldn't be read from the disk",
	"c0000017": "out of memory",
	"e06d7363": "C++ exception",
	"40000015": "fatal exit",
}

var _thread: Thread = null
var _alive_unix := 0
var _exe := ""

static func supported() -> bool:
	return OS.get_name() == "Windows" or OS.get_name() == "Android"

func look(alive_unix: int):
	_alive_unix = alive_unix
	_exe = OS.get_executable_path().get_file()
	_thread = Thread.new()
	if not OS.can_use_threads() or _thread.start(self, "_work", null, Thread.PRIORITY_LOW) != OK:
		_thread = null
		_finish("")

func _work(_u):
	if OS.get_name() == "Android":
		call_deferred("_finish", _android())
		return
	var out := []
	var code: int = OS.execute("wevtutil", ["qe", "Application", "/c:40", "/rd:true", "/f:xml",
		"/q:*[System[Provider[@Name='Application Error'] or Provider[@Name='Application Hang']]]"], true, out)
	var xml := PoolStringArray(out).join("")
	# (no wevtutil, as under Wine, or the log can't be read: nothing to say)
	var text := "" if code != 0 and xml.find("<Event") == -1 else parse(xml, _exe, _alive_unix, OS.get_unix_time())
	call_deferred("_finish", text)

func _finish(text: String):
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	Rhythia.set_last_session_fault(text)
	emit_signal("done")
	queue_free()

# "2026-11-17T12:06:50.1234567Z" -> unix time (UTC), -1 when it isn't one
static func when(stamp: String) -> int:
	var re := RegEx.new()
	re.compile("^(\\d{4})-(\\d\\d)-(\\d\\d)T(\\d\\d):(\\d\\d):(\\d\\d)")
	var m := re.search(stamp)
	if m == null:
		return -1
	return OS.get_unix_time_from_datetime({year = int(m.get_string(1)), month = int(m.get_string(2)), day = int(m.get_string(3)),
		hour = int(m.get_string(4)), minute = int(m.get_string(5)), second = int(m.get_string(6))})

# xml: wevtutil's records, newest first. -> one line for the report
static func parse(xml: String, exe: String, alive_unix: int, now_unix: int) -> String:
	var name_re := RegEx.new()
	name_re.compile("<Provider\\s+Name=['\"]([^'\"]+)['\"]")
	var time_re := RegEx.new()
	time_re.compile("<TimeCreated\\s+SystemTime=['\"]([^'\"]+)['\"]")
	var data_re := RegEx.new()
	data_re.compile("<Data(?:\\s[^>]*)?(?:/>|>([^<]*)</Data>)")
	var best := {}
	for ev in xml.split("<Event ", false):
		var pm := name_re.search(ev)
		var tm := time_re.search(ev)
		if pm == null or tm == null:
			continue
		if not (pm.get_string(1) in ["Application Error", "Application Hang"]):
			continue
		var at: int = when(tm.get_string(1))
		if at < alive_unix - WINDOW_BEFORE or at > min(now_unix, alive_unix + WINDOW_AFTER):
			continue
		var data := []
		for d in data_re.search_all(ev):
			data.append(d.get_string(1).strip_edges())
		if data.empty() or data[0].to_lower() != exe.to_lower():
			continue # (another program's)
		# (the first one after the game was last seen: records come newest first)
		if best.empty() or at < int(best.at):
			best = {"at": at, "hang": pm.get_string(1) == "Application Hang", "data": data}
	if best.empty():
		return "Windows has no record of the game crashing or freezing then: most likely it was ended from outside (the PC shut down, restarted or signed out with the game open, Task Manager, power lost)."
	var after: int = max(0, int(best.at) - alive_unix)
	if best.hang:
		return "Windows recorded that the game had stopped responding (frozen, then closed), %d s after it was last seen running." % after
	var data: Array = best.data
	var module: String = String(data[3]).get_file() if data.size() > 3 and String(data[3]) != "" else "?"
	var code: String = String(data[6]).to_lower().trim_prefix("0x") if data.size() > 6 else ""
	var offset: String = String(data[7]) if data.size() > 7 else ""
	return "Windows recorded a crash of the game %d s after it was last seen running: in %s%s%s." % [after, module,
		(", %s (0x%s)" % [CODES[code], code]) if CODES.has(code) else ((", fault 0x%s" % code) if code != "" else ""),
		(", offset %s" % offset) if offset != "" else ""]

# --- Android (phones, tablets, headsets) ------------------------------------------------
# The system keeps a log an app may read its own lines of (logcat), and the
# lines of the game's last run are still in it for a while. Three things in it
# say how that run ended, none of which the game can write down itself:
#   - "Fatal signal 11 (SIGSEGV) ... in tid 4350 (GLThread 512)": a crash, and
#     on which thread;
#   - the system's backtrace of it (which library: the engine, the graphics
#     driver, the sound system);
#   - what the graphics driver and the engine complained about just before
#     (out of memory, a shader it couldn't build).
# No crash line although the log goes back that far: the system ended the game
# from outside (out of memory, most often).
# Only library file names and offsets are kept from a backtrace, no folders.
const LOGCAT_LINES := 4000
const LAST_WORDS := 10

func _android() -> String:
	var text := ""
	for buf in ["main", "crash"]:
		var out := []
		if OS.execute("logcat", ["-d", "-b", buf, "-v", "threadtime", "-t", String(LOGCAT_LINES)], true, out) == 0:
			text += PoolStringArray(out).join("") + "\n"
	if text.strip_edges() == "":
		return ""
	var bias: int = int(OS.get_time_zone_info().get("bias", 0))
	return parse_logcat(text, OS.get_process_id(), _alive_unix, OS.get_unix_time(), bias)

# text: logcat -v threadtime ("12-07 13:30:51.123  4321  4350 F libc    : Fatal signal 11 ...").
# own_pid: this run of the game (its lines aren't the last run's). bias: minutes the
# device's clock is ahead of UTC (the log's times are the device's).
static func parse_logcat(text: String, own_pid: int, alive_unix: int, now_unix: int, bias: int) -> String:
	var re := RegEx.new()
	re.compile("^(\\d\\d)-(\\d\\d)\\s+(\\d\\d):(\\d\\d):(\\d\\d)\\.\\d+\\s+(\\d+)\\s+(\\d+)\\s+([VDIWEF])\\s+(.*?)\\s*: ?(.*)$")
	var year: int = int(OS.get_datetime_from_unix_time(now_unix + bias * 60).year)
	var from: int = alive_unix - WINDOW_BEFORE
	var to: int = int(min(now_unix, alive_unix + WINDOW_AFTER))
	var oldest := -1
	var head := {}      # the crash line: {at, text}
	var frames := []    # the backtrace's lines, as they come
	var frames_at := -1
	var words := []     # warnings and errors of the last run, as they come: [at, text]
	for l in text.split("\n", false):
		var m := re.search(l.strip_edges())
		if m == null:
			continue
		var at: int = OS.get_unix_time_from_datetime({year = year, month = int(m.get_string(1)), day = int(m.get_string(2)),
			hour = int(m.get_string(3)), minute = int(m.get_string(4)), second = int(m.get_string(5))}) - bias * 60
		if at > now_unix + 86400:
			at -= 365 * 86400 # (a line of last December, read in January)
		if oldest < 0 or at < oldest:
			oldest = at
		var pid := int(m.get_string(6))
		var lvl := m.get_string(8)
		var tag := m.get_string(9).strip_edges()
		var msg := m.get_string(10).strip_edges()
		if pid == own_pid or at < from or at > to:
			continue
		if tag == "DEBUG":
			# (the system's crash dump: written by a helper, right after the crash line)
			if msg.find(" pc ") != -1 and msg.begins_with("#"):
				if frames_at < 0 or at > frames_at + 15:
					frames = []
				frames_at = at
				if frames.size() < 12:
					frames.append(_frame(msg))
			elif head.empty() and (msg.begins_with("signal ") or msg.begins_with("Abort message")):
				head = {"at": at, "text": msg}
			continue
		if msg.find("Fatal signal") != -1:
			head = {"at": at, "text": msg}
			continue
		if lvl in ["W", "E", "F"]:
			words.append([at, "%s: %s" % [tag, msg.substr(0, 220)]])
	var said := []
	for w in words:
		# (what was said from a little before the game was last seen up to its end)
		if head.empty() or int(w[0]) <= int(head.at) + 1:
			said.append(String(w[1]))
	while said.size() > LAST_WORDS:
		said.pop_front()
	var out := ""
	if not head.empty():
		out = "Android recorded a crash of the game %d s after it was last seen running: %s" % [int(max(0, int(head.at) - alive_unix)), String(head.text)]
		if not frames.empty():
			out += "\n  " + PoolStringArray(frames).join("\n  ")
	elif oldest >= 0 and oldest <= alive_unix - 5:
		out = "Android's log goes back past that moment and has no crash line from the game: most likely the system ended it from outside (out of memory, most often), or it was closed."
	else:
		return "" # (the log has moved on: nothing to say)
	if not said.empty():
		out += "\nThe last warnings and errors in Android's log before it ended:\n  " + PoolStringArray(said).join("\n  ")
	return out

# "#00 pc 00000000001234ab  /vendor/lib64/egl/libGLESv2_adreno.so (glDrawArrays+123) (BuildId: ...)"
# -> "#00 libGLESv2_adreno.so +1234ab (glDrawArrays+123)"
static func _frame(msg: String) -> String:
	var re := RegEx.new()
	re.compile("^(#\\d+)\\s+pc\\s+([0-9a-fA-F]+)\\s+(\\S+)(?:\\s+\\(([^)]*)\\))?")
	var m := re.search(msg)
	if m == null:
		return msg.substr(0, 120)
	var off := m.get_string(2).lstrip("0")
	var fn := m.get_string(4)
	if fn.begins_with("BuildId") or fn.begins_with("offset"):
		fn = ""
	return "%s %s +%s%s" % [m.get_string(1), m.get_string(3).get_file(), off if off != "" else "0", (" (%s)" % fn.substr(0, 80)) if fn != "" else ""]
