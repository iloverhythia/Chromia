extends Node
# Auto deafen: while you play a map that passes your filters, you're deafened
# in your Discord call, and undeafened when the map ends, you fail, quit (or
# pause, if you like). Settings > Auto deafen (the window here, open_settings).
#
# Filters: from how far into the map (%), only maps at least this long (in
# real time, with your speed), at least these stars, ranked only, only if you
# haven't missed yet when it would start, also in multiplayer lobbies. Never
# in replays or while watching someone.
#
# How: the Discord app on this PC (discord/DiscordVoice.gd: any call; you
# connect it once with "Connect Discord"), then, if that can't, the Chromia
# bot server-deafens your linked Discord account in a voice channel on a
# server it's in (the server's voicedeafen.js; on the test server it asks
# production's bot). Or only one of the two. The window: ui/AutoDeafenWindow.gd.
#
# One node under the root (get_or_make()), kept across scenes: the Discord
# connection stays open while you're deafened.

const CFG_PATH := "user://auto_deafen.json"
const VOICE_LOGIN_FILE := "user://discord_voice.json"
const DEFAULTS := {
	"enabled": false, "start_pct": 50.0, "min_len_s": 60.0, "min_stars": 0.0, "ranked_only": false,
	"no_misses": false, "multiplayer": true, "undeafen_pause": true, "method": "auto",
}
const METHODS := [["auto", "Discord app, then the Chromia bot"], ["app", "Discord app only"], ["bot", "Chromia bot only"]]

var cfg := DEFAULTS.duplicate()
var tok := {} # access, refresh, expires_at (unix)
var client_id := ""
var scopes := ["rpc", "rpc.voice.read", "rpc.voice.write"]
var bot_ok := false
var linked := false
var who := "" # the Discord name the app connection signed in as
var dv = null # DiscordVoice
var lm = null
var ranked := {}

var _spawn = null
var _game = null
var _eligible := false
var _done_song := false # (undeafened for good this song: failed, ended)
var deafened := "" # "", "app", "bot"
var _asking := "" # a deafen / undeafen on its way: "app", "bot", "refresh"
var _want := false # deafened or not, as things stand now
var _said := {} # (each problem told once a launch)
var _test_until := 0
var _status_cb = null # (the settings window's status line)

static func get_or_make(tree: SceneTree) -> Node:
	var n = tree.root.get_node_or_null("AutoDeafen")
	if n == null:
		n = load("res://scripts/game/AutoDeafen.gd").new()
		n.name = "AutoDeafen"
		tree.root.call_deferred("add_child", n)
	return n

func _init():
	pause_mode = PAUSE_MODE_PROCESS
	_load()
	dv = load("res://scripts/discord/DiscordVoice.gd").new()
	dv.connect("done", self, "_on_job")

func _ready():
	lm = get_node_or_null("/root/LobbyManager")
	if lm:
		if lm.has_signal("vdeafen_event"):
			lm.connect("vdeafen_event", self, "_on_server")
		if lm.has_signal("ranked_maps_received"):
			lm.connect("ranked_maps_received", self, "_on_ranked")
	ask_config()

func _exit_tree():
	if deafened == "bot" and lm:
		lm.vdeafen_send({"type": "vdeafen_bot", "on": false})
	if dv:
		dv.shutdown() # (Discord puts the app's change back itself)

func _load():
	var f := File.new()
	if f.open(Globals.p(CFG_PATH), File.READ) == OK:
		var p = parse_json(f.get_as_text())
		f.close()
		if p is Dictionary:
			for k in DEFAULTS:
				if not p.has(k):
					continue
				if DEFAULTS[k] is float and (p[k] is int or p[k] is float):
					cfg[k] = float(p[k])
				elif typeof(p[k]) == typeof(DEFAULTS[k]):
					cfg[k] = p[k]
	if f.open(Globals.p(VOICE_LOGIN_FILE), File.READ) == OK:
		var t = parse_json(f.get_as_text())
		f.close()
		if t is Dictionary:
			tok = t

func save_cfg():
	var f := File.new()
	if f.open(Globals.p(CFG_PATH), File.WRITE) == OK:
		f.store_string(to_json(cfg))
		f.close()

func _save_tok():
	var f := File.new()
	if f.open(Globals.p(VOICE_LOGIN_FILE), File.WRITE) == OK:
		f.store_string(to_json(tok))
		f.close()

func ask_config():
	if lm and lm.has_method("vdeafen_send"):
		lm.vdeafen_send({"type": "vdeafen_config"})

