extends Reference
# Deafening you in Discord through the Discord app on this PC (its local IPC
# pipe, like DiscordIPC.gd's status, but its own connection and app: the
# website's Discord app, whose id the server gives: voicedeafen.js). Works in
# any call. Needs you to authorize Chromia once (Discord shows a box); the
# code is exchanged for a token on the server, and the token is used here.
#
# Discord puts your voice settings back as they were when the app that changed
# them disconnects, so the connection stays open while you're deafened (and a
# crash can't leave you deafened).
#
# Everything runs on a worker thread, one job at a time (the pipe blocks);
# each job's answer comes back through `done` (job name, result Dictionary)
# on the main thread (poll() from _process).

signal done(job, result)

const OP_HANDSHAKE := 0
const OP_FRAME := 1
const OP_CLOSE := 2

var client_id := ""
var _pipe: File = null
var _connected := false
var _thread: Thread = null
var _mutex := Mutex.new()
var _jobs := [] # [name, args]
var _results := [] # [name, result]
var _busy := false
var _quit := false

# --- the main thread's side ---------------------------------------------------------

func queue(job: String, args := {}):
	_mutex.lock()
	_jobs.append([job, args])
	var start := not _busy
	if start:
		_busy = true
	_mutex.unlock()
	if start:
		if _thread != null and _thread.is_active():
			_thread.wait_to_finish()
		_thread = Thread.new()
		_thread.start(self, "_worker", null)

func busy() -> bool:
	_mutex.lock()
	var b := _busy
	_mutex.unlock()
	return b

func poll():
	_mutex.lock()
	var out := _results
	_results = []
	_mutex.unlock()
	for r in out:
		emit_signal("done", r[0], r[1])

func shutdown():
	_quit = true
	if _thread != null and _thread.is_active():
		_thread.wait_to_finish()
	_thread = null
	_disconnect()

# --- the worker -------------------------------------------------------------------------

func _worker(_x):
	while true:
		_mutex.lock()
		if _jobs.empty() or _quit:
			_busy = false
			_mutex.unlock()
			return
		var j: Array = _jobs.pop_front()
		_mutex.unlock()
		var r: Dictionary = _run(j[0], j[1])
		_mutex.lock()
		_results.append([j[0], r])
		_mutex.unlock()

func _run(job: String, args: Dictionary) -> Dictionary:
	match job:
		"close":
			_disconnect()
			return {"ok": true}
		"authorize":
			# (Discord shows its box: this waits for the answer)
			var a := _command("AUTHORIZE", {"client_id": client_id, "scopes": args.get("scopes", [])})
			if not a.ok:
				return a
			return {"ok": true, "code": String(a.data.get("code", ""))}
		"login":
			return _command("AUTHENTICATE", {"access_token": String(args.get("token", ""))})
		"deafen":
			# signed in first (each connection), then: how you were, and deafened
			var au := _command("AUTHENTICATE", {"access_token": String(args.get("token", ""))})
			if not au.ok:
				return au
			var g := _command("GET_VOICE_SETTINGS", {})
			var was := bool(g.data.get("deaf", false)) if g.ok and g.data is Dictionary else false
			if was:
				return {"ok": true, "already": true}
			var s := _command("SET_VOICE_SETTINGS", {"deaf": true})
			return {"ok": s.ok, "error": s.get("error", ""), "code": s.get("code", 0)}
		"undeafen":
			var u := _command("SET_VOICE_SETTINGS", {"deaf": false})
			return {"ok": u.ok, "error": u.get("error", "")}
	return {"ok": false, "error": "unknown job"}

# -> {ok, data} or {ok: false, error, code}
func _command(cmd: String, args: Dictionary) -> Dictionary:
	if client_id == "":
		return {"ok": false, "error": "no app id", "code": -1}
	if not _connected and not _connect():
		return {"ok": false, "error": "Discord isn't running", "code": -2}
	var nonce := "%d_%d" % [OS.get_ticks_usec(), randi()]
	if not _write_frame(OP_FRAME, {"cmd": cmd, "args": args, "nonce": nonce}):
		_disconnect()
		return {"ok": false, "error": "the connection to Discord broke", "code": -3}
	# (other messages can come first: the answer is the one with this nonce)
	for _i in range(20):
		var f := _read_frame()
		if f.empty():
			_disconnect()
			return {"ok": false, "error": "the connection to Discord broke", "code": -3}
		if int(f.opcode) == OP_CLOSE:
			_disconnect()
			var cd = f.data if f.data is Dictionary else {}
			return {"ok": false, "error": String(cd.get("message", "Discord closed the connection")), "code": int(cd.get("code", -4))}
		var d = f.data
		if not (d is Dictionary) or String(d.get("nonce", "")) != nonce:
			continue
		var data = d.get("data", {})
		if String(d.get("evt", "")) == "ERROR":
			data = data if data is Dictionary else {}
			return {"ok": false, "error": String(data.get("message", "error")), "code": int(data.get("code", 0))}
		return {"ok": true, "data": data if data is Dictionary else {}}
	return {"ok": false, "error": "no answer from Discord", "code": -5}

func _connect() -> bool:
	if not OS.has_feature("Windows"):
		return false
	for i in range(10):
		var f := File.new()
		if f.open("//./pipe/discord-ipc-%d" % i, File.READ_WRITE) == OK:
			_pipe = f
			if _write_frame(OP_HANDSHAKE, {"v": 1, "client_id": client_id}):
				var r := _read_frame()
				if not r.empty() and int(r.opcode) != OP_CLOSE:
					_connected = true
					return true
			f.close()
	_pipe = null
	_connected = false
	return false

func _disconnect():
	if _pipe:
		_pipe.close()
	_pipe = null
	_connected = false

func _write_frame(opcode: int, payload: Dictionary) -> bool:
	if _pipe == null:
		return false
	var body := to_json(payload).to_utf8()
	_pipe.store_32(opcode)
	_pipe.store_32(body.size())
	_pipe.store_buffer(body)
	return _pipe.get_error() == OK

func _read_frame() -> Dictionary:
	if _pipe == null:
		return {}
	var opcode = _pipe.get_32()
	if _pipe.get_error() != OK:
		return {}
	var length = _pipe.get_32()
	if _pipe.get_error() != OK or length > 1 << 20:
		return {}
	var data = null
	if length > 0:
		data = parse_json(_pipe.get_buffer(length).get_string_from_utf8())
	return {"opcode": opcode, "data": data}
