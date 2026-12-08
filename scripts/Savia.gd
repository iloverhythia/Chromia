extends Node

const AndroidFiles = preload("res://scripts/AndroidFiles.gd")

onready var rootg = get_tree().root

# (no analytics: the server's admin panel Stats page counts what it sees itself)


var cid: String = ""
var dev = "pc"
const MOBILE_UI_SIZE := Vector2(1024, 860)
const MOBILE_MIN_UI_WIDTH := 1500.0

const CLIENT_DB_DIR := "user://savia"
const CLIENT_DB_PATH := "user://savia/.db"

func _read_client_db() -> Dictionary:
	var file := File.new()
	if file.open(Globals.p(CLIENT_DB_PATH), File.READ) != OK:
		return {}
	var raw := file.get_as_text()
	file.close()
	var decoded := Marshalls.base64_to_utf8(raw)
	if decoded == "":
		return {}
	var parsed = JSON.parse(decoded)
	if parsed.error != OK or typeof(parsed.result) != TYPE_DICTIONARY:
		return {}
	return parsed.result

func _write_client_db(data: Dictionary):
	var dir := Directory.new()
	dir.make_dir_recursive(Globals.p(CLIENT_DB_DIR))
	var file := File.new()
	if file.open(Globals.p(CLIENT_DB_PATH), File.WRITE) == OK:
		file.store_string(Marshalls.utf8_to_base64(JSON.print(data)))
		file.close()

func _ensure_client_id() -> String:
	var db := _read_client_db()
	if db.has("client_id") and String(db.client_id) != "":
		return String(db.client_id)

	var config := ConfigFile.new()
	config.load("user://settings.cfg")
	var legacy_id := String(config.get_value("internal", "client_id", ""))
	var new_id := legacy_id if legacy_id != "" else _generate_simple_id()

	db["client_id"] = new_id
	_write_client_db(db)
	return new_id

func set_client_id():
	# the website's game view of a replay: no account at all (nothing it sends
	# can make one: WebReplay.gd; the connection stays off too)
	if load("res://scripts/WebReplay.gd").wanted():
		detect_device()
		return

	var client_id = _ensure_client_id()
	Rhythia.cid = client_id
	cid = client_id
	call_deferred("_hook_level_reports")

	detect_device()

func detect_device():
	if OS.has_feature("quest"):
		dev = "pc" # Meta Quest app: the menus are used with the controller pointer, like a mouse
	elif OS.has_feature("Android") or OS.has_feature("iOS") or is_touch_web():
		dev = "mobile" # phones and tablets: tap controls, pause buttons
	else:
		dev = "pc"
	Rhythia.dev = dev
	if dev == "mobile":
		apply_mobile_layout()
		var touch = load("res://scripts/ui/TouchIndicator.gd").new()
		touch.name = "TouchIndicator"
		call_deferred("add_child", touch)

# Phones: the menus are laid out for a screen tall enough for the song panel
# (800-860 px with all its lines) plus the part the system covers (the iPhone home bar), then
# scaled to the screen. 2D stretch keeps drawing at the screen's full
# resolution, so text and the game stay sharp.
var _mobile_layout_h: float = -1.0
func apply_mobile_layout():
	var h: float = MOBILE_UI_SIZE.y
	var win := OS.get_window_size()
	var safe := OS.get_window_safe_area()
	if win.y > 0 and safe.size.y > 0 and safe.size.y < win.y:
		h = min(h * win.y / safe.size.y, MOBILE_UI_SIZE.y * 1.25)
	# squarer screens (iPads are 4:3): the menus need about a phone's width
	# (1500+ at this height), so make everything a bit smaller instead of
	# cutting their right side off
	if win.x > 0 and win.y > 0:
		h = max(h, MOBILE_MIN_UI_WIDTH * win.y / win.x)
	if abs(h - _mobile_layout_h) < 1.0:
		return
	_mobile_layout_h = h
	get_tree().set_screen_stretch(SceneTree.STRETCH_MODE_2D, SceneTree.STRETCH_ASPECT_EXPAND, Vector2(MOBILE_UI_SIZE.x, h))
	if not get_tree().root.is_connected("size_changed", self, "apply_mobile_layout"):
		# the safe area can be known only once the window is up, and changes when the phone turns
		get_tree().root.connect("size_changed", self, "apply_mobile_layout", [], CONNECT_DEFERRED)

# --- Phones: touch delay and refresh rate ------------------------------------
# No Touch Delay: every finger movement is handled as it comes (not merged per
# frame) and, on iPhone, Godot's 0.15 s hold on each new touch is removed.
# 120 Hz: the game draws above 60 on a 120 Hz screen: on an iPhone, at the
# highest rate it was seen to hold there (scripts/HighHzCheck.gd).
# The iPhone parts need the native helper (scripts/IosNative.gd) from an
# installed .ipa; mobile_tuning_status says what applied.
var mobile_tuning_status: String = ""

func _set_mobile_no_delay(v: bool):
	mobile_no_delay = v
	if is_inside_tree():
		call_deferred("apply_mobile_tuning")

func _set_mobile_high_hz(v: bool):
	mobile_high_hz = v
	if is_inside_tree():
		# (switched by hand: every rate is tried again)
		load("res://scripts/HighHzCheck.gd").forget()
		call_deferred("apply_mobile_tuning")

func _set_mobile_force_120(v: bool):
	mobile_force_120 = v
	if is_inside_tree():
		if v and not mobile_high_hz:
			mobile_high_hz = true # (forcing 120 means 120 Hz is on)
		# (switched by hand: started over, now without the fall to 80)
		load("res://scripts/HighHzCheck.gd").forget()
		call_deferred("apply_mobile_tuning")

# 120 Hz on: which rate does this phone really give? (scripts/HighHzCheck.gd)
func _start_high_hz_check():
	var HC = load("res://scripts/HighHzCheck.gd")
	if not HC.wanted() or has_node("HighHzCheck"):
		return
	var n: Node = HC.new()
	n.name = "HighHzCheck"
	add_child(n)

# The frame limit (Max FPS) was changed by the game, not in its box: the box
# takes the new value instead of putting its own back (ui/settings/TargetFPS.gd).
var fps_cap_rev := 0
func _clear_fps_cap():
	Engine.target_fps = 0
	fps_cap_rev += 1

var _tuned_once := false
var _ios_sideways_told := false
func apply_mobile_tuning():
	if dev != "mobile":
		return
	if not _ios_sideways_told and OS.has_feature("iOS"):
		# (the app may be turned upright now, for the map editor: an iPhone held
		# upright when the game starts is told once that the game is sideways)
		_ios_sideways_told = true
		load("res://scripts/IosNative.gd").orient(true)
	if not mobile_tuned_v2:
		# No Touch Delay is on from the start on phones now (once: turning it
		# off afterwards stays off)
		mobile_tuned_v2 = true
		mobile_no_delay = true
	if not mobile_tuned_v3:
		# 120 Hz is on from the start on phones now (once: turning it off
		# afterwards stays off). Not over a Max FPS you set below 120 yourself.
		# A 60 Hz screen simply stays at 60.
		mobile_tuned_v3 = true
		if Engine.target_fps <= 0 or Engine.target_fps >= 120:
			mobile_high_hz = true
	# (New Absolute Mode: every finger movement by itself and no hold on a new touch, as with No Touch Delay)
	var no_delay: bool = mobile_no_delay or new_abs_on()
	Input.use_accumulated_input = not no_delay
	if mobile_high_hz and Engine.target_fps > 0 and Engine.target_fps < 120:
		_clear_fps_cap() # an FPS limit under 120 would hold it back
	if not (OS.has_feature("iOS") or Engine.has_meta("ios_native_fake")):
		mobile_tuning_status = ""
		return
	# The rate and the way of showing frames that this phone was seen to hold
	# (scripts/HighHzCheck.gd: an iPhone asked for 120 can end up at a delayed
	# 60, so each is tried and measured; 80 until one has passed).
	var ask: Array = load("res://scripts/HighHzCheck.gd").ask() if mobile_high_hz else [60, 0]
	var fps := int(ask[0])
	# On an iPhone the screen's timer paces the frames, and the engine's frame
	# limit waits inside each frame before it's shown. A limit at or above the
	# timer's rate can't lower anything: it only shows every frame late.
	if Engine.target_fps >= fps:
		_clear_fps_cap()
	# only touch what's on, or what was turned off after being on
	if not no_delay and not mobile_high_hz and not _tuned_once:
		return
	_tuned_once = true
	# (Frame Smoothing used to hold a phone at 60 after a song with late frames
	# at 120. On a 120 Hz iPhone the screen itself moves between 80 and 120, so
	# ordinary frames counted as late and phones ended up capped at 60: gone.)
	var delay := 0.0 if no_delay else 0.15
	mobile_tuning_status = load("res://scripts/IosNative.gd").tune(fps, delay, int(ask[1]))
	_start_high_hz_check()
	print("[mobile tuning] ", mobile_tuning_status if mobile_tuning_status != "" else "native helper not in this app")

# Browser on a phone or tablet (touch is the main input).
func is_touch_web() -> bool:
	if not OS.has_feature("JavaScript"):
		return false
	var js = Engine.get_singleton("JavaScript")
	if js == null:
		return false
	return bool(js.eval("!!(window.matchMedia && matchMedia('(pointer: coarse)').matches && navigator.maxTouchPoints > 0)", true))

func device(input):
	return Rhythia.dev == input

func apply_rotated_client_id(new_id: String):
	if new_id == "" or new_id == cid:
		return
	var db = _read_client_db()
	db["client_id"] = new_id
	_write_client_db(db)
	cid = new_id
	Globals.notify(Globals.NOTIFY_WARN, "Your account ID was rotated by an admin. Please restart Chromia.", "Account Updated")

# Moves this device to another account (signing in with a Discord account
# that has its own, or a fresh one after signing out). XP and SP belong to
# the account, so they are fetched again.
func switch_account(new_id: String):
	if new_id == "" or new_id == cid:
		return
	var db = _read_client_db()
	db["client_id"] = new_id
	_write_client_db(db)
	cid = new_id
	jp = 0
	sp = 0
	save_jp()
	check_player_xp()
	# (the account's level: the higher of this device's and its other devices')
	report_level(true)

func _on_move_progress(text: String):
	emit_signal("init_stage_reached", text)

# Settings > Keybinds: the actions you can rebind, and turn off (one by one,
# or all at once): an action that's off has no keys or buttons at all.
const KEYBIND_ACTIONS = ["pause", "give_up", "retry", "fullscreen", "ui_quicksettings", "fps", "volumeslider", "toggle_profile", "quit_game", "pin_setting"]

func load_keybinds():
	var config = ConfigFile.new()
	var ok: bool = config.load("user://settings.cfg") == OK
	if ok and config.has_section("keybinds"):
		for action in config.get_section_keys("keybinds"):
			if not InputMap.has_action(action):
				continue
			var scancode = int(config.get_value("keybinds", action))
			InputMap.action_erase_events(action)
			var event = InputEventKey.new()
			event.scancode = scancode
			InputMap.action_add_event(action, event)
	if ok:
		for action in KEYBIND_ACTIONS:
			if not keybind_on(action, config):
				InputMap.action_erase_events(action)

# on unless you turned it (or all of them) off
func keybind_on(action: String, config = null) -> bool:
	if config == null:
		config = ConfigFile.new()
		if config.load("user://settings.cfg") != OK:
			return true
	if bool(config.get_value("keybinds_off", "_all", false)) and action in KEYBIND_ACTIONS:
		return false
	return not bool(config.get_value("keybinds_off", action, false))

# turn one action (or "_all") on or off and put its keys back / take them away
func set_keybind_on(action: String, on: bool):
	var config = ConfigFile.new()
	config.load("user://settings.cfg")
	config.set_value("keybinds_off", action, not on)
	config.save("user://settings.cfg")
	for a in (KEYBIND_ACTIONS if action == "_all" else [action]):
		_restore_keybind(a, config)
		if not keybind_on(a, config):
			InputMap.action_erase_events(a)

# the action's keys as set up: the game's own, with your rebound key instead
func _restore_keybind(action: String, config: ConfigFile):
	if not InputMap.has_action(action):
		return
	InputMap.action_erase_events(action)
	var setting = ProjectSettings.get_setting("input/" + action)
	if setting is Dictionary:
		for ev in setting.get("events", []):
			if ev is InputEvent:
				InputMap.action_add_event(action, ev)
	if config.has_section_key("keybinds", action):
		var custom := InputEventKey.new()
		custom.scancode = int(config.get_value("keybinds", action))
		for ev in InputMap.get_action_list(action):
			if ev is InputEventKey:
				InputMap.action_erase_event(action, ev)
		InputMap.action_add_event(action, custom)

var jp: int = 0
var sp: int = 0
var song_skipped_ms: float = 0.0 # (this song's time jumped over by skips: not time played)
var song_skippable: Array = [] # [from, to] (song ms): the parts that could be skipped (NoteManager; no level XP for them)
var song_note_total: int = 0 # this song's notes (NoteManager): under XP_MIN_NOTES gives no level XP
# trophies: the ranked maps you're #1 on (the server's /savia-player-xp; scripts/ui/Trophy.gd)
signal trophies_changed
var trophies: int = 0
var in_map: bool = false
var discord_user: Dictionary = {}
# Experimental "10x EXP" (level experience, PlayerLevel.gd; not ranked XP):
# only shown to this Discord account
const XP_BOOST_DISCORD_ID = "697113209051545640"
const XP_BOOST = 10
var xp_boost: bool = false
func xp_boost_on() -> bool:
	return xp_boost and String(discord_user.get("id", "")) == XP_BOOST_DISCORD_ID
var discord_login_error: String = ""
signal discord_login_changed()
signal offline_mode_changed() # (Settings > Online > Offline Mode)
# the name set on the website ("" when none): shown over the Discord name
# (LobbyManager._apply_server_name sets it from the server)
var website_name: String = ""
signal jp_changed(awarded)
signal sp_changed(awarded)
signal leaderboard_received(entries)
signal leaderboard_sp_received(entries)

func load_profile():
	var config = ConfigFile.new()
	if config.load("user://settings.cfg") != OK:
		return
	jp = int(config.get_value("profile", "jp", 0))
	sp = int(config.get_value("profile", "sp", 0))
	trophies = int(config.get_value("profile", "trophies", 0))
	var discord_id = String(config.get_value("profile", "discord_id", ""))
	if discord_id != "":
		discord_user = {
			"id": discord_id,
			"username": String(config.get_value("profile", "discord_username", "")),
			"display_name": String(config.get_value("profile", "discord_display_name", "")),
			"avatar_url": site_url(String(config.get_value("profile", "discord_avatar_url", ""))),
		}

func save_jp():
	var config = ConfigFile.new()
	config.load("user://settings.cfg")
	config.set_value("profile", "jp", jp)
	config.set_value("profile", "sp", sp)
	config.set_value("profile", "trophies", trophies)
	config.save("user://settings.cfg")

const REPORT_COMPLETION_URL = "https://chromia.lol/savia-report-completion"
# a ranked pass sent with its replay (the server only gives XP with one)
const SUBMIT_PASS_URL = "https://chromia.lol/savia-submit-pass"
# a failed play's progress (%), for the Discord defeats feed (the server
# posts a new best on a hard ranked map there)
const REPORT_PROGRESS_URL = "https://chromia.lol/savia-report-progress"
const PASS_ENV_URL = "https://chromia.lol/savia-pass-env" # (ProcessScan.gd: DLLs, Cheat Engine)
const PLAYER_XP_URL = "https://chromia.lol/savia-player-xp"
const LEADERBOARD_URL = "https://chromia.lol/savia-leaderboard"
const LEADERBOARD_SP_URL = "https://chromia.lol/savia-leaderboard-sp"
const PUBLIC_LB_URL = "https://chromia.lol/savia-public/api/leaderboard/"
const UPLOAD_REPLAY_URL = "https://chromia.lol/savia-upload-replay"
const PASS_SETTINGS_URL = "https://chromia.lol/savia-pass-settings"

# With every pass: your display settings (SpectateSettings.collect) and their
# pictures go to the server as your saved ones, so every replay of your
# passes (the website's Watch replay, a video someone else makes) is shown
# your way. Sent whether or not spectators are allowed.
func send_pass_settings():
	if cid == "" or offline_mode:
		return
	var spec = load("res://scripts/SpectateSettings.gd")
	var lm = get_node_or_null("/root/LobbyManager")
	if lm != null:
		lm.upload_cursor_picture()
		lm.upload_spectate_assets()
	var req := HTTPRequest.new()
	req.timeout = 15
	add_child(req)
	req.connect("request_completed", self, "_on_pass_settings_sent", [req])
	var url := "%s?client_id=%s" % [pass_url(PASS_SETTINGS_URL), cid.http_escape()]
	if req.request(url, ["Content-Type: application/json"], true, HTTPClient.METHOD_POST, JSON.print(spec.collect())) != OK:
		req.queue_free()

func _on_pass_settings_sent(_result, _code, _headers, _body, req: HTTPRequest):
	req.queue_free()

func upload_replay_for_pass(song_id: String, replay_id: String):
	if cid == "" or song_id == "" or replay_id == "" or offline_mode:
		return
	var replay_path = Globals.p("user://replays/%s.sspre" % replay_id)
	var file = File.new()
	if file.open(replay_path, File.READ) != OK:
		return
	var bytes = file.get_buffer(file.get_len())
	file.close()
	var b64 = Marshalls.raw_to_base64(bytes)

	var http_request = HTTPRequest.new()
	add_child(http_request)
	http_request.connect("request_completed", self, "_on_replay_upload_completed", [http_request])
	var url = "%s?client_id=%s&song_id=%s" % [UPLOAD_REPLAY_URL, cid.http_escape(), song_id.http_escape()]
	var error = http_request.request(url, ["Content-Type: text/plain"], true, HTTPClient.METHOD_POST, b64)
	if error != OK:
		http_request.queue_free()

func _on_replay_upload_completed(_result, _response_code, _headers, _body, http_request: HTTPRequest):
	http_request.queue_free()

func fetch_leaderboard():
	var http_request = HTTPRequest.new()
	add_child(http_request)
	http_request.connect("request_completed", self, "_on_leaderboard_received", [http_request])
	# (the website's leaderboard, by device: LbModes.gd)
	var error = http_request.request(PUBLIC_LB_URL + "xp?limit=100" + load("res://scripts/ui/LbModes.gd").query())
	if error != OK:
		http_request.queue_free()

func _on_leaderboard_received(result, response_code, headers, body, http_request: HTTPRequest):
	http_request.queue_free()
	if response_code != 200:
		emit_signal("leaderboard_received", [])
		return
	var json_result = JSON.parse(body.get_string_from_utf8())
	if json_result.error != OK or typeof(json_result.result) != TYPE_DICTIONARY:
		emit_signal("leaderboard_received", [])
		return
	emit_signal("leaderboard_received", _lb_rows(json_result.result.get("entries", []), "xp"))

func fetch_leaderboard_sp():
	var http_request = HTTPRequest.new()
	add_child(http_request)
	http_request.connect("request_completed", self, "_on_leaderboard_sp_received", [http_request])
	var error = http_request.request(PUBLIC_LB_URL + "sp?limit=100" + load("res://scripts/ui/LbModes.gd").query())
	if error != OK:
		http_request.queue_free()

func _on_leaderboard_sp_received(result, response_code, headers, body, http_request: HTTPRequest):
	http_request.queue_free()
	if response_code != 200:
		emit_signal("leaderboard_sp_received", [])
		return
	var json_result = JSON.parse(body.get_string_from_utf8())
	if json_result.error != OK or typeof(json_result.result) != TYPE_DICTIONARY:
		emit_signal("leaderboard_sp_received", [])
		return
	emit_signal("leaderboard_sp_received", _lb_rows(json_result.result.get("entries", []), "sp"))

# (the public API gives each row's number as "value")
static func _lb_rows(entries, key: String) -> Array:
	var out := []
	if entries is Array:
		for e in entries:
			if e is Dictionary:
				var r: Dictionary = e.duplicate()
				if not r.has(key):
					r[key] = r.get("value", 0)
				out.append(r)
	return out

func check_player_xp():
	if cid == "":
		return
	var http_request = HTTPRequest.new()
	add_child(http_request)
	http_request.connect("request_completed", self, "_on_player_xp_received", [http_request])
	var error = http_request.request(PLAYER_XP_URL + "?client_id=" + cid.http_escape())
	if error != OK:
		http_request.queue_free()

func _on_player_xp_received(result, response_code, headers, body, http_request: HTTPRequest):
	http_request.queue_free()
	if response_code != 200:
		return
	var json_result = JSON.parse(body.get_string_from_utf8())
	if json_result.error != OK or typeof(json_result.result) != TYPE_DICTIONARY:
		return
	jp = int(json_result.result.get("xp", jp))
	sp = int(json_result.result.get("sp", sp))
	var t := int(json_result.result.get("trophies", trophies))
	if t != trophies:
		trophies = t
		emit_signal("trophies_changed")
	save_jp()

func current_speed_multiplier() -> float:
	if mod_speed_level >= 0 and mod_speed_level < Globals.speed_multi.size():
		return Globals.speed_multi[mod_speed_level]
	return 1.0

func current_xp_speed_multiplier() -> float:
	return pow(current_speed_multiplier(), 2)

# Level XP (PlayerLevel.gd) from the mods that make a map harder: each adds
# its share on top (x1 + the sum). The easier ones (No Fail, Extra Energy ...)
# add nothing.
const XP_MIN_NOTES = 20 # a map with fewer notes gives no level XP
func xp_mod_bonuses() -> Array:
	var b := []
	if mod_harderrock:
		b.append(["Harder Rock", 0.25])
	elif mod_hardrock:
		b.append(["Hard Rock", 0.12])
	if mod_hard_mode:
		b.append(["Hard Mode", 0.15])
	if mod_sudden_death:
		b.append(["Sudden Death", 0.12])
	if mod_no_regen:
		b.append(["No Regen", 0.06])
	if mod_ghost:
		b.append(["Ghost", 0.18])
	elif half_ghost:
		b.append(["Half Ghost", 0.08])
	if mod_nearsighted:
		b.append(["Nearsighted", 0.12])
	if mod_true_flashlight:
		b.append(["True Flashlight", 0.22])
	elif mod_flashlight:
		b.append(["Flashlight", 0.12])
	if mod_chaos:
		b.append(["Chaos", 0.12])
	if mod_earthquake:
		b.append(["Earthquake", 0.06])
	if mod_360:
		b.append(["360", 0.06])
	if mod_rotate_right or mod_rotate_left:
		b.append(["Rotate", 0.06])
	if mod_flip_right or mod_flip_left:
		b.append(["Flip", 0.04])
	return b

func xp_mod_multiplier() -> float:
	var m := 1.0
	for e in xp_mod_bonuses():
		m += float(e[1])
	return m

# how much of [from_ms, to_ms] (song ms) could be skipped
func skippable_in(from_ms: float, to_ms: float) -> float:
	var t := 0.0
	for g in song_skippable:
		t += max(0.0, min(to_ms, float(g[1])) - max(from_ms, float(g[0])))
	return t

func _get_active_mods_dict() -> Dictionary:
	return {
		"vr": vr, # how it was played (the website shows VR / Mobile / Spin badges)
		"mobile": device("mobile"),
		"quest": vr and OS.has_feature("quest"), # (the Quest leaderboards)
		"nofail": mod_nofail,
		"visual": visual_mode, # (Visual Map Mode: never sent as a pass, the server refuses it too)
		"extra_energy": mod_extra_energy,
		"no_regen": mod_no_regen,
		"speed_level": mod_speed_level,
		"mirror_x": mod_mirror_x,
		"mirror_y": mod_mirror_y,
		"nearsighted": mod_nearsighted,
		"ghost": mod_ghost,
		"half_ghost": half_ghost,
		"sudden_death": mod_sudden_death,
		"chaos": mod_chaos,
		"earthquake": mod_earthquake,
		"360": mod_360,
		"360_speed": mod_360_speed,
		"360_shuffle": mod_360 and mod_360_shuffle,
		"strobe": mod_strobe,
		"hardrock": mod_hardrock,
		"harderrock": mod_harderrock,
		"hard_mode": mod_hard_mode,
		"flashlight": flashlight_on(), # (True Flashlight counts as Flashlight wherever it isn't known)
		"true_flashlight": mod_true_flashlight,
		"reverse": mod_reverse,
		"blox_saber": mod_blox_saber, # (never sent as a pass: report_map_completion; the server refuses it too)
		"drunk": mod_drunk, # (never sent as a pass either)
		"rotate_right": mod_rotate_right,
		"rotate_left": mod_rotate_left,
		"flip_right": mod_flip_right,
		"flip_left": mod_flip_left,
		"coop": coop_now, # (a co-op lobby's play: never sent as a pass either)
		"spin": cam_unlock,
		# (Spin with the grid following the cursor: the Spin-lock camera preset,
		# negative HUD parallax. Leaderboards keep these apart from Spin)
		"spinlock": cam_unlock and float(ui_parallax) < 0.0,
		"note_pushback": do_note_pushback,
		"retain_pitch": retain_song_pitch,
		"speed_hitwindow": speed_hitwindow,
		"autoplay": (replay != null and replay.autoplayer),
		"paused": song_end_pause_count > 0,
		"start_offset": start_offset,
		"hitbox_size": note_hitbox_size,
		"health_model": health_model,
	}

# --- replays for ranked passes ---------------------------------------------------
# The server only gives XP on ranked maps with the play's replay, so every
# play is recorded, also with Settings > Record Replays off. Then the setting
# is only switched on for the song (not saved), and those replay files are
# deleted when you're back in the menu.
var _forced_replay: bool = false
var _forced_replay_files: Array = []

func begin_forced_replay():
	if replaying or record_replays:
		return
	record_replays = true
	_forced_replay = true

func note_replay_started():
	if _forced_replay and replay != null and String(replay.id) != "":
		_forced_replay_files.append(Globals.p("user://replays/%s.sspre" % replay.id))

func end_forced_replay():
	if _forced_replay:
		record_replays = false
		_forced_replay = false
	for p in _forced_replay_files:
		Directory.new().remove(p)
	_forced_replay_files.clear()

var _xp_eligibility_song_id: String = ""

# song id -> {"xp": the ranked map's value (0: not ranked), "same": the map is
# the ranked version}: for the HUD's SP (Settings > UI > Show SP)
var sp_rank_info := {}

func check_xp_eligibility_notice(song_id: String):
	if song_id == "":
		return
	var lobby_manager = get_node_or_null("/root/LobbyManager")
	if lobby_manager == null:
		return
	# (a replay: only the map's value for the HUD, no notice)
	_xp_eligibility_song_id = song_id if not replaying else ""
	if not lobby_manager.is_connected("map_rank_info_received", self, "_on_xp_eligibility_rank_info"):
		lobby_manager.connect("map_rank_info_received", self, "_on_xp_eligibility_rank_info")
	lobby_manager.get_map_rank(song_id)

func _on_xp_eligibility_rank_info(song_id: String, ranked: bool, xp: int, content_hash: String):
	# (kept for the HUD's SP; the map is compared with the ranked version later,
	# in the song: not here, where the menu's star rating may be reading it)
	if in_map and selected_song != null and String(selected_song.id) == song_id:
		sp_rank_info[song_id] = {"xp": xp if ranked else 0, "hash": content_hash, "same": null}
	if song_id != _xp_eligibility_song_id or selected_song == null or String(selected_song.id) != song_id:
		return
	_xp_eligibility_song_id = ""
	if not ranked:
		return
	var reasons := PoolStringArray()
	if content_hash != "" and content_hash != selected_song.compute_chart_hash():
		reasons.append("map doesn't match the ranked version (the map's screen has a button to get it)")
	if not (is_equal_approx(hitwindow_ms, 55.0) or is_equal_approx(hitwindow_ms, 58.0)):
		reasons.append("hitwindow isn't a ranked value (55ms/58ms)")
	if not is_equal_approx(note_hitbox_size, 1.14):
		reasons.append("hitbox size isn't the default (1.14)")
	if health_model != Globals.HP_SOUNDSPACE:
		reasons.append("health model isn't Default (Sound Space)")
	if mod_nofail:
		reasons.append("NoFail is on")
	if mod_extra_energy:
		reasons.append("Extra Energy is on")
	if replay != null and replay.autoplayer:
		reasons.append("Autoplay is on")
	if start_offset != 0:
		reasons.append("not starting from 0:00")
	if not show_xp_notifications:
		return
	if reasons.size() > 0:
		Globals.notify(Globals.NOTIFY_WARN, "Won't count for SP — %s" % reasons.join(", "), "SP Not Valid")
	else:
		# the SP a full pass gives at this speed (server passSp: speed at most 3x)
		var s: float = min(current_speed_multiplier(), 3.0)
		Globals.notify(Globals.NOTIFY_INFO, "This map is ranked for %d SP." % int(round(xp * s * s)), "SP Valid")

var _hwid_computed: bool = false
var _cached_hwid: String = ""
func get_hardware_id() -> String:
	if _hwid_computed:
		return _cached_hwid
	_hwid_computed = true
	# On Windows this is the registry MachineGuid (Godot reads it directly; the
	# old "reg query" child process got flagged by antivirus).
	var raw := String(OS.get_unique_id()).strip_edges()
	_cached_hwid = raw.sha256_text() if raw != "" else ""
	return _cached_hwid

# Offline RP (see RhythiaPoints.gd). Counts passes played the ranked way:
# same rules as XP, minus the server-only checks.
func award_offline_rp():
	if replaying or selected_song == null or song_end_type != Globals.END_PASS:
		return
	if not offline_rp_rules_ok():
		return
	var stars: float = selected_song.get_star_rating()
	if stars <= 0.0:
		return
	var acc: float = float(song_end_hits) / max(float(song_end_total_notes), 1.0)
	var store = preload("res://scripts/RhythiaPoints.gd").get_store()
	var res: Dictionary = store.record(String(selected_song.id), String(selected_song.name), stars, current_speed_multiplier(), acc, song_end_misses)
	if res.best and show_xp_notifications:
		Globals.notify(Globals.NOTIFY_INFO, "%d RP (+%d total)" % [int(round(res.rp)), int(round(res.gained))], "New best RP")

# The ranked-way rules a pass needs to give RP (also the HUD's RP readout).
# The SP a pass of the selected map would give at this accuracy, as the server
# works it out (server/src/ranking.js passSp: the map's value x speed^2 x
# accuracy^2, speed at most 3x, nothing under 60%). -1: it can't give SP (not
# ranked, not the ranked version, or the rules XP needs aren't kept), or the
# map's value hasn't come from the server yet.
func sp_for_accuracy(accuracy: float) -> int:
	if selected_song == null:
		return -1
	var info = sp_rank_info.get(String(selected_song.id))
	if not (info is Dictionary) or int(info.xp) <= 0:
		return -1
	if info.same == null: # (once per song)
		if String(info.hash) == "":
			info.same = true
		else:
			lock_song_notes(selected_song)
			doing("comparing the notes of %s with the ranked version" % String(selected_song.id))
			info.same = String(info.hash) == selected_song.compute_chart_hash()
			doing("")
			unlock_song_notes(selected_song)
	if not bool(info.same):
		return -1
	if not offline_rp_rules_ok(true):
		return -1
	accuracy = clamp(accuracy, 0.0, 1.0)
	if accuracy < 0.6:
		return 0
	var speed: float = clamp(current_speed_multiplier(), 0.05, 3.0)
	return int(round(int(info.xp) * speed * speed * accuracy * accuracy))

func offline_rp_rules_ok(ignore_pauses: bool = false) -> bool:
	if mod_nofail or visual_mode or mod_extra_energy or mod_reverse or mod_blox_saber or mod_drunk or coop_now or start_offset != 0 or (song_end_pause_count > 0 and not ignore_pauses):
		return false
	if replay != null and replay.autoplayer:
		return false
	if not (is_equal_approx(hitwindow_ms, 55.0) or is_equal_approx(hitwindow_ms, 58.0)):
		return false
	return is_equal_approx(note_hitbox_size, 1.14) and health_model == Globals.HP_SOUNDSPACE

# A pass's address: on a test build with Send Passes to the Main Server on,
# the main server's (the test build's addresses all point at the test server:
# the main one is put together here so the build's swap leaves it alone)
func pass_url(url: String) -> String:
	if not passes_to_main or Online.build_channel() != "test":
		return url
	var path_at := url.find("/", 8)
	return "https://" + "chromia" + "." + "lol" + (url.substr(path_at) if path_at > 0 else "")

# A failed play: how far into the map you got (0-1). Game.end, on a fail.
# The server decides whether it's posted (the map has to be in the defeats
# feed, and it has to be your new best at or above the map's list %).
func report_progress(song_id: String, fraction: float):
	if cid == "" or song_id == "" or offline_mode or mod_blox_saber or mod_drunk or coop_now:
		return
	var percent := int(floor(clamp(fraction, 0.0, 1.0) * 100.0))
	if percent < 1 or percent > 99:
		return
	var content_hash: String = selected_song.compute_chart_hash() if selected_song != null else ""
	var req := HTTPRequest.new()
	add_child(req)
	req.connect("request_completed", self, "_on_progress_reported", [req, percent])
	var url := "%s?client_id=%s&song_id=%s&percent=%d&speed=%s&content_hash=%s&hitwindow=%s&mods=%s" % [
		pass_url(REPORT_PROGRESS_URL), cid.http_escape(), song_id.http_escape(), percent, str(current_speed_multiplier()),
		content_hash.http_escape(), str(hitwindow_ms), JSON.print(_get_active_mods_dict()).http_escape()
	]
	if req.request(url) != OK:
		req.queue_free()

func _on_progress_reported(_result, response_code, _headers, body, req: HTTPRequest, percent: int):
	req.queue_free()
	if response_code != 200:
		return
	var j = JSON.parse(body.get_string_from_utf8())
	if j.error != OK or typeof(j.result) != TYPE_DICTIONARY:
		return
	if bool(j.result.get("posted", false)):
		Globals.notify(Globals.NOTIFY_SUCCEED, "Your %d%% is a new best on this map, so it was posted in the Discord's defeats channel." % percent, "New best: %d%%" % percent, 6)

var _offline_pass_told := false
func report_map_completion(song_id: String):
	if cid == "" or song_id == "":
		return
	if coop_now: # (co-op: two players, one play, so never sent)
		Globals.notify(Globals.NOTIFY_INFO, "Co-op plays don't count for the leaderboards (no XP, SP or leaderboard).", "Score not submitted", 6)
		return
	if mod_blox_saber: # (Blox Saber: pausing without the wait, so never sent)
		Globals.notify(Globals.NOTIFY_INFO, "Blox Saber is on, so this score isn't sent (no XP, SP or leaderboard).", "Score not submitted", 6)
		return
	if mod_drunk: # (Drunk: never sent)
		Globals.notify(Globals.NOTIFY_INFO, "Drunk is on, so this score isn't sent (no XP, SP or leaderboard).", "Score not submitted", 6)
		return
	if offline_mode: # (Offline Mode: scores stay on your computer)
		if not _offline_pass_told:
			_offline_pass_told = true
			Globals.notify(Globals.NOTIFY_INFO, "Offline Mode is on, so your scores aren't sent (no XP, SP or leaderboard). Turn it off in Settings > Online.", "Score not submitted", 8)
		return
	var content_hash = selected_song.compute_chart_hash() if selected_song != null else ""
	var replay_id_snapshot = replay.id if replay != null else ""
	send_pass_settings()
	# ranked maps only give XP with the play's replay (recorded even with
	# Record Replays off, see begin_forced_replay): it goes with the score
	var replay_b64 := ""
	if replay_id_snapshot != "":
		var rf := File.new()
		if rf.open(Globals.p("user://replays/%s.sspre" % replay_id_snapshot), File.READ) == OK:
			replay_b64 = Marshalls.raw_to_base64(rf.get_buffer(rf.get_len()))
			rf.close()
	var http_request = HTTPRequest.new()
	add_child(http_request)
	http_request.connect("request_completed", self, "_on_report_completion_received", [http_request, song_id, replay_id_snapshot, replay_b64 != ""])
	var mods_json = JSON.print(_get_active_mods_dict())
	var url = "%s?client_id=%s&song_id=%s&speed=%s&content_hash=%s&misses=%s&note_count=%s&hitwindow=%s&mods=%s&hwid=%s&tz=%d" % [
		pass_url(SUBMIT_PASS_URL if replay_b64 != "" else REPORT_COMPLETION_URL), cid.http_escape(), song_id.http_escape(), str(current_speed_multiplier()), content_hash.http_escape(),
		str(song_end_misses), str(song_end_total_notes), str(hitwindow_ms), mods_json.http_escape(), get_hardware_id().http_escape(), utc_offset_min()
	]
	if replay_b64 != "":
		yield(_send_pass_env(cid), "completed")
	var error
	if replay_b64 != "":
		error = http_request.request(url, ["Content-Type: text/plain"], true, HTTPClient.METHOD_POST, replay_b64)
	else:
		error = http_request.request(url)
	if error != OK:
		http_request.queue_free()

# minutes ahead of UTC here now (summer time too): which day a pass was for you,
# on the website profile's Activity
func utc_offset_min() -> int:
	var here: int = OS.get_unix_time_from_datetime(OS.get_datetime(false))
	var utc: int = OS.get_unix_time_from_datetime(OS.get_datetime(true))
	return int(clamp(round(float(here - utc) / 900.0) * 15, -720, 840))

# Before a ranked pass: a fresh scan (ProcessScan.gd, up to 4 s) combined
# with the one from the menu before the song goes to the server, which keeps it for
# the pass that follows (Cheat Engine: the pass is refused). An older server
# without /savia-pass-env just answers 404 and the pass goes as before.
func _send_pass_env(for_cid: String):
	yield(get_tree(), "idle_frame") # (always a coroutine, for the yield above)
	var scan = load("res://scripts/ProcessScan.gd")
	if not scan.supported() or for_cid == "":
		return
	var s = scan.instance()
	s.start(true)
	var waited := 0.0
	while s.busy and waited < 4.0:
		yield(get_tree(), "idle_frame")
		waited += get_process_delta_time()
	var req := HTTPRequest.new()
	req.timeout = 6
	add_child(req)
	var url: String = "%s?client_id=%s" % [pass_url(PASS_ENV_URL), for_cid.http_escape()]
	var err = req.request(url, ["Content-Type: application/json"], true, HTTPClient.METHOD_POST, JSON.print(s.env()))
	var more := false
	if err == OK:
		var res: Array = yield(req, "request_completed")
		if int(res[1]) == 200 and res[3] is PoolByteArray:
			var j = JSON.parse(res[3].get_string_from_utf8())
			more = j.error == OK and j.result is Dictionary and bool(j.result.get("detail", false))
	req.queue_free()
	if not more:
		return
	# (the server can ask for more detail with a pass)
	var req2 := HTTPRequest.new()
	req2.timeout = 6
	add_child(req2)
	if req2.request(url, ["Content-Type: application/json"], true, HTTPClient.METHOD_POST, JSON.print(s.programs())) == OK:
		yield(req2, "request_completed")
	req2.queue_free()

const XP_REJECT_REASONS := {
	"hash_mismatch": "your copy of the map doesn't match the ranked version (the map's screen has a button to get it)",
	"invalid_hitwindow": "hitwindow isn't a ranked value (55ms/58ms)",
	"invalid_hitbox_size": "hitbox size isn't the default (1.14)",
	"invalid_health_model": "health model isn't Default (Sound Space)",
	"nofail_or_autoplay": "NoFail/Autoplay disqualifies a pass",
	"extra_energy": "Extra Energy disqualifies a pass",
	"paused": "pausing disqualifies a pass",
	"nonzero_start_offset": "you didn't start from the beginning",
	"debounced": "you already scored this map recently",
}

const UNRANKED_MAP_URL = "https://chromia.lol/savia-unranked-map"
func _send_unranked_map(song_id: String):
	var song = registry_song.get_item(song_id) if registry_song != null and registry_song.idx_id.has(song_id) else null
	if not (song is Object) or String(song.get("filePath")) == "": # (get_item gives false for a map that isn't there)
		return
	var f := File.new()
	if f.open(String(song.filePath), File.READ) != OK:
		return
	var n := f.get_len()
	if n < 16 or n > 32 * 1024 * 1024 or f.get_buffer(4).get_string_from_ascii() != "SS+m":
		f.close()
		return # (only .sspm maps, up to 32 MB)
	f.seek(0)
	var bytes := f.get_buffer(n)
	f.close()
	var r := HTTPRequest.new()
	r.timeout = 120
	r.use_threads = OS.can_use_threads()
	add_child(r)
	r.connect("request_completed", self, "_on_unranked_map_sent", [r])
	if r.request_raw("%s?client_id=%s&song_id=%s" % [pass_url(UNRANKED_MAP_URL), cid.http_escape(), song_id.http_escape()], ["Content-Type: application/octet-stream"], true, HTTPClient.METHOD_POST, bytes) != OK:
		r.queue_free()

func _on_unranked_map_sent(_result, _code, _h, _body, r: HTTPRequest):
	r.queue_free()

func _on_report_completion_received(result, response_code, headers, body, http_request: HTTPRequest, song_id: String, replay_id_snapshot: String, sent_replay: bool = false):
	http_request.queue_free()
	if response_code != 200:
		Globals.notify(Globals.NOTIFY_ERROR, "Couldn't reach the server to submit your score.", "Score Not Submitted")
		return
	var json_result = JSON.parse(body.get_string_from_utf8())
	if json_result.error != OK or typeof(json_result.result) != TYPE_DICTIONARY:
		Globals.notify(Globals.NOTIFY_ERROR, "Couldn't reach the server to submit your score.", "Score Not Submitted")
		return
	var data = json_result.result
	# an unranked map's pass is kept for your website profile (Recent); the
	# server asks for the map when it doesn't have it, so the replay can play
	# there (not when you turned off sharing your maps)
	if bool(data.get("want_map", false)) and share_maps_with_spectators:
		_send_unranked_map(song_id)
	var before = jp
	var before_sp = sp
	var awarded = int(data.get("awarded", 0))
	var sp_awarded = int(data.get("sp_awarded", 0))
	jp = int(data.get("total_xp", jp))
	sp = int(data.get("total_sp", sp))
	save_jp()
	if awarded > 0:
		emit_signal("jp_changed", awarded)
		var msg = "+%d XP (%d → %d)" % [awarded, before, jp]
		if sp_awarded > 0:
			emit_signal("sp_changed", sp_awarded)
			msg += "\n+%d SP (%d → %d)" % [sp_awarded, before_sp, sp]
		else:
			msg += "\nSP unchanged (%d) — not a new best on this map" % sp
		if show_xp_notifications:
			Globals.notify(Globals.NOTIFY_SUCCEED, msg, "Score Submitted")
		if record_replays and not sent_replay: # (sent with the score already)
			upload_replay_for_pass(song_id, replay_id_snapshot)
	elif data.has("reason"):
		var reason_text = XP_REJECT_REASONS.get(Globals.s(data.reason), Globals.s(data.reason))
		if show_xp_notifications:
			Globals.notify(Globals.NOTIFY_WARN, "No XP awarded — %s" % reason_text, "Score Not Submitted")

# The server gives your picture as "/savia-avatar/<id>.png", without its own
# address. Kept like that, every place that showed your picture asked for an
# address that isn't one ("Error parsing URL" in the log) and showed nothing.
const SITE_ADDRESS = "https://chromia.lol"
static func site_url(u: String) -> String:
	return SITE_ADDRESS + u if u.begins_with("/") else u

func _save_discord_profile():
	var config = ConfigFile.new()
	config.load("user://settings.cfg")
	config.set_value("profile", "discord_id", discord_user.get("id", ""))
	config.set_value("profile", "discord_username", discord_user.get("username", ""))
	config.set_value("profile", "discord_display_name", discord_user.get("display_name", ""))
	config.set_value("profile", "discord_avatar_url", discord_user.get("avatar_url", ""))
	config.save("user://settings.cfg")

const DISCORD_LOGIN_START_URL = "https://chromia.lol/savia-discord-login-start"
const DISCORD_LOGIN_POLL_URL = "https://chromia.lol/savia-discord-login-poll"
const DISCORD_LINK_URL = "https://chromia.lol/savia-discord-link"
const DISCORD_UNLINK_URL = "https://chromia.lol/savia-discord-unlink"
const ACCOUNTS_URL = "https://chromia.lol/savia-accounts"

# Owners' alt account for testing (server src/alts.js): their main account and
# one alt, switched between in Settings (DiscordAccount.gd). The alt is a
# separate player with no staff permissions; the main stays the Discord's.
signal accounts_changed
var accounts: Array = [] # [{client_id, number, name, main}], empty: no switcher
var can_make_alt: bool = false

func check_accounts():
	if cid == "":
		return
	var r := HTTPRequest.new()
	add_child(r)
	r.connect("request_completed", self, "_on_accounts_received", [r, ""])
	if r.request(ACCOUNTS_URL + "?client_id=" + cid.http_escape()) != OK:
		r.queue_free()

func make_alt_account():
	if cid == "":
		return
	var r := HTTPRequest.new()
	add_child(r)
	r.connect("request_completed", self, "_on_accounts_received", [r, "alt"])
	if r.request(ACCOUNTS_URL + "/alt?client_id=" + cid.http_escape(), [], true, HTTPClient.METHOD_POST, "") != OK:
		r.queue_free()

func _on_accounts_received(_result, code, _h, body, r: HTTPRequest, then: String):
	r.queue_free()
	var j = JSON.parse(body.get_string_from_utf8()) if code == 200 else null
	if j == null or j.error != OK or typeof(j.result) != TYPE_DICTIONARY:
		if then == "alt":
			Globals.notify(Globals.NOTIFY_ERROR, "Couldn't reach the server.", "Alt Account")
		return
	var d: Dictionary = j.result
	if then == "alt" and not bool(d.get("ok", false)):
		Globals.notify(Globals.NOTIFY_ERROR, String(d.get("error", "Couldn't make the alt account.")), "Alt Account")
		return
	accounts = d.get("accounts") if d.get("accounts") is Array else []
	can_make_alt = bool(d.get("can_make_alt", false))
	emit_signal("accounts_changed")
	if then == "alt":
		# straight onto the new alt
		for a in accounts:
			if not bool(a.get("main", false)):
				switch_to_account(String(a.get("client_id", "")))
				break

# D. Jarvis, the official bot (server src/djarvis.js): admins see him in the
# accounts list (bot: true) and can play as him. The account you came from is
# kept on this device (client db "bot_return") for Back to my account: the bot's
# account has no switcher of its own.
func bot_account() -> Dictionary:
	for a in accounts:
		if bool(a.get("bot", false)):
			return a
	return {}

func on_bot_account() -> bool:
	var back := String(_read_client_db().get("bot_return", ""))
	return back != "" and back != cid

func switch_to_bot():
	var b := bot_account()
	var id := String(b.get("client_id", ""))
	if id == "" or id == cid:
		return
	var db = _read_client_db()
	db["bot_return"] = cid
	_write_client_db(db)
	switch_account(id)
	accounts = []
	Globals.notify(Globals.NOTIFY_INFO, "You're playing as D. Jarvis now. Profile > Back to my account takes you back.", "Switched Account")
	emit_signal("accounts_changed")
	emit_signal("discord_login_changed")

func back_from_bot():
	var db = _read_client_db()
	var back := String(db.get("bot_return", ""))
	if back == "":
		return
	db.erase("bot_return")
	_write_client_db(db)
	if back != cid:
		switch_account(back)
	Globals.notify(Globals.NOTIFY_INFO, "You're back on your own account.", "Switched Account")
	check_accounts()
	emit_signal("accounts_changed")
	emit_signal("discord_login_changed")

func on_alt_account() -> bool:
	for a in accounts:
		if String(a.get("client_id", "")) == cid:
			return not bool(a.get("main", false))
	return false

# to the other account in the list (main <-> alt)
func switch_to_account(id: String):
	if id == "" or id == cid:
		return
	var known := false
	for a in accounts:
		if String(a.get("client_id", "")) == id:
			known = true
	if not known:
		return
	switch_account(id)
	var name := ""
	for a in accounts:
		if String(a.get("client_id", "")) == id:
			name = "%s (#%s)" % [String(a.get("name", "")), str(a.get("number", ""))]
	Globals.notify(Globals.NOTIFY_INFO, "You're playing as %s now." % name, "Switched Account")
	emit_signal("accounts_changed")
	emit_signal("discord_login_changed")

const DISCORD_LOGIN_POLL_INTERVAL_SEC = 2.0
const DISCORD_LOGIN_TIMEOUT_SEC = 180.0
# VR: logging in in the headset's browser or on the computer
# (DiscordLoginPanel.gd) takes longer
const DISCORD_LOGIN_TIMEOUT_VR_SEC = 600.0
var _discord_login_timer: Timer = null
var _discord_login_elapsed: float = 0.0
var discord_login_url: String = ""

func _discord_login_timeout() -> float:
	return DISCORD_LOGIN_TIMEOUT_VR_SEC if (vr or OS.has_feature("quest")) else DISCORD_LOGIN_TIMEOUT_SEC

# seconds left to finish logging in (0 if not logging in)
func discord_login_left() -> float:
	if _discord_login_timer == null or _discord_login_timer.is_stopped():
		return 0.0
	return max(0.0, _discord_login_timeout() - _discord_login_elapsed)

func cancel_discord_login():
	if _discord_login_timer != null:
		_discord_login_timer.stop()
	discord_login_error = ""
	emit_signal("discord_login_changed")

func check_discord_link():
	if cid == "" or discord_user.has("id"):
		return
	var http_request = HTTPRequest.new()
	add_child(http_request)
	http_request.connect("request_completed", self, "_on_discord_link_checked", [http_request])
	var error = http_request.request(DISCORD_LINK_URL + "?client_id=" + cid.http_escape())
	if error != OK:
		http_request.queue_free()

func _on_discord_link_checked(result, response_code, headers, body, http_request: HTTPRequest):
	http_request.queue_free()
	if response_code != 200:
		return
	var json_result = JSON.parse(body.get_string_from_utf8())
	if json_result.error != OK or typeof(json_result.result) != TYPE_DICTIONARY:
		return
	var data = json_result.result
	if bool(data.get("linked", false)) and typeof(data.get("discord_user")) == TYPE_DICTIONARY:
		_apply_discord_user(data.discord_user)

func _apply_discord_user(du: Dictionary):
	discord_user = {
		"id": Globals.s(du.get("id", "")),
		"username": Globals.s(du.get("username", "")),
		"display_name": Globals.s(du.get("global_name", du.get("display_name", ""))),
		"avatar_url": site_url(Globals.s(du.get("avatar_url", ""))),
	}
	_save_discord_profile()
	emit_signal("discord_login_changed")
	check_accounts() # (an owner: the alt account switcher)
	if Online.is_tester():
		# a tester account: get the test build now (UpdateWatcher.gd)
		var w = get_tree().root.get_node_or_null("UpdateWatcher")
		if w != null and w.has_method("check_now"):
			w.check_now()

func unlink_discord():
	if cid == "" or not discord_user.has("id"):
		return
	var http_request = HTTPRequest.new()
	add_child(http_request)
	http_request.connect("request_completed", self, "_on_discord_unlink_received", [http_request])
	var error = http_request.request(DISCORD_UNLINK_URL + "?client_id=" + cid.http_escape())
	if error != OK:
		http_request.queue_free()
		Globals.notify(Globals.NOTIFY_ERROR, "Couldn't reach the server to sign out.", "Sign Out Failed")
		emit_signal("discord_login_changed") # (the buttons wait for this)

func _on_discord_unlink_received(_result, response_code, _headers, _body, http_request: HTTPRequest):
	http_request.queue_free()
	if response_code != 200:
		Globals.notify(Globals.NOTIFY_ERROR, "Couldn't reach the server to sign out of Discord.", "Sign Out Failed")
		emit_signal("discord_login_changed") # (the buttons wait for this)
		return
	discord_user = {}
	var config = ConfigFile.new()
	config.load("user://settings.cfg")
	config.set_value("profile", "discord_id", "")
	config.set_value("profile", "discord_username", "")
	config.set_value("profile", "discord_display_name", "")
	config.set_value("profile", "discord_avatar_url", "")
	config.save("user://settings.cfg")
	switch_account(_generate_simple_id())
	emit_signal("discord_login_changed")

func start_discord_login():
	if cid == "":
		return
	discord_login_error = ""
	var http_request = HTTPRequest.new()
	add_child(http_request)
	http_request.connect("request_completed", self, "_on_discord_login_start_received", [http_request])
	var error = http_request.request(DISCORD_LOGIN_START_URL + "?client_id=" + cid.http_escape() + "&can_switch=1")
	if error != OK:
		discord_login_error = "Couldn't reach the server."
		emit_signal("discord_login_changed")
		http_request.queue_free()

func _on_discord_login_start_received(result, response_code, headers, body, http_request: HTTPRequest):
	http_request.queue_free()
	if response_code != 200:
		discord_login_error = "Couldn't reach the server."
		emit_signal("discord_login_changed")
		return
	var json_result = JSON.parse(body.get_string_from_utf8())
	if json_result.error != OK or typeof(json_result.result) != TYPE_DICTIONARY or json_result.result.has("error"):
		discord_login_error = "Discord login isn't set up on the server yet."
		emit_signal("discord_login_changed")
		return
	discord_login_url = String(json_result.result.get("url", ""))
	if vr or OS.has_feature("quest"):
		# in the headset: a panel with the steps (the Quest's browser opens
		# from its button, over the game); PC VR opens the page on the computer
		load("res://scripts/ui/settings/DiscordLoginPanel.gd").show_for(discord_login_url)
		if not OS.has_feature("quest"):
			OS.shell_open(discord_login_url)
	else:
		OS.shell_open(discord_login_url)
	_discord_login_elapsed = 0.0
	if _discord_login_timer == null:
		_discord_login_timer = Timer.new()
		_discord_login_timer.wait_time = DISCORD_LOGIN_POLL_INTERVAL_SEC
		_discord_login_timer.connect("timeout", self, "_poll_discord_login")
		add_child(_discord_login_timer)
	_discord_login_timer.start()
	emit_signal("discord_login_changed")

func _poll_discord_login():
	_discord_login_elapsed += DISCORD_LOGIN_POLL_INTERVAL_SEC
	if _discord_login_elapsed > _discord_login_timeout():
		_discord_login_timer.stop()
		discord_login_error = "Login timed out — try again."
		emit_signal("discord_login_changed")
		return
	var http_request = HTTPRequest.new()
	add_child(http_request)
	http_request.connect("request_completed", self, "_on_discord_login_poll_received", [http_request])
	var error = http_request.request(DISCORD_LOGIN_POLL_URL + "?client_id=" + cid.http_escape())
	if error != OK:
		http_request.queue_free()

func _on_discord_login_poll_received(result, response_code, headers, body, http_request: HTTPRequest):
	http_request.queue_free()
	if response_code != 200:
		return
	var json_result = JSON.parse(body.get_string_from_utf8())
	if json_result.error != OK or typeof(json_result.result) != TYPE_DICTIONARY:
		return
	var data = json_result.result
	var status = Globals.s(data.get("status", "pending"))
	if status == "complete" and typeof(data.get("discord_user")) == TYPE_DICTIONARY:
		if _discord_login_timer != null:
			_discord_login_timer.stop()
		# (the account of this Discord: its own stats, not this device's last account)
		var account_id = Globals.s(data.get("client_id", ""))
		if account_id != "" and account_id != cid:
			switch_account(account_id)
		_apply_discord_user(data.discord_user)
	elif status == "error":
		if _discord_login_timer != null:
			_discord_login_timer.stop()
		discord_login_error = Globals.s(data.get("error", "Discord login failed."))
		emit_signal("discord_login_changed")

func check_for_update_log():
	var config = ConfigFile.new()
	config.load("user://settings.cfg")

	var client_id = _ensure_client_id()
	Rhythia.cid = client_id


	var current_version = ProjectSettings.get_setting("application/config/version")
	var last_seen_version = config.get_value("internal", "last_version", "0.0.0")

	if _is_testing_version(current_version):
		return

	if current_version != last_seen_version:
		# (no "What's New" popup after an update: it was big and in the way;
		# the notes stay in the Update Log)
		# Reload first so changes made since the start of this function aren't lost.
		config = ConfigFile.new()
		config.load("user://settings.cfg")
		config.set_value("internal", "last_version", current_version)
		config.save("user://settings.cfg")

func _is_testing_version(v: String) -> bool:
	return v.findn("-testin") != -1

func _generate_simple_id() -> String:
	randomize()
	var chars = "abcdefghijklmnopqrstuvwxyz0123456789"
	var id = ""
	for i in range(16): id += chars[randi() % chars.length()]
	return id

const VERSION_SEQUENCE = [
	"may23-2026-e", "may23-2026-f", "may23-2026-g", "may23-2026-h",
	"may24-2026-a", "may24-2026-b", "may24-2026-c", "may24-2026-d",
	"may24-2026-e", "may29-2026-a", "may29-2026-b", "may31-2026-a",
	"june2-2026-a", "june2-2026-b", "june2-2026-c", "june3-2026-a",
	"july6-2026-a", "july13-2026-online-testing", "july14-2026-online-testing-2",
	"july14-2026-online-testing-3", "july15-2026-a", "july18-2026-a",
	"july18-2026-b", "july19-2026-a", "july23-2026-a", "july23-2026-b",
	"july24-2026-a", "july24-2026-b", "july25-2026-a", "july25-2026-b",
	"july25-2026-c", "july26-2026-a", "july27-2026-a", "sep27-2026-web-a",
	"sep27-2026-web-b", "oct16-2026-a", "oct16-2026-b", "oct17-2026-a", "oct17-2026-b", "oct17-2026-c", "oct17-2026-d", "oct17-2026-e", "oct17-2026-f", "oct17-2026-g", "oct18-2026-a", "oct18-2026-b", "oct18-2026-c", "oct18-2026-d", "oct18-2026-e", "oct18-2026-f", "oct18-2026-g", "oct18-2026-h", "oct18-2026-i", "oct18-2026-j", "oct18-2026-k", "oct18-2026-l", "oct18-2026-m", "oct18-2026-n", "oct18-2026-o", "oct18-2026-p", "oct18-2026-q", "oct18-2026-r", "oct18-2026-s", "oct18-2026-t", "oct18-2026-u", "oct18-2026-v", "oct18-2026-w", "oct18-2026-x", "oct18-2026-y", "oct18-2026-z", "oct19-2026-a", "oct19-2026-b", "oct19-2026-c", "oct19-2026-d", "oct19-2026-e", "oct19-2026-f", "oct19-2026-g", "oct19-2026-h", "oct19-2026-i", "oct19-2026-j", "oct19-2026-k", "oct19-2026-l", "oct19-2026-m", "oct19-2026-n", "oct19-2026-o", "oct19-2026-p", "oct19-2026-q", "oct19-2026-r", "oct19-2026-s", "oct20-2026-a", "oct20-2026-b", "oct20-2026-c", "oct20-2026-d", "oct20-2026-e", "oct20-2026-f", "oct20-2026-g", "oct20-2026-h", "oct20-2026-i", "oct20-2026-j", "oct20-2026-k", "oct20-2026-l", "oct20-2026-m", "oct20-2026-n", "oct20-2026-o", "oct20-2026-p", "oct20-2026-q", "oct20-2026-r", "oct20-2026-s", "oct20-2026-t", "oct20-2026-u", "oct20-2026-v", "oct20-2026-w", "oct20-2026-x", "oct20-2026-y", "oct21-2026-a", "oct21-2026-b", "oct21-2026-c", "oct21-2026-d", "oct21-2026-e", "oct21-2026-f", "oct21-2026-g", "oct21-2026-h", "oct21-2026-i", "oct21-2026-j", "oct21-2026-k", "oct21-2026-l", "oct21-2026-m", "oct21-2026-n", "oct21-2026-o", "oct21-2026-p", "oct22-2026-a", "oct22-2026-b", "oct22-2026-c", "oct22-2026-d", "oct22-2026-e", "oct22-2026-f", "oct22-2026-g", "oct22-2026-h", "oct22-2026-i", "oct22-2026-j", "oct22-2026-k", "oct22-2026-l", "oct22-2026-m", "oct22-2026-n", "oct22-2026-o", "oct22-2026-p", "oct22-2026-q", "oct22-2026-r", "oct22-2026-s", "oct22-2026-t", "oct23-2026-a", "oct23-2026-b", "oct23-2026-c", "oct23-2026-d", "oct23-2026-e", "oct23-2026-f", "oct23-2026-g", "oct23-2026-h", "oct24-2026-a", "oct24-2026-b", "oct24-2026-c", "oct24-2026-d", "oct24-2026-e", "oct25-2026-a", "oct26-2026-a", "oct26-2026-b", "oct26-2026-c", "oct26-2026-d", "oct26-2026-e", "oct26-2026-f", "oct27-2026-a", "oct27-2026-b", "oct27-2026-c", "oct27-2026-d", "oct27-2026-e", "oct27-2026-f", "oct27-2026-g", "oct27-2026-h", "oct27-2026-i", "oct27-2026-j", "oct27-2026-k", "oct27-2026-l", "oct27-2026-m", "oct28-2026-a", "oct28-2026-b", "oct28-2026-c", "oct28-2026-d", "oct28-2026-e", "oct28-2026-f", "oct29-2026-a", "oct29-2026-b", "oct29-2026-c", "oct29-2026-d", "oct29-2026-f", "oct29-2026-e", "oct29-2026-g", "oct29-2026-h", "oct30-2026-a", "oct30-2026-b", "oct30-2026-c", "oct30-2026-d", "oct31-2026-a", "oct31-2026-b", "oct31-2026-c", "oct31-2026-d", "oct31-2026-e", "oct31-2026-f", "nov1-2026-a", "nov1-2026-b", "nov2-2026-a", "nov4-2026-a", "nov7-2026-a", "nov7-2026-b", "nov8-2026-a", "nov10-2026-a", "nov11-2026-a", "nov13-2026-a", "nov13-2026-b", "nov15-2026-a", "nov15-2026-b", "nov16-2026-a", "nov18-2026-a", "nov19-2026-a", "nov21-2026-a", "nov22-2026-a", "nov25-2026-a", "nov26-2026-a", "nov30-2026-a", "dec1-2026-a", "dec5-2026-a"
]


const VERSION_NOTES = {
	"dec5-2026-a": "- VR: the Spectate window (the player list) and the Map Browser are much lighter. Each card is now one picture that is only made again when something on it changes, instead of fifteen to twenty separate things drawn every time the menu is drawn.\n- Quest: the picture frames round profile pictures in lists hold still. Working one out again took most of a frame on a headset, and with the Spectate window open one was worked out in every frame: that was most of why the player list lagged.\n- VR: scrolling the Spectate list no longer stops for a moment each time a new row of cards or a new kind of picture frame comes into sight.\n- Computers: small stutters while playing, after you had watched or followed someone or started a map with the Spectate window open. The game went on receiving the whole list of who is online, about once a second for the rest of the session, and read it in the middle of the song (the more people online, the bigger the stutter). The list now stops when you play a map by yourself.\n- VSync on: no small stutter every ten seconds in a map (the game asked Windows for the screen's refresh rate during the song).\n- The check of your map files for older clients, and the anti-cheat's look at running programs, wait while a map is played instead of running into the start of it.\n- Linux: the menu's frame limit no longer asks the system about the window on every frame (about 3 ms of each one).\n- Each song's line in the game's log now also counts small stutters (frames of 4 ms or more that stand out from the usual one) and says, for the worst of them, whether the game's own scripts, a message from the server or something outside the game took the time. A lag report sent with Settings > Crash Reports > Send this session's log now says where small stutters come from.\n- Rhythia skin HUD: Settings > UI is followed again. With Simple HUD on there is only Pauses and Misses beside the grid, as the settings' preview shows (the skin's ring, grade, accuracy, score, notes and the combo in the grid all still showed). Show Letter Grade and Display True Combo turned off take those away too, and SP has its own place under the first number instead of sitting on top of the score.\n- Map editor on phones: it works with the phone held upright. Turn the phone while a map is open and the editor takes the whole screen: the track on top, the grid in the middle with undo, copy, paste and the volumes beside it, nine big keys under it that place a note at the cursor (as Q W E / A S D / Z X C do on a keyboard), then the panels' tabs and the timeline at the bottom. A panel opens over the grid, nearly twice the size, and closes with its tab. The rest of the game stays sideways. (iPhone\n- Computers: stutters in the first seconds of a song started soon after the menu opened (every attempt, for someone retrying a map). The anti-cheat's look at running programs started the moment the menu opened and was still going when the song began. It now waits until the menu has been up for five seconds without a song being started, runs at most every two minutes, and a pass still gets its own fresh check.\n- Map list > Filters: your map folders show at the bottom of the Filters page again (they were there but invisible), and a folder made while the menu is open appears straight away.\n- Something is hidden somewhere in the game. Nobody will tell you where.\n- Map editor: new SCALE TIME button (Patterns, next to SCALE). It stretches or squeezes the selected notes in time by the percent in the box, keeping the first one where it is: 200% doubles the gaps, 50% halves them. Undo works on it.\n- Multiplayer lobbies hold up to 100 players (were 16). In a big lobby the in-game leaderboard shows the top 10 and you, with your real place, and how many more are playing.\n- Settings > Replays & Misc > Experimental: the switches that had gone missing are back (New Settings UI, Side Tabs, Collapsible Groups, Show RP on Maps, Map Grid and the others). They were hidden along with the old Wave Menu switch, so with New Settings UI turned off there was no way to turn it back on.\n- Co-op lobbies hold up to 100 players (were 2). Everyone's cursor shows with their name, each in its own color. Take turns sends the notes round all the players. Left / right with three or more players gives each player a column, shared when there are more than three of you. Save video of a co-op play shows up to 8 of the others' cursors.\n- The hidden thing got bigger: coins for what you defeat there, a shop that sells twenty things to hold and thirteen things to be, every stage with its own kinds of trouble, a place that never ends, and other players who found it too are there with you (once the server update is out as well). Leaving early keeps your place. The way in is also a much better show now.\n- Whatever is hidden in the game is better with friends now.\n- The hidden thing: what chases you there now makes its noise, over and over. Its pause window has a Settings page: volume, how many of them you hear at once (down to none), and look speed.\n- The hidden thing asks, when it opens, whether you want it solo or with everyone. With everyone, each of its places is at the same point for everybody (also the one that never ends), and stays there when the last one leaves. Everyone's place in it was put back to the start; coins and what they bought are kept. (With everyone needs the server update too.)\n- The hidden thing: eighty more things to hold (a hundred now), each dearer and stronger than the last, up to twelve million coins. A second stall, Breckens Upgrades, kept by a cat: damage, coin multiplier, speed, aim speed, reload, fire rate, magazine, health and healing, bought a level at a time and kept for good. And a machine, Jarv a Punch, that makes what you own stronger, up to ten times each.\n- Whatever is hidden in the game is now kept with your account, so it is the same on every device you play on.\n- Whatever is hidden in the game can be seen from behind now: press C.\n- New: Steal a Map (Online page). A 3D game with everybody online: ranked maps ride a conveyor, each worth more the more SP it gives and the harder it is. Buy them (E) and they make cash every second in your base; walk into someone else's base and take theirs (E), then carry it home to keep it. Hit a thief to make them drop it (F or click), lock your base for a minute (L), sell a map for half (X twice), C for the camera. Your cash, maps and numbers are kept on your account.\n- Whatever is hidden in the game looks the same for everybody in it now: what the others fire flies across your screen too, and the weather comes for everyone at once.\n- Map editor, mapping together: shared maps are kept on the server now. Everyone edits the one copy there, live, and nobody's game makes a new copy of the map each time (only its song is kept, once). Share one of your maps from COLLABORATE (SHARE), then add people from PEOPLE: whoever you add has the map in their list for good, even after the game closes, until they leave it or you delete it. Your shared maps are at the top of the editor's start screen, with who is editing them right now. You can\n- Imported Rhythia skins (HUD panels: Rhythia): the background you pick shows in songs again. The skin's plain background color took the place of every background, so picking one did nothing; it now only shows with VOID picked (what the import picks for it).\n- Content Browser maps: the \"by\" line hovers to show which account uploaded the map (the line itself now names who mapped it).\n- Chromia maps (.chrm): .chrm files in your maps folder (or any map folder you added) now show in the map list; only .sspm files were looked for. Save video and sharing a map from the Content Browser work with them too.\n- Map editor: exporting a Chromia map (made as one, opened from a .chrm, or with lyrics) saves a .chrm even from the Export SSPM button or key, or with the Export setting on Nightly (SSPM). It used to save a .sspm. The export window has a \"Chromia map (.chrm)\" box to pick either.\n- The hidden thing now works in VR (you stand in it: the gun is in your hand, real steps and the stick walk you, the stick turns you, windows float in front of you and are clicked with the trigger) and plays better on phones (bigger buttons that keep clear of notches, a CAM button for third person, a little aim help while FIRE is held, a wider shop with bigger rows, a buzz when you're hit).\n- Map editor: shared maps open again (a script error stopped the editor's shared-maps part from loading).\n- Map editor, Chromia maps: SV (scroll speed, like osu!mania). From any point in the song the notes can come faster or slower (0x stops them, up to 10x), changing at once or easing over a time with any easing. Place them in Extra Objects > SV (speed, ease time, easing; the grid's middle key places one too) and see them as a green speed line over the track and on the grid. GRAPHICS > SCROLL SPEED (SV) opens the SV editor: the speed over the whole song as a graph you can click to go to a spot, a lis\n- Map editor, Chromia maps: GRAPHICS > TEXTBOX (how the lyrics look). With nothing selected it changes the whole textbox (every lyric, and new ones) as you go; with lyrics selected, only those. Set where the lyric line is, its rotation and tilt, depth, size, wrap width, alignment, font and weight (every HUD font), text and outline colors, outline width, fade in / fade out times, how long it stays before going away (shrinking or growing, eased), and how it pops in: from another size, rotation, plac\n- Windows: .chrm maps get their own icon in File Explorer, and double-clicking one opens it in Chromia (the map is added to your list). Turn it on with Settings > \"Use Chromia for .chrm files\" (top row, next to Open User Folder); Windows asks before adding it, only for your account.\n- Auto deafen (Settings > Auto deafen, top row): Chromia deafens you in your Discord call while you play, and undeafens you when the map ends, you fail or quit. Pick how far into the map it starts (%), only maps at least so long, at least so many stars, ranked only, only if you have not missed yet, also in multiplayer, and undeafen while paused. On Windows it goes through the Discord app on your PC (any call: DMs, group calls, any server; press Connect Discord once and allow it in Discord). Otherw\n- Save video works for maps the Chromia server doesn't have (your own, or ones it can't give out): your game sends its copy of the map for the video. Before, it said the map wasn't an .sspm file even when it was.\n- Map editor: PATTERNS > SPACE NOTES spreads the selected notes out between two times (from the first selected note to the last, or times you type or take from the song position): even gaps, exponential (gaps growing or shrinking, as strong as you like) or along any easing curve. Notes at the same time stay together, or are spread out too (a stack of notes at one time becomes a run over the length you set, in the order you pick: as they are, left to right, right to left, top to bottom or bottom to\n- Map editor: with Extra Objects open, PLAY FROM START and PLAY HERE sit at the bottom next to the game switch, so playtesting is one click there too.\n- The hidden thing, a second half: once every key is found, the door opens on a rocket. Take it out of the Milky Way to a second base, darker, with someone very angry in charge. Five new places to go there, each with its own boss and twenty stages of new enemies (stalkers, gunners, drones, titans, hives, lancers, crushers, howitzers, wraiths), and their own weather.\n- The hidden thing: a new currency, Savvys Shards, earned by finishing waves and stages in the second base, and a new stall that takes them: new guns, abilities you keep for good (double jump, moon jump, speed, lifesteal, luck, a magnet, more coins, a second wind, armor) and new avatars. And one more thing on the counter, for 1e999 coins. The old stalls and Jarv a Punch are there too.\n- Siamese Dungeon: in multiplayer the pause menu no longer freezes you: the world keeps going behind it and your movement keys (WASD, arrows, space) still work, so you can walk away from danger with the menu open. Solo still pauses everything. Keys you hold through a pause also keep working after it, without pressing them again.\n- Show Map Rank (Settings > UI, under Show SP): while you play a ranked map, the right panel shows under the score where this pass would place on the map's leaderboard if you passed right now (by the SP it would give, on the device picked for leaderboards), and who's next above you with their SP (or how far ahead of first place you are).\n- Map editor: FLAC songs work (also .m4a, AAC and Opus). Pick one for a new map, a loaded map or a pasted one, or edit a map from your list that has one: the Chromia server makes it an Ogg the first time (a few seconds, needs a connection once), and the editor keeps that as the map's song.\n- Map editor and Add Song: any sound file works as a map's song, and video files for their sound: FLAC, WAV, M4A/ALAC, AAC, Opus, WMA, AIFF, CAF, APE, WavPack, TTA, Musepack, AMR, AU, DSD (.dsf/.dff), AC3, DTS, Speex, MKA/WebM, MP4, MOV, MKV, AVI, WMV, FLV, MPEG and more. The pickers list them all (plus \"All files\"; a file is read by what's in it, not its name). The ones the game can't play itself are made an Ogg by the Chromia server the first time (a few seconds, needs a connection once). Maps i\n- Chromia maps: ghost notes. Notes that look exactly like real notes in the game (the same approach, fade and mods, and they take their turn in your colorset like any note, so the colors don't give them away) but are never judged: no hit, no miss, no damage, no score, and they don't count toward the map's note count. In the map editor they're notes like any other: turn on PATTERNS > PAGE 2 > GHOST NOTES and every note you place is a ghost note (anywhere on the grid, with quantum snapping), and MAK\n- Map editor: playtesting no longer wipes your edit history. Coming back from a playtest, Ctrl+Z and Ctrl+Y still undo and redo everything from before it (and what you had selected stays selected).\n- Map editor, Extra Objects > SV: the Speed box takes what you type (a decimal comma like 1,5 or a unit like 1.5x were thrown away, so it looked like it couldn't be typed in). Changing Speed, Ease over, Easing or Direction with SVs selected changes those SVs at once.\n- Map editor: with Extra Objects open (SV, lyrics, ghost notes...), the map's notes stay visible on the timeline, faint and under the objects, so you can line things up with them. They can't be picked or dragged there.\n- Phones: the hidden thing's way in can be tapped now. It was covered by the page's list (a finger never reached it), and it moved from the corner to the bottom middle.\n- Ranked maps: if your copy of a ranked map is the version that was ranked and the server's copy isn't, your game now publishes it in the server's place when it starts (only rankers' games did before). The server checks the notes itself, so only the ranked version is taken. This fixes \"You already have the server's copy\" on maps like 9Lana - DYNA MIND once someone with the ranked version opens the game.\n- VR: Flashlight and True Flashlight work in the headset now (before, the darkness was only drawn on the computer's screen). Everything past arm's reach is dark except a circle around your cursor; your hands stay seen.\n- New mod: Drunk. The picture sways, waves and goes double; your mouse moves the cursor as always. It builds up over the first seconds of a song and stops while paused. Scores with it aren't sent. Not in VR (a swaying world in a headset makes people sick).\n- VR (Quest): a map you just downloaded keeps its icon. Older maps are converted right after downloading, and on the Quest the conversion lost covers stored in an older picture format, so those maps had no icon (and no picture on the map's screen).\n- New mods: Rotate Right and Rotate Left. The whole playfield (grid, notes, cursor, HUD) slowly turns clockwise or anticlockwise, a full turn every 30 seconds of song. Your cursor still moves the way your hand does on the screen. Scores count, like 360.\n- New mods: Flip Right and Flip Left. The map is turned a quarter turn to the right or left, the way Mirror X flips it (only one at a time). Scores count.\n- Drunk, Rotate Right, Rotate Left, Flip Right and Flip Left have their own mod icons now.\n- Staff: a new RST button left of the map Search box opens one menu with MOTD, MOTD list, Rank Map and (for the Christmas map pickers) the Christmas calendar, instead of each being its own button in the bar. MOTD and Rank Map work on the map whose screen is open. Players keep their Christmas button by the search box.\n- The browser version is less laggy: on high-density screens (phones, laptops at 125-200%) it draws fewer pixels, it has no anti-aliasing, and Settings has Render Resolution there too. Add ?sharp=1 to the address to draw every pixel.\n- Settings > Auto deafen has a new window: an On/Off switch at the top, the filters under \"When\", and under \"How\" whether the Discord app and the Chromia bot are ready, with Connect Discord and Test. Esc or a click outside closes it.\n- Co-op: everyone plays with the host's hit window (55 or 58 ms, scaled with speed only if the host's is). Before, each player used their own, so someone with 58 ms or a speed-scaled window could hit notes the others couldn't.\n- Editor: the autoplay cursor skips ghost notes, and ghost notes make no hit sound in playback (in the game they're never hit).\n- Editor (Chromia maps): Extra Objects > Note SV gives single notes their own scroll speed. Select notes, set Speed (x), and only those notes come that much faster or slower (on top of the map's SV), still hit at their time. Ghost notes can have one too. The speed shows in the note's corner on the grid.\n- Editor: drag a box over the grid to select the notes in it: with the right mouse button, or the left one from empty space when the Select tool is on. Hold Ctrl to add to what's selected. A right click without dragging still clears the selection.\n- Editor: PATTERNS has a second page (PAGE 2 >, next to DRAW) for Chromia maps, so nothing runs off the bottom of the screen. The ghost note buttons are there.\n- Lyrics: \"Goes away in\" and \"Goes away to size\" work when a line stays until the next lyric too. The line now goes away that way (fading, shrinking or growing) when the next lyric replaces or clears it, instead of vanishing at once. Lines without going-away settings act as before.\n- Editor: the lyric Textbox window has a Textbox picker listing each line of lyrics by time and words, with < PREV and NEXT >. Picking one selects its lyrics, jumps the song there so the grid shows it, and the window then changes only that line.\n- Editor: changing the playback speed while the song plays keeps your place. It used to jump to the end of the map.\n- Editor: Space Notes keeps the notes in their order. A strong Exponential (or snapping to the beat) could put several notes on the same time, and they then came out in another order. Each now lands after the one before (on the next beat when snapping).\n- Watching a replay from the leaderboard with their settings no longer leaves you with their hit window and hitbox after you stop watching. Switching between their settings and yours (Tab) no longer keeps the replay's mods on afterward either.\n- Meta Quest: hand tracking. Put the controllers down and play with your hands: point to aim, pinch your index finger and thumb to click, and the left hand's menu gesture (palm up, pinch) pauses. Your hands are drawn while they're tracked. Pick a controller up again to go back to it.",
	"dec1-2026-a": "- iPhone / iPad: new Force 120 Hz setting (under 120 Hz). If your device keeps settling on 80 Hz, turn it on: every 120 Hz way of showing the picture is tried again and the first that looks right is kept, however busy the menu was. You are asked once whether the picture looks right. It never uses the plain 120 that an iPhone shows as a delayed 60.\n- iPhone / iPad: putting the game away or closing it while it was trying a refresh rate no longer counts against that rate. That could end a 120 Hz that worked and leave the device on 80; those old marks are cleared, so a device that used to hold 120 gets it back.\n- Website profile's Activity: each pass counts for the day it was where you are, midnight to midnight, whoever looks at it\n- Rhythia skin HUD with \"attach HP / timer to grid\" on: the health bar and its mod icons are under the grid again (they sat up and to the left, inside it), and the song's name, time and progress bar are back above it (they were off the top of the screen).",
	"nov30-2026-a": "- Leaderboards: spinlock (Spin with the grid following your cursor, the Spin-lock camera preset or any negative HUD Parallax with Spin) has its own choice, under Spin on the website and in the game's leaderboard menu, and its own badge. Spin no longer counts these passes. Passes from before this update stay under Spin\n- /share settings (and the Content Browser's settings profiles) now bring your colorset, note mesh and cursor along when they're your own: adding someone's shared settings puts in their colorset and mesh, and their cursor goes on when you pick their profile in Presets\n- VR (Meta Quest): the menu does much less work every frame. The settings boxes and mod buttons rest while their page isn't open (about 90 of them were checking themselves every frame), and the map list stops resizing its buttons once they're in place. For a steadier frame rate in the headset's menu\n- Settings > Transfer > \"Transfer maps only\": send your maps to another device on the same Wi-Fi with a code, without your settings. Only the maps the other device doesn't have yet are sent, the transfer runs in the background so neither game lags, and the maps show up in the map list as they arrive (no restart)\n- Replays: the bar you scrub with has a red mark at each miss, like the website's replay viewer, so you can jump straight to them\n- Backgrounds: Contours, Lilac Orbit, Aurora and Pulse Floor are replaced by four new ones, each with colours of its own: Deep Sea (light shafts, bubbles and rippling light on the sea floor), Molten Core (a plain of glowing lava cracks under a smoky red sky, embers rising), Nebula (glowing clouds of magenta, blue and teal gas, twinkling stars and a ringed planet) and Crystal Cave (floating crystals shimmering in aqua, violet and rose, with sparkles). If you had one of the old ones picked, you get\n- The game's log no longer makes the game wait for the graphics card each time a line is written (only every few seconds, and never from background work like star ratings): when the menu was already slow, each line written about it made it slower still\n- You can now drop a Sound Space / Roblox text map (.txt, \"audio id,x|y|ms,...\") on the game with its song and it becomes a map you can play. The song is found by its name: the same name as the .txt or the audio id (like 1234567.mp3), dropped with it or in the same folder; one map dropped with one song always go together, and if no song is found the game asks you to pick it. Works from Import Content and the Import Map button too.\n- Level XP: maps with fewer than 20 notes no longer give any XP.\n- Level XP: the empty parts of a map that you can skip no longer count towards XP, whether you skip them or wait them out.\n- Level XP is boosted by the song speed (x speed squared, like ranked XP: 1.5x speed gives 2.25x) and by mods that make a map harder: Harder Rock +25%, Hard Rock +12%, Hard Mode +15%, Sudden Death +12%, No Regen +6%, Ghost +18% (Half Ghost +8%), Nearsighted +12%, True Flashlight +22% (Flashlight +12%), Chaos +12%, Earthquake +6%, 360 +6%. The XP popup shows the boost.\n- Prestige now goes up to 100,000 (your level only stops having a top at prestige 100,000 now). Every 10,000 prestiges add a gem to a halo round your badge.\n- New cards and frames: Prestige 50,000 \"Eclipse\" (a black sun in a flickering gold corona) and Prestige 100,000 \"Chromia\" (the logo's colours, little notes circling and the Chromia note on top), each with its own moving card effect.\n- Map list: Filters > Show > embossed stays on after you play a map (it turned itself off when you came back to the list)\n- Playtesting from SSQE (its Playtest button opening Chromia) no longer crashes the game after you pass the map. Playtests aren't sent to the server any more either (they showed up on your profile as unranked passes of a map called __smm)\n- Map editor: no more tiny pops in the song. The editor's volume goes up to twice full volume, which made loud songs clip; the song and hit sounds now go through a limiter (as loud, without clipping). Coming back from a playtest at another speed with Retain Pitch on also no longer leaves the song pitch-shifted in the editor\n- Content Browser > Maps: a Daily maps button lists every Map of the Day so far in order (newest or oldest first), each with its number and day, ready to download\n- Save video: the video ends 2 seconds after the map's last note instead of running on through the rest of the song (and sometimes never stopping until you held give up)\n- Menu Customizer: with button roundness at 0, the Favorite button (and other buttons while held down or switched on) is square too instead of staying round.\n- Settings on a computer: pin a setting by resting the mouse on it and pressing P (press P again to unpin) instead of a Pin button popping up next to every setting. The key can be changed or turned off in Settings > Keybinds (pin_setting). VR and phones keep the Pin button.\n- VR: the game's log now notes what each click on the menu screen landed on, to track down buttons that can't be clicked in the headset.\n- Menu Customizer: \"Contour lines\" is now called \"Waves\" and is the menu background for everyone again (pick \"Off\" in Menu Customizer > Background for the 3D background). The other pattern called Waves is now \"Ripples\".\n- Menu Customizer: new \"Void\" background: the plain black the menu had at the start of the game.\n- Settings > Replays & Misc > Experimental: the \"Wave Menu\" switch is gone (the Menu Customizer's background picks it now). \"Wave Menu: use colorset colors\" is now \"Menu background: use colorset colors\".\n- Menu Customizer: a new \"Settings menu\" part with the Settings page's own colours: background, group boxes, their borders, group titles, text, switches / sliders / the page you're on, number and text boxes, and the pages list. Without them it follows your other colours as before.\n- Menu Customizer: scroll bar colour, and the colour of tips (the text that shows when you rest on something) and their text.\n- Mesh Builder: the sliders' fill and dot follow your Menu Customizer button colours.\n- Map list: after folding away the Difficulties column (and starting the game that way), the Filters page shows all its filters and sorts again instead of only some of them (and no longer shows the old \"stars\" / \"most played\" boxes under Order).\n- VR: the Hands window opens without the long freeze the first time: the hand pictures are made one after another once it shows, instead of all at once.\n- VR: the Spectate window (everyone online) is lighter to draw: its text no longer gets the menu background's black outline (each outlined line was drawn twice), and opening it no longer puts you in the chat box with the keyboard popping up over the window. Tap the chat box to type.\n- Rankers: the Rank Map button now shows on a map's screen straight away (sometimes it only appeared after opening Settings and going back)\n- Video links, Game view: a 9:16 video of a VR play is drawn closer, with the grid and panels filling the picture (it was tiny and could sit off to a side)\n- Map leaderboards: very old passes no longer show something like \"[50, es]\" as their time\n- Rhythia Nightly not opening because of some of your maps: Chromia now repairs those map files by itself when it starts (their notes, song and cover aren't touched). Start Chromia once, then Nightly\n- Rhythia Nightly's folder (SoundSpacePlus) is cleaned up by itself, once: everything that only Chromia uses is moved out of it (kept in Chromia's folder, chromia/old_folder), including Chromia's saved map list, which Nightly mistook for its own. Your maps, replays, bests and settings stay where Nightly has them, and Chromia doesn't put its own files there any more\n- Settings profiles made in Rhythia Nightly are back where Nightly finds them (directly in SoundSpacePlus): Chromia had moved them into a folder Nightly doesn't look in\n- Phones: the cursor keeps up with your finger better. It is placed further ahead of the finger by default (Prediction 30 ms instead of 18; if you had left it at 18 it moves to 30), that lead comes in twice as fast when you start moving (it felt like a delay at the start of every swipe), and it can reach twice as far on quick flicks (it was cut short exactly then). Settings > Prediction still sets it.\n- iPhone / iPad: the game no longer drops to 80 Hz when 120 Hz works. The check now keeps 120 when it gives clearly more than 80 would (a busy menu drawing 100 frames a second counted as \"120 doesn't hold\" before), and when a 120 that held is due to be checked again (once a week) it stays at 120 meanwhile instead of 80.\n- Casino (Discord's /casino): Crash now flies live. The rocket climbs on a chart that updates as you watch, the prize doubles every 4 seconds, and you press Cash out before it crashes (or pick a point where it cashes out by itself).\n- Casino: eight more games: Towers, Wheel, Plinko, Keno, Scratch card, Horse race, Rock paper scissors and High card.\n- Casino: duels. Challenge someone to dice, high card, a coin flip, slots or rock paper scissors for a stake each; the winner takes both. They accept on Discord or in the game.\n- Casino: levels (every game gives experience, levels pay chips), 36 achievements, and badges that show next to your name on your table, your profile and the leaderboard.\n- Casino: items and a shop: lucky charms, golden tickets, streak shields, XP potions and mystery crates (crates can also hold insurance and free spins), kept in your inventory.\n- Casino: more bonuses: a weekly bonus (2,500 chips and a mystery crate) and cashback (5% of what you lost, once a day), next to the daily bonus.\n- Casino: a profile with your stats (games, wins, biggest win, best streak, duels, most played games), and anyone else's; leaderboards for highest level and most duels won.\n- Casino in the game (/casino in the chat): all of the above too. Crash has an animated rocket you cash out of live, Plinko shows the ball dropping, and there are pages for Bonuses, Duels, Profile, Achievements and Items & shop. A duel challenge shows as a notice if the casino isn't open.\n- Staff who set the Map of the Day: a new \"MOTD list\" button on the Maps page with the Maps of the Day to come. Add the map you have selected, drag them into order, sort them or remove one. Each day the first on the list becomes the Map of the Day\n- December: the menu plays a festive song instead of the usual ones, all month. Your own menu song (menu.ogg) still replaces it, and the menu music volume and switch work as always.\n- Christmas in the menu, all of December and on for everyone: the background becomes a winter night with northern lights over snowy mountains and a frozen lake that mirrors them, a moon, shooting stars and twinkling stars. In front of it stand a log cabin with firelit windows and smoke from its chimney, a lamp post, a snowman, a big decorated tree with presents, and snowy pines; Santa's sleigh flies across the sky now and then. Snow falls near and far and moves away from your pointer; the tree's l\n- The Christmas menu is light on your computer: everything that holds still is painted once and kept, so it costs about as much as the normal menu background.\n- Christmas maps: a new difficulty for December, \"Christmas\", in red and green. 25 maps picked by breck, one for each day from 1 to 25 December; each stays locked until it opens, at 10 PM Central time the evening before its date (so the first one opens at 10 PM on 30 November), and a new one opens every evening. The game shows each opening time in your own time. The Christmas button beside the search box opens a calendar of the 25 doors with how many you have done; open days' maps sit at the top o\n- Pass all 25 Christmas maps before the year ends and you get the Christmas 2026 badge, the Christmas 2026 card (lights round it and falling snow) and a Christmas wreath frame for your profile picture, in the game and on the website.\n- The Christmas menu background is dimmer, so the menu in front of it is easier to read, and sharper: clearer mountain faces, northern lights in distinct rays, more stars.\n- December's festive menu song starts as soon as it has downloaded, instead of waiting for the song that was playing to end.\n- Santa's flyby in the Christmas menu is drawn in detail: a red sleigh on gold runners, Santa with his beard and hat, a sack of presents, reindeer in pairs with Rudolph in front, a trail of gold sparks.\n- Test builds: the Christmas menu, its song and the Christmas maps follow a switch on the test server (the calendar's test bar, for the pickers): pretend it is any day of December to try everything early, or switch pretending off and nothing Christmas shows until the real date. Mark days done and start over from the same bar.\n- The Christmas menu's cabin is drawn in much more detail (a porch with a garland, lamps along the eaves, a little tree and a hearth through the windows, a stone base), and the yard has a sled, a mailbox, bushes with lamps in them and the North Pole's post.\n- December's festive menu song now comes with the game instead of being downloaded, so it plays straight away.\n- Test builds: the Christmas menu and its song follow only the test server's switch, never the computer's date. With pretending off, nothing Christmas shows.",
	"nov26-2026-a": "- Settings > World & Cursor > Co-op Partner Cursor: how see-through your co-op partner's cursor is on your screen (0% hides it; only on your screen)\n- Meta Quest: the game is sharp again in VR. Foveated rendering on Auto had been turned up to High, which made the view very pixelated: Auto is back to Low at the normal render resolution (pick High yourself, or press \"Best frame rate\", if you want the extra frame rate)\n- Co-op: you fail together: when your shared health runs out, the round ends for both of you instead of one watching the other. Left / right now keeps each cursor on its half of the grid (the middle column is for both, and every note is fully shown), and in Take turns you only see your own notes (every other one): your partner's aren't shown\n- Co-op is harder: a hit gives back half as much health as playing alone (a miss still costs the full amount). Since a note only costs health when you both miss it, the shared health bar hardly ever ran out\n- Co-op plays are never your best score and don't go in your History: after a co-op round the map screen showed the co-op play as your best (\"New best!\")\n- Settings > Notes > Half Ghost Start: choose when Half Ghost starts fading a note out, in milliseconds before you hit it (240 ms as before; it's faded fully at a quarter of that). Spectators and replays see yours\n- Co-op videos: Save video of a co-op play (Game view) shows both of you: each player's notes in their own color (yours pink, your partner's blue) and your partner's cursor with their name, and the notes they hit count as hit in the replay\n- Map Editor: AUTO LYRICS (GRAPHICS > Lyrics, on Chromia maps) finds your song's timed lyrics online (from LRCLIB, a free lyrics library) by the map's song name and places every line at its time. Pick another match from the list if the first isn't right, use Offset if your song starts earlier or later than the original, and Ctrl+Z takes them away\n- Leaderboard replays: watching a pass with the player's settings no longer closes the replay and sends you back to the menu right after it starts\n- New setting, Performance Logger (Settings > Video & Audio, under No Delay): for lag and stutters. It times every frame and writes down each stutter with what was going on (the game's scripts, drawing and the graphics driver, or something outside the game), plus a summary every 5 seconds, in logs/performance.txt in the game's folder. After a stutter, Settings > Crash Reports > \"Send this session's log\" sends it to the developers",
	"nov25-2026-a": "- Watching a replay: the replay bar has a Save video button, to make a video of the replay you're watching (it opens your browser, like Save video after a play)\n- New mod, 360 Shuffle: like 360, but the spin keeps changing speed and direction. It isn't random: every map has its own pattern, the same every time you play it (and in its replays), so you can learn it. 360 speed sets how fast. It has its own best scores, apart from plain 360\n- Blocking without the website: Online > Friends > Blocked has a \"Block someone by player number\" box, a friend request has a Block button, and the ... menu on a player in Spectate has Block / Unblock (and Add friend). Right-clicking a name in chat still works too\n- Settings: right-click a category in the list on the left to hide it (\"Hidden\" at the bottom of the list shows them again; search still finds what's in them). And a new setting, Replays & Misc > Experimental > Collapsible Groups: click a group's title (Modifiers, Camera...) to fold it shut; it stays that way\n- New mod, Blox Saber: no pause cooldown, so you can pause again right after unpausing, and from the very start of a map; unpausing takes a quarter second instead of 0.75. Scores with it aren't submitted (no XP, SP, RP or leaderboard), and it has its own best scores\n- Picking a map with an animated (GIF) cover no longer holds the menu up for seconds: only the cover's first picture is read for the still one, not the whole animation.\n- When the game freezes (the window stops answering), the next crash report now says what it was stuck on: the step it was in the middle of, the background jobs running, and whether the sound system or the graphics driver had stopped answering. Before, a freeze left nothing to go on.\n- The game can no longer wait forever for a map's notes when another job that was reading them stopped half-way.\n- The Spectate eye button can be dragged anywhere on the screen (mouse, finger or VR pointer) and stays where you leave it. A plain click still opens Spectate; right-click the eye to put it back in its corner.\n- Direct messages: friends can message each other in the game. The chat (the eye button) now has three tabs: Global, DMs and Announcements. DMs lists your friends and conversations with unread counts; messages sent while someone is offline are waiting for them, and a new one shows by the eye button.\n- Add a friend without leaving the chat: type a player's name or #number in the DMs tab, and accept or decline friend requests right there. The Friends window (Online > Friends) finds players by name too and has a Message button.\n- Announcements tab: the team's latest announcements stay there to read, also the ones sent while you were away or in a map.\n- New setting: Auto Skip (Settings > Gameplay, with Restart on Death). The parts of a map that can be skipped (the wait before the first note, long breaks) are skipped by themselves a moment after the \"to skip\" timer shows. Off by default; not in a lobby, where the host's skip moves everyone.\n- Replays: the Note Hitboxes option now shows a white square the size of the hitbox coming in with each note, in front of it, until the note is hit or gone (it was a pile of green and red squares lying on the grid).\n- Meta Quest: Passthrough (Settings > VR > Graphics). Play in your real room: the headset's cameras are the background in the menu and in songs, and the menu screen, the grid, notes, cursor, HUD and your hands are drawn over it as solid as ever. The game's own backgrounds aren't drawn while it's on. It needs the app's newest version installed from its file (the Quest app has to ask the headset for passthrough, which an in-app update can't add): until then the option is greyed out.\n- Defeats on Discord: beating a hard ranked map is posted in the Discord's defeats channel (the very first to beat one is marked First victor), and so is a new best % when you fail on one, if it's at or above that map's list %. Only at 1x speed or faster, and with the same rules as a ranked pass\n- Lobbies: everyone plays with the host's lead-in time (it was always 3 seconds). Only for that game: your own lead-in setting isn't changed and is back once you're in the menu\n- Fixed the game closing by itself right as the menu opened at startup. It happened when the intro finished (or was skipped) before the game was done loading, most of all while the \"You are on an outdated version\" box was waiting for an answer. The start screen now waits for loading to finish\n- Fixed the game closing when someone watching you didn't have the map and it was very big (over 60 MB): it was read whole into memory to send to the server, which only takes maps up to 60 MB anyway. Now it isn't read, and the watcher is told the map is too big. Publishing a map over 60 MB says so instead of trying\n- The loading screen before a map (in a lobby too) no longer just sits on black when something holds it up: after a few seconds it says what it's waiting for, and Esc goes back to the menu. Waiting for a map's notes that another job was reading used to stop the whole game (a black, frozen screen); it now keeps going and takes over after 15 seconds\n- The 360 mod's speed is only shown when it isn't normal (\"360 Shuffle\" instead of \"360 Shuffle x1\", e.g. on your Discord status)\n- Less lag for players with many prestige (or other moving) frames and cards: each frame is about three times quicker to draw, and frames and cards scrolled out of sight in a list are no longer drawn. Moving cards are drawn 30 times a second instead of every frame (15 on Quest, in VR and on phones)\n- Replays: a slider next to Cursor Path sets how long the path is (0.1 to 5 seconds behind the cursor). The website's Game view now has the replay bar too: scrub, change the speed, turn on the drawings, and Hide it (the small logo brings it back). Not while it's recording a video\n- No Delay (Settings > Video & Audio, Experimental): no more stutters in busy parts of a map where the picture stood still for a tenth of a second or more while the game ran on. With no frame limit at all the game made over a thousand frames a second, the graphics card was full and Windows (and anything recording) couldn't get the frames to the screen in time. No Delay now holds the frames to four times your screen's refresh rate (240 to 1,000 a second, or your Max FPS if lower); every frame still\n- New map file: Chromia maps (.chrm), with things Sound Space maps can't have. First: lyrics, made the way Novastra does them. In the Map Editor open Edit Extra Objects, set GAME to Chromia (or Novastra) and pick Lyrics: type a lyric and press Enter (or CREATE) to place it at the current time, with Fade In / Fade Out if you like. Lyrics add on to the line shown; \"-\" in front starts a new line, \"-\" at the end joins the next lyric on as a syllable, and an empty lyric clears the line. In songs the ly\n- Settings (old look, and Sound Space Mode): right-click a tab to hide it (the same menu shows hidden ones again), and Collapsible Groups gives each group a title you click to fold it\n- Pressing Enter in the 360 speed box now leaves the box\n- Speed keys (Ctrl+S in the map list): Space or the retry key no longer types into the map search, even when you were typing in it before\n- Browser version: maps from hosts that don't allow browser downloads (most Rhythia maps) now download, through the Chromia server, instead of saying \"This map's host doesn't allow downloads from the browser\"\n- Being spectated no longer makes your game stutter when someone starts watching mid-song: your look is sent without reading your background, mesh and sound files again, and a map sent to a spectator who doesn't have it is read a little at a time\n- Speed keys (Ctrl+S): from a custom speed, A / D go to the nearest speed that way (instead of back to Normal), and D past ++++ goes to your custom speed\n- Save video (Game view): the song is no longer nearly silent after a pause in the play (it kept the volume it had the moment the music came back in)\n- After unpausing, the music fades back in to your Music Volume instead of full volume (and in replays it no longer keeps getting louder afterwards)\n- Watching someone's replay from the leaderboard plays their own hit and miss sounds (the ones they play with), and yours again after\n- Meta Quest: a new install starts with the fastest graphics in songs (the same as Settings > VR > \"Best frame rate\": foveated rendering High, the plain background in songs, glow off), so the headset holds its 72 Hz from the first song. Foveated rendering on Auto is now High on the Quest (dynamic: it only lowers the edges when a frame needs it). Frame Smoothing's rate drop never goes below 72 Hz in a headset. Your saved settings are kept\n- Trophies: a new stat with a little trophy, one for every ranked map where you have the #1 pass. They show on your profile panel, your Profile page, Spectate > View stats and next to everyone's name in a multiplayer lobby. The leaderboard (Profile > Leaderboard) has a Trophies tab next to Additive, and a Top Passes tab too (everyone's best pass on each ranked map, by SP: the map, accuracy, speed and misses)\n- Time played (Profile, Stats) no longer counts the empty parts of a map you skip (your own skips and a lobby host's), and neither does the level experience that goes with it\n- Casino in the game: type /casino in a chat to open the casino window, with the same ten games, chips, daily bonus, leaderboard and Give chips as the Discord server's /casino. Your chips are your linked Discord account's, so they're the same on Discord and in the game (link Discord on your Profile first). A game left open in one place can be finished in the other\n- D. Jarvis, the official Chromia bot, is in the game: always online (at the bottom of the Online list, with a BOT tag), with the Discord bot's picture and \"Official Chromia Bot\" on his profile. Say \"@D. Jarvis\" in the global chat, or add him as a friend (he says yes at once) and message him, and he answers the way the Discord Jarvis does. Admins can play as him: Profile > Play as D. Jarvis (and Back to my account)\n- Chat commands: /casino opens the casino; staff have /mute <name or #number> <how long> [reason] (30m, 3d, 2 centuries, 1 eon, forever...: it always says how long), /unmute <name or #number> and /adminpanel (opens the admin panel). A very long chat mute shows how long in words (\"2 centuries left\")\n- The 360 Shuffle mod has its own icon (crossed arrows) next to the 360 one while you play\n- Map Editor: CREATE NEW MAP opens the create screen of the classic (SSQE+) look in both looks: pick the game (Chromia, Sound Space, Rhythia or Novastra/Phoenyx/Other) and the song. The note about Rhythia Online under CHOOSE is gone. A Chromia map (also one opened from a .chrm or one with lyrics) has its own tools in the main panels: GRAPHICS > Lyrics (CHROMIA) to type a lyric and place it where the song is (Enter or CREATE, Fade In / Fade Out), and ON TIMELINE to move or change them on the track.\n- The Map Editor's windows (Editor Settings, exports and the other dialogs) and the Spectate window follow your Menu Customizer look: its button colour for buttons, tabs, switches and outlines, its accent and text colours, and dark panels in your buttons' hue. Without a look of your own they stay as they were\n- 5 new Chromia world backgrounds, in the same neon-lilac look as the others: Contours, Prism Rain, Lilac Orbit, Aurora and Pulse Floor (Settings > Background, under Chromia)\n- The Background (world) menu follows your Menu Customizer look: its button colour for the tiles and Close, its accent for the headings and its corner roundness. Without a look of your own it stays as it was\n- VR settings: the Hands choice opens a full window with a picture of every hand (like the Background menu) instead of a dropdown, and the Hand Creator opens in its own full window (Close or Esc to go back). Both follow your Menu Customizer look\n- Co-op lobbies: tick Co-op (2 players) when hosting, and two of you play the map together with one score and one health bar. Pick how the notes are shared: Any note (either cursor can hit any note), Take turns (every other note is yours) or Left / right (each takes a side of the grid). Your partner's cursor shows with their name, and in Take turns and Left / right their notes are see-through. Co-op plays don't count for the leaderboards (no XP, SP or RP), and their best scores are kept apart from\n- Watching someone's pass from the leaderboard shows it with their settings (camera, notes, cursor, HUD, background and sounds), like spectating. Switch between theirs and yours with the button at the top left or Tab: the replay starts again the other way",
	"nov22-2026-a": "- Map list: two new filters on the Filters page, \"completed\" (only maps you have passed, with any mods or speed) and \"uncompleted\" (only maps you haven't passed yet). The map you are on stays in the list, so passing a map with \"uncompleted\" on doesn't reset your filters\n- Map leaderboard (in the game): clicking a score now plays that pass's replay in the game instead of opening the website. Right-click a score to open the player's profile\n- Friends and blocking: right-click a name in any chat to add a friend or block them, and Online > Friends has your friends (who's online, Invite), friend requests and who you blocked. Blocked players' chat messages fold into \"1 blocked message  Show\" (click Show to see them), and their friend requests and lobby invites don't reach you. The website's profiles have the same buttons and lists\n- Save video for any run, not just the last one: every attempt in a map's History tab has a camera button, and History has a \"Newest first\" switch so your recent plays are at the top. (Holding restart after a fail used to make Save video show the second-long restart instead of the run you wanted.) Leaderboard passes with a replay have the camera button too\n- Offline Mode (Settings > Online): play on your own. You show as offline to everyone (not in Spectate, offline to friends and on your profile), nobody can watch, invite or collab with you, no chat shows (global, lobby, @mentions, friend request pop-ups) and you can't host, join or watch. Your scores aren't sent (no XP, SP or leaderboard places), but local RP and your History still count. Maps, updates and announcements still work. The Online page has a Go online button to turn it off\n- Scrolling in a chat (the Spectate window's chat, the Online panel) or any window over the menu (Friends, Invite players, Filters...) no longer scrolls your map list behind it\n- The Spectate window stays smooth with a lot of people online (it used to redo every player's card every second, on screen or not): much less lag on every device, VR and phones most of all\n- VR: turning the render resolution up costs less frame rate. Two new Auto choices in Settings > VR > Graphics follow it: above 120% anti-aliasing turns off (a picture drawn that big is smooth already) and foveated rendering goes up a step (two above 155%). Foveated rendering set to Low becomes Auto, which is the same thing at 100%; pick a level or Anti-aliasing On to have it your way\n- The first note of a map no longer hitches (VR and phones most of all): the HUD's big numbers were being made the moment they first appeared, about ten of them at once on the first hit and the rest over the next hits. They are made while the song counts in now, and kept between maps\n- The colorset picker (Settings > Colorsets) no longer lags with a lot of colorsets, in VR most of all: only the rows on screen are drawn, as one picture instead of a dozen pieces per colorset, and nothing is made for it when the menu loads. New: \"Only show favorites\" above the colorsets (star a colorset to make it one)\n- New prestige frames and cards for Prestige 5, 50, 500 and 5,000 (copper with rivets, rose gold with petals, emerald with laurels, amethyst with a crown of crystals), and one for Prestige 67: \"Six Seven\"\n- VR replays always keep your head and hand movement now, so watching one on a computer (or the website) shows the hands, the beam and what the headset saw. Until now that was only saved while the game was connected to the server: a VR play made offline, or while the connection was down, played back like a flat one. The hands also move more smoothly (they are saved more often)",
	"nov21-2026-a": "- Android phones and tablets: less delay between your finger and the game, in songs and in the menus. The engine was handing touches to the game one frame late (after drawing instead of before); now they are used in the frame they arrive in\n- VR (Meta Quest): the on-screen keyboard is much lighter to draw (one picture instead of fifty separate buttons), so the frame rate no longer sags while it is out. In VR the map search now updates once you stop typing instead of after every key\n- VR (Meta Quest): a Chromia splash shows in the headset the moment the game is opened, the Loading panel is up and moving before the loading starts, and it keeps moving while the menu loads (the picture used to freeze for most of the loading)\n- Phones: loading screens keep moving while a song or the menu loads instead of freezing until it is done\n- Fixed small stutters in the middle of songs, most noticeable in VR: hit and miss effects (and score popups) are now all made ready while the song counts in, instead of being set up mid-song whenever several notes were hit at once\n- No more stutters from the game trying to reconnect to the server during a song you play alone (it reconnects when the song is over), or from menu music being downloaded and checked in the background while you play\n- Names no longer stay old after someone changes their Discord name: the Spectate tab, lobbies, chat and your own name in the menu show the new one\n- Watching a replay no longer \"fails\" partway through a map that was really passed (very rarely, the replay's health ran out where the run's didn't); a run that really failed still fails where it did",
	"nov19-2026-a": "- Vaporwave (Roblox) background: fixed the lower half of the screen turning solid white (cutting the grid and HUD in half) whenever the camera rose a little, as it does in Spin and with parallax, and the sky turning flat grey when it dipped. The background has two huge paper-thin sheets lying exactly at eye level that were only ever meant to be seen edge-on\n- Fixed a way the game could close by itself when a song started right after you picked a map (within about half a second): picking a map started a background check of its song that read in a script at the same moment the song's loading did\n- A quick second click on a map in the list starts it the same way the Play button does (it had its own way in). The same click arriving twice no longer counts as a second click\n- VR (Meta Quest): the game no longer lowers your refresh rate by itself. With Frame Smoothing on it used to drop a headset from 120 Hz to 90 or 72 after a song with late frames and keep it there for many songs; a rate held that way is let go of. If you want it, it's a switch now: Settings > VR > Graphics > \"Lower the refresh rate by itself when songs keep dropping frames\"\n- VR (Meta Quest): Refresh rate has a 240 Hz entry. It asks the headset for 240 Hz even though the headset doesn't list it, and tells you whether the headset took it or which rate it is really at\n- VR (Meta Quest): a headset that keeps refusing the refresh rate asked for (another app holding it, for one) is no longer asked again every five seconds, which could cost a hitch each time; after three refusals it's left alone for a minute\n- VR (Meta Quest): Settings > VR > Graphics > \"Set up for the best frame rate\": one press for foveated rendering High, glow off, the simple background, and render resolution back to 100% if it was higher\n- Every pass now saves your display settings to the server (even with spectators off), so replays of your passes on the website play with your settings\n- Meta Quest and phones: the background check of a picked map's song (new in the last update) is off there for now. Two Quest reports ended seconds after a map was picked in the menu, which is when it ran\n- Meta Quest and phones: fixed a stutter every ten seconds during songs that came with the last update. The game notes every ten seconds that it is still running (for crash reports), and wrote that note to the device's storage in the middle of the song; it's written on the side now. The note about a slow frame doesn't go to the storage right after the slow frame either\n- Android phones: the file browser can see your files again (songs, maps, pictures in Downloads and other folders). On Android 11 and later it showed folders but no files. Tap the new \"Allow file access\" button in the file browser, turn on \"Allow access to manage all files\" for Chromia, and come back. You need to install this version's chromia-android.apk for it.\n- VR (Meta Quest): closing the game from the headset's own menu is no longer taken for a crash (no crash notice at the next start, no report sent). The game now notes when the headset's menu opens over it and when it gets the focus back.\n- NEW: Inventory & Misc, a new button on the sidebar (the backpack). It is laid out like Settings, with a tab each for Cards, Frames, Codes and the Avatar Creator\n- Cards and Frames moved there from the profile page (they were buttons that opened windows), and they now use the whole page\n- Secret codes have their own Codes tab (the box was in the Cards window). Unlocking something with a code shows an \"Unlocked!\" notification and lists what you got; a code for something you already have just says so\n- The Avatar Creator moved there from Settings > Replays & Misc > Experimental, and opens inside the page instead of on a screen of its own\n- Changing a map's difficulty (map screen > Change Difficulty) now sticks: it went back to the old one the next time you opened the game\n- Chat bans can have a length now (an hour, a day...): while banned, the chat box says how long is left, and you can talk again as soon as it's up. Staff picking Chat ban from the right-click menu choose 1 hour, 1 day or until lifted",
	"nov18-2026-a": "- New Absolute Mode (Settings, under Absolute Mode): the cursor is put exactly where your finger or mouse is on every sample, with nothing smoothed. On a touch screen it leads by the Prediction amount at once and is back on your finger the moment you stop. Snappier and less even than Absolute Mode alone\n- VR: the menu no longer crawls. When the headset didn't reach its refresh rate (120 Hz set, 60 to 72 frames a second made), the menu screen was only redrawn 15 to 18 times a second and stayed that way. It is now redrawn at least 36 times a second while you use it, whatever the headset manages\n- VR multiplayer: the scoreboard beside the left panel is turned towards you. It was angled away, so you saw it nearly edge-on and the scores were hard to read\n- PC: fixed a small stutter once a second during maps. Every second the game checked which HUD panels have a moving background by asking the graphics thread for a shader's code, and the whole game waited for the answer. It is asked once now\n- A slow frame during a map no longer makes the next frame slow too (the note about it for the log waited for the graphics thread and the disk)\n- VR and phones: the cursor trail no longer gives up when the frame rate drops. Each frame's new trail was only drawn a frame later; at a low frame rate with a short Trail Time it had already faded by then, so the trail came apart from the cursor or vanished\n- Cards and Frames: the window no longer grows down past the bottom of the screen after you pick one, and with many cards or frames the list scrolls instead of running off the screen\n- The lobby invite notice during a song is its normal small size (it came out as tall as the screen)\n- Videos: the Chromia mark is in the bottom left corner instead of the middle of the left edge\n- PC: new \"Limit FPS in Menus\" (Settings > Video & Audio > Graphics, on from the start). In the menus the game draws as often as your screen shows (144 times a second at most) and 30 times a second while its window isn't in front, instead of as often as the graphics card can: a few percent of a fast card instead of nearly all of it. Maps aren't touched: your Max FPS, or no limit\n- Max FPS typed while Streaming Mode holds the frame limit is taken now (it was ignored until Streaming Mode was turned off)\n- Settings > Crash Reports: \"Copy this session's log\", for a problem that is not a crash (a map where the cursor or the HUD does not work on your computer). The log now also says what a song is started with (screen, mouse, controllers, HUD) and whether the mouse moved the cursor in its first seconds\n- Settings Generator: the Pin button no longer shows on its findings, suggestions and play lists (text to read, not settings). \"Track my plays\" and its three buttons can still be pinned\n- Picture frames can move: a frame made from a GIF plays in the game (profile, Spectate, Online players, Frames menu) and on the website. It shows as a still picture for the moment it takes to load\n- Crash reports say how the game ended: how long it kept running after the last thing it did, how soon it was opened again, and on Windows what Windows itself recorded (where the crash was, or that the game was closed from outside, like a PC shut down with the game open)\n- Map list: \"Reset filters\" unticks the \"unranked\" box too\n- iPhone: a new way of reaching 120 Hz on 120 Hz iPhones, where the game used to end up at 80 or a delayed 60. It needs the latest chromia-ios.ipa installed once (an in-app update can't add it). The first time it works, the game asks whether the picture looks right and goes back by itself if you don't answer\n- Map downloads: a download that stops coming in now ends by itself after 25 seconds and says so. It used to leave \"Downloading map...\" up for good, which looked like a freeze\n- Map downloads no longer fail with \"Failed to connect\" when google.com can't be reached (the game asked it first, as a connection check). A failed download is also reported once, not twice\n- Watching someone or taking a lobby's mods: the map screen is built again once instead of 20 to 50 times in a row (a hitch each time)\n- Supporters have their own card (opal hearts drifting up, lights running round its edge) and frame (an opal ring with a gem heart that beats, its pulse running up both sides, little hearts floating round it), in profile > Cards and Frames\n- VR: Render resolution (Settings > VR > Graphics) now goes up to 200% (it stopped at 140%). Above 140% is sharper but much heavier. If a setting above 150% doesn't get the headset to the menu, the next start runs at 100% and puts the setting back to 150%\n- Flashlight: the lit circle is now the same size on your screen whatever FOV you use (it used to shrink and grow with the FOV). At a high FOV, where the grid is small on screen, it still never lights more of the grid than before\n- Flashlight: holding the give up key (R) no longer lifts the darkness, so it can't be tapped to peek at the notes. While paused the darkness still lifts so you can read the pause screen, but the notes are hidden\n- New modifier: True Flashlight. Flashlight whose circle closes in every 100 combo (1.2 times narrower each time, up to 500 combo); a miss opens it again\n- VR multiplayer: \"Pick map\" in a lobby opens on the menu screen in front of you. It opened on the computer's flat window, so in a headset nothing seemed to happen\n- VR multiplayer (Meta Quest): during a match the game no longer builds a second scoreboard that a headset never shows, and the one in the headset is redrawn half as often\n- Settings > Crash Reports: \"Send this session's log\" sends what the game did this session to the developers (and copies it), for problems that aren't crashes. Handy in a headset or on a phone, where pasting a log is awkward\n- Reverse: the song is turned around in a second or two instead of 8 and more (a 4 minute song took about 3 seconds here; it's instant the next time, and the last 6 songs are kept instead of 4)\n- Maps whose song is .m4a, FLAC, AAC or Opus: the song starts being made playable when you select the map, not when you press Play, so the first play no longer waits on the loading screen for it. When another player has already played that song, your game only downloads it instead of sending the song up first\n- Map Editor on phones and tablets: it's in the menu now, with a layout for fingers. A much bigger grid, a taller track and timeline, the panel buttons in a column on each side, and each panel opening as a large drawer over the grid (tap its button again to close it). A tap puts the note where your finger lands\n- Map Editor in VR: it's in the menu now. Point and click as with a mouse; the thumbstick scrolls the song, and text boxes bring up the VR keyboard\n- Map Editor without a keyboard (phones and VR): a row of buttons for the shortcuts (undo, redo, copy, cut, paste, delete, select all, deselect, save), for stepping through the song, zoom and the beat divisor, and CTRL / SHIFT buttons that stay on until you press them again. RANGE makes a drag along the track select the notes it passes (what the right mouse button does)\n- Replays: three new switches on the replay bar. Cursor Path draws the line the cursor took (a little behind and ahead of it), Note Hitboxes draws the square each note is hit in (green once it was hit, red when it was missed), Frame Markers puts a dot on every cursor position the replay recorded. They stay as you left them\n- Replays: the replay bar has the look of the new menus and takes the colours of your Menu Customizer look. It shows the time, and has a Hide button (F1 still hides everything for recording)\n- Cards: every badge card moves now, like the Supporter card. Admin has gold sparks and a gold sheen, Developer falling bits and a scan line, DJ sound bars, Ranker rising stars, Contributor turning plus signs, Tester bubbles that pop, Moderator spreading rings, and the five Prestige cards a metal shine that grows with each step, up to the rainbow at 10,000\n- VR Hand Creator: My hands. Save the hand you're building under a name, and load it again later from \"Start from\" (after the hands that come with the game) to change it and save it again\n- Content Browser: a VR Hands tab (in VR; the game's admins see it on every device). Share the hand you built, and download other players' hands: a downloaded hand goes into My hands and onto your hands, and the hand you had is kept in My hands\n- Menu Customizer: a Layout section. Put the map screen's three parts (song panel, map list, filters) in any order from left to right, and move the sidebar's buttons up and down into the order you like. \"The game's own layout\" puts it all back, and a skin carries your layout along with your colours\n- Rhythia skins (.rhs): dropping one on the game now asks \"Full\" or \"Settings only\". Full makes a song look as it does in Rhythia: its HUD (the combo ring with your combo in it, accuracy, points and misses where Rhythia has them, the song's name, time and bars, the faint combo in the grid) with Rhythia's fonts, sizes and brightness, the border, cursor and trail pictures, the plain background, the grid at Rhythia's size on screen, and see-through notes as faint as Rhythia shows them. Settings only\n- Rhythia skins (.rhs) now import on every device (it only worked on Windows), and the imported note mesh stays selected after a restart\n- Rhythia skins (.rhs): the import also brings death slowdown, the spin camera, cursor rotation, the replay overlay, the hit and miss effect (as Chromia's nearest), the trail's own colour and \"disable GUI\", says how many of Rhythia's settings have no match in Chromia, and opens the menu again afterwards so the imported values show in Settings\n- Rhythia skins (.rhs): every setting the two games share now comes over and stays. Before, parallax, grid parallax, approach rate, spawn distance, FOV, note size and see-through, the cursor's size and the note mesh could go back to your old values right after the import (the Settings boxes put them back), and on a fresh install the note mesh failed to import and the colorset was lost after a restart. Also imported now: the trail's spacing, and with Full the HUD's colours (text, panel, combo ring,\n- Fixed a way the game could close by itself a moment after the menu opened (coming back from a song, mostly): the menu's music was being chosen on a second thread while the menu was still being put together",
	"nov16-2026-a": "- The game no longer sends usage data to Google Analytics\n- The ban screen is gone: bans are handled by the server\n- Meta Quest: moving from the sideloaded version to the store version. In the sideloaded version, Settings > Transfer > \"Move to the store version\" > \"Send everything\" sends your whole game through the game's server (your account, settings, profiles, scores, level, colorsets, meshes, skins, hands, and your maps and replays unless you untick them) and shows a code. The store version asks about it the first time it opens, and has \"Bring everything over from the sideloaded version\" at the top of Settings > Transfer: type the code there, then close the game and open it again. Nothing is removed from the sideloaded version; the code works once, for a day\n- Settings: with New Settings UI off, a new Side Tabs switch (under it) puts the settings tabs in a list down the left side\n- VR: heavy menu pages (the Content Browser's map cards most of all) no longer drag the headset's frame rate down. The menu screen is redrawn less often when frames start coming late, and more often again once they are on time; before, a page heavy enough to pull the frame rate under 80 was redrawn every single frame, which kept it laggy. Your view, hands and pointer stay at the headset's full rate\n- VR: the Content Browser builds its map cards two a frame and loads two covers at a time, so opening a page of maps doesn't hitch\n- Note meshes can be .glb files too (Settings > Meshes > Import, Import Content, or drop the file on the game)\n- Videos: the Chromia mark is at the middle of the left edge instead of the bottom right corner\n- Staff: the in-game admin panel is gone (everything is in the website's admin panel)\n- iPhone: 120 Hz no longer leaves you at a delayed 60. With the game's engine an iPhone asked for 120 frames a second drops to 60 and feels late, so the game now tries 120, then 80, for a few seconds in the menu and keeps the highest one the phone really holds. What it's running at is shown next to the 120 Hz setting, and it's remembered\n- iPhone: installing the latest chromia-ios.ipa once lets the game also try two other ways of showing frames that may reach a real 120 (in-app updates can't add that part)\n- Phones: ticking 120 Hz with a Max FPS under 120 set now really takes the limit off (the Max FPS box used to put it straight back, which left 120 Hz at 60 with extra delay). Setting a Max FPS under 120 turns 120 Hz off\n- iPhone: a Max FPS at or above the screen's rate is taken off, because there it only showed every frame late\n- When the game crashes, its crash report is sent to the developers by itself at the next start, so bugs can be found without you copying anything (what the game was doing, your version and device; never your account id). Settings > Crash Reports turns it off. Not in the browser version\n- The Spectators list (and \"Spectating ...\") shows names written in Cyrillic, Japanese and other non-Latin letters. They used to be a blank line, so it only said \"Spectators (1)\"\n- \"Get the ranked version\" on a map whose ranked version the server doesn't have (it kept an older file after the map was ranked again with changed notes) now says so and tells the rankers, instead of \"doesn't match\". A ranker's game then publishes the ranked version by itself, and the button works for everyone",
	"nov15-2026-b": "- The game now connects to chromia.lol, the server's new address",
	"nov15-2026-a": "- Spectating: when the player you watch skips ahead, your view now jumps straight there and keeps up as usual (it fell up to 2 seconds behind and caught up slowly). In a lobby, the host's skip no longer hides the notes on a spectator's screen\n- Skipping ahead in solo play moves the music right away (it played on from before the skip for a moment, and for good with Disable Desync on)\n- Staff can now set your level and prestige; your game takes it the next time it is online and tells you (\"set by staff\")\n- Ranked maps: if your copy of a ranked map has different notes than the ranked version (so passes on it don't count), the map's screen now has a \"Get the ranked version\" button that downloads the right copy and swaps it in. Your old copy is kept in the map_backups folder\n- Maps no longer lose part of their notes after you restart the game (maps with a tempo marker, like Camellia - Flamewall, started minutes in with \"SP Not Valid\"). Nothing to re-download: your map files were never changed\n- Map Editor: Load map works again when it asks for the song after the map file (picking the song did nothing and it kept saying \"Now pick the song\"). The same goes for Paste map and every other place that asks for two files in a row\n- Settings no longer reset at a restart when one setting in your file has an unexpected value: the game used to stop reading the file at that setting, leave everything after it at default and then save it that way. (The reset that came from signing in during startup was fixed in nov13-2026-a.)\n- PC: the game no longer freezes for a moment about two seconds into a song (the anti-cheat scan ran right then). On maps that start early the first note popped in late and close, or didn't show at all. The scan now runs while you're in the menu\n- Your own profile picture shows again in a map's History list and the Sound Space menu when it is kept on the Chromia server (its address was incomplete)\n- Windows: starting a second copy of the game (e.g. the test build next to the stable one) no longer shows a crash report for the copy that is still running\n- Settings > Transfer > Settings backups: copies of your settings are kept in a settings_backups folder so they can't be lost. Back Up Settings (on) makes the copies; Only When Saving a New Profile (on) makes one each time you create a profile, and with it off a copy is made every time your settings change. Back up now, Restore a backup (adds it as a profile) and Open backups folder are there too\n- New cards and frames: Ranker, Contributor, Tester and Moderator each get their own card and frame (trophy, heart, flask and shield), and Prestige 1, 10, 100, 1,000 and 10,000 each unlock a card and a frame (bronze, silver, gold, diamond and the rainbow)\n- The Cards and Frames menus only show the ones you have unlocked (admins see all of them)\n- Notes are drawn the way they were before the stacked / dense notes change: every note of a stack is drawn again (see-through notes on one square build up as they used to), and far notes of long stacks are no longer thinned out\n- The Spectate window is much lighter, most of all in VR: players' picture frames are drawn once for everyone showing the same frame instead of once per player 30 times a second (with 30 framed players the window took 3 times as long to draw; now it is close to having no frames at all). The Online list and the Frames menu gain the same\n- Map list > Filters > Show: new \"unranked\" box shows only the maps that aren't ranked (ticking it unticks \"ranked\", and the other way round)\n- Settings: a number box no longer stretches right across the page after its hint has shown (it happened when the mouse rested on a setting with a long hint, like Approach Rate, and stayed until the menu was reloaded)\n- Map screen: the \"Get the ranked version\" button no longer runs into the Start button (there is room between them now)\n- Removed the experimental Modern UI (it was only shown to staff)\n- Meta Quest: opening the game no longer leaves you looking at nothing for a long time. VR now starts first, and a panel in front of you says \"Loading\" (with what is being loaded) or \"Updating\" (with how far the download is) until the menu opens. The game also no longer builds a flat menu it then threw away before the VR one, so it opens sooner\n- VR: the loading panel of Reload Content, a profile switch and a skin change is the same new one (bigger, with moving dots, and it stays in front of you)\n- Rhythia Nightly (and other older clients) get your bests and attempts back: the ones Chromia saved in the shared SoundSpacePlus folder were in a newer format they saw as broken. The first start of this version writes every map's bests there again in the older format, with the ones you made in Chromia since added (the better of the two for each speed and mods). The old files are kept in Chromia's folder\n- Settings > Notes: Half Ghost strength goes in 1% steps instead of 5%\n- Replays: the 360 mod shows when you watch one (the notes stayed still), and on the website's Game view at the speed it was played with; video links you make send the 360 speed too\n- Mac: the game ran at 10 to 20 frames a second on Retina screens (iMacs most of all), because it drew every one of the screen's pixels: four times as many as a normal screen the same size. It now draws a Retina screen at a normal screen's resolution by default, a quarter of the work\n- Settings > Video & Audio > Graphics: new \"Render Resolution\" (Auto, 100%, 75%, 50%) on computers. Fewer pixels drawn is faster and a little softer; useful on 4K screens with a slow graphics chip too. Your mouse feels the same at every choice. Never under 720 lines\n- VR: new Hand Creator (Settings > VR > Hands > \"Open the Hand Creator\"). Build your own hands out of parts: balls, boxes, capsules, cylinders, cones, rings and crystals, each with its own place, turn, size, colour and look (cartoon, shiny, glowing or flat), up to 48 parts. The whole hand can have an outline in any colour, be made bigger or smaller, and have a mirrored or same-shaped left hand. A turning 3D preview shows it with the part you are editing marked, and your real hands in the headset change as you edit. Seven hands to start from (rounded hand, blocky hand, mitten, robot claw, orb, crystals, one ball), Undo for big changes, and \"Copy its code\" / \"Paste a code\" to share a hand with someone. Pick \"My own (Hand Creator)\" in the Hands list to wear it\n- VR: people who spectate you see the hand you made in the Hand Creator\n- Settings > Select Profile opens a panel beside the button instead of a small menu that ran off the screen: every profile in a list that scrolls, \"Save over\" and \"Delete\" right next to each one (both ask first now), New / Import / Export under the list, and an X in the corner to close it (Esc and the button close it too)\n- The lists that dropdowns open match the menu now: a dark panel with the item under the pointer filled in the accent colour (Settings, Online, Profile and the other pages in the new look), instead of the old grey list. With button colours of your own (Settings > Menu Customizer) the lists on the other pages follow them too\n- Settings: new \"Pinned\" page, first in the list. Rest the pointer on any setting on any page and press the \"Pin\" button that shows next to it; it then also shows on the Pinned page as a working copy (checkboxes, number boxes, sliders, dropdowns, text boxes, colours and buttons), so the settings you change most are in one place. \"Go to\" opens a pinned setting on its own page, \"Unpin\" takes it off. Your pins stay when you switch profiles, and with something pinned Settings opens on the Pinned page\n- Translate Chat: a chat line now waits up to 3 seconds for its translation instead of 1.5 (a translation that took a little longer came too late and the line showed untranslated), and the server has two more translation services to fall back on when the first doesn't answer. If the server doesn't answer twice in a row, chat stops waiting for a minute instead of holding every line up\n- VR: the Cards and Frames buttons on your profile (and Invite players in a lobby) open on the menu screen in front of you. They used to open on the computer's flat window, where nobody in a headset could see or close them, one more with every press, which is what made the game lag\n- VR: the cursor trail starts on the cursor again. It was made from where the cursor was one frame earlier, so it trailed behind with a gap that grew the faster your hand moved and looked torn off the cursor\n- VR menu: the pointer's trail works with every Trail Time. With most values (0.15, 0.2, 0.4 and so on; only a few like 0.25 and 0.5 were spared) the trail was started over every single frame, so it showed nothing or flickered",
	"nov13-2026-b": "- load lag",
	"nov13-2026-a": "- VR replays watched from the player's eyes use the VR view settings (no camera unlock or parallax, as when spectating someone in VR) and show the player's own hands: yours in your own replays, theirs on Save video links\n- VR: breck's snow leopard paw now shows up in Settings > VR > Hands. The game only found out which player you are after you had opened Spectate or Online, so the hand was missing (and, if already picked, shown as the Furry paws). It now asks once right after connecting.\n- Save video's Game view can make 120 fps videos (owners only for now)\n- Map list: Filters > Show > embossed shows only maps by Embossed (sorted as usual)\n- VR and phones: the cursor trail is lighter. Its shader is no longer rebuilt at the start of every song (a stall when the first piece appeared), it is drawn in one pass instead of two, a very high Trail Detail no longer makes more pieces than you can tell apart, and less data goes to the graphics card each frame. It looks the same at normal settings.\n- Each song now leaves a \"song perf\" line in the game's log (frame rate, slow frames, the worst frame, VR refresh rate, trail settings). With Settings > Replays & Misc > Experimental > Always show crash logs on, the next start shows the log with a Copy report button, so a lag report comes with numbers.\n- Replays: Cursor Face Velocity works (the cursor turns the way it moves, as when you played)\n- Spectating and Save video links play the player's own hit and miss sounds (the song loading put yours back)\n- Replays (and Save video): at the very end the cursor stays where it was, instead of gliding in a straight line back to the middle\n- Visual maps: notes no longer pop in partway down the lane. The game drew at most 512 upcoming notes at once, so on dense maps the rest appeared closer than the others; it now draws as many as your computer keeps up with (all of them in Save video renders)\n- No \"What's New\" popup after an update (the notes are still in the Update Log)\n- Spectating remade: smooth playback that holds more in hand when the connection is uneven (it eases the speed a few percent instead of freezing and jumping), the music follows without stutters, and every frame's cursor position is sent, so the cursor moves exactly as theirs did\n- Update channel: test builds are for testers set on the website (a Tester role badge). Only they see the Update channel switch; everyone else gets the stable build, even after downloading a test build\n- Spectating: Cursor Face Velocity and Cursor Spin work on the cursor you watch\n- Upgrade tree: saved as upgrade_tree.json (was furry_tree.json, renamed by itself), laid out to be read: totals first, one line per upgrade\n- Maps with huge stacks of notes (a thousand on one square, or far too many at once) look right: the stack reaches all the way back instead of being cut short with the cut moving back and forth. When there are more notes on their way than a frame can place, the nearest are all drawn and the far ones are thinned evenly rather than dropped; notes on the very same spot and moment are drawn once. Hits, misses and score are untouched.\n- Big maps are lighter to draw: the list of notes sent to the graphics card each frame is as long as what is on screen, not as long as the whole map.\n- Multiplayer: the Spectators list sits under the lobby leaderboard instead of on top of it\n- Spectating: the music keeps its normal pitch (it sounded sharp while playback evened out)\n- The speed modifier icons while playing are round again (they were stretched into ovals)\n- VR: the Save video button shows on the results after a play (the link opens in the computer's browser)\n- VR: replays remember which hands you had (furry paws, custom vr_hand.obj, ...), so watching them shows your hands instead of the default ones (needs the updated server)\n- Seasonal themes: Christmas! From 1 to 26 December the menu waves turn red, green and gold, snow falls over the menu and a string of lights twinkles along the top (Settings > Replays & Misc > Seasonal Themes turns it off)\n- Phones (iPhone, Quest): switching between the test and stable builds no longer loops (the app threw the test build away at the next start and downloaded it again)\n- Settings no longer reset when you switch between test and stable builds (an older version only saved the settings it knew; the others now come back)\n- Frame Smoothing now also keeps the game at a frame rate your device holds. In VR, when a song keeps dropping frames at a high refresh rate (120 or 90 Hz), the next songs run one rate lower (120 > 90 > 80 > 72 Hz): a steady lower rate looks far smoother than a higher one that stutters. After a few songs without late frames the higher rate is tried again. It never goes above what you picked in the settings; changing the refresh rate setting by hand, or turning Frame Smoothing off, puts your rate b\n- Frame Smoothing: the even note steps now go by the real refresh rate of the headset or screen, so they hold while frame times are a little uneven (before, the game worked the rate out from the frame times and gave up when they weren't steady, which is when it was needed).\n- Settings > Replays & Misc > Experimental: under Frame Smoothing, a line says how the last song went on this device (frames a second, how many frames came late, and the rate it is held at, if any).\n- Your FOV setting works again for everyone: with Hit FOV decay at 0 the game always played at 70\n- VR: switching settings profiles (also skins and Reload Content) no longer leaves the headset black at times. The loading screen behind those asked Android for the storage permission again every time, which takes the game out of focus for a moment on a Quest; it now asks once when the game starts. That screen also always brings back the menu in the headset, never the flat one on the window.\n- VR: if the menu or a song fails to load, the message shows in the headset and the game goes back to the menu by itself (it was only on the flat window: black in the headset until a restart)\n- If the menu fades to black to go somewhere and nothing follows, it comes back after a few seconds instead of staying black\n- Faster on every device: the HUD panels (score, timer, combo, energy...) are each a separate picture the game used to draw again on every frame, changed or not. They are now drawn again only when something on them changes (in time for the same frame), so most frames skip most of them. It looks the same; the saving is biggest at high frame rates and on phones and headsets, where each extra picture costs the most.\n- The combo ring, the \"true combo\" number and the rainbow SS grade no longer force their panel to be redrawn on every frame for changes too small to see\n- Streaming Mode (Settings > Replays & Misc > Experimental, computers): for sharing your screen on Discord or recording with OBS. The game draws at three quarters of the frame rate your computer manages and leaves the rest of the graphics card free, so the stream and the game stop stuttering each other. It works the limit out by itself, never goes above your own Max FPS, and your Max FPS comes back when you turn it off. Only a frame limit: nothing about the game changes. (Does nothing with VSync o\n- VR: a refresh rate above 144 Hz can be picked if a headset offers one (the list is the headset's own; Quest headsets go up to 120 Hz)\n- Settings no longer reset to default at a restart. When the server's answer at sign-in (staff or not) came in before the game had read your settings, the game saved its defaults over your settings file; a start after switching between stable and test builds takes longer, so it happened there most. Nothing is saved any more until your settings have been read.\n- The settings file can no longer be left empty when the game is closed or restarted in the middle of saving (it is written beside the old one and swapped in when complete), and a copy of your settings from the last run is kept next to it (settings.json.bak, and one per profile): if the file is ever empty or damaged, that copy is used instead of starting over.\n- Levels: 10,000 prestiges instead of 10. If you were sitting at prestige 10, level 100, you can prestige again.\n- Every prestige has its own badge next to your level in the Profile tab. The last digit of your prestige sets its colour, the tens add dots inside, the hundreds change its shape (hexagon, diamond, pentagon, stars, shield, circle...) and the thousands add spikes round it. Prestige 10,000 is the Chromia note in all its colours.\n- At prestige 10,000, the last one, your level no longer stops at 100: it keeps going for good.\n- Levels cost more with each of the first ten prestiges, as before (20% each); from the tenth on the cost stays the same, so the later prestiges are never out of reach.\n- Passes with No Fail or Visual Map Mode on are no longer sent to the server (they showed up on your website profile as unranked passes). Turning on No Regen, Extra Energy or Sudden Death now turns Visual Map Mode off along with No Fail\n- Owners: the Profile page has a Make alt account button: a second account for testing (a separate player with no staff permissions, tied to your Discord). The same button then switches between it and your main account\n- Chromia Upgrade Tree: ten new kinds of rare upgrade after Golden, each in its own colour and far stronger than the one before: Titanium (25x), Diamond (100x), Ruby (500x), Emerald (2,500x), Amethyst (10,000x), Obsidian (100,000x), Rainbow (a million times), Galactic (a hundred million), Mythic (ten billion) and Chromia (a million billion). Like Golden upgrades, none of them shows up until you find a feature for it; the more of its features you find, the more often it appears.\n- Chromia Upgrade Tree: 55,000 new features to find (165,000 in all), for the ten new \"... upgrade chance\" effects. Everything you had found is kept.\n- Browser version: the game keeps running while its tab is in the background (about ten frames a second), so the upgrade tree keeps earning and nothing freezes until you come back. Browsers stop a hidden tab's drawing; the game now keeps its own clock for that time.\n- Phones: no more being held at 60 on a 120 Hz screen. 120 Hz is now on from the start (Settings, with the other phone options; it stays off if you turn it off, and a Max FPS you set below 120 is left alone), and Frame Smoothing no longer drops a phone to 60 after a song (it mistook an iPhone's normal 80 to 120 Hz frames for late ones). That part of Frame Smoothing is for headsets only now.\n- iPhone: when 120 Hz is on but only 60 frames a second get through, the game now notices a few seconds after the menu is up, tells you why as far as it can (Low Power Mode, the Limit Frame Rate setting, an app installed before 120 Hz was supported, or the phone not keeping up) and goes back to plain 60 Hz for that run, so it no longer feels delayed. Switching 120 Hz off and on, or starting the game again, tries once more. (The exact reason needs the latest chromia-ios.ipa installed once.)\n- iPhone / Quest, Update channel: switching to the stable build when the app you installed is a newer test build did nothing (the stable build was downloaded, thrown away at the next start because it's older than the app, and downloaded again). The game now tells you so when you switch, and how to get there (install the stable chromia-ios.ipa, or wait for the next release); it no longer downloads a build it can't use. When the build you switch to is the one your installed app already is, nothing i\n- iPhone / Quest: apps installed from this version on can switch to an older build on purpose (stable over a newer test app) and keep it.",
	"nov11-2026-a": "- VR replays watched from the player's eyes use the VR view settings (no camera unlock or parallax, as when spectating someone in VR) and show the player's own hands: yours in your own replays, theirs on Save video links\n- VR: breck's snow leopard paw now shows up in Settings > VR > Hands. The game only found out which player you are after you had opened Spectate or Online, so the hand was missing (and, if already picked, shown as the Furry paws). It now asks once right after connecting.\n- Save video's Game view can make 120 fps videos (owners only for now)\n- Map list: Filters > Show > embossed shows only maps by Embossed (sorted as usual)\n- VR and phones: the cursor trail is lighter. Its shader is no longer rebuilt at the start of every song (a stall when the first piece appeared), it is drawn in one pass instead of two, a very high Trail Detail no longer makes more pieces than you can tell apart, and less data goes to the graphics card each frame. It looks the same at normal settings.\n- Each song now leaves a \"song perf\" line in the game's log (frame rate, slow frames, the worst frame, VR refresh rate, trail settings). With Settings > Replays & Misc > Experimental > Always show crash logs on, the next start shows the log with a Copy report button, so a lag report comes with numbers.\n- Replays: Cursor Face Velocity works (the cursor turns the way it moves, as when you played)\n- Spectating and Save video links play the player's own hit and miss sounds (the song loading put yours back)\n- Replays (and Save video): at the very end the cursor stays where it was, instead of gliding in a straight line back to the middle\n- Visual maps: notes no longer pop in partway down the lane. The game drew at most 512 upcoming notes at once, so on dense maps the rest appeared closer than the others; it now draws as many as your computer keeps up with (all of them in Save video renders)\n- No \"What's New\" popup after an update (the notes are still in the Update Log)\n- Spectating remade: smooth playback that holds more in hand when the connection is uneven (it eases the speed a few percent instead of freezing and jumping), the music follows without stutters, and every frame's cursor position is sent, so the cursor moves exactly as theirs did\n- Update channel: test builds are for testers set on the website (a Tester role badge). Only they see the Update channel switch; everyone else gets the stable build, even after downloading a test build\n- Spectating: Cursor Face Velocity and Cursor Spin work on the cursor you watch\n- Upgrade tree: saved as upgrade_tree.json (was furry_tree.json, renamed by itself), laid out to be read: totals first, one line per upgrade\n- Maps with huge stacks of notes (a thousand on one square, or far too many at once) look right: the stack reaches all the way back instead of being cut short with the cut moving back and forth. When there are more notes on their way than a frame can place, the nearest are all drawn and the far ones are thinned evenly rather than dropped; notes on the very same spot and moment are drawn once. Hits, misses and score are untouched.\n- Big maps are lighter to draw: the list of notes sent to the graphics card each frame is as long as what is on screen, not as long as the whole map.\n- Multiplayer: the Spectators list sits under the lobby leaderboard instead of on top of it\n- Spectating: the music keeps its normal pitch (it sounded sharp while playback evened out)\n- The speed modifier icons while playing are round again (they were stretched into ovals)\n- Phones: the cursor is smoother and no longer snappy. It was being pushed further ahead of your finger than the Prediction setting asked for, and the whole push appeared the moment you moved and vanished the moment you slowed. Now the lead grows in gently and shrinks quickly as you slow down, and the cursor follows your finger at evenly spaced moments. If you still want it calmer, lower Prediction (Settings, under No Touch Delay); 0 turns the lead off.\n- Frame Smoothing (Settings > Replays & Misc > Experimental; on from the start on iPhone, iPad, Android and standalone VR headsets): notes move in even steps matched to your screen's refresh rate instead of following the small differences in when each frame is worked out, which showed as a fine judder on fast notes. Visual only: hits, misses, the cursor and the music are exactly as before. It turns itself off whenever the frame rate is not steady.\n- Phones and VR: the cursor trail is always the smooth continuous one, thickest at the cursor and thinning out behind it. With Smart Trail off it used to be a handful of separate blobs that started invisible at the cursor, grew as they fell behind and then popped, which looked like the trail breaking and made the cursor seem to lag.\n- Smart Trail: the trail is the cursor's own color. It came out paler than the cursor (a pink cursor had a whitish trail).",
	"nov10-2026-a": "- Quick restart: the map comes back in right away instead of fading in from black (the wait before the first note is Settings > Gameplay > Lead-In Time)\n- Speed keys in the map list: press Ctrl+S, then A / D (or the arrow keys) to go through the speeds, Esc when done\n- Your bests and score history are now kept in Chromia's own folder, so opening Rhythia Nightly no longer deletes them (they're copied over the first time you start this version)\n- Spectating maps with lots of notes no longer drops frames when you start watching or their game catches up\n- Staff can right-click a name in chat to delete that message for everyone or ban the player from chat\n- Menus open faster on every device: the menu opens about twice as fast after a song, the Map Editor and Update Log open almost instantly, and the Settings page no longer waits for its preview window\n- VR: Settings > VR > Hands > Hand direction: tilt, turn or roll your hand model so it lines up with your beam (the left hand is mirrored)\n- Settings > Transfer: Include maps sends all your maps too (with the code over Wi-Fi or in the file); maps the other device already has are skipped\n- VR: putting on a skin no longer leaves a black screen until you restart the game\n- Map browser (Content Browser > Maps) is much smoother, especially in VR: covers are loaded in the background at card size and the cards appear a few at a time\n- Replays (in the game and the website's Game view) now play with the lead-in the player used, so the cursor no longer drifts off the notes when your Lead-In Time is different\n- VR (Quest): Settings > VR > Graphics > Unlock refresh rate: always runs at the highest refresh rate your headset offers (like 120 Hz) and keeps it after the headset sleeps\n- VR: menus stay smooth: the animated menu background is drawn at lower cost in the headset, and two things that made the menu stutter every few seconds are gone (also on PC and phones)\n- The popup when you start a ranked map now shows the SP a full pass gives instead of XP\n- VR: switching settings profiles (or putting on a skin) no longer leaves the headset black until you restart: a profile's window settings (fullscreen, maximise, max FPS mode) aren't applied while VR runs\n- Website: passes on unranked maps now show in your profile's Recent list with their replay, marked Unranked (no SP or XP)\n- Map list: a BOTTOM button under DOWN jumps to the last map, like TOP does for the first\n- VR: a snow leopard paw hand, only for breck (player #3)\n- Settings > Fonts: 40 more fonts for the song HUD, grouped by look (clean, tall and narrow, sci-fi, pixel and monospace, fun), e.g. Poppins, Montserrat, Bebas Neue, Orbitron, Silkscreen, VT323, Bungee and Comic Neue\n- Background Editor > HUD panels: 21 more panel styles, e.g. Neon glow, Pill, Double border, Gradient, Sunset, Ocean, Aurora, Rainbow border, Hologram, Corner brackets, Stripes, Dots, CRT scanlines and Carbon fibre (some of them move)\n- Content Browser: maps from Chromia players show their cover picture.\n- Content Browser: new \"GitHub\" choice next to rhythia.com and Chromia players. Paste a link to any GitHub repository (or a folder, release or map file in one) and every .sspm and .rhm map there is listed to download, one by one or all at once.\n- The Profile, Leaderboard and Stats tabs on the Profile page have a new look that matches the Online page: bigger tabs, stat cards, tidy numbered rows, and your own row lit up on the leaderboard.\n- Spectate: each player's card shows their speed, how far into the map they are and the time they have left, with a progress bar\n- Profile page: both panels (Your Profile, and Profile / Leaderboard / Stats) are much less see-through, as solid as the Online page, so they're easy to read over any background.\n- Staff: the in-game admin tools now come from the permissions the owner gave your linked Discord account (no admin key any more)\n- Maps no longer show RP unless you turn it on: Settings > Replays & Misc > Experimental > Show RP on Maps (off by default). You still earn RP from passes, and your RP total and top 10 RP plays are still in the Profile tab.\n- Profile > Leaderboard shows what the website's leaderboard does: each player's country flag, profile picture, tag (Developer, Owner...) and Ranked Team, their level and ranked plays, and how far ahead they are of the next player. Rows are roomier, and clicking one opens that player's profile on the website.\n- Maps show their RP by themselves while the Chromia servers can't be reached (after about 12 seconds without a connection), even with Show RP on Maps off, and hide it again once the servers are back.\n- Profile, Leaderboard, Stats and Online pages polished: nothing is cut off in the middle of a letter any more (long names end in \"…\", and leaderboard rows move \"Ranked Team\" down a line when there's no room), panel corners are smooth, lists don't run under their scrollbar, and the leaderboard, top RP plays and stats tiles have more room.\n- Online: hosting a lobby at the default window size no longer squeezes the map's name into one letter per line (the Pick map / Use selected buttons sit under the name now), and the lobby chat's emoji button is small so its hint text fits.\n- Switching to another window during a map now gives the mouse back to Windows, and coming back takes it again: fixes the cursor going missing with remote desktop or other games in the background\n- Results: the camera button next to the gear (Save video) makes a video of your play (a whole map or the part you played) with your settings: notes, cursor, camera, HUD and background. Its page on the website lets you pick the website's viewer or the game itself (the Game view) to make it, and both make it one frame at a time, so it's a smooth 60 fps however busy the computer is\n- Spectating with their settings now shows their own HUD panel picture too\n- VR (Quest): a fix for the game closing right after you die with restart on death turned on. The song is now stopped for a moment before it reloads (about a fifth of a second), instead of being swapped out in the same instant.\n- The ban screen is no longer a flat picture: it's drawn live in the same look (a slow red glow behind the card, a pulsing warning sign), shows the reason the admin wrote (and its change, within seconds), and plays a clip on a loop under the message (click the clip to mute it).\n- Maps with huge numbers of notes (tens of thousands up to a million) load much faster (a 1,000,000-note map: about 7 seconds instead of 36) and no longer freeze or crash the game while they play. The cursor and how notes are judged are untouched: the same hits, misses and score as before.\n- Maps whose song is an .m4a (also FLAC, AAC and Opus) play their music: they said the audio was broken. The first time, the song is converted by the Chromia server on the loading screen (a few seconds, needs a connection once); after that it plays from your game's cache, offline too. Add Song takes these files as well.\n- Settings has a new look (on by default): the same dark style as the Online and Profile pages on the whole screen, the categories in a list on the left, each group of settings in its own card, and a search box at the top right (or Ctrl+F) that finds a setting in any category: click a result to jump to it. Turn it off in Settings > Replays & Misc > Experimental > New Settings UI for the old settings page.\n- Phones (iPhone, iPad, Android): the cursor follows your finger more smoothly and with less delay. No Touch Delay is now on from the start (turn it off in Settings if you prefer), and its prediction was rebuilt: the cursor no longer hops back for a frame in the middle of a swipe (worst at 120 Hz), keeps gliding at high speed instead of moving in steps, works when two touches arrive in one frame (it switched itself off on many Android phones), eases onto your finger when you stop instead of jumpin\n- Cursor trail (the normal one, Smart Trail off): its pieces are spread evenly along the path at any frame rate. At 60 FPS (phones) they bunched up in clumps with gaps between.\n- Phones: the file browser has a Sort button (top right): Name, Largest first, Smallest first, Newest first or Oldest first. Folders stay on top, the date shows next to the size when sorting by date, and your choice is kept for next time.\n- Settings > Colorsets: the colorset you have selected is marked with an outline and a tick, in your menu's accent color.\n- The new Settings, the Online page, the Profile page with its Profile / Leaderboard / Stats panel, and their windows (Cards, Frames, invites, the lobby map picker) take the colors of your Menu Customizer look: your button color for filled buttons, tabs and outlines, your accent for headings and values, your text color, and the dark panels in your button color's hue. Settings changes as you pick colors; Online and Profile load the menu again once when you next open them. Nothing changes if you hav\n- New Settings: it no longer shows the old look for a moment when you open it or switch category.\n- New Settings > Fonts: every font is shown in its own typeface again (they all looked the same).\n- Spectating with someone's settings (and their Save video links) now shows their own custom colorset (it fell back to the default) and plays their own hit and miss sounds\n- Replays of VR plays are watched from the player's eyes: their head is the camera and their hands and beam show (in the game, and in Save video's Game view)\n- Drag a replay (.sspre) into the game, watch it, then press the camera button on the results to make it into a video on the website\n- Settings > Colorsets: the tiles no longer have a shiny chrome frame (the new Settings look was adding it by mistake), and the shine on the selected one is calmer.\n- The new Settings, Profile, Leaderboard, Stats and Online panels are slightly see-through again, so a little of the menu background shows.\n- Spectating: switching to watch someone else while you're already watching a song no longer plays them at your own speed (e.g. their 1.45x shown at 1x, the cursor off the notes), most often seen in VR\n- Replays line the cursor up with the notes more reliably: the lead-in is worked out from the hits themselves (exact, not to the nearest 100 ms), and used over the saved one when that is clearly off\n- Cursor trail: much lighter, mostly for phones. The trail's pieces now fade, shrink and take their gradient color on the graphics card instead of being updated one by one every frame, for both the normal trail and Smart Trail. Having the trail on no longer drags the frame rate down or makes the cursor feel off (long or detailed trails gain the most). It looks the same.\n- Phones: Settings has an Old Cursor Movement option (under No Touch Delay and 120 Hz). Turn it on if you preferred how the cursor moved before the smoother prediction; it takes effect in the next song.\n- Save video's Game view (and the website's Game view) now loads the player's own note mesh, hit sounds and HUD panel picture: their downloads never finished in the browser version, so it fell back to the default rounded notes\n- Spectating someone and their Save video links show their touch indicator style (the rings under their fingers in replays)\n- Save video: no more stuttering sound at the very end of videos of a fail or give-up, and hit sounds are no longer doubled (they were louder than in the game)\n- Test builds: Settings > Online > Send Passes to the Main Server makes your passes count on the real leaderboards (off by default: they go to the test server)\n- Your bests on each map (including the maps you've only failed) can no longer be wiped: they're saved safely (a crash while saving used to leave the file empty, and the next attempt was saved over everything), the previous save is kept as a backup, and a file that can't be read is put aside instead of written over\n- Computers: Chromia has its own data folder now (%APPDATA%\\Chromia on Windows) instead of sharing Rhythia Nightly's \"SoundSpacePlus\" folder, where the two games overwrote each other's settings and bests. The first start copies your settings, bests, attempt history, skins, colorsets and the rest across (the old folder stays as it was), and your maps, packs and replays stay where they are, linked in, so nothing is downloaded or moved\n- Fixed maps not starting (since test 528): a settings script failed to load\n- The first start with the new data folder shows what it's doing (\"Copying your settings, bests and history...\" with a file count) instead of a blank wait, is quicker (the helper is linked, not copied, and old duplicate copies are skipped), and the menu says afterwards what moved\n- Fixed a crash when going back to the menu after a song (after failing, giving up or finishing) with hit or miss effects on. Finished effects that were kept for reuse were freed while the song was still being taken apart.\n- Settings: Move maps & replays (next to Open user folder, on Windows) moves your maps, packs and replays to another folder or drive, for when the drive Chromia is on is running out of room. They are copied and checked first (with progress and a Cancel button), then the old copies are deleted to free the space; the game keeps finding them where it always did\n- Maps with hundreds of thousands of notes open faster. Adding one (converting it to the game's format) is several times quicker, and a map added from now on is stored with its notes in order, so it also loads quicker every time after: a 700,000-note map reached play in about 3.7 seconds here instead of 6.5 (about 6 instead of 11 when its notes sit at decimal positions). Maps you already have load a little faster too. Same notes, same order, same scores.\n- Fixed updates bouncing between the stable and test builds: the update channel, the update snooze and the \"just updated from\" note are now shared by the old and new data folders (the stable build still uses the old one), so one build no longer updates to the other and straight back\n- Spectating and Save video show long custom colorsets too (more than 64 colors, like big gradients): they were left out, so the default colors showed\n- Settings > Update channel asks before switching for tester accounts too (one click switched builds and downloaded the other one at once)\n- The crash report (and other question boxes) always show on top in the menu: on some screens they opened hidden behind the menu and then popped up in the middle of the next map\n- Map list: the BOTTOM button is no longer cut off at the bottom of the screen\n- The purple \"Controller checking disabled\" bar is gone (it stayed at the bottom of every menu while Disable Controller Detection was on)",
	"nov8-2026-a": "- Fixed the long black screen when going back to the menu (it could also crash the game)",
	"nov7-2026-b": "- Leaderboards: Quest is now just VR (the VR choice has every VR and Quest play), and Spectate shows Quest players as VR\n- Spectate: the profile picture sits a little higher with a gap under it, so frames no longer overlap the player's name\n- Menu Customizer: every button, dropdown, preset button and heading in the menu now follows your colors (new color for the pink headings and highlights)\n- Your level and prestige now sync between devices signed in to the same account: the device with the higher level/prestige sets the others to the same\n- Fixed a crash on phones when going back to the menu after failing a map",
	"nov7-2026-a": "- Fixed the cursor trail crashing the game in VR and sometimes not showing: Smart Trail is now drawn as one object instead of a new one for every piece (smoother on PC too)\n- Settings > Video & Audio: No Delay (Experimental, PC) removes mouse movement delay in maps: every mouse movement is used as soon as it comes in, and VSync, the FPS cap and the Windows compositor's extra frame are off while you play (yours come back after the map)\n- Settings > Replays & Misc > Experimental: Legacy Mouse Movement moves the cursor with the mouse the way Chromia's very first update did (its original mouse code)\n- New modifier: Reverse. The map plays backwards, and so does the song (the first time you play a song with it, it takes a few seconds to turn the song around). Plays with Reverse are never ranked\n- The settings preview plays the map you have selected (its notes at your speed mod), and in time with the music when you play the map's music in the menu\n- Star ratings follow your speed: a 10 star map at 0.74x shows 7.40 stars\n- VR: type with both hands on the keyboard at once (each hand's trigger types the key it points at, straight away)\n- Leaderboards by device: every leaderboard in the game (the global one and each map's) has a dropdown for All devices, PC, VR, Quest, Spin or Phone, and so does each map's page on the website\n- Each map's leaderboard shows the SP of every pass again (it showed 0)\n- Background Editor: right-click a layer > Move to Space puts the picture in the song's world, behind the grid (it moves with the camera), with a Distance slider for how far away it stands\n- The cursor trail is smooth on phones (iOS especially): it fades evenly instead of in steps, curves with your swipe instead of in straight pieces, and doesn't get cut short on fast swipes\n- Spectate: \"N watching\" sits in the very bottom-left corner of a player's card and the ••• button is smaller, so they no longer overlap\n- VR: four new hands in Settings > VR > Hands: Cartoon glove, Robot, Skeleton and Crystal (spectators see them too)\n- Multiplayer: the leaderboard during a match looks like the Online menu (a card per player with their place, picture, accuracy, misses, host / done / failed badges and score), and in VR it shows on a panel beside the left grid panel\n- Spectating opens faster: the song starts loading as soon as you click, it no longer waits up to 4 seconds for the player's files (a custom border always made it wait the full time, and never showed), their background pictures and videos come in while you watch, and the setting warnings don't stop it\n- Multiplayer: invite people into your lobby. In a lobby, press Invite players (or open the Spectate window) and pick Invite to your lobby from someone's ••• menu; they're asked if they want to join (during a song, right after it). Settings > Online > Allow Lobby Invites turns invites to you off\n- VR: the first seconds of a map no longer lag. The hit and miss effects are ready before the first note (in VR they were made on the first hits, a stall every map), the music isn't restarted over small timing blips while the headset is busy loading, ranked maps no longer work out their fingerprint during the first seconds, and on PC VR the cheat scan waits until the song has settled\n- Cards: a Cards button under your name on your profile picks your card, the background and border color of your player card in the Spectate grid. Everyone has Default; special cards unlock in secret ways (Admin, Developer and DJ go to who they're named for). Got a secret code? Type it in the Cards menu\n- New Grid Map List option (Settings, or Filters > View > grid): your maps as a grid of square covers, fast even with thousands of maps, switches on and off right away\n- Multiplayer: the leaderboard while playing is much smaller (top left corner), no longer glitches, and Tab hides or shows it\n- Multiplayer: less lag during matches (the leaderboard no longer rebuilds itself on every note)\n- Lobby invites: no more big popup. A small notice in the bottom right says who invited you (Join or Later), the Online tab gets a dot, and the Online page lists your invites\n- Invite players in a lobby opens its own list of everyone online with an Invite button each (no longer the Spectate window)\n- Multiplayer: the host has a new Pick map button in the lobby that opens its own map list (search, difficulty buttons, covers, stars) to choose the lobby's map\n- Chat: type /share to share the map you have selected (or /share and a map's name). It shows as the map's name in blue: click it to download the map and open it ready to play, also from the Spectate window while watching someone. /share colorset, settings, skin, mesh, cursor and hitsound work as before\n- Frames: a new Frames button next to Cards on your profile. Pick a frame for your profile picture; it shows in the Spectate grid, Online players and profiles. Admin has a gold crown, Developer circuit lines, DJ headphones with moving sound bars; every card you unlock gives you its frame\n- Badges on profiles (in the game and on the website) are now simple one-color icons\n- VR: every slider in Settings > VR (grip, grid, menu screen, aim, haptics...) has - and + buttons beside it that move it one step (hold to keep going). The sliders no longer get pushed to the end by the thumbstick after you drag one\n- VR: new Grid size setting (Settings > VR > In songs): makes the grid, notes and cursor bigger, from the default size up to double\n- Menu Customizer (Settings > Menu Customizer): pick your own colors for the menu's buttons, text, text boxes and sidebar, button roundness and borders, and a background pattern (contour lines, grid, dots, waves, hexagons, stripes, stars or a plain color) with your colors and speed. Exporting a skin now takes your menu with it\n- New modifier: Harder Rock. Like Hard Rock but the notes spread even further out, your cursor can go further past the grid and the hit window is tighter. Turning it on turns Hard Rock off (and the other way round)\n- The modifiers on the map screen are on pages now (14 per page): the arrows or the mouse wheel turn the page, the dots jump to a page, and a page with a modifier on has a green dot\n- Moving profile pictures and banners: upload a GIF on the website and it moves in the game too (Spectate, Online players, profiles)\n- Website: you can now comment on maps on their map page (sign in with Discord); you can delete your own comments\n- Map icons load much faster everywhere (grid, map list, the multiplayer map picker, VR) and no longer make the menu stutter while they load\n- The grid map list no longer lags in VR\n- The Stats page opens instantly, even with a big map library (its records summary loads in the background)\n- Badges, cards and frames can now use custom pictures: badges with their own picture, cards with a background picture in the Spectate grid, and picture frames round profile pictures",
	"nov4-2026-a": "- No more little stutter when someone starts spectating you in the middle of a map.\n- In a map, the custom speed icon shows its speed (for example 137%).\n- Settings has a small preview window (\"Watching Auto play\") that plays a short map exactly the way your songs look: your note mesh, colorset, note size, opacity, fade, half ghost and spin, approach rate and spawn distance, border, cursor, FOV, parallax, Spin and hit effect. Drag it by its top bar, resize it from its corner, close it with the x, or turn it off in Settings > UI > Settings Preview.\n- Settings > Video & Audio: Exclusive Fullscreen is called Fullscreen again. It is the same fullscreen as always (the lowest input delay); Borderless Windowed is still there too.\n- Spectating: you always see the map with the other player's settings when you pick theirs (sometimes their approach rate, spawn distance, note size and other number settings were swapped back to yours), also after they lose their connection for a moment.\n- Lobbies: you can leave in the middle of a match. After giving up (or failing), hold the give up key again or press Leave lobby on the watching banner (in VR the panel shows which button): you go back to the menu and the round goes on for the others\n- VR: no more lag at high speeds (200% and up) on dense maps. The game waited on the graphics card for every note on screen every frame, and made a new hit effect for every hit; it does neither now. PC gets smoother too.\n- Spectating someone who plays with Spin shows it their way: the camera turns with their cursor like in their game (your own Spin setting stays as it is), the spectate banner says SPIN, and their card in the Spectate window says Spin.\n- A controller left plugged in no longer grabs the cursor at the start of a song (it could stick in the middle and not move) when Disable Controller is ticked, and a resting stick no longer takes over otherwise.\n- VR: the Map Folders window opens on the menu screen (it opened somewhere you couldn't see).\n- Profile: a Reset RP button puts your offline RP back to 0 (it asks first; your XP, SP and level stay).\n- VR: type with both hands. While the keyboard is up, your other hand's beam shows too and its trigger presses the key it points at.\n- VR: grip calibration is easier (Settings > VR > Controller grip > Calibrate). The song grid shows in front of you and notes light up one at a time: move your hand to each the way you would in a song and pull the trigger, no careful aiming. Then a dot follows your hand on the grid with the new grip so you can check it (trigger keeps it, B / Y starts over).\n- Chat: other people's messages show in your game's language (Settings > Language), with the language they wrote in after them, like [ES]. Turn it off in Settings > Online > Translate Chat.\n- VR: switching settings profiles no longer makes the headset judder (the profile's frame cap and vsync from the desktop were put on the headset). In VR the Max FPS and VSync settings are kept for when you play without VR.\n- Settings > Notes: Note Brightness (100% is your colorset as it is, less is darker, more goes towards white). Spectators watching with your settings see it too.\n- Spectate: every player card has a ••• button (bottom left) for View stats, Spectate and their profile, so you don't need to right-click.\n- Discord: your status shows when you're mapping (and who you map together with), watching a replay or playing in a lobby, how long you've been at it, and whether you're on PC, in VR or on a phone.\n- Alt + scroll volume shows as a small square in the bottom right (a speaker, a fill that rises with the volume, and the percentage).\n- VR / phones: maps whose cover is stored in an older compressed format show their cover in the map list (they showed none on the Quest and phones).\n- Map covers can be GIFs: they move in the map list and on the map's screen. Pick a .gif as the cover when you make a map and it's kept as a GIF.\n- Chat commands: /share map, /share settings, /share colorset (also mesh, cursor, hitsound) post a link anyone can click to get it; /profile <name> shows a player's stats, /report <name> reports them, /help lists them.\n- Spectating shows the player's Buffer Cursor, and with their Follow Buffer Cursor the camera parallax follows it like on their screen\n- Chat reactions: press + after a message to react (👍 ❤️ 😂 🔥 and more); reactions show on their own line under the message, press one to add yours or take it back. An emoji button next to the chat boxes types emoji\n- Map list: the column is now called Difficulties, and a Filters button under it opens a page with what to show (broken, online, ranked), the order switches, map folders and the sorts\n- New map list sorts: shortest / longest, highest / lowest SP, played, unplayed, recently ranked, recently played, most / fewest notes\n- Content Browser: a Skins tab for Chromia skins (.cskin). Get one to keep it in My skins and put it on from Settings > Skins, or share your own look. In chat, /share skin posts your look as a link\n- Settings preview shows the song's real HUD: the side panels (combo, accuracy, grade, pauses, score, misses, notes), timer and health bar, with your HUD colors, fonts, panel style and size, Simple / Faraway HUD and attach-to-grid\n- Badges on your in-game profile and in Spectate > View stats are the exact ones from your website profile (same pictures, colors and hover text)\n- Settings > Background Editor > HUD panels: HUD brightness, and move the side panels left / right and up / down, and the timer and health bar closer to or away from the grid (spectators and skins carry them too)\n- Multiplayer: the hit window is 55 or 58 ms. Any other hit window is set to 55 ms while you're in a lobby, and yours comes back when you leave",
	"nov2-2026-a": "- VR / phones: .rhm maps from rhythia.com (Content Browser) convert properly: they were converted without their music (and then wouldn't play) because the audio was looked for in the wrong folder\n- VR: pressing Start after Random starts the map (the Random button could stay held, so Start picked another map instead)\n- Spectating: you hear the hit and miss sounds of the player you watch (there were none)\n- VR: while you watch someone, a panel above the right side says who it is and how to stop (hold your give up button); the Following / Stop bar shows on the menu screen in the headset\n- Map editor is much faster: placing, deleting and moving notes on big maps no longer freezes for a moment (about 30 times quicker on a 20,000-note map, undo/redo too), and playing the song in the editor no longer slows every frame down\n- Your Online status shows you playing again while you're in a map (it errored and wasn't sent)\n- Map screen: a Leaderboard tab (next to Best and History) on ranked maps shows everyone's best pass, top first: their picture, SP, accuracy, misses and speed (click someone to open their profile)\n- VR: move the keyboard anywhere on the menu screen by dragging the bar along its top; it stays where you put it (Reset in the bar puts it back)\n- VR: a Height setting (Settings > VR > Height) raises or lowers you up to 1 m, in the menu and in songs\n- Fixed the in-game HUD failing to load in the last test builds (two features had a function with the same name)\n- VR: a new Ball hand (Settings > VR > Hands): a plain round white sphere for each hand (spectators see it too)\n- Settings: the grid's Borders moved to the Background Editor tab\n- Background Editor > HUD panels: pick how the side panels look while you play (Chromia, Sound Space, Outlined, Glass, No background, or your own picture) and how big they are (50% to 200%). Spectators see your style and size\n- Settings > Fonts: a Size slider for the HUD's text (50% to 200%), seen by spectators too\n- Settings > Video & Audio: Fullscreen is now called Exclusive Fullscreen (the true fullscreen, run by your graphics driver), and it and Borderless Windowed turn each other off; F11 / Alt+Enter leaves Borderless Windowed first\n- Spectate: right-click someone's card for View stats (their level, XP, SP and places, passes, bio and best plays), Spectate, or their profile on the website\n- Settings > Keybinds: turn any keybind off with its On box, or all of them with Turn all keybinds off (their keys and controller buttons do nothing); turning one back on restores your key\n- Player Avatar editor works again and is easier to use: tick items instead of typing their names, with new ones (top hat, cap, crown, cat ears, horns, halo, glasses, bow, scarf, tie, bow tie, cape), colors for the head, body and eyes, drag to turn your avatar, and it's saved. The Back button works again. Your avatar shows in replays with the alternate camera, and people watching you with your settings see it\n- Spectating: 3rd person view. In VR press B / Y while you watch someone: you move behind and beside them and see their avatar play (the avatar from their Player Avatar editor). On PC press 3. Replays: press 3 to switch to the avatar camera\n- VR: the intro cutscene never plays in VR (on the Quest it used to play every time the game opened); the Replay Intro button says so instead\n- Maps with WAV music (some rhythia.com downloads) play their music: they said the audio was broken. WAV files with extra sections (JUNK, LIST...) and 8, 24 and 32-bit ones work too\n- Spectating with their settings no longer shows bits of your own: colors, note shapes, effects or backgrounds you don't have fall back to the defaults instead of yours, and their HUD options (stats, config, avatar, panels) are used too\n- Spectating: following someone keeps watching them when they restart a map (it used to stop)\n- Background Editor: a Background brightness slider darkens the background behind the notes (notes and HUD stay bright)\n- VR: the Ball hand is white now in every scene (it looked gray in dark spaces and menus)\n- Background Editor: add .mp4, .mov, .mkv, .avi and other videos (the Chromia server turns them into .webm for you, no sound, up to 2 minutes; you can close the settings while it works). GIFs move, and .webm / .ogv are added as they are\n- Chromia skins (.cskin): Settings > Skins exports everything you have on into one file (your look settings, colorset, note mesh, border, hit and miss sounds, cursor and trail pictures, sounds, backgrounds and Background Editor layers, HUD font and panel picture, avatar, VR hands) for others to import. Putting one on keeps your old look as \"Before <skin>\" in My skins so you can go back. You can also drop a .cskin on the game window\n- Online page redone: a clear \"Play together\" section (Host a lobby, Public, join with a friend's code), public lobbies always listed with Refresh, and inside a lobby a big lobby code with Copy, the map, players as cards (ready / checking / downloading the map, HOST) and Start / Leave. Same look as the Spectate window\n- The Spectate window opens smoothly (it no longer stutters while it fills in)\n- Menu music is back: the seven menu songs play again. They're downloaded from the Chromia server the first time (about 15 MB, once) instead of making every download bigger, and then play from your game's cache, offline too\n- VR: Settings > VR > Controller grip > Calibrate: a dot shows in front of you; hold the controller the way you normally play, point at it and hold the trigger for a second, and the grip's tilt and turn are set so the beam goes where your hand points (either hand; B / Y cancels)\n- Content Browser: a Hit Sounds tab. Play one to hear it, Use it to make it your hit sound, or share yours / upload a file (.ogg, .mp3, .wav)\n- Content Browser > Maps > Chromia players: every map on the Chromia server is listed too (ranked ones say Ranked), ready to download\n- Fixed the Ranked filter leaving out ranked maps whose id has capitals, spaces or signs like . ! ( ) (for example the Trrricksters!! map)\n- Online > Admin (staff only) in the same look as the rest of the Online page, and bigger Lobby / Admin tabs\n- Map editor: Legacy UI (editor Settings > Graphics > Look): the editor in Sound Space Quantum Editor Plus's own look, with its fonts, dark outlined buttons, round checkboxes, cyan / magenta colors and solid background. Turn it on or off any time\n- Online lobby: players show their profile picture instead of their initial\n- Map editor: import your SSQE+ settings (editor Settings > Other > Import SSQE+ settings, pick settings.txt from your Sound Space Quantum Editor Plus folder): colors, note colors, keybinds, grid keys, patterns, playtest settings and the rest\n- Map editor: Font scale (Settings > Graphics) makes every text in the editor bigger or smaller, and the grid keys (QWE / ASD / ZXC) can be your own keys\n- Map editor, Legacy UI: the editor's start screen, Create, Settings and Keybinds screens are SSQE+'s own (SOUND SPACE+ QUANTUM EDITOR PLUS menu with the changelog and your maps along the bottom, Create with Audio ID / Import Audio, every SSQE+ setting incl. VSync, FPS limit, font scale, playtest game, and the keybinds screen with grid keys, RESET buttons and CTRL / ALT / SHIFT Held)\n- Map editor: Import SSQE+ settings takes SSQE+'s setup files (.ssqes) as well as settings.txt\n- Editor settings: a long note no longer pushes the buttons and sliders off the right side of the window.\n- Mapping together: pausing during a playtest (or a long song load) no longer drops you out of the session.\n- Mapping together is much less laggy, especially on big maps.\n- Mapping together: Store Nodes keeps your bezier nodes on the right notes when the others add or move notes.\n- Editor Legacy UI: its Settings now also has Invites To Map Together, Adjust Notes With Timing and Use Note Colors.\n- Mapping together: your stored nodes (Store Nodes) are yours only. Nothing the others do (placing, moving or deleting notes, even the ones you stored) changes them.\n- Editor colors: Color 3 is now only the 1/2 beat ticks. The preview (timeline view and bookmarks) has its own Color 6, stored nodes their own Color 7, and the waveform uses Color 4 like its setting says.\n- In a map, every mod you have on now shows its icon next to the speed icon (not just the speed mods).\n- Spectating: the cursor of the person you watch always shows, also with Show cursor off, and is drawn over the grid, its background and panels.\n- Sound Space HUD (panels only): the health bar is right under the grid and the progress bar right over it again, with the mod icons under the health bar.\n- Map of the Day: one ranked map a day, picked by the admins, at the very top of your maps with a bright yellow outline. Pass it on its day to add to the Map of the Day badge on your profile.",
	"nov1-2026-b": "- Fixed a crash when you start watching someone from the Spectate window (since nov1-2026-a)\n- Fixed a possible freeze in the menu on ranked maps (since nov1-2026-a), and the Spectate window shows pictures uploaded to Chromia again\n- Map screen: History uses the whole row, so your attempts aren't squished (the Modifiers box comes back when you switch to Best)\n- Downloading maps: when a map can't be saved, read or converted, you're told why (it failed without a word and the map stayed unconverted)\n- VR: maps no longer load to a black screen when the game wants to warn you about something (high cursor trail detail, broken audio, unusual approach rate or hit window): the warning was a flat-screen question the headset didn't show, so the game waited forever\n- Profile: the old name box is gone (your name is your Discord / website profile name, and lobbies use it too)\n- Fixed a crash right after a map finished downloading (most often in VR): the map was set up while the background star rating could be reading it",
	"nov1-2026-a": "- Settings > UI > Show SP: the SP you'd get if you passed right now, at your accuracy so far and your speed, at the top of the right panel (a dash when the map isn't ranked or the play can't give SP, like with No Fail)\n- Chat: @mentions. Type @ and the start of a name to pick someone (Tab or click), and you get a notification when someone mentions you, even in the middle of a map\n- Chat: opening the Spectate window puts you straight in the chat box, ready to type\n- Chat: the text you type shows again when your message has an emoji in it (only the emoji showed)\n- Website Game view: smoother playback and cursor, Record video goes fullscreen so the video is your screen's size, and it never shows a crash notice\n- Replays: the cursor stays in time with the notes after a skip or a pause (it could end up ahead of them, by a lot on a slow computer or in the browser)",
	"oct31-2026-f": "- aaaaa",
	"oct31-2026-e": "- aaaaaaaaaaaaaaaaaaaaaaaaaaa",
	"oct31-2026-d": "- Replays: players with edge drift have their cursor where it really was (the viewer's own edge drift squashed it onto the grid's edge)",
	"oct31-2026-c": "- Spectating: the eye button's Spectate window (who's online and the global chat) works while you watch someone, instead of the small corner chat\n- Banned from chat: the chat boxes and Send buttons go gray (\"You're banned from chat\")\n- Following someone you spectated works again after closing the Spectate window, and when they replay the same map\n- VR: spectators see your hands (furry paws or your custom vr_hand.obj)\n- VR: Settings > VR > Pointer > Hide the beam (pointing still works)\n- Drag colorsets (.txt) and note meshes (.obj, with or without .mtl) onto the game to add them\n- Dragging a settings profile (.json) onto the game adds it as a new profile instead of loading it over your settings\n- Editor: the waveform on the track draws half as many lines, so the editor runs smoother with it on and zooming is less jumpy\n- Emoji in chat: they show as pictures (Twemoji) in the Spectate window's global chat and in lobby chat\n- Your attempts list (History) shows your profile picture instead of your first letter (your Chromia picture if you don't use Discord), with bigger, clearer rows: the top three get a ring in their color and the rank sits on a badge under the picture\n- Map editor: a SETTINGS button on the editor's start screen opens the editor settings without opening a map first, and long mapper names no longer push your map list under the buttons\n- Settings: all the Sound Space settings moved to their own Sound Space section in the UI tab, with a new Sound Space HUD option: the side panels, time and health bar look like Sound Space's (pixel font, multiplier box, COMBO, misses and notes) while everything else stays yours. Spectators see it too\n- Settings > Fonts (new tab): pick the font of the HUD while you play (Lato, Roboto, Ubuntu Mono, two pixel fonts, Noto Sans JP) or use your own .ttf / .otf font. The people spectating you see your font too (needs the updated server)\n- Settings > Online > Share My Maps With Spectators: turn it off for unreleased maps. People can still watch you, but your map is only passed along for that watch: the server doesn't keep it and it isn't saved in their maps (it's deleted when they stop watching)\n- The Map Browser is now the Content Browser, with tabs for Maps, Colorsets, Note Meshes, Settings Profiles and Cursors. Maps come from rhythia.com or from other Chromia players; everything else is shared by players. Press Add / Use / Download to get it straight into the game (great on a standalone VR headset), and upload your own files or share the colorset, mesh, cursor or settings you use now (size limits: maps 30 MB, meshes 6 MB, cursors 2 MB, profiles 512 KB, colorsets 64 KB; needs the update\n- Editor: the waveform is drawn as a picture once and reused, so playing the song in the editor no longer lags\n- New colorset: Seaside\n- Map editor: map together! COLLABORATE on the editor's start screen invites someone who's online (up to 5 people, with your Chromia accounts). The host's map and its song go to everyone, and every edit is live: notes, timing points, bookmarks and objects. You see where the others are in the song, their mouse over the grid, and the notes they placed in their color. Turn invites off in the editor's Settings > Other (needs the updated server)\n- Mapping together: leaving no longer leaves the other person's line and name on the screen, and when someone is in another part of the song an arrow at the edge of the track shows their name and where they are; their marker sits on the song bar at the bottom with their name\n- Map editor: the waveform no longer lags at all. It's drawn by the graphics card from data worked out once when the song loads, so playing, scrolling and zooming don't stutter (they used to hitch for up to 40 ms), and changing the waveform's level of detail no longer freezes the editor\n- VR: you can type in the global chat (the keyboard showed up behind the Spectate window), the menu screen looks smoother (less jagged, shimmering text), foveated rendering defaults to Low (Medium made the edges of your view pixelated; Settings > VR changes it), Reload Content shows its progress on a panel in front of you instead of leaving you in the dark, and the Spectate eye no longer covers the screen's resize handle\n- Spectating someone on a map you already have no longer downloads it again (and again): the same map saved under a slightly different name (one that came from the server) is now recognized\n- VR: the Spectators list now shows in the headset, above the left panel (it was only on the desktop window)\n- Alt + scroll volume no longer gets stuck on after Alt-Tab (every scroll changed the volume, sometimes to very loud, and the map list wouldn't scroll)\n- Chat: emoji show in the message box as you type (they were blank or boxes)\n- Map editor, mapping together: playtesting no longer kicks you out (you stay in, the others' changes made while you play are there when you come back), and you can invite someone again after they didn't answer or after a playtest (they showed as busy or \"Invited\" for good)\n- Map editor: the Playtest panel has a Speed choice (0.69x to 1.45x) for playtesting at a speed other than the one picked in the game; \"Selected\" plays at that one as before, and your speed is back to normal after the playtest\n- Switching the update channel downloads that build straight away and only offers Restart (no \"Download it?\" question or \"Later\" button)\n- Spectating: you see their exact colorset (custom and imported ones too, with their transparency, so note opacity matches), and the border is right when they use the default one\n- VR: replays now keep your head and hands, so the website's replay viewer can show your pass in first person like spectating (needs the updated server)\n- Your level's progress shows on your website profile (the line around your picture)\n- The website's score page has a Game view: the replay played by the game itself in your browser (needs the updated server)\n- Replays: the cursor moves in a straight line between its recorded positions, so it's where it really was (it eased in and out of each one and looked off on fast moves)\n- The built-in menu songs are gone (about 15 MB smaller); your own menu song (Settings) still plays",
	"oct31-2026-b": "- Spectating: the eye button's Spectate window (who's online and the global chat) works while you watch someone, instead of the small corner chat\n- Banned from chat: the chat boxes and Send buttons go gray (\"You're banned from chat\")\n- Following someone you spectated works again after closing the Spectate window, and when they replay the same map\n- VR: spectators see your hands (furry paws or your custom vr_hand.obj)\n- VR: Settings > VR > Pointer > Hide the beam (pointing still works)\n- Drag colorsets (.txt) and note meshes (.obj, with or without .mtl) onto the game to add them\n- Dragging a settings profile (.json) onto the game adds it as a new profile instead of loading it over your settings\n- Editor: the waveform on the track draws half as many lines, so the editor runs smoother with it on and zooming is less jumpy\n- Emoji in chat: they show as pictures (Twemoji) in the Spectate window's global chat and in lobby chat\n- Your attempts list (History) shows your profile picture instead of your first letter (your Chromia picture if you don't use Discord), with bigger, clearer rows: the top three get a ring in their color and the rank sits on a badge under the picture\n- Map editor: a SETTINGS button on the editor's start screen opens the editor settings without opening a map first, and long mapper names no longer push your map list under the buttons\n- Settings: all the Sound Space settings moved to their own Sound Space section in the UI tab, with a new Sound Space HUD option: the side panels, time and health bar look like Sound Space's (pixel font, multiplier box, COMBO, misses and notes) while everything else stays yours. Spectators see it too\n- Settings > Fonts (new tab): pick the font of the HUD while you play (Lato, Roboto, Ubuntu Mono, two pixel fonts, Noto Sans JP) or use your own .ttf / .otf font. The people spectating you see your font too (needs the updated server)\n- Settings > Online > Share My Maps With Spectators: turn it off for unreleased maps. People can still watch you, but your map is only passed along for that watch: the server doesn't keep it and it isn't saved in their maps (it's deleted when they stop watching)\n- The Map Browser is now the Content Browser, with tabs for Maps, Colorsets, Note Meshes, Settings Profiles and Cursors. Maps come from rhythia.com or from other Chromia players; everything else is shared by players. Press Add / Use / Download to get it straight into the game (great on a standalone VR headset), and upload your own files or share the colorset, mesh, cursor or settings you use now (size limits: maps 30 MB, meshes 6 MB, cursors 2 MB, profiles 512 KB, colorsets 64 KB; needs the update\n- Editor: the waveform is drawn as a picture once and reused, so playing the song in the editor no longer lags\n- New colorset: Seaside\n- Map editor: map together! COLLABORATE on the editor's start screen invites someone who's online (up to 5 people, with your Chromia accounts). The host's map and its song go to everyone, and every edit is live: notes, timing points, bookmarks and objects. You see where the others are in the song, their mouse over the grid, and the notes they placed in their color. Turn invites off in the editor's Settings > Other (needs the updated server)\n- Mapping together: leaving no longer leaves the other person's line and name on the screen, and when someone is in another part of the song an arrow at the edge of the track shows their name and where they are; their marker sits on the song bar at the bottom with their name\n- Map editor: the waveform no longer lags at all. It's drawn by the graphics card from data worked out once when the song loads, so playing, scrolling and zooming don't stutter (they used to hitch for up to 40 ms), and changing the waveform's level of detail no longer freezes the editor\n- VR: you can type in the global chat (the keyboard showed up behind the Spectate window), the menu screen looks smoother (less jagged, shimmering text), foveated rendering defaults to Low (Medium made the edges of your view pixelated; Settings > VR changes it), Reload Content shows its progress on a panel in front of you instead of leaving you in the dark, and the Spectate eye no longer covers the screen's resize handle\n- Spectating someone on a map you already have no longer downloads it again (and again): the same map saved under a slightly different name (one that came from the server) is now recognized\n- VR: the Spectators list now shows in the headset, above the left panel (it was only on the desktop window)\n- Alt + scroll volume no longer gets stuck on after Alt-Tab (every scroll changed the volume, sometimes to very loud, and the map list wouldn't scroll)\n- Chat: emoji show in the message box as you type (they were blank or boxes)\n- Map editor, mapping together: playtesting no longer kicks you out (you stay in, the others' changes made while you play are there when you come back), and you can invite someone again after they didn't answer or after a playtest (they showed as busy or \"Invited\" for good)\n- Map editor: the Playtest panel has a Speed choice (0.69x to 1.45x) for playtesting at a speed other than the one picked in the game; \"Selected\" plays at that one as before, and your speed is back to normal after the playtest\n- Switching the update channel downloads that build straight away and only offers Restart (no \"Download it?\" question or \"Later\" button)",
	"oct31-2026-a": "- Test builds no longer install themselves for tester accounts: you get the Update / Remind me in a day / Later box like everyone else\n- New Cursor Bloom setting (World & Cursor): real bloom on just the cursor (and its trail if you want), with size, strength, color and a pulse on hits\n- Spectate: the search box is the same height as the favorites heart\n- Happy Halloween: on 31 October the menu waves turn orange and purple, with bats and embers (Settings > Replays & Misc > Seasonal Themes turns it off)\n- Chat while spectating: the global chat sits in the bottom-left corner while you watch someone; press Enter (or click it) to type\n- Spectating: the player's glow, bloom and cursor bloom show even if you use Sound Space Mode (it follows their setting while you watch)\n- The custom speed box can be clicked and typed in again\n- Settings: the buttons and tabs at the top stay put while the page scrolls\n- Ranked passes send the list of DLLs loaded into Chromia, and aren't accepted while Cheat Engine is running (you get a warning when a song starts)\n- Your level shows on the website (profile and leaderboards)",
	"oct30-2026-d": "- Fixed: spectating looped (the map reloaded over and over) and spectate settings didn't load in oct30-2026-c\n- Spectate window: players are in leaderboard order\n- Profile > Leaderboard: Weighted (SP) comes first and is shown by default\n- The Wave Menu is now the default menu, in its own colors (turn it off or use your colorset in Settings like before)\n- New announcement banner: a dark card at the top in the Spectate window's style that slides down, with who sent it\n- Spectating: a bar at the bottom while you're joining someone, their song is loading, or you're following them to their next song, with a Stop button\n- Fixed: when the player you were about to watch finished or failed while their song was loading, you ended up playing the map yourself with their settings; now you go back to the menu\n- Fixed: the Grid (Rhythia) background showed a bright circle above and below you that changed color with your hits\n- Smoother play: uploads and downloads for spectating (cursor pictures, borders, meshes, backgrounds) run in the background instead of on the game's main thread, and slow frames while playing are written to the trail log so stutters can be traced",
	"oct30-2026-c": "- Spectate moved from the sidebar to a round eye button in the bottom-right corner of the menu. It opens a big Spectate window: everyone online in a grid with their picture, what they're doing and their leaderboard place, a search box, a heart filter for your favorite players (heart someone on their card), and the global chat underneath. Click someone who's playing to watch them\n- Map editor: no more lag from the waveform. The game froze for a moment when the waveform appeared, ran slowly while the song was being analysed, and at some zoom levels kept rebuilding the whole waveform while playing (very low FPS). Now it's built a little at a time, only where you look, and the song is analysed in the background without slowing the editor down\n- Spectate: a minimal eye button and sharp, smooth icons (no more jagged edges), a flatter, square look, smaller square player cards with each player's device and role, the search box at the top, the global chat on the right, and the window slides in from the side. Hearting a player works properly now (it used to flicker and could start spectating)\n- New chat notifications: a new global chat message shows briefly next to the Spectate eye, with an unread count until you open it (Settings > Online > Chat Notifications turns it off)\n- Map editor: the Settings window has a new look: a tab list on the left, settings grouped in sections with a short note on each, on/off switches, sliders that show their value, keybinds in two columns, and it uses most of the screen so everything is easy to read\n- Settings scrolls smoothly with the mouse wheel (it glides instead of jumping)\n- Spectating: you see the player's own custom border and note mesh with their settings (sent through the server like cursor pictures), and when they pause it shows Paused and waits, then picks up smoothly instead of stuttering (needs the updated server)\n- Fixed: resetting your cursor (or other custom picture) to default no longer opens a file picker\n- Spectating: a small Report button (top left) to report the player's skin, chat or something else. Staff get a screenshot, their skin settings and the chat\n- Spectate window: each player shows how many are watching them (when anyone is)\n- Spectating follows the player: when they finish or fail, you watch them again as soon as they start their next song (stops when you press Stop watching, play yourself, or they turn spectators off)\n- No more pop-up when someone starts watching you (the Spectators list shows it)\n- Discord status: Spectating <player> while you watch someone; the menu says Listening to music\n- The Report window while spectating is simpler and uses the game's own look\n- Spectating with the player's settings shows their backgrounds too: their Custom Background picture (and panorama) and their Background Editor images and videos (needs the updated server)",
	"oct30-2026-b": "- Phones: No Touch Delay now has a Prediction slider (how far ahead of your finger the cursor sits, 0-45 ms) and the cursor glides smoothly between touch readings instead of stepping, so play feels less laggy and less choppy, especially on 120 Hz screens\n- Fixed: the retry key after leaving a map now starts it again (it only highlighted the Start button)\n- Update boxes have a new Remind me in a day button: no update pop-ups for a day (Settings > Check for Updates still works)\n- Settings > UI: Hide Spectators List (no list of who's watching in the top left while you play a map)\n- Test builds say clearly that scores go to the test leaderboards, not the real ones (when the menu first opens and after each pass)\n- Fixed: spectating someone with a custom speed (or joining a lobby whose host has one) used your own custom speed instead of theirs, so the notes went out of sync\n- Fixed: the Spectate tab showed the wrong difficulty on maps (one step too high: most showed Logic)\n- Map editor: LOAD MAP now also opens Rewrite (.phxm), Novastra (.npk / .nch), SSQE (.qem / .qemz), Pulsus (.phz) and Vulnus (.zip) maps, with their lyrics, beats, glides, mines, fevers, bookmarks and effects (Vulnus maps with several difficulties become one map each)\n- Map editor: EXPORT can now make Novastra (.npk) charts, with cover, profile icon, song offset and preview, and SSQE (.qemz) maps that keep everything in the map\n- Map editor: Rewrite (.phxm) exports now include the part of the file other editors expect after the notes\n- Map editor settings from SSQE+: Grid Squircle Corner Radius and Corner Detail, Waveform Level of Detail and Show Control Gradients (Graphics), Mono Audio (Audio), and SSQE+'s own note color list (Colors: pick, add, remove and reorder colors; turn on Use These Note Colors to use it instead of your color set)\n- Map editor: EDIT LAST MAP on the editor's home opens the map you edited last, and a new keybind opens the editor folder (Ctrl+Shift+D)",
	"oct30-2026-a": "- Spectate tab: admins (Owner / Administrator) can watch players who turned spectators off (Spectate anyway)\n- A name you set on the website is your name in the game too (lobbies, chat, Spectate tab, menu), and changes right away\n- Profile page: still finds you on the leaderboard after you change your name or picture on the website",
	"oct29-2026-h": "- Tester accounts that switch to the stable version stay on it (the game no longer updates them back to a test build on start)\n- The game can no longer get stuck updating back and forth between two versions: an automatic update that would undo the one just made is stopped (Settings > Update channel still switches any time)",
	"oct29-2026-g": "- Score history (map screen > History) is bigger and easier to read, and shows Discord profile pictures instead of a letter (yours, and whoever played on this device)\n- NEW: click an attempt in your score history to watch its replay (works for older attempts too, when Record Replays was on)\n- Spectating with their settings: you see their cursor picture too (it goes to the server with your settings when you play)\n- The retry key works like Space on the map screen: press it after leaving a map to start it again\n- Tester accounts can switch between test and stable builds with Settings > Update channel (they start on test builds)",
	"oct29-2026-e": "- Scores now remember if they were played in VR or on a phone/tablet (the website shows VR / Mobile / Spin badges)\n- Settings > Update channel: switch to test builds (new things first, on the test server) or back to stable\n- Ranked passes are sent with their replay (needed for XP now, and anyone can watch them on the website). Replays are recorded even with Record Replays off; those are deleted again when you're back in the menu\n- Spectators list in the top left: the player and everyone watching see who is spectating (hidden when nobody is)\n- Watching someone from the Spectate tab no longer shows the one-player leaderboard on the left\n- VR: hitboxes feel like on PC. Your hand is closer to the grid than your eyes, so notes took a bigger turn of the controller to cross than they looked and felt a bit bigger. Turning the controller now moves the cursor as far as that turn looks from your eyes (the hitbox itself is the same size). Settings > VR > Pointer > Hitboxes feel like on PC (on by default)\n- Spectate tab: the # on each player is their leaderboard rank (SP), not their player number\n- Map list: a small TOP button above UP takes you straight back to the top of your map list\n- NEW: Colorset HUD (Settings > UI, under Rainbow HUD): the HUD's text, numbers and bars take the color of the notes you hit\n- Settings > Update channel is shown to anyone who has run a test build once (also in stable builds), so you can switch between stable and test without downloading again\n- The retry key no longer jumps into the map search box in the menu",
	"LEGACY": "- Added Update Notifications\n- Added 360 mod (duuhh)\n- Added arcw\n- Added Strobe mod!\n- Added Nyo to testers\n- Added Vanfi to testers\n- Added Dylan Jarvis to patreon (joke)\n- Fixed Online maps (partially)\n- Brrecken's gay!",
	"may24-2026-d": "- Fixed Online maps",
	"may24-2026-e": "- Backend Changes",
	"may29-2026-a": "- Added Nullight to testers\n- Added Alt volume wheel\n- Added Elizondo the Third to testers\n- Updated notification system logic\n- Updated Skip info\n- Re-enabled VR for testing",
	"may29-2026-b": "- VR testing",
	"may31-2026-a": "- Timer turns red 1 second before pause\n- Other small changes!",
	"june2-2026-a": "- Updated S rank to be 99% accuracy",
	"june2-2026-b": "- Bug fix",
	"june2-2026-c": "- Fixed 99% accuracy for SS rank(I changed wrong one oopsies)",
	"june3-2026-a": "- Fixed client from saying it's out of date",
	"july6-2026-a": "- Updated update log\n- Updated date",
	"july13-2026-online-testing": "- Unreleased testing build",
	"july14-2026-online-testing-2": "- Added Versus\n- Added Spectating\n- Updated loading details to show total map load count",
	"july14-2026-online-testing-3": "- Added map sharing through hosts\n(you can host any map now)\n- Updated Spectating(kinda)",
	"july15-2026-a": "- Reverted spectating to an old version ",
	"july18-2026-a": "- Added Borderless Windowed\n- Added Replay viewer\n- Added Cursor Face Velocity\n- Added yellow highlight in versus\n- Added XP\n- Added keybinds\n- Added collapsing to colorsets\n- Added Discord connection\n- Fixed Alt volume slider anywhere\n- Fixed Speed mods updating in real time for lobbies\n- Fixed scrolling on the start time slider",
	"july18-2026-b": "- Quick fix for spectating",
	"july19-2026-a": "- Quick fix for map loading",
	"july23-2026-a": "- Added RHM importing\n- Added RHS importing",
	"july23-2026-b": "- Added dedicated update log page!\n- Added a filter to show maps that award XP\n- Fixed XP\n- Fixed Start time\n- Fixed Discord presence\n- Sorted user folder",
	"july24-2026-a": "- Added verification for Ranked passes",
	"july24-2026-b": "- Fixed intro playing for SSQE playtest\n- Backend fixes",
	"july25-2026-a": "- Added XP notifications\n- Added lead-in time\n- Added ability to download ranked maps in-game\n- Added online settings tab\n- Added ability to unlink Discord\n- Fixed Custom speed\n- Fixed hashing issues\n- Fixed some compatibility issues with multiple mods at once",
	"july25-2026-b": "- Fixed Discord Rich Presence",
	"july25-2026-c": "- Added XP recommendations for maps",
	"july26-2026-a": "- Added gif support for cursors and backgrounds\n- Added saving for hit sounds and miss sounds\n- Added a new leaderboard (SP)",
	"july27-2026-a": "- Added death slowdown\n- Added custom borders\n- Added PB display for ranked maps\n- Updated the logo(credits to y.nag)",
	"august6-2026-a": "- Added Play timestamps\n- Updated filters to save\n- ",
	"sep27-2026-web-a": "- Web release",
	"sep27-2026-web-b": "- Web 2",
	"oct16-2026-a": "- Desktop release (web-only code removed)\n- Removed GUI scale setting\n- Maps load instantly",
	"oct16-2026-b": "- Smooth map loading (maps import in the background)\n- Fixed pixelated/blurry resolution\n- Auto-updates now come from iloverhythia/savia",
	"oct17-2026-a": "- Added a Stats page\n- Added Half Ghost Strength (Notes settings)\n- Added Hide Replay UI (Replays settings, F1 toggles it in replays)\n- Mouse pointer is visible in replays so you can use the replay bar\n- Added a setting to turn off XP notifications (Online settings)\n- GIF cursors and backgrounds no longer lag (decoded once and cached)",
	"oct17-2026-b": "- Fixed changing the cursor/background/sounds getting stuck on \"waiting for file dialog\"\n- Online maps are in the list as soon as the menu opens",
	"oct17-2026-c": "- Savia is now Furria! New name and icon\n- Map covers load during startup, so the map list is complete when the menu opens\n- Auto-updates only come from Furria's releases and never downgrade",
	"oct17-2026-d": "- Added star ratings (shown next to the note count)\n- The profile you select is remembered after restarting, and settings changes save into it\n- Fixed Disable Intro Cutscene\n- Discord Rich Presence now shows Furria",
	"oct17-2026-e": "- Fixed the game crashing on startup (Discord Rich Presence turned off for now)",
	"oct17-2026-f": "- Discord Rich Presence is back (rewritten so it can't crash the game)\n- New \"stars\" filter: sort maps by star rating\n- The profile you had selected is now remembered after restarting",
	"oct17-2026-g": "- Map Folders: create, name and color folders and add maps to them (button next to random map)\n- 12 new backgrounds from Rhythia\n- Colorsets have their own settings tab, with a colorset maker\n- Trail Opacity setting\n- New Hit FOV mode: Instant\n- Max FPS mode (Video settings) and faster gameplay code for higher FPS\n- Choosing a cursor/file now opens the real Windows file browser\n- Star ratings are calculated in the background so huge map libraries load fast and can't crash on startup",
	"oct18-2026-a": "- Map covers are cached: each cover is processed once, then loads instantly on every launch (and big libraries use far less memory)\n- The map cache is only rewritten when your maps change\n- Higher FPS: the in-game HUD redraws at most 240 times a second and no longer uses anti-aliasing, Max FPS mode also turns off HDR\n- Importing broken or unusual map files no longer crashes the game",
	"oct18-2026-b": "- Fixed crashes when importing .sspm maps: they're now copied as-is instead of being re-encoded\n- Map files are saved to a temporary file first, so an import can never leave a map with missing notes\n- Maps whose notes went missing from an earlier failed import are marked with a warning; drag the map in again to fix it\n- Map warnings now actually show on the map screen",
	"oct18-2026-c": "- New experimental setting: Wave Menu (Settings > Replays & Misc > Experimental) replaces the dark menu background with animated topographic waves",
	"oct18-2026-d": "- Wave Menu: slower waves, and light text gets black outlines so it stays readable\n- Much faster map list with big libraries (sorting, searching and filtering)\n- Search waits until you stop typing for a moment instead of rebuilding the list on every key\n- The map list no longer stalls on covers that haven't been cached yet; they appear a moment later\n- Fixed re-imported or deleted maps sometimes leaving a duplicate in the list",
	"oct18-2026-e": "- Discord status in the menu now says \"Idle while listening to furry ASMR\"\n- Updates now come from the renamed iloverhythia/Furria repository",
	"oct18-2026-f": "- Profile and Online are now full pages in the left sidebar\n- Profile page shows your Savia profile picture, rank, stats, top play and top 10 plays from chromia.lol (connect Discord to link it)",
	"oct18-2026-g": "- New menu music: Change It Up (a bit quieter than the old song)\n- Wave Menu option: use your colorset's colors (Settings > Replays & Misc > Experimental)",
	"oct18-2026-h": "- Online page: three columns (lobby controls | players | chats) that fill the window\n- Admin tools are now an Admin tab on the Online page\n- Rank button moved next to Favorite / Add to folder on the selected map\n- Wave Menu colorset mode now fades through every color in your colorset\n- Much faster startup with big map libraries (finding map files was ~40x slower than needed)",
	"oct18-2026-i": "- Rank Map button is now in the top-right corner, and only shows while a map is open",
	"oct18-2026-j": "- Huge startup speedup for big map libraries: some maps had junk data that took ~1 second each to read and bloated the map cache to 100+ MB\n- Duplicate and broken map files are remembered, so they're no longer re-read on every launch\n- The map cache is only saved when something changed\n- Fixed star ratings being recalculated every launch",
	"oct18-2026-k": "- The stars filter no longer shows rating progress next to its name",
	"oct19-2026-b": "- Updates come from the renamed iloverhythia/Chromia repository",
	"oct19-2026-c": "- Hit and miss effects are back (Notes tab)\n- New Note Builder tab: build your own note shape\n- Favorite colorsets (star them in Colorsets)\n- Cursor trail gradient (World & Cursor)\n- New Background Editor tab: place images/videos on screen\n- Map screen: History of your previous attempts\n- Stats moved to a tab in the Profile panel\n- Language moved to a Settings tab",
	"oct19-2026-r": "- Click the Filters heading to collapse / expand the filters (remembered)",
	"oct19-2026-s": "- New Map Browser page in the sidebar: browse rhythia.com maps (difficulty, search, sort, ranked/unranked) and download them right into the game, no restart",
	"oct20-2026-a": "- Map Browser: removed the ranked filter and ranked badges (rhythia.com's ranked maps aren't Chromia's), it shows all maps",
	"oct20-2026-b": "- Fixed antivirus (Bitdefender) threat warnings: the game no longer runs hidden PowerShell / reg.exe (file pickers use the in-game browser now) and the Map Browser no longer writes hidden temp files\n- Map Browser: you can download a map even if you have one with the same name (different versions are kept side by side), no more 20 star cap on Any / Expert, stalled downloads time out instead of hanging, big maps no longer time out after 2 minutes",
	"oct20-2026-c": "- The file browser has a preview pane: click a file to see images / GIFs, play videos, or play audio before picking it\n- Typing the letter O in a text box no longer jumps to Settings",
	"oct20-2026-d": "- NEW: Map Editor in the sidebar, an in-game map editor based on Sound Space Quantum Editor: the 3x3 grid with Q W E / A S D / Z X C keys, quantum placement, track with beat lines, BPM / offset / BPM tapper, metronome and hitsounds, undo / redo, copy / paste, flip / rotate, SSQE map data copy / paste\n- Save puts the map straight into your map list; Playtest plays it in the game and brings you back to the editor\n- Edit any map from its Actions menu (Edit in Map Editor); BPM is guessed from its notes",
	"oct20-2026-e": "- Map Editor redone to look like Sound Space Quantum Editor (same layout: track on top, OPTIONS / TIMING / PATTERNS and SNAPPING / GRAPHICS / EXPORT tabs, timeline, playback speed, SFX / Music) in Chromia's colors\n- The middle of the editor is now the game itself: your note mesh, colorset, approach rate, fades, note size, border, cursor and background world, from the game's camera (turn it off in GRAPHICS > Game View for the flat grid)\n- New editor options: snap to grid, quantum offsets, numpad keys, jump on paste, pause on seek, SFX offset, rotate / scale by any amount, export .sspm, replace song, save as, star rating",
	"oct20-2026-f": "- Map Editor uses the game's font\n- 2D view like Sound Space Quantum Editor's (GRAPHICS > turn off 3D Mode): frame, gray grid, rounded notes fading in, approach squares, note size, grid zoom, smooth autoplay cursor\n- The grid no longer moves with parallax in the editor\n- Editor and content manager backgrounds are see-through, so menu backgrounds like waves show properly\n- PATTERNS tab like SSQE+: flips, rotate / scale with arrows, apply on paste, paste reversed, clamp in bounds, store / clear nodes and Draw Bezier with Divisor",
	"oct20-2026-g": "- Map Editor: the game view now covers the whole screen, so the menu background no longer peeks out at the edges\n- Fixed the modifiers ending up off-center (over the History list) after restarting the game: they re-center whenever the things around them change size",
	"oct20-2026-y": "- NEW (phones): touch indicator, a ring under each finger in menus and songs, fading out when you lift it. Turn it on/off in Settings > Gameplay > Touch Indicator (a picture named \"touch\" in Chromia's folder replaces the ring)",
	"oct21-2026-a": "- NEW (phones): the touch indicator is fully customizable. Settings > Gameplay > Customize Touch Indicator: 8 shapes (ring, filled circle, dot, ring with dot, square, diamond, crosshair, your own picture), size, outline width, outline and fill colors, opacity, fade out time, grow and pop animations, tap ripples, a trail behind moving fingers, rainbow colors, show it in menus and/or songs, presets, and a live preview",
	"oct21-2026-p": "- Modifiers are Sound Space style tiles now: rounded tiles with an icon and a name in a magenta frame, 2 pages with arrows and a 1/2 counter, glowing cyan when on. Page 1: No-Fail, Ghost, Sudden Death, Extra Energy and every speed (new ---- and ++++ tiles too); page 2: No Regen, Hard Mode, Hard Rock, Strobe, Mirror X/Y, Earthquake, Chaos, Visual Mode, Invert Mouse, 360 and Flashlight. Tap the speed that's on to go back to normal speed. Custom speed, HP model, grade system and 360 speed are under the tiles",
	"oct22-2026-a": "- The Sound Space style modifier tiles only show with Sound Space Mode on. With it off the modifiers are the normal checkboxes and speed buttons again",
	"oct22-2026-b": "- While you're in the menu the game checks for a new version every few minutes and pops up an Update box by itself (Later skips that version until you restart)\n- Sound Space Mode's background matches the video: floor and ceiling fade into the fog, same grid size, line brightness and colors\n- Sound Space Mode: see-through side panels like the video, red health background and the skin's gray progress bar",
	"oct22-2026-c": "- Sound Space Mode score popups look like the video: the points show under the grid at the note's spot in light gray for a moment, then fade. Turn them on or off in Settings > Replays & Misc > Experimental (Sound Space Mode: score popups)\n- Sound Space Mode: the health bar sits on the bottom bracket line and drains from the right, showing red, like the video\n- The Grid background is now the Sound Space room from the video",
	"oct22-2026-d": "- Sound Space Mode menus, like classic Sound Space (only with Sound Space Mode on; nothing added or taken away):\n  - a main menu in place of the sidebar: the logo and big pixel words for every page (Play, Settings, Credits, Content Manager, Update Log, Profile, Online, Map Browser, Map Editor, Quit...). Esc or the red BACK on a page comes back to it\n  - the maps as a 3x3 grid of tiles with a page counter and arrows: EASY, MEDIUM, HARD, LOGIC? and the white Tasukete tile filter the maps, then the maps colored by difficulty with their stars. Your Discord name and picture on top (tap it to log in), search, BACK and REPLAY (watch a replay file)\n  - tapping a map opens its screen: the modifiers in a magenta frame, cover, mapper, difficulty, length, Start From, Favorite? and Hide, your best, PLAY and VS, and your top runs\n  - every other page in Sound Space's look: black, neon frames, colored outlined buttons, red value boxes and pixel-font titles\n- Sound Space Mode: health bar and song progress bar height and width can be changed in Settings > Replays & Misc > Experimental\n- The normal modifier list is back when Sound Space Mode is off",
	"oct22-2026-e": "- Fixed: with auto retry on, Sound Space Mode's display settings stayed on only for the first try; after dying once your own settings came back mid-session. They now stay on for every retry and come back when you leave the song\n- Sound Space Mode main menu shows the Chromia logo\n- Sound Space Mode menus' text is sharp on phones and big screens (made at the screen's real size instead of stretched)",
	"oct22-2026-f": "- Sound Space Mode menus move and sound like Sound Space's (sounds taken from it): the main menu fades in and its words slide in one after another with a tick; buttons and tiles grow a little with a tick when you point at them and click when picked; pages and the map screen swing in with a swoosh; map tiles pop in and slide when you turn the page\n- Sound Space Mode map grid: the { } tile (maps without a difficulty) is back in white, and Tasukete uses Chromia's dark color\n- Long map names no longer stick out of their tiles",
	"oct22-2026-g": "- Sound Space Mode menus move like Sound Space's camera: the screen always drifts and leans toward your cursor / finger, and opening something whips the camera around (PLAY throws the main menu to the right and the maps swing in from the left; pages swing in from the right; BACK turns back). No more pop-in / grow effects; hovering still ticks",
	"oct22-2026-h": "- Sound Space Mode map screen: the difficulty squares sit right after \"Difficulty:\"; Tasukete maps get a black cover frame and a black Tasukete square",
	"oct22-2026-i": "- Sound Space Mode: no more camera lean / whip on the menus. Opening a map works like Sound Space: a LOADING box with a spinning orange ring over the grid (tap it to cancel; online maps download meanwhile), then the map's screen fades in; Hide fades back to the grid",
	"oct22-2026-j": "- Sound Space Mode menu switching animations, like Sound Space's camera turning between panels: the screen you leave leans and slides off to the side while the new one slides in from the other side and settles (going into something comes from the right, BACK from the left). The screens stay still otherwise",
	"oct22-2026-k": "- Sound Space Mode: the speed icons show at the bottom while playing again (they were pushed off the HUD), as Sound Space's modifier tiles; without Sound Space Mode they're the normal icons",
	"oct22-2026-l": "- New experimental setting \"Sound Space Mode: gameplay only\" (Settings > Replays & Misc > Experimental): Sound Space Mode only changes the songs, and the menus (sidebar, map list, modifiers, pages) stay Chromia's",
	"oct22-2026-m": "- NEW: Settings Generator (Settings > Generator). Chromia now keeps track of how you play every map (on this device only, turn it off with Track my plays): every note you hit or miss, how early your cursor gets there, whether you miss by being late, overshooting, being just off or aiming elsewhere, which jump speeds and parts of the grid you miss most, and the settings you had on. Generate my settings shows what it found and suggests settings that fit you, each with the reason and how sure it is: from your own history (plays compared on maps of the same difficulty, allowing for you improving) and from how you miss (e.g. overshooting -> lower sensitivity, late on fast jumps -> earlier notes). Apply one or all, Undo puts your old settings back. It only changes how the game feels (sensitivity, approach, parallax, FOV, fade, cursor scale, spin), never hitbox, hit window or mods",
	"oct22-2026-n": "- Touch indicator trail: smooth and much lighter (one tapered ribbon instead of hundreds of circles; only new points when your finger moves), so it no longer lags the game\n- Cursor trail on phones: drawn over the grid like the cursor (phones hid it behind the grid), and it no longer piles up while the cursor stands still\n- No Touch Delay: less delay. The cursor is put one frame ahead of your finger along the way it moves (back on the exact spot as soon as you stop), and iOS no longer holds the first touch back (also without the native helper)",
	"oct22-2026-o": "- Fixed: the game could crash on phones right after failing with auto retry on. Retrying now goes through the song loader like starting a song from the menu (the crash log also shows more of the song start now)\n- Crash logs only show after a crash: closing the app from the phone's app switcher no longer counts as one. New experimental setting (Settings > Replays & Misc > Experimental, off by default): Always show crash logs, which shows the last session's log at every start\n- Phones: Load Replay button next to Map Folders in the map list, to watch a replay (.sspre) from your replays folder or anywhere on the phone\n- VR fixed (it couldn't start: the menu and songs failed to load in VR). The menu screen, the controller pointer and clicking work, the pointer dot sits where you point (it was drawn off to the side), the sidebar stays open while you point at it, the map list scrolls with the controller, songs play with the controller ray as the cursor, and Sound Space Mode works in VR. If SteamVR isn't running, Start VR tells you instead of breaking the menu",
	"oct22-2026-p": "- VR: the game recenters to you. Resetting the boundary / Reset view on a Meta Quest (or SteamVR's reset) now puts the game at your eye height and in front of where you're facing: the menu screen straight ahead, the grid straight ahead in songs, whatever your real height. It also does this once when VR starts (it used to sit too low for most people)\n- VR: the crash log now shows each click and each map you open, to find the crash when clicking a map (send the crash log if it happens again)",
	"oct22-2026-q": "- VR recentering follows where you look: look down when you reset the boundary / view and the menu screen (or the grid in a song) moves down in front of you and tilts to face you; look up and it goes up. It stays that way between the menu and songs\n- VR: recenter any time with A / X, and smaller view resets are noticed too\n- Crash reports now include the game engine's own error messages from the session that crashed (send them when it happens: they show what broke)\n- The engine log is now also kept on phones",
	"oct22-2026-r": "- NEW: Meta Quest app (chromia-quest.apk). Sideload it (SideQuest or adb install) and Chromia runs on the headset by itself, no PC: it starts straight in VR, with the controller as the pointer and cursor. It updates itself: new versions download when it starts and load the next time you open it\n- VR keyboard: a keyboard pops up on the VR menu screen whenever you select a text box (search, names, settings...). Point and pull the trigger to type; Shift for capitals and symbols, Done to close it. Also in PC VR\n- VR: boxes and messages (update boxes, confirmations, the file picker, notifications, crash reports) now show on the VR menu screen; you couldn't see them in the headset before\n- VR: the controller buttons work from either controller",
	"oct22-2026-s": "- NEW: Meta Horizon Store version (chromia-quest-store.apk), ready to upload to the store: it lists the headsets it runs on (Quest 2, Pro, 3, 3S), runs in landscape, needs Android 10+, asks for no storage permissions and leaves updates to the store\n- The sideload Quest app gets the same fixes",
	"oct23-2026-b": "- The Update Log shows the notes of the last few versions again",
	"oct28-2026-b": "- iPhone: removed the likely cause of a crash when starting a second song: the faster loading from the last update reused parts of the previous song. Scenes are loaded fresh again; in VR only their textures, meshes and sounds are kept, so VR songs still start quickly\n- Crash reports only show after a real crash: restarting for an update (and old installs moving to Chromia) no longer counts as one\n- Phones and web: the Export map data button is hidden (it needs a desktop file dialog); this also removes an error at every menu load on iPhone",
	"oct28-2026-c": "- Spectating shows the player's own settings: their camera (spin, parallax, FOV), approach rate, note colors and mesh, cursor, HUD and background. Your settings are never changed and come back when you leave\n- Switch between their settings and yours with the button at the top left or Tab (in VR: the trigger)\n- In VR your own camera is kept; someone playing in VR is shown with a still camera\n- Smoother spectating: the cursor, notes and music follow the player's map time, notes are hit by their cursor, the music plays when you join late, and spin follows their cursor\n- You only spectate players still playing (not someone who finished, joined late or is spectating)",
	"oct28-2026-d": "- Spectating is smooth: notes and music move at an even speed (playback runs on a steady clock instead of chasing each message), the cursor follows a curve instead of straight lines, and you get up to 60 positions a second instead of 30\n- About a tenth of a second behind the player instead of a third",
	"oct29-2026-f": "- Tester accounts: signed in with a tester Discord account, Chromia always updates to the newest test build on every device, without asking",
	"oct29-2026-d": "- NEW: Spectate tab (the eye on the left): everyone online in a grid, what map they are playing, for how long, on what (PC, VR, Quest, phone, browser), and if they are in a lobby. Press Spectate to watch anyone who is playing, in a lobby or not. You see it with their settings (Tab switches to yours); hold the give up key or press Stop watching to go back. If you don't have their map, it is sent to you\n- NEW: Settings > Online > Allow Spectators. Off: nobody gets a Spectate button for you, and nobody can watch you\n- You see a message when someone starts watching you\n- Needs the Savia server 2.1 update; with an older server the tab says so and everything else works as before",
	"oct29-2026-c": "- iPhone: a likely fix for the crash when starting a second song with the Custom Background. Its sky used to be drawn and copied back from the graphics chip at the start of every song; now it is made once, saved, and loaded from then on (made again only when you change the picture or its color)\n- Phones: the Custom Background sky is smaller (2048x1024) with lighter sky lighting, so songs start with less work and use less memory",
	"oct29-2026-b": "- Chromia Upgrade Tree: 10,000 features to find, kept for good (prestige doesn't take them). New Feature upgrades (pink) find one each, and a reset of prestige layer N finds N. Open Features (top right) to see them all\n- New things features unlock: auto-clicks, critical clicks, click combos, golden upgrades (x5), offline earnings, lucky prestiges (double points), auto-buying, extra branches, plus boosts to coins, clicks, prices and every prestige layer\n- Zoom out as far as you like (scroll, pinch, or hold the - / + buttons). Far out the upgrades turn into dots so you can see the whole tree",
	"oct29-2026-a": "- The secret upgrade tree is now the Chromia Upgrade Tree, paid for with chrome coins\n- NEW: 100 prestige layers (Polish, Shine, Gleam ... Omega, Chromia). Prestige (top right) resets the tree for points that multiply your chrome coins and the layers below, and each layer has its own perk (faster coins, stronger clicks, cheaper upgrades, coins to start with, auto-buying, more branches and more)\n- Chrome coins never run out of room: amounts can grow forever (1.00e5000 and beyond). Before, they broke past about 1e308 into nan / inf\n- Trees that broke that way load again and keep going",
	"oct28-2026-f": "- NEW (VR): lock the play area: press the recenter button 5 times quickly. While it is locked nothing moves where the menu and the grid are (holding the recenter button or a view reset on the headset do nothing), and it stays the same after you quit and open the game again. 5 quick presses again unlock it. Also in Settings > VR > Play area",
	"oct28-2026-e": "- Spectating someone in VR shows their hands and pointer beam (in their beam color), ending on their cursor\n- With their settings on, you see the song from their headset: the camera is their head\n- If you spectate in VR yourself, you see their hands and beam next to you (your own view and beam stay yours)",
	"oct28-2026-a": "- VR: the black pillars in the menu are gone (they got in the way of your view)\n- NEW (VR): Settings > VR > Menu environment: what is around you in the menu. Classic (the old room), five new places: Deep Space (stars, a nebula and a ringed planet), Synthwave (a neon grid running to a striped sun and purple mountains), Sunset Ocean (a wooden dock over sparkling waves), Pastel Clouds (a soft sky with floating clouds) and Neon City (a rooftop among glowing towers and flying lights). Or pick any background from the background list, your own custom ones too\n- VR: songs start much faster: the song scene is loaded once when the VR menu loads and kept, and backgrounds stay loaded, so the next song skips loading them again. Going back to the menu is faster too\n- PC VR: removed a likely cause of the crash when starting a song: in VR everything now loads on the main thread, like on the Meta Quest (loading on a second thread while the headset draws can crash Godot 3). If it still crashes, send the crash report from Settings > Crash Reports",
	"oct27-2026-m": "- Transfer settings page: much less text, shorter messages",
	"oct27-2026-l": "- Background Editor: much less text, just the controls",
	"oct27-2026-k": "- Old Savia installs on Windows now install Chromia next to themselves and open it: same account, maps and settings",
	"oct27-2026-j": "- Settings Generator is much less wordy: a short intro, and its findings and suggestions get straight to the point",
	"oct27-2026-i": "- XP and SP now stay with your Discord account: signing in with a different Discord account switches to that account's own stats (or a fresh account) instead of renaming the account you were on\n- Signing out moves this device to a fresh account, so your stats stay yours",
	"oct27-2026-h": "- Fixed the menu music: it stops again when you turn it off in Settings, and a map preview (Play Music, or auto preview) pauses it. It carries on from the same spot afterwards instead of skipping to another song",
	"oct27-2026-g": "- VR: with Settings > VR > Pointer > Lock the pointer to the grid on, there are now two beams in songs, like Roblox Rhythia VR: the normal one goes to your cursor and stays on the grid, and a thin blue one shows where your controller really points, past the edges of the grid too",
	"oct27-2026-f": "- Profiles (in the game and on the website) show when a player was last online again, or Online now\n- The server behind Savia was rebuilt: safer sign-in, fairer ranked scoring, faster leaderboards, and no lost data if it crashes",
	"oct27-2026-e": "- NEW: the menu music is now 7 Hodgy Beats songs played in a random order: Change It Up, Alright, April Fools, Blame It, Claustroflowbic, Cudda Been and Memorex Cds. When one ends the next starts, every song plays once before any repeats, and the same song never plays twice in a row. All of them are as loud as the old menu song\n- A custom menu song (menu.ogg / .mp3 / .wav in the game folder) still replaces them and loops",
	"oct27-2026-d": "- NEW: Sign out of Discord: a Sign out button on the Profile page, in the multiplayer panel (where Connect Discord was) and in Settings (it was called Unlink Discord). If the server can not be reached it says so instead of getting stuck\n- NEW (VR): Settings > VR > Pointer > Lock the pointer to the grid in songs (off by default): the beam ends on the cursor and never goes past the edges of the grid",
	"oct27-2026-c": "- Meta Quest: the release build retries the Android tools download (it failed once and oct27-2026-a came out without the Quest app; oct27-2026-b and later have it)",
	"oct27-2026-b": "- VR: Connect Discord no longer shows a QR code (a phone cannot see inside the headset, sorry). On the Meta Quest it shows the steps and an Open Discord login button: the headset browser opens over the game, log in and press Authorize, then come back to Chromia and it links by itself. On PC VR / Link the page opens on your computer",
	"oct27-2026-a": "- FIX (VR): Connect Discord works in the headset: it shows a QR code on the menu screen, scan it with your phone and log in there, and the game links by itself (it waits up to 10 minutes). On the Meta Quest there is also a button to open the page in the headset browser, and the game checks again as soon as you come back; on PC VR / Link the page opens on the computer too\n- NEW (VR): Settings > VR > Pointer: beam thickness, color (and see-through-ness), and a rainbow pointer\n- Crash reports are more useful: the background star rater no longer writes a line per map (it pushed out what happened before a crash)\n- Removed old unused analytics keys from the game code",
	"oct26-2026-f": "- VR: the Furry paws are now cartoon paws: no fuzz, clean cel-shaded cream with a bold outline, round toe bumps, and glossy pink toe beans and main pad with darker rims. They are also much lighter for the headset to draw (4 draws per hand instead of 6)",
	"oct26-2026-e": "- FIX (VR, Meta Quest): the game crashed as soon as VR started (in oct26-2026-d): the foveated rendering setting was handed to the headset the wrong way. It is set correctly now, a moment after VR starts\n- VR: the Furry paws are cuter and look like real paws: one soft plush mitten with four toe bumps melting into it (no more stuck-together balls), shorter softer fur, a slimmer cuff, bigger toe beans and main pad on the palm, the back of the paw up so you see the toes, and the beam starts at the toes",
	"oct26-2026-d": "- VR performance: Meta Quest foveated rendering is on (Settings > VR > Graphics: Off / Low / Medium / High, Medium by default): the edges of each eye are drawn at lower resolution, where the lenses blur them anyway\n- VR performance: glow (bloom) is off on the Quest unless you turn it on (it is a full-screen effect drawn for each eye); on PC VR it stays, in its cheaper form. SSAO, screen reflections and depth of field are always off in VR\n- VR performance: the menu screen is redrawn every frame only while you use it, and every other frame otherwise; the menu pillars are plain meshes; the song HUD panels no longer use 4x multisampling or a 3D pass\n- NEW (VR): Settings > VR > Graphics: refresh rate (72 / 80 / 90 / 120 Hz on the Quest), render resolution (applies the next time VR starts), glow, and Simple background in songs (the plain VOID background, the fastest)\n- VR hitboxes work like on PC: the cursor goes exactly where the beam meets the grid, worked out from the controller each frame (it used to be a frame late), with the same edge limits as PC. The grid and notes no longer slide with the PC parallax settings. VR replays now record the cursor\n- NEW (VR): Aim sensitivity (Settings > VR > In songs): how far the cursor moves for how far you turn the controller; the beam bends to end on the cursor\n- NEW (VR): Haptics: a short buzz on each hit and a stronger one on a miss, with a strength slider and a switch for misses\n- NEW (VR): Hands: pick Default, Furry paws (fluffy cream paws with pink toe beans) or Custom (your own vr_hand.obj in the user folder: the right hand in metres, controller at the middle, pointing along -Z)",
	"oct26-2026-c": "- VR: the map filters show on the menu screen again: broken / online / ranked, sorting (difficulty, name, stars, most played), the difficulty buttons and map folders. They were hidden in VR",
	"oct26-2026-b": "- VR: clicks on the menu screen land where you point. Before, every click landed further right and lower than the pointer, so the right and bottom of the menu could not be clicked at all\n- VR: the menu is laid out bigger (like a 1600x900 window), so all of it fits on the screen: every settings tab, the whole map list and its buttons\n- VR: resize the menu screen from the icon in its bottom right corner: point at it, hold the trigger and drag to make the screen bigger or smaller, or tap it for size buttons (screen size, and text and button size: smaller fits more). Also in Settings > VR\n- VR: the thumbstick scrolls settings pages and other lists while you point at them (it used to change the number box or slider under the pointer instead). Either hand's thumbstick works\n- VR: failing or restarting a map no longer recenters you (loading made it look like a boundary reset)\n- VR: hold the recenter button (A / X) for a second to recenter; a short press does nothing. Resetting the view on the headset still recenters right away\n- NEW (VR): Settings > VR > In songs > Grid distance: how far away the grid is where the notes come from (default 2.25 m). Closer fills more of your view, like a wider FOV\n- NEW: Settings > Transfer: move your settings and custom content (colorsets, meshes, cursors, sounds, borders, backgrounds, profiles, keybinds, VR settings) to another device with a code. Generate a code on one device, enter it on the other (same Wi-Fi, both with the game open). Or save it all to a file and load that. Maps, replays and scores stay. Your old settings are kept as the profile 'before transfer'\n- The background picker also works on the VR menu screen",
	"oct26-2026-a": "- The background picker (Settings) fits on every screen: it opens a scrollable grid with each background's picture and name, grouped into Chromia, Rhythia and Rhythia (Roblox). Before, the list ran off the bottom of the screen on phones\n- Drag to scroll; tap a background to pick it",
	"oct25-2026-a": "- NEW: 44 backgrounds from Roblox Rhythia (the 'Spaces' pack), under Rhythia (Roblox) in the background list:\n  Default, Halloween, Holo Dream, Vaporwave, Conspiracy, Inverted Conspiracy, Christmas, The Speaker, Valentines, Easter, Palm Trees, Skull, Pumpkin Kingdom, Tronic, Tri Tunnel, The Flower, Squircle, Squircle Vortex, Cubic, Rift, Beyond Reality, Phantom Seas, World Cracks, Unity Tower, Summer, Hell, Cat Shades, Legacy, Shooting Stars, Torii, Calm Night, Arcade, Sound Invaders, Dojo, Heartscape, Admin Panel, Lucky, Cosmic Pyramid, and the Red / Green / Blue / Gray / Black / White screens\n- Each one has its original models, textures, skies, lighting, fog, water, particles and lights\n- Their animations work like in Roblox: things react to your hits in the note color (ghosts and bats, lightning on the ghost ship, flashing lamps, waves, shooting stars, invaders being shot down...), and some pulse with the music\n- The biggest ones (Phantom Seas, Easter, Rift, Christmas) are detailed scenes and need a decent graphics card",
	"oct24-2026-e": "- Maps that were left out of your map list now load:\n  - maps with the same map id as another map (e.g. another difficulty or a conversion) get their own id, so both show; only an exact copy of a map you already have is left out\n  - maps marked as needing mods (they load with a warning)\n  - maps in folders more than 5 levels deep (now 12)\n  - .SSPM files with a capitalised extension\n  - maps with a difficulty value Chromia did not know (they show as unknown instead of being hidden)\n  - files that could not be read once are tried again after each update\n- Any map file that still cannot be loaded gets a message, with the list and why in logs/map_report.txt (Settings > Open User Folder)",
	"oct24-2026-d": "- Settings Generator no longer pushes a setting higher and higher (or lower and lower) each time you press Generate\n- After you apply a suggestion it leaves that setting alone until you have played 3 maps with it, then compares it with what you had before\n- It looks at how your older settings went before suggesting anything: no going further in a direction where you already did worse, and it only keeps going if your last step there really helped (it tells you why when it holds back)\n- \"Try this\" ideas follow the same rule, with an even higher bar",
	"oct24-2026-c": "- Settings Generator: fixed \"Not enough plays with your settings now (0 plays and 0 notes)\" showing when it had plenty of plays\n- Small tweaks no longer reset it: plays within about 10% of your settings count as the same settings\n- A history note (\"no clear difference yet\") no longer switches off the checks on how you play now, so it gives more real suggestions\n- New: skipping or leaving notes in quick runs more than elsewhere -> a higher approach rate (notes further apart)\n- Distance advice needs to see that you are really late on notes that showed up late\n- \"Try this\" ideas only for values you have not really played yet (tiny tweaks do not count), in the direction your misses point, then fade-in once those are tried\n- Faster Generate with lots of plays (it looks at your newest 150,000 notes)",
	"oct24-2026-b": "- Settings Generator fixed: it said \"0 notes\" and never suggested anything when you play with mods or half ghost on (those plays were left out). Mods are now ignored (only the speed counts), so all your plays count\n- New check: when almost all your misses are being late and notes are readable only briefly, it suggests more distance (or less fade-in)\n- Older plays count however you aimed, and the sensitivity check no longer reads them as all overshoots\n- The waiting message says how many plays and notes it has with your settings and how many more maps it needs",
	"oct24-2026-a": "- Settings Generator only says your settings fit when it really checked them: with too few plays on your current settings it now says so (and how many more it needs) instead of \"your settings already fit\"\n- Fixed misses being counted as \"just off\" when you never set off for the note (you were still on the note before, next to it). That gave wrong FOV / cursor size advice\n- Sensitivity advice only counts jumps you set off for in time (being late because you set off late is reading, not aim)\n- Plays remember if you played with a mouse, touch or VR, and only plays aimed the same way are compared. In VR it no longer suggests sensitivity, FOV, cursor or parallax (they don't apply)\n- \"Try this\" ideas are shown apart from real suggestions, and Apply all only applies the real ones",
	"oct23-2026-h": "- VR menu: a big screen curved around you (100 degrees of your view, 1.6 m away, every part just as far) instead of the small flat one, drawn sharper (1920x1080)\n- Scroll the map list and other lists with the thumbstick while you point at them\n- Settings > VR > Menu screen: size (50 to 150 degrees), distance (1 to 3 m) and curved or flat",
	"oct23-2026-g": "- Settings Generator suggests more than sensitivity, from how you play with your settings now (no need to have tried other values first):\n  - Fade-in: late on notes that appeared late while a long fade-in hides them -> less fade-in (same speed and spacing)\n  - Camera / grid parallax (touch): hitting outer notes on their inner side because the view moves with the cursor -> less parallax\n  - Cursor size: missing notes by a hair with a big cursor -> smaller; losing a tiny cursor -> bigger\n  - FOV (mouse): missing by a hair -> a lower FOV for a bigger grid on screen\n- Sensitivity advice no longer counts near misses as overshoots, or late misses on notes that showed up too late (those are about distance)\n- Up to 5 suggestions, and the \"try this for a few maps\" ones never clash with a real suggestion",
	"oct23-2026-f": "- Replays show the touch indicator: plays on phones now record your fingers (when you touch, lift and where you move), and watching the replay shows them with your touch indicator style, on computers too. Jumping around in the replay puts the fingers where they were then. Older replays have no finger data, and replays with it still open in older versions",
	"oct23-2026-e": "- Fixed a crash at the start of songs on iPhone with the Custom Background (often after failing and auto retrying): the background is now made into a still sky image once when the song starts, instead of redrawing a 4096x2048 picture every frame. It looks the same and runs much faster",
	"oct23-2026-d": "- Fixed the game closing as soon as it opened in oct23-2026-c (a typo in the update notes broke the game's main script)\n- Every release now starts the game and checks it reaches the menu before it is published",
	"oct23-2026-c": "- Settings Generator rebuilt: every tracked play now remembers the settings and mods it was played with, so advice is about the settings you really used on each map (old plays still count)\n- It compares your plays fairly, allowing for how hard each map is and for you getting better, and only suggests a change when the difference is clear (it says how sure it is)\n- New approach rate and distance advice: how long notes are on screen, your reaction time to new notes, late misses on notes that appeared too late, and leaving notes early in quick runs\n- If you just changed a setting it waits for a few maps before judging it\n- Better note tracking: tells apart late, overshot, left early for the next note, skipped and just off\n- Suggestions can change more than one setting at once and show a list of your plays by settings",
	"oct23-2026-a": "- NEW (VR, Meta Quest app and PC VR): Settings > VR\n  - Controller grip: change the pointer's tilt, turn and roll and move it left / right, up / down and forward / back on your hand, so it points where feels natural. The beam moves as you change it; the left hand gets the mirror image. Reset grip puts it back\n  - Controller buttons: pick which button clicks, pauses, gives up, retries, recenters and switches hands (Trigger, Grip, A / X, B / Y, Thumbstick press or Menu, up to two each). Reset buttons puts them back",
	"oct22-2026-t": "- Privacy policy: iloverhythia.github.io/Chromia/privacy.html (what the game stores and sends, and how to have your online data removed)\n- Replays now store a hashed device ID instead of the raw one",
	"oct21-2026-o": "- Sound Space Mode no longer changes your camera (half-lock / spin, camera, HUD and grid parallax, faraway HUD)",
	"oct21-2026-n": "- Sound Space Mode also sets your display settings to classic Sound Space's while a song plays, and puts yours back after: its camera (Half-lock faraway, camera parallax 10, measured from a recording), FOV 75, no cursor trail, buffer cursor, spin, hit/miss/spawn effects, approach squares, note spin, glow, bloom or VHS, and all HUD parts on in their normal places. Your notes keep your own mesh and colors, and your settings are never saved with Sound Space's (even if the game closes during a song)",
	"oct21-2026-m": "- Sound Space Mode matches classic Sound Space more closely (measured from a recording): floor and ceiling grid fading into the dark, the time on the top bracket line with the progress line under it, the health line on the bottom bracket line, wider side panels with bigger text, the multiplier box filling clockwise from the top-right corner and flashing orange when you reach x8, the gray square cursor with a thin white edge, and gray hit points in a normal font. It no longer changes your note mesh (or your colors)",
	"oct21-2026-l": "- Sound Space Mode now looks like the classic Roblox Sound Space: a dark navy grid tunnel, corner brackets with the time and a thin progress line at the top and the green health line at the bottom, dark side panels in the pixel font (multiplier box that fills up, COMBO, accuracy; score, Misses, Notes), hollow square notes, the gray square cursor, and the points of each hit popping up under the grid",
	"oct21-2026-k": "- NEW (Settings > Replays & Misc > Experimental): Sound Space Mode. Songs look like the original Sound Space (from the SSLookalike skin): gray side panels with your hits and misses, a thin green health bar under the grid and a white progress bar over it, corner brackets around the grid, the gray square cursor, rounded notes, the Void background, a gray circle where you miss a note, and Sound Space's hit, miss and fail sounds. Your own settings stay as they are for when it's off",
	"oct21-2026-j": "- Map Browser: .rhm maps download now (most new maps on rhythia.com are .rhm; they failed with \"isn't a working map\"). They're converted and added to your maps like the others\n- Importing .rhm files works on every platform (it only worked on Windows: phones, Mac and Linux couldn't open them)",
	"oct21-2026-i": "- Map Editor: Detect From Notes (TIMING > OPEN BPM SETUP). Works out the BPM and offset from where the notes are, including tempo changes (each one becomes a timing point). Uses the selected notes, or the notes between Start and End (all of them when both are 0). Shows how many notes fit and other tempos that fit too; x2 and /2 change it, Apply adds the timing points (undo works)",
	"oct21-2026-h": "- iPad (and other squarer screens): the menus were cut off on the right (map filters, scroll buttons, settings tabs and buttons) next to the sidebar. Everything is a little smaller there now so it all fits",
	"oct21-2026-g": "- Phones: two new settings under Settings > Gameplay > Touch Indicator.\n- No Touch Delay: every finger movement is used as it comes instead of once per frame, and on iPhone the 0.15 s hold the game engine put on each new touch is gone.\n- 120 Hz: the game draws at your screen's highest refresh rate (120 Hz on ProMotion iPhones and iPads), for smoother movement and less delay; an FPS limit under 120 is lifted when you turn it on.\n- iPhone: both need this version's chromia-ios.ipa installed once (in-app updates can't add them)",
	"oct21-2026-f": "- iPhone: Phone files button in the file browser. It opens the phone's own file picker right inside Chromia (iCloud Drive, On My iPhone, Downloads and other apps' folders) instead of sending you to the Files app; the file you pick is copied into Chromia and opened. When saving, Save to phone lets you put the file anywhere on your phone. Needs this version's chromia-ios.ipa installed once (in-app updates can't add it)",
	"oct21-2026-e": "- Phones: a new file browser made for touch, instead of the tiny desktop one. Big rows you scroll with your finger, a Back button, the folder you're in shown as Chromia › maps › ..., file sizes, and big Open / Save / Cancel buttons. Tap a folder to go in, tap a file to select it and tap it again (or Open) to open it. Saving has the name box at the top so the keyboard doesn't cover it, and asks before replacing a file. Show all files lists files of every type. iPhone: Files app button at the top; Android: Places (Chromia, Downloads, phone storage)",
	"oct21-2026-d": "- Phones: the file picker's bottom buttons (Open / Save, Cancel, Open Files app) are much bigger and easier to tap",
	"oct21-2026-c": "- iOS: fixed auto-updates putting you back on an old version. A downloaded update was thrown away whenever one start didn't reach the menu (for example closing the app while it was loading or downloading), and the game went back to the version of the installed .ipa. Now only an update that fails to start 3 times in a row is removed, you're told when that happens, and that version isn't offered again\n- If you're on an old version now, open Chromia and accept the update once more",
	"oct21-2026-b": "- NEW: the Map Editor is now Sound Space Quantum Editor Plus, ported 1:1 into Chromia (in Chromia's own buttons and colors). The same screen: the track with the waveform, beat ticks, timing points and labels; the 3x3 grid with quantum snapping, approach squares, grid numbers / letters, the autoplay cursor and 3D Mode; the timeline with bookmarks; OPTIONS (numpad, separate click tools, jump on paste, pause on seek, old quantum divisor, extra objects), TIMING (export / SFX / music offsets, BPM SETUP with timing points, DETECT BPM, IMPORT INI, metronome, bookmarks), PATTERNS (flips, rotate, scale, stored nodes and bezier, paste options), PLAYTEST (your camera, note size, sensitivity, parallax, FOV, approach, hit window, play from start / here), SNAPPING, GRAPHICS and EXPORT (save, save as .txt + .ini, SSPM / Rhythia RHM / Rewrite PHXM export, replace audio ID, calculate SR). Windows: BPM Setup (add / update / delete / move points, paste osu! / ADOFAI / Clone Hero timings, BPM tapper, detect BPM), Bookmarks, BPM Tapper, Export. Extra objects (beats, mines, glides, lyrics, fevers, note easing), stored patterns on 0-9, undo / redo, copy / paste between maps, and all of SSQE's keybinds. LOAD MAP opens .txt (+ .ini), .sspm, .osu and .rhm maps. Phones get SSQE+'s touch buttons (undo, redo, select all, copy, cut, paste, delete, save). The auto mapper comes in a later update",
	"oct20-2026-x": "- NEW: Settings > Video & Audio > Menu Music Lyrics: how loud the singing is in the menu music (song previews and the menu song). At 0% it plays as an instrumental (works best on songs mixed in stereo; the bass is kept)",
	"oct20-2026-w": "- The app icon is the Chromia ring again, now with room around it so the rounded corners don't cut it off (and on iPhone it now really replaces the old icon: reinstall chromia-ios.ipa to see it)",
	"oct20-2026-v": "- NEW: picking files on Windows, Linux and macOS uses your computer's own file manager again. It used to get stuck on \"waiting for file dialog\" (it never opened); fixed, and the game leaves fullscreen while it's open so it can't hide behind the game\n- iPhone: the file browser has an \"Open Files app\" button that opens Chromia's folder in the Files app (On My iPhone > Chromia), to copy maps and pictures in\n- NEW: a new app icon",
	"oct20-2026-u": "- iPhone/phones: songs and menus now load on the main thread (loading on a second thread while the game runs is a known cause of random crashes on phones), aimed at the crash when playing the same map again\n- FIX: going back to the menu could clear a map's notes while the star rating was reading them on another thread\n- NEW: Settings > Crash Reports keeps the last 5 crash reports, to copy and send any time (also without internet at the moment of the crash)",
	"oct20-2026-t": "- NEW (iOS): automatic updates. When a new version is out, the game downloads it at startup; close Chromia completely and open it again to use it. (Install this version's chromia-ios.ipa once; after that it updates itself)\n- iPhone/phones: the song panel fits on screen (it was cut off at the bottom), including the space under the iPhone home bar\n- iPhone/phones: sharper graphics: the game draws at the screen's full resolution, and glow/HDR effects are on like on PC\n- iPhone/phones: the renderer runs on one thread (the multi-threaded one is experimental and was the likely cause of the crash when starting a song)",
	"oct20-2026-s": "- Crash reports now cover the first moments of a song in detail (each frame, the background in use, when the music starts), to find the iPhone crash when starting a song",
	"oct20-2026-r": "- NEW: crash reports. If Chromia closes unexpectedly, the next launch shows what it was doing last, with a Copy report button to send to the developer\n- FIX (phones): if holding Give Up ended a song while your finger was still down, Give Up stayed held into the next screen and song",
	"oct20-2026-q": "- FIX: on phones (iPhones especially) the song panel was cut off at the bottom and the cover slid under the sidebar. Phones now get the full 720-tall layout the menus are built for, scaled to the screen",
	"oct20-2026-p": "- FIX (the real one): opening your Profile after linking Discord closed the game. Players without an avatar on the leaderboard made the search for you hit an error; fixed\n- The same kind of mistake (reading an empty value from the server or a saved file) is fixed in 80+ other places: online lobbies, Discord login, the map browser, leaderboards and the editor",
	"oct20-2026-o": "- FIX: the Profile page could still close the game on iOS while loading the leaderboard. It now downloads on a background thread like every other part of the game\n- The Profile page's crash report is more detailed (drawing, connecting, reading the reply), in case anything is left",
	"oct20-2026-n": "- FIX: opening your Profile after linking Discord could close the game on iOS. Avatars are now always fetched as a small still PNG, and the round avatar is cut out of the picture itself instead of using a custom shader\n- If the Profile page ever closes the game again, the next launch says exactly which step it was on",
	"oct20-2026-m": "- FIX: iOS \"Menu failed to load\": the iOS engine can't play .webm videos, and the scripts that mention that video type couldn't even start there. They now check first, so the menu loads (on iOS, .webm backgrounds are skipped; .ogv still works)\n- The \"Menu failed to load\" screen now names the file that broke, and error screens say Chromia instead of Furria",
	"oct20-2026-l": "- FIX: iOS (and Android) got \"Menu failed to load\": a few textures were saved in a GPU format that only some devices read; they now load everywhere\n- Release downloads are now simply named chromia-windows.zip, chromia-linux.zip, chromia-macos.zip, chromia-android.apk, chromia-ios.ipa and chromia-web.zip",
	"oct20-2026-k": "- NEW: Chromia for Linux, macOS, Android and iOS! Every release now comes for Windows, Linux, macOS, Android, iOS and the browser\n- Linux updates itself like the Windows version; on macOS, Android and iOS, Check for Updates opens the download page\n- Android and iOS use the phone-friendly layout and touch controls",
	"oct20-2026-j": "- Phones and tablets (browser version): bigger UI that fits the screen, tap a sidebar icon to open it, drag to scroll lists, drag anywhere to move the cursor, tap the top-left to pause and hold the bottom-left to give up\n- Phones: the first tap goes fullscreen in landscape (where the browser allows it), and holding the phone upright shows a reminder to turn it\n- Browser version: an Import button for map files, the Fullscreen setting, and the on-screen keyboard for text boxes\n- Browser version: map lists now also load through a second copy (jsDelivr) if the first can't be reached",
	"oct20-2026-i": "- Browser version: the online map lists now load (from copies the browser is allowed to read)\n- Browser version: most online maps download straight from rhythia.com's archive; maps from hosts that block browsers say so instead of failing silently",
	"oct20-2026-h": "- NEW: Chromia in the browser! Every release now also comes as a web version (Chromia-<version>-web.zip, and on GitHub Pages)\n- In the browser, picking files opens your browser's file chooser and saving a file downloads it\n- Startup no longer depends on background threads (needed for the browser)",
	"oct19-2026-q": "- The level bar in the Profile tab no longer has a background",
	"oct19-2026-p": "- Levels and Prestige (like BeatLeader): earn experience from every play, even fails; level 100 lets you Prestige. See the bar in the Profile tab\n- Time played shown in the Profile tab, and how often/how long you played each map on the map screen\n- New map list sort: most played (Filters, under stars)\n- Experimental: Random Colorset - a random colorset every time you start a map (your own one comes back in the menu)",
	"oct19-2026-o": "- Colorset Maker: add as many colors as you want (they wrap into rows)\n- Mesh Builder: give meshes a name, save as many as you want (New mesh), edit any saved one (Edit on its card in the Meshes tab) and delete them\n- Meshes tab: Rename any other mesh\n- Custom BG Color (World & Cursor): a solid color for the Custom Background world, or a tint over your image",
	"oct19-2026-n": "- Fixed starting a map freezing (Not Responding) while star ratings were being worked out in the background: maps now only wait if that exact map is being read, and giant maps (100k+ notes) are no longer star-rated\n- Fixed the Modifiers block being off-center / overlapping Best Attempt when the game first opens",
	"oct19-2026-m": "- The Update Log shows the notes for the last few updates again",
	"oct19-2026-l": "- Big bug sweep:\n- Settings changed right before quitting are saved again (they were lost on Windows)\n- Fixed hangs: broken map files at song start, bad values in settings.json at startup, cut-off replay files, short replays, the map list staying empty after a song with the server down\n- Star ratings are 10-50x faster on big/spam maps, and colorsets load in a blink instead of seconds\n- Online maps no longer disappear after Reload Content\n- Music stays in sync after unpausing when you use a music offset\n- Hit/miss effects in 360 mode show at the right spot; Exponential hit FOV no longer goes crazy\n- Replays: pause works with one press; failed replay files no longer spam errors\n- Random map no longer scrolls back to the last clicked map; menu loads faster (stats aren't rebuilt every time)\n- Meshes tab: imports from the meshes folder aren't deleted, .OBJ files load, builder picture updates; Max FPS mode really removes the cap\n- Lobby: no more stuck Connecting/Uploading, notes read safely when a match starts\n- Lots of smaller fixes",
	"oct19-2026-k": "- Meshes tab: the Favorite tab is now the Mesh Builder, and starred meshes are shown first in the list\n- Long mesh names end in ... instead of being cut off on both sides",
	"oct19-2026-j": "- New Meshes tab (replaces the Note Builder tab): every note mesh as a 3D picture, search, favorites, click to use one\n- Build opens the Note Builder right inside the Meshes tab\n- Import .obj meshes from the Meshes tab\n- Custom .obj meshes without a .mtl file now actually load in game (they used to fall back to Rounded), and meshes exported facing the wrong way are no longer invisible",
	"oct19-2026-i": "- Faster map loading: custom images (background, note, cursor...) are only decoded once instead of every song, and colorsets are no longer re-read every time a map starts\n- Hit/miss effects are stored as CPU particles (no more GPU particle shader being built and thrown away at every song start, which could crash)\n- The log shows how long each step of starting a map takes",
	"oct19-2026-h": "- Fixed lag while playing with Rainbow HUD + Attach Timer to Grid (an error every frame)\n- Loading a map no longer writes hundreds of colorset lines to the log",
	"oct19-2026-g": "- Fixed maps taking forever to load: starting a map waited for a background star rating to finish (minutes on huge maps). Star ratings no longer hold anything up",
	"oct19-2026-f": "- Fixed a crash when starting a map: a hidden leftover debug screen in the HUD loaded the song a second time and read its notes while the star rater could be reading them too (it is gone now, and also stops wasting FPS)\n- Star ratings pause as soon as a map starts loading\n- The log now shows every step of starting a map, so any remaining crash can be pinned down",
	"oct19-2026-e": "- Clicking a map no longer freezes/crashes the game while its star rating is worked out: it now happens in the background (the stars show as ... for a moment)\n- Maps whose star rating crashed the game are never rated again\n- The game log (godot.log) is now written right away, so crash logs show what happened",
	"oct19-2026-d": "- Fixed the game crashing while loading in (online maps were added to the map list from a background thread)\n- Online maps load much faster at startup\n- Hit/miss effects use CPU particles (GPU particles crash some graphics drivers)\n- Experimental: Realistic Autoplay (autoplay moves like a person)\n- Bigger Start button and score History\n- Stats tab matches the rest of the Profile panel\n- Fixed the Chromia logo being cut off",
	"oct19-2026-a": "- Fixed crashes/hangs when quitting the game (also when quitting during loading)\n- Fixed crashes from clicking Random Map or the sidebar very fast\n- Fixed a crash when star ratings were being calculated for a map you selected\n- Song previews wait until you stop on a map, so fast clicking stays smooth",
	"oct18-2026-z": "- Added Waves Classic: the earlier Waves background with the map cover in the sky",
	"oct18-2026-y": "- Official Chromia logo for the game icon\n- Discord status shows the Chromia logo",
	"oct18-2026-x": "- Furria is now Chromia! New name and logo\n- All 12 Rhythia backgrounds rebuilt from Rhythia's original files\n- New Hard Mode mod: smaller notes with a smaller hitbox\n- New Flashlight mod: only a circle around your cursor is visible\n- Strobe and Chaos no longer speed up with the speed mod",
	"oct18-2026-w": "- Better FPS in-game: hidden HUD panels aren't redrawn, the timer only redraws when it changes, faster note updates",
	"oct18-2026-v": "- Each map shows its RP (for the speed you picked) and your best RP on it",
	"oct18-2026-u": "- Star ratings now use the exact SSQE+ / Rhythia formula (all maps get re-rated once)",
	"oct18-2026-t": "- New offline RP (Rhythia Points): earned from passes, works while servers are down\n- RP total and your top 10 RP plays in the Profile tab",
	"oct18-2026-s": "- Map folders show up as filters under stars\n- The Grid background has its own preview picture",
	"oct18-2026-r": "- Map list scrolling is back to how it was\n- Modifier checkboxes sit between the slowest and fastest speed buttons",
	"oct18-2026-q": "- Smooth map list scrolling at the top and bottom of the list\n- Modifier checkboxes line up with the speed buttons",
	"oct18-2026-p": "- Fixed scrolling getting stuck near the top or bottom of the map list\n- Every modifier row is centered under the title",
	"oct18-2026-o": "- Modifiers are properly centered under the title",
	"oct18-2026-n": "- Fixed the map list leaving a gap at the bottom with short lists\n- Modifiers are now centered",
	"oct18-2026-m": "- New <<<< speed modifier (0.69x)\n- Map list no longer leaves a big empty gap above the first map",
	"oct18-2026-l": "- Rank Map button moved to the top bar, left of Search (only shows while a map is open)\n- New Check for Updates button at the top of Settings",
}

func _notify_latest_update(current_ver: String):
	var notes = String(VERSION_NOTES.get(current_ver, ""))
	if notes == "":
		return
	Globals.notify(
		Globals.NOTIFY_INFO,
		notes,
		"What's New in " + current_ver,
		15
	)

func get_update_log_text() -> String:
	return "\n\n".join(update_log_entries())

# every version's notes, newest first (the Update Log shows them a few at a time)
func update_log_entries() -> Array:
	var entries = []
	for i in range(VERSION_SEQUENCE.size() - 1, -1, -1):
		var v = VERSION_SEQUENCE[i]
		if VERSION_NOTES.has(v):
			entries.append("[%s]\n%s" % [v, VERSION_NOTES[v]])
	entries.append("[Legacy Updates]\n" + VERSION_NOTES["LEGACY"])
	return entries


signal mods_changed
signal speed_mod_changed
signal selected_song_changed
signal selected_space_changed
signal selected_colorset_changed
signal selected_mesh_changed
signal selected_hit_sound_changed
signal selected_miss_sound_changed
signal selected_hit_effect_changed
signal selected_miss_effect_changed
signal init_stage_reached
signal init_stage_num
signal vr_status_checked
signal map_list_ready
signal local_maps_loaded
signal volume_changed
signal favorite_songs_changed
signal menu_music_state_changed
signal download_start
signal download_done



var user_pack_dir: String = Globals.p("user://packs")
var user_mod_dir: String = Globals.p("user://mods")
var user_vmap_dir: String = Globals.p("user://vmaps")
var user_map_dir: String = Globals.p("user://maps")
# (Chromia's own folder: Rhythia Nightly shares the user folder, and opening it
# threw away Chromia's bests)
var user_best_dir: String = Globals.p("user://chromia/bests")
var user_colorset_dir: String = Globals.p("user://colorsets")
var user_friend_dir: String = Globals.p("user://friend")
var user_mesh_dir: String = Globals.p("user://meshes")
var user_profiles_dir: String = Globals.p("user://profiles")


var installed_dlc: Array = ["ssp_basegame"]
var installed_mods: Array = []
var installed_packs: Array = []


var registry_colorset: Registry
var registry_song: Registry
var registry_world: Registry
# Chromia backgrounds that were replaced (Nov 27): whoever had one picked gets the new one in its place
const RETIRED_WORLDS := {
	"chromia_contours": "chromia_nebula", "chromia_lilac_orbit": "chromia_crystal_cave",
	"chromia_aurora": "chromia_deep_sea", "chromia_pulse_floor": "chromia_molten_core",
}
var registry_mesh: Registry
var registry_effect: Registry
var registry_hit_sound: Registry
var registry_miss_sound: Registry
var registry_border: Registry

var selected_space: BackgroundWorld
var selected_colorset: ColorSet
var favorite_colorsets: Array = [] # colorset ids, shown first in the colorset picker
var favorite_meshes: Array = [] # note mesh ids starred in the Meshes tab
# Custom Background world: solid color without an image, tint with one (white = no change)
var custombg_color: Color = Color(1, 1, 1)
var selected_song: Song
var selected_mesh: NoteMesh
var selected_hit_sound: NamedSound
var selected_miss_sound: NamedSound
var selected_hit_effect: NoteEffect
var selected_miss_effect: NoteEffect
var selected_border: Border
var border_color: Color = Color(1, 1, 1, 0.588235)
signal hit_sounds_changed
signal miss_sounds_changed
signal selected_border_changed
signal borders_changed

func select_colorset(set: ColorSet):
	if set:
		selected_colorset = set
		emit_signal("selected_colorset_changed", set)
func select_hit_sound(snd: NamedSound):
	if snd:
		selected_hit_sound = snd
		refresh_active_sound_streams()
		emit_signal("selected_hit_sound_changed", snd)
func select_miss_sound(snd: NamedSound):
	if snd:
		selected_miss_sound = snd
		refresh_active_sound_streams()
		emit_signal("selected_miss_sound_changed", snd)
func select_hit_effect(effect: NoteEffect):
	if effect:
		selected_hit_effect = effect
		emit_signal("selected_hit_effect_changed", effect)
func select_miss_effect(effect: NoteEffect):
	if effect:
		selected_miss_effect = effect
		emit_signal("selected_miss_effect_changed", effect)
func select_world(world: BackgroundWorld):
	if world:
		selected_space = world
		emit_signal("selected_space_changed", world)
func select_mesh(mesh: NoteMesh):
	if mesh == null:
		return # never leave the game without a note mesh
	selected_mesh = mesh
	emit_signal("selected_mesh_changed", mesh)
func select_border(b: Border):
	if b:
		selected_border = b
		emit_signal("selected_border_changed", b)
func select_song(song: Song):
	if song == null:
		return
	if song.has_meta("xmas_stub"):
		# (a Christmas day that has no map to play yet: v3MapList.gd _xmas_stub says why)
		Globals.notify(Globals.NOTIFY_INFO, String(song.get_meta("xmas_stub")), "Christmas maps")
		return
	if song.is_online:
		emit_signal("download_start")
		get_tree().paused = true

		print("[Online Map] Starting download")
		var id: String = Online.download_map(song)

		print("[Online Map] Waiting for download to finish")
		var result: Dictionary = yield(Online, "map_downloaded")
		while result.id != id:
			print("[Online Map] Wrong download: %s != %s" % [result.id, id])
			result = yield(Online, "map_downloaded")
		print("[Online Map] Download finished")

		get_tree().paused = false
		if result.success:
			emit_signal("download_done")
			selected_song = song
			emit_signal("selected_song_changed", song)
		elif result.error == "010-100":
			emit_signal("download_done")
		else:
			Globals.confirm_prompt.s_alert.play()
			var err_text: String = str(result.error)
			var options := [{text = "OK"}]
			if Online.is_embedded():
				options.append({text = "Open full version"})
			Globals.confirm_prompt.open(
				("Failed to download map.\n%s" if err_text.length() > 24 else "Failed to download map.\nError code: %s") % err_text,
				"Error",
				options
			)
			var picked = yield(Globals.confirm_prompt, "option_selected")
			if picked == 1:
				OS.shell_open(Online.WEB_FULL_URL)
			Globals.confirm_prompt.s_back.play()
			Globals.confirm_prompt.close()
			yield(Globals.confirm_prompt, "done_closing")
			emit_signal("download_done")
	else:
		selected_song = song
		emit_signal("selected_song_changed", song)



var just_ended_song: bool = false
var song_end_type: int = Globals.END_FAIL
var song_end_misses: int
var song_end_hits: int
var song_end_total_notes: int
var song_end_position: float
var song_end_pause_count: int
var song_end_accuracy_str: String
var song_end_time_str: String
var song_end_length: float
var song_end_combo: int

var replay: Replay
var replay_path: String = ""
var last_replay_path: String = "" # the replay file just watched (menuload.gd)
var was_replay: bool = false
var replaying: bool = false
# Save video, one frame at a time (RenderCapture.gd): the song moves exactly
# 1 / render_fps of a second each frame (NoteManager), 0 = normal play.
var render_fps: int = 0
var render_step_ok: bool = true # the last frame was drawn (and kept): the song may move on


var load_target_frame_time: float = 1.0 / 40.0

const STAR_CACHE_FILE = "user://caches/star_ratings.json"
const STAR_CACHE_VERSION = 3
const STAR_CURRENT_FILE = "user://caches/star_rating_current.txt"
var _star_progress: int = 0
var _star_total: int = 0
var _star_done: bool = true
var _star_paused: bool = false # set while playing so gameplay isn't slowed
var _star_thread: Thread
var _star_cache: Dictionary = {}
signal star_ratings_updated

# Rates maps one by one in the background after the menu is open.
# Progress is saved every 100 maps, and the map being rated is written to a
# marker file first: if the game ever crashes on a map, that map is skipped
# on the next launch instead of crashing again.
func _star_rating_worker(songs: Array):
	var f := File.new()
	for i in range(songs.size()):
		while (_star_paused or in_map) and not _star_quit:
			OS.delay_msec(200)
		if _star_quit:
			break
		var song = songs[i]
		var id := String(song.id)
		if f.open(Globals.p(STAR_CURRENT_FILE), File.WRITE) == OK:
			f.store_string(id)
			f.close()
		# (only maps that take a while are logged, and progress every 200 maps:
		# a line per map filled the crash report and pushed out what happened)
		var t0 := OS.get_ticks_msec()
		_rate_one(song)
		var took: int = OS.get_ticks_msec() - t0
		if took > 250:
			trail("star rated %s (%d ms)" % [id, took])
		if (i + 1) % 200 == 0:
			trail("star rating: %d / %d maps" % [i + 1, songs.size()])
		_star_cache[id] = [song._star_rating, _star_cache_key(song)]
		_star_progress = i + 1
		if _star_progress % 100 == 0:
			_save_star_cache(_star_cache)
	_save_star_cache(_star_cache)
	Directory.new().remove(Globals.p(STAR_CURRENT_FILE))
	_star_done = true
	call_deferred("_star_rating_finished")

var _star_quit: bool = false

# Kept separate so a bad map only aborts this call, not the whole loop.
func _rate_one(song):
	song.get_star_rating()

func _star_rating_finished():
	# _star_done: not a newer rater (started by Reload Content) that is still running
	if _star_done and _star_thread and _star_thread.is_active():
		_star_thread.wait_to_finish()
		_star_thread = null
	print("[stars] rated %d maps" % _star_progress)
	emit_signal("star_ratings_updated")

var _thumb_running: bool = false
var _quitting: bool = false
var star_mutex := Mutex.new() # (old global lock, no longer used for note reads)

# Per-map note lock: two threads must never read the SAME map's notes at once,
# but reading different maps is fine. The old single lock made starting a song
# wait for whatever map the background star rater was reading (minutes for a
# 750k-note map). Now a song start only waits if the rater is on that same map.
var _notes_busy := {}
var _notes_busy_mutex := Mutex.new()
# A lock that was never given back (its holder stopped on an error half-way)
# used to be waited for without end: on the main thread that is a frozen game.
# After NOTES_LOCK_WAIT_MS it is taken over.
const NOTES_LOCK_WAIT_MS := 15000
func lock_song_notes(song):
	if song == null:
		return
	var t0 := OS.get_ticks_msec()
	var told := false
	while true:
		_notes_busy_mutex.lock()
		if not _notes_busy.has(song) or OS.get_ticks_msec() - t0 > NOTES_LOCK_WAIT_MS:
			var stale: bool = _notes_busy.has(song)
			_notes_busy[song] = true
			_notes_busy_mutex.unlock()
			if stale:
				trail("notes of %s: waited %d s for whoever was reading them, going on without" % [String(song.id), NOTES_LOCK_WAIT_MS / 1000])
			if told:
				doing("")
			return
		_notes_busy_mutex.unlock()
		if not told:
			told = true
			doing("waiting for the notes of %s (another job is reading them)" % String(song.id))
		OS.delay_msec(2)
# The same without waiting (the song loader asks every frame, so the screen
# keeps moving and says what it waits for): true when taken. take_over: take
# it even though someone holds it (they've had NOTES_LOCK_WAIT_MS).
func try_lock_song_notes(song, take_over: bool = false) -> bool:
	if song == null:
		return true
	_notes_busy_mutex.lock()
	var held: bool = _notes_busy.has(song)
	if held and not take_over:
		_notes_busy_mutex.unlock()
		return false
	_notes_busy[song] = true
	_notes_busy_mutex.unlock()
	if held:
		trail("notes of %s: waited %d s for whoever was reading them, going on without" % [String(song.id), NOTES_LOCK_WAIT_MS / 1000])
	return true
func unlock_song_notes(song):
	if song == null:
		return
	_notes_busy_mutex.lock()
	_notes_busy.erase(song)
	_notes_busy_mutex.unlock()

# Maps with this many notes or more aren't star-rated (reading/rating them takes minutes).
const STAR_MAX_NOTES = 100000

# Song start timing for the log: "[start +123ms] step". Reset when a song starts loading.
var _start_t0: int = 0

# VR: the files a scene is built from that never change (textures, meshes,
# fonts, sounds, shaders) stay in memory once loaded, so the next song or menu
# doesn't read and decode them again. The scenes themselves are loaded fresh
# every time: keeping a loaded scene and building it again (oct28-2026-a)
# reused the parts the last song had changed, and crashed iPhones.
var _dep_cache := {} # file -> Resource
var _dep_walked := {} # scene path -> true
var _dep_groups := {} # group -> [scene path, [files]]: a group keeps one scene's files
const DEP_KEEP_MAX := 600
# group: "" keeps them for good (the song scene, the menu); "world" keeps only
# the last background's files (backgrounds can be big)
func keep_deps(path: String, group: String = ""):
	if not vr or not path.begins_with("res://") or _dep_walked.has(path):
		return
	if group != "" and _dep_groups.has(group):
		var old: Array = _dep_groups[group]
		_dep_walked.erase(old[0])
		for f in old[1]:
			_dep_cache.erase(f)
	var added := []
	_dep_walked[path] = true
	var todo := [path]
	var seen := {}
	while not todo.empty() and _dep_cache.size() < DEP_KEEP_MAX:
		var p: String = todo.pop_back()
		if seen.has(p):
			continue
		seen[p] = true
		for d in ResourceLoader.get_dependencies(p):
			var dp: String = String(d).split("::")[0]
			if not dp.begins_with("res://") or seen.has(dp):
				continue
			var ext := dp.get_extension().to_lower()
			if ext in ["tscn", "scn"]:
				todo.append(dp) # (a scene inside: its files, not the scene)
				continue
			if ext in ["gd", "gdns", "gdnlib", "tres", "res"]:
				continue # scripts are kept anyway; .tres can be materials scripts change
			if _dep_cache.has(dp) or not ResourceLoader.has_cached(dp):
				continue # only what this load has just read: no extra loading
			var r = ResourceLoader.load(dp)
			if r is Texture or r is Mesh or r is Font or r is DynamicFontData or r is AudioStream or r is Shader:
				_dep_cache[dp] = r
				added.append(dp)
	if group != "":
		_dep_groups[group] = [path, added]

func start_log(msg: String, reset: bool = false):
	if reset or _start_t0 == 0:
		_start_t0 = OS.get_ticks_msec()
	print("[start +%dms] %s" % [OS.get_ticks_msec() - _start_t0, msg])
	trail("song start +%dms: %s" % [OS.get_ticks_msec() - _start_t0, msg])

# Star rating for a map you click that isn't rated yet: worked out on its own
# thread so the menu never freezes (big maps take seconds in GDScript), then
# star_rating_ready is emitted. A marker file names the map while it's being
# rated; if the game dies there, that map is never rated again (see startup).
const STAR_CLICK_FILE = "user://caches/star_rating_click.txt"
signal star_rating_ready(song)
var _star_req_thread: Thread = null
var _star_req_pending = null

func request_star_rating(song):
	if song == null or _quitting or _star_paused or in_map or song.star_rating_known():
		return
	if song.is_online and (song.filePath == null or song.filePath == "" or not File.new().file_exists(song.filePath)):
		return
	if _star_req_thread != null:
		_star_req_pending = song
		return
	var f := File.new()
	if f.open(Globals.p(STAR_CLICK_FILE), File.WRITE) == OK:
		f.store_string(String(song.id))
		f.close()
	_star_req_thread = Thread.new()
	if not OS.can_use_threads() or _star_req_thread.start(self, "_star_req_worker", song, Thread.PRIORITY_LOW) != OK:
		_star_req_thread = null

func _star_req_worker(song):
	trail("star rating %s (clicked)" % String(song.id))
	_rate_one(song)
	trail("star rated %s (clicked)" % String(song.id))
	call_deferred("_star_req_done", song)

func _star_req_done(song):
	if _star_req_thread != null and _star_req_thread.is_active():
		doing("waiting for the picked map's star rating job to end")
		_star_req_thread.wait_to_finish()
		doing("")
	_star_req_thread = null
	Directory.new().remove(Globals.p(STAR_CLICK_FILE))
	if _quitting:
		return
	emit_signal("star_rating_ready", song)
	if _star_req_pending != null:
		var next = _star_req_pending
		_star_req_pending = null
		request_star_rating(next)

# Computers: switching to another window while the game holds the mouse (in a
# map) gives it back to Windows, and coming back takes it again from scratch.
# Godot doesn't re-take it by itself after the window was left (setting the
# same mode again does nothing), and remote desktop programs or games in the
# background could then leave the cursor stuck or gone.
var _focus_mouse_mode := -1
func _desktop_mouse() -> bool:
	return dev == "pc" and not vr and not OS.has_feature("JavaScript")

# A controller (or another device) plugged in or out: in the report, and in a
# map the mouse is taken again (Windows can let go of a held mouse when its
# devices change, and the cursor then stops moving or leaves the window).
# Cursor.gd goes back to the mouse when the controller it used is gone.
func _on_joy_connection(device: int, connected: bool):
	trail("controller %s: %s (%d)%s" % ["plugged in" if connected else "unplugged", Input.get_joy_name(device).left(40) if connected else "", device, ", in a map" if in_map else ""])
	if in_map and _desktop_mouse() and not vr:
		var mm := Input.get_mouse_mode()
		if mm == Input.MOUSE_MODE_CAPTURED or mm == Input.MOUSE_MODE_CONFINED:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
			Input.set_mouse_mode(mm)

func _restore_mouse_mode():
	var m := _focus_mouse_mode
	_focus_mouse_mode = -1
	# (only while still in the map, and nothing else changed the mouse meanwhile)
	if m == -1 or not in_map or Input.get_mouse_mode() != Input.MOUSE_MODE_VISIBLE:
		return
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	Input.set_mouse_mode(m)

func _notification(what):
	if what == MainLoop.NOTIFICATION_WM_FOCUS_OUT:
		_alt_down = false # (Alt-Tab: the game never sees Alt let go)
		if _desktop_mouse():
			trail("window lost focus")
			var mm := Input.get_mouse_mode()
			if in_map and (mm == Input.MOUSE_MODE_CAPTURED or mm == Input.MOUSE_MODE_CONFINED):
				_focus_mouse_mode = mm
				Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if what == MainLoop.NOTIFICATION_WM_FOCUS_IN and _tuned_once and dev == "mobile":
		# (iPhone: the engine starts its screen timer afresh when the app comes back)
		call_deferred("apply_mobile_tuning")
	if what == MainLoop.NOTIFICATION_WM_FOCUS_IN and _desktop_mouse():
		trail("window focused")
		if _focus_mouse_mode != -1:
			call_deferred("_restore_mouse_mode")
	if what == MainLoop.NOTIFICATION_WM_QUIT_REQUEST:
		quit_game()
	elif what == MainLoop.NOTIFICATION_APP_PAUSED:
		# phones: the app went to the background; the system may close it
		# from there without telling us, which isn't a crash
		trail("app paused (in background)")
		_set_session_state("paused")
		if _freeze_watch != null:
			_freeze_watch.hold(true)
	elif what == MainLoop.NOTIFICATION_APP_RESUMED:
		_set_session_state("running")
		trail("app resumed")
		if _freeze_watch != null:
			_freeze_watch.hold(false)
		# back from logging in to Discord in the browser: check right away
		if _discord_login_timer != null and not _discord_login_timer.is_stopped():
			call_deferred("_poll_discord_login")
	elif dev == "mobile" and what == MainLoop.NOTIFICATION_WM_FOCUS_OUT:
		# phones: the app switcher / swiping the app away. It can be closed
		# from there without going to the background first: not a crash
		trail("app lost focus")
		_set_session_state("paused")
		if _freeze_watch != null:
			_freeze_watch.hold(true)
	elif dev == "mobile" and what == MainLoop.NOTIFICATION_WM_FOCUS_IN:
		_set_session_state("running")
		trail("app focused")
		if _freeze_watch != null:
			_freeze_watch.hold(false)

# --- VR headset (OpenXR): the headset's own menu over the game --------------------
# A Meta Quest doesn't put the game in the background when its menu opens (no
# "app paused"), and "Quit" there ends the game without telling it: every such
# quit looked like a crash, with a report ending in the menu and "nothing was
# happening". The OpenXR plugin says when the game loses and gets back the
# headset's focus (signals on ARVRServer): while it isn't in focus an ending is
# the headset's doing, like a phone app closed from the app switcher.
# (A controller button reaching the game also means it is in focus again, in
# case the plugin's signal is missed: see _input.)
var _vr_unfocused := false

func _vr_watch_session():
	for pair in [["openxr_visible_state", "_vr_lost_focus"], ["openxr_focused_state", "_vr_got_focus"], ["openxr_session_ending", "_vr_session_ending"]]:
		if ARVRServer.has_signal(pair[0]) and not ARVRServer.is_connected(pair[0], self, pair[1]):
			ARVRServer.connect(pair[0], self, pair[1])

func _vr_lost_focus():
	if _vr_unfocused:
		return
	_vr_unfocused = true
	trail("VR: the headset's menu is over the game (not in focus)")
	_set_session_state("paused")

func _vr_got_focus(why: String = ""):
	if not _vr_unfocused:
		return
	_vr_unfocused = false
	_set_session_state("running")
	trail("VR: in focus again" + (" (%s)" % why if why != "" else ""))

func _vr_session_ending():
	trail("VR: the headset is ending the session")

# --- Crash trail ----------------------------------------------------------------
# A short record of what the game is doing (screens, songs starting and ending,
# a heartbeat while playing), written to user://logs/trail.txt and flushed every
# line so it survives a crash. If the last session didn't close normally, the
# menu shows its last lines with a "Copy report" button.
const TRAIL_FILE := "user://logs/trail.txt"
const TRAIL_PREV_FILE := "user://logs/trail_prev.txt"
const SESSION_FILE := "user://logs/session_state.txt"
var last_session_crashed: bool = false
var other_copy_running: bool = false # another copy of the game was running when this one started
var last_session_trail: String = ""
var crash_report_shown: bool = false
var _pending_update_notice: String = "" # iOS: an update was downloaded at startup
var _trail_file: File = null
var _trail_mutex := Mutex.new()
var _trail_lines: int = 0
var _heartbeat: Timer = null

func _set_session_state(state: String):
	if _session_closed and state != "closed":
		return # (a focus / resume event while quitting)
	# the website's game view of a replay keeps no session (closing its browser
	# tab isn't a crash; it's not the player's game): WebReplay.gd
	if load("res://scripts/WebReplay.gd").wanted():
		return
	var f := File.new()
	if f.open(Globals.p(SESSION_FILE), File.WRITE) == OK:
		f.store_string(state)
		f.close()

# --- How the last session ended ---------------------------------------------------
# A crash report says what the game did last. That can't tell a crash from the
# game being ended from outside (the PC shut down with the game open, Task
# Manager), and most reports end with the menu open and nothing after it: the
# menu writes nothing while you look at it. So:
#  - every ten seconds the game notes that it is still running, and where
#    (ALIVE_FILE, written over each time): the report says how long after its
#    last line the game was still fine, and how long it took until the game
#    was started again (minutes: someone reopening a game that crashed; hours:
#    a PC that was turned off);
#  - on Windows, Windows' own record of the crash is looked up (CrashFault.gd):
#    which module it happened in, or that there is none.
const ALIVE_FILE := "user://logs/alive.txt"
var last_session_alive := {} # {t: seconds into that session, unix, what}; {} not known
var last_session_fault := "" # Windows' record (Android: its log's crash line and what led up to it); "" none looked up
var last_session_fault_known := true # false while it is being looked up
signal last_session_fault_ready

func _alive_what() -> String:
	if in_map:
		return "in a map"
	var cs = get_tree().current_scene if get_tree() != null else null
	var n := String(cs.name) if cs != null else ""
	return "in the menu" if n == "Menu" else ("on the %s screen" % n if n != "" else "starting")

# Written on a thread of its own. On a headset or a phone the game's files are
# on the device's shared storage, where opening a file to write it can take
# long enough to cost frames: every ten seconds, on the main thread, that was
# a stutter every ten seconds of every song (new with this file, nov18-2026-a).
var _alive_thread: Thread = null
var _alive_path := ""
func _write_alive():
	if _session_closed or OS.has_feature("JavaScript"):
		return
	if _alive_path == "":
		_alive_path = Globals.p(ALIVE_FILE) # (asked once: on Android each ask goes to the system)
	var job := [_alive_path, "%.1f|%d|%s" % [OS.get_ticks_msec() / 1000.0, OS.get_unix_time(), _alive_what()]]
	if not OS.can_use_threads():
		_alive_job(job)
		return
	if _alive_thread != null:
		if _alive_thread.is_alive():
			return # (the last one is still being written: this one is left out)
		_alive_thread.wait_to_finish()
	_alive_thread = Thread.new()
	if _alive_thread.start(self, "_alive_job", job, Thread.PRIORITY_LOW) != OK:
		_alive_thread = null

func _alive_job(job: Array):
	var f := File.new()
	if f.open(String(job[0]), File.WRITE) == OK:
		f.store_string(String(job[1]))
		f.close()

func _read_alive() -> Dictionary:
	var f := File.new()
	if f.open(Globals.p(ALIVE_FILE), File.READ) != OK:
		return {}
	var parts := f.get_as_text().strip_edges().split("|")
	f.close()
	if parts.size() < 3 or not parts[0].is_valid_float() or not parts[1].is_valid_integer():
		return {}
	return {"t": float(parts[0]), "unix": int(parts[1]), "what": String(parts[2]).left(60)}

func set_last_session_fault(text: String):
	last_session_fault = text
	last_session_fault_known = true
	if _crash_report_file != "":
		# (the report saved at the start didn't have it yet)
		var f := File.new()
		if f.open(_crash_report_file, File.WRITE) == OK:
			f.store_string(crash_report(120))
			f.close()
	emit_signal("last_session_fault_ready")

static func _span(sec: float) -> String:
	if sec < 90:
		return "%d s" % int(round(sec))
	if sec < 5400:
		return "%d min" % int(round(sec / 60.0))
	if sec < 48 * 3600:
		return "%.1f h" % (sec / 3600.0)
	return "%d days" % int(round(sec / 86400.0))

# what is known about how the last session ended, a line each
func how_it_ended(now_unix: int = -1) -> Array:
	var out := []
	var a: Dictionary = last_session_alive
	if not a.empty():
		var last_t := -1.0
		var lines := last_session_trail.strip_edges().split("\n")
		var re := RegEx.new()
		re.compile("^\\[\\s*([0-9.]+)s")
		var m := re.search(lines[lines.size() - 1]) if lines.size() > 0 else null
		if m != null:
			last_t = float(m.get_string(1))
		var gap: float = float(a.t) - last_t
		if last_t >= 0.0 and gap >= 15.0:
			out.append("Still running %s after the last line above (%s): nothing was happening when it ended." % [_span(gap), a.what])
		elif last_t >= 0.0:
			out.append("It ended within seconds of the last line above (%s)." % a.what)
		if now_unix < 0:
			now_unix = _started_unix
		var away: int = now_unix - int(a.unix)
		if away >= 0:
			out.append("Started again %s later." % _span(away))
	if last_session_fault != "":
		out.append(last_session_fault)
	elif not last_session_fault_known:
		out.append("(%s record of it is being looked up.)" % ("Android's" if OS.get_name() == "Android" else "Windows'"))
	return out

var _started_unix := 0
var _crash_report_file := ""

func _trail_start():
	var d := Directory.new()
	var logs := Globals.p("user://logs")
	if not d.dir_exists(logs):
		d.make_dir_recursive(logs)
	var f := File.new()
	var state := ""
	if f.open(Globals.p(SESSION_FILE), File.READ) == OK:
		state = f.get_as_text().strip_edges()
		f.close()
	if f.file_exists(Globals.p(TRAIL_FILE)):
		if f.open(Globals.p(TRAIL_FILE), File.READ) == OK:
			last_session_trail = f.get_as_text()
			f.close()
		d.remove(Globals.p(TRAIL_PREV_FILE))
		# (Windows won't move a file another program has open: the trail of a
		# copy of the game that is still running. Starting a second copy, e.g.
		# the test build next to the stable one, showed the first one's trail
		# as a crash report although it never crashed.)
		if d.rename(Globals.p(TRAIL_FILE), Globals.p(TRAIL_PREV_FILE)) != OK and f.file_exists(Globals.p(TRAIL_FILE)) and OS.get_name() == "Windows":
			other_copy_running = true
	# (the replay game view never counts as crashed, see _set_session_state)
	last_session_crashed = state == "running" and last_session_trail.strip_edges() != "" and not other_copy_running and not load("res://scripts/WebReplay.gd").wanted()
	last_session_engine_log = _previous_engine_log(40)
	_started_unix = OS.get_unix_time()
	last_session_alive = _read_alive()
	if last_session_crashed:
		# (Windows: what Windows wrote down about it, read on a thread: CrashFault.gd)
		var CF = load("res://scripts/CrashFault.gd")
		if CF.supported() and not last_session_alive.empty():
			last_session_fault_known = false
			var cf: Node = CF.new()
			cf.name = "CrashFault"
			call_deferred("add_child", cf)
			cf.call_deferred("look", int(last_session_alive.unix))
		_save_crash_report()
		# (and sent to the developers once the settings and the account are read: scripts/CrashSend.gd)
		var CS = load("res://scripts/CrashSend.gd")
		if CS.wanted():
			var sender: Node = CS.new()
			sender.name = "CrashSend"
			call_deferred("add_child", sender)
	_set_session_state("running")
	_trail_file = File.new()
	if _trail_file.open(Globals.p(TRAIL_FILE), File.WRITE) != OK:
		_trail_file = null
	trail("started %s on %s %s" % [ProjectSettings.get_setting("application/config/version"), OS.get_name(), OS.get_model_name()])
	_write_alive()
	if _trail_file != null and not load("res://scripts/WebReplay.gd").wanted():
		_freeze_watch = load("res://scripts/FreezeWatch.gd").new()
		_freeze_watch.name = "FreezeWatch"
		add_child(_freeze_watch)
	_heartbeat = Timer.new()
	_heartbeat.wait_time = 10
	_heartbeat.pause_mode = PAUSE_MODE_PROCESS
	_heartbeat.connect("timeout", self, "_on_heartbeat")
	add_child(_heartbeat)
	_heartbeat.start()

# (the song's note manager, looked up once a song: searching the whole scene
# for it every ten seconds was a small hitch each time)
var _heartbeat_spawn = null
var _heartbeat_scene: int = 0
func _on_heartbeat():
	_write_alive() # (still running, and where: for the report of a session that ends without closing)
	if in_map:
		var cs = get_tree().current_scene
		var id: int = cs.get_instance_id() if cs != null else 0
		if id != _heartbeat_scene or _heartbeat_spawn == null or not is_instance_valid(_heartbeat_spawn):
			_heartbeat_scene = id
			_heartbeat_spawn = cs.find_node("Spawn", true, false) if cs != null else null
		var sp = _heartbeat_spawn
		# (not pushed to the disk at once on a headset or a phone: there each
		# push is a call into the shared storage, in the middle of the song.
		# It goes out with the next line; the file above says the game was
		# still running)
		trail("playing %s at %s ms" % [selected_song.id if selected_song else "?", int(sp.ms) if sp != null and is_instance_valid(sp) and "ms" in sp else -1], not (OS.has_feature("Android") or OS.has_feature("iOS")))

# Safe from any thread.
# flush: handed to the system at once, so the line is there after a crash
# (false: with the next line that is).
var _trail_vram := "-"
var _trail_vram_at := -100000
var _trail_main_id: int = OS.get_thread_caller_id() # (Savia is made on the main thread)
func trail(msg: String, flush: bool = true):
	if _trail_file == null or _session_closed:
		return
	_trail_mutex.lock()
	if _trail_lines > 4000: # keep the file small on long sessions
		_trail_file.close()
		_trail_file.open(Globals.p(TRAIL_FILE), File.WRITE)
		_trail_lines = 0
	_trail_lines += 1
	# (the video memory reading waits for the render thread: not during a
	# song, where it made the next frame late too, worst in VR)
	# (asking for it waits for the graphics thread: on the main thread at most every 5 s, and never
	# from a background thread, as the star rater's lines are, which could hold the main thread up
	# behind the trail's lock)
	var vram: String = "-"
	if not in_map:
		var now := OS.get_ticks_msec()
		if (_trail_main_id < 0 or OS.get_thread_caller_id() == _trail_main_id) and now - _trail_vram_at >= 5000:
			_trail_vram_at = now
			_trail_vram = str(int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576))
		vram = _trail_vram
	_trail_file.store_line("[%7.1fs | objs %d | vram %s MB] %s" % [
		OS.get_ticks_msec() / 1000.0,
		Performance.get_monitor(Performance.OBJECT_COUNT),
		vram,
		msg])
	if flush:
		_trail_file.flush()
	_trail_mutex.unlock()

# Writes a line after each of the next `n` frames is drawn (song start uses it:
# tells a crash while drawing apart from one in game code).
var _trail_frames_left: int = 0
func trail_frames(n: int):
	_trail_frames_left = n
	if not VisualServer.is_connected("frame_post_draw", self, "_on_trail_frame_drawn"):
		VisualServer.connect("frame_post_draw", self, "_on_trail_frame_drawn")

func _on_trail_frame_drawn():
	if _trail_frames_left <= 0:
		return
	_trail_frames_left -= 1
	trail("frame drawn")

# A game that freezes: FreezeWatch.gd writes what it was in the middle of.
# doing("reading X") before a step on the main thread that reads files, waits
# for another thread or takes a lock; doing("") after it.
var _freeze_watch: Node = null
func doing(what: String = ""):
	if _freeze_watch != null:
		_freeze_watch.doing(what)

# (for a freeze's line in the trail; read from FreezeWatch's thread)
func background_jobs() -> String:
	var jobs := []
	if _thumb_running:
		jobs.append("cover thumbnails")
	if _star_thread != null and not _star_done:
		jobs.append("star ratings (%d done)" % _star_progress)
	if _star_req_thread != null:
		jobs.append("star rating of the picked map")
	if not _sspm_import_done and _sspm_import_progress > 0:
		jobs.append("map import")
	if not _notes_busy.empty():
		jobs.append("notes being read (%d)" % _notes_busy.size())
	return "none" if jobs.empty() else PoolStringArray(jobs).join(", ")

# Marks this session as closed normally (once): only a session that never got
# here shows a crash report at the next start.
var _session_closed := false
func _trail_close(how: String):
	if _session_closed:
		return
	if _freeze_watch != null:
		_freeze_watch.stop()
	trail(how)
	_session_closed = true # (nothing more goes to the trail file after this)
	_set_session_state("closed")

# Restarting the game (updates, moving to Chromia): this session is marked
# closed BEFORE the new copy starts. It used to be marked after, so the new
# copy saw a session still running and showed a crash report, and the old
# copy then marked the new copy's session closed on its way out.
func restart_game(exe: String = ""):
	_trail_close("restarting (%s)" % ("update" if exe == "" else "handing over to " + exe.get_file()))
	OS.execute(exe if exe != "" else OS.get_executable_path(), [], false)
	quit_game()

# Crash reports are kept (newest 5) in user://logs/crashes, so they can be sent
# later (Settings > Crash Reports), e.g. when there was no internet.
const CRASH_DIR := "user://logs/crashes"
func _save_crash_report():
	var d := Directory.new()
	var dir := Globals.p(CRASH_DIR)
	if not d.dir_exists(dir):
		d.make_dir_recursive(dir)
	var f := File.new()
	_crash_report_file = dir.plus_file("crash_%d.txt" % OS.get_unix_time())
	if f.open(_crash_report_file, File.WRITE) == OK:
		f.store_string(crash_report(120))
		f.close()
	var all := saved_crash_reports()
	for i in range(5, all.size()):
		d.remove(all[i])

# Paths of the saved crash reports, newest first.
func saved_crash_reports() -> Array:
	var out := []
	var d := Directory.new()
	if d.open(Globals.p(CRASH_DIR)) != OK:
		return out
	d.list_dir_begin(true, true)
	var n := d.get_next()
	while n != "":
		if n.begins_with("crash_") and n.ends_with(".txt"):
			out.append(Globals.p(CRASH_DIR).plus_file(n))
		n = d.get_next()
	d.list_dir_end()
	out.sort()
	out.invert()
	return out

func crash_report(lines: int = 60) -> String:
	var all := last_session_trail.strip_edges().split("\n")
	var tail := []
	for i in range(max(0, all.size() - lines), all.size()):
		tail.append(all[i])
	var out := "Chromia crash report (%s, %s %s)\n%s" % [
		ProjectSettings.get_setting("application/config/version"), OS.get_name(), OS.get_model_name(),
		PoolStringArray(tail).join("\n")]
	var ending := how_it_ended()
	if not ending.empty():
		out += "\n--- how it ended ---\n" + PoolStringArray(ending).join("\n")
	if last_session_engine_log != "":
		out += "\n--- engine log (last lines) ---\n" + last_session_engine_log
	return out

# This session's log (the trail so far and the engine's own log), for a
# problem that isn't a crash: Settings > Crash Reports > Copy this session's
# log. Without the account id and the computer's user name (CrashSend.scrub).
func session_report(lines: int = 400) -> String:
	_trail_mutex.lock()
	if _trail_file != null:
		_trail_file.flush()
	_trail_mutex.unlock()
	var tail := []
	var f := File.new()
	if f.open(Globals.p(TRAIL_FILE), File.READ) == OK:
		var all := f.get_as_text().strip_edges().split("\n")
		f.close()
		for i in range(max(0, all.size() - lines), all.size()):
			tail.append(all[i])
	var out := "Chromia session log (%s, %s %s)\n%s" % [
		ProjectSettings.get_setting("application/config/version"), OS.get_name(), OS.get_model_name(),
		PoolStringArray(tail).join("\n")]
	var eng := _engine_log_tail(_engine_log_dir().plus_file("godot.log"), 80)
	if eng != "":
		out += "\n--- engine log (last lines) ---\n" + eng
	# (the Performance Logger's own file, when it's on: PerfLog.gd)
	if perf_logger:
		var perf: String = load("res://scripts/PerfLog.gd").tail(150)
		if perf != "":
			out += "\n--- performance log (last lines) ---\n" + perf
	return load("res://scripts/CrashSend.gd").scrub(out)

# The engine's own log of the last session (errors and warnings from Godot,
# which the trail doesn't have). Godot keeps the current one as godot.log and
# renames the previous ones to godot<date>.log when it starts.
var last_session_engine_log: String = ""
func _previous_engine_log(lines: int) -> String:
	var d := Directory.new()
	var logs := _engine_log_dir()
	if d.open(logs) != OK:
		return ""
	var newest := ""
	d.list_dir_begin(true, true)
	var fn := d.get_next()
	while fn != "":
		if fn.begins_with("godot") and fn.ends_with(".log") and fn != "godot.log" and fn > newest:
			newest = fn
		fn = d.get_next()
	d.list_dir_end()
	if newest == "":
		return ""
	return _engine_log_tail(logs.plus_file(newest), lines)

# Where the engine writes its log. On a phone or a headset that is the app's
# own storage, not the shared folder the game's other files are in
# (Globals.p): looking there, no Android crash report ever had the engine's
# errors in it.
func _engine_log_dir() -> String:
	return "user://logs" if OS.has_feature("Android") else Globals.p("user://logs")

# the last lines of an engine log, without the lines every offline start has
func _engine_log_tail(path: String, lines: int) -> String:
	var f := File.new()
	if f.open(path, File.READ) != OK:
		return ""
	var all := f.get_as_text().strip_edges().split("\n")
	f.close()
	var keep := []
	for i in range(all.size() - 1, -1, -1):
		var l := String(all[i]).strip_edges()
		if l == "" or l.find("getaddrinfo") != -1 or l.find("_resolve_hostname") != -1 or l.find("TLS handshake") != -1 or l.find("_do_handshake") != -1:
			continue
		keep.push_front(l)
		if keep.size() >= lines:
			break
	return PoolStringArray(keep).join("\n")

# The one way the game closes (quit buttons, the quit key, the window's X).
# Background work (map import, star ratings, thumbnails) is told to stop and
# given a moment to finish (settings already save as they change), then the process exits
# directly. Letting the engine tear everything down while those threads (or
# a Discord status update) are still running is what crashed or hung on quit.
func quit_game():
	if _quitting:
		return
	_quitting = true
	print("[quit] closing")
	_trail_close("quit")
	# OS.kill below skips _exit_tree, which is where the settings page saves:
	# without this, settings changed before quitting were lost.
	if first_init_done:
		load("res://scripts/game/SoundSpaceMode.gd").end_song() # your settings, not Sound Space Mode's
		load("res://scripts/SpectateSettings.gd").restore() # nor the ones of someone you were watching
		end_forced_replay()
		save_settings()
		# (a copy that was still waiting for its moment: made now)
		if settings_backup and not settings_backup_profile_only:
			load("res://scripts/SettingsBackup.gd").make(Globals.p("user://settings.json"), "settings")
	_star_quit = true
	_thumb_quit = true
	load("res://scripts/ProcessScan.gd").closing()
	var deadline := OS.get_ticks_msec() + 1500
	while OS.get_ticks_msec() < deadline and (not _star_done or _thumb_running or (not _sspm_import_done and _sspm_import_progress > 0)):
		OS.delay_msec(10)
	if _star_done and _star_thread and _star_thread.is_active():
		_star_thread.wait_to_finish()
		_star_thread = null
	if not _thumb_running and _thumb_thread and _thumb_thread.is_active():
		_thumb_thread.wait_to_finish()
		_thumb_thread = null
	# Quitting while a map is still being rated isn't a crash: remove the
	# markers, or that map would be skipped as "crashed the rater" forever.
	var markers := Directory.new()
	markers.remove(Globals.p(STAR_CURRENT_FILE))
	markers.remove(Globals.p(STAR_CLICK_FILE))
	if OS.has_feature("Windows"):
		OS.kill(OS.get_process_id())
	get_tree().quit()

# Textures kept in Engine's meta for the whole session (avatars). Engine
# outlives the renderer, so if the engine ever shuts down normally (quit_game
# ends the process before that; tools and tests don't) a texture still there
# is freed too late and segfaults: drop them here.
const SESSION_TEXTURE_METAS = ["score_history_avatars", "ss_menu_discord_avatar"]

func _exit_tree():
	if _alive_thread != null:
		_alive_thread.wait_to_finish()
		_alive_thread = null
	for m in SESSION_TEXTURE_METAS:
		if Engine.has_meta(m):
			Engine.remove_meta(m)
	_star_quit = true
	_thumb_quit = true
	load("res://scripts/ProcessScan.gd").closing()
	if _thumb_thread and _thumb_thread.is_active():
		_thumb_thread.wait_to_finish()
	if _star_thread and _star_thread.is_active():
		_star_thread.wait_to_finish()

# Built from data already in memory (no disk access), so checking thousands
# of maps at startup is instant. A changed map almost always changes its note
# count or length.
func _star_cache_key(song) -> String:
	var path: String = String(song.filePath) if song.filePath != null else ""
	return "%d:%s:%d:%d" % [STAR_CACHE_VERSION, path.get_file(), int(song.note_count), int(song.last_ms)]

func _load_star_cache() -> Dictionary:
	var f := File.new()
	if f.open(Globals.p(STAR_CACHE_FILE), File.READ) != OK:
		return {}
	var text := f.get_as_text()
	f.close()
	# Older versions could save "nan" for a broken rating, which made the whole
	# file unreadable (so every map was re-rated each launch).
	var res := JSON.parse(text.replace("nan", "-1").replace("inf", "-1"))
	return res.result if res.error == OK and res.result is Dictionary else {}

func _save_star_cache(cache: Dictionary):
	Directory.new().make_dir_recursive(Globals.p(STAR_CACHE_FILE).get_base_dir())
	var f := File.new()
	if f.open(Globals.p(STAR_CACHE_FILE), File.WRITE) == OK:
		f.store_string(to_json(cache))
		f.close()

var sort_by_stars: bool = false
var sort_by_plays: bool = false # map list: most played first
var map_sort: String = "" # map list: "" (by difficulty) or a sort from the Filters page (MapFiltersPage.gd)
# Settings > Update channel: "stable" or "test" (Online.gd); a fresh install
# keeps to the kind of build it is
var update_channel: String = load("res://scripts/BuildChannel.gd").CHANNEL
# ran a test build once (kept in settings.json): the Update channel switch is
# shown from then on, also in stable builds, so you can go back and forth
var tried_test_builds: bool = load("res://scripts/BuildChannel.gd").CHANNEL == "test"
# tester accounts (Online.TESTER_DISCORD_IDS): the build they picked with the
# Update channel button ("test" until they switch)
var tester_channel: String = "test"
# a tester on the website (Online.site_tester): 1 yes, 0 no, -1 not known yet
var site_tester: int = -1
# the server's answer at sign-in: kept for the next start's update check, and
# a change gets the right build now
func set_site_tester(on: bool):
	var v: int = 1 if on else 0
	var known: int = load("res://scripts/Online.gd").site_tester() # (this run's, else the saved one)
	site_tester = v
	if v == known:
		return
	save_update_channel()
	var w = get_tree().root.get_node_or_null("UpdateWatcher")
	if w != null and w.has_method("check_now"):
		w.check_now()
var random_colorset: bool = false # experimental: a random colorset every time a map starts
var _colorset_before_random = null

# Experimental "Random Colorset": just for this play; your own pick comes back
# in the menu (menuload.gd), so it's never saved over.
func pick_random_colorset():
	if not random_colorset or replaying or registry_colorset == null:
		return
	var sets: Array = registry_colorset.get_items()
	var ok := []
	for c in sets:
		if c is ColorSet and c.colors.size() > 0:
			ok.append(c)
	if ok.empty():
		return
	if _colorset_before_random == null:
		_colorset_before_random = selected_colorset
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	selected_colorset = ok[rng.randi_range(0, ok.size() - 1)]
	print("[colorset] random: ", selected_colorset.name)

func restore_colorset_after_random():
	if _colorset_before_random != null:
		selected_colorset = _colorset_before_random
		_colorset_before_random = null

var _cover_preload_progress: int = 0
var _cover_preload_done: bool = false

# Only the most recently shown thumbnails stay in memory.
const THUMB_MEMORY_LIMIT = 300
var _thumb_lru: Array = []
func touch_thumb(song):
	var i = _thumb_lru.find(song)
	if i != -1:
		if i == _thumb_lru.size() - 1:
			return
		_thumb_lru.remove(i)
	_thumb_lru.append(song)
	while _thumb_lru.size() > THUMB_MEMORY_LIMIT:
		var old = _thumb_lru.pop_front()
		old._thumb = null
		old._thumb_anim = null

# Builds missing cover thumbnails after the menu is up, one map at a time,
# paused while playing. Already-built ones are skipped instantly. Maps shown
# in the list that still lack one are moved to the front of the queue.
var _thumb_thread: Thread
var _thumb_quit: bool = false
var _thumb_priority: Array = []
var _thumb_mutex := Mutex.new()
signal thumbs_ready

func request_thumb(song):
	_thumb_mutex.lock()
	if _thumb_priority.find(song) == -1:
		_thumb_priority.append(song)
	_thumb_mutex.unlock()
	if _thumb_thread == null or not _thumb_thread.is_active():
		_start_thumb_builder(false)

func _pop_priority_thumb():
	_thumb_mutex.lock()
	var s = _thumb_priority.pop_front() if not _thumb_priority.empty() else null
	_thumb_mutex.unlock()
	return s
# The builder thread checks the list through this (the menu adds to it at the same time).
func _has_priority_thumbs() -> bool:
	_thumb_mutex.lock()
	var r := not _thumb_priority.empty()
	_thumb_mutex.unlock()
	return r
func _start_thumb_builder(full: bool = true):
	if _thumb_thread != null and _thumb_thread.is_active():
		return
	var list: Array = []
	if full:
		for song in registry_song.get_items():
			if song.has_cover and not song.is_online:
				list.append(song)
	if list.empty() and _thumb_priority.empty():
		return
	_thumb_thread = Thread.new()
	if not OS.can_use_threads() or _thumb_thread.start(self, "_thumb_builder_worker", list, Thread.PRIORITY_LOW) != OK:
		_thumb_thread = null

func _thumb_builder_worker(list: Array):
	_thumb_running = true
	# One folder listing instead of checking each thumbnail file separately.
	var have := {}
	var d := Directory.new()
	if d.open(Globals.p(Song.THUMB_DIR)) == OK:
		d.list_dir_begin(true, true)
		var fn := d.get_next()
		while fn != "":
			have[fn] = true
			fn = d.get_next()
		d.list_dir_end()
	var built := 0
	var i := 0
	while i < list.size() or _has_priority_thumbs():
		while in_map and not _thumb_quit:
			OS.delay_msec(200)
		if _thumb_quit:
			break
		var wanted = _pop_priority_thumb()
		if wanted != null:
			# (shown in the list: its picture read here, off the main thread)
			var had: bool = have.has(wanted._thumb_path().get_file())
			var im = wanted.build_thumb_file(true)
			if im != null:
				if not had:
					built += 1
				_thumb_mutex.lock()
				wanted._thumb_img = im
				_thumb_mutex.unlock()
			else:
				wanted._thumb_failed = true
			if wanted.has_method("build_gif_frames") and wanted.cover_is_gif():
				wanted.build_gif_frames() # (a GIF cover: its frames, to move)
			_thumbs_ready_soon()
			continue
		if not have.has(list[i]._thumb_path().get_file()):
			if list[i].build_thumb_file(false) != null:
				built += 1
		i += 1
	_thumb_running = false
	call_deferred("_thumb_builder_finished", built)

# thumbs_ready once a frame at most (the list asks for its covers again on it)
var _thumbs_signal_queued := false
func _thumbs_ready_soon():
	_thumb_mutex.lock()
	var q := _thumbs_signal_queued
	_thumbs_signal_queued = true
	_thumb_mutex.unlock()
	if not q:
		call_deferred("_emit_thumbs_ready")

func _emit_thumbs_ready():
	_thumb_mutex.lock()
	_thumbs_signal_queued = false
	_thumb_mutex.unlock()
	emit_signal("thumbs_ready")

func _thumb_builder_finished(built: int):
	if _thumb_thread and _thumb_thread.is_active():
		doing("waiting for the cover thumbnail job to end")
		_thumb_thread.wait_to_finish()
		_thumb_thread = null
		doing("")
	print("[covers] built %d new cover thumbnails" % built)
	# Requests that arrived while the builder was finishing.
	if not _thumb_priority.empty():
		_start_thumb_builder(false)
func _decode_covers_worker(songs: Array):
	for i in range(songs.size()):
		var song = songs[i]
		var img = song._decode_cover_pixels()
		song._cover_mutex.lock()
		song._decoded_cover_image = img
		song._cover_mutex.unlock()
		_cover_preload_progress = i + 1
	_cover_preload_done = true

var _sspm_import_progress: int = 0
var _sspm_import_done: bool = false
# Maps loaded from their files this launch (path -> Song, or null if the file
# couldn't be read). Duplicates and broken files aren't in the map list, so
# they're added to the cache from here; otherwise they'd be re-read (and the
# whole cache rewritten) on every launch.
var _loaded_from_file: Dictionary = {}
var map_cache_dirty: bool = false
const MAP_SEARCH_DEPTH := 12 # folders deep in the maps folder(s)
const MAP_REPORT_FILE := "user://logs/map_report.txt"

# One map's entry in the saved map list (map_cache.json), written now: the
# list is read by file path at startup and only rewritten when maps come or
# go, so a change to a map's file (its difficulty) would come back undone on
# the next launch.
func update_map_cache_entry(song) -> void:
	if song == null or String(song.filePath) == "":
		return
	var path: String = Globals.p("user://map_cache.json")
	var file := File.new()
	if file.open(path, File.READ) != OK:
		return
	var res: JSONParseResult = JSON.parse(file.get_as_text())
	file.close()
	if res.error != OK or typeof(res.result) != TYPE_DICTIONARY:
		return
	var caches: Dictionary = res.result
	var key: String = String(song.filePath)
	if not caches.has(key):
		return
	caches[key] = song.make_cache()
	if file.open(path, File.WRITE) == OK:
		file.store_string(JSON.print(caches))
		file.close()

func _make_full_sspm_cache(v: int) -> Dictionary:
	var cache_dict = registry_song.make_sspm_cache(v)
	for path in _loaded_from_file.keys():
		if not cache_dict.has(path):
			var ls = _loaded_from_file[path]
			cache_dict[path] = ls.make_cache() if ls != null else {"invalid": true, "mtime": File.new().get_modified_time(path),
				"ver": String(ProjectSettings.get_setting("application/config/version")), "why": _skip_reason(path)}
	_loaded_from_file.clear()
	return cache_dict
# A file that couldn't be read last time, unchanged, with this game version
# (an update may read it now, so it's tried again then).
func _known_unreadable(cached, path: String) -> bool:
	return cached is Dictionary and cached.get("invalid", false) \
		and int(cached.get("mtime", 0)) == File.new().get_modified_time(path) \
		and String(cached.get("ver", "")) == String(ProjectSettings.get_setting("application/config/version"))

func _skip_reason(path: String) -> String:
	for e in registry_song.skipped:
		if e[0] == path:
			return e[1]
	return "couldn't be read"

# Map files that aren't in your map list, and why: written to
# logs/map_report.txt, with a message if there are any.
func _report_skipped_maps():
	var list: Array = registry_song.skipped
	if list.empty():
		Directory.new().remove(Globals.p(MAP_REPORT_FILE))
		return
	var f := File.new()
	if f.open(Globals.p(MAP_REPORT_FILE), File.WRITE) == OK:
		f.store_line("Map files Chromia didn't add to your map list (%d):" % list.size())
		for e in list:
			f.store_line("%s\n    %s" % [e[0], e[1]])
		f.close()
	var copies := 0
	for e in list:
		if String(e[1]).begins_with("a copy of"):
			copies += 1
	var unreadable: int = list.size() - copies
	var parts := []
	if unreadable > 0:
		parts.append("%d map file%s couldn't be read" % [unreadable, "" if unreadable == 1 else "s"])
	if copies > 0:
		parts.append("%d %s copies of maps you already have" % [copies, "is a" if copies == 1 else "are"])
	var msg: String = PoolStringArray(parts).join(", and ")
	msg = msg.substr(0, 1).to_upper() + msg.substr(1)
	Globals.call_deferred("notify", Globals.NOTIFY_WARN if unreadable > 0 else Globals.NOTIFY_INFO,
		"%s. The list is in logs/map_report.txt in your user folder (Settings > Open User Folder)." % msg, "Maps")

func _import_sspm_worker(args: Array) -> Array:
	var smaps: Array = args[0]
	var caches: Dictionary = args[1]
	var from_cache = 0
	var from_file = 0
	for i in range(smaps.size()):
		if _quitting:
			break
		_sspm_import_progress = i + 1
		var single_map_start = OS.get_ticks_usec()
		var cached = caches.get(smaps[i])
		if _known_unreadable(cached, smaps[i]):
			from_cache += 1 # known unreadable file (this version), skip it
			registry_song.skipped.append([smaps[i], String(cached.get("why", "couldn't be read"))])
		elif cached != null and not (cached is Dictionary and cached.get("invalid", false)):
			if registry_song.add_sspm_cached_map(smaps[i], cached):
				from_cache += 1
			else:
				print("Failed loading a map from cache")
				from_file += 1
				registry_song.add_sspm_map(smaps[i])
		else:
			from_file += 1
			_loaded_from_file[smaps[i]] = registry_song.add_sspm_map(smaps[i])
		var single_map_usec = OS.get_ticks_usec() - single_map_start
		if single_map_usec > 1000000:
			print("SLOW MAP LOAD (%s usec): %s" % [Globals.comma_sep(single_map_usec), smaps[i]])
	_sspm_import_done = true
	return [from_cache, from_file]
var rainbow_t: float = 0
var note_spin_t: float = 0
var alert: String = ""
var should_ask_about_replays: bool = true
var do_archive_convert: bool = false
var conmgr_transit = null
var errornum: int = 0
var errorstr: String = ""
var first_init_done = false
var loaded_world = null
var was_map_screen_centered: bool = true
var menu_target: String = ProjectSettings.get_setting("application/config/default_menu_target")
var is_init: bool = true
# do_init is running: the content, settings and update check aren't all done.
# The intro cutscene plays while it runs; when the intro ended (or was skipped)
# before it was done, the start screen loaded the menu at once, on half-loaded
# content, and the game closed (crash reports at 30 s, the intro's length, most
# of all while do_init waited on the "outdated version" box). init.gd waits.
var init_running: bool = false


var was_auto_play_switch: bool = true
var last_search_str: String = ""
var last_author_search_str: String = ""
var last_search_incl_broken: bool = false
var last_search_incl_online: bool = true
var last_search_xp_only: bool = false
var last_search_unranked_only: bool = false # Filters > Show > unranked
var last_search_embossed_only: bool = false # Filters > Show > embossed (kept after a song, like unranked)
var last_search_completed: int = 0 # Filters > Show > completed (1) / uncompleted (2)
var last_search_flip_sort: bool = false
var last_search_flip_name_sort: bool = false
var last_page_num: int = 0

var _online_maps_fetched: bool = false
func ensure_online_maps_loaded():
	if _online_maps_fetched:
		return
	_online_maps_fetched = true
	Online.load_db_maps()
var last_difficulty_filter: Array = [
	Globals.DIFF_UNKNOWN,
	Globals.DIFF_EASY,
	Globals.DIFF_MEDIUM,
	Globals.DIFF_HARD,
	Globals.DIFF_LOGIC,
	Globals.DIFF_AMOGUS
]


var vr: bool = false
var fake_vr: bool = false
var vr_available: bool = false
var vr_interface: ARVRInterface
var vr_left_handed: bool = false
var vr_controller_type: int = Globals.VR_GENERIC
var _vr_check_thread: Thread = null
var vr_player = null # VRPlayer (vr/VRPlayer.tscn), made by start_vr
# VR controller grip (Settings > VR): the pointer's angle in degrees (x tilt up /
# down, y left / right, z roll) and offset in cm, for the right hand; the left
# hand is mirrored
var vr_grip_rot := Vector3.ZERO
var vr_grip_pos := Vector3.ZERO
# Settings > VR > Hands > Hand direction: the hand model turned on the
# controller (tilt, turn, roll in degrees; the left hand mirrored), so it lines
# up with the beam (VRPlayer._apply_hand_rot)
var vr_hand_rot := Vector3.ZERO
# the VR menu screen (vr/MenuPointer.gd, Settings > VR)
var vr_menu_size: float = 100.0    # degrees of your view it spans
var vr_menu_distance: float = 1.6  # metres away
var vr_menu_curve: bool = true     # curved around you
var vr_menu_ui: float = 100.0      # % size of the menu's text and buttons on the screen
# how far the note grid (where the notes come from) is from you in songs, in metres
var vr_grid_distance: float = 2.25
# how big the note grid is in songs (1 = normal; the grid, notes and cursor
# all scale around the grid's middle: scripts/game/Game.gd)
var vr_grid_size: float = 1.0
# VR aim: how far the cursor moves for how far you turn the controller (1 =
# exactly where you point)
var vr_sensitivity: float = 1.0
# VR height: your view this many metres higher (+) or lower (-) than where the
# game puts it (the menu screen and the grid stay where they are)
var vr_height: float = 0.0
# controller rumble on hits (0..1) and on misses
var vr_haptics: float = 0.5
var vr_haptic_miss: bool = true
# the hands: "default" (box), "paw" (built-in furry paw), "ball" (a white sphere),
# "glove" / "robot" / "skeleton" / "crystal" (vr/ExtraHands.gd), "custom" (vr_hand.obj)
var vr_hand: String = "default"
# the hand made in the Hand Creator (vr/HandCreator.gd): its lines; worn when vr_hand is "built"
var vr_hand_design: Array = []
# the VR menu's surroundings: "classic", a built-in one (vr/MenuEnvs.gd) or
# "bg:<background id>" for a background from the background list
var vr_menu_env: String = "classic"
# the play area locked (5 quick presses of the recenter button, VRPlayer.gd):
# its placement (12 numbers, a Transform) and how far you looked down / up
var vr_play_lock: bool = false
var vr_play_lock_frame: Array = []
var vr_play_lock_pitch: float = 0.0
# VR graphics (vr/VRPlayer.gd apply_xr_settings): Meta Quest foveated rendering
# 0 off .. 3 high, display refresh rate (0 = the headset's own), render
# resolution (applies when VR starts) and glow (-1 = off on Quest, on on PC)
var vr_foveation: int = -1 # -1: Auto, by the render resolution (vr_foveation_now); 0 off .. 3 high
var vr_refresh: float = 0.0
# Settings > VR > Graphics > Unlock refresh rate: always the highest rate the
# headset offers, put back if the headset drops it (VRPlayer.apply_xr_settings)
var vr_refresh_unlock: bool = false
var vr_render_scale: float = 1.0
var vr_glow: int = -1
# Graphics that give way as the render resolution goes up. Every pixel above
# 100% is paid for again by anti-aliasing (each one drawn and stored twice,
# then blended down) and at the edges of the view; a picture drawn bigger than
# the lenses show is smoothed by that already, and its edges stay as detailed
# with more foveation as they were at 100% with less. So with both on Auto,
# 150% costs the headset a good deal less than 2.25 times what 100% does.
var vr_msaa: int = -1 # anti-aliasing in VR: -1 Auto (off at a high render resolution), 0 off, 1 on
var vr_scale_active: float = 1.0 # the render resolution VR started with (the setting applies at the next start)
const VR_MSAA_OFF_FROM := 1.2 # (render resolution: above it Auto turns anti-aliasing off, foveation to Medium)
const VR_FOV_HIGH_FROM := 1.55 # (above it Auto foveation is High)
const VR_BIG_EYE_PIXELS := 6500000.0 # (PC VR, where the headset's software sets the resolution: an eye image this big counts as high)

# is the picture VR draws well above the headset's own resolution?
func vr_res_high() -> bool:
	if OS.has_feature("quest") or fake_vr:
		return vr_scale_active > VR_MSAA_OFF_FROM
	if vr_interface != null:
		var size: Vector2 = vr_interface.get_render_targetsize()
		return size.x * size.y > VR_BIG_EYE_PIXELS
	return false

# the foveated rendering level in use (0 off .. 3 high)
func vr_foveation_now() -> int:
	if vr_foveation >= 0:
		return int(clamp(vr_foveation, 0, 3))
	# (Auto: Low at the normal render resolution, more as it goes up. It was
	# High on the Meta Quest at every resolution for a while (nov25-2026-a): the
	# headset keeps a dynamic level near the most it's allowed, so the view
	# looked very pixelated. "Best frame rate" still picks High.)
	if vr_scale_active > VR_FOV_HIGH_FROM:
		return 3
	return 2 if vr_scale_active > VR_MSAA_OFF_FROM else 1

func vr_msaa_on() -> bool:
	return vr_msaa == 1 or (vr_msaa < 0 and not vr_res_high())

func apply_vr_msaa():
	if not vr:
		return
	var vp := get_viewport()
	var want: int = int(ProjectSettings.get_setting("rendering/quality/filters/msaa")) if vr_msaa_on() else Viewport.MSAA_DISABLED
	if want != Viewport.MSAA_DISABLED and vr_msaa == 1:
		want = int(max(want, Viewport.MSAA_2X))
	if vp.msaa != want:
		vp.msaa = want
		trail("VR anti-aliasing %s (render resolution %d%%)" % ["on" if want != Viewport.MSAA_DISABLED else "off", int(round(vr_scale_active * 100.0))])
# VR songs on the plain VOID background. On by default on the Meta Quest (a
# new install; a saved setting is kept): with the "Best frame rate" button's
# other choices (foveation High, glow off, 100%), so the headset holds its
# refresh rate in songs from the first start (the store's review measures a
# first start, and saw the frame rate swing round 60: VRC.Quest.Performance.1)
var vr_simple_bg: bool = OS.has_feature("quest")

# --- Passthrough (Meta Quest; Settings > VR > Graphics) -----------------------------
# Your real room is the background, in the menu and in songs: the headset's
# cameras show through wherever the game draws nothing. The game's own
# surroundings (the song's background, the menu's environment) are left out;
# the menu screen, the grid, notes, cursor, HUD and your hands are drawn over
# the room as solid as ever.
#
# How: the OpenXR plugin starts the headset's passthrough layer under the
# game's picture (XR_FB_passthrough), the main viewport is given a see-through
# background, and every environment's background becomes "clear" (VRPlayer.gd
# does that and hides the song's background; vrmenu.gd leaves its room out).
# The Quest app asks for the feature in its manifest (export_presets.cfg,
# xr_features/passthrough: optional). Nothing here on PC VR.
# (Glow and the other screen effects don't run on a see-through picture: the
# engine skips them.)
var vr_passthrough: bool = false # the setting
var vr_passthrough_active: bool = false # it is on right now
signal vr_passthrough_changed
var _vr_pt_retry := false

func vr_passthrough_can() -> bool:
	return vr and vr_xr_config != null and vr_xr_config.has_method("is_passthrough_supported") and bool(vr_xr_config.is_passthrough_supported())

func apply_vr_passthrough():
	if not vr:
		return
	var want: bool = vr_passthrough and vr_passthrough_can()
	var vp: Viewport = get_tree().root
	if want and not vr_passthrough_active:
		vp.transparent_bg = true # (before it starts: the plugin looks for it)
		if not bool(vr_xr_config.start_passthrough()):
			vp.transparent_bg = false
			want = false
			trail("VR passthrough: the headset didn't start it%s" % ("" if _vr_pt_retry else ", trying once more in a moment"))
			if not _vr_pt_retry:
				# (right after VR starts the headset may not be ready for it yet)
				_vr_pt_retry = true
				get_tree().create_timer(2.0).connect("timeout", self, "apply_vr_passthrough")
			else:
				Globals.notify(Globals.NOTIFY_WARN, "The headset didn't start passthrough. Check that the app may use it (the headset's settings), then switch it on again in Settings > VR.", "VR")
	elif not want and vr_passthrough_active:
		vr_xr_config.stop_passthrough()
		vp.transparent_bg = false
	if want == vr_passthrough_active:
		return
	vr_passthrough_active = want
	trail("VR passthrough %s" % ("on" if want else "off"))
	emit_signal("vr_passthrough_changed")
# the pointer beam (vr/Pointer.gd): thickness (x the default), colour, rainbow
var vr_beam_width: float = 1.0
var vr_beam_color: Color = Color(0, 1, 1, 0.63)
var vr_beam_rainbow: bool = false
# Settings > VR > Pointer > Hide the beam: no beam from the hand (pointing still works)
var vr_hide_beam: bool = false
# in songs the beam ends on the cursor (kept inside the grid) instead of
# going on past the grid's edges
var vr_lock_beam: bool = false
# Settings > VR > Pointer: turning the controller moves the cursor as far as
# that angle looks from your eyes (NoteManager.do_vr_cursor). Your hand is
# closer to the grid than your eyes, so without it a hitbox is a bigger
# target for your wrist than it looks, and feels bigger than on PC.
var vr_aim_from_eyes: bool = true
var vr_xr_config = null # the OpenXR plugin's settings object (Quest)
# VR controller buttons (Settings > VR): action -> up to two button numbers
var vr_binds := {}
const VR_BUTTONS := [["Trigger", 15], ["Grip", 2], ["A / X", 7], ["B / Y", 1], ["Thumbstick press", 14], ["Menu", 3]]
const VR_ACTIONS := [["vr_click", "Click / select"], ["pause", "Pause"], ["give_up", "Give up (hold)"], ["retry", "Retry"], ["vr_recenter", "Recenter"], ["vr_switch_hands", "Switch hands"]]
const VR_DEFAULT_BINDS := {"vr_click": [15], "pause": [14, 1], "give_up": [2], "retry": [], "vr_recenter": [7], "vr_switch_hands": [3]}
var vr_menu = null   # the menu screen in VR (vrmenu.tscn PointerScreen)


var queue_active: bool = false
var queue_pos: int = 0
var song_queue: Array = []
var just_ended_queue: bool = false
var queue_end_type: int = Globals.END_FAIL
var queue_end_misses: int
var queue_end_hits: int
var queue_end_total_notes: int
var queue_end_position: float
var queue_end_pause_count: int
var queue_end_accuracy_str: String
var queue_end_time_str: String
var queue_end_length: float
var queue_end_combo: int



var miss_snd: AudioStream
var hit_snd: AudioStream
var fail_snd: AudioStream
var pb_snd: AudioStream
var menu_bgm: AudioStream

var normal_pb_sound
var def_miss_snd: AudioStream
var def_hit_snd: AudioStream
var def_fail_snd: AudioStream
var def_pb_snd: AudioStream
var def_menu_bgm: AudioStream

# The menu music: the songs come from the Chromia server the first time
# (scripts/MenuMusic.gd keeps them in user://caches/menu_music; they were 15 MB
# of every download and install) and play one after another in a random order
# (scripts/ui/menu/buttons/PlaySong.gd). Every song plays once before any
# repeats, and a new round never starts with the song that just played. The
# order carries on when you come back to the menu after a song. A custom menu
# song (user://menu.ogg / .mp3 / .wav) replaces them and loops, as before.
# The scripts of everything in the menu, kept loaded once it has been open.
# Without this they were freed with the menu and read and compiled again every
# time it opened (after each song): about half of the menu's opening time.
var _kept_scripts := {}
func keep_scripts(root: Node):
	if root == null or not is_instance_valid(root):
		return
	var stack := [root]
	while not stack.empty():
		var n: Node = stack.pop_back()
		var sc = n.get_script()
		if sc != null and not _kept_scripts.has(sc):
			_kept_scripts[sc] = true
		for c in n.get_children():
			stack.append(c)

var _menu_bag: Array = []
var _menu_last: String = ""
var _menu_seeded: bool = false

# Which menu song is next: its file, "" when none is here yet. On the main
# thread only: it looks in the scene tree (MenuMusic) and changes the bag.
# The menu used to do this on its song-reading thread, every time it opened,
# while the main thread was still putting the menu into the tree.
func next_menu_track_path() -> String:
	var have: Array = load("res://scripts/MenuMusic.gd").get_or_start().ready_paths()
	if have.empty():
		return "" # (none downloaded yet: PlaySong starts when one is)
	for p in _menu_bag.duplicate():
		if not have.has(p):
			_menu_bag.erase(p)
	if _menu_bag.empty():
		if not _menu_seeded:
			randomize()
			_menu_seeded = true
		_menu_bag = have.duplicate()
		_menu_bag.shuffle()
		if _menu_bag.size() > 1 and _menu_bag[0] == _menu_last:
			_menu_bag.push_back(_menu_bag.pop_front())
	var path: String = _menu_bag.pop_front()
	_menu_last = path
	return path

# A menu song read from its file (fine on a thread: nothing shared is touched)
func load_menu_track(path: String) -> AudioStream:
	if path == "":
		return null
	if path.begins_with("res://"):
		# (a song that comes with the game: December's)
		var own = load(path)
		if own is AudioStreamOGGVorbis or own is AudioStreamMP3:
			own.loop = false
		return own if own is AudioStream else null
	var s = Globals.audioLoader.load_file(path)
	if s == Globals.error_sound or not (s is AudioStream):
		return null
	if s is AudioStreamOGGVorbis or s is AudioStreamMP3:
		s.loop = false # the next song follows instead
	return s

func next_menu_track() -> AudioStream:
	return load_menu_track(next_menu_track_path())


var fail_asp: AudioStreamPlayer = AudioStreamPlayer.new()


var ignore_controller_detection: bool = false


var expand_hud_onhr: bool = false

var _vr_checked: bool = false

func ensure_vr_checked():
	if _vr_checked or _vr_check_thread:
		return
	if not OS.can_use_threads():
		_vr_checked = true # no VR in a browser
		return
	_vr_check_thread = Thread.new()
	_vr_check_thread.start(self, "_check_vr_availability")

func _check_vr_availability(_userdata = null):
	var interface = ARVRServer.find_interface("OpenVR")
	if interface:
		vr_interface = interface
		vr_available = true
	call_deferred("_finish_vr_check")

func _finish_vr_check():
	if _vr_check_thread:
		_vr_check_thread.wait_to_finish()
		_vr_check_thread = null
	_vr_checked = true
	emit_signal("vr_status_checked")


# VR: the headset paces the frames, so no vsync to the monitor and no frame
# cap (a cap would only hold it back). Your desktop vsync / frame cap are kept
# in _desk_vsync / _desk_fps: loading settings or a profile during VR (which
# used to put vsync and a cap back, so the headset juddered) only stores them,
# and saving during VR saves those, not VR's.
var _desk_vsync: bool = true
var _desk_fps: int = 0
func apply_vr_pacing():
	if not vr:
		return
	get_viewport().hdr = false
	OS.vsync_enabled = false
	Engine.target_fps = 0 if OS.has_feature("quest") else 720

# Meta Quest: VR starts with the game (init.gd), before anything is loaded, so
# the headset shows a Loading panel at once. It used to show nothing until
# the whole game had loaded, a flat menu had been built and thrown away, and
# the VR menu had loaded after it: a long wait that looks like a frozen app.
# (A debug run with CHROMIA_BOOT_VR=1 does the same in pretend VR, to test.)
#
# vr_boot_hold: VR is up but the settings aren't read yet. VRPlayer waits with
# its first recenter until they are (a locked play area keeps its placement).
var vr_boot_hold: bool = false
var _vr_started_ms: int = 0

# Settings > VR > Render resolution goes up to 200% (it was 140%).
const VR_SCALE_MAX := 2.0
const VR_SCALE_TRY := "user://vr_scale_try.txt"
var _vr_scale_fell_back := 0.0

# The menu is up: a high render resolution started fine (or it didn't, and
# this start ran at 100%: the setting goes back to 150% and says so).
func vr_scale_menu_reached():
	var d := Directory.new()
	if d.file_exists(Globals.p(VR_SCALE_TRY)):
		d.remove(Globals.p(VR_SCALE_TRY))
	if _vr_scale_fell_back > 0.0:
		var was := _vr_scale_fell_back
		_vr_scale_fell_back = 0.0
		vr_render_scale = 1.5
		save_settings()
		trail("VR render resolution %d%% didn't reach the menu last time: 100%% now, setting back to 150%%" % int(round(was * 100.0)))
		Globals.call_deferred("notify", Globals.NOTIFY_WARN, "Render resolution %d%% didn't get to the menu last time, so this start runs at 100%% and the setting is back at 150%%." % int(round(was * 100.0)), "VR", 10)

func boot_vr_wanted() -> bool:
	if vr:
		return false
	if OS.has_feature("quest"):
		return true
	return OS.is_debug_build() and OS.get_environment("CHROMIA_BOOT_VR") == "1"

func start_vr_at_boot() -> bool:
	if vr:
		return true
	if not _settings_read:
		# the one setting the headset needs before VR starts (the rest are
		# applied when the settings are read: _vr_settings_ready)
		var f := File.new()
		var path: String = get_startup_settings_path()
		if f.file_exists(path) and f.open(path, File.READ) == OK:
			var parsed = JSON.parse(f.get_as_text())
			f.close()
			if parsed.error == OK and parsed.result is Dictionary:
				var rs = parsed.result.get("vr_render_scale")
				if rs is float or rs is int:
					vr_render_scale = clamp(float(rs), 0.5, VR_SCALE_MAX)
		# A render resolution above 150% that didn't get to the menu the last
		# time (the headset can't be reached to lower it then): 100% this time
		if vr_render_scale > 1.5:
			var guard := File.new()
			if guard.file_exists(Globals.p(VR_SCALE_TRY)):
				_vr_scale_fell_back = vr_render_scale
				vr_render_scale = 1.0
			elif guard.open(Globals.p(VR_SCALE_TRY), File.WRITE) == OK:
				guard.store_string(str(vr_render_scale))
				guard.close()
		vr_boot_hold = true
	start_vr(true)
	if not vr:
		vr_boot_hold = false
	return vr

# The settings are read (do_init), with VR already running since the start:
# what start_vr and VRPlayer took from them goes on now.
func _vr_settings_ready():
	if not vr_boot_hold:
		return
	vr_boot_hold = false
	if not vr:
		return
	apply_vr_binds()
	apply_vr_pacing()
	apply_vr_msaa()
	if is_instance_valid(vr_player):
		vr_player.update_primary_ray()
		vr_player.apply_hand()
		vr_player._restore_play_lock()
		# (the headset's graphics settings work on the eye images, which exist
		# only once VR has been drawing for a moment)
		var wait: float = 1.6 - (OS.get_ticks_msec() - _vr_started_ms) / 1000.0
		if wait > 0.0:
			get_tree().create_timer(wait).connect("timeout", vr_player, "apply_xr_settings")
		else:
			vr_player.apply_xr_settings()

func start_vr(at_boot: bool = false):

	if vr:
		print("VR already active")
		return

	print("VR START")
	var viewport = get_viewport()
	if OS.has_feature("quest"):
		vr_interface = ARVRServer.find_interface("OpenXR")
	if (Input.is_key_pressed(KEY_SHIFT) or at_boot) and not OS.has_feature("quest"):
		print("Enabling fake VR")
		OS.window_maximized = true
		fake_vr = true


		var ev = InputEventKey.new()
		ev.scancode = KEY_F
		InputMap.action_add_event("vr_switch_hands", ev)

		ev = InputEventMouseButton.new()
		ev.button_index = BUTTON_LEFT
		InputMap.action_add_event("vr_click", ev)
	else:

		if OS.has_feature("quest"):
			# the OpenXR plugin's settings: render resolution has to be set
			# before it starts, the rest (foveation, refresh rate) after
			var cfg_path0 := "res://addons/godot-openxr/config/OpenXRConfig.gdns"
			if ResourceLoader.exists(cfg_path0):
				vr_xr_config = load(cfg_path0).new()
				if vr_xr_config and vr_xr_config.has_method("set_render_target_size_multiplier"):
					vr_xr_config.set_render_target_size_multiplier(clamp(vr_render_scale, 0.5, VR_SCALE_MAX))
					vr_scale_active = clamp(vr_render_scale, 0.5, VR_SCALE_MAX)
		var vr_up: bool = vr_interface != null and vr_interface.initialize()
		if not vr_up and vr_interface != null and vr_render_scale > 1.5 and vr_xr_config and vr_xr_config.has_method("set_render_target_size_multiplier"):
			# (a picture this big may be more than the headset takes: once more at 100%)
			_vr_scale_fell_back = vr_render_scale
			vr_render_scale = 1.0
			vr_xr_config.set_render_target_size_multiplier(1.0)
			vr_scale_active = 1.0
			vr_up = vr_interface.initialize()
		if not vr_up:
			print("Failed to initialize VR!")
			Globals.notify(Globals.NOTIFY_ERROR, "Couldn't start VR. Make sure SteamVR is running and your headset is on, then try again.", "VR")
			return

		viewport.arvr = true
		if OS.has_feature("quest"):
			# the headset's colour space (the plugin's own config tells it)
			var cfg = vr_xr_config
			if cfg and cfg.has_method("keep_3d_linear"):
				viewport.keep_3d_linear = cfg.keep_3d_linear()

		setup_controller_bindings()
	vr = true
	_vr_started_ms = OS.get_ticks_msec()
	if vr_passthrough:
		call_deferred("apply_vr_passthrough") # (Settings > VR: your room as the background)
	apply_render_res() # (VR has its own picture: the window is drawn as it is)
	if fake_vr:
		vr_scale_active = clamp(vr_render_scale, 0.5, VR_SCALE_MAX)
	apply_vr_msaa()
	trail("VR started (%s)" % ("fake" if fake_vr else vr_interface.get_name() if vr_interface else "?"))
	_vr_watch_session()
	_desk_vsync = OS.vsync_enabled
	_desk_fps = Engine.target_fps
	apply_vr_pacing()
	var vr_av = load("res://vr/VRPlayer.tscn").instance()
	rootg.add_child(vr_av)
	vr_av.name = "VRPlayer"
	vr_player = vr_av

	menu_target = "res://vr/vrmenu.tscn"
	if at_boot:
		return # (the loading screen is up already and goes on to the VR menu: init.gd)
	get_tree().change_scene("res://scenes/loaders/menuload.tscn")

# VR: an error screen (flat window only) goes back to the menu (vr/VRNotice.gd)
func vr_back_to_menu():
	if not vr:
		return
	var cs = get_tree().current_scene
	if cs != null and cs.filename.begins_with("res://scenes/errors/"):
		get_tree().change_scene("res://scenes/loaders/menuload.tscn")

# The menu (menu2.tscn): at /root/Menu, or in VR on the floating screen
# (vrmenu.tscn). path is inside it ("Main/Maps/..."); "" gives the menu.
func menu_node(path: String = "") -> Node:
	var r = get_tree().root
	var m = r.get_node_or_null("Menu")
	if m == null:
		m = r.get_node_or_null("VRMenuHolder/PointerScreen/Viewport/Menu")
	if m == null or path == "":
		return m
	return m.get_node_or_null(path)

# Mouse position for menu code. In VR the menu is on its own screen and the
# window's mouse means nothing there: use where the controller points.
func menu_mouse(ci: CanvasItem) -> Vector2:
	if vr and is_instance_valid(vr_menu) and ci.get_viewport() != get_tree().root:
		return vr_menu.last_screen_pos
	return ci.get_global_mouse_position()

# The mouse wheel is over a window drawn on top of the menu (the Spectate
# window and its chat, the Online panel, Friends, filters...: the Controls in
# the "wheel_blocker" group), so the map list under it leaves the wheel alone.
# (The map lists read the wheel in _input, which every event reaches.)
func wheel_blocked(ci: CanvasItem) -> bool:
	for n in get_tree().get_nodes_in_group("wheel_blocker"):
		if n is Control and n.is_visible_in_tree() and n.get_viewport() == ci.get_viewport() and n.get_global_rect().has_point(menu_mouse(n)):
			return true
	return false

func setup_controller_bindings():
	apply_vr_binds()

func vr_bind(action: String) -> Array:
	var out := []
	for b in vr_binds.get(action, VR_DEFAULT_BINDS.get(action, [])):
		if int(b) >= 0 and not out.has(int(b)):
			out.append(int(b))
	return out

# Puts the VR controller buttons (vr_binds) into the input actions. Only the
# events added here (any controller, device -1, or the ones in _vr_bind_events)
# are replaced; keyboard, mouse and normal gamepad bindings stay.
#
# Hand tracking (Meta Quest, VRPlayer.gd): a tracked hand is a controller of its
# own whose pinches come in as buttons (index = A / X, middle = B / Y, ring =
# trigger, little = grip, menu gesture = menu), and as "any controller" they'd
# recenter, pause and give up whenever a finger touched the thumb. While a hand
# is tracked the binds go on each real controller by itself instead, and a
# hand only clicks (index pinch) and pauses (the left hand's menu gesture).
var _vr_bind_events := [] # [action, event] for one device, from the last apply_vr_binds

func vr_hand_joys() -> Array:
	var out := []
	if not vr:
		return out
	for d in Input.get_connected_joypads():
		var n: String = Input.get_joy_name(d)
		if n == "Tracked Left Hand" or n == "Tracked Right Hand":
			out.append(d)
	return out

func apply_vr_binds():
	var hands := vr_hand_joys()
	var devices := [-1] # any controller
	if not hands.empty():
		devices = []
		for d in Input.get_connected_joypads():
			if not hands.has(d):
				devices.append(d)
	for a in VR_ACTIONS:
		var action: String = a[0]
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for ev in InputMap.get_action_list(action):
			if (ev is InputEventJoypadButton or ev is InputEventJoypadMotion) and ev.device == -1:
				InputMap.action_erase_event(action, ev)
	# (after the "any controller" ones: erasing one device's event takes the
	# first event that matches it, and an "any controller" one would)
	for pair in _vr_bind_events:
		if InputMap.has_action(pair[0]) and InputMap.action_has_event(pair[0], pair[1]):
			InputMap.action_erase_event(pair[0], pair[1])
	_vr_bind_events = []
	for a in VR_ACTIONS:
		var action: String = a[0]
		for b in vr_bind(action):
			for dev in devices:
				var e := InputEventJoypadButton.new()
				e.device = dev
				e.button_index = b
				_add_vr_bind(action, e)
				# trigger and grip also as their analog axes (a half pull counts)
				if b == JOY_VR_TRIGGER or b == JOY_VR_GRIP:
					var m := InputEventJoypadMotion.new()
					m.device = dev
					m.axis = JOY_VR_ANALOG_TRIGGER if b == JOY_VR_TRIGGER else JOY_VR_ANALOG_GRIP
					m.axis_value = 1.0
					_add_vr_bind(action, m)
	for d in hands:
		for pair in [["vr_click", 7], ["pause", 3]]: # (index pinch, menu gesture)
			var e := InputEventJoypadButton.new()
			e.device = d
			e.button_index = pair[1]
			_add_vr_bind(pair[0], e)

func _add_vr_bind(action: String, e: InputEvent):
	InputMap.action_add_event(action, e)
	if e.device != -1:
		_vr_bind_events.append([action, e])

func prepare_queue():
	record_replays = false
	queue_active = true
	just_ended_queue = false
	queue_pos = 0

	queue_end_type = Globals.END_FAIL
	queue_end_misses = 0
	queue_end_hits = 0
	queue_end_total_notes = 0
	queue_end_position = 0
	queue_end_pause_count = 0
	queue_end_length = 0
	queue_end_combo = 0
	for s in song_queue:
		queue_end_length += s.last_ms

func get_next():
	queue_pos += 1
	print(queue_pos)

	queue_end_type = song_end_type
	queue_end_misses += song_end_misses
	queue_end_hits += song_end_hits
	queue_end_total_notes += song_end_total_notes
	queue_end_position += clamp(song_end_position, 0, selected_song.last_ms)
	queue_end_pause_count += song_end_pause_count

	queue_end_combo += song_end_combo

	if song_end_type == Globals.END_GIVEUP or queue_pos == song_queue.size():
		print("all done!")
		just_ended_queue = true
		queue_active = false
		return null

	return song_queue[queue_pos]


# Writes how long each loading step took to the log (logs/godot.log), so slow
# startups can be tracked down.
var _stage_name: String = ""
var _stage_start: int = 0
func _log_stage(name, _extra = null):
	var now := OS.get_ticks_msec()
	var first_line := String(name).split("\n")[0]
	if first_line == _stage_name:
		return
	if _stage_name != "":
		print("[startup] %s: %d ms" % [_stage_name, now - _stage_start])
	_stage_name = first_line
	_stage_start = now

func _ready():
	# (unticked checkboxes get a visible edge: before any menu exists, so nothing has to redraw)
	load("res://scripts/ui/menu/MenuStyle.gd").visible_checkboxes(load("res://uitheme.tres"))
	detect_device()
	_trail_start()
	Input.connect("joy_connection_changed", self, "_on_joy_connection")
	var sm = load("res://scripts/StreamMode.gd").new() # (Streaming Mode: a frame limit that leaves room for Discord / OBS)
	sm.name = "StreamMode"
	add_child(sm)
	# iOS: a downloaded update got this far; don't throw it away if this start is cut short
	if PackUpdate.loaded_version != "":
		load("res://scripts/PackGuard.gd").started(PackUpdate.loaded_version)
	# Closing the window goes through quit_game() too (see there).
	get_tree().set_auto_accept_quit(false)
	get_tree().connect("screen_resized", self, "apply_render_res") # (the size drawn at follows the window's)
	connect("init_stage_reached", self, "_log_stage")
	fail_asp.bus = "OtherSound"
	call_deferred("add_child", fail_asp)
	pause_mode = PAUSE_MODE_PROCESS
	Globals.connect("console_sent", self, "_console")

	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Master"), linear2db(0.5))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), linear2db(0.5))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("HitSound"), linear2db(0.3))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("MissSound"), linear2db(0.6))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("FailSound"), linear2db(0.6))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("PBSound"), linear2db(0.6))

func set_borderless_windowed(enabled: bool):
	OS.window_borderless = enabled
	if enabled:
		OS.window_fullscreen = false
		OS.window_maximized = false
		OS.window_position = Vector2.ZERO
		OS.window_size = OS.get_screen_size() + Vector2(1, 1)
	else:
		var restored_size = Vector2(
			ProjectSettings.get_setting("display/window/size/width"),
			ProjectSettings.get_setting("display/window/size/height")
		)
		OS.window_size = restored_size
		OS.window_position = (OS.get_screen_size() - restored_size) / 2

func _process(delta):

	rainbow_t = fmod(rainbow_t + (delta * 0.5), 10)

	note_spin_t = fmod(note_spin_t + (delta * 0.5), 360)

	if Input.is_action_just_pressed("fullscreen"):
		# (Fullscreen; Borderless Windowed just goes off)
		if OS.window_borderless and not OS.window_fullscreen:
			set_borderless_windowed(false)
		else:
			OS.window_fullscreen = not OS.window_fullscreen
	if Input.is_action_just_pressed("quit_game"):
		quit_game()
	if _post_death_retry_armed and Input.is_action_just_pressed("retry"):
		_post_death_retry_armed = false
		get_tree().change_scene("res://scenes/loaders/songload.tscn")
	if is_instance_valid(volume_canvas):
		if volume_fade_timer > 0:
			volume_fade_timer -= delta
			volume_label.modulate.a = lerp(volume_label.modulate.a, 1.0, 15 * delta)
		else:
			volume_label.modulate.a = lerp(volume_label.modulate.a, 0.0, 5 * delta)

var volume_canvas: CanvasLayer
var volume_label: Control # (the little square: scripts/ui/VolumeSquare.gd)
var volume_percent: float = 1.0
var volume_fade_timer: float = 0.0

# Alt held, for Alt + scroll (volume). Not Input.is_key_pressed(KEY_ALT): after
# Alt-Tab the game misses Alt being let go and that stays on, so every scroll
# changed the volume (up to very loud) and lists wouldn't scroll. Pressed
# after the window got focus, and the scroll itself says Alt is down.
var _alt_down := false

func alt_held(event = null) -> bool:
	if event is InputEventWithModifiers and not event.alt:
		return false
	return _alt_down

func _input(event):
	if _vr_unfocused and event is InputEventJoypadButton and event.pressed:
		_vr_got_focus("a controller button")
	if event is InputEventKey and event.scancode == KEY_ALT and not event.echo:
		_alt_down = event.pressed
	if alt_held(event):
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == BUTTON_WHEEL_UP:
				_change_volume(0.05)
				get_tree().set_input_as_handled()
			elif event.button_index == BUTTON_WHEEL_DOWN:
				_change_volume(-0.05)
				get_tree().set_input_as_handled()

	if event is InputEventKey and event.pressed and not event.echo and event.scancode == KEY_D and event.control and event.alt and event.shift:
		_advertise_game()

func _advertise_game():
	if not ProjectSettings.get_setting("application/config/discord_rpc"):
		return
	var activity = Discord.Activity.new()
	activity.set_type(Discord.ActivityType.Playing)
	activity.set_details("Join us Now")
	activity.set_state("discord.gg/Hs2E5w5N68")
	var assets = activity.get_assets()
	assets.set_large_image(Globals.DISCORD_ICON)
	Discord.activity_manager.update_activity(activity)

func _change_volume(amount: float):
	if not is_instance_valid(volume_canvas):
		_spawn_volume_ui()
	volume_percent = stepify(clamp(volume_percent + amount, 0.0, 1.0), 0.05)

	AudioServer.set_bus_volume_db(0, linear2db(volume_percent))

	volume_label.set_value(volume_percent)
	volume_fade_timer = 2.0

func _spawn_volume_ui():
	volume_canvas = CanvasLayer.new()
	volume_canvas.layer = 100

	volume_label = load("res://scripts/ui/VolumeSquare.gd").new()

	volume_label.modulate.a = 0.0

	volume_canvas.add_child(volume_label)
	add_child(volume_canvas)

	volume_percent = stepify(clamp(db2linear(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master"))), 0.0, 1.0), 0.05)


var desync_alerts: bool = false
var disable_desync: bool = false
func _console(cmd: String, args: String):
	match cmd:
		"queue":
			var ids = args.split(" ", false)
			if ids.size() == 0:
				if song_queue.size() == 0:
					console_cmd_error("Must specify at least 1 map id")
					return
				else:
					Globals.notify(Globals.NOTIFY_SUCCEED, "reactivated queue")
					prepare_queue()
					return
			else:
				var maps = []
				for id in ids:
					var song = registry_song.get_item(id)
					if song: maps.append(song)
					else: Globals.notify(Globals.NOTIFY_ERROR, "No song found with id %s" % [id], "Error")
				if maps.size() == 0:
					console_cmd_error("No valid maps specified")
					return
				select_song(maps[0])
				song_queue = maps
				prepare_queue()
				Globals.notify(Globals.NOTIFY_SUCCEED, "queue OK")
		"play":
			get_tree().change_scene("res://scenes/loaders/songload.tscn")
		"desyncalerts":
			Globals.notify(Globals.NOTIFY_SUCCEED, "Enabled desync alerts", "Success")
			desync_alerts = true
		"disablesync":
			Globals.notify(Globals.NOTIFY_SUCCEED, "Disabled desync checks", "Success")
			disable_desync = true


func console_cmd_error(body: String):
	Globals.confirm_prompt.s_alert.play()
	Globals.confirm_prompt.open(body, "Error", [{text = "OK"}])
	yield(Globals.confirm_prompt, "option_selected")
	Globals.confirm_prompt.s_back.play()
	Globals.confirm_prompt.close()
# Discord: which device you play on (the icon's hover text), and a clock from
# when what you're doing started
func rpc_device_text() -> String:
	if vr:
		return "Playing in VR"
	if device("mobile"):
		return "Playing on a phone"
	if OS.has_feature("JavaScript"):
		return "Playing in the browser"
	return "Playing on PC"

func _rpc_send(details: String, state: String, started: int = 0):
	if not ProjectSettings.get_setting("application/config/discord_rpc"):
		return
	var activity = Discord.Activity.new()
	activity.set_type(Discord.ActivityType.Playing)
	activity.set_details(details.left(120))
	activity.set_state(state.left(120))
	if started > 0:
		activity.set_start(started)
	var assets = activity.get_assets()
	assets.set_large_image(Globals.DISCORD_ICON)
	assets.set_large_text(rpc_device_text())
	Discord.activity_manager.update_activity(activity)

# Discord while spectating: "Spectating <player>", and the song
func update_rpc_spectating(who: String):
	_rpc_send(("Spectating %s" % who) if who != "" else "Spectating", String(selected_song.name) if selected_song != null else "", OS.get_unix_time())

# Discord in the map editor: "Mapping: <map>", or who you map it with
var _rpc_map_sig := ""
func update_rpc_mapping(title: String, with_names: Array = []):
	var sig := title + "|" + PoolStringArray(with_names).join(",")
	if sig == _rpc_map_sig:
		return
	_rpc_map_sig = sig
	var state := "Making a map"
	if not with_names.empty():
		state = "Mapping together with %s" % PoolStringArray(with_names).join(", ")
	_rpc_send("Mapping: %s" % (title if title != "" else "a new map"), state, OS.get_unix_time())

func clear_rpc_mapping():
	_rpc_map_sig = ""

func update_rpc_song():
	if not ProjectSettings.get_setting("application/config/discord_rpc") or selected_song == null: return
	var txt = ""
	var mods = []
	if mod_nofail: mods.append("Nofail")
	if mod_speed_level != Globals.SPEED_NORMAL:
		match mod_speed_level:
			Globals.SPEED_MMMM: mods.append("Speed----")
			Globals.SPEED_MMM: mods.append("Speed---")
			Globals.SPEED_MM: mods.append("Speed--")
			Globals.SPEED_M: mods.append("Speed-")
			Globals.SPEED_P: mods.append("Speed+")
			Globals.SPEED_PP: mods.append("Speed++")
			Globals.SPEED_PPP: mods.append("Speed+++")
			Globals.SPEED_PPPP: mods.append("Speed++++")
			Globals.SPEED_CUSTOM: mods.append("Speed %s%%" % [Globals.speed_multi[Globals.SPEED_CUSTOM] * 100])
	if mod_sudden_death: mods.append("SuddenDeath")
	if mod_extra_energy: mods.append("Energy+")
	if mod_no_regen: mods.append("NoRegen")
	if mod_mirror_x or mod_mirror_y:
		var mirrorst = "Mirror"
		if Rhythia.mod_mirror_x: mirrorst += "X"
		if Rhythia.mod_mirror_y: mirrorst += "Y"
		mods.append(mirrorst)
	if mod_ghost: mods.append("Ghost")
	if mod_nearsighted: mods.append("Nearsight")
	if mod_hardrock: mods.append("Hard Rock")
	if mod_blox_saber: mods.append("Blox Saber")
	if mod_drunk: mods.append("Drunk")
	if mod_rotate_right: mods.append("Rotate Right")
	if mod_rotate_left: mods.append("Rotate Left")
	if mod_flip_right: mods.append("Flip Right")
	if mod_flip_left: mods.append("Flip Left")
	if mod_harderrock: mods.append("Harder Rock")
	if mod_hard_mode: mods.append("Hard Mode")
	if mod_flashlight: mods.append("Flashlight")
	if mod_true_flashlight: mods.append("True Flashlight")
	if mod_reverse: mods.append("Reverse")
	if mod_360: mods.append("360%s%s" % [" Shuffle" if mod_360_shuffle else "", "" if is_equal_approx(float(Rhythia.mod_360_speed), 1.0) else " x%s" % Rhythia.mod_360_speed]) # (no "x1" at normal speed)
	if mod_strobe: mods.append(("Strobe!!!"))
	if replay.autoplayer: mods.append("Auto")

	if mods.size() == 0: txt = "No modifiers!!"
	else:
		for i in range(mods.size()):
			if i != 0: txt += ", "
			txt += mods[i]

	var details: String = String(selected_song.name)
	if replaying:
		details = "Watching a replay: " + details
	var lm = get_node_or_null("/root/LobbyManager")
	if lm != null and lm.lobby_active and not lm.watch_mode:
		txt += "  ·  in a lobby (%d players)" % max(1, lm.players.size())
	_rpc_send(details, txt, OS.get_unix_time())

func get_stream_with_default(path: String, default: AudioStream) -> AudioStream:
	path = Globals.p(path)
	var file: File = File.new()
	if file.file_exists(path + ".ogg"): path += ".ogg"
	elif file.file_exists(path + ".mp3"): path += ".mp3"
	elif file.file_exists(path + ".wav"): path += ".wav"
	if file.file_exists(path):
		if not path.begins_with("res://"):
			var stream = Globals.audioLoader.load_file(path)
			if stream and stream is AudioStream: return stream
		else:
			var mf: AudioStream = load(path) as AudioStream
			if mf is AudioStream:
				if mf is AudioStreamOGGVorbis or mf is AudioStreamMP3: mf.loop = false
				elif mf is AudioStreamSample: mf.loop_mode = AudioStreamSample.LOOP_DISABLED
				return mf
	return default



var mod_extra_energy: bool = false setget set_mod_extra_energy
var mod_no_regen: bool = false setget set_mod_no_regen
var mod_speed_level: int = Globals.SPEED_NORMAL setget set_mod_speed_level
var mod_nofail: bool = false setget set_mod_nofail
var mod_mirror_x: bool = false setget set_mod_mirror_x
var mod_mirror_y: bool = false setget set_mod_mirror_y
var mod_nearsighted: bool = false setget set_mod_nearsighted
var mod_ghost: bool = false setget set_mod_ghost
var mod_sudden_death: bool = false setget set_mod_sudden_death
var mod_chaos: bool = false setget set_mod_chaos
var mod_earthquake: bool = false setget set_mod_earthquake
var mod_360: bool = false setget set_mod_360
# 360 Shuffle (scripts/game/Spin360.gd): the 360 mod with its speed and
# direction changing, the same way every time for a map. On with 360 only:
# turning it on turns 360 on, turning 360 off turns it off.
var mod_360_shuffle: bool = false setget set_mod_360_shuffle
var mod_360_speed: float = 1 setget _set_mod_360_speed
var mod_strobe: bool = false setget _set_mod_strobe
var mod_hardrock: bool = false setget set_mod_hardrock
# Harder Rock: Hard Rock spread wider (notes further out, the cursor can go
# further, a tighter hit window). Only one of the two is on at a time.
var mod_harderrock: bool = false setget set_mod_harderrock
const HARDROCK_SPREAD = 1.35
const HARDERROCK_SPREAD = 1.7
# either Hard Rock is on
func hr_on() -> bool:
	return mod_hardrock or mod_harderrock
# how far the notes spread from the grid's middle (1: no Hard Rock)
func hr_spread() -> float:
	return HARDERROCK_SPREAD if mod_harderrock else (HARDROCK_SPREAD if mod_hardrock else 1.0)
# how much further past the grid's edge the cursor can go (Hard Rock 0.6)
func hr_reach() -> float:
	return 0.6 * (hr_spread() - 1.0) / (HARDROCK_SPREAD - 1.0)
# Hard Mode: notes are drawn smaller and their hitbox shrinks by the same amount.
const HARD_MODE_SCALE = 0.75
var mod_hard_mode: bool = false setget set_mod_hard_mode
# Flashlight: everything is dark except a circle around the cursor.
var mod_flashlight: bool = false setget set_mod_flashlight
# True Flashlight: Flashlight whose circle closes in as your combo grows
# (scripts/game/Flashlight.gd). One or the other, like Hard Rock / Harder Rock.
var mod_true_flashlight: bool = false setget set_mod_true_flashlight
func flashlight_on() -> bool:
	return mod_flashlight or mod_true_flashlight
# Reverse: the map played backwards, the song too (scripts/game/ReverseSong.gd); never ranked
var mod_reverse: bool = false setget set_mod_reverse
# Blox Saber: pause as often as you like (no second of wait after unpausing:
# NoteManager pause_cooldown). Scores aren't sent (report_map_completion) and
# give no RP (offline_rp_rules_ok); local bests are kept apart ("m_blox").
var mod_blox_saber: bool = false setget set_mod_blox_saber
# Drunk: the picture sways, waves and doubles (scripts/game/Drunk.gd); the
# mouse moves the cursor as always. Scores aren't sent, like Blox Saber.
var mod_drunk: bool = false setget set_mod_drunk
# Rotate Right / Rotate Left (Rotate.gd): the playfield turns slowly, one way
# or the other (only one of the two is on at a time)
var mod_rotate_right: bool = false setget set_mod_rotate_right
var mod_rotate_left: bool = false setget set_mod_rotate_left
# Flip Right / Flip Left (flip_note_xy): the map turned a quarter turn to the
# right or left, the way Mirror X flips it (only one of the two at a time)
var mod_flip_right: bool = false setget set_mod_flip_right
var mod_flip_left: bool = false setget set_mod_flip_left
# a co-op lobby's round is being played (LobbyManager game_started; not a
# setting: off again in any song outside a lobby, songload.gd)
var coop_now: bool = false
var song_end_coop: bool = false # the play that just ended was a co-op one (Game.end)
var reverse_stream: AudioStream = null # (the song backwards, made on the loading screen)
var reverse_length_ms: float = 0.0
var reverse_song_id: String = ""
var lb_device: String = "" # the leaderboards' device dropdown (scripts/ui/LbModes.gd): "" all, pc, vr (Quest too), spin, mobile

var start_offset: float = 0 setget _set_start_offset
var note_hitbox_size: float = 1.14 setget _set_hitbox_size
var hitwindow_ms: float = 55 setget _set_hitwindow
var custom_speed: float = 1 setget _set_custom_speed

var health_model: int = Globals.HP_SOUNDSPACE setget _set_health_model
var grade_system: int = Globals.GRADE_SSP setget _set_grade_system
var visual_mode: bool = false setget set_visual_mode
var invert_mouse: bool = false setget set_invert_mouse
var disable_pausing: bool = false
var speed_hitwindow: bool = true
var restart_on_death: bool = false
# Settings > Gameplay: a break that can be skipped (the timer's "TO SKIP") is
# skipped by itself after a moment, as if the key was pressed (NoteManager.gd).
# Not in a lobby (the host's skip moves everyone) or while watching someone.
var auto_skip: bool = false
var death_slowdown_enabled: bool = false
const DEATH_SLOWDOWN_DURATION_SEC: float = 1.5

var _post_death_retry_armed: bool = false

func arm_post_death_quick_restart():
	_post_death_retry_armed = true

func disarm_post_death_quick_restart():
	_post_death_retry_armed = false


func set_mod_extra_energy(v: bool):
	if v:
		mod_sudden_death = false
		mod_nofail = false
		visual_mode = false # (Visual Map Mode needs No Fail)
	mod_extra_energy = v; emit_signal("mods_changed")
func set_mod_no_regen(v: bool):
	if v:
		mod_sudden_death = false
		mod_nofail = false
		visual_mode = false
	mod_no_regen = v; emit_signal("mods_changed")
func set_mod_speed_level(v: int):
	mod_speed_level = v; emit_signal("mods_changed"); emit_signal("speed_mod_changed")
func set_mod_nofail(v: bool):
	if v:
		mod_extra_energy = false
		mod_no_regen = false
		mod_sudden_death = false
	else:
		visual_mode = false
	mod_nofail = v; emit_signal("mods_changed")
func set_mod_mirror_x(v: bool):
	mod_mirror_x = v; emit_signal("mods_changed")
func set_mod_mirror_y(v: bool):
	mod_mirror_y = v; emit_signal("mods_changed")
func set_mod_nearsighted(v: bool):
	mod_nearsighted = v; emit_signal("mods_changed")
func set_mod_ghost(v: bool):
	mod_ghost = v; emit_signal("mods_changed")
func set_mod_sudden_death(v: bool):
	if v:
		mod_extra_energy = false
		mod_no_regen = false
		mod_nofail = false
		visual_mode = false
	mod_sudden_death = v; emit_signal("mods_changed")

func set_mod_chaos(v: bool):
	mod_chaos = v; emit_signal("mods_changed")
func set_mod_earthquake(v: bool):
	mod_earthquake = v; emit_signal("mods_changed")
func set_mod_360(v: bool):
	mod_360 = v
	if not v: mod_360_shuffle = false
	emit_signal("mods_changed")
func set_mod_360_shuffle(v: bool):
	mod_360_shuffle = v
	if v: mod_360 = true
	emit_signal("mods_changed")
func _set_mod_360_speed(v: float):
	mod_360_speed = v; emit_signal("mods_changed")
func _set_mod_strobe(v: bool):
	mod_strobe = v; emit_signal("mods_changed")
func set_mod_hardrock(v: bool):
	mod_hardrock = v
	if v: mod_harderrock = false
	emit_signal("mods_changed")
func set_mod_harderrock(v: bool):
	mod_harderrock = v
	if v: mod_hardrock = false
	emit_signal("mods_changed")
func set_mod_hard_mode(v: bool):
	mod_hard_mode = v; emit_signal("mods_changed")
func set_mod_flashlight(v: bool):
	mod_flashlight = v
	if v: mod_true_flashlight = false
	emit_signal("mods_changed")
func set_mod_true_flashlight(v: bool):
	mod_true_flashlight = v
	if v: mod_flashlight = false
	emit_signal("mods_changed")
func set_mod_blox_saber(v: bool):
	mod_blox_saber = v; emit_signal("mods_changed")
func set_mod_drunk(v: bool):
	mod_drunk = v; emit_signal("mods_changed")
func set_mod_rotate_right(v: bool):
	mod_rotate_right = v
	if v: mod_rotate_left = false
	emit_signal("mods_changed")
func set_mod_rotate_left(v: bool):
	mod_rotate_left = v
	if v: mod_rotate_right = false
	emit_signal("mods_changed")
func set_mod_flip_right(v: bool):
	mod_flip_right = v
	if v: mod_flip_left = false
	emit_signal("mods_changed")
func set_mod_flip_left(v: bool):
	mod_flip_left = v
	if v: mod_flip_right = false
	emit_signal("mods_changed")
# Flip Right / Flip Left: a note's place turned a quarter turn about the
# grid's middle (1, 1), clockwise / anticlockwise on the screen, the way
# Mirror X flips it. Map coordinates (x right, y down, 0..2); after the mirrors.
func flip_note_xy(x: float, y: float) -> Vector2:
	if mod_flip_right:
		return Vector2(2.0 - y, x)
	if mod_flip_left:
		return Vector2(y, 2.0 - x)
	return Vector2(x, y)
func set_mod_reverse(v: bool):
	mod_reverse = v; emit_signal("mods_changed")

func _set_start_offset(v: float):
	start_offset = v; emit_signal("mods_changed")
func _set_hitbox_size(v: float):
	note_hitbox_size = v; emit_signal("mods_changed")
func _set_hitwindow(v: float):
	hitwindow_ms = v; emit_signal("mods_changed")
func _set_custom_speed(v: float):

	custom_speed = v
	Globals.speed_multi[Globals.SPEED_CUSTOM] = v
	emit_signal("mods_changed")
	emit_signal("speed_mod_changed")

func set_visual_mode(v: bool):
	if v:
		set_mod_nofail(true)
	visual_mode = v; emit_signal("mods_changed")
func set_invert_mouse(v: bool):
	invert_mouse = v; emit_signal("mods_changed")
func _set_health_model(v: int):
	health_model = v; emit_signal("mods_changed")
func _set_grade_system(v: int):
	grade_system = v; emit_signal("mods_changed")

const CACHE_FILE_PATH = "user://caches/map_cache.json"

func load_cache_from_disk() -> Dictionary:
	var file = File.new()
	if file.file_exists(CACHE_FILE_PATH):
		file.open(CACHE_FILE_PATH, File.READ)
		var json_result = JSON.parse(file.get_as_text())
		file.close()

		if json_result.error == OK and typeof(json_result.result) == TYPE_DICTIONARY:
			return json_result.result

	return {}

func save_cache_to_disk(cache_dict: Dictionary) -> void:
	var file = File.new()
	file.open(CACHE_FILE_PATH, File.WRITE)
	file.store_string(to_json(cache_dict))
	file.close()
	print("Map cache saved to disk.")

var approach_rate: float = 40 setget , get_approach_rate
func get_approach_rate():
	if replaying and replay.settings.has("approach_rate"): return replay.settings.get("approach_rate")
	return approach_rate
var spawn_distance: float = 40 setget , get_spawn_distance
func get_spawn_distance():
	if replaying and replay.settings.has("spawn_distance"): return replay.settings.get("spawn_distance")
	return spawn_distance
var lead_in_ms: float = 3000 setget _set_lead_in_ms, _get_lead_in_ms
func _set_lead_in_ms(v: float):
	lead_in_ms = v
# a replay plays with the lead-in it was played with (Replay.gd lead_in_ms),
# not yours: its clock starts with it (saving still keeps yours)
func _get_lead_in_ms() -> float:
	if replaying and replay != null and replay.lead_in_ms > 0:
		return replay.lead_in_ms
	return lead_in_ms

# In a lobby everyone plays with the host's lead-in (LobbyManager sends it with
# the mods, "lead_in_ms"), only for that game: yours comes back in the menu
# (menuload.gd restore_lobby_lead_in) and your setting is never changed.
const LOBBY_LEAD_IN_MS: float = 3000.0 # (a host whose game doesn't send its lead-in)
var _lobby_lead_in_backup: float = -1
func apply_lobby_lead_in(host_ms: float = LOBBY_LEAD_IN_MS):
	if _lobby_lead_in_backup < 0:
		_lobby_lead_in_backup = lead_in_ms
	lead_in_ms = clamp(host_ms, 0.0, 10000.0) if host_ms >= 0 else LOBBY_LEAD_IN_MS
func restore_lobby_lead_in():
	if _lobby_lead_in_backup >= 0:
		lead_in_ms = _lobby_lead_in_backup
		_lobby_lead_in_backup = -1
var mute_global_chat: bool = false
# Settings > Online > Offline Mode: you play on your own. The game still
# connects (the server counts players and map plays, and you get maps, updates
# and announcements), but you show as offline: nobody sees you in Spectate or
# as online on your profile and to friends, nobody can watch, invite or collab
# with you, and no chat shows (global, lobby, @mentions, friend requests).
# Your scores aren't sent (no XP, SP or leaderboard places; local RP and your
# own history still count). No lobbies or watching others while it's on.
# (LobbyManager.gd, menu2.gd, SpectatePage.gd; the server's presence.js)
var offline_mode: bool = false setget _set_offline_mode
func _set_offline_mode(v: bool):
	if v == offline_mode:
		return
	offline_mode = v
	emit_signal("offline_mode_changed")
# chat isn't shown: muted, or Offline Mode
func chat_hidden() -> bool:
	return mute_global_chat or offline_mode
# Settings > Online: others can watch you from their Spectate tab (the server
# refuses anyone when this is off; LobbyManager sends it with your presence)
var allow_spectators: bool = true
var allow_lobby_invites: bool = true # Settings > Online: others can invite you into their lobby (LobbyManager.invite_player)
# Settings > Online (test builds only): your passes go to the main server, so
# they count there (pass_url); a test build otherwise sends them to the test server
var passes_to_main: bool = false
# Settings > Online > Share My Maps With Spectators: off, a spectator without
# the map isn't sent it (unreleased maps); they can still watch on maps they have
var share_maps_with_spectators: bool = true
# Spectate window: the players you hearted (player numbers), for its favorites filter
var spectate_favorites: Array = []
# Settings > Online > Chat Notifications: new global chat messages show next to the eye
var spectate_chat_notify: bool = true
# Settings > Online > Translate Chat: other people's chat lines in your game's
# language (LobbyManager._chat_in, the server's translate.js)
var translate_chat: bool = true
var mute_lobby_chat: bool = false
var do_note_pushback: bool = true
var half_ghost: bool = false
var note_spawn_effect: bool = false
var note_size: float = 1
var note_spin_x: float = 0
var note_spin_y: float = 0
var note_spin_z: float = 0


var note_opacity: float = 1
# Settings > Notes > Note Brightness: under 100% darker, over 100% towards white
var note_brightness: float = 1.0
func note_color(c: Color) -> Color:
	var b: float = note_brightness
	if b == 1.0:
		return c
	if b < 1.0:
		return Color(c.r * b, c.g * b, c.b * b, c.a)
	return c.linear_interpolate(Color(1, 1, 1, c.a), clamp(b - 1.0, 0.0, 1.0))
var fade_length: float = 0.5 setget , get_fade_length
func get_fade_length():
	if replaying and replay.settings.has("fade_length"): return replay.settings.get("fade_length")
	return fade_length

var show_hit_effect: bool = false # (off for new players; a saved choice is kept)
var hit_effect_at_cursor: bool = true

var show_miss_effect: bool = false


var hlm_converted: bool = false
var sensitivity: float = 0.5
var parallax: float = 6.5 setget , get_parallax
func get_parallax():
	if replaying and replay.settings.has("parallax"): return replay.settings.get("parallax")
	return parallax
var ui_parallax: float = 1.63 setget , get_ui_parallax
func get_ui_parallax():
	if replaying and replay.settings.has("ui_parallax"): return replay.settings.get("ui_parallax")
	return ui_parallax
var grid_parallax: float = 0 setget , get_grid_parallax
func get_grid_parallax():
	if replaying and replay.settings.has("grid_parallax"): return replay.settings.get("grid_parallax")
	return grid_parallax
var fov: float = 70 setget , get_fov
func get_fov():
	if replaying and replay.settings.has("fov"): return replay.settings.get("fov")
	return fov
var hit_fov: bool = false
var hit_fov_additive: bool = true
var hit_fov_exponential: bool = false
var hit_fov_instant: bool = false
var hit_fov_amplifier: float = 2
var hit_fov_decay: float = 20
var camera_mode: int = Globals.CAMERA_HALF_LOCK
var cam_unlock: bool = false setget , get_cam_unlock
# Spin as the song plays it: yours, or, while you watch someone who plays with
# Spin, theirs (LobbyManager._apply_watch_spin; your setting isn't touched)
func spin_now() -> bool:
	if has_meta("spec_spin"):
		return bool(get_meta("spec_spin"))
	return bool(get("cam_unlock"))
func get_cam_unlock():
	if replaying and replay.settings.has("cam_unlock"): return replay.settings.get("cam_unlock")
	return cam_unlock
var lock_mouse: bool = true
var absolute_mode: bool = false
# New Absolute Mode (with Absolute Mode): the cursor on every sample of the
# finger or mouse, nothing smoothed (scripts/game/Cursor.gd, TouchSnap.gd)
var new_absolute_mode: bool = false setget _set_new_absolute_mode
func _set_new_absolute_mode(v: bool):
	new_absolute_mode = v
	if is_inside_tree() and dev == "mobile":
		call_deferred("apply_mobile_tuning") # (no touch delay with it, like No Touch Delay)
func new_abs_on() -> bool:
	return new_absolute_mode and absolute_mode
var absolute_scale: float = 1
# Raw Mouse Input (with Absolute Mode, on a computer): the mouse's own movement,
# not the Windows pointer (no pointer acceleration). Cursor.gd _raw_abs
var raw_mouse: bool = false
var edge_drift: float = 0
var disable_intro: bool = false
# Experimental: animated contour-line background in the menu.
signal wave_menu_changed
var wave_menu: bool = true setget _set_wave_menu
func _set_wave_menu(v: bool):
	wave_menu = v
	emit_signal("wave_menu_changed", v)
# Wave Menu option: colour the waves with the selected colorset.
# Seasonal themes (scripts/ui/menu/Seasonal.gd): Halloween on 31 October, Christmas all of December
# VR has its own switch, off unless turned on there: the Christmas scenery
# costs the headset a lot (Settings shows and sets the one for where you are).
var seasonal_themes: bool = true setget _set_seasonal_themes, _get_seasonal_themes
var seasonal_themes_vr: bool = false
func _vr_menu() -> bool:
	return vr or OS.has_feature("quest")
func _get_seasonal_themes() -> bool:
	return seasonal_themes_vr if _vr_menu() else seasonal_themes
func _set_seasonal_themes(v: bool):
	if _vr_menu():
		seasonal_themes_vr = v
	else:
		seasonal_themes = v
	emit_signal("wave_menu_changed", wave_menu) # (the menu redoes its colours)

signal wave_menu_colorset_changed
var wave_menu_colorset: bool = false setget _set_wave_menu_colorset
func _set_wave_menu_colorset(v: bool):
	wave_menu_colorset = v
	emit_signal("wave_menu_colorset_changed", v)


var record_replays: bool = false
var alt_cam: bool = false
var hide_replay_ui: bool = false
# the replay viewer's drawings on the grid (scripts/game/ReplayOverlay.gd; its bar has the buttons)
var replay_cursor_path: bool = false
var replay_cursor_path_ms: float = 900.0 # how much of the path behind the cursor is drawn (the bar's slider)
var replay_note_hitbox: bool = false
var replay_frame_marker: bool = false
var show_xp_notifications: bool = true
var half_ghost_strength: float = 0.8
var half_ghost_ms: float = 240.0 # when Half Ghost starts fading a note, ms before it (Settings > Notes > Half Ghost Start)
var record_limit: int = 0
var record_mode: int = 1
var resolution: int = 3


var cursor_color_type: int = Globals.CURSOR_CUSTOM_COLOR
var cursor_color: Color = Color(1, 1, 1)

var cursor_trail: bool = false
var trail_mode_scale: bool = true
var trail_mode_opacity: bool = true
var smart_trail: bool = false
var trail_detail: int = 10
var trail_time: float = 0.15
var trail_opacity: float = 1.0
# Trail gradient: list of [offset 0..1, color html]; sampled by scripts/game/TrailGradient.gd
var trail_gradient_enabled: bool = false
var trail_gradient: Array = [[0.0, "ffffffff"], [1.0, "ffc3a6cc"]] # Godot html = aarrggbb
var max_fps_mode: bool = false
# Settings > Grid Map List (or the map list's Filters page): the maps as a grid
# of square tiles (MapGrid.gd), switched while the game runs
signal map_grid_changed
var map_grid: bool = false setget _set_map_grid
func _set_map_grid(v: bool):
	if v == map_grid:
		return
	map_grid = v
	emit_signal("map_grid_changed")
# staff (an Owner / Administrator tag): the server says so at sign-in
# (LobbyManager); remembered for a start before it answers
var is_staff: bool = false setget _set_is_staff
func _set_is_staff(v: bool):
	if not _settings_read:
		_staff_early = v # (settings aren't read yet: taken up right after, do_init)
	if v == is_staff:
		return
	is_staff = v
	save_settings()
var legacy_mouse: bool = false # Experimental: Legacy Mouse Movement (Cursor.gd: the first version's mouse code)
# Experimental: "Show RP on Maps". Offline RP (RhythiaPoints.gd) is always
# earned and kept (the Profile tab has the total and the top plays); this only
# says whether a map's screen shows what it gives and your best on it. Off by
# default; while the servers can't be reached it shows either way (map_rp_shown).
# Experimental: "New Settings UI" (on by default): Settings in the look of the
# Online and Profile pages, with a search (scripts/ui/settings/SettingsNewUI.gd).
# Changing it loads the menu again and comes back to this setting.
var new_settings_ui: bool = true setget _set_new_settings_ui
# The old Settings page (New Settings UI off): its tabs in a list down the left
# side instead of across the top (scripts/ui/settings/SettingsHeader.gd).
# Changing it loads the menu again, like New Settings UI.
var settings_side_tabs: bool = false setget _set_settings_side_tabs
# The new Settings page (SettingsNewUI.gd): categories hidden from its list
# (right-click one; "Hidden" at the bottom of the list shows them again), by
# the page's node name ("Gameplay", "Replays & Misc"...)
var settings_hidden_tabs: Array = []
# Collapsible Groups (Replays & Misc > Experimental): click a group's title to
# fold it shut; which are shut ("Page/Group") is remembered
var settings_collapsible: bool = false
var settings_collapsed: Array = []
# Experimental: notes move in even steps matched to the screen's refresh rate
# (visual only: NoteManager._update_draw_clock). On from the start on phones
# and standalone headsets, where every frame is shown one refresh apart.
var frame_smoothing: bool = OS.has_feature("quest") or OS.has_feature("Android") or OS.has_feature("iOS") setget _set_frame_smoothing
# Streaming Mode (scripts/StreamMode.gd): the game draws at three quarters of
# what the computer manages, so Discord / OBS have room. stream_user_fps is
# your own Max FPS while it holds the frame limit (-1: it doesn't).
var stream_mode: bool = false
# Limit FPS in Menus (scripts/StreamMode.gd, _menu_tick): the menu draws as
# often as the screen shows, not as often as the graphics card can
var menu_fps_limit: bool = true
# your own Max FPS, also while something holds the frame limit lower
func user_fps_cap() -> int:
	return stream_user_fps if stream_user_fps >= 0 else Engine.target_fps
# Settings > Transfer > Settings backups (scripts/SettingsBackup.gd)
var settings_backup: bool = true
var settings_backup_profile_only: bool = true
var stream_user_fps: int = -1
# Frame Smoothing: the rate the device is held at because it kept dropping
# frames at a higher one (0: none; scripts/game/SteadyRate.gd)
var fs_cap_hz: float = 0.0
# Settings > VR: Frame Smoothing may lower the headset's refresh rate by itself
# when songs keep dropping frames (SteadyRate.gd). Off unless turned on: it
# used to do so always, and a headset set to 120 Hz could sit at 90 or 72 for
# many songs after one bad one.
var fs_auto_rate: bool = false
func _set_frame_smoothing(v: bool):
	var was: bool = frame_smoothing
	frame_smoothing = v
	if is_inside_tree() and was != v:
		# (off: the device goes back to the rate the settings ask for)
		call_deferred("_fs_apply")
func _fs_apply():
	load("res://scripts/game/SteadyRate.gd").apply()
func _set_settings_side_tabs(v: bool):
	if settings_side_tabs == v:
		return
	settings_side_tabs = v
	_reload_menu_for_settings()
func _set_new_settings_ui(v: bool):
	if new_settings_ui == v:
		return
	new_settings_ui = v
	_reload_menu_for_settings()
# (the Settings page is built when the menu loads: a change to how it looks
# loads the menu again and comes back to the tab with the switch)
func _reload_menu_for_settings():
	if not is_inside_tree() or in_map:
		return
	var cs = get_tree().current_scene
	if cs == null or cs.find_node("Sidebar", true, false) == null:
		return # (not in the menu, e.g. settings being read at the start)
	save_settings()
	set_meta("reopen_settings_tab", "Replays & Misc")
	get_tree().call_deferred("change_scene", "res://scenes/loaders/menuload.tscn")

signal show_map_rp_changed
var show_map_rp: bool = false setget _set_show_map_rp
func _set_show_map_rp(v: bool):
	show_map_rp = v
	emit_signal("show_map_rp_changed")
# Whether maps show their RP right now: with the setting on, and always while
# the servers can't be reached (LobbyManager.servers_offline), when RP is the
# only thing a pass can give.
func map_rp_shown() -> bool:
	if show_map_rp:
		return true
	var lm = get_node_or_null("/root/LobbyManager")
	return lm != null and bool(lm.get("servers_offline"))
var pc_no_delay: bool = false # Experimental: No Delay (PC mouse), no_delay_begin / no_delay_end
# Settings > Video & Audio > Performance Logger (scripts/PerfLog.gd): every
# frame timed, hitches written down with what the game was doing
var perf_logger: bool = false setget _set_perf_logger
func _set_perf_logger(on: bool):
	perf_logger = on
	if not is_inside_tree():
		return
	if on:
		load("res://scripts/PerfLog.gd").start(get_tree())
	else:
		load("res://scripts/PerfLog.gd").stop(get_tree())
# Experimental: autoplay moves the cursor like a person (scripts/cursordance/Human.gd)
var realistic_autoplay: bool = false

# Max FPS mode: uncapped frame rate, VSync off and no MSAA (anti-aliasing).
# the website's game view (WebReplay.gd): no anti-aliasing or HDR
func _web_replay_light():
	var vp = get_viewport()
	if vp:
		vp.msaa = Viewport.MSAA_DISABLED
		vp.hdr = false

# Experimental No Delay (PC, mouse): while a map plays, what you see follows
# your newest mouse movement. Each movement is used as it comes (not saved up
# for the next frame), the ones made while a frame is being made are taken in
# just before it's drawn (NoteManager._process), and nothing holds the frame
# back: VSync, the FPS cap and the Windows compositor's extra frame are off
# for the song. Your VSync and FPS cap come back after it.
# The frames are held to four times the screen's refresh rate (240 to 1,000
# a second; or your Max FPS when that is lower), not left unlimited: with no
# limit at all a fast PC made 1,400 frames a second, the graphics card was
# full, and Windows (and anything recording) couldn't get the frames to the
# screen: the picture stood still for a tenth of a second or more, again and
# again in busy parts of a map, while the game itself ran on. Four frames for
# every one the screen shows still has each one start from your newest mouse
# movement, a quarter of a screen refresh at most.
func no_delay_fps() -> int:
	var hz := 60.0
	if OS.has_method("get_screen_refresh_rate"):
		var r := float(OS.call("get_screen_refresh_rate"))
		if r >= 30.0 and r <= 1000.0:
			hz = r
	var cap := int(clamp(round(hz * 4.0), 240.0, 1000.0))
	var own: int = user_fps_cap()
	if own > 0 and own < cap:
		cap = own
	return cap

func no_delay_active() -> bool:
	return pc_no_delay and not legacy_mouse and not vr and not device("mobile") and not OS.has_feature("JavaScript") and not replaying

func no_delay_begin():
	if not no_delay_active() or has_meta("no_delay_saved"):
		return
	set_meta("no_delay_saved", [OS.vsync_enabled, user_fps_cap(), OS.vsync_via_compositor, Input.use_accumulated_input]) # (your Max FPS, not a limit the menu had on)
	Input.use_accumulated_input = false
	OS.vsync_enabled = false
	OS.vsync_via_compositor = false
	Engine.target_fps = no_delay_fps()

func no_delay_end():
	if not has_meta("no_delay_saved"):
		return
	var s: Array = get_meta("no_delay_saved")
	remove_meta("no_delay_saved")
	OS.vsync_enabled = bool(s[0])
	Engine.target_fps = int(s[1])
	OS.vsync_via_compositor = bool(s[2])
	Input.use_accumulated_input = bool(s[3])

# --- Render resolution (computers) -----------------------------------------------
# The game normally draws one pixel for every pixel of the window. On a Mac's
# Retina screen that is four times the pixels of a normal screen the same
# size (a 5K iMac: 14.7 million a frame, with glow and anti-aliasing on top),
# which many Macs' graphics chips can't do at speed: the game ran at 10 to 20
# frames a second there. Drawn smaller and stretched over the window instead.
#
# render_res: 0 = Auto (a Mac's Retina screen: the pixels of a normal screen,
# as most Mac apps and games do; everything else: every pixel), else percent
# of the window's size (100, 75, 50).
# render_shrink: what is applied (window pixels per drawn pixel).
# Mouse movement comes in drawn pixels, so relative mouse movement in a map
# is multiplied by it (mouse_rel): the same hand movement moves the cursor as
# far as before, whatever the resolution.
var render_res: int = 0
var render_shrink: float = 1.0
const RENDER_RES_CHOICES := [0, 100, 75, 50]
const RENDER_MIN_HEIGHT := 720.0

# A Mac with an Intel processor (2020 and older). Their graphics chips, through
# macOS's old OpenGL, stayed slow even at a normal screen's resolution (a 5K
# iMac still draws 2560 x 1440 there, with anti-aliasing and HDR buffers on
# top). They get a lighter picture: at Auto no more than MAC_INTEL_LINES
# lines, and no anti-aliasing or HDR buffers (what Max FPS Mode turns off;
# see apply_max_fps_mode). Macs with Apple's own chips keep the full picture.
const MAC_INTEL_LINES := 1080.0
var _intel_mac: int = -1
func intel_mac() -> bool:
	if _intel_mac < 0:
		var yes := false
		if OS.has_feature("OSX"):
			var cpu := ""
			if OS.has_method("get_processor_name"):
				cpu = String(OS.call("get_processor_name")).to_lower()
			yes = ("intel" in cpu) or (cpu == "" and not OS.has_feature("arm64"))
		_intel_mac = 1 if yes else 0
	return _intel_mac == 1

# window pixels per drawn pixel at Auto (before the RENDER_MIN_HEIGHT floor)
func auto_render_shrink() -> float:
	if not OS.has_feature("OSX"):
		return 1.0
	var s: float = clamp(OS.get_screen_scale(), 1.0, 3.0)
	if intel_mac():
		s = max(s, OS.get_window_size().y / MAC_INTEL_LINES)
	return s

func wanted_render_shrink() -> float:
	if device("mobile") or vr or OS.has_feature("quest"):
		return 1.0 # (phones have their own layout: apply_mobile_layout; a headset its own picture)
	if render_res > 0:
		return 100.0 / clamp(float(render_res), 25.0, 100.0)
	if OS.has_feature("OSX"):
		return auto_render_shrink()
	# (the browser: Auto is every pixel of the canvas, which web/shell.html
	# already sizes to the page's pixels on a high-density screen)
	return 1.0

var _render_size := Vector2.ZERO # the size drawn at, while it isn't the window's

func apply_render_res():
	if device("mobile"):
		return
	var win: Vector2 = OS.get_window_size()
	if win.x < 16 or win.y < 16:
		return # (minimised)
	# never fewer lines than the menus are laid out for
	var s: float = clamp(wanted_render_shrink(), 1.0, max(1.0, win.y / RENDER_MIN_HEIGHT))
	if s <= 1.001:
		if _render_size != Vector2.ZERO:
			_render_size = Vector2.ZERO
			render_shrink = 1.0
			get_tree().set_screen_stretch(SceneTree.STRETCH_MODE_DISABLED, SceneTree.STRETCH_ASPECT_IGNORE, Vector2(), 1)
			trail("render resolution: every pixel of the %d x %d window" % [int(win.x), int(win.y)])
		return
	var size: Vector2 = (win / s).floor()
	if size == _render_size:
		return
	var first: bool = not is_equal_approx(s, render_shrink)
	_render_size = size
	render_shrink = s
	# (the whole picture, menus and game, is drawn at `size` and stretched over the window)
	get_tree().set_screen_stretch(SceneTree.STRETCH_MODE_VIEWPORT, SceneTree.STRETCH_ASPECT_IGNORE, size, 1)
	call_deferred("_render_smooth")
	if first:
		trail("render resolution: %s, drawing %d x %d in a %d x %d window" % ["auto" if render_res <= 0 else "%d%%" % render_res, int(size.x), int(size.y), int(win.x), int(win.y)])

# The smaller picture is stretched smoothly, not as blocks (the engine's own
# way for this: jagged text and lines at anything but exactly half size).
# Set again after every change of size: the picture's buffer is made anew then.
func _render_smooth():
	if _render_size == Vector2.ZERO:
		return
	var tex: ViewportTexture = get_tree().root.get_texture()
	if tex != null:
		tex.flags = 0
		tex.flags = Texture.FLAG_FILTER

# relative mouse movement of an event, in window pixels (see render_shrink)
func mouse_rel(event) -> Vector2:
	return event.relative * render_shrink

func apply_max_fps_mode():
	if vr:
		return # (the headset sets the pace and the picture: apply_vr_pacing)
	var vp = get_viewport()
	if max_fps_mode:
		Engine.target_fps = 0
		OS.vsync_enabled = false
		if vp:
			vp.msaa = Viewport.MSAA_DISABLED
			vp.hdr = false # HDR framebuffers cost GPU time
	elif vp:
		vp.msaa = Viewport.MSAA_DISABLED if (OS.has_feature("JavaScript") or intel_mac()) else int(ProjectSettings.get_setting("rendering/quality/filters/msaa"))
		vp.hdr = false if intel_mac() else bool(ProjectSettings.get_setting("rendering/quality/depth/hdr"))
var cursor_scale: float = 1
var partner_cursor_opacity: float = 0.8 # co-op: your partner's cursor on your screen (0 hides it)
var enable_drift_cursor: bool = true
var follow_drift_cursor: bool = false
var cursor_spin: float = 0
var cursor_face_velocity: bool = false
# Cursor Bloom: a glow behind the cursor only (scripts/game/CursorGlow.gd)
var cursor_glow: bool = false
var cursor_glow_size: float = 3.0
var cursor_glow_strength: float = 0.3
var cursor_glow_pulse: bool = false
var cursor_glow_trail: bool = true
var cursor_glow_custom_color: bool = false
var cursor_glow_color: Color = Color(1, 1, 1)


var display_true_combo: bool = true
var show_config: bool = true
var enable_grid: bool = false
var enable_border: bool = true
var show_hp_bar: bool = true
var show_timer: bool = true
var show_left_panel: bool = true
var show_right_panel: bool = true
var show_cursor: bool = true
var show_accuracy_bar: bool = true
var show_letter_grade: bool = true
var show_fc_grade: bool = true
var attach_hp_to_grid: bool = false
var attach_timer_to_grid: bool = false
var simple_hud: bool = false
var hide_spectators_list: bool = false # (Settings > UI: no Spectators list in the top left)
var settings_preview: bool = true # (Settings > UI: the "Watching Auto play" preview window on the Settings page)
var settings_preview_rect: Array = [] # (its place and size: [x, y, w, h]; empty: the default)
var show_sp_hud: bool = false # (Settings > UI: the SP a pass would give right now, top of the right panel)
var show_lb_rank: bool = false # (Settings > UI: where a pass now would rank on the map's leaderboard, under the score)
var faraway_hud: bool = true
var rainbow_grid: bool = false
var rainbow_hud: bool = false
var colorset_hud: bool = false # the HUD takes the colour of the notes you hit (HUD.gd)
var friend_position: int = Globals.FRIEND_BEHIND_GRID
var note_visual_approach: bool = false
var visual_approach_follow: bool = false
var billboard_score: bool = false
var score_popup: bool = false
var mirror_buttons: bool = false


var panel_bg: Color = Color("#9b000000")
var panel_text: Color = Color("#ffffff")

var unpause_fill_color: Color = Color("#80fff3")
var unpause_empty_color: Color = Color("#68ff00")
var how_to_quit: Color = Color("#ffdb00")

var combo_fill_color: Color = Color("#7bfff3")
var combo_empty_color: Color = Color("#b94b4b4b")

var acc_fill_color: Color = Color("#8cff00")
var acc_empty_color: Color = Color("#b08f8f8f")

var energy_fill_color: Color = Color("#3aa515")
var energy_empty_color: Color = Color("#af942121")

var giveup_text: Color = Color("#ffffff")
var giveup_fill_color: Color = Color("#ff8f2c")
var giveup_fill_color_end_skip: Color = Color("#81ff75")

var timer_text: Color = Color("#ffffff")
var timer_text_done: Color = Color("#77ff77")
var timer_text_canskip: Color = Color("#b3ffff")

var timer_fg: Color = Color("#ffffff")
var timer_bg: Color = Color("#af8f8f8f")
var timer_fg_done: Color = Color("#25bf00")
var timer_bg_done: Color = Color("#af008f00")
var timer_fg_canskip: Color = Color("#b3ffff")
var timer_bg_canskip: Color = Color("#b0638f8f")

var miss_flash_color: Color = Color("#ff0000")
var pause_used_color: Color = Color("#ff66ff")

var miss_text_color: Color = Color("#ffffff")
var pause_text_color: Color = Color("#ffffff")
var score_text_color: Color = Color("#ffffff")

var pause_ui_opacity: float = 0.75

var grade_ss_saturation: float = 0.4
var grade_ss_value: float = 1
var grade_ss_shine: float = 1

var grade_s_color: Color = Color("#91fffa")
var grade_s_shine: float = 0.5

var grade_a_color: Color = Color("#91ff92")
var grade_b_color: Color = Color("#e7ffc0")
var grade_c_color: Color = Color("#fcf7b3")
var grade_d_color: Color = Color("#fcd0b3")
var grade_f_color: Color = Color("#ff8282")



var auto_preview_song: bool = true
var play_hit_snd: bool = true
var play_miss_snd: bool = true
var sfx_2d: bool = false
var music_offset: float = 0
var play_menu_music: bool = true setget _set_menu_music
var music_volume_db: float = 0 setget _set_music_volume
# Menu music vocals, 0..1 (0 = instrumental): scripts/ui/menu/MenuVocals.gd
var menu_lyric_volume: float = 1.0
# Phones: rings under the fingers (scripts/ui/TouchIndicator.gd)
var show_touch_indicator: bool = true
# Phones: Settings > "No Touch Delay" and "120 Hz" (apply_mobile_tuning)
var sound_space_mode: bool = false # Experimental: songs look like the original Sound Space
var track_plays: bool = true # PlayTracker: how you play, for the Settings Generator (stays on this device)
var ss_gameplay_only: bool = false # Sound Space Mode only for songs: the menus stay Chromia's
var always_show_crash_log: bool = false # Experimental: show the last session's log at every start, not only after a crash
var send_crash_logs: bool = true # Settings > Crash Reports: a crash's report goes to the developers by itself (scripts/CrashSend.gd)
var crash_log_state: int = 0 # this start's: 0 not yet, 1 sent, 2 not sent on purpose, 3 couldn't be sent
# the Sound Space Mode menus (main menu, map grid, page look, modifier tiles)
func ss_menus_on() -> bool:
	return sound_space_mode and not ss_gameplay_only
var ss_score_popups: bool = true # Sound Space Mode: points pop up under the grid on each hit
var hud_font: String = "default" # Settings > Fonts: the song HUD's font (scripts/HudFont.gd)
var hud_font_size: float = 100.0 # Settings > Fonts: its size, % of normal
var hud_panel_style: String = "chromia" # Settings > Background Editor > HUD panels (scripts/HudPanels.gd)
var hud_panel_size: float = 100.0 # the side panels' size, % of normal
var hud_brightness: float = 100.0 # the HUD's brightness, % (HudPanels.gd)
var hud_panel_x: float = 0.0 # the side panels moved out (+) / in (-), grid units
var hud_panel_y: float = 0.0 # the side panels moved up (+) / down (-)
var hud_bars_y: float = 0.0 # the timer and health bar moved away from the grid (+) / closer (-)
var avatar: Dictionary = {} # your avatar's look (scripts/avatar/AvatarLook.gd)
var bg_brightness: float = 100.0 # songs' background brightness, % (scripts/game/BgVeil.gd)
var ss_hud: bool = false # Sound Space HUD: the side panels, time and health bar look like Sound Space (without the rest of Sound Space Mode)
var ss_health_y: float = 0.0     # Sound Space Mode: health bar moved up (+) / down (-)
var ss_health_w: float = 100.0   # Sound Space Mode: health bar width, %
var ss_progress_y: float = 0.0   # Sound Space Mode: song progress bar moved up (+) / down (-)
var ss_progress_w: float = 100.0 # Sound Space Mode: song progress bar width, %
var mobile_no_delay: bool = false setget _set_mobile_no_delay
var mobile_high_hz: bool = false setget _set_mobile_high_hz
# iPhone / iPad: 120 Hz without the check that can settle on 80 (scripts/HighHzCheck.gd)
var mobile_force_120: bool = false setget _set_mobile_force_120
var mobile_tuned_v2: bool = false # (No Touch Delay was turned on once for this player)
var mobile_tuned_v3: bool = false # (120 Hz was turned on once for this player)
var mobile_old_cursor: bool = false # phones: the cursor's prediction as it was before TouchPredictor.gd
# No Touch Delay: how far ahead of your finger the cursor is placed, in ms
# (0 = off). Also fills the gaps between touch samples so motion stays smooth.
var mobile_predict_ms: float = 30.0
var mobile_tuned_v4: bool = false # (the old 18 ms prediction default moved to 30 ms once)
# its look (shape, colours, trail...), only the changed keys of TouchIndicator.DEFAULTS
var touch_style: Dictionary = {}
func _set_menu_music(v: bool):
	play_menu_music = v; emit_signal("menu_music_state_changed")
func _set_music_volume(v: float):
	music_volume_db = v; emit_signal("volume_changed")


var disable_bg_effects: bool = false
# the worlds from Roblox Rhythia: off, they keep their own colours and stay still
# on a hit or a miss (how Roblox shows them); on, they take the notes' colours
# and flash
var rbx_hit_react: bool = false
var show_warnings: bool = true
var auto_maximize: bool = false




var glow: float = 0
var bloom: float = 0
var vhs_shader: bool = false


var ensure_hitsync: bool = false
var hitsync_offset: float = 0
var retain_song_pitch: bool = false
var show_stats: bool = false
var hit_pitch: bool = false
var hit_pitch_min: float = 0.9
var hit_pitch_max: float = 1.15

var language: int = 0



var favorite_songs: Array = []
func save_favorites():
	if not single_map_mode:
		var file: File = File.new()
		file.open(Globals.p("user://favorites.txt"), File.WRITE)
		var txt: String = ""
		for s in favorite_songs:
			if s != favorite_songs[0]: txt += "\n"
			txt += s
		file.store_line(txt)
		file.close()
func is_favorite(id: String):
	return not single_map_mode and favorite_songs.has(id)
func add_favorite(id: String):
	if not single_map_mode and not favorite_songs.has(id):
		favorite_songs.append(id)
		emit_signal("favorite_songs_changed")
		save_favorites()
func remove_favorite(id: String):
	if not single_map_mode and favorite_songs.has(id):
		favorite_songs.remove(favorite_songs.find(id))
		emit_signal("favorite_songs_changed")
		save_favorites()
func _load_covers():
	var allmaps: Array = Rhythia.registry_song.get_items()
	for i in range(allmaps.size()):
		allmaps[i]._get_cover()



# ---- Lifetime stats (shown on the Stats page) ----
const STATS_FILE = "user://stats.json"
var lifetime_stats: Dictionary = {}
var _lifetime_stats_loaded: bool = false

func _default_lifetime_stats() -> Dictionary:
	return {
		"plays": 0, "passes": 0, "fails": 0, "give_ups": 0,
		"notes_hit": 0, "notes_missed": 0, "play_time_ms": 0,
		"best_combo": 0, "first_play_ts": 0, "last_play_ts": 0,
		"map_plays": {}, "map_time": {},
	}

func get_lifetime_stats() -> Dictionary:
	if not _lifetime_stats_loaded:
		_lifetime_stats_loaded = true
		lifetime_stats = _default_lifetime_stats()
		var file := File.new()
		if file.open(Globals.p(STATS_FILE), File.READ) == OK:
			var parsed = parse_json(file.get_as_text())
			file.close()
			if parsed is Dictionary:
				for k in parsed.keys():
					lifetime_stats[k] = parsed[k]
	return lifetime_stats

func _save_lifetime_stats():
	var file := File.new()
	if file.open(Globals.p(STATS_FILE), File.WRITE) == OK:
		file.store_string(to_json(lifetime_stats))
		file.close()

# Called by the game when a play ends (not for replays or autoplay).
func record_play_stats():
	if single_map_mode or selected_song == null:
		return
	var st := get_lifetime_stats()
	var now := OS.get_unix_time()
	st.plays = int(st.plays) + 1
	match song_end_type:
		Globals.END_PASS: st.passes = int(st.passes) + 1
		Globals.END_GIVEUP: st.give_ups = int(st.give_ups) + 1
		_: st.fails = int(st.fails) + 1
	st.notes_hit = int(st.notes_hit) + int(song_end_hits)
	st.notes_missed = int(st.notes_missed) + int(song_end_misses)
	# (the empty parts you skipped aren't time played: NoteManager._count_skipped)
	var play_ms := int(max(0, song_end_position - start_offset - song_skipped_ms) / max(Globals.speed_multi[mod_speed_level], 0.01))
	st.play_time_ms = int(st.play_time_ms) + play_ms
	st.best_combo = max(int(st.best_combo), int(song_end_combo))
	if int(st.first_play_ts) == 0:
		st.first_play_ts = now
	st.last_play_ts = now
	var id := String(selected_song.id)
	var counts: Dictionary = st.map_plays
	counts[id] = int(counts.get(id, 0)) + 1
	if not (st.get("map_time") is Dictionary):
		st.map_time = {}
	st.map_time[id] = int(st.map_time.get(id, 0)) + play_ms
	if not (st.get("map_last") is Dictionary):
		st.map_last = {}
	st.map_last[id] = now # (the map list's "recently played" sort)
	_save_lifetime_stats()
	# level XP: only the parts that can't be skipped (whether you skipped them or not),
	# and none for a map with under XP_MIN_NOTES notes
	var xp_ms := 0
	if song_note_total >= XP_MIN_NOTES:
		var played: float = max(0.0, song_end_position - start_offset)
		var skippable: float = max(skippable_in(start_offset, song_end_position), song_skipped_ms)
		xp_ms = int(max(0.0, played - skippable) / max(Globals.speed_multi[mod_speed_level], 0.01))
	_award_level_exp(xp_ms)

# Your level (PlayerLevel.gd) for the website (profile, leaderboards) and
# your other devices: sent when it changes, once a little after the game
# starts and after signing in. The server keeps the account's highest level
# from any device (prestige first, then level, then progress) and answers
# with it; when that's above this device's, this device takes it. So the
# device with the higher level / prestige sets the others to the same.
const LEVEL_URL = "https://chromia.lol/savia-level"
var _level_hooked := false
var _level_sent := ""
func _hook_level_reports():
	if _level_hooked or not is_inside_tree():
		return
	_level_hooked = true
	var store = preload("res://scripts/PlayerLevel.gd").get_store()
	store.connect("changed", self, "report_level")
	get_tree().create_timer(15.0).connect("timeout", self, "report_level")

func report_level(force: bool = false):
	if cid == "" or not ProjectSettings.get_setting("application/networking/enabled"):
		return
	var store = preload("res://scripts/PlayerLevel.gd").get_store()
	var key := "%s/%d/%d/%d/%d/%s" % [cid, store.level, store.prestige, store.total_exp, store.cur_exp, store.staff_set]
	if key == _level_sent and not force:
		return
	_level_sent = key
	var r := HTTPRequest.new()
	r.timeout = 10
	add_child(r)
	r.connect("request_completed", self, "_on_level_sent", [r, cid])
	# (exp: how far into this level, for the website's ring around the picture)
	# (staff_set: the last level set by staff that this device took, PlayerLevel.take_staff_set)
	if r.request("%s?client_id=%s&level=%d&prestige=%d&total_exp=%d&exp=%d&staff_set=%s" % [LEVEL_URL, cid.http_escape(), store.level, store.prestige, store.total_exp, store.cur_exp, store.staff_set.http_escape()], [], true, HTTPClient.METHOD_POST, "") != OK:
		r.queue_free()
		_level_sent = ""

func _on_level_sent(_result, code, _headers, body, r: HTTPRequest, for_cid: String):
	r.queue_free()
	if code != 200:
		_level_sent = "" # (try again next time)
		return
	if for_cid != cid:
		return # (signed in to another account meanwhile)
	var res := JSON.parse(body.get_string_from_utf8())
	if res.error != OK or not (res.result is Dictionary) or not (res.result.get("level") is Dictionary):
		return
	var L: Dictionary = res.result.level
	var store = preload("res://scripts/PlayerLevel.gd").get_store()
	# set by staff on the admin panel: taken as it is (also lower)
	if store.take_staff_set(int(L.get("level", 0)), int(L.get("prestige", 0)), str(L.get("staff_set", ""))):
		var st: String = "Level %d" % store.level
		if store.prestige > 0:
			st += ", prestige %d" % store.prestige
		Globals.notify(Globals.NOTIFY_INFO, st + " (set by staff)", "Level changed")
		return
	if store.take_if_higher(int(L.get("level", 0)), int(L.get("prestige", 0)), int(L.get("exp", 0)), int(L.get("total_exp", 0))):
		var txt: String = "Level %d" % store.level
		if store.prestige > 0:
			txt += ", prestige %d" % store.prestige
		Globals.notify(Globals.NOTIFY_INFO, txt + " (from your other device)", "Level synced")

# Level system (scripts/PlayerLevel.gd): experience for every play, even fails.
func _award_level_exp(play_ms: int):
	var store = preload("res://scripts/PlayerLevel.gd").get_store()
	var hits := float(song_end_hits)
	var total := hits + float(song_end_misses)
	var acc: float = hits / total if total > 0 else 0.0
	var stars: float = max(selected_song.star_rating_cached(), 0.0) if selected_song != null else 0.0
	var gained: int = store.exp_for_play(play_ms / 1000.0, stars, acc, song_end_type == Globals.END_PASS)
	if gained <= 0:
		return
	# faster songs and harder mods give more (speed: x speed², like ranked XP)
	var boost: float = current_xp_speed_multiplier() * xp_mod_multiplier()
	gained = int(round(gained * boost))
	if gained <= 0:
		return
	if xp_boost_on():
		gained *= XP_BOOST
	var res: Dictionary = store.add_exp(gained)
	if not show_xp_notifications:
		return
	if res.levels_up > 0:
		var txt: String = "You're now level %d!" % res.level
		if store.can_prestige():
			txt += "\nYou can Prestige in the Profile tab."
		Globals.notify(Globals.NOTIFY_INFO, txt, "Level up! (+%d EXP)" % gained)
	else:
		Globals.notify(Globals.NOTIFY_INFO, "%d / %d to level %d" % [store.cur_exp, store.required(), store.level + 1], ("+%d EXP" % gained) + ((" (x%.2f speed & mods)" % boost) if abs(boost - 1.0) > 0.001 else ""), 3)

# Summary of personal bests across all maps (from user://chromia/bests).
# The stats page's records summary. It reads every personal-best file, which
# is slow with many maps, so: pb_summary_async() works it out on a thread and
# sends pb_summary_ready; each file's result is kept with its modified time,
# so later only the files that changed are read again.
signal pb_summary_ready(summary)
var _pb_file_cache := {} # file name -> [modified time, result]
var _pb_cache_mutex := Mutex.new()
var _pb_summary_last = null
var _pb_summary_thread: Thread = null

# the last summary worked out (null before the first) and a fresh one on its way
func pb_summary_async():
	if _pb_summary_thread == null:
		_pb_summary_thread = Thread.new()
		if not OS.can_use_threads() or _pb_summary_thread.start(self, "_pb_summary_work") != OK:
			_pb_summary_thread = null
			_pb_summary_last = get_pb_summary()
			call_deferred("emit_signal", "pb_summary_ready", _pb_summary_last)
	return _pb_summary_last

func _pb_summary_work(_u = null):
	var out := get_pb_summary()
	call_deferred("_pb_summary_done", out)

func _pb_summary_done(out: Dictionary):
	if _pb_summary_thread != null and _pb_summary_thread.is_active():
		_pb_summary_thread.wait_to_finish()
	_pb_summary_thread = null
	_pb_summary_last = out
	emit_signal("pb_summary_ready", out)

func _best_file_cached(fn: String) -> Dictionary:
	var path := user_best_dir.plus_file(fn)
	var mt := File.new().get_modified_time(path)
	_pb_cache_mutex.lock()
	var c = _pb_file_cache.get(fn)
	_pb_cache_mutex.unlock()
	if c != null and int(c[0]) == mt:
		return c[1]
	var best := _read_best_file(path)
	_pb_cache_mutex.lock()
	_pb_file_cache[fn] = [mt, best]
	_pb_cache_mutex.unlock()
	return best

func get_pb_summary() -> Dictionary:
	var out := {"maps_played": 0, "maps_passed": 0, "full_combos": 0, "avg_best_accuracy": 0.0}
	var dir := Directory.new()
	if dir.open(user_best_dir) != OK:
		return out
	var acc_total := 0.0
	dir.list_dir_begin(true, true)
	var fn := dir.get_next()
	while fn != "":
		if not dir.current_is_dir():
			var best := _best_file_cached(fn)
			if not best.empty():
				out.maps_played += 1
				if best.passed:
					out.maps_passed += 1
					acc_total += best.accuracy
					if best.fc:
						out.full_combos += 1
		fn = dir.get_next()
	dir.list_dir_end()
	if out.maps_passed > 0:
		out.avg_best_accuracy = acc_total / out.maps_passed
	return out

func _read_best_file(path: String) -> Dictionary:
	var file := File.new()
	if file.open(path, File.READ) != OK:
		return {}
	if file.get_buffer(5) != PoolByteArray([83, 83, 43, 112, 66]):
		file.close()
		return {}
	var sv: int = file.get_16()
	var amt: int = file.get_64()
	var result := {"passed": false, "fc": false, "accuracy": 0.0}
	for i in range(amt):
		if file.eof_reached():
			break
		file.get_line()
		var passed = bool(file.get_8())
		file.get_16()
		var hit: int = file.get_32()
		var total: int = file.get_32()
		file.get_32()
		file.get_32()
		if sv >= 3: file.get_16()
		if sv >= 4: file.get_64()
		if passed and total > 0:
			result.passed = true
			var acc := float(hit) / float(total)
			result.accuracy = max(result.accuracy, acc)
			if hit >= total:
				result.fc = true
	file.close()
	return result

func do_pb_check_and_set() -> bool:
	if mod_nofail or was_replay or start_offset != 0 or just_ended_queue or OS.has_feature("debug"): return false
	if song_end_coop: return false # (co-op: two players, one play: never your best)
	var has_passed: bool = song_end_type == Globals.END_PASS
	var pb: Dictionary = {}
	pb.position = song_end_position
	pb.length = song_end_length
	pb.hit_notes = song_end_hits
	pb.total_notes = song_end_total_notes
	pb.pauses = song_end_pause_count
	pb.has_passed = song_end_type == Globals.END_PASS
	pb.max_combo = song_end_combo
	pb.ts = OS.get_unix_time()
	return selected_song.set_pb_if_better(generate_pb_str(true), pb, true)
func get_best():
	return selected_song.get_pb(generate_pb_str(true))

func generate_pb_str(for_pb: bool = false):
	var pts: Array = []
	match mod_speed_level:
		Globals.SPEED_MMMM: pts.append("s:----")
		Globals.SPEED_MMM: pts.append("s:---")
		Globals.SPEED_MM: pts.append("s:--")
		Globals.SPEED_M: pts.append("s:-")
		Globals.SPEED_NORMAL: pts.append("s:=")
		Globals.SPEED_P: pts.append("s:+")
		Globals.SPEED_PP: pts.append("s:++")
		Globals.SPEED_PPP: pts.append("s:+++")
		Globals.SPEED_PPPP: pts.append("s:++++")
		Globals.SPEED_CUSTOM: pts.append("s:c%.2f" % Globals.speed_multi[Globals.SPEED_CUSTOM])
	match health_model:
		Globals.HP_OLD: pts.append("hp_old")
		Globals.HP_SOUNDSPACE: pass
	pts.append("hitw:%s" % String(floor(hitwindow_ms)))
	var hb = note_hitbox_size
	pts.append("hbox:%.02f" % note_hitbox_size)
	pts.append("ar:%d" % sign(approach_rate))
	if not for_pb and start_offset != 0: pts.append("so:%f" % start_offset)
	if music_volume_db <= -50: pts.append("silent")

	if mod_sudden_death: pts.append("m_sd")
	if mod_extra_energy: pts.append("m_morehp")
	if mod_no_regen: pts.append("m_noregen")
	if mod_mirror_x: pts.append("m_mirror_x")
	if mod_mirror_y: pts.append("m_mirror_y")
	if mod_nearsighted: pts.append("m_nsight")
	if mod_ghost: pts.append("m_ghost")
	if mod_sudden_death: pts.append("m_sd")
	if mod_chaos: pts.append("m_chaos")
	if invert_mouse: pts.append("m_im")
	if mod_earthquake: pts.append("m_earthquake")
	if mod_360: pts.append("m_360")
	if mod_360 and mod_360_shuffle: pts.append("m_360s")
	if mod_strobe: pts.append("m_strobe")
	if mod_hardrock: pts.append("m_hardrock")
	if mod_harderrock: pts.append("m_harderrock")
	if mod_hard_mode: pts.append("m_hardmode")
	if mod_flashlight: pts.append("m_flashlight")
	if mod_true_flashlight: pts.append("m_trueflashlight")
	if mod_reverse: pts.append("m_reverse")
	if mod_blox_saber: pts.append("m_blox")
	if mod_drunk: pts.append("m_drunk")
	if mod_rotate_right: pts.append("m_rotr")
	if mod_rotate_left: pts.append("m_rotl")
	if mod_flip_right: pts.append("m_flipr")
	if mod_flip_left: pts.append("m_flipl")
	if mod_nofail: pts.append("m_nofail")

	pts.sort()

	var s: String = ""
	for i in range(pts.size()):
		if i != 0: s += ";"
		s += pts[i]

	return s


func parse_pb_str(txt: String):
	var data: Dictionary = {}
	var pts: Array = txt.split(";", false)
	data.health_model = Globals.HP_SOUNDSPACE

	data.start_offset = 0
	data.mod_sudden_death = false
	data.mod_extra_energy = false
	data.mod_no_regen = false
	data.mod_mirror_x = false
	data.mod_mirror_y = false
	data.mod_nearsighted = false
	data.mod_ghost = false
	data.mod_chaos = false
	data.invert_mouse = false
	data.mod_earthquake = false
	data.mod_hardrock = false
	data.mod_harderrock = false
	data.mod_hard_mode = false
	data.mod_flashlight = false
	data.mod_true_flashlight = false
	data.mod_reverse = false
	data.mod_blox_saber = false
	data.mod_drunk = false
	data.mod_rotate_right = false
	data.mod_rotate_left = false
	data.mod_flip_right = false
	data.mod_flip_left = false
	data.mod_nofail = false
	data.mod_strobe = false
	data.mod_360 = false
	data.mod_360_shuffle = false # (after mod_360: applied in this order)

	for s in pts:
		if s.begins_with("s:c"):
			data.mod_speed_level = Globals.SPEED_CUSTOM
			data.custom_speed = float(s.substr(3))
		elif s.begins_with("hitw:"):
			data.hitwindow_ms = float(s.substr(5))
		elif s.begins_with("so:"):
			data.start_offset = float(s.substr(3))
		elif s.begins_with("hbox:"):
			data.note_hitbox_size = float(s.substr(5))
		else:
			match s:
				"s:----": data.mod_speed_level = Globals.SPEED_MMMM
				"s:---": data.mod_speed_level = Globals.SPEED_MMM
				"s:--": data.mod_speed_level = Globals.SPEED_MM
				"s:-": data.mod_speed_level = Globals.SPEED_M
				"s:=": data.mod_speed_level = Globals.SPEED_NORMAL
				"s:+": data.mod_speed_level = Globals.SPEED_P
				"s:++": data.mod_speed_level = Globals.SPEED_PP
				"s:+++": data.mod_speed_level = Globals.SPEED_PPP
				"s:++++": data.mod_speed_level = Globals.SPEED_PPPP
				"hp_old": data.health_model = Globals.HP_OLD
				"m_sd": data.mod_sudden_death = true
				"m_morehp": data.mod_extra_energy = true
				"m_noregen": data.mod_no_regen = true
				"m_mirror_x": data.mod_mirror_x = true
				"m_mirror_y": data.mod_mirror_y = true
				"m_nsight": data.mod_nearsighted = true
				"m_ghost": data.mod_ghost = true
				"m_chaos": data.mod_chaos = true
				"m_im": data.invert_mouse = true
				"m_earthquake": data.mod_earthquake = true
				"m_strobe": data.mod_strobe = true
				"m_360": data.mod_360 = true
				"m_360s": data.mod_360_shuffle = true
				"m_hardrock": data.mod_hardrock = true
				"m_harderrock": data.mod_harderrock = true
				"m_hardmode": data.mod_hard_mode = true
				"m_flashlight": data.mod_flashlight = true
				"m_trueflashlight": data.mod_true_flashlight = true
				"m_reverse": data.mod_reverse = true
				"m_blox": data.mod_blox_saber = true
				"m_drunk": data.mod_drunk = true
				"m_rotr": data.mod_rotate_right = true
				"m_rotl": data.mod_rotate_left = true
				"m_flipr": data.mod_flip_right = true
				"m_flipl": data.mod_flip_left = true
				"m_nofail": data.mod_nofail = true
	return data
var prev_state: Dictionary = {}
func save_current_state():
	prev_state = parse_pb_str(generate_pb_str())
	# someone else's settings are on (a leaderboard replay with their settings:
	# SpectateSettings): their hit window and hitbox aren't yours, keep yours
	if has_meta("spec_backup"):
		var backup: Dictionary = get_meta("spec_backup")
		for k in prev_state.keys():
			if backup.has(k):
				prev_state[k] = backup[k]
func restore_prev_state(): for k in prev_state.keys(): set(k, prev_state.get(k))
func apply_state(state: Dictionary): for k in state.keys(): set(k, state.get(k))


var personal_bests: Dictionary = {}
func convert_song_pbs(song: Song):
	for pb in personal_bests.get(song.id, []):
		mod_extra_energy = pb.mod_extra_energy
		mod_no_regen = pb.mod_no_regen
		mod_speed_level = pb.mod_speed_level
		var npb = {
			"position": pb.position,
			"length": pb.length,
			"hit_notes": pb.hit_notes,
			"total_notes": pb.total_notes,
			"pauses": pb.pauses,
			"has_passed": pb.has_passed
		}
		song.set_pb_if_better(generate_pb_str(true), npb)
# Bests and score history used to sit in the user folder Rhythia Nightly
# shares, and Nightly deleted Chromia's. The first start with the chromia folder
# copies them in (Nightly keeps the old ones).
static func _copy_tree(from: String, to: String):
	var d := Directory.new()
	if d.open(from) != OK:
		return
	d.make_dir_recursive(to)
	d.list_dir_begin(true, true)
	var fn := d.get_next()
	while fn != "":
		if d.current_is_dir():
			_copy_tree(from.plus_file(fn), to.plus_file(fn))
		else:
			d.copy(from.plus_file(fn), to.plus_file(fn))
		fn = d.get_next()
	d.list_dir_end()

func _move_to_chromia_folder(dir: Directory):
	if not dir.dir_exists(user_best_dir) and dir.dir_exists(Globals.p("user://bests")):
		_copy_tree(Globals.p("user://bests"), user_best_dir)
		trail("bests copied to the chromia folder")
	var sh: String = load("res://scripts/ScoreHistory.gd").DIR
	if not dir.dir_exists(sh) and dir.dir_exists("user://score_history"):
		_copy_tree("user://score_history", sh)

func load_pbs():
	var file: File = File.new()
	if file.file_exists(Globals.p("user://pb.json")):
		file.open(Globals.p("user://pb.json"), File.READ)
		personal_bests = parse_json(file.get_as_text())
		file.close()
	elif file.file_exists(Globals.p("user://pb")):
		file.open(Globals.p("user://pb"), File.READ)
		var ver: int = file.get_16()
		var x: int = file.get_16()
		while not file.eof_reached():
			if x == 16384 or file.eof_reached():
				file.close()
				return
			var songid: String
			if ver == 2: songid = file.get_pascal_string()
			else: songid = file.get_line()
			personal_bests[songid] = []
			x = file.get_16()
			while x == 69:
				var pb = {}
				pb.has_passed = bool(file.get_8())
				pb.mod_extra_energy = bool(file.get_8())
				pb.mod_no_regen = bool(file.get_8())
				pb.mod_speed_level = file.get_8()
				pb.position = file.get_64()
				pb.length = file.get_64()
				pb.hit_notes = file.get_32()
				pb.total_notes = file.get_32()
				pb.pauses = file.get_16()
				personal_bests[songid].append(pb)
				x = file.get_16()
		file.close()


func is_lacunella_enabled():
	var cdat = File.new()
	if cdat.file_exists("user://lacunella.dat"):
		cdat.open("user://lacunella.dat", File.READ)
		var ctxt = cdat.get_as_text()
		if ctxt.to_upper() == "MEOW": return true
	return false


func memory_lacu():
	var cdata = File.new()
	if cdata.file_exists("user://memory.dat"):
		cdata.open("user://memory.dat", File.READ)
		var ctxt = cdata.get_as_text()
		if ctxt.to_upper() == "DYAMO": return true
	return false


func scol(c: Color) -> String:
	return c.to_html(c.a != 1)
func lcol(data: Dictionary, target: String) -> void:
	if data.has(target) and Color(data[target]):
		set(target, Color(data[target]))


const current_sf_version = 48
func load_saved_settings(saveFile: String = Globals.p("user://settings.json")):
	if Input.is_key_pressed(KEY_CONTROL) and Input.is_key_pressed(KEY_L):
		print("force settings read error")
		return -1
	var file: File = File.new()

	if not file.file_exists(saveFile) and saveFile.ends_with(".json"):
		# (closed in the instant a save was swapping the new file in: the new
		# one, complete, is still beside it; else the copy from the run before)
		for ext in [".tmp", ".bak"]:
			if not file.file_exists(saveFile) and file.file_exists(saveFile + ext) and file.open(saveFile + ext, File.READ) == OK:
				var side = JSON.parse(file.get_as_text())
				file.close()
				if not side.error and typeof(side.result) == TYPE_DICTIONARY and not side.result.empty():
					Directory.new().copy(saveFile + ext, saveFile)
					trail("settings file missing: %s put in its place" % (saveFile + ext).get_file())

	if file.file_exists(saveFile):
		var err = file.open(saveFile, File.READ)
		if err != OK:
			print("file.open failed"); return -2
		var decode = JSON.parse(file.get_as_text())
		file.close()
		if decode.error or typeof(decode.result) != TYPE_DICTIONARY or decode.result.empty():
			# empty or damaged (the game was closed while writing it, in older
			# versions): the copy kept from the run before, if it's good
			var bf := File.new()
			if bf.file_exists(saveFile + ".bak") and bf.open(saveFile + ".bak", File.READ) == OK:
				var bdec = JSON.parse(bf.get_as_text())
				bf.close()
				if not bdec.error and typeof(bdec.result) == TYPE_DICTIONARY and not bdec.result.empty():
					decode = bdec
					trail("settings file unreadable: the copy from the run before was used (%s)" % (saveFile + ".bak").get_file())
					Globals.call_deferred("notify", Globals.NOTIFY_WARN, "Your settings file was damaged, so the copy kept from last time was used. A few recent changes may be missing.", "Settings")

		if decode.error:
			print("!!! Error on line " + str(decode.error_line) + ": " + decode.error_string)
			return ((-100) - decode.error)

		if typeof(decode.result) != TYPE_DICTIONARY:
			print("!!! settings file is not a JSON object")
			return -3
		var data: Dictionary = decode.result
		# (settings an older version left out when it saved: back from the copy)
		var kept: Dictionary = _kept_settings(saveFile)
		for k in kept.keys():
			if not data.has(k):
				data[k] = kept[k]
		# A value of an unexpected type (hand-edited file, another version) stopped
		# the loading at that line, which also left the loading screen stuck.
		# Such values are left out so every other setting still loads.
		for k in data.keys():
			var vt := typeof(data[k])
			if vt == TYPE_NIL:
				data.erase(k)
				continue
			var is_num := vt == TYPE_BOOL or vt == TYPE_INT or vt == TYPE_REAL
			var ct := typeof(get(k)) if not k in ["vsync_enabled", "window_fullscreen", "window_borderless", "normal_fullscreen", "target_fps"] else TYPE_BOOL
			if (ct == TYPE_BOOL or ct == TYPE_INT or ct == TYPE_REAL) and not is_num and not (k == "edge_drift" and vt == TYPE_STRING):
				print("[settings] ignoring %s (unexpected value %s)" % [k, data[k]])
				data.erase(k)
			elif ct == TYPE_COLOR and vt != TYPE_STRING:
				print("[settings] ignoring %s (unexpected value %s)" % [k, data[k]])
				data.erase(k)
			elif k.ends_with("_volume") and not is_num and vt != TYPE_STRING:
				data.erase(k)

		if data.has("hlm_converted"):
			hlm_converted = data.hlm_converted
		if data.has("approach_rate"):
			approach_rate = data.approach_rate
		if data.has("sensitivity"):
			sensitivity = data.sensitivity
		if data.has("play_hit_snd"):
			play_hit_snd = data.play_hit_snd
		if data.has("play_miss_snd"):
			play_miss_snd = data.play_miss_snd
		if data.has("auto_preview_song"):
			auto_preview_song = data.auto_preview_song
		# (only as texts: a number or anything else there, compared with a text,
		# stopped the loading right here, near the top, and every setting below
		# was back to default at that start, then saved that way)
		if data.get("update_channel") is String and (data.update_channel == "stable" or data.update_channel == "test"):
			update_channel = data.update_channel
		if data.has("tried_test_builds") and bool(data.tried_test_builds):
			tried_test_builds = true
		if data.get("tester_channel") is String and (data.tester_channel == "stable" or data.tester_channel == "test"):
			tester_channel = data.tester_channel
		_load_update_channel() # (this device's choice wins over a profile's copy)
		if data.has("disable_bg_effects"):
			disable_bg_effects = data.disable_bg_effects
		if data.has("rbx_hit_react"):
			rbx_hit_react = bool(data.rbx_hit_react)
		if data.has("vsync_enabled"):
			_desk_vsync = bool(data.vsync_enabled)
			if not vr:
				OS.vsync_enabled = data.vsync_enabled


		if not vr:
			OS.vsync_via_compositor = false
		if data.has("window_fullscreen") and not vr:
			OS.window_fullscreen = data.window_fullscreen
		if data.has("selected_colorset"):
			var cset = registry_colorset.get_item(data.selected_colorset)
			if cset: select_colorset(cset)
		if data.has("selected_hit_sound_id"):
			var hs = registry_hit_sound.get_item(data.selected_hit_sound_id)
			if hs: select_hit_sound(hs)
		if data.has("selected_miss_sound_id"):
			var ms = registry_miss_sound.get_item(data.selected_miss_sound_id)
			if ms: select_miss_sound(ms)
		if data.has("selected_border_id"):
			var bd = registry_border.get_item(data.selected_border_id)
			if bd: select_border(bd)
		if data.has("cam_unlock"):
			cam_unlock = data.cam_unlock
		if data.has("show_config"):
			show_config = data.show_config
		if data.has("enable_grid"):
			enable_grid = data.enable_grid
		if data.has("cursor_scale"):
			cursor_scale = data.cursor_scale
		if data.has("partner_cursor_opacity"):
			partner_cursor_opacity = clamp(float(data.partner_cursor_opacity), 0.0, 1.0)
		if data.has("note_size"):
			note_size = data.note_size
		if data.has("note_spin_x"):
			note_spin_x = data.note_spin_x
		if data.has("note_spin_y"):
			note_spin_y = data.note_spin_y
		if data.has("note_spin_z"):
			note_spin_z = data.note_spin_z
		if data.has("note_opacity"):
			note_opacity = data.note_opacity
		if data.has("note_brightness"):
			note_brightness = clamp(float(data.note_brightness), 0.1, 2.0)
		if data.has("edge_drift"):
			edge_drift = dser_float(data.edge_drift)
		if data.has("enable_drift_cursor"):
			enable_drift_cursor = data.enable_drift_cursor
		if data.has("follow_drift_cursor"):
			follow_drift_cursor = data.follow_drift_cursor
		if data.has("hitwindow_ms"):
			hitwindow_ms = data.hitwindow_ms
		if data.has("speed_hitwindow"):
			speed_hitwindow = data.speed_hitwindow
		if data.has("restart_on_death"):
			restart_on_death = data.restart_on_death
		if data.has("auto_skip"):
			auto_skip = bool(data.auto_skip)
		if data.has("death_slowdown_enabled"):
			death_slowdown_enabled = data.death_slowdown_enabled
		if data.has("cursor_spin"):
			cursor_spin = data.cursor_spin
		if data.has("selected_space"):
			var world = registry_world.get_item(RETIRED_WORLDS.get(data.selected_space, data.selected_space))
			if world:
				select_world(world)
		if data.has("enable_border"):
			enable_border = data.enable_border
		if data.has("selected_mesh"):
			var mesh = registry_mesh.get_item(data.selected_mesh)
			if mesh:
				select_mesh(mesh)
		if data.has("play_menu_music"):
			play_menu_music = data.play_menu_music
		if data.has("disable_pausing"):
			disable_pausing = data.disable_pausing
		if data.has("note_hitbox_size"):
			note_hitbox_size = data.note_hitbox_size
		if data.has("lead_in_ms"):
			lead_in_ms = data.lead_in_ms
		if data.has("mute_global_chat"):
			mute_global_chat = data.mute_global_chat
		if data.has("allow_lobby_invites"):
			allow_lobby_invites = bool(data.allow_lobby_invites)
		if data.has("offline_mode"):
			offline_mode = bool(data.offline_mode)
		if data.has("passes_to_main"):
			passes_to_main = bool(data.passes_to_main)
		if data.has("allow_spectators"):
			allow_spectators = bool(data.allow_spectators)
		if data.has("share_maps_with_spectators"):
			share_maps_with_spectators = bool(data.share_maps_with_spectators)
		if data.has("spectate_chat_notify"):
			spectate_chat_notify = bool(data.spectate_chat_notify)
		if data.has("translate_chat"):
			translate_chat = bool(data.translate_chat)
		if data.has("spectate_favorites") and data.spectate_favorites is Array:
			spectate_favorites = []
			for n in data.spectate_favorites:
				if typeof(n) in [TYPE_INT, TYPE_REAL, TYPE_STRING]: # (anything else stopped the loading)
					spectate_favorites.append(int(n))
		if data.has("mute_lobby_chat"):
			mute_lobby_chat = data.mute_lobby_chat
		if data.has("spawn_distance"):
			spawn_distance = data.spawn_distance
		if data.has("custom_speed"):
			set("custom_speed", data.custom_speed)
		if data.has("note_spawn_effect"):
			note_spawn_effect = data.note_spawn_effect
		if data.has("display_true_combo"):
			display_true_combo = data.display_true_combo

		if data.has("parallax"):
			parallax = data.parallax
		if data.has("ui_parallax"):
			ui_parallax = data.ui_parallax
		if data.has("grid_parallax"):
			grid_parallax = data.grid_parallax

		if data.has("fov"):
			fov = data.fov
		if data.has("hit_fov"):
			hit_fov = data.hit_fov
		if data.has("hit_fov_additive"):
			hit_fov_additive = data.hit_fov_additive
		if data.has("hit_fov_exponential"):
			hit_fov_exponential = data.hit_fov_exponential
		if data.has("hit_fov_instant"):
			hit_fov_instant = bool(data.hit_fov_instant)
		if data.has("hit_fov_amplifier"):
			hit_fov_amplifier = data.hit_fov_amplifier
		if data.has("hit_fov_decay"):
			hit_fov_decay = data.hit_fov_decay
		if data.has("fade_length"):
			fade_length = data.fade_length
		# older Chromia builds always saved the hit effect settings as false; only trust them once re-added
		if data.has("show_hit_effect") and data.has("hit_effects_v2"):
			show_hit_effect = bool(data.show_hit_effect)
		if data.has("hit_effect_at_cursor") and data.has("hit_effects_v2"):
			hit_effect_at_cursor = bool(data.hit_effect_at_cursor)
		if data.has("show_miss_effect") and data.has("hit_effects_v2"):
			show_miss_effect = bool(data.show_miss_effect)
		if data.has("selected_hit_effect") and registry_effect:
			var hit_eff = registry_effect.get_item(Globals.s(data.selected_hit_effect))
			if hit_eff: select_hit_effect(hit_eff)
		if data.has("selected_miss_effect") and registry_effect:
			var miss_eff = registry_effect.get_item(Globals.s(data.selected_miss_effect))
			if miss_eff: select_miss_effect(miss_eff)
		if data.has("lock_mouse"):
			lock_mouse = data.lock_mouse
		if data.has("absolute_mode"):
			absolute_mode = data.absolute_mode
		new_absolute_mode = bool(data.get("new_absolute_mode", false))
		raw_mouse = bool(data.get("raw_mouse", false))
		if data.has("absolute_scale"):
			absolute_scale = data.absolute_scale
		if data.has("cursor_trail"):
			cursor_trail = data.cursor_trail
		if data.has("trail_mode_scale"):
			trail_mode_scale = data.trail_mode_scale
		if data.has("trail_mode_opacity"):
			trail_mode_opacity = data.trail_mode_opacity
		if data.has("trail_detail"):
			trail_detail = data.trail_detail
		if data.has("trail_time"):
			trail_time = data.trail_time
		if data.has("trail_opacity"):
			trail_opacity = clamp(float(data.trail_opacity), 0.0, 1.0)
		if data.has("trail_gradient_enabled"):
			trail_gradient_enabled = bool(data.trail_gradient_enabled)
		if data.has("trail_gradient") and typeof(data.trail_gradient) == TYPE_ARRAY:
			trail_gradient = data.trail_gradient
		if data.has("custombg_color") and typeof(data.custombg_color) == TYPE_STRING and data.custombg_color.is_valid_html_color():
			custombg_color = Color(data.custombg_color)
		if data.has("favorite_meshes") and typeof(data.favorite_meshes) == TYPE_ARRAY:
			favorite_meshes = []
			for fav_mesh in data.favorite_meshes:
				favorite_meshes.append(str(fav_mesh))
		if data.has("favorite_colorsets") and typeof(data.favorite_colorsets) == TYPE_ARRAY:
			favorite_colorsets = []
			for fav_id in data.favorite_colorsets:
				favorite_colorsets.append(str(fav_id))
		if data.has("realistic_autoplay"):
			realistic_autoplay = bool(data.realistic_autoplay)
		if data.has("max_fps_mode"):
			max_fps_mode = bool(data.max_fps_mode)
			if max_fps_mode and not vr: call_deferred("apply_max_fps_mode")
		if data.has("pc_no_delay"):
			pc_no_delay = bool(data.pc_no_delay)
		if data.has("perf_logger"):
			self.perf_logger = bool(data.perf_logger)
		if data.has("render_res") and RENDER_RES_CHOICES.has(int(data.render_res)):
			render_res = int(data.render_res)
		call_deferred("apply_render_res")
		if data.has("legacy_mouse"):
			legacy_mouse = bool(data.legacy_mouse)
		if data.has("show_map_rp"):
			show_map_rp = bool(data.show_map_rp)
		if data.has("frame_smoothing"):
			frame_smoothing = bool(data.frame_smoothing)
		if data.has("stream_mode"):
			stream_mode = bool(data.stream_mode)
		if data.has("menu_fps_limit"):
			menu_fps_limit = bool(data.menu_fps_limit)
		if data.has("settings_backup"):
			settings_backup = bool(data.settings_backup)
		if data.has("settings_backup_profile_only"):
			settings_backup_profile_only = bool(data.settings_backup_profile_only)
		if data.has("fs_cap_hz"):
			fs_cap_hz = clamp(float(data.fs_cap_hz), 0.0, 240.0)
		if data.has("fs_auto_rate"):
			fs_auto_rate = bool(data.fs_auto_rate)
		if not fs_auto_rate:
			fs_cap_hz = 0.0 # (a rate held from before this was a choice: let go of)
		if data.has("new_settings_ui"):
			new_settings_ui = bool(data.new_settings_ui)
		if data.has("settings_side_tabs"):
			settings_side_tabs = bool(data.settings_side_tabs)
		if data.has("settings_hidden_tabs") and data.settings_hidden_tabs is Array:
			settings_hidden_tabs = data.settings_hidden_tabs
		if data.has("settings_collapsible"):
			settings_collapsible = bool(data.settings_collapsible)
		if data.has("settings_collapsed") and data.settings_collapsed is Array:
			settings_collapsed = data.settings_collapsed
		if data.has("map_grid"):
			map_grid = bool(data.map_grid)
		if data.has("is_staff"):
			is_staff = bool(data.is_staff)
		if data.has("lb_device"):
			lb_device = String(data.lb_device)
			if lb_device == "quest": # (Quest is VR now)
				lb_device = "vr"
		if data.has("friend_position"):
			friend_position = data.friend_position
		if data.has("show_hp_bar"):
			show_hp_bar = data.show_hp_bar
		if data.has("show_timer"):
			show_timer = data.show_timer
		if data.has("show_left_panel"):
			show_left_panel = data.show_left_panel
		if data.has("show_right_panel"):
			show_right_panel = data.show_right_panel
		if data.has("attach_hp_to_grid"):
			attach_hp_to_grid = data.attach_hp_to_grid
		if data.has("attach_timer_to_grid"):
			attach_timer_to_grid = data.attach_timer_to_grid
		if data.has("rainbow_grid"):
			rainbow_grid = data.rainbow_grid
		if data.has("rainbow_hud"):
			rainbow_hud = data.rainbow_hud
		if data.has("colorset_hud"):
			colorset_hud = bool(data.colorset_hud)

		if data.has("show_warnings"):
			show_warnings = data.show_warnings
		if data.has("record_replays"):
			should_ask_about_replays = false
			record_replays = data.record_replays
		if data.has("alt_cam"):
			alt_cam = data.alt_cam
		if data.has("hide_replay_ui"):
			hide_replay_ui = bool(data.hide_replay_ui)
		for rk in ["replay_cursor_path", "replay_note_hitbox", "replay_frame_marker"]:
			if data.has(rk):
				set(rk, bool(data[rk]))
		if data.has("replay_cursor_path_ms"):
			replay_cursor_path_ms = clamp(float(data.replay_cursor_path_ms), 100.0, 5000.0)
		if data.has("sort_by_stars"):
			sort_by_stars = bool(data.sort_by_stars)
		if data.has("sort_by_plays"):
			sort_by_plays = bool(data.sort_by_plays)
		if data.has("map_sort"):
			map_sort = String(data.map_sort)
		if data.has("random_colorset"):
			random_colorset = bool(data.random_colorset)
		if data.has("show_xp_notifications"):
			show_xp_notifications = bool(data.show_xp_notifications)
		if data.has("half_ghost_strength"):
			half_ghost_strength = clamp(float(data.half_ghost_strength), 0.1, 1.0)
		if data.has("half_ghost_ms"):
			half_ghost_ms = clamp(float(data.half_ghost_ms), 20.0, 2000.0)
		if data.has("record_mode"):
			record_mode = data.record_mode
		if data.has("resolution"):
			resolution = data.resolution
		if data.has("record_limit"):
			record_limit = data.record_limit
		if data.has("show_accuracy_bar"):
			show_accuracy_bar = data.show_accuracy_bar
		if data.has("show_letter_grade"):
			show_letter_grade = data.show_letter_grade
		if data.has("show_fc_grade"):
			show_fc_grade = data.show_fc_grade
		if data.has("simple_hud"):
			simple_hud = data.simple_hud
		if data.has("hide_spectators_list"):
			hide_spectators_list = bool(data.hide_spectators_list)
		if data.has("settings_preview"):
			settings_preview = bool(data.settings_preview)
		if data.has("settings_preview_rect") and data.settings_preview_rect is Array and data.settings_preview_rect.size() == 4:
			settings_preview_rect = data.settings_preview_rect
		if data.has("show_sp_hud"):
			show_sp_hud = bool(data.show_sp_hud)
		if data.has("show_lb_rank"):
			show_lb_rank = bool(data.show_lb_rank)
		if data.has("faraway_hud"):
			faraway_hud = data.faraway_hud
		if data.has("music_offset"):
			music_offset = data.music_offset
		if data.has("auto_maximize"):
			auto_maximize = data.auto_maximize
			if auto_maximize and not vr: OS.window_maximized = true
		if data.has("window_fullscreen") and not vr:
			OS.window_fullscreen = data.window_fullscreen
		if data.has("window_borderless") and not vr:
			set_borderless_windowed(data.window_borderless)
		# (a test build had a second, non-exclusive "Fullscreen" for a day: it
		# felt different, so it's the one Fullscreen again)
		# (none of the window settings while VR runs: on the Quest a fullscreen
		# change mid-game left the headset black until the game restarted, after
		# switching to a settings profile or putting on a skin)
		if data.has("normal_fullscreen") and bool(data.normal_fullscreen) and not OS.window_fullscreen and not vr:
			OS.window_borderless = false
			OS.window_fullscreen = true
		if data.has("cursor_face_velocity"):
			cursor_face_velocity = data.cursor_face_velocity
		if data.has("seasonal_themes"):
			# (December 2026: the Christmas menu starts on for everyone, also for those who had
			# Seasonal Themes off; turning it off after that is kept, "seasonal_dec26" marks it)
			var december_first: bool = int(OS.get_date().month) == 12 and not data.has("seasonal_dec26")
			seasonal_themes = true if december_first else bool(data.seasonal_themes)
		if data.has("seasonal_themes_vr"):
			seasonal_themes_vr = bool(data.seasonal_themes_vr)
		emit_signal("wave_menu_changed", wave_menu)
		if data.has("cursor_glow"):
			cursor_glow = bool(data.cursor_glow)
		if data.has("cursor_glow_size"):
			cursor_glow_size = clamp(float(data.cursor_glow_size), 1.0, 10.0)
		if data.has("cursor_glow_strength"):
			cursor_glow_strength = clamp(float(data.cursor_glow_strength), 0.0, 3.0)
		if data.has("cursor_glow_trail"):
			cursor_glow_trail = bool(data.cursor_glow_trail)
		if data.has("cursor_glow_pulse"):
			cursor_glow_pulse = bool(data.cursor_glow_pulse)
		if data.has("cursor_glow_custom_color"):
			cursor_glow_custom_color = bool(data.cursor_glow_custom_color)
		if data.has("note_visual_approach"):
			note_visual_approach = data.note_visual_approach
		if data.has("visual_approach_follow"):
			visual_approach_follow = data.visual_approach_follow
		if data.has("score_popup"):
			score_popup = data.score_popup
		if data.has("billboard_score"):
			billboard_score = data.billboard_score
		if data.has("mirror_buttons"):
			mirror_buttons = data.mirror_buttons
		if data.has("smart_trail"):
			smart_trail = data.smart_trail
		if data.has("sfx_2d"):
			sfx_2d = data.sfx_2d

		if data.has("pause_ui_opacity"):
			pause_ui_opacity = data.pause_ui_opacity
		if data.has("grade_ss_saturation"):
			grade_ss_saturation = data.grade_ss_saturation
		if data.has("grade_ss_value"):
			grade_ss_value = data.grade_ss_value
		if data.has("grade_ss_shine"):
			grade_ss_shine = data.grade_ss_shine
		if data.has("grade_s_shine"):
			grade_s_shine = data.grade_s_shine

		if data.has("cursor_color_type"):
			cursor_color_type = data.cursor_color_type
		elif data.has("rainbow_cursor"):
			cursor_color_type = Globals.CURSOR_RAINBOW

		if data.has("target_fps"):
			_desk_fps = int(data.target_fps)
			if not vr:
				Engine.target_fps = data.target_fps
		if data.has("disable_intro"):
			disable_intro = data.disable_intro
		# The Wave Menu became the default (oct31-2026): turned on once for
		# everyone (its own colours, not the colorset's); after that it's
		# whatever you pick
		# (and once more when its Experimental switch went away, nov29-2026: the
		# Waves are on by default; Menu Customizer > Off turns the background off)
		if data.has("wave_menu") and data.has("wave_menu_default_v2"):
			self.wave_menu = bool(data.wave_menu)
		else:
			self.wave_menu = true
		if data.has("wave_menu_colorset") and data.has("wave_menu_default_v1"):
			self.wave_menu_colorset = bool(data.wave_menu_colorset)
		else:
			self.wave_menu_colorset = false
		if data.has("xp_boost"):
			xp_boost = bool(data.xp_boost)
		# (before controller_detect_v2 it was switched on by itself when you
		# pressed Play with a controller plugged in: given back once)
		if data.has("ignore_controller_detection") and data.has("controller_detect_v2"):
			ignore_controller_detection = bool(data.ignore_controller_detection)
		else:
			ignore_controller_detection = false
		if data.has("expand_hud_onhr"):
			expand_hud_onhr = data.expand_hud_onhr

		if data.has("master_volume"):
			AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Master"), dser_float(data.master_volume))
		if data.has("music_volume"):
			AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), dser_float(data.music_volume))
		if data.has("hit_volume"):
			AudioServer.set_bus_volume_db(AudioServer.get_bus_index("HitSound"), dser_float(data.hit_volume))
		if data.has("miss_volume"):
			AudioServer.set_bus_volume_db(AudioServer.get_bus_index("MissSound"), dser_float(data.miss_volume))
		if data.has("fail_volume"):
			AudioServer.set_bus_volume_db(AudioServer.get_bus_index("FailSound"), dser_float(data.fail_volume))
		if data.has("pb_volume"):
			AudioServer.set_bus_volume_db(AudioServer.get_bus_index("PBSound"), dser_float(data.pb_volume))

		if data.has("ensure_hitsync"):
			ensure_hitsync = data.ensure_hitsync
		if data.has("retain_song_pitch"):
			retain_song_pitch = data.retain_song_pitch
		if data.has("do_note_pushback"):
			do_note_pushback = data.do_note_pushback
		if data.has("show_stats"):
			show_stats = data.show_stats
		if data.has("hit_pitch"):
			hit_pitch = data.hit_pitch
		if data.has("hit_pitch_min"):
			hit_pitch_min = data.hit_pitch_min
		if data.has("hit_pitch_max"):
			hit_pitch_max = data.hit_pitch_max
		if data.has("half_ghost"):
			half_ghost = data.half_ghost

		if data.has("language"):
			language = data.language
			Globals.apply_language_locale(language)



		if data.has("last_search_incl_online"):
			last_search_incl_online = data.last_search_incl_online
		if data.has("show_touch_indicator"):
			show_touch_indicator = bool(data.show_touch_indicator)
		if data.has("sound_space_mode"):
			sound_space_mode = bool(data.sound_space_mode)
		if data.has("track_plays"):
			track_plays = bool(data.track_plays)
		if data.has("ss_gameplay_only"):
			ss_gameplay_only = bool(data.ss_gameplay_only)
		if data.has("always_show_crash_log"):
			always_show_crash_log = bool(data.always_show_crash_log)
		if data.has("send_crash_logs"):
			send_crash_logs = bool(data.send_crash_logs)
		if data.has("ss_score_popups"):
			ss_score_popups = bool(data.ss_score_popups)
		if data.has("ss_hud"):
			ss_hud = bool(data.ss_hud)
		if data.has("hud_font"):
			hud_font = String(data.hud_font)
		if data.has("hud_font_size"):
			hud_font_size = clamp(float(data.hud_font_size), 50.0, 200.0)
		if data.has("hud_panel_style"):
			hud_panel_style = String(data.hud_panel_style)
		if data.has("hud_panel_size"):
			hud_panel_size = clamp(float(data.hud_panel_size), 50.0, 200.0)
		if data.has("hud_brightness"):
			hud_brightness = clamp(float(data.hud_brightness), 10.0, 200.0)
		for hk in ["hud_panel_x", "hud_panel_y", "hud_bars_y"]:
			if data.has(hk):
				set(hk, clamp(float(data[hk]), -3.0, 3.0))
		if data.has("avatar") and data.avatar is Dictionary:
			avatar = data.avatar
		if data.has("bg_brightness"):
			bg_brightness = clamp(float(data.bg_brightness), 0.0, 100.0)
		for k in ["ss_health_y", "ss_health_w", "ss_progress_y", "ss_progress_w"]:
			if data.has(k):
				set(k, float(data[k]))
		if data.has("mobile_no_delay"):
			mobile_no_delay = bool(data.mobile_no_delay)
		if data.has("mobile_high_hz"):
			mobile_high_hz = bool(data.mobile_high_hz)
		if data.has("mobile_force_120"):
			mobile_force_120 = bool(data.mobile_force_120)
		if data.has("mobile_tuned_v2"):
			mobile_tuned_v2 = bool(data.mobile_tuned_v2)
		if data.has("mobile_tuned_v3"):
			mobile_tuned_v3 = bool(data.mobile_tuned_v3)
		if data.has("mobile_old_cursor"):
			mobile_old_cursor = bool(data.mobile_old_cursor)
		if data.has("mobile_predict_ms"):
			mobile_predict_ms = clamp(float(data.mobile_predict_ms), 0.0, 45.0)
		# (the default went from 18 to 30 ms, nov30-2026: further ahead of the
		# finger, which the touch screen's own delay needs; once, and only for
		# those still on the old default)
		mobile_tuned_v4 = bool(data.get("mobile_tuned_v4", false))
		if not mobile_tuned_v4:
			mobile_tuned_v4 = true
			if abs(mobile_predict_ms - 18.0) < 0.5:
				mobile_predict_ms = 30.0
		if data.has("touch_style") and data.touch_style is Dictionary:
			touch_style = data.touch_style
		if data.has("vr_grip_rot") and data.vr_grip_rot is Array and data.vr_grip_rot.size() == 3:
			vr_grip_rot = Vector3(float(data.vr_grip_rot[0]), float(data.vr_grip_rot[1]), float(data.vr_grip_rot[2]))
		if data.has("vr_hand_rot") and data.vr_hand_rot is Array and data.vr_hand_rot.size() == 3:
			vr_hand_rot = Vector3(clamp(float(data.vr_hand_rot[0]), -90, 90), clamp(float(data.vr_hand_rot[1]), -90, 90), clamp(float(data.vr_hand_rot[2]), -180, 180))
		if data.has("vr_grip_pos") and data.vr_grip_pos is Array and data.vr_grip_pos.size() == 3:
			vr_grip_pos = Vector3(float(data.vr_grip_pos[0]), float(data.vr_grip_pos[1]), float(data.vr_grip_pos[2]))
		if data.has("vr_menu_size"):
			vr_menu_size = clamp(float(data.vr_menu_size), 40.0, 160.0)
		if data.has("vr_menu_distance"):
			vr_menu_distance = clamp(float(data.vr_menu_distance), 0.8, 4.0)
		if data.has("vr_menu_curve"):
			vr_menu_curve = bool(data.vr_menu_curve)
		if data.has("vr_menu_ui"):
			vr_menu_ui = clamp(float(data.vr_menu_ui), 60.0, 140.0)
		if data.has("vr_grid_distance"):
			vr_grid_distance = clamp(float(data.vr_grid_distance), 0.75, 5.0)
		if data.has("vr_grid_size"):
			vr_grid_size = clamp(float(data.vr_grid_size), 1.0, 2.0) # (never smaller than the default)
		if data.has("vr_sensitivity"):
			vr_sensitivity = clamp(float(data.vr_sensitivity), 0.25, 4.0)
		if data.has("vr_height"):
			vr_height = clamp(float(data.vr_height), -1.0, 1.0)
		if data.has("vr_haptics"):
			vr_haptics = clamp(float(data.vr_haptics), 0.0, 1.0)
		if data.has("vr_haptic_miss"):
			vr_haptic_miss = bool(data.vr_haptic_miss)
		if data.has("vr_hand") and ["default", "paw", "ball", "glove", "robot", "skeleton", "crystal", "snowleopard", "custom", "built"].has(str(data.vr_hand)):
			vr_hand = str(data.vr_hand)
		if data.has("vr_hand_design") and data.vr_hand_design is Array:
			# (checked line by line: only what the Hand Creator itself writes)
			vr_hand_design = load("res://vr/HandCreator.gd").encode(load("res://vr/HandCreator.gd").parse(data.vr_hand_design))
		if data.has("vr_menu_env") and load("res://vr/MenuEnvs.gd").is_valid(str(data.vr_menu_env)):
			vr_menu_env = str(data.vr_menu_env)
		if data.has("vr_play_lock"):
			vr_play_lock = bool(data.vr_play_lock)
		vr_play_lock_frame = []
		if data.has("vr_play_lock_frame") and typeof(data.vr_play_lock_frame) == TYPE_ARRAY and data.vr_play_lock_frame.size() == 12:
			var ok := true
			for v in data.vr_play_lock_frame:
				if not (typeof(v) == TYPE_REAL or typeof(v) == TYPE_INT) or is_nan(float(v)) or is_inf(float(v)):
					ok = false
			if ok:
				for v in data.vr_play_lock_frame:
					vr_play_lock_frame.append(float(v))
		if data.has("vr_play_lock_pitch"):
			vr_play_lock_pitch = clamp(float(data.vr_play_lock_pitch), -1.2, 1.2)
		if data.has("vr_foveation"):
			vr_foveation = int(clamp(int(data.vr_foveation), -1, 3))
			# the old default (2, medium) made the edges of the view look
			# pixelated: low instead, once (a level picked after this stays)
			if vr_foveation == 2 and not data.has("vr_foveation_v2"):
				vr_foveation = 1
			# Low was the default before there was Auto, and Auto is Low at
			# 100%: Low becomes Auto, once (so it follows a higher render
			# resolution; a level picked after this stays)
			if vr_foveation == 1 and not data.has("vr_foveation_auto"):
				vr_foveation = -1
		if data.has("vr_msaa"):
			vr_msaa = int(clamp(int(data.vr_msaa), -1, 1))
		if data.has("vr_refresh_unlock"):
			vr_refresh_unlock = bool(data.vr_refresh_unlock)
		if data.has("vr_refresh"):
			vr_refresh = clamp(float(data.vr_refresh), 0.0, 480.0) # (whatever a headset offers: the list in Settings > VR is the headset's own)
		if data.has("vr_render_scale"):
			vr_render_scale = clamp(float(data.vr_render_scale), 0.5, VR_SCALE_MAX)
		if data.has("vr_glow"):
			vr_glow = int(clamp(int(data.vr_glow), -1, 1))
		if data.has("vr_simple_bg"):
			vr_simple_bg = bool(data.vr_simple_bg)
		if data.has("vr_passthrough"):
			vr_passthrough = bool(data.vr_passthrough)
		if data.has("vr_beam_width"):
			vr_beam_width = clamp(float(data.vr_beam_width), 0.2, 4.0)
		if data.has("vr_beam_color") and data.vr_beam_color is String:
			vr_beam_color = Color(data.vr_beam_color)
		if data.has("vr_beam_rainbow"):
			vr_beam_rainbow = bool(data.vr_beam_rainbow)
		if data.has("vr_hide_beam"):
			vr_hide_beam = bool(data.vr_hide_beam)
		if data.has("vr_lock_beam"):
			vr_lock_beam = bool(data.vr_lock_beam)
		if data.has("vr_aim_from_eyes"):
			vr_aim_from_eyes = bool(data.vr_aim_from_eyes)
		if data.has("vr_binds") and data.vr_binds is Dictionary:
			vr_binds = data.vr_binds
		if data.has("menu_lyric_volume"):
			menu_lyric_volume = clamp(float(data.menu_lyric_volume), 0.0, 1.0)
		if data.has("last_search_incl_broken"):
			last_search_incl_broken = data.last_search_incl_broken
		if data.has("last_search_xp_only"):
			last_search_xp_only = data.last_search_xp_only
		if data.has("last_search_unranked_only"):
			last_search_unranked_only = bool(data.last_search_unranked_only)
		if data.has("last_search_embossed_only"):
			last_search_embossed_only = bool(data.last_search_embossed_only)
		# (the difficulty buttons you turned off stay off after a restart)
		if data.get("last_difficulty_filter") is Array:
			var dfil := []
			for d in data.last_difficulty_filter:
				if (d is int or d is float) and not dfil.has(int(d)):
					dfil.append(int(d))
			last_difficulty_filter = dfil
		if data.has("last_search_completed"):
			last_search_completed = int(clamp(int(data.last_search_completed), 0, 2))

		lcol(data, "grade_s_color")
		lcol(data, "panel_bg")
		lcol(data, "panel_text")
		lcol(data, "unpause_fill_color")
		lcol(data, "unpause_empty_color")
		lcol(data, "how_to_quit")
		lcol(data, "combo_fill_color")
		lcol(data, "combo_empty_color")
		lcol(data, "acc_fill_color")
		lcol(data, "acc_empty_color")
		lcol(data, "energy_fill_color")
		lcol(data, "energy_empty_color")
		lcol(data, "giveup_text")
		lcol(data, "giveup_fill_color")
		lcol(data, "giveup_fill_color_end_skip")
		lcol(data, "timer_text")
		lcol(data, "timer_text_done")
		lcol(data, "timer_text_canskip")
		lcol(data, "timer_fg")
		lcol(data, "timer_bg")
		lcol(data, "timer_fg_done")
		lcol(data, "timer_bg_done")
		lcol(data, "timer_fg_canskip")
		lcol(data, "timer_bg_canskip")
		lcol(data, "miss_flash_color")
		lcol(data, "pause_used_color")
		lcol(data, "miss_text_color")
		lcol(data, "pause_text_color")
		lcol(data, "score_text_color")
		lcol(data, "grade_a_color")
		lcol(data, "grade_b_color")
		lcol(data, "grade_c_color")
		lcol(data, "grade_d_color")
		lcol(data, "grade_f_color")
		lcol(data, "cursor_color")
		lcol(data, "cursor_glow_color")
		lcol(data, "border_color")

		if data.has("glow"):
			glow = data.glow
		if data.has("bloom"):
			bloom = data.bloom
		if data.has("vhs_shader"):
			vhs_shader = data.vhs_shader


	elif file.file_exists(Globals.p("user://settings")):
		var err = file.open(Globals.p("user://settings"), File.READ)
		if err != OK:
			print("file.open failed"); return 1
		var sv: int = file.get_16()
		if sv <= 3 or sv > current_sf_version:
			print("invalid file version"); return 2
		approach_rate = file.get_float()
		sensitivity = file.get_float()
		play_hit_snd = bool(file.get_8())
		play_miss_snd = bool(file.get_8())
		if sv >= 4: auto_preview_song = bool(file.get_8())
		if file.get_8() != 0:
			print("integ 1"); return 3
		var old_vsync := bool(file.get_8())
		var _old_comp := file.get_8()
		var old_full := bool(file.get_8())
		if not vr:
			OS.vsync_enabled = old_vsync
			OS.vsync_via_compositor = false
			OS.window_fullscreen = old_full

		var cset = registry_colorset.get_item(file.get_line())
		if cset: select_colorset(cset)

		if sv >= 5:
			parallax = file.get_float()
		if sv >= 6:
			cam_unlock = bool(file.get_8())

		if sv >= 17:
			if file.get_8() != 215:
				print("integ 2"); return 4

		if sv >= 7:
			show_config = bool(file.get_8())
			enable_grid = false
		if sv >= 8:
			cursor_scale = file.get_float()

		if sv >= 17:
			if file.get_8() != 43:
				print("integ 3"); return 5

		if sv >= 9:
			edge_drift = file.get_float()
			enable_drift_cursor = bool(file.get_8())
		if sv >= 10:
			hitwindow_ms = file.get_float()

		if sv >= 17:
			if file.get_8() != 117:
				print("integ 4"); return 6

		if sv >= 11:
			cursor_spin = file.get_float()
		if sv >= 12:
			music_volume_db = file.get_float()
		if sv >= 13:
			var world_id: String = file.get_line()
			var world = registry_world.get_item(RETIRED_WORLDS.get(world_id, world_id))
			if world:
				select_world(world)

		if sv >= 17:
			if file.get_8() != 89:
				print("integ 5"); return 7

		if sv >= 14:
			enable_border = bool(file.get_8())
		if sv >= 15:
			var mesh = registry_mesh.get_item(file.get_line())
			if mesh:
				select_mesh(mesh)
		if sv >= 16:
			play_menu_music = bool(file.get_8())

		if sv >= 17:
			if file.get_8() != 12:
				print("integ 6"); return 8

		if sv >= 18:
			disable_pausing = bool(file.get_8())
			note_hitbox_size = float(str(file.get_float()))
		if sv >= 19:
			spawn_distance = file.get_float()
		if sv >= 20:
			set("custom_speed", file.get_float())
			note_spawn_effect = bool(file.get_8())
		if sv >= 21:
			display_true_combo = bool(file.get_8())
		if sv >= 22:

			file.get_8()
		if sv >= 23:
			if file.get_8() != 147:
				print("integ 7"); return 9

			ui_parallax = file.get_float()

		if sv >= 24:
			grid_parallax = file.get_float()
		else:

			grid_parallax = 0
			ui_parallax = 0

		if sv >= 25:
			fade_length = file.get_float()

		if sv < 26 and String(note_hitbox_size) == "1.27":

			print("0.13 :laugh:")
			note_hitbox_size = 1.14

		if sv >= 27:
			show_hit_effect = false
		if sv >= 28:
			if file.get_8() != 6:
				print("integ 8"); return 10

			lock_mouse = bool(file.get_8())
			if bool(file.get_8()):
				cursor_color_type = Globals.CURSOR_RAINBOW
			cursor_trail = bool(file.get_8())
		if sv >= 29:
			trail_detail = file.get_32()
			trail_time = file.get_real()
		if sv >= 30:
			friend_position = file.get_8()
			show_hp_bar = bool(file.get_8())
			show_timer = bool(file.get_8())
			show_left_panel = bool(file.get_8())
			show_right_panel = bool(file.get_8())
			attach_hp_to_grid = bool(file.get_8())
			attach_timer_to_grid = bool(file.get_8())
			rainbow_grid = bool(file.get_8())
			rainbow_hud = bool(file.get_8())
			var had_smart_trail = bool(file.get_8())
			if sv >= 32:
				smart_trail = had_smart_trail
			else:

				alert = "The behavior of the Smart Trail setting has been significantly changed, so it has been turned off. See its description in Settings for the new behavior."
		if sv >= 31:
			var eff = false
			if eff:
				pass

			if file.get_8() != 192:
				print("integ 9"); return 11

			hit_effect_at_cursor = false
		if sv >= 33:
			show_warnings = bool(file.get_8())
		if sv >= 34:
			should_ask_about_replays = false
			record_replays = bool(file.get_8())
		if sv >= 35:
			alt_cam = bool(file.get_8())
		if sv >= 36:
			show_accuracy_bar = bool(file.get_8())
			show_letter_grade = bool(file.get_8())
			simple_hud = bool(file.get_8())
		if sv >= 37:
			faraway_hud = bool(file.get_8())
		if sv >= 38:
			if sv >= 41:
				music_offset = float(file.get_float())
			else:
				music_offset = float(file.get_32())
		if sv >= 39:
			var eff = registry_effect.get_item(file.get_line())
			if false:
				pass
			show_miss_effect = false
		if sv >= 40:
			auto_maximize = bool(file.get_8())
		if sv >= 42:
			note_visual_approach = bool(file.get_8())
		if sv >= 43:
			score_popup = bool(file.get_8())
			billboard_score = bool(file.get_8())
			if (OS.has_feature("Android")): mirror_buttons = bool(file.get_8())
		if sv >= 44:
			fov = float(file.get_32())
			hit_fov = bool(file.get_8())
			hit_fov_additive = bool(file.get_8())
			hit_fov_amplifier = float(file.get_32())
			hit_fov_decay = float(file.get_32())
		if sv >= 45:
			hit_fov_exponential = bool(file.get_8())
		if sv >= 46:
			ensure_hitsync = bool(file.get_8())
		if sv >= 47:
			trail_mode_scale = bool(file.get_8())
			trail_mode_opacity = bool(file.get_8())
		if sv >= 48:
			ignore_controller_detection = bool(file.get_8())
		if sv >= 49:
			expand_hud_onhr = bool(file.get_8())
		if sv >= 50:
			last_search_incl_online = bool(file.get_8())
		file.close()
		save_settings(Globals.p("user://settings.json"), true) # (the old format read in full: written in the new one)
	return 0

func ser_float(n: float):
	if is_nan(n):
		return "nan"
	elif is_inf(n):
		return "+inf" if sign(n) > 0 else "-inf"
	else:
		return n

func dser_float(s):
	if typeof(s) == TYPE_STRING:
		if "inf" in s:
			return INF * (1 if s[0] == "+" else -1)
		else:
			return NAN
	else:
		return s

# The profile picked in Settings > Select Profile. It is the source of truth:
# the game starts with it and every settings save is written back into it.
# Stored in its own file (just the profile's file name) because several
# parts of the game rewrite settings.cfg and could drop it.
const ACTIVE_PROFILE_FILE = "user://active_profile.txt"
const PROFILES_DIR = "user://profiles"

func get_active_profile_path() -> String:
	var name := ""
	var f := File.new()
	if f.open(Globals.p(ACTIVE_PROFILE_FILE), File.READ) == OK:
		name = f.get_as_text().strip_edges()
		f.close()
	else:
		# Older versions kept the full path in settings.cfg.
		var config = ConfigFile.new()
		if config.load("user://settings.cfg") == OK:
			name = String(config.get_value("profile", "active_profile_path", "")).replace("\\", "/").get_file()
	if name == "":
		return ""
	var path: String = Globals.p(PROFILES_DIR).plus_file(name)
	# (a profile whose file went missing while a save was swapping it in is
	# still the active one: load_saved_settings puts the copy beside it back)
	if not f.file_exists(path) and not f.file_exists(path + ".tmp") and not f.file_exists(path + ".bak"):
		return ""
	return path

func set_active_profile_path(path: String):
	var f := File.new()
	if f.open(Globals.p(ACTIVE_PROFILE_FILE), File.WRITE) == OK:
		f.store_string(path.replace("\\", "/").get_file())
		f.close()

# The settings file to read when the game starts.
func get_startup_settings_path() -> String:
	var active := get_active_profile_path()
	return active if active != "" else Globals.p("user://settings.json")

# The update channel belongs to this device, not to a settings profile: kept
# in user://update_channel.json too (Online.gd reads it before anything loads).
func save_update_channel():
	var d := {"update_channel": update_channel, "tester_channel": tester_channel, "tried_test_builds": tried_test_builds or update_channel == "test"}
	var st: int = load("res://scripts/Online.gd").site_tester()
	if st != -1:
		d["tester"] = st == 1 # (the website says: Online.is_tester)
	var text := JSON.print(d)
	# (only when it changed: saving the settings mustn't make it the newest copy
	# over a channel picked in the other folder's game)
	var f := File.new()
	var cur: String = load("res://scripts/Online.gd").shared_read_path("update_channel.json")
	if cur != "" and f.open(cur, File.READ) == OK:
		var same: bool = f.get_as_text() == text
		f.close()
		if same:
			return
	load("res://scripts/Online.gd").shared_write("update_channel.json", text)

func _load_update_channel():
	var f := File.new()
	var path: String = load("res://scripts/Online.gd").shared_read_path("update_channel.json")
	if path == "" or f.open(path, File.READ) != OK:
		return
	var parsed := JSON.parse(f.get_as_text())
	f.close()
	if parsed.error != OK or typeof(parsed.result) != TYPE_DICTIONARY:
		return
	var d: Dictionary = parsed.result
	if d.get("update_channel") is String and (d.update_channel == "stable" or d.update_channel == "test"):
		update_channel = d.update_channel
	if d.get("tester_channel") is String and (d.tester_channel == "stable" or d.tester_channel == "test"):
		tester_channel = d.tester_channel
	if bool(d.get("tried_test_builds", false)):
		tried_test_builds = true

# When load_saved_settings stops part-way (an error on one setting), every
# setting after that one is still at its default, and the next save wrote
# those defaults into your file: most settings reset at that start. The plain
# ones (on/off, numbers, texts) the loader never got to are taken from the
# file as they are.
# _settings_snapshot: the file's plain settings with the game's value for each
# before loading. _settings_rescue: the ones still at that value afterwards
# although the file says otherwise.
const _RESCUE_SKIP := ["update_channel", "tester_channel", "tried_test_builds"] # (this device's own choice)
func _settings_snapshot(saveFile: String) -> Dictionary:
	var out := {}
	var f := File.new()
	if not f.file_exists(saveFile) or f.open(saveFile, File.READ) != OK:
		return out
	var parsed := JSON.parse(f.get_as_text())
	f.close()
	if parsed.error != OK or typeof(parsed.result) != TYPE_DICTIONARY:
		return out
	for k in parsed.result.keys():
		if k in _RESCUE_SKIP:
			continue
		var v = parsed.result[k]
		var cur = get(k)
		var ct := typeof(cur)
		var vt := typeof(v)
		var num := vt == TYPE_BOOL or vt == TYPE_INT or vt == TYPE_REAL
		if ct == TYPE_BOOL and num:
			out[k] = [cur, bool(v)]
		elif ct == TYPE_INT and num:
			out[k] = [cur, int(v)]
		elif ct == TYPE_REAL and num:
			out[k] = [cur, float(v)]
		elif ct == TYPE_STRING and vt == TYPE_STRING:
			out[k] = [cur, v]
	return out

func _settings_rescue(before: Dictionary):
	var taken := []
	for k in before.keys():
		var was = before[k][0]
		var wanted = before[k][1]
		var cur = get(k)
		if typeof(cur) == typeof(was) and cur == was and cur != wanted:
			set(k, wanted)
			taken.append(k)
	trail("settings: the loading stopped part-way; %d settings taken straight from the file%s" % [taken.size(), (" (" + PoolStringArray(taken.slice(0, 5)).join(", ") + ")") if not taken.empty() else ""])

# Until the settings have been read at the start, the game holds only its
# defaults: a save then would write those over your file (and over the active
# profile). It happened when something saved early, e.g. the server's answer
# at sign-in (staff or not, _set_is_staff) arriving before the "Read user
# settings" step, which takes longer after a channel switch or an update:
# everything was back to default at that start. Such a save is left out now.
var _settings_read: bool = false
var _staff_early = null # (what the server said before the settings were read)

func save_settings(saveFile: String = Globals.p("user://settings.json"), even_early: bool = false):
	if not _settings_read and not even_early:
		trail("settings not saved: they haven't been read yet")
		return "OK"
	save_update_channel()
	# spectating with someone else's settings: yours are what gets written
	var spec = load("res://scripts/SpectateSettings.gd")
	var theirs = spec.swap_out()
	var result = _write_settings_file(saveFile)
	if result is String and saveFile == Globals.p("user://settings.json"):
		var active := get_active_profile_path()
		if active != "" and active != saveFile:
			_write_settings_file(active)
		if settings_backup and not settings_backup_profile_only:
			_settings_backup_soon()
	spec.swap_in(theirs)
	return result

# A copy of the settings for the backups folder (SettingsBackup.gd), a moment
# after they were saved: dragging a slider saves many times in a row, and one
# copy of where it ended is what's wanted. Nothing is copied when the file is
# the same as the newest copy.
var _backup_timer: Timer = null
func _settings_backup_soon():
	if _quitting:
		return
	if _backup_timer == null:
		_backup_timer = Timer.new()
		_backup_timer.one_shot = true
		_backup_timer.wait_time = 6.0
		_backup_timer.pause_mode = PAUSE_MODE_PROCESS
		_backup_timer.connect("timeout", self, "settings_backup_now")
		add_child(_backup_timer)
	_backup_timer.start()

func settings_backup_now(label: String = "settings", source: String = "") -> String:
	if _backup_timer != null:
		_backup_timer.stop()
	# (never while playing with someone else's settings or Sound Space Mode's)
	if has_meta("spec_backup") or (in_map and bool(get("sound_space_mode"))):
		return ""
	return load("res://scripts/SettingsBackup.gd").make(source if source != "" else Globals.p("user://settings.json"), label)

# A copy of every setting this version saved, next to the settings file.
# An older version (a phone going back to its installed app, a switch to the
# other update channel) only saves the settings it knows, so the newer ones
# were reset; loading takes the ones missing from the file from this copy.
func _kept_settings_path(saveFile: String) -> String:
	return Globals.p("user://chromia/settings_keep").plus_file(Globals.p(saveFile).md5_text() + ".json")

func _keep_settings(saveFile: String, data: Dictionary):
	var path := _kept_settings_path(saveFile)
	Directory.new().make_dir_recursive(path.get_base_dir())
	var f := File.new()
	if f.open(path, File.WRITE) == OK:
		f.store_string(JSON.print(data))
		f.close()

func _kept_settings(saveFile: String) -> Dictionary:
	var f := File.new()
	var path := _kept_settings_path(saveFile)
	if not f.file_exists(path) or f.open(path, File.READ) != OK:
		return {}
	var parsed := JSON.parse(f.get_as_text())
	f.close()
	return parsed.result if parsed.error == OK and typeof(parsed.result) == TYPE_DICTIONARY else {}

# The settings as they were when this run of the game first saved over them
# (<file>.bak): what load_saved_settings falls back on when the file itself
# is empty or damaged, and something to go back to by hand.
var _settings_backed_up := {}
func _settings_backup(final_path: String):
	if _settings_backed_up.has(final_path):
		return
	_settings_backed_up[final_path] = true
	var f := File.new()
	if not f.file_exists(final_path) or f.open(final_path, File.READ) != OK:
		return
	var text := f.get_as_text()
	f.close()
	var parsed := JSON.parse(text)
	if parsed.error != OK or typeof(parsed.result) != TYPE_DICTIONARY or parsed.result.empty():
		return # (not a good copy: the backup there is keeps the last one that was)
	if f.open(final_path + ".bak", File.WRITE) == OK:
		f.store_string(text)
		f.close()

func _write_settings_file(saveFile: String):
	var dir = Directory.new()
	var folder_path = "user://"
	if not dir.dir_exists(folder_path):
		dir.make_dir_recursive(folder_path)
		print("Created profiles directory")

	# Written next to the file and put in its place when it's complete: opening
	# the file itself empties it first, and a game closed or killed at that
	# moment (a restart for an update does both at once: the new copy starts
	# while the old one is still saving) left an empty settings file.
	var final_path: String = Globals.p(saveFile)
	var tmp_path: String = final_path + ".tmp"
	var file: File = File.new()
	var err: int = file.open(tmp_path, File.WRITE)
	if err != OK:
		tmp_path = final_path # (can't write beside it: as before)
		err = file.open(final_path, File.WRITE)
	if err == OK:
		var data = {
			hlm_converted = hlm_converted,
			disable_pausing = disable_pausing,
			approach_rate = approach_rate,
			sensitivity = sensitivity,
			play_hit_snd = play_hit_snd,
			play_miss_snd = play_miss_snd,
			auto_preview_song = auto_preview_song,
			disable_bg_effects = disable_bg_effects,
			rbx_hit_react = rbx_hit_react,
			update_channel = update_channel,
			tried_test_builds = tried_test_builds or update_channel == "test",
			tester_channel = tester_channel,
			vsync_enabled = _desk_vsync if vr else (bool(get_meta("no_delay_saved")[0]) if has_meta("no_delay_saved") else OS.vsync_enabled), # (in VR the headset paces frames: your desktop choice is kept)

			window_fullscreen = OS.window_fullscreen,
			window_borderless = OS.window_borderless,
			selected_colorset = (_colorset_before_random.id if _colorset_before_random != null else selected_colorset.id),
			selected_hit_sound_id = (selected_hit_sound.id if selected_hit_sound else "default"),
			selected_miss_sound_id = (selected_miss_sound.id if selected_miss_sound else "default"),
			selected_border_id = (selected_border.id if selected_border else "default"),
			selected_space = selected_space.id,
			selected_mesh = selected_mesh.id,
			parallax = parallax,
			fov = fov,
			hit_fov = hit_fov,
			hit_fov_additive = hit_fov_additive,
			hit_fov_instant = hit_fov_instant,
			hit_fov_amplifier = hit_fov_amplifier,
			hit_fov_exponential = hit_fov_exponential,
			hit_fov_decay = hit_fov_decay,
			trail_mode_scale = trail_mode_scale,
			trail_mode_opacity = trail_mode_opacity,
			cam_unlock = cam_unlock,
			show_config = show_config,
			enable_grid = false,
			cursor_scale = cursor_scale,
			partner_cursor_opacity = partner_cursor_opacity,
			enable_drift_cursor = enable_drift_cursor,
			follow_drift_cursor = follow_drift_cursor,
			hitwindow_ms = float(get_meta("mp_hitwindow_own")) if has_meta("mp_hitwindow_own") else hitwindow_ms, # (multiplayer's 55 ms isn't saved over yours)
			speed_hitwindow = speed_hitwindow,
			restart_on_death = restart_on_death,
			auto_skip = auto_skip,
			death_slowdown_enabled = death_slowdown_enabled,
			cursor_spin = cursor_spin,
			note_size = note_size,
			note_opacity = note_opacity,
			note_brightness = note_brightness,
			note_spin_x = note_spin_x,
			note_spin_y = note_spin_y,
			note_spin_z = note_spin_z,
			enable_border = enable_border,
			play_menu_music = play_menu_music,
			note_hitbox_size = note_hitbox_size,
			lead_in_ms = lead_in_ms,
			mute_global_chat = mute_global_chat,
			allow_spectators = allow_spectators,
			share_maps_with_spectators = share_maps_with_spectators,
			spectate_favorites = spectate_favorites,
			spectate_chat_notify = spectate_chat_notify,
			translate_chat = translate_chat,
			mute_lobby_chat = mute_lobby_chat,
			spawn_distance = spawn_distance,
			custom_speed = custom_speed,
			display_true_combo = display_true_combo,
			cursor_face_velocity = cursor_face_velocity,
			cursor_glow = cursor_glow,
			seasonal_themes = seasonal_themes,
			seasonal_themes_vr = seasonal_themes_vr,
			seasonal_dec26 = true,
			cursor_glow_size = cursor_glow_size,
			cursor_glow_strength = cursor_glow_strength,
			cursor_glow_pulse = cursor_glow_pulse,
			cursor_glow_trail = cursor_glow_trail,
			cursor_glow_custom_color = cursor_glow_custom_color,
			ui_parallax = ui_parallax,
			grid_parallax = grid_parallax,
			fade_length = fade_length,
			show_hit_effect = show_hit_effect,
			show_miss_effect = show_miss_effect,
			hit_effects_v2 = true,
			selected_hit_effect = (selected_hit_effect.id if selected_hit_effect else "ssp_ripple"),
			selected_miss_effect = (selected_miss_effect.id if selected_miss_effect else "ssp_miss"),
			lock_mouse = lock_mouse,
			absolute_mode = absolute_mode,
			new_absolute_mode = new_absolute_mode,
			raw_mouse = raw_mouse,
			absolute_scale = absolute_scale,
			cursor_trail = cursor_trail,
			trail_detail = trail_detail,
			trail_time = trail_time,
			trail_opacity = trail_opacity,
			trail_gradient_enabled = trail_gradient_enabled,
			trail_gradient = trail_gradient,
			favorite_colorsets = favorite_colorsets,
			favorite_meshes = favorite_meshes,
			custombg_color = custombg_color.to_html(false),
			max_fps_mode = max_fps_mode,
			pc_no_delay = pc_no_delay,
			perf_logger = perf_logger,
			render_res = render_res,
			legacy_mouse = legacy_mouse,
			show_map_rp = show_map_rp,
			new_settings_ui = new_settings_ui,
			settings_side_tabs = settings_side_tabs,
			settings_hidden_tabs = settings_hidden_tabs,
			settings_collapsible = settings_collapsible,
			settings_collapsed = settings_collapsed,
			frame_smoothing = frame_smoothing,
			fs_cap_hz = fs_cap_hz,
			fs_auto_rate = fs_auto_rate,
			stream_mode = stream_mode,
			menu_fps_limit = menu_fps_limit,
			settings_backup = settings_backup,
			settings_backup_profile_only = settings_backup_profile_only,
			map_grid = map_grid,
			is_staff = is_staff,
			lb_device = lb_device,
			allow_lobby_invites = allow_lobby_invites,
			offline_mode = offline_mode,
			passes_to_main = passes_to_main,
			realistic_autoplay = realistic_autoplay,
			friend_position = friend_position,
			show_hp_bar = show_hp_bar,
			show_timer = show_timer,
			show_left_panel = show_left_panel,
			show_right_panel = show_right_panel,
			attach_hp_to_grid = attach_hp_to_grid,
			attach_timer_to_grid = attach_timer_to_grid,
			rainbow_grid = rainbow_grid,
			rainbow_hud = rainbow_hud,
			colorset_hud = colorset_hud,
			smart_trail = smart_trail,
			hit_effect_at_cursor = hit_effect_at_cursor,
			show_warnings = show_warnings,
			record_replays = record_replays and not _forced_replay,
			alt_cam = alt_cam,
			hide_replay_ui = hide_replay_ui,
			replay_cursor_path = replay_cursor_path,
			replay_cursor_path_ms = replay_cursor_path_ms,
			replay_note_hitbox = replay_note_hitbox,
			replay_frame_marker = replay_frame_marker,
			sort_by_stars = sort_by_stars,
			sort_by_plays = sort_by_plays,
			map_sort = map_sort,
			random_colorset = random_colorset,
			show_xp_notifications = show_xp_notifications,
			half_ghost_strength = half_ghost_strength,
			half_ghost_ms = half_ghost_ms,
			record_mode = record_mode,
			resolution = resolution,
			record_limit = record_limit,
			show_accuracy_bar = show_accuracy_bar,
			show_letter_grade = show_letter_grade,
			show_fc_grade = show_fc_grade,
			simple_hud = simple_hud,
			hide_spectators_list = hide_spectators_list,
			settings_preview = settings_preview,
			settings_preview_rect = settings_preview_rect,
			show_sp_hud = show_sp_hud,
			show_lb_rank = show_lb_rank,
			faraway_hud = faraway_hud,
			music_offset = music_offset,
			auto_maximize = auto_maximize,
			note_visual_approach = note_visual_approach,
			visual_approach_follow = visual_approach_follow,
			score_popup = score_popup,
			billboard_score = billboard_score,
			mirror_buttons = mirror_buttons,
			sfx_2d = sfx_2d,
			cursor_color_type = cursor_color_type,
			half_ghost = half_ghost,
			note_spawn_effect = note_spawn_effect,
			target_fps = _desk_fps if vr else (stream_user_fps if stream_user_fps >= 0 else (int(get_meta("no_delay_saved")[1]) if has_meta("no_delay_saved") else Engine.target_fps)),
			disable_intro = disable_intro,
			wave_menu = wave_menu,
			wave_menu_colorset = wave_menu_colorset,
			xp_boost = xp_boost,
			wave_menu_default_v1 = true, # (the Wave Menu default was applied: your choice from now on)
			wave_menu_default_v2 = true,
			ignore_controller_detection = ignore_controller_detection,
			controller_detect_v2 = true,
			expand_hud_onhr = expand_hud_onhr,
			last_search_incl_online = last_search_incl_online,
			menu_lyric_volume = menu_lyric_volume,
			show_touch_indicator = show_touch_indicator,
			sound_space_mode = sound_space_mode,
			ss_gameplay_only = ss_gameplay_only,
			always_show_crash_log = always_show_crash_log,
			send_crash_logs = send_crash_logs,
			track_plays = track_plays,
			ss_score_popups = ss_score_popups,
			ss_hud = ss_hud,
			hud_font = hud_font,
			hud_font_size = hud_font_size,
			hud_panel_style = hud_panel_style,
			hud_panel_size = hud_panel_size,
			hud_brightness = hud_brightness,
			hud_panel_x = hud_panel_x,
			hud_panel_y = hud_panel_y,
			hud_bars_y = hud_bars_y,
			avatar = avatar,
			bg_brightness = bg_brightness,
			ss_health_y = ss_health_y,
			ss_health_w = ss_health_w,
			ss_progress_y = ss_progress_y,
			ss_progress_w = ss_progress_w,
			mobile_no_delay = mobile_no_delay,
			mobile_high_hz = mobile_high_hz,
			mobile_force_120 = mobile_force_120,
			mobile_tuned_v2 = mobile_tuned_v2,
			mobile_tuned_v3 = mobile_tuned_v3,
			mobile_tuned_v4 = mobile_tuned_v4,
			mobile_old_cursor = mobile_old_cursor,
			mobile_predict_ms = mobile_predict_ms,
			touch_style = touch_style,
			vr_grip_rot = [vr_grip_rot.x, vr_grip_rot.y, vr_grip_rot.z],
			vr_grip_pos = [vr_grip_pos.x, vr_grip_pos.y, vr_grip_pos.z],
			vr_hand_rot = [vr_hand_rot.x, vr_hand_rot.y, vr_hand_rot.z],
			vr_menu_size = vr_menu_size,
			vr_menu_distance = vr_menu_distance,
			vr_menu_curve = vr_menu_curve,
			vr_menu_ui = vr_menu_ui,
			vr_grid_distance = vr_grid_distance,
			vr_grid_size = vr_grid_size,
			vr_sensitivity = vr_sensitivity,
			vr_height = vr_height,
			vr_haptics = vr_haptics,
			vr_haptic_miss = vr_haptic_miss,
			vr_hand = vr_hand,
			vr_hand_design = vr_hand_design,
			vr_menu_env = vr_menu_env,
			vr_play_lock = vr_play_lock,
			vr_play_lock_frame = vr_play_lock_frame,
			vr_play_lock_pitch = vr_play_lock_pitch,
			vr_foveation = vr_foveation,
			vr_foveation_v2 = true,
			vr_foveation_auto = true,
			vr_msaa = vr_msaa,
			vr_refresh = vr_refresh,
			vr_refresh_unlock = vr_refresh_unlock,
			vr_render_scale = vr_render_scale,
			vr_glow = vr_glow,
			vr_simple_bg = vr_simple_bg,
			vr_passthrough = vr_passthrough,
			vr_beam_width = vr_beam_width,
			vr_beam_color = vr_beam_color.to_html(true),
			vr_beam_rainbow = vr_beam_rainbow,
			vr_hide_beam = vr_hide_beam,
			vr_lock_beam = vr_lock_beam,
			vr_aim_from_eyes = vr_aim_from_eyes,
			vr_binds = vr_binds,
			last_search_incl_broken = last_search_incl_broken,
			last_search_xp_only = last_search_xp_only,
			last_search_unranked_only = last_search_unranked_only,
			last_search_embossed_only = last_search_embossed_only,
			last_difficulty_filter = last_difficulty_filter,
			last_search_completed = last_search_completed,

			master_volume = ser_float(clamp(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master")), -80, 1000000)),
			music_volume = ser_float(clamp(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music")), -80, 1000000)),
			hit_volume = ser_float(clamp(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("HitSound")), -80, 1000000)),
			miss_volume = ser_float(clamp(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("MissSound")), -80, 1000000)),
			fail_volume = ser_float(clamp(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("FailSound")), -80, 1000000)),
			pb_volume = ser_float(clamp(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("PBSound")), -80, 1000000)),

			cursor_color = scol(cursor_color),
			cursor_glow_color = scol(cursor_glow_color),
			border_color = scol(border_color),
			panel_bg = scol(panel_bg),
			panel_text = scol(panel_text),
			unpause_fill_color = scol(unpause_fill_color),
			unpause_empty_color = scol(unpause_empty_color),
			how_to_quit = scol(how_to_quit),
			combo_fill_color = scol(combo_fill_color),
			combo_empty_color = scol(combo_empty_color),
			acc_fill_color = scol(acc_fill_color),
			acc_empty_color = scol(acc_empty_color),
			energy_fill_color = scol(energy_fill_color),
			energy_empty_color = scol(energy_empty_color),
			giveup_text = scol(giveup_text),
			giveup_fill_color = scol(giveup_fill_color),
			giveup_fill_color_end_skip = scol(giveup_fill_color_end_skip),
			timer_text = scol(timer_text),
			timer_text_done = scol(timer_text_done),
			timer_text_canskip = scol(timer_text_canskip),
			timer_fg = scol(timer_fg),
			timer_bg = scol(timer_bg),
			timer_fg_done = scol(timer_fg_done),
			timer_bg_done = scol(timer_bg_done),
			timer_fg_canskip = scol(timer_fg_canskip),
			timer_bg_canskip = scol(timer_bg_canskip),
			miss_flash_color = scol(miss_flash_color),
			pause_used_color = scol(pause_used_color),
			miss_text_color = scol(miss_text_color),
			pause_text_color = scol(pause_text_color),
			score_text_color = scol(score_text_color),
			pause_ui_opacity = pause_ui_opacity,
			grade_ss_saturation = grade_ss_saturation,
			grade_ss_value = grade_ss_value,
			grade_ss_shine = grade_ss_shine,
			grade_s_color = scol(grade_s_color),
			grade_s_shine = grade_s_shine,
			grade_a_color = scol(grade_a_color),
			grade_b_color = scol(grade_b_color),
			grade_c_color = scol(grade_c_color),
			grade_d_color = scol(grade_d_color),
			grade_f_color = scol(grade_f_color),

			edge_drift = ser_float(edge_drift),
			ensure_hitsync = ensure_hitsync,
			retain_song_pitch = retain_song_pitch,
			do_note_pushback = do_note_pushback,
			show_stats = show_stats,
			hit_pitch = hit_pitch,
			hit_pitch_min = hit_pitch_min,
			hit_pitch_max = hit_pitch_max,
			language = language,
			glow = glow,
			bloom = bloom,
			vhs_shader = vhs_shader,
		}

		file.store_string(JSON.print(data, "\t"))

		file.close()
		if tmp_path != final_path:
			_settings_backup(final_path)
			if dir.rename(tmp_path, final_path) != OK:
				# (couldn't be swapped in: written straight into it)
				dir.remove(tmp_path)
				if file.open(final_path, File.WRITE) == OK:
					file.store_string(JSON.print(data, "\t"))
					file.close()
		_keep_settings(saveFile, data)
		return "OK"
	else:
		print("error code %s" % err)
		return err


func register_colorsets():
	registry_colorset.add_item(ColorSet.new(
	[
		Color("#e95f5f"), Color("#ffb2b2"), Color("#e88d5f"), Color("#ffcdb2"), Color("#e8ba5f"), Color("#ffe8b2"),
		Color("#e8e85f"), Color("#faffb2"), Color("#bae85f"), Color("#dfffb2"), Color("#8de85f"), Color("#c4ffb2"),
		Color("#5fe85f"), Color("#b2ffbb"), Color("#5fe88d"), Color("#b2ffd6"), Color("#5fe8ba"), Color("#b2fff1"),
		Color("#5fe8e8"), Color("#b2f1ff"), Color("#5fbae8"), Color("#b2d6ff"), Color("#5f8de8"), Color("#b2bbff"),
		Color("#5f5fe8"), Color("#c4b2ff"), Color("#8d5fe8"), Color("#dfb2ff"), Color("#ba5fe8"), Color("#fab2ff"),
		Color("#e85fe8"), Color("#ffb2e8"), Color("#e85fa4"), Color("#ffb2cd"), Color("#e85f8d"), Color("#ffb2b2")
	],
		"ssp_rainbowfreeze2", "rainbow freeze 2", "tony bologna"
	))
	registry_colorset.add_item(ColorSet.new(
		[Color("#00ffed"), Color("#ff8ff9")],
		"ssp_cottoncandy", "Cotton Candy", ""
	))
	registry_colorset.add_item(ColorSet.new(
		[Color("#ffb3e1"), Color("#ffffff")],
		"ssp_brecken", "Brecken's Choice", "BrRecken"
	))
	registry_colorset.add_item(ColorSet.new(
		[Color("#ffcc4d"), Color("#ff7892"), Color("#e5dd80")],
		"ssp_veggiestraws", "Veggie Straws", "Chedski"
	))
	registry_colorset.add_item(ColorSet.new(
		[Color("#fc94f2"), Color("#96fc94")],
		"ssp_everybodyvotes", "Everybody Votes Channel", "Chedski"
	))
	registry_colorset.add_item(ColorSet.new(
		[Color("#fc4441"), Color("#4151fc")],
		"ssp_redblue", "Red & Blue", "Chedski"
	))
	registry_colorset.add_item(ColorSet.new(
		[Color("#5BCEFA"), Color("#F5A9B8"), Color("#FFFFFF")],
		"ssp_pastel", "Pastel", "Chedski"
	))
	registry_colorset.add_item(ColorSet.new(
		[
			Color("#e95f5f"), Color("#e88d5f"), Color("#e8ba5f"), Color("#e8e85f"),
			Color("#bae85f"), Color("#8de85f"), Color("#5fe85f"), Color("#5fe88d"),
			Color("#5fe8ba"), Color("#5fe8e8"), Color("#5fbae8"), Color("#5f8de8"),
			Color("#5f5fe8"), Color("#8d5fe8"), Color("#ba5fe8"), Color("#e85fe8"),
			Color("#e85fa4"), Color("#e85f8d"),
		],
		"ssp_hue", "Hue Wheel", "Chedski"
	))
	registry_colorset.add_item(ColorSet.new(
		[
			Color("#e95f5f"), Color("#e8765f"), Color("#e88d5f"), Color("#e8a45f"),
			Color("#e8ba5f"), Color("#e8d15f"), Color("#e8e85f"), Color("#d1e85f"),
			Color("#bae85f"), Color("#a4e85f"), Color("#8de85f"), Color("#76e85f"),
			Color("#5fe85f"), Color("#5fe876"), Color("#5fe88d"), Color("#5fe8a4"),
			Color("#5fe8ba"), Color("#5fe8d1"), Color("#5fe8e8"), Color("#5fd1e8"),
			Color("#5fbae8"), Color("#5fa4e8"), Color("#5f8de8"), Color("#5f76e8"),
			Color("#5f5fe8"), Color("#765fe8"), Color("#8d5fe8"), Color("#a45fe8"),
			Color("#ba5fe8"), Color("#d15fe8"), Color("#e85fe8"), Color("#e85fd1"),
			Color("#e85fa4"), Color("#e85f8d"), Color("#e85f8d"), Color("#e85f76"),
		],
		"ssp_hue_ultra", "Hue Wheel Ultra", "Chedski"
	))
	registry_colorset.add_item(ColorSet.new(
		[Color("#ffffff")],
		"ssp_soul", "SOUL", "Chedski"
	))
	registry_colorset.add_item(ColorSet.new(
		[Color("#9a5ef9")],
		"ssp_purple", "purple!!!", "Chedski"
	))
	registry_colorset.add_item(ColorSet.new(
		[Color("#000000"), Color("#381e42")],
		"ssp_vortex", "Vortex", "pyrule"
	))
	registry_colorset.add_item(ColorSet.new(
		[Color("#008cff"), Color("#ed3434"), Color("#10bd0d"), Color("#ffb300")],
		"ssp_wii", "Wii Players", "balt"
	))
	registry_colorset.add_item(ColorSet.new(
		[
			Color("#d6fffa"), Color("#d1fffd"), Color("#ccf5ff"), Color("#bde9ff"),
			Color("#b4defd"), Color("#b8d8fe"), Color("#c3d1fe"),
		],
		"ssp_seaside", "Seaside", ""
	))

func register_worlds():

	registry_world.add_item(BackgroundWorld.new(
		"ssp_space_tunnel", "Neon Corners",
		"res://assets/worlds/neon_tunnel/space_tunnel.tscn", "Chedski",
		"res://assets/worlds/neon_tunnel/space_tunnel.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"ssp_void", "VOID",
		"res://assets/worlds/void/void.tscn", "Chedski",
		"res://assets/worlds/void/void.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"ssp_rainbow_road", "Rainbow Road",
		"res://assets/worlds/space/rainbow_road.tscn", "Chedski",
		"res://assets/worlds/space/rainbow_road.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"ssp_classic", "Beyond",
		"res://assets/worlds/classic/classic.tscn", "Chedski",
		"res://assets/worlds/classic/classic.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"ssp_reality_dismissed", "Reality Dismissed",
		"res://assets/worlds/reality_dismissed/reality_dismissed.tscn", "pyrule",
		"res://assets/worlds/reality_dismissed/reality_dismissed.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"ssp_reality_dismissed_dark", "Reality Dismissed (Dark)",
		"res://assets/worlds/reality_dismissed/reality_dismissed_dark.tscn", "pyrule",
		"res://assets/worlds/reality_dismissed/reality_dismissed_dark.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"ssp_vaporwave", "v a p o r w a v e",
		"res://assets/worlds/vaporwave/vaporwave.tscn", "balt",
		"res://assets/worlds/vaporwave/vaporwave.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"ssp_grid", "The Grid",
		"res://assets/worlds/soundspace/tunnel.tscn", "hi", # the Sound Space room (same as Sound Space Mode)
		"res://assets/worlds/soundspace/tunnel.png"
	))
	# Chromia's own (assets/worlds/chromia: script-built, light enough for headsets)
	for w in [["chromia_deep_sea", "Deep Sea", "deep_sea"], ["chromia_molten_core", "Molten Core", "molten_core"],
			["chromia_nebula", "Nebula", "nebula"], ["chromia_crystal_cave", "Crystal Cave", "crystal_cave"],
			["chromia_prism_rain", "Prism Rain", "prism_rain"]]:
		registry_world.add_item(BackgroundWorld.new(
			w[0], w[1],
			"res://assets/worlds/chromia/%s/%s.tscn" % [w[2], w[2]], "Chromia",
			"res://assets/worlds/chromia/%s/cover.png" % w[2]
		))
	# Backgrounds recreated from Rhythia's (Godot 4 C#) spaces
	registry_world.add_item(BackgroundWorld.new(
		"furria_space_void", "Void (Rhythia)",
		"res://assets/worlds/rhythia_spaces/void.tscn", "Rhythia",
		"res://assets/worlds/rhythia_spaces/void.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"furria_space_solid", "Solid (Rhythia)",
		"res://assets/worlds/rhythia_spaces/solid.tscn", "Rhythia",
		"res://assets/worlds/rhythia_spaces/solid.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"furria_space_grid", "Grid (Rhythia)",
		"res://assets/worlds/rhythia_spaces/grid.tscn", "Rhythia",
		"res://assets/worlds/rhythia_spaces/grid.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"furria_space_tunnel", "Tunnel (Rhythia)",
		"res://assets/worlds/rhythia_spaces/tunnel.tscn", "Rhythia",
		"res://assets/worlds/rhythia_spaces/tunnel.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"furria_space_circular_tunnel", "Circular Tunnel (Rhythia)",
		"res://assets/worlds/rhythia_spaces/circular_tunnel.tscn", "Rhythia",
		"res://assets/worlds/rhythia_spaces/circular_tunnel.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"furria_space_tri_tunnel", "Tri Tunnel (Rhythia)",
		"res://assets/worlds/rhythia_spaces/tri_tunnel.tscn", "Rhythia",
		"res://assets/worlds/rhythia_spaces/tri_tunnel.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"furria_space_galaxy", "Galaxy (Rhythia)",
		"res://assets/worlds/rhythia_spaces/galaxy.tscn", "Rhythia",
		"res://assets/worlds/rhythia_spaces/galaxy.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"furria_space_squircles", "Squircles (Rhythia)",
		"res://assets/worlds/rhythia_spaces/squircles.tscn", "Rhythia",
		"res://assets/worlds/rhythia_spaces/squircles.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"furria_space_vortex", "Vortex (Rhythia)",
		"res://assets/worlds/rhythia_spaces/vortex.tscn", "Rhythia",
		"res://assets/worlds/rhythia_spaces/vortex.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"furria_space_waves", "Waves (Rhythia)",
		"res://assets/worlds/rhythia_spaces/waves.tscn", "Rhythia",
		"res://assets/worlds/rhythia_spaces/waves.png"
	))
	# The earlier Waves, with the map cover hanging in the sky over the water.
	registry_world.add_item(BackgroundWorld.new(
		"furria_space_waves_classic", "Waves Classic",
		"res://assets/worlds/rhythia_spaces/waves_classic.tscn", "Rhythia",
		"res://assets/worlds/rhythia_spaces/waves.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"furria_space_conspiracy", "Conspiracy (Rhythia)",
		"res://assets/worlds/rhythia_spaces/conspiracy.tscn", "Rhythia",
		"res://assets/worlds/rhythia_spaces/conspiracy.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"furria_space_relic", "Relic (Rhythia)",
		"res://assets/worlds/rhythia_spaces/relic.tscn", "Rhythia",
		"res://assets/worlds/rhythia_spaces/relic.png"
	))
	# Backgrounds converted from Roblox Rhythia's spaces
	registry_world.add_item(BackgroundWorld.new(
		"roblox_default", "Default",
		"res://assets/worlds/roblox/default/default.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/default/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_halloween", "Halloween",
		"res://assets/worlds/roblox/halloween/halloween.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/halloween/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_holo_dream", "Holo Dream",
		"res://assets/worlds/roblox/holo_dream/holo_dream.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/holo_dream/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_vaporwave", "Vaporwave",
		"res://assets/worlds/roblox/vaporwave/vaporwave.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/vaporwave/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_conspiracy", "Conspiracy",
		"res://assets/worlds/roblox/conspiracy/conspiracy.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/conspiracy/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_christmas", "Christmas",
		"res://assets/worlds/roblox/christmas/christmas.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/christmas/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_the_speaker", "The Speaker",
		"res://assets/worlds/roblox/the_speaker/the_speaker.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/the_speaker/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_valentines", "Valentines",
		"res://assets/worlds/roblox/valentines/valentines.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/valentines/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_easter", "Easter",
		"res://assets/worlds/roblox/easter/easter.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/easter/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_palm_trees", "Palm Trees",
		"res://assets/worlds/roblox/palm_trees/palm_trees.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/palm_trees/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_skull", "Skull",
		"res://assets/worlds/roblox/skull/skull.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/skull/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_pumpkin_kingdom", "Pumpkin Kingdom",
		"res://assets/worlds/roblox/pumpkin_kingdom/pumpkin_kingdom.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/pumpkin_kingdom/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_tronic", "Tronic",
		"res://assets/worlds/roblox/tronic/tronic.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/tronic/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_tri_tunnel", "Tri Tunnel",
		"res://assets/worlds/roblox/tri_tunnel/tri_tunnel.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/tri_tunnel/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_the_flower", "The Flower",
		"res://assets/worlds/roblox/the_flower/the_flower.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/the_flower/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_squircle", "Squircle",
		"res://assets/worlds/roblox/squircle/squircle.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/squircle/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_cubic", "Cubic",
		"res://assets/worlds/roblox/cubic/cubic.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/cubic/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_rift", "Rift",
		"res://assets/worlds/roblox/rift/rift.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/rift/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_beyond_reality", "Beyond Reality",
		"res://assets/worlds/roblox/beyond_reality/beyond_reality.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/beyond_reality/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_phantom_seas", "Phantom Seas",
		"res://assets/worlds/roblox/phantom_seas/phantom_seas.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/phantom_seas/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_inverted_conspiracy", "Inverted Conspiracy",
		"res://assets/worlds/roblox/inverted_conspiracy/inverted_conspiracy.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/inverted_conspiracy/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_red_screen", "Red Screen",
		"res://assets/worlds/roblox/red_screen/red_screen.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/red_screen/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_green_screen", "Green Screen",
		"res://assets/worlds/roblox/green_screen/green_screen.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/green_screen/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_blue_screen", "Blue Screen",
		"res://assets/worlds/roblox/blue_screen/blue_screen.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/blue_screen/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_gray_screen", "Gray Screen",
		"res://assets/worlds/roblox/gray_screen/gray_screen.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/gray_screen/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_world_cracks", "World Cracks",
		"res://assets/worlds/roblox/world_cracks/world_cracks.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/world_cracks/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_unity_tower", "Unity Tower",
		"res://assets/worlds/roblox/unity_tower/unity_tower.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/unity_tower/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_summer", "Summer",
		"res://assets/worlds/roblox/summer/summer.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/summer/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_hell", "Hell",
		"res://assets/worlds/roblox/hell/hell.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/hell/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_cat_shades", "Cat Shades",
		"res://assets/worlds/roblox/cat_shades/cat_shades.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/cat_shades/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_squircle_vortex", "Squircle Vortex",
		"res://assets/worlds/roblox/squircle_vortex/squircle_vortex.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/squircle_vortex/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_legacy", "Legacy",
		"res://assets/worlds/roblox/legacy/legacy.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/legacy/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_shooting_stars", "Shooting Stars",
		"res://assets/worlds/roblox/shooting_stars/shooting_stars.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/shooting_stars/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_torii", "Torii",
		"res://assets/worlds/roblox/torii/torii.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/torii/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_calm_night", "Calm Night",
		"res://assets/worlds/roblox/calm_night/calm_night.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/calm_night/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_arcade", "Arcade",
		"res://assets/worlds/roblox/arcade/arcade.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/arcade/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_sound_invaders", "Sound Invaders",
		"res://assets/worlds/roblox/sound_invaders/sound_invaders.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/sound_invaders/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_dojo", "Dojo",
		"res://assets/worlds/roblox/dojo/dojo.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/dojo/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_heartscape", "Heartscape",
		"res://assets/worlds/roblox/heartscape/heartscape.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/heartscape/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_admin_panel", "Admin Panel",
		"res://assets/worlds/roblox/admin_panel/admin_panel.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/admin_panel/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_lucky", "Lucky",
		"res://assets/worlds/roblox/lucky/lucky.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/lucky/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_cosmic_pyramid", "Cosmic Pyramid",
		"res://assets/worlds/roblox/cosmic_pyramid/cosmic_pyramid.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/cosmic_pyramid/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_black_screen", "Black Screen",
		"res://assets/worlds/roblox/black_screen/black_screen.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/black_screen/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"roblox_white_screen", "White Screen",
		"res://assets/worlds/roblox/white_screen/white_screen.tscn", "Rhythia (Roblox)",
		"res://assets/worlds/roblox/white_screen/cover.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"ssp_custombg", "Custom Background",
		"res://assets/worlds/custom/custombg.tscn", "Someone",
		"res://assets/worlds/custom/custom.png"
	))
	registry_world.add_item(BackgroundWorld.new(
		"ssp_custom", "Modworld",
		"res://assets/worlds/custom/custom.tscn", "Someone",
		"res://assets/worlds/custom/custom.png"
	))

func _probe_audio_base(base: String) -> String:
	var file := File.new()
	var p := Globals.p(base)
	if file.file_exists(p + ".ogg") or file.file_exists(p + ".mp3") or file.file_exists(p + ".wav"):
		return base
	return ""

func _find_audio_ext(base: String) -> String:
	var file := File.new()
	var p := Globals.p(base)
	if file.file_exists(p + ".ogg"): return "ogg"
	if file.file_exists(p + ".mp3"): return "mp3"
	if file.file_exists(p + ".wav"): return "wav"
	return ""

func _sound_registry(kind: String) -> Registry:
	return registry_hit_sound if kind == "hit" else registry_miss_sound

func _sound_dir(kind: String) -> String:
	return "user://hitsounds" if kind == "hit" else "user://misssounds"

func _sound_folder(kind: String, slug: String) -> String:
	return _sound_dir(kind).plus_file(slug)

func _save_sound_meta(kind: String, slug: String, snd_name: String):
	var file := File.new()
	if file.open(Globals.p(_sound_folder(kind, slug).plus_file("meta.json")), File.WRITE) == OK:
		file.store_string(JSON.print({"name": snd_name}))
		file.close()

func _slugify_name(s: String) -> String:
	var out := ""
	var lower: String = s.to_lower()
	for i in range(lower.length()):
		var c = lower[i]
		if "0123456789abcdefghijklmnopqrstuvwxyz".find(c) != -1:
			out += c
		elif out != "" and out[out.length() - 1] != "_":
			out += "_"
	out = out.trim_suffix("_")
	if out == "":
		out = "sound"
	return out

func _unique_sound_slug(kind: String, base: String) -> String:
	var slug := base
	var n := 2
	var reg := _sound_registry(kind)
	while reg.idx_id.has(slug):
		slug = "%s_%d" % [base, n]
		n += 1
	return slug

func _remove_dir_recursive_p(path: String):
	var dir := Directory.new()
	if dir.open(path) != OK:
		return
	dir.list_dir_begin(true, true)
	var f := dir.get_next()
	while f != "":
		var full := path.plus_file(f)
		if dir.current_is_dir():
			_remove_dir_recursive_p(full)
		else:
			dir.remove(full)
		f = dir.get_next()
	dir.list_dir_end()
	dir.remove(path)

func _migrate_legacy_soundsets(kind: String):
	var legacy_dir := "user://soundsets"
	var dir := Directory.new()
	if not dir.dir_exists(Globals.p(legacy_dir)):
		return
	dir.open(Globals.p(legacy_dir))
	dir.list_dir_begin(true, true)
	var slug := dir.get_next()
	while slug != "":
		if dir.current_is_dir():
			_migrate_legacy_slug(kind, legacy_dir.plus_file(slug), slug)
		slug = dir.get_next()
	dir.list_dir_end()

func _migrate_legacy_slug(kind: String, legacy_folder: String, slug: String):
	var dest_folder := _sound_folder(kind, slug)
	if Directory.new().dir_exists(Globals.p(dest_folder)):
		return
	var legacy_base := legacy_folder.plus_file("hit" if kind == "hit" else "miss")
	var ext := _find_audio_ext(legacy_base)
	if ext == "":
		return
	var snd_name := slug
	var meta_path := legacy_folder.plus_file("meta.json")
	var file := File.new()
	if file.file_exists(Globals.p(meta_path)):
		file.open(Globals.p(meta_path), File.READ)
		var parsed = JSON.parse(file.get_as_text())
		file.close()
		if parsed.error == OK and typeof(parsed.result) == TYPE_DICTIONARY:
			snd_name = String(parsed.result.get("name", slug))
	var dir := Directory.new()
	dir.make_dir_recursive(Globals.p(dest_folder))
	dir.copy(Globals.p(legacy_base + "." + ext), Globals.p(dest_folder.plus_file("sound." + ext)))
	_save_sound_meta(kind, slug, snd_name)

func register_named_sounds(kind: String):
	var reg := _sound_registry(kind)
	reg.add_item(NamedSound.new("default", "Default", ""))
	var folder := _sound_dir(kind)
	var dir := Directory.new()
	if not dir.dir_exists(Globals.p(folder)):
		dir.make_dir_recursive(Globals.p(folder))
	_migrate_legacy_soundsets(kind)
	if dir.open(Globals.p(folder)) == OK:
		dir.list_dir_begin(true, true)
		var f := dir.get_next()
		while f != "":
			if dir.current_is_dir():
				_load_named_sound_folder(kind, f)
			f = dir.get_next()
		dir.list_dir_end()

func _load_named_sound_folder(kind: String, slug: String):
	var folder := _sound_folder(kind, slug)
	var snd_name := slug
	var meta_path := folder.plus_file("meta.json")
	var file := File.new()
	if file.file_exists(Globals.p(meta_path)):
		file.open(Globals.p(meta_path), File.READ)
		var parsed = JSON.parse(file.get_as_text())
		file.close()
		if parsed.error == OK and typeof(parsed.result) == TYPE_DICTIONARY:
			snd_name = String(parsed.result.get("name", slug))
	var path := _probe_audio_base(folder.plus_file("sound"))
	if path == "":
		return
	_sound_registry(kind).add_item(NamedSound.new(slug, snd_name, "You", path))

const BORDER_DIR := "user://borders"

func register_borders():
	registry_border.add_item(Border.new("default", "Default", ""))
	var dir := Directory.new()
	if not dir.dir_exists(Globals.p(BORDER_DIR)):
		dir.make_dir_recursive(Globals.p(BORDER_DIR))
	if dir.open(Globals.p(BORDER_DIR)) == OK:
		dir.list_dir_begin(true, true)
		var f := dir.get_next()
		while f != "":
			if dir.current_is_dir():
				_load_border_folder(f)
			f = dir.get_next()
		dir.list_dir_end()

func _load_border_folder(slug: String):
	var folder := BORDER_DIR.plus_file(slug)
	var border_name := slug
	var meta_path := folder.plus_file("meta.json")
	var file := File.new()
	if file.file_exists(Globals.p(meta_path)):
		file.open(Globals.p(meta_path), File.READ)
		var parsed = JSON.parse(file.get_as_text())
		file.close()
		if parsed.error == OK and typeof(parsed.result) == TYPE_DICTIONARY:
			border_name = String(parsed.result.get("name", slug))
	if Globals.imageLoader.load_if_exists(folder.plus_file("border")) == null:
		return
	registry_border.add_item(Border.new(slug, border_name, "You", folder.plus_file("border")))

func _unique_border_slug(base: String) -> String:
	var slug := base
	var n := 2
	while registry_border.idx_id.has(slug):
		slug = "%s_%d" % [base, n]
		n += 1
	return slug

func _save_border_meta(slug: String, border_name: String):
	var file := File.new()
	if file.open(Globals.p(BORDER_DIR.plus_file(slug).plus_file("meta.json")), File.WRITE) == OK:
		file.store_string(JSON.print({"name": border_name}))
		file.close()

func create_border_from_file(border_name: String, src_path: String) -> Border:
	if src_path == "":
		return null
	var slug := _unique_border_slug(_slugify_name(border_name))
	var folder := BORDER_DIR.plus_file(slug)
	var dir := Directory.new()
	dir.make_dir_recursive(Globals.p(folder))
	var path := ""
	if dir.copy(src_path, Globals.p(folder.plus_file("border.%s" % src_path.get_extension().to_lower()))) == OK:
		path = folder.plus_file("border")
	if path == "":
		return null
	_save_border_meta(slug, border_name)
	var b := Border.new(slug, border_name, "You", path)
	registry_border.add_item(b)
	emit_signal("borders_changed")
	return b

func get_selected_border_texture() -> Texture:
	if selected_border == null or selected_border.path == "":
		return null
	return Globals.imageLoader.load_if_exists(selected_border.path)

func create_named_sound_from_file(kind: String, snd_name: String, src_path: String) -> NamedSound:
	if src_path == "":
		return null
	var slug := _unique_sound_slug(kind, _slugify_name(snd_name))
	var folder := _sound_folder(kind, slug)
	var dir := Directory.new()
	dir.make_dir_recursive(Globals.p(folder))
	var path := ""
	if dir.copy(src_path, Globals.p(folder.plus_file("sound.%s" % src_path.get_extension().to_lower()))) == OK:
		path = folder.plus_file("sound")
	if path == "":
		return null
	_save_sound_meta(kind, slug, snd_name)
	var snd := NamedSound.new(slug, snd_name, "You", path)
	_sound_registry(kind).add_item(snd)
	emit_signal("hit_sounds_changed" if kind == "hit" else "miss_sounds_changed")
	return snd

func rename_named_sound(kind: String, snd: NamedSound, new_name: String):
	if snd == null or snd.id == "default":
		return
	snd.name = new_name
	_save_sound_meta(kind, snd.id, new_name)
	emit_signal("hit_sounds_changed" if kind == "hit" else "miss_sounds_changed")

func delete_named_sound(kind: String, snd: NamedSound):
	if snd == null or snd.id == "default":
		return
	var reg := _sound_registry(kind)
	var was_selected := (selected_hit_sound == snd) if kind == "hit" else (selected_miss_sound == snd)
	reg.check_and_remove_id(snd.id)
	_remove_dir_recursive_p(Globals.p(_sound_folder(kind, snd.id)))
	if was_selected:
		if kind == "hit": select_hit_sound(reg.get_item("default"))
		else: select_miss_sound(reg.get_item("default"))
	emit_signal("hit_sounds_changed" if kind == "hit" else "miss_sounds_changed")

func refresh_active_sound_streams():
	var hit_path := "user://hit"
	var miss_path := "user://miss"
	if selected_hit_sound and selected_hit_sound.path != "":
		hit_path = selected_hit_sound.path
	if selected_miss_sound and selected_miss_sound.path != "":
		miss_path = selected_miss_sound.path
	# someone else's settings on (spectating them, a Save video link): their
	# own sounds (SpectateSettings.apply)
	if has_meta("spec_hit_snd"):
		hit_path = String(get_meta("spec_hit_snd"))
	if has_meta("spec_miss_snd"):
		miss_path = String(get_meta("spec_miss_snd"))
	hit_snd = get_stream_with_default(hit_path, def_hit_snd)
	miss_snd = get_stream_with_default(miss_path, def_miss_snd)
	Globals.error_sound = miss_snd

func register_meshes():
	registry_mesh.add_item(NoteMesh.new(
		"ssp_rounded", "Rounded",
		"res://assets/blocks/rounded.obj", "Chedski"
	))
	registry_mesh.add_item(NoteMesh.new(
		"ssp_square", "Square",
		"res://assets/blocks/default.obj", "Chedski"
	))
	registry_mesh.add_item(NoteMesh.new(
		"ssp_circle", "Circle",
		"res://assets/blocks/circle.obj", "Chedski"
	))
	registry_mesh.add_item(NoteMesh.new(
		"ssp_block", "Block",
		"res://assets/blocks/cube.obj", "Chedski"
	))
	registry_mesh.add_item(NoteMesh.new(
		"ssp_plane", "Front of Block",
		"res://assets/blocks/plane.obj", "Chedski"
	))
	registry_mesh.add_item(NoteMesh.new(
		"ssp_realplane", "Plane",
		"res://assets/blocks/quad.tres", "Chedski"
	))
	load("res://scripts/ui/settings/NoteBuilderMesh.gd").register(registry_mesh)
	var dir = Directory.new()
	if dir.open(user_mesh_dir) == OK:
		dir.list_dir_begin(true, false)
		var mesh_name: String = dir.get_next()
		while mesh_name != "":
			if not dir.current_is_dir() and mesh_name.get_extension().to_lower() in ["obj", "glb"]: # (.glb: GlbParse.gd)
				registry_mesh.add_item(NoteMesh.new(
					"ugc_" + mesh_name.get_file().to_lower().replace(" ", "_"),
					mesh_name.get_basename() + " (custom)",
					user_mesh_dir.plus_file(mesh_name), "???"
				))
			mesh_name = dir.get_next()
	load("res://scripts/ui/settings/MeshesTab.gd").apply_name_overrides(registry_mesh) # names given in the Meshes tab
func register_effects():
	registry_effect.add_item(NoteEffect.new(
		"ssp_ripple", "Ripple* (no color)", "res://assets/notefx/ripple/ripple.tscn", "Chedski"
	))
	registry_effect.add_item(NoteEffect.new(
		"ssp_ripple_n", "Ripple* (note color)", "res://assets/notefx/ripple/ripple.tscn", "Chedski"
	))
	registry_effect.add_item(NoteEffect.new(
		"ssp_ripple_r", "Ripple* (rainbow)", "res://assets/notefx/ripple/ripple.tscn", "Chedski"
	))

	registry_effect.add_item(NoteEffect.new(
		"ssp_shards", "Shards (note color)", "res://assets/notefx/shards/shards.tscn", "Chedski"
	))
	registry_effect.add_item(NoteEffect.new(
		"ssp_shards_r", "Shards (rainbow)", "res://assets/notefx/shards/shards.tscn", "Chedski"
	))
	registry_effect.add_item(NoteEffect.new(
		"ssp_shards_w", "Shards (no color)", "res://assets/notefx/shards/shards.tscn", "Chedski"
	))

	registry_effect.add_item(NoteEffect.new(
		"ssp_miss", "Miss* (red)", "res://assets/notefx/miss/miss.tscn", "Chedski"
	))
	registry_effect.add_item(NoteEffect.new(
		"ssp_miss_n", "Miss* (note color)", "res://assets/notefx/miss/miss.tscn", "Chedski"
	))
	registry_effect.add_item(NoteEffect.new(
		"ssp_miss_r", "Miss* (rainbow)", "res://assets/notefx/miss/miss.tscn", "Chedski"
	))
	registry_effect.add_item(NoteEffect.new(
		"ssp_miss_w", "Miss* (no color)", "res://assets/notefx/miss/miss.tscn", "Chedski"
	))


signal colors_done
func load_color_txt(path: String = "", id: String = ""):
	if path == "" and id == "":
		yield(get_tree(), "idle_frame")
		load_color_folder()
		return

	var regex: RegEx = RegEx.new()
	regex.compile("#?([a-zA-Z\\d]{2})([a-zA-Z\\d]{2})([a-zA-Z\\d]{2})([a-zA-Z\\d]{2})?")

	var cfname: String = "colors.txt (1 per line)"
	if id != "colorsfile":
		cfname = path.get_file().get_basename()
	var cf: ColorSet

	if registry_colorset.idx_id.has(id):
		cf = registry_colorset.get_item(id)
	else:
		cf = ColorSet.new([], id, cfname, " ")
		registry_colorset.add_item(cf)

	var file: File = File.new()
	if file.file_exists(Globals.p(path)):
		var err: int = file.open(Globals.p(path), File.READ)
		if err == OK:
			var ctxt: String = file.get_as_text()
			file.close()
			var split: Array = ctxt.split("\n", false)
			var colarr: Array = []
			var mirror = false
			for st in split:
				if st.strip_edges().is_valid_html_color():
					colarr.append(Color(st.strip_edges()))
				elif st.to_lower() == "m":
					mirror = true
			cf.mirror = mirror

			if colarr.size() == 0:
				print("no valid colors found")
				colarr = [Color("#ffffff")]

			cf.colors = colarr
			return
		else: print("couldnt open %s because error %s" % [path, err])
	else: print("no colors.txt")
	cf.colors = [Color("#ffffff")]
func load_color_folder():
	var a = OS.get_ticks_usec()
	print("(re)load custom colorsets")

	var dir: Directory = Directory.new()
	if dir.dir_exists(user_colorset_dir):
		var files = Globals.get_files_recursive([user_colorset_dir], 5)
		# Give the screen a frame every ~10 ms of work (not every 4 files:
		# hundreds of colorsets waited ~100 frames on every startup).
		var slice := OS.get_ticks_msec()
		for n in files.files:
			load_color_txt(n, "custom_" + n.get_file().to_lower().md5_text())
			if OS.get_ticks_msec() - slice > 10:
				yield(get_tree(), "idle_frame")
				slice = OS.get_ticks_msec()
	print("colorsets took %s usec" % [Globals.comma_sep(OS.get_ticks_usec() - a)])
	emit_signal("colors_done")

var single_map_mode: bool = false
var single_map_mode_sspm: bool = false
var single_map_mode_txt: bool = false
var single_map_mode_path: String
var single_map_mode_audio_path: String

var _map_registry_thread: Thread = null

func populate_map_registry_deferred(args: Array):
	var mapreg: Array = args[0]
	var convert_pb_format: bool = args[1]
	var file: File = File.new()
	var dir: Directory = Directory.new()
	var err: int

	if not dir.dir_exists(Globals.p("user://caches")):
		dir.make_dir_recursive(Globals.p("user://caches"))
	var real_user_dir = OS.get_user_data_dir()
	var legacy_cache_path = real_user_dir.plus_file("map_cache.json")
	var migrated_cache_path = real_user_dir.plus_file("caches").plus_file("map_cache.json")
	if dir.file_exists(legacy_cache_path) and not dir.file_exists(migrated_cache_path):
		dir.rename(legacy_cache_path, migrated_cache_path)

	call_deferred("emit_signal", "init_stage_reached", "Register content 1/4\nImport Rhythia maps\nLocating files")
	dir.change_dir(user_map_dir)

	var cache_version: int = 2
	var caches: Dictionary = {}
	err = file.open(Globals.p(CACHE_FILE_PATH), File.READ)
	if err == OK:
		var res = JSON.parse(file.get_as_text())
		if (res.error != OK):
			print("Error reading cache: %s" % res.error_string)
		elif typeof(res.result) == TYPE_DICTIONARY:
			caches = res.result
			if caches.get("_v", 1) != cache_version:
				caches = {}
				print("Cache version mismatch (got %s expected %s)" % [caches.get("_v", 1), cache_version])
		else:
			print("Invalid cache")

	var map_search_folders = [user_map_dir]
	err = file.open(Globals.p("user://map_folders.txt"), File.READ)
	if err == OK:
		var txt = file.get_as_text()
		var list = txt.split("\n", false)
		map_search_folders.append_array(list)

	var smaps: Array = Globals.get_files_recursive(map_search_folders, MAP_SEARCH_DEPTH, "sspm,chrm", "", -1).files
	smaps.sort()

	var load_start = OS.get_ticks_usec()
	var from_file = 0
	var from_cache = 0
	registry_song.skipped = []
	var debug_map_load_times = OS.has_feature("debug")

	call_deferred("emit_signal", "init_stage_reached", "Register content 1/5\nImport Rhythia maps\n0 / %s" % smaps.size())
	var progress_last_emit_usec = OS.get_ticks_usec()

	for i in range(smaps.size()):
		var map_load_start_usec = OS.get_ticks_usec() if debug_map_load_times else 0

		var cached = caches.get(smaps[i])
		if _known_unreadable(cached, smaps[i]):
			from_cache += 1 # known unreadable file (this version), skip it
			registry_song.skipped.append([smaps[i], String(cached.get("why", "couldn't be read"))])
		elif cached != null and not (cached is Dictionary and cached.get("invalid", false)):
			if registry_song.add_sspm_cached_map(smaps[i], cached):
				from_cache += 1
			else:
				print("Failed loading a map from cache: ", smaps[i])
				from_file += 1
				registry_song.add_sspm_map(smaps[i])
		else:
			from_file += 1
			_loaded_from_file[smaps[i]] = registry_song.add_sspm_map(smaps[i])

		if debug_map_load_times:
			var map_load_ms = (OS.get_ticks_usec() - map_load_start_usec) / 1000.0
			if map_load_ms > 5.0:
				pass


		if OS.get_ticks_usec() - progress_last_emit_usec > 80000:
			progress_last_emit_usec = OS.get_ticks_usec()
			call_deferred("emit_signal", "init_stage_reached", "Register content 1/5\nImport Rhythia maps\n%d / %s" % [i + 1, smaps.size()])

	var load_end = OS.get_ticks_usec()
	var load_time = load_end - load_start
	print("Loaded %s/%s maps from cache of %s" % [from_cache, from_cache + from_file, caches.size()])
	print("Took %s usec" % Globals.comma_sep(load_time))
	call_deferred("_report_skipped_maps")

	call_deferred("emit_signal", "init_stage_reached", "Register content 2/5\nCache Rhythia maps")
	err = file.open(Globals.p(CACHE_FILE_PATH), File.WRITE)
	if err == OK:
		file.store_string(JSON.print(_make_full_sspm_cache(cache_version)))
		file.flush()

	call_deferred("emit_signal", "local_maps_loaded")

	for i in range(mapreg.size()):
		var amr: Array = mapreg[i]
		call_deferred("emit_signal", "init_stage_reached", "Register content 3/5\nLoad map registry %d/%d\n%s" % [i, mapreg.size(), amr[0]])
		registry_song.load_registry_file(amr[1], Globals.REGISTRY_MAP, amr[0])

	var vmap_search_folders = [user_vmap_dir]
	err = file.open(Globals.p("user://vmap_folders.txt"), File.READ)
	if err == OK:
		var txt = file.get_as_text()
		var list = txt.split("\n", false)
		vmap_search_folders.append_array(list)

	call_deferred("emit_signal", "init_stage_reached", "Register content 4/5\nImport Vulnus maps\nLocating files")

	var vmaps: Array = Globals.get_files_recursive(vmap_search_folders, 6, "", "meta.json", -1).folders

	for i in range(vmaps.size()):
		registry_song.add_vulnus_map(vmaps[i])

	call_deferred("emit_signal", "init_stage_reached", "Register content 5/5\nLoad online maps")
	if last_search_incl_online:
		_online_maps_fetched = true
		Online.load_db_maps()

	if convert_pb_format:
		hitwindow_ms = 55
		note_hitbox_size = 1.14

		call_deferred("emit_signal", "init_stage_reached", "Upgrading personal best data\nReading legacy data")
		load_pbs()

		var allmaps: Array = registry_song.get_items()

		call_deferred("emit_signal", "init_stage_reached", "Upgrading personal best data\nConverting data\n0%")
		for i in range(allmaps.size()):
			convert_song_pbs(allmaps[i])

	call_deferred("emit_signal", "local_maps_loaded")


func _alert_on_vr_menu(text: String):
	var waited := 0.0
	while not is_instance_valid(vr_menu) and waited < 300.0:
		yield(get_tree().create_timer(0.5), "timeout")
		waited += 0.5
	if not is_instance_valid(vr_menu):
		return
	yield(get_tree().create_timer(1.5), "timeout")
	Globals.confirm_prompt.s_alert.play()
	Globals.confirm_prompt.open(text, "Alert", [{text = "OK", wait = 2}])
	yield(Globals.confirm_prompt, "option_selected")
	Globals.confirm_prompt.s_next.play()
	Globals.confirm_prompt.close()

func do_init(_ud = null):
	init_running = true
	# Started on a thread (Globals, and init.gd for Reload Content), but it adds
	# nodes, timers and keybinds to the running game, which is only safe on the
	# main thread: continue there.
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		call_deferred("do_init")
		return
	set_client_id()
	load_keybinds()
	load_profile()
	check_discord_link()
	check_accounts() # (an owner on their alt: the switcher, DiscordAccount.gd)
	check_player_xp()
	installed_packs = []
	yield(get_tree().create_timer(0.05), "timeout")
	# Meta Quest (VR from the start): the Loading panel is in the headset and
	# moving for a moment before the loading itself begins. The first steps
	# below stall the picture for a while each, and they used to start in the
	# same instant as VR, before the panel had been seen moving at all.
	if vr and vr_boot_hold and not first_init_done:
		var panel_until := OS.get_ticks_msec() + 350
		while OS.get_ticks_msec() < panel_until:
			yield(get_tree(), "idle_frame")
	var lp: bool = false
	var file: File = File.new()
	var dir: Directory = Directory.new()

	emit_signal("init_stage_reached", "Check arguments")
	yield(get_tree(), "idle_frame")

	if Globals.cmdline.has("m"): Globals.cmdline.map = Globals.cmdline.m
	if Globals.cmdline.has("t"): Globals.cmdline.txt = Globals.cmdline.t
	if Globals.cmdline.has("a"): Globals.cmdline.audio = Globals.cmdline.a

	if Globals.cmdline.has("map"):
		if Globals.cmdline.has("txt"):
			errorstr = "--txt cannot be used with --map"
			get_tree().change_scene("res://scenes/errors/cmdline.tscn")
			return
		elif Globals.cmdline.has("audio"):
			errorstr = "--audio cannot be used with --map"
			get_tree().change_scene("res://scenes/errors/cmdline.tscn")
			return
		elif Globals.cmdline.map == "" or Globals.cmdline.map.is_valid_filename():
			errorstr = "--map must be a valid path (ie. --map=~/Desktop/map.sspm)"
			get_tree().change_scene("res://scenes/errors/cmdline.tscn")
			return
		else:
			single_map_mode = true
			single_map_mode_sspm = true
			single_map_mode_path = Globals.cmdline.map
			if not file.file_exists(single_map_mode_path):
				errorstr = "--map: file '%s' does not exist" % single_map_mode_path
				get_tree().change_scene("res://scenes/errors/cmdline.tscn")
				return

	elif Globals.cmdline.has("txt") or Globals.cmdline.has("audio"):
		if not (Globals.cmdline.has("txt") and Globals.cmdline.has("audio")):
			if Globals.cmdline.has("txt"):
				errorstr = "--txt must be used with --audio"
			else:
				errorstr = "--audio must be used with --txt"
			get_tree().change_scene("res://scenes/errors/cmdline.tscn")
			return
		elif Globals.cmdline.txt == "" or Globals.cmdline.txt.is_valid_filename():
			errorstr = "--txt must be a valid path (ie. --txt=~/Desktop/map.txt)"
			get_tree().change_scene("res://scenes/errors/cmdline.tscn")
			return
		elif Globals.cmdline.audio == "" or Globals.cmdline.txt.is_valid_filename():
			errorstr = "--audio must be a valid path (ie. --txt=~/Desktop/audio.txt)"
			get_tree().change_scene("res://scenes/errors/cmdline.tscn")
			return
		else:
			single_map_mode = true
			single_map_mode_txt = true
			single_map_mode_path = Globals.cmdline.txt
			single_map_mode_audio_path = Globals.cmdline.audio


	# An old Savia / Furria install on Windows: install the real Chromia next
	# to it and open that instead (scripts/MoveToChromia.gd)
	var MoveToChromia = load("res://scripts/MoveToChromia.gd")
	if MoveToChromia.should_run():
		emit_signal("init_stage_reached", "Installing Chromia")
		emit_signal("init_stage_num", -1)
		yield(get_tree(), "idle_frame")
		var mover = MoveToChromia.new()
		add_child(mover)
		mover.connect("progress", self, "_on_move_progress")
		mover.start()
		var chromia_exe = yield(mover, "done")
		mover.queue_free()
		if String(chromia_exe) != "":
			restart_game(String(chromia_exe))
			return

	if Online.can_self_update():
		emit_signal("init_stage_reached", "Check for updates")
		emit_signal("init_stage_num", -1)
		yield(get_tree(), "idle_frame")
		Online.check_latest_version()
		var latest_version = yield(Online, "latest_version")
		if ProjectSettings.get_setting("application/config/version") != latest_version:
			var sel = 1
			# (testers are asked too: test builds come out many times a day)
			if not String(Online.latest_version_data.get("body", "")).begins_with("-a") and not OS.has_feature("quest"):
				if Online.update_snoozed():
					sel = 0 # ("Remind me in a day": no box until then)
				else:
					Globals.confirm_prompt.open("loud sound = gone\nYou are on an outdated version of the game! Would you like to automatically update?", "Outdated", [{text = "Ignore", wait = 0}, {text = "Remind me in a day", wait = 0}, {text = "Update", wait = 1}])
					sel = yield(Globals.confirm_prompt, "option_selected")

					Globals.confirm_prompt.close()
					yield(Globals.confirm_prompt, "done_closing")
					if int(sel) == 1:
						Online.snooze_updates()
					sel = 1 if int(sel) == 2 else 0
			if bool(sel):
				emit_signal("init_stage_reached", "Updating the game")
				Online.attempt_update()
				yield(Online, "update_finished")
				if Online.updates_by_pack():
					# iOS can't restart itself: the new version loads next time
					if Online.update_installed:
						_pending_update_notice = latest_version
					elif Online.update_blocked_reason != "":
						Globals.call_deferred("notify", Globals.NOTIFY_WARN, Online.update_blocked_reason, "Update needs a reinstall")
				elif Online.update_installed:
					restart_game()
					return
				elif Online.update_blocked_reason != "":
					Globals.call_deferred("notify", Globals.NOTIFY_WARN, Online.update_blocked_reason, "Update stopped")
		var rdir = Directory.new()
		if rdir.file_exists(Online.local_pck_path() + ".old"):
			rdir.remove(Online.local_pck_path() + ".old")


	emit_signal("init_stage_reached", "Init filesystem")
	emit_signal("init_stage_num", -1)
	yield(get_tree(), "idle_frame")
	if OS.has_feature("Android") and not Engine.has_meta("permissions_asked_init"):
		# (once a run: not again on Reload Content, see init.gd)
		Engine.set_meta("permissions_asked_init", true)
		# (not with VR running since the start, Meta Quest: init.gd asked just
		# before, and asking again opens and closes Android's permission screen
		# over the headset, which takes the game out of focus)
		if not (vr and Engine.has_meta("permissions_asked")) and AndroidFiles.ask_at_start_ok():
			OS.request_permissions()
	var user_dir = Globals.p("user://")
	if user_dir == "RETRY":
		yield(get_tree().create_timer(7), "timeout")
		user_dir = Globals.p("user://")
	var err: int = dir.open(user_dir)


	if Input.is_key_pressed(KEY_CONTROL) and Input.is_key_pressed(KEY_U):
		err = -1

	if err != OK:
		Globals.errornum = err
		get_tree().change_scene("res://scenes/errors/userfolder.tscn")
		return


	var convert_pb_format: bool = false
	if not first_init_done:
		if not dir.dir_exists(user_mod_dir): dir.make_dir(user_mod_dir)
		if not dir.dir_exists(user_pack_dir): dir.make_dir(user_pack_dir)
		if not dir.dir_exists(user_vmap_dir): dir.make_dir(user_vmap_dir)
		if not dir.dir_exists(user_map_dir): dir.make_dir(user_map_dir)
		if not dir.dir_exists(user_colorset_dir): dir.make_dir(user_colorset_dir)
		if not dir.dir_exists(user_friend_dir): dir.make_dir(user_friend_dir)
		if not dir.dir_exists(user_mesh_dir): dir.make_dir(user_mesh_dir)
		if not dir.file_exists(user_mesh_dir.plus_file("readme.txt")):
			file.open(user_mesh_dir.plus_file("readme.txt"), File.WRITE)
			file.store_line("The second material is transparent, everything else is opaque.")
			file.store_line("The default blender cube is about the right size for a mesh.")
			file.store_line("In blender, the mesh should face towards the positive Y direction.")
			file.close()
		if not dir.dir_exists(Globals.p("user://replays")): dir.make_dir(Globals.p("user://replays"))
		_move_to_chromia_folder(dir)
		load("res://scripts/OldFolderClean.gd").run() # (Chromia's own files out of Rhythia Nightly's folder)
		load("res://scripts/OldFolderBests.gd").start(self) # (bests in the old shared folder, readable by older clients again)
		load("res://scripts/MapRepair.gd").start(self) # (maps that stopped Rhythia Nightly from opening)
		if not dir.dir_exists(user_best_dir):
			convert_pb_format = true
			dir.make_dir_recursive(user_best_dir)
		err = file.open(Globals.p("user://install_path.txt"), File.WRITE)
		if err == OK:
			file.store_string(OS.get_executable_path())
		if not dir.dir_exists(user_profiles_dir): dir.make_dir(user_profiles_dir)


	emit_signal("init_stage_reached", "Init registries")
	if lp: yield(get_tree(), "idle_frame")
	registry_colorset = Registry.new()
	registry_song = Registry.new()
	registry_world = Registry.new()
	registry_mesh = Registry.new()
	registry_effect = Registry.new()
	registry_hit_sound = Registry.new()
	registry_miss_sound = Registry.new()
	registry_border = Registry.new()

	Online.map_registry = registry_song

	register_colorsets()
	register_effects()
	register_meshes()
	register_worlds()
	register_named_sounds("hit")
	register_named_sounds("miss")
	register_borders()


	emit_signal("init_stage_reached", "Load user colorsets")
	emit_signal("init_stage_num", 0)
	load_color_txt()
	yield(self, "colors_done")


	var mapreg: Array = []
	emit_signal("init_stage_reached", "Loading content 1/3\nBuilt-in & DLC")
	yield(get_tree(), "idle_frame")
	if first_init_done:
		mapreg.append(["built-in", "res://assets/songs/built_in_maps.sspmr"])
		if installed_dlc.has("ssp_testcontent"): mapreg.append(["test maps", "res://test_assets/test_maps.sspmr"])
	else:
		print("loaded ssp_content DLC")
		mapreg.append(["built-in", "res://assets/songs/built_in_maps.sspmr"])
		installed_dlc.append("ssp_content")
		if OS.has_feature("editor") or ProjectSettings.load_resource_pack("res://testcontent.pck"):
			print("loaded ssp_testcontent DLC")
			mapreg.append(["test maps", "res://test_assets/test_maps.sspmr"])
			installed_dlc.append("ssp_testcontent")

	var n
	if not first_init_done:
		if not OS.has_feature("debug"):
			emit_signal("init_stage_reached", "Loading content 2/3\nMods")
			yield(get_tree(), "idle_frame")
			dir.change_dir(user_mod_dir)
			dir.list_dir_begin(true)
			n = dir.get_next()
			while n:
				if ProjectSettings.load_resource_pack(user_mod_dir + "/" + n):
					installed_mods.append(n.get_file().replace(n.get_extension(), ""))
				n = dir.get_next()
			dir.list_dir_end()
		else:
			Globals.notify(
				Globals.NOTIFY_INFO,
				"This is a development environment, mods will not be loaded.",
				"Not loading mods"
			)
	emit_signal("init_stage_num", 1)

	emit_signal("init_stage_reached", "Loading content 3/3\nContent packs")
	yield(get_tree(), "idle_frame")
	dir.change_dir(user_pack_dir)
	dir.list_dir_begin(true)
	n = dir.get_next()
	while n:
		installed_packs.append([n.get_file(), user_pack_dir + "/" + n])
		if dir.file_exists(n + "/pack.sspmr"): mapreg.append([n.get_file(), user_pack_dir + "/" + n + "/pack.sspmr"])
		n = dir.get_next()
	dir.list_dir_end()

	emit_signal("init_stage_reached", "Register content")
	yield(get_tree(), "idle_frame")
	var lt: float = OS.get_ticks_msec()

	if single_map_mode:
		emit_signal("init_stage_num", 2)
		var song: Song = Song.new()
		if single_map_mode_sspm:
			var result = song.load_from_sspm(single_map_mode_path)
			if result != song:
				errorstr = "song load failed with message '%s'" % result
				get_tree().change_scene("res://scenes/errors/cmdline.tscn")
				return
		elif single_map_mode_txt:
			song.id = "__smm"
			song.name = single_map_mode_path.get_file()
			song.song = single_map_mode_audio_path.get_file()
			var result = song.setup_from_file(single_map_mode_path, single_map_mode_audio_path)
			if result != song:
				errorstr = "song load failed with message '%s'" % result
				get_tree().change_scene("res://scenes/errors/cmdline.tscn")
				return
		Rhythia.selected_song = song
	else:
		var cache_version: int = 2
		var caches: Dictionary = {}
		var cache_read_start = OS.get_ticks_usec()
		err = file.open(Globals.p("user://map_cache.json"), File.READ)
		if err == OK:
			var cache_text = file.get_as_text()
			var cache_read_end = OS.get_ticks_usec()
			print("Cache file read took %s usec (%s bytes)" % [Globals.comma_sep(cache_read_end - cache_read_start), cache_text.length()])
			var res = JSON.parse(cache_text)
			print("Cache JSON.parse took %s usec" % Globals.comma_sep(OS.get_ticks_usec() - cache_read_end))
			if (res.error != OK):
				print("Error reading cache: %s" % res.error_string)
			elif typeof(res.result) == TYPE_DICTIONARY:
				caches = res.result
				if caches.get("_v", 1) != cache_version:
					caches = {}
					print("Cache version mismatch (got %s expected %s)" % [caches.get("_v", 1), cache_version])
			else:
				print("Invalid cache")

		var smaps: Array = []
		emit_signal("init_stage_reached", "Register content 1/4\nImport Rhythia maps\nLocating files")
		yield(get_tree(), "idle_frame")
		var sd: Array = []
		dir.change_dir(user_map_dir)
		var li = 0

		var map_search_folders = [user_map_dir]
		err = file.open(Globals.p("user://map_folders.txt"), File.READ)
		if err == OK:
			var txt = file.get_as_text()
			var list = txt.split("\n", false)
			map_search_folders.append_array(list)

		var scan_start = OS.get_ticks_usec()
		Globals.get_files_recursive(map_search_folders, MAP_SEARCH_DEPTH, "sspm,chrm", "", 90)
		smaps = yield(Globals, "recurse_result").files
		smaps.sort() # (the same order every launch: a map with a taken id always gets the same new one)
		print("Locating files took %s usec (%s files)" % [Globals.comma_sep(OS.get_ticks_usec() - scan_start), smaps.size()])
		emit_signal("init_stage_num", 2)

		var load_start = OS.get_ticks_usec()
		var from_file = 0
		var from_cache = 0
		registry_song.skipped = []
		# Import on a worker thread so the loading screen stays smooth.
		_sspm_import_progress = 0
		_sspm_import_done = false
		var import_thread := Thread.new()
		var counts: Array
		if OS.can_use_threads() and import_thread.start(self, "_import_sspm_worker", [smaps, caches]) == OK:
			while not _sspm_import_done:
				emit_signal("init_stage_reached", "Register content 1/5\nImport Rhythia maps\n%d / %s" % [_sspm_import_progress, smaps.size()])
				yield(get_tree(), "idle_frame")
			counts = import_thread.wait_to_finish()
		else:
			counts = _import_sspm_worker([smaps, caches])
		from_cache = counts[0]
		from_file = counts[1]
		var load_end = OS.get_ticks_usec()
		var load_time = load_end - load_start

		print("Loaded %s/%s maps from cache of %s" % [from_cache, from_cache + from_file, caches.size()])
		print("Took %s usec" % Globals.comma_sep(load_time))
		_report_skipped_maps()


		# Only rewrite the map cache when maps were added, changed or removed.
		if from_file > 0 or caches.size() != from_cache + 1 or map_cache_dirty:
			map_cache_dirty = false
			emit_signal("init_stage_reached", "Register content 2/5\nCache Rhythia maps")
			yield(get_tree(), "idle_frame")
			var cache_write_start = OS.get_ticks_usec()
			var cache_dict = _make_full_sspm_cache(cache_version)
			print("Cache dict has %s entries" % cache_dict.size())
			var cache_json = JSON.print(cache_dict)
			print("Cache JSON string length: %s chars" % cache_json.length())
			err = file.open(Globals.p("user://map_cache.json"), File.WRITE)
			if err == OK:
				file.store_string(cache_json)
				print("File length after store_string: %s" % file.get_len())
				file.flush()
				file.close()
			print("Cache write took %s usec" % Globals.comma_sep(OS.get_ticks_usec() - cache_write_start))

		for i in range(mapreg.size()):
			var amr: Array = mapreg[i]
			emit_signal("init_stage_reached", "Register content 3/5\nLoad map registry\nImport Rhythia maps\n%d/%d\n%s" % [i, mapreg.size(), amr[0]])
			yield(get_tree(), "idle_frame")
			registry_song.load_registry_file(amr[1], Globals.REGISTRY_MAP, amr[0])

		emit_signal("init_stage_num", 3)

		var vmaps: Array = []

		var vmap_search_folders = [user_vmap_dir]
		err = file.open(Globals.p("user://vmap_folders.txt"), File.READ)
		if err == OK:
			var txt = file.get_as_text()
			var list = txt.split("\n", false)
			vmap_search_folders.append_array(list)

		emit_signal("init_stage_reached", "Register content 4/5\nImport Vulnus maps\nLocating files")
		yield(get_tree(), "idle_frame")

		Globals.get_files_recursive(vmap_search_folders, 6, "", "meta.json", 70)
		vmaps = yield(Globals, "recurse_result").folders

		for i in range(vmaps.size()):
			if (OS.get_ticks_msec() - lt) >= load_target_frame_time * 1000:
				lt = OS.get_ticks_msec()
				emit_signal("init_stage_reached", "Register content 4/5\nImport Vulnus maps\n%.0f%%" % (
					100 * (float(i) / float(vmaps.size()))
				))
				yield(get_tree(), "idle_frame")

			registry_song.add_vulnus_map(vmaps[i])


		emit_signal("init_stage_reached", "Register content 5/5\nLoad online maps")
		yield(get_tree(), "idle_frame")

		if last_search_incl_online:
			# Online maps from the last run's saved database load right away; the
			# download then checks for new maps in the background (only the very
			# first launch, with nothing saved yet, waits for it).
			_online_maps_fetched = true
			Online.import_budget_usec = 100000 # loading screen: import quickly
			var had_cache = yield(Online.load_cached_db_maps(), "completed")
			Online.import_budget_usec = 4000
			Online.load_db_maps()
			if not had_cache:
				yield(Online, "db_maps_done")

		# Cover thumbnails are cached on disk and load on demand (see
		# Song.get_cover_thumb); missing ones are built in the background.
		_start_thumb_builder()

		# Star ratings: cached ones are applied now; new/changed maps are
		# rated in the background once the menu is open.
		emit_signal("init_stage_reached", "Loading star ratings")
		yield(get_tree(), "idle_frame")
		if _star_thread != null and _star_thread.is_active():
			# Reload Content while the background rater is still going: stop it
			# (it stops after its current map) before its cache is replaced.
			_star_quit = true
			_star_thread.wait_to_finish()
			_star_thread = null
			_star_quit = _quitting
		_star_cache = _load_star_cache()
		var f_cur := File.new()
		if f_cur.open(Globals.p(STAR_CURRENT_FILE), File.READ) == OK:
			# The game closed while rating this map last time; skip it.
			var bad_id := f_cur.get_as_text().strip_edges()
			f_cur.close()
			var bad_song = registry_song.get_item(bad_id) if registry_song.idx_id.has(bad_id) else null
			if bad_song:
				print("[stars] skipping map that failed last time: ", bad_id)
				_star_cache[bad_id] = [-2.0, _star_cache_key(bad_song)]
			Directory.new().remove(Globals.p(STAR_CURRENT_FILE))
		if f_cur.open(Globals.p(STAR_CLICK_FILE), File.READ) == OK:
			# The game closed while rating a map you clicked; never rate it again.
			var bad_click := f_cur.get_as_text().strip_edges()
			f_cur.close()
			var bad_click_song = registry_song.get_item(bad_click) if registry_song.idx_id.has(bad_click) else null
			if bad_click_song:
				print("[stars] skipping clicked map that failed last time: ", bad_click)
				_star_cache[bad_click] = [-2.0, _star_cache_key(bad_click_song)]
			Directory.new().remove(Globals.p(STAR_CLICK_FILE))
		var star_songs: Array = []
		var star_slice := OS.get_ticks_msec()
		for song in registry_song.get_items():
			if OS.get_ticks_msec() - star_slice > 15:
				yield(get_tree(), "idle_frame")
				star_slice = OS.get_ticks_msec()
			if song.is_online:
				continue
			var key := _star_cache_key(song)
			var cached = _star_cache.get(String(song.id))
			if cached is Array and cached.size() == 2 and String(cached[1]) == key:
				song._star_rating = float(cached[0])
			else:
				star_songs.append(song)
		if star_songs.size() > 0 and (_star_thread == null or not _star_thread.is_active()):
			_star_progress = 0
			_star_total = star_songs.size()
			_star_done = false
			_star_thread = Thread.new()
			if not OS.can_use_threads() or _star_thread.start(self, "_star_rating_worker", star_songs, Thread.PRIORITY_LOW) != OK:
				_star_thread = null
				_star_done = true

	emit_signal("init_stage_num", 4)


	emit_signal("init_stage_reached", "Init default assets")
	yield(get_tree(), "idle_frame")

	emit_signal("init_stage_reached", "Init default assets 1/6")
	if lp: yield(get_tree(), "idle_frame")
	selected_colorset = registry_colorset.get_item("ssp_cottoncandy")
	selected_space = registry_world.get_item("ssp_space_tunnel")
	selected_mesh = registry_mesh.get_item("ssp_rounded")
	selected_hit_sound = registry_hit_sound.get_item("default")
	selected_miss_sound = registry_miss_sound.get_item("default")
	selected_hit_effect = registry_effect.get_item("ssp_ripple")
	selected_miss_effect = registry_effect.get_item("ssp_miss")
	selected_border = registry_border.get_item("default")

	assert(selected_colorset)
	assert(selected_space)
	assert(selected_mesh)

	emit_signal("init_stage_reached", "Init default assets 2/6")
	if lp: yield(get_tree(), "idle_frame")
	def_miss_snd = load("res://assets/sfx/miss.wav")

	emit_signal("init_stage_reached", "Init default assets 3/6")
	if lp: yield(get_tree(), "idle_frame")
	def_hit_snd = load("res://assets/sfx/hit.wav")

	emit_signal("init_stage_reached", "Init default assets 4/6")
	if lp: yield(get_tree(), "idle_frame")
	def_fail_snd = load("res://assets/sfx/fail.wav")

	emit_signal("init_stage_reached", "Init default assets 5/6")
	if lp: yield(get_tree(), "idle_frame")
	def_pb_snd = load("res://assets/sfx/new_best.wav")
	normal_pb_sound = def_pb_snd

	emit_signal("init_stage_reached", "Init default assets 6/6")
	if lp: yield(get_tree(), "idle_frame")
	def_menu_bgm = null # (the menu songs are downloaded: MenuMusic.gd)
	load("res://scripts/MenuMusic.gd").get_or_start() # (starts fetching them)

	emit_signal("init_stage_reached", "Check Banned")
	yield(get_tree(), "idle_frame")
	print(cid)

	emit_signal("init_stage_reached", "Read user settings")
	yield(get_tree(), "idle_frame")
	var settings_before: Dictionary = _settings_snapshot(get_startup_settings_path())
	var result = load_saved_settings(get_startup_settings_path())
	if typeof(result) != TYPE_INT:
		# load_saved_settings stopped on an error part-way (null): keep the
		# settings read so far instead of getting stuck on this screen, and
		# take the ones it didn't get to straight from the file
		_settings_rescue(settings_before)
		result = 0
	if result != 0:
		errornum = result
		# (nothing may be saved over a file that couldn't be read: _settings_read stays off)
		get_tree().change_scene("res://scenes/errors/settings.tscn")
		return
	_settings_read = true
	if _staff_early != null:
		# (the server answered before the settings were read: its word counts)
		var st: bool = bool(_staff_early)
		_staff_early = null
		_set_is_staff(st)
	call_deferred("apply_mobile_tuning")
	call_deferred("_vr_settings_ready") # (VR running since the start, Meta Quest: its settings go on now)
	call_deferred("apply_render_res") # (also with no settings file yet: a Mac's Retina screen starts on Auto)
	if OS.has_feature("JavaScript") and get_viewport():
		# the browser: no anti-aliasing (WebGL's multisampling costs a lot there,
		# and the canvas is already scaled up smoothly by the page)
		get_viewport().msaa = Viewport.MSAA_DISABLED
	if intel_mac() and not vr and not max_fps_mode:
		call_deferred("apply_max_fps_mode") # (no anti-aliasing or HDR buffers there: see intel_mac)
	if not has_meta("display_trailed"):
		# (for reports of a slow game: what it is drawn on)
		set_meta("display_trailed", true)
		if OS.has_feature("OSX"):
			trail("mac: %s, %s" % [String(OS.call("get_processor_name")) if OS.has_method("get_processor_name") else "processor not named", "the lighter picture for Intel Macs" if intel_mac() else "the full picture"])
		var win0: Vector2 = OS.get_window_size()
		var scr0: Vector2 = OS.get_screen_size()
		trail("display: window %d x %d on a %d x %d screen (scale %s), graphics: %s" % [int(win0.x), int(win0.y), int(scr0.x), int(scr0.y), str(OS.get_screen_scale()), VisualServer.get_video_adapter_name()])
	load("res://scripts/game/SoundSpaceMode.gd").recover()
	load("res://scripts/SpectateSettings.gd").recover() # closed while watching with someone's settings


	if not hlm_converted:
		parallax *= (0.35 / 0.25)
		ui_parallax *= (0.35 / 0.25)
		grid_parallax *= (0.35 / 0.25)
		hlm_converted = true
		save_settings()


	emit_signal("init_stage_reached", "Load custom assets")
	yield(get_tree(), "idle_frame")

	emit_signal("init_stage_reached", "Load asset replacement 1/5\nmiss")
	if lp: yield(get_tree(), "idle_frame")
	emit_signal("init_stage_reached", "Load asset replacement 2/5\nhit")
	if lp: yield(get_tree(), "idle_frame")
	refresh_active_sound_streams()

	emit_signal("init_stage_reached", "Load asset replacement 3/5\nfail")
	if lp: yield(get_tree(), "idle_frame")
	fail_snd = get_stream_with_default("user://fail", def_fail_snd)

	emit_signal("init_stage_reached", "Load asset replacement 4/5\nnew_best")
	if lp: yield(get_tree(), "idle_frame")
	pb_snd = get_stream_with_default("user://new_best", def_pb_snd)

	emit_signal("init_stage_reached", "Load asset replacement 5/5\nmenu")
	if lp: yield(get_tree(), "idle_frame")
	menu_bgm = get_stream_with_default("user://menu", def_menu_bgm)

	fail_asp.stream = fail_snd
	Globals.error_sound = miss_snd


	if not first_init_done:

		emit_signal("init_stage_reached", "Read favorite songs")
		yield(get_tree(), "idle_frame")
		if file.file_exists(Globals.p("user://favorites.txt")):
			file.open(Globals.p("user://favorites.txt"), File.READ)
			var txt = file.get_as_text()
			file.close()
			favorite_songs = txt.split("\n", false)

	dir.change_dir("res://")
	first_init_done = true
	do_archive_convert = false

	var alert_snd_played: bool = false
	# the website's game view of a replay: none of the first-start questions,
	# no menu music (only the replay's)
	if load("res://scripts/WebReplay.gd").wanted():
		alert = ""
		should_ask_about_replays = false
		play_menu_music = false
		# and light on the browser: the plain VOID world instead of the 3D
		# tunnel, no anti-aliasing or HDR. Vsync stays on: without it the
		# browser's frames came at uneven times (choppy, the cursor jerky).
		var void_world = registry_world.get_item("ssp_void") if registry_world else null
		if void_world:
			selected_space = void_world
		# (oct31-2026-f turned Max FPS mode on here, and the browser may have
		# kept it in its settings)
		max_fps_mode = false
		OS.vsync_enabled = true
		Engine.target_fps = 0 # (the browser paces the frames to the screen)
		call_deferred("_web_replay_light") # (after a saved setting's own deferred apply)
	if alert != "" and vr and not is_instance_valid(vr_menu):
		# (VR without its menu yet: a box on the flat window that nobody could
		# see or press, and loading waited for it for ever. On the VR menu.)
		_alert_on_vr_menu(alert)
		alert = ""
	if alert != "":
		emit_signal("init_stage_reached", "Alert prompt")
		if not alert_snd_played: Globals.confirm_prompt.s_alert.play()
		alert_snd_played = true
		Globals.confirm_prompt.open(alert, "Alert", [{text = "OK", wait = 2}])
		yield(Globals.confirm_prompt, "option_selected")
		Globals.confirm_prompt.s_next.play()
		Globals.confirm_prompt.close()
		yield(Globals.confirm_prompt, "done_closing")
	if should_ask_about_replays and not OS.has_feature("Android"):
		emit_signal("init_stage_reached", "Setup")
		if not alert_snd_played: Globals.confirm_prompt.s_alert.play()
		alert_snd_played = true
		record_replays = true
		record_limit = 0

		save_settings()
		Globals.confirm_prompt.s_next.play()
		Globals.confirm_prompt.close()
		yield(Globals.confirm_prompt, "done_closing")
	if _map_registry_thread:
		emit_signal("init_stage_reached", "Register content\nFinishing map import")
		_map_registry_thread.wait_to_finish()

	is_init = false
	init_running = false
	check_for_update_log()
	emit_signal("init_stage_reached", "Waiting for menu", true)