func _on_ranked(ids: Array):
	ranked = {}
	var V = load("res://scripts/ui/menu/buttons/v3MapList.gd")
	for id in ids:
		ranked[V.canon_key(String(id))] = true

func app_connected() -> bool:
	return String(tok.get("access", "")) != ""

# --- a song (NoteManager._ready) ---------------------------------------------------------

static func watch(spawn: Node):
	var me = get_or_make(spawn.get_tree())
	me._start(spawn)

func _start(spawn):
	_spawn = spawn
	_game = spawn.get_parent()
	_done_song = false
	_eligible = _check_map()

func _check_map() -> bool:
	if not cfg.enabled or Rhythia.replaying:
		return false
	var g = _spawn.get("Grid")
	if g != null and bool(g.get("spectating")):
		return false
	if not cfg.multiplayer and lm and String(lm.get("lobby_code")) != "":
		return false
	var song = Rhythia.selected_song
	if song == null:
		return false
	var speed: float = max(0.01, float(_spawn.get("speed_multi")) if _spawn.get("speed_multi") != null else 1.0)
	if float(song.last_ms) / speed / 1000.0 < float(cfg.min_len_s):
		return false
	if float(cfg.min_stars) > 0 and song.has_method("star_rating_shown") and float(song.star_rating_shown()) < float(cfg.min_stars):
		return false
	if cfg.ranked_only:
		var V = load("res://scripts/ui/menu/buttons/v3MapList.gd")
		if not ranked.has(V.canon_key(String(song.id))):
			return false
	return true

func _process(_d):
	if dv:
		dv.poll()
	var want := false
	if _test_until > 0:
		want = OS.get_ticks_msec() < _test_until
		if not want:
			_test_until = 0
	elif _spawn != null and is_instance_valid(_spawn) and _spawn.is_inside_tree():
		var song = Rhythia.selected_song
		var last: float = max(1.0, float(song.last_ms)) if song != null else 1.0
		var ms: float = float(_spawn.get("ms"))
		if _game != null and bool(_game.get("song_has_failed")):
			_done_song = true
		if ms > last + 800:
			_done_song = true # (the map's over: the results)
		if _eligible and not _done_song:
			want = ms / last * 100.0 >= float(cfg.start_pct)
			if want and cfg.undeafen_pause and float(_spawn.get("pause_state")) != 0:
				want = false
			if want and deafened == "" and cfg.no_misses and _game != null and float(_game.get("misses")) > 0:
				_eligible = false # (missed before it started: not this map)
				want = false
	else:
		_spawn = null
	_want = want
	if _asking != "":
		return
	if want and deafened == "":
		_deafen()
	elif not want and deafened != "":
		_undeafen()

# --- deafening ---------------------------------------------------------------------------

func _deafen():
	var m: String = cfg.method
	if m != "bot" and app_connected() and client_id != "":
		if int(tok.get("expires_at", 0)) > 0 and OS.get_unix_time() > int(tok.expires_at) - 120 and String(tok.get("refresh", "")) != "":
			_asking = "refresh"
			lm.vdeafen_send({"type": "vdeafen_token", "refresh": String(tok.refresh)})
			return
		_asking = "app"
		dv.client_id = client_id
		dv.queue("deafen", {"token": String(tok.access)})
		return
	if m == "app":
		_tell("app", "Auto deafen: connect the Discord app first (Settings > Auto deafen > Connect Discord).")
		_eligible = false
		return
	_deafen_bot()

func _deafen_bot():
	if lm == null:
		return
	_asking = "bot"
	lm.vdeafen_send({"type": "vdeafen_bot", "on": true})

func _undeafen():
	if deafened == "app":
		_asking = "app_off"
		dv.queue("undeafen")
	elif deafened == "bot" and lm:
		_asking = "bot_off"
		lm.vdeafen_send({"type": "vdeafen_bot", "on": false})

func _on_job(job: String, r: Dictionary):
	match job:
		"deafen":
			_asking = ""
			if r.get("ok", false):
				deafened = "" if r.get("already", false) else "app"
				if r.get("already", false):
					_eligible = false # (you were deafened already: left as it is)
					_test_until = 0
			else:
				var code := int(r.get("code", 0))
				if code == 4006 or code == 4009 or String(r.get("error", "")).find("auth") != -1:
					_tell("auth", "Auto deafen: Discord didn't accept the connection (%s). Connect Discord again in Settings > Auto deafen." % String(r.get("error", "")))
				if cfg.method == "auto":
					_deafen_bot()
				else:
					_tell("app_err", "Auto deafen: the Discord app couldn't deafen you (%s)." % String(r.get("error", "")))
					_eligible = false
		"undeafen":
			_asking = ""
			deafened = "" # (failing that, Discord puts it back when the connection closes)
			if not r.get("ok", false):
				dv.queue("close")
		"authorize":
			if not r.get("ok", false) or String(r.get("code", "")) == "":
				_status("Not connected: %s" % String(r.get("error", "Discord said no")))
				return
			_status("Connecting...")
			lm.vdeafen_send({"type": "vdeafen_token", "code": String(r.code)})
		"login":
			if r.get("ok", false):
				var u = r.data.get("user", {}) if r.data is Dictionary else {}
				who = String(u.get("global_name", u.get("username", ""))) if u is Dictionary else ""
				_status("Connected%s." % ((" as " + who) if who != "" else ""))
			else:
				_status("Discord didn't take it: %s. (Until Discord approves Chromia for this, only accounts on its developer team can use it: the Chromia bot still can.)" % String(r.get("error", "")))

func _on_server(msg: Dictionary):
	match String(msg.get("type", "")):
		"vdeafen_config":
			client_id = String(msg.get("client_id", ""))
			bot_ok = bool(msg.get("bot", false))
			linked = bool(msg.get("linked", false))
			if msg.get("scopes") is Array and not msg.scopes.empty():
				scopes = msg.scopes
			_status("")
		"vdeafen_token":
			var was_refresh := _asking == "refresh"
			if was_refresh:
				_asking = ""
			if msg.get("ok", false):
				tok = {"access": String(msg.access_token), "refresh": String(msg.get("refresh_token", "")),
					"expires_at": OS.get_unix_time() + int(msg.get("expires_in", 0)) if int(msg.get("expires_in", 0)) > 0 else 0}
				_save_tok()
				if not was_refresh:
					dv.client_id = client_id
					dv.queue("login", {"token": String(tok.access)})
			else:
				if was_refresh:
					tok = {}
					_save_tok()
					_tell("refresh", "Auto deafen: the Discord connection ran out. Connect Discord again in Settings > Auto deafen.")
					if cfg.method == "auto":
						_deafen_bot()
				else:
					_status("Not connected: %s" % String(msg.get("error", "")))
		"vdeafen_bot":
			var on := bool(msg.get("on", false))
			if _asking in ["bot", "bot_off"]:
				_asking = ""
			if on:
				if msg.get("ok", false):
					deafened = "bot"
				else:
					var why := String(msg.get("why", ""))
					_eligible = false
					_test_until = 0
					var text: String = {"not_linked": "link your Discord account to Chromia first (sign in with Discord)",
						"not_in_voice": "you're not in a voice channel on a server the Chromia bot is in",
						"no_permission": "the bot isn't allowed to deafen people on that server (Deafen Members)",
						"no_bot": "the server's Discord bot is off"}.get(why, "it didn't work")
					_tell("bot_" + why, "Auto deafen: the Chromia bot couldn't deafen you: %s." % text)
			else:
				deafened = ""

func _tell(key: String, text: String):
	_status(text)
	if _said.has(key):
		return
	_said[key] = true
	Globals.notify(Globals.NOTIFY_WARN, text, "Auto deafen", 8)

func _status(text: String):
	if _status_cb != null and _status_cb.get_ref() != null:
		_status_cb.get_ref().call("_ad_status", text)

# --- the settings window (Settings' top row: UserDir.gd) --------------------------------

func connect_app():
	if client_id == "":
		ask_config()
		_status("Asking the server... press Connect again in a moment.")
		return
	dv.client_id = client_id
	_status("Discord shows a box: press Authorize there.")
	dv.queue("authorize", {"scopes": scopes})

func disconnect_app():
	tok = {}
	_save_tok()
	who = ""
	dv.queue("close")
	_status("Disconnected.")

func test():
	_test_until = OS.get_ticks_msec() + 4000
	_eligible = true

static func open_settings(parent: Control):
	var me = get_or_make(parent.get_tree())
	if me.is_inside_tree():
		me._open_settings(parent)
	else:
		me.call_deferred("_open_settings", parent)

func _open_settings(parent: Control):
	ask_config()
	var w = load("res://scripts/ui/AutoDeafenWindow.gd").open_on(parent, self)
	_status_cb = weakref(w)
	w.call_deferred("_ad_status", "")

func _ad_set(value, key: String):
	cfg[key] = float(value) if DEFAULTS[key] is float else value
	save_cfg()

func _ad_method(i: int):
	cfg.method = METHODS[i][0]
	save_cfg()
