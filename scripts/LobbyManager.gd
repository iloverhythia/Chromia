extends Node

signal lobby_created(code)
signal casino_update(msg) # (the casino window: CasinoWindow.gd)
signal perms_changed() # (what your staff permissions allow changed: the admin tools)
signal lobby_joined(code)
signal lobby_closed()
signal lobby_state_changed()
signal game_started()
signal lobby_error(reason)
signal skip_triggered(target_ms)
signal live_state_received(peer_id, x, y, combo, combo_level, score, hits, misses, total_notes, energy_pct, lvl_progress_pct, chart_ms)
signal player_failed(peer_id)
signal player_settings_received(peer_id)
signal player_missing_map(peer_id)
signal map_download_started(song_id)
signal map_download_progress(song_id, bytes_received, total_bytes)
signal map_upload_progress(song_id, bytes_sent, total_bytes)
signal map_download_complete(song_id)
signal round_ended
signal all_players_loaded()
signal chat_message_received(peer_id, name, text, ts)
signal global_chat_message_received(client_id, name, text, ts)
signal announcement_received(text, from_name, ts)
signal public_lobbies_received(lobbies)
signal ranker_status_received(is_ranker)
signal map_rank_info_received(song_id, ranked, xp, content_hash)
signal my_map_stats_received(song_id, has_passed, best_xp, best_sp)
signal set_map_rank_result(ok, song_id, xp)
signal map_publish_status_received(song_id, published)
signal map_publish_progress(song_id, bytes_sent, total_bytes)
signal map_publish_complete(song_id)
signal ranked_maps_received(song_ids)
signal motd_changed() # Map of the Day: motd_song_id, motd_name, motd_completed, motd_count
signal admin_motd_result(ok, reason)
signal motd_list_received(op, ok, error, song_name, list) # the list of Maps of the Day to come (MotdList.gd)
signal advent_changed() # the Christmas maps: advent (the 25 days, which are open, which you've done)
signal advent_pick_result(ok, error, song_name) # (breck's changes to the days: AdventWindow.gd)
# the Spectate tab
signal online_players_received(list, you)
signal cards_received(cards, chosen) # (Inventory & Misc > Cards: scripts/ui/CardsMenu.gd)
signal frames_received(frames, chosen) # (Inventory & Misc > Frames: scripts/ui/FramesMenu.gd)
signal frame_message(text, refresh)
signal my_frame_changed(frame) # (the frame you picked: {id, name, style, color, color2} or null)
signal card_message(text, refresh)
signal code_result(ok, text, cards) # (Inventory & Misc > Codes: scripts/ui/menu/InventoryPage.gd)
signal spectate_denied(reason)
signal coop_received(peer_id, hits, misses) # co-op: the notes your partner hit and missed
signal coop_partner_pts(peer_id, pts) # co-op: your partner's cursor (ms, x, y, ms, x, y...)
signal watch_ended(text)
signal presence_support_changed(supported)
signal watchers_changed(count, names)
# map editor collab (scripts/editor/ssqe/SSQECollab.gd): every collab_* message from the server
signal collab_event(msg)
signal vdeafen_event(msg) # auto deafen's answers (game/AutoDeafen.gd, the server's voicedeafen.js)
signal dungeon_event(msg) # (the secret's other players: scripts/siamese/SdNet.gd)
signal steal_event(msg) # (Steal a Map: scripts/stealmap/SmGame.gd)
# banned from chat (the server says so on connect and when it changes): chat boxes go grey (ChatBan.gd)
signal chat_ban_changed(banned)
var chat_banned := false
# when a chat ban with an end runs out (OS.get_ticks_msec(); 0: no end, or not
# banned): the server says how long is left, the chat boxes show it
var chat_ban_end_ticks := 0
var _chat_ban_refresh: Timer = null
signal unpublished_ranked_maps_received(song_ids)

var _live_state_cache: Dictionary = {}

const CHAT_HISTORY_MAX: int = 200
var lobby_chat_history: Array = []
var global_chat_history: Array = []

const SERVER_URL: String = "wss://chromia.lol/savia-ws"
const LIVE_STATE_SEND_INTERVAL: float = 0.033 # (about 30 updates a second, each with every frame's position since the last)
const SPECTATE_DELAY_SEC: float = 3.0

var _announcement_canvas: CanvasLayer
var _announcement_bar: PanelContainer
var _announcement_label: Label
var _announcement_fade_timer: float = 0.0
const ANNOUNCEMENT_DISPLAY_SEC: float = 8.0
var _pending_announcement: Dictionary = {}
var _was_in_map: bool = false

var is_host: bool = false
var lobby_active: bool = false
var lobby_code: String = ""
var player_name: String = "Player"
var collab_supported := false # the server can relay the map editor's collab (server_hello)
var collab_maps_supported := false # the server keeps shared maps (collabmaps.js; server_hello)
var replay_vr_supported := false # the server takes replays with VR head / hands (server_hello)
var replay_vr_hand_supported := false # ... and which hands they had (Replay.gd "CVRH")
var local_peer_id: int = -1

var lobby_state: Dictionary = {
	"song_id": "",
	"song_name": "",
	"started": false,
	"host_name": "",
	"mods": {}
}
var players: Array = []

var _client: WebSocketClient = WebSocketClient.new()
var _connecting_intent: String = ""
var _pending_name: String = ""
var _pending_code: String = ""
var _pending_is_public: bool = true
var _pending_send_after_connect: Array = []

const _SETTINGS_PATH: String = "user://settings.cfg"
var _admin_key: String = ""

# Staff permissions (the server's src/perms.js), from the Discord account
# linked to your player: "view", "chat", "bans", "profiles", "ranking",
# "announce", ... The admin tools show when there's any; the server checks
# each action again. (The old admin key isn't used any more.)
var my_perms: Array = []
var game_admin := false # (Siamese Dungeon's cheats without being staff: the server's players.js gameAdmin)
func has_perm(p: String) -> bool:
	return my_perms.has(p)

func has_admin_key() -> bool: # (the old name: "may use the admin tools")
	return not my_perms.empty()

func _set_perms(v):
	var list := []
	if v is Array:
		for p in v:
			list.append(String(p))
	list.sort()
	if list == my_perms:
		return
	my_perms = list
	emit_signal("perms_changed")

func set_admin_key(key: String):
	_admin_key = key
	var config = ConfigFile.new()
	config.load(_SETTINGS_PATH)
	config.set_value("admin", "key", key)
	config.save(_SETTINGS_PATH)

const _MAP_CHUNK_SIZE: int = 64 * 1024

var _map_upload_active: bool = false
var _map_upload_song_id: String = ""
var _map_upload_pos: int = 0 # (bytes of the file sent)
# (the map is read and sent a piece at a time: reading a whole map and making
# it text in one go, for someone who started watching, stuttered the game of
# whoever was playing it)
var _map_upload_file: File = null
var _map_upload_size: int = 0
var _map_upload_chunk: String = "" # (the piece waiting to go, kept until it has)
const _MAP_UPLOAD_RAW: int = 48 * 1024 # (64 KB as text: a multiple of 3, so the pieces join up)

var _map_publish_active: bool = false
var _map_publish_song_id: String = ""
var _map_publish_b64: String = ""
var _map_publish_pos: int = 0
var _map_publish_last_progress_msec: int = 0

var _map_download_song_id: String = ""
var _map_download_chunks: Array = []
var _map_download_total_bytes: int = 0
var _map_download_chars_received: int = 0
# A map the player doesn't share (watch_only): kept in a hidden temporary folder
# for the watch, out of your maps folder, and deleted when the watch ends (and
# at the next start, after a crash). [[song id, file]]
const WATCH_ONLY_DIR := "user://.watch_only"
var _map_download_watch_only := false
var _watch_only_maps := []

func _ready():
	_clear_watch_only_dir()
	add_child(load("res://scripts/ui/Rngdle.gd").new()) # (a secret)
	_client.connect("connection_established", self, "_on_connected")
	_client.connect("connection_closed", self, "_on_closed")
	_client.connect("connection_error", self, "_on_conn_error")
	_client.connect("data_received", self, "_on_data")
	Rhythia.connect("mods_changed", self, "_on_local_mods_changed")
	Rhythia.connect("offline_mode_changed", self, "_on_offline_mode_changed")
	set_process(true)
	# a chat ban's time left, shown in the chat boxes: brought up to date every 20 s
	_chat_ban_refresh = Timer.new()
	_chat_ban_refresh.wait_time = 20.0
	_chat_ban_refresh.pause_mode = Node.PAUSE_MODE_PROCESS
	add_child(_chat_ban_refresh)
	_chat_ban_refresh.connect("timeout", self, "_on_chat_ban_refresh")
	_chat_ban_refresh.start()
	# the connection keeps answering the server's pings while the game is
	# paused (a playtest's pause menu, a song loading): the server dropped a
	# connection that went quiet for 30-60 s, which ended mapping together
	var poller := Node.new()
	poller.name = "PausedPoll"
	poller.pause_mode = PAUSE_MODE_PROCESS
	poller.set_script(_PausedPoll)
	add_child(poller)

	var config = ConfigFile.new()
	if config.load(_SETTINGS_PATH) == OK:
		player_name = config.get_value("multiplayer", "player_name", player_name)
		_admin_key = config.get_value("admin", "key", "")

func _save_player_name():
	var config = ConfigFile.new()
	config.load(_SETTINGS_PATH)
	config.set_value("multiplayer", "player_name", player_name)
	config.save(_SETTINGS_PATH)

const _PausedPoll = preload("res://scripts/LobbyPausedPoll.gd")

# (while paused: LobbyPausedPoll.gd)
func poll_while_paused():
	if _client.get_connection_status() != NetworkedMultiplayerPeer.CONNECTION_DISCONNECTED:
		_client.poll()

func _process(_delta):
	if _client.get_connection_status() != NetworkedMultiplayerPeer.CONNECTION_DISCONNECTED:
		_client.poll()
	_process_map_upload_step()
	_process_map_publish_step()
	_presence_tick(_delta)
	_offline_tick(_delta)
	_chat_wait(_delta)

	_update_stop_bar()
	if _announcement_fade_timer > 0:
		_announcement_fade_timer -= _delta
		_announcement_bar.modulate.a = clamp(_announcement_fade_timer, 0.0, 1.0)
		# slides down from above the screen (eased) when it appears
		_announcement_slide = min(1.0, _announcement_slide + _delta / 0.35)
		var ease_t: float = 1.0 - pow(1.0 - _announcement_slide, 3)
		_announcement_bar.margin_top = lerp(-90.0, 18.0, ease_t)
		if _announcement_fade_timer <= 0:
			_announcement_canvas.visible = false

	if Rhythia.in_map and not _was_in_map and _online_subscribed and _solo_song():
		_drop_online_list()
	if _was_in_map and not Rhythia.in_map and not _pending_announcement.empty():
		_show_announcement_banner(_pending_announcement.text, _pending_announcement.from_name)
		_pending_announcement = {}
	_was_in_map = Rhythia.in_map

# The announcement banner: a dark card at the top in the Spectate window's
# look (its colours, and its Lato Black title font for the message), with who
# sent it in small accent letters. It slides down, stays, then fades.
const ANNOUNCE_ACCENT := Color(1, 0.756863, 0.960784)
var _announcement_from: Label = null
var _announcement_slide: float = 1.0

static func _announce_font(path: String, size: int) -> DynamicFont:
	var f := DynamicFont.new()
	f.font_data = load(path)
	f.size = size
	f.use_filter = true
	f.add_fallback(load("res://assets/font/Noto_Sans_JP/NotoSansJP-Medium.otf"))
	return f

func _build_announcement_banner():
	_announcement_canvas = CanvasLayer.new()
	_announcement_canvas.layer = 150
	_announcement_canvas.pause_mode = PAUSE_MODE_PROCESS
	_announcement_canvas.visible = false
	add_child(_announcement_canvas)

	_announcement_bar = PanelContainer.new()
	_announcement_bar.pause_mode = PAUSE_MODE_PROCESS
	_announcement_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_announcement_bar.anchor_left = 0.5
	_announcement_bar.anchor_right = 0.5
	_announcement_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.075, 0.068, 0.1, 0.96)
	style.border_color = Color(ANNOUNCE_ACCENT.r, ANNOUNCE_ACCENT.g, ANNOUNCE_ACCENT.b, 0.45)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.shadow_color = Color(0, 0, 0, 0.45)
	style.shadow_size = 12
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 12
	style.content_margin_bottom = 14
	_announcement_bar.add_stylebox_override("panel", style)
	_announcement_canvas.add_child(_announcement_bar)

	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_constant_override("separation", 4)
	_announcement_bar.add_child(v)
	_announcement_from = Label.new()
	_announcement_from.align = Label.ALIGN_CENTER
	_announcement_from.add_font_override("font", _announce_font("res://assets/font/Lato/Lato-Bold.ttf", 13))
	_announcement_from.add_color_override("font_color", ANNOUNCE_ACCENT)
	v.add_child(_announcement_from)
	_announcement_label = Label.new()
	_announcement_label.align = Label.ALIGN_CENTER
	_announcement_label.autowrap = true
	_announcement_label.add_font_override("font", _announce_font("res://assets/font/Lato/Lato-Black.ttf", 22))
	_announcement_label.add_color_override("font_color", Color(0.898039, 0.94902, 1, 1))
	v.add_child(_announcement_label)

func _show_announcement_banner(text: String, from_name: String):
	if not is_instance_valid(_announcement_canvas):
		_build_announcement_banner()
	_announcement_from.text = ("ANNOUNCEMENT  ·  %s" % from_name.to_upper()) if from_name != "" else "ANNOUNCEMENT"
	_announcement_label.text = text
	# as wide as the message needs, at most most of the screen
	var screen: Vector2 = get_viewport().get_visible_rect().size
	var width: float = clamp(_announcement_label.get_font("font").get_string_size(text).x + 44.0, 320.0, min(820.0, screen.x - 40.0))
	_announcement_bar.rect_min_size = Vector2(width, 0)
	_announcement_bar.margin_left = -width / 2.0
	_announcement_bar.margin_right = width / 2.0
	_announcement_canvas.visible = true
	_announcement_bar.modulate.a = 1.0
	_announcement_slide = 0.0
	_announcement_fade_timer = ANNOUNCEMENT_DISPLAY_SEC


# Offline Mode (Savia.gd offline_mode): no lobbies, chat, invites or watching
const OFFLINE_TEXT := "Offline Mode is on. Turn it off in Settings > Online to play with others."
func _offline_says(title: String) -> bool:
	if not Rhythia.offline_mode:
		return false
	Globals.notify(Globals.NOTIFY_WARN, OFFLINE_TEXT, title)
	return true

# Turned on: out of your lobby and whatever you're watching, and the server
# hears it now (you go offline for everyone). Off: the same, the other way.
func _on_offline_mode_changed():
	if Rhythia.offline_mode:
		follow_number = -1 # (no following either)
		if watch_mode:
			end_watch("Offline Mode is on.")
		if lobby_active:
			close_lobby() # (tells the server you left)
		invites.clear()
		emit_signal("invites_changed")
	_send_presence(true)
	emit_signal("blocked_changed") # (the chat boxes draw again: hidden, or back with what came in)
	emit_signal("social_changed")

func create_lobby(name: String = "Host", is_public: bool = true, coop: bool = false, coop_mode: String = "any") -> bool:
	if Rhythia.offline_mode:
		emit_signal("lobby_error", OFFLINE_TEXT)
		return false
	close_lobby()
	player_name = name
	_pending_name = name
	_pending_is_public = is_public
	_pending_coop = coop
	_pending_coop_mode = coop_mode
	_connecting_intent = "create"
	return _connect_or_send_intent()

func join_lobby(code: String, name: String) -> bool:
	if Rhythia.offline_mode:
		emit_signal("lobby_error", OFFLINE_TEXT)
		return false
	close_lobby()
	player_name = name
	_pending_name = name
	_pending_code = code
	_connecting_intent = "join"
	return _connect_or_send_intent()

func _ensure_connected_then_send(payload: Dictionary):
	if _client.get_connection_status() == NetworkedMultiplayerPeer.CONNECTION_CONNECTED:
		_send(payload)
		return
	_pending_send_after_connect.append(payload)
	# While the server can't be reached, keep only the newest requests
	# instead of piling up one per click.
	if _pending_send_after_connect.size() > 32:
		_pending_send_after_connect = _pending_send_after_connect.slice(_pending_send_after_connect.size() - 32, _pending_send_after_connect.size() - 1)
	if _client.get_connection_status() == NetworkedMultiplayerPeer.CONNECTION_DISCONNECTED:
		_connecting_intent = "generic"
		_connect_socket()

func list_public_lobbies():
	_ensure_connected_then_send({"type": "list_public_lobbies"})

func unsubscribe_public_lobbies():
	if _client.get_connection_status() == NetworkedMultiplayerPeer.CONNECTION_CONNECTED:
		_send({"type": "unsubscribe_public_lobbies"})

func send_chat_message(text: String):
	text = text.strip_edges()
	if text == "" or not lobby_active or Rhythia.offline_mode:
		return
	_send({"type": "chat_message", "text": text.substr(0, 300)})

# the map editor's collab: to the server (collab_invite / collab_reply / collab_send / collab_leave)
func collab_send(payload: Dictionary):
	if String(payload.get("type", "")) in ["collab_invite", "cmap_invite", "cmap_open", "cmap_new"] and _offline_says("Collab"):
		return
	payload["client_id"] = Rhythia.cid
	_ensure_connected_then_send(payload)

# auto deafen (game/AutoDeafen.gd): vdeafen_config / vdeafen_token / vdeafen_bot
func vdeafen_send(payload: Dictionary):
	payload["client_id"] = Rhythia.cid
	_ensure_connected_then_send(payload)

# Siamese Dungeon's other players (SdNet.gd). first: the message that walks
# you in, which may have to make the connection; the rest only go out on one.
func dungeon_send(payload: Dictionary, first: bool = false):
	if Rhythia.offline_mode:
		return
	if first:
		payload["client_id"] = Rhythia.cid
		_ensure_connected_then_send(payload)
	elif _connected():
		_send(payload)

func send_global_chat_message(text: String):
	text = text.strip_edges()
	if text == "" or _offline_says("Chat"):
		return
	_ensure_connected_then_send({"type": "global_chat_message", "text": text.substr(0, 300), "client_id": Rhythia.cid, "name": player_name})

# --- cards (Inventory & Misc > Cards, scripts/ui/CardsMenu.gd) --------------------------
func get_cards():
	_ensure_connected_then_send({"type": "get_cards", "client_id": Rhythia.cid})

func set_card(id: String):
	_ensure_connected_then_send({"type": "set_card", "id": id, "client_id": Rhythia.cid})

# --- the casino window (scripts/ui/CasinoWindow.gd): the Discord casino's chips and
# games (savia_web casino.js gameApi). op: state, daily, bet, play, step, give, top, help,
# profile, achievements, badge, items, buy, use, weekly, cashback, duels, duel, duel_answer, duel_pick
func casino_send(op: String, payload: Dictionary = {}):
	var m := {"type": "casino", "op": op, "client_id": Rhythia.cid}
	for k in payload:
		m[k] = payload[k]
	_ensure_connected_then_send(m)

func redeem_card_code(code: String):
	_ensure_connected_then_send({"type": "redeem_card_code", "code": code.substr(0, 64), "client_id": Rhythia.cid})

# --- frames (Inventory & Misc > Frames, scripts/ui/FramesMenu.gd): the frame round your picture
func get_frames():
	_ensure_connected_then_send({"type": "get_frames", "client_id": Rhythia.cid})

func set_frame(id: String):
	_ensure_connected_then_send({"type": "set_frame", "id": id, "client_id": Rhythia.cid})

# --- lobby invites ---------------------------------------------------------------
# Invite someone online into your lobby (the Spectate window's player menu, or
# the lobby's Invite players button); they're asked if they want to join.
# Settings > Online > Allow Lobby Invites turns getting them off.
# Invites you got wait in `invites` (newest first, a few minutes each): a small
# notice in the bottom right says who invited you (InviteToast.gd), the
# Online tab gets a dot and its page lists them with Join / Decline.
signal invites_changed
const INVITE_KEEP_MS := 5 * 60 * 1000
var invites := [] # {code, from_name, lobby_size, song_name, at}

func invite_player(number: int):
	if _offline_says("Lobby invite"):
		return
	if not lobby_active or watch_mode:
		Globals.notify(Globals.NOTIFY_WARN, "Make or join a lobby first (Online).", "Lobby invite")
		return
	_ensure_connected_then_send({"type": "invite_to_lobby", "number": number, "client_id": Rhythia.cid})

func _on_lobby_invite(msg: Dictionary):
	if Rhythia.get("allow_lobby_invites") == false or Rhythia.offline_mode:
		return
	var code := Globals.s(msg.get("code", ""))
	if code == "" or (lobby_active and lobby_code == code):
		return
	var inv := {
		"code": code,
		"from_name": Globals.s(msg.get("from_name", "Someone")),
		"lobby_size": int(msg.get("lobby_size", 1)),
		"song_name": Globals.s(msg.get("song_name", "")),
		"at": OS.get_ticks_msec(),
	}
	_drop_invite(code, false)
	invites.push_front(inv)
	if invites.size() > 5:
		invites.resize(5)
	emit_signal("invites_changed")
	load("res://scripts/ui/InviteToast.gd").show_invite(inv)

# the invites still worth showing (old ones go)
func current_invites() -> Array:
	var now := OS.get_ticks_msec()
	var keep := []
	for inv in invites:
		if now - int(inv.at) < INVITE_KEEP_MS and not (lobby_active and lobby_code == String(inv.code)):
			keep.append(inv)
	if keep.size() != invites.size():
		invites = keep
		call_deferred("emit_signal", "invites_changed")
	return invites

func accept_invite(code: String):
	_drop_invite(code)
	if Rhythia.in_map:
		return
	join_lobby(code, _presence_name())

func _drop_invite(code: String, tell := true):
	for i in range(invites.size() - 1, -1, -1):
		if String(invites[i].code) == code:
			invites.remove(i)
	if tell:
		emit_signal("invites_changed")

# (the menu calls this when it opens after a song: the invites are waiting on
# the Online tab now, nothing to ask)
func ask_pending_invite():
	current_invites()

# (the lobby map picker, LobbyMapPicker.gd: an online map was downloaded and
# selected, now it's the lobby's map)
func _lobby_song_from_picker(selected, wanted):
	if selected == wanted and lobby_active and is_host:
		set_lobby_song(wanted)
		push_current_mods()

func check_ranker_status():
	if Rhythia.cid == "":
		return
	_ensure_connected_then_send({"type": "check_ranker_status", "client_id": Rhythia.cid})

func set_map_rank(song_id: String, song_name: String, xp: int, content_hash: String):
	if Rhythia.cid == "" or song_id == "":
		return
	_ensure_connected_then_send({"type": "set_map_rank", "client_id": Rhythia.cid, "song_id": song_id, "song_name": song_name, "xp": xp, "content_hash": content_hash})

func get_map_rank(song_id: String):
	if song_id == "":
		return
	_ensure_connected_then_send({"type": "get_map_rank", "song_id": song_id})

func get_my_map_stats(song_id: String):
	if song_id == "" or Rhythia.cid == "":
		return
	_ensure_connected_then_send({"type": "get_my_map_stats", "client_id": Rhythia.cid, "song_id": song_id})

func list_ranked_maps():
	_ensure_connected_then_send({"type": "list_ranked_maps"})

# ---- Map of the Day (savia_web src/motd.js): one ranked map a day
var motd_song_id: String = "" # (the server's key for it: v3MapList.canon_key)
var motd_name: String = ""
var motd_day: String = ""
var motd_completed: bool = false # (you passed it today)
var motd_count: int = 0 # days' maps you've completed

func get_motd():
	_ensure_connected_then_send({"type": "get_motd", "client_id": Rhythia.cid})

# admins: today's map of the day (ranked with xp first, if it isn't yet)
func admin_set_motd(song_id: String, song_name: String, xp: int, content_hash: String):
	if not has_admin_key() or song_id == "":
		return
	var m := {"type": "admin_set_motd", "admin_key": _admin_key, "song_id": song_id, "song_name": song_name.substr(0, 200), "content_hash": content_hash}
	if xp > 0:
		m["xp"] = xp
	_ensure_connected_then_send(m)

# staff with the ranking permission: the list of maps of the day to come. {}
# asks for it; a change: {op = "add" / "remove" / "move" / "sort", ...}. The
# answer (motd_list_received) has the list as it is then.
func motd_list_op(change: Dictionary):
	if not has_perm("ranking"):
		return
	var m := change.duplicate()
	m["type"] = "admin_motd_list"
	_ensure_connected_then_send(m)

# ---- The Christmas maps (savia_web src/advent.js): December's 25 maps, one a day.
# advent: the server's view: on, today, total, days [{day, unlocked, picked, song_id,
# song_name, done, unlocks_at}], done, complete, can_pick. Empty until the server says.
var advent: Dictionary = {}
var _advent_days: Dictionary = {} # an open day's map (the server's key) -> its day
var _advent_told := false

func get_advent():
	_ensure_connected_then_send({"type": "get_advent"}) # (no client_id: see auth_ok)

func advent_on() -> bool:
	return bool(advent.get("on", false))

# the Christmas difficulty is in the menu: while the maps are on (nothing of it before)
func advent_shown() -> bool:
	return bool(advent.get("on", false))

# The test server only (savia_web advent.js testOp), for the pickers: {op = "day", day}
# pretends it is that day of December (0: pretending off), {op = "done", day} marks a day
# done for you (day "all": every day), {op = "reset"} starts your days over.
func advent_test(change: Dictionary):
	var m := change.duplicate()
	m["type"] = "advent_test"
	_ensure_connected_then_send(m)

# the day (1..25) a map is the Christmas map of, once that day is open; 0: not one
func advent_day_of(song_id: String) -> int:
	if _advent_days.empty():
		return 0
	return int(_advent_days.get(load("res://scripts/ui/menu/buttons/v3MapList.gd").canon_key(song_id), 0))

# when a day opens, in this computer's own time: "30 Nov, 10:00 PM" ("" when the server
# hasn't said). The server opens each day at 10 PM Central the evening before its date.
const _MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
func advent_opens(day: int) -> String:
	for d in advent.get("days", []):
		if d is Dictionary and int(d.get("day", 0)) == day and float(d.get("unlocks_at", 0)) > 0:
			var unix: int = int(float(d.unlocks_at) / 1000.0) + int(OS.get_time_zone_info().bias) * 60
			var t: Dictionary = OS.get_datetime_from_unix_time(unix)
			var h: int = int(t.hour)
			return "%d %s, %d:%02d %s" % [int(t.day), _MONTHS[int(t.month) - 1], 12 if h % 12 == 0 else h % 12, int(t.minute), "AM" if h < 12 else "PM"]
	return ""

func advent_done(day: int) -> bool:
	for d in advent.get("days", []):
		if d is Dictionary and int(d.get("day", 0)) == day:
			return bool(d.get("done", false))
	return false

# breck: {op = "set", day, song_id, song_name, xp, content_hash}, {op = "clear", day}
# or {op = "swap", day, to}. The answer is advent_pick_result, and a new advent for everyone.
func advent_pick(change: Dictionary):
	var m := change.duplicate()
	m["type"] = "advent_pick"
	_ensure_connected_then_send(m)

func is_motd(song_id: String) -> bool:
	return motd_song_id != "" and load("res://scripts/ui/menu/buttons/v3MapList.gd").canon_key(song_id) == motd_song_id

func list_unpublished_ranked_maps():
	_ensure_connected_then_send({"type": "list_unpublished_ranked_maps", "client_id": Rhythia.cid})

# Multiplayer plays with a 55 or 58 ms hit window only. Any other is 55 ms
# while you're in a lobby; yours comes back when you leave it (and the
# settings file keeps yours meanwhile: Savia.save_settings).
const MP_HITWINDOWS := [55.0, 58.0]
func enforce_mp_hitwindow():
	if watch_mode:
		return # (watching someone from the Spectate tab isn't playing)
	var hw := float(Rhythia.hitwindow_ms)
	for ok in MP_HITWINDOWS:
		if is_equal_approx(hw, ok):
			return
	if not Rhythia.has_meta("mp_hitwindow_own"):
		Rhythia.set_meta("mp_hitwindow_own", hw)
	Rhythia.hitwindow_ms = 55.0
	Globals.notify(Globals.NOTIFY_INFO, "Multiplayer uses a 55 or 58 ms hit window, so yours (%d ms) is 55 ms in this lobby. It goes back when you leave." % int(round(hw)), "Hit window")

func restore_mp_hitwindow():
	if not Rhythia.has_meta("mp_hitwindow_own"):
		return
	var own := float(Rhythia.get_meta("mp_hitwindow_own"))
	Rhythia.remove_meta("mp_hitwindow_own")
	# (changed to 58 in the lobby: that's kept)
	if is_equal_approx(float(Rhythia.hitwindow_ms), 55.0):
		Rhythia.hitwindow_ms = own

func close_lobby():
	if _client.get_connection_status() != NetworkedMultiplayerPeer.CONNECTION_DISCONNECTED:
		if lobby_active:
			_send({"type": "leave_lobby"})
		# (servers with the Spectate tab keep the connection: it says you're online)
		if presence_supported != 1:
			_client.disconnect_from_host()
	if watch_mode:
		_finish_watch_locally()

	var was_active = lobby_active
	lobby_active = false
	is_host = false
	lobby_code = ""
	local_peer_id = -1
	players = []
	lobby_spectators = []
	lobby_state = {"song_id": "", "song_name": "", "started": false, "host_name": ""}
	_map_readiness_checked_song_id = ""
	_last_scrolled_song_id = ""
	lobby_chat_history = []
	player_view_settings = {}
	_spectate_load_target = -1
	restore_mp_hitwindow()
	if was_active:
		emit_signal("lobby_closed")

func set_player_name(name: String):
	player_name = name
	_save_player_name()

	if lobby_active:
		var msg = {"type": "set_player_name", "name": name}
		msg.merge(_discord_identity_fields())
		_send(msg)
		var msg2 = {"type": "set_name", "name": name}
		msg2.merge(_discord_identity_fields())
		_send(msg2)

const _SET_SONG_DEBOUNCE_SEC: float = 0.6
var _pending_lobby_song = null
var _set_song_debounce_running: bool = false

func set_lobby_song(song):
	if not lobby_active or not is_host or song == null:
		return
	_pending_lobby_song = song
	if _set_song_debounce_running:
		return
	_set_song_debounce_running = true
	var t = get_tree().create_timer(_SET_SONG_DEBOUNCE_SEC)
	t.connect("timeout", self, "_flush_pending_lobby_song")

func _flush_pending_lobby_song():
	_set_song_debounce_running = false
	var song = _pending_lobby_song
	_pending_lobby_song = null
	if song == null or not lobby_active or not is_host:
		return
	var song_id = song.id if song.has_method("get") and song.get("id") != null else ""
	var song_name = song.name if song.has_method("get") and song.get("name") != null else ""
	_send({"type": "set_song", "song_id": song_id, "song_name": song_name})

func update_player_stats(score: int, hits: int, misses: int, total_notes: int):
	if not broadcasting():
		return
	_send({"type": "update_stats", "score": score, "hits": hits, "misses": misses, "total_notes": total_notes})

func start_game():
	print("[furria] start_game() called, lobby_active=", lobby_active, " is_host=", is_host)
	if lobby_active and is_host:
		push_current_mods() # (the lead-in you have now: it isn't a mod, so changing it sent nothing)
		_send({"type": "start_game"})
		print("[furria] start_game message sent")

func trigger_skip(target_ms: float):
	if not lobby_active:
		return
	_send({"type": "player_skip", "target_ms": target_ms})

func reset_lobby_round():
	if lobby_active and is_host:
		_send({"type": "reset_round"})

func transfer_host(target_peer_id: int):
	if not lobby_active or not is_host or target_peer_id == local_peer_id:
		return
	_send({"type": "transfer_host", "peer_id": target_peer_id})


var _last_connect_try: int = -100000
var _conn_error_trailed: int = -100000
func _connect_socket() -> bool:
	# (the website's game view of a replay stays offline: WebReplay.gd)
	if load("res://scripts/WebReplay.gd").wanted():
		return false
	# The release build's start-up check (.github/workflows/release.yml) runs
	# the game once with an empty user folder: online, every build made a new
	# player account on the server. It only needs to reach the menu.
	if OS.get_environment("CHROMIA_BOOT_CHECK") == "1" or OS.get_environment("CHROMIA_OFFLINE") == "1":
		return false
	# Background requests (map info etc.) retry at most every 2 s while the
	# server is unreachable; joining/creating a lobby always tries right away.
	var now := OS.get_ticks_msec()
	if _connecting_intent == "generic" and now - _last_connect_try < 2000:
		return false
	_last_connect_try = now
	var err = _client.connect_to_url(SERVER_URL)
	if err != OK:
		if _connecting_intent == "create" or _connecting_intent == "join":
			emit_signal("lobby_error", "Could not connect to server")
		return false
	return true

func _discord_identity_fields() -> Dictionary:
	if not Rhythia.discord_user.has("id"):
		return {}
	return {
		"discord_id": Rhythia.discord_user.get("id", ""),
		"discord_username": Rhythia.discord_user.get("username", ""),
		"discord_display_name": Rhythia.discord_user.get("display_name", ""),
	}

# Creating / joining: servers with the Spectate tab keep the connection open,
# so the request goes out on it; otherwise (or while it's still connecting)
# it goes out once connected.
func _connect_or_send_intent() -> bool:
	if presence_supported != 1:
		return _connect_socket() # (as before: close_lobby just disconnected)
	var st = _client.get_connection_status()
	if st == NetworkedMultiplayerPeer.CONNECTION_CONNECTED:
		_send_lobby_intent()
		return true
	if st == NetworkedMultiplayerPeer.CONNECTION_CONNECTING:
		return true # (_on_connected sends it)
	return _connect_socket()

func _send_lobby_intent():
	if _connecting_intent == "create":
		var msg = {"type": "create_lobby", "name": _pending_name, "client_id": Rhythia.cid, "is_public": _pending_is_public}
		if _pending_coop:
			msg["coop"] = true
			msg["coop_mode"] = _pending_coop_mode
		msg.merge(_discord_identity_fields())
		_send(msg)
	elif _connecting_intent == "join":
		var msg = {"type": "join_lobby", "code": _pending_code, "name": _pending_name, "client_id": Rhythia.cid}
		msg.merge(_discord_identity_fields())
		_send(msg)
	_connecting_intent = "generic"

# (Online events are noted in the trail: a crash report then shows what
# happened in the seconds before, e.g. someone starting to watch or the
# connection dropping. Counts only, no names.)
func _on_connected(_proto = ""):
	Rhythia.trail("server: connected")
	_hello_seen = false
	_signed_in = false
	_send_lobby_intent()
	_send({"type": "hello"})
	if Rhythia.cid != "":
		_send({"type": "get_motd", "client_id": Rhythia.cid})
		_send({"type": "get_advent", "client_id": Rhythia.cid})
	if presence_supported == 1:
		_send_presence(true)
		if _online_subscribed:
			_send({"type": "subscribe_online"})
	# Requests queued while connecting (map rank, my stats...) go out for every
	# intent; after a lobby connect they used to wait until the next reconnect.
	if not _pending_send_after_connect.empty():
		var queued = _pending_send_after_connect
		_pending_send_after_connect = []
		for msg in queued:
			_send(msg)

func _on_closed(was_clean: bool = false):
	Rhythia.trail("server: connection closed%s" % ("" if was_clean else " (not cleanly)"))
	_solo_settings_sent = false # (a new connection: the server doesn't have them any more)
	if lobby_active and not was_clean:
		emit_signal("lobby_error", "Disconnected from the server — the lobby may no longer exist.")
	close_lobby()

func _on_conn_error():
	if OS.get_ticks_msec() - _conn_error_trailed > 60000: # (not every retry while the server is away)
		_conn_error_trailed = OS.get_ticks_msec()
		Rhythia.trail("server: couldn't connect")
	_solo_settings_sent = false
	var was_joining = _connecting_intent == "create" or _connecting_intent == "join"
	if was_joining:
		emit_signal("lobby_error", "Could not reach server")
	close_lobby()
	if was_joining:
		emit_signal("lobby_state_changed") # the lobby panel kept saying "Connecting..."

# what the server's messages cost in the frame they came in: [types, bytes,
# microseconds, the frame]. A song's stutter line says so when a slow frame
# had one (HitchLog.gd).
var last_msg := ["", 0, 0, -1]

func _on_data():
	var pkt = _client.get_peer(1).get_packet()
	var t0 := OS.get_ticks_usec()
	var parsed = JSON.parse(pkt.get_string_from_utf8())
	if parsed.error == OK and parsed.result is Dictionary:
		_handle_message(parsed.result)
		var frame := Engine.get_frames_drawn()
		var kind: String = Globals.s(parsed.result.get("type", "?"))
		if last_msg[3] == frame:
			last_msg[0] = String(last_msg[0]) + "+" + kind
			last_msg[1] = int(last_msg[1]) + pkt.size()
			last_msg[2] = int(last_msg[2]) + int(OS.get_ticks_usec() - t0)
		else:
			last_msg = [kind, pkt.size(), int(OS.get_ticks_usec() - t0), frame]

func _send(payload: Dictionary) -> int:
	if not payload.has("version"):
		payload["version"] = String(ProjectSettings.get_setting("application/config/version"))
	if _client.get_connection_status() == NetworkedMultiplayerPeer.CONNECTION_CONNECTED:
		return _client.get_peer(1).put_packet(JSON.print(payload).to_utf8())
	return ERR_UNAVAILABLE

func _collect_current_mods() -> Dictionary:
	return {
		# (the host's own lead-in: everyone plays the game with it, Savia.apply_lobby_lead_in;
		# never applied as a setting. Your own, also while one game's is applied)
		"lead_in_ms": Rhythia._lobby_lead_in_backup if Rhythia._lobby_lead_in_backup >= 0 else Rhythia.lead_in_ms,
		"nofail": Rhythia.mod_nofail,
		"speed_level": Rhythia.mod_speed_level,
		"speed_custom": Globals.speed_multi[Globals.SPEED_CUSTOM] if Rhythia.mod_speed_level == Globals.SPEED_CUSTOM else 1.0,
		"sudden_death": Rhythia.mod_sudden_death,
		"extra_energy": Rhythia.mod_extra_energy,
		"no_regen": Rhythia.mod_no_regen,
		"mirror_x": Rhythia.mod_mirror_x,
		"mirror_y": Rhythia.mod_mirror_y,
		"ghost": Rhythia.mod_ghost,
		"nearsighted": Rhythia.mod_nearsighted,
		"hardrock": Rhythia.mod_hardrock,
		"harderrock": Rhythia.mod_harderrock,
		"hard_mode": Rhythia.mod_hard_mode,
		"flashlight": Rhythia.mod_flashlight,
		"true_flashlight": Rhythia.mod_true_flashlight,
		"reverse": Rhythia.mod_reverse,
		"blox_saber": Rhythia.mod_blox_saber,
		"drunk": Rhythia.mod_drunk,
		"rotate_right": Rhythia.mod_rotate_right,
		"rotate_left": Rhythia.mod_rotate_left,
		"flip_right": Rhythia.mod_flip_right,
		"flip_left": Rhythia.mod_flip_left,
		"mod_360": Rhythia.mod_360,
		"mod_360_speed": Rhythia.mod_360_speed,
		"mod_360_shuffle": Rhythia.mod_360 and Rhythia.mod_360_shuffle,
		"strobe": Rhythia.mod_strobe,
		"start_offset": Rhythia.start_offset,
		"spin": bool(Rhythia.cam_unlock), # (a setting, not a mod: only spectators use it, see _apply_watch_spin)
		# (the host's hit window: co-op plays with it, coop_hitwindow. Never applied as a setting)
		"hitwindow_ms": float(Rhythia.hitwindow_ms),
		"speed_hitwindow": bool(Rhythia.speed_hitwindow),
	}

func set_lobby_mods(mods: Dictionary):
	if not lobby_active or not is_host:
		return
	_send({"type": "set_mods", "mods": mods})

func push_current_mods():
	if not lobby_active or not is_host:
		return
	set_lobby_mods(_collect_current_mods())

const _SET_MODS_DEBOUNCE_SEC: float = 0.2
var _mods_push_debounce_running: bool = false

func _on_local_mods_changed():
	if not lobby_active or not is_host or _mods_push_debounce_running:
		return
	_mods_push_debounce_running = true
	var t = get_tree().create_timer(_SET_MODS_DEBOUNCE_SEC)
	t.connect("timeout", self, "_flush_mods_push")

func _flush_mods_push():
	_mods_push_debounce_running = false
	push_current_mods()

func _apply_mods_locally(mods: Dictionary, force: bool = false):
	if mods.empty():
		return
	# (during the song they can't change: setting them again on every lobby
	# update, several a second, was wasted work mid-map. force: the first state
	# of a new watch, while you may still be in the last song you watched)
	if not force and Rhythia.in_map and bool(lobby_state.get("started", false)):
		return
	Rhythia.mod_nofail = mods.get("nofail", Rhythia.mod_nofail)
	Rhythia.mod_speed_level = mods.get("speed_level", Rhythia.mod_speed_level)
	if Rhythia.mod_speed_level == Globals.SPEED_CUSTOM:
		Rhythia.custom_speed = mods.get("speed_custom", 1.0)
	Rhythia.mod_sudden_death = mods.get("sudden_death", Rhythia.mod_sudden_death)
	Rhythia.mod_extra_energy = mods.get("extra_energy", Rhythia.mod_extra_energy)
	Rhythia.mod_no_regen = mods.get("no_regen", Rhythia.mod_no_regen)
	Rhythia.mod_mirror_x = mods.get("mirror_x", Rhythia.mod_mirror_x)
	Rhythia.mod_mirror_y = mods.get("mirror_y", Rhythia.mod_mirror_y)
	Rhythia.mod_ghost = mods.get("ghost", Rhythia.mod_ghost)
	Rhythia.mod_nearsighted = mods.get("nearsighted", Rhythia.mod_nearsighted)
	Rhythia.mod_hardrock = mods.get("hardrock", Rhythia.mod_hardrock)
	Rhythia.mod_harderrock = mods.get("harderrock", Rhythia.mod_harderrock if not mods.has("hardrock") else false)
	Rhythia.mod_hard_mode = mods.get("hard_mode", Rhythia.mod_hard_mode)
	Rhythia.mod_flashlight = mods.get("flashlight", Rhythia.mod_flashlight)
	Rhythia.mod_true_flashlight = mods.get("true_flashlight", Rhythia.mod_true_flashlight if not mods.has("flashlight") else false)
	Rhythia.mod_reverse = mods.get("reverse", Rhythia.mod_reverse)
	Rhythia.mod_blox_saber = mods.get("blox_saber", false)
	Rhythia.mod_drunk = mods.get("drunk", false)
	Rhythia.mod_rotate_right = mods.get("rotate_right", false)
	Rhythia.mod_rotate_left = mods.get("rotate_left", false)
	Rhythia.mod_flip_right = mods.get("flip_right", false)
	Rhythia.mod_flip_left = mods.get("flip_left", false)
	Rhythia.mod_360 = mods.get("mod_360", Rhythia.mod_360)
	Rhythia.mod_360_speed = mods.get("mod_360_speed", Rhythia.mod_360_speed)
	Rhythia.mod_360_shuffle = mods.get("mod_360_shuffle", false) and Rhythia.mod_360 # (after mod_360)
	Rhythia.mod_strobe = mods.get("strobe", Rhythia.mod_strobe)
	Rhythia.start_offset = mods.get("start_offset", Rhythia.start_offset)

	if Rhythia.has_signal("mods_changed"):
		Rhythia.emit_signal("mods_changed")

# --- chat in your language (Settings > Online > Translate Chat) -------------------
# Someone else's chat line goes to the server first (translate.js) and is shown
# in your game's language, with the language it was in after it ([ES]); one
# already in your language shows as it is. Lines keep their order: each waits
# for its translation, at most TRANSLATE_WAIT_S, then shows as it was written.

# (3 s: at 1.5 a translation that took a little longer, the first one after a
# while most of all, came too late and the line was shown as written, which
# looked like the translation not working. When the server doesn't answer
# twice in a row nothing is asked for a minute, so chat isn't held up.)
const TRANSLATE_WAIT_S := 3.0
const TRANSLATE_PAUSE_MS := 60000
var translate_supported := false
var _tr_timeouts := 0
var _tr_pause_until := 0
var _tr_said_at := 0
var _tr_queue := [] # [{kind, who, name, text, ts, id, ready, waited}]
var _tr_next_id := 1

func chat_language() -> String:
	var l: int = int(Rhythia.language)
	return Globals.locale[l] if l >= 0 and l < Globals.locale.size() else "en"

func _chat_in(m: Dictionary, others: bool):
	m["orig"] = m.text
	m["ready"] = true
	m["waited"] = 0.0
	if others and Rhythia.translate_chat and translate_supported and OS.get_ticks_msec() >= _tr_pause_until and _connected() and m.text.strip_edges() != "" and m.text.find("[[share:") == -1 and not m.get("rngdle", false):
		m.id = _tr_next_id
		_tr_next_id += 1
		m.ready = false
		_send({"type": "translate", "id": m.id, "text": m.text.left(300), "to": chat_language()})
	_tr_queue.append(m)
	_chat_flush()

func _chat_translated(msg: Dictionary):
	var id := int(msg.get("id", -1))
	_tr_timeouts = 0
	var why := Globals.s(msg.get("error", ""))
	if why != "" and OS.get_ticks_msec() - _tr_said_at > 60000:
		# (in the log, for "the translation doesn't work")
		_tr_said_at = OS.get_ticks_msec()
		Rhythia.trail("chat translation: the server couldn't translate a line (%s)" % ("too many at once" if why == "busy" else "its translation services didn't answer"))
	for m in _tr_queue:
		if not m.ready and int(m.get("id", -2)) == id:
			var out := Globals.s(msg.get("text", ""))
			var from := Globals.s(msg.get("from", ""))
			if not bool(msg.get("same", true)) and out != "" and out != m.text:
				m.text = "%s  [%s]" % [out, from.to_upper()]
			m.ready = true
			break
	_chat_flush()

# shows the lines that are ready, in order
func _chat_flush():
	while not _tr_queue.empty() and _tr_queue[0].ready:
		_chat_show(_tr_queue.pop_front())

func _chat_wait(delta: float):
	if _tr_queue.empty():
		return
	var head: Dictionary = _tr_queue[0]
	head.waited = float(head.waited) + delta
	if head.waited >= TRANSLATE_WAIT_S:
		if not head.ready:
			_tr_timeouts += 1
			if _tr_timeouts >= 2:
				_tr_timeouts = 0
				_tr_pause_until = OS.get_ticks_msec() + TRANSLATE_PAUSE_MS
				Rhythia.trail("chat translation: no answer from the server twice in a row, not asking for a minute")
				for m in _tr_queue:
					m.ready = true # (the ones waiting behind it too: as they were written)
		head.ready = true # (no answer in time: as it was written)
		_chat_flush()

func _chat_show(m: Dictionary):
	last_chat_id = String(m.get("mid", "")) # (the line's id, for reactions: read by the chat boxes)
	if m.kind == "lobby":
		lobby_chat_history.append({peer_id = m.who, name = m.name, text = m.text, ts = m.ts, mid = last_chat_id})
		if lobby_chat_history.size() > CHAT_HISTORY_MAX:
			lobby_chat_history.pop_front()
		emit_signal("chat_message_received", m.who, m.name, m.text, m.ts)
	else:
		global_chat_history.append({client_id = m.who, name = m.name, text = m.text, ts = m.ts, mid = last_chat_id})
		if global_chat_history.size() > CHAT_HISTORY_MAX:
			global_chat_history.pop_front()
		emit_signal("global_chat_message_received", m.who, m.name, m.text, m.ts)
		# someone wrote @you: a notification, wherever you are (even in a map)
		if not Rhythia.chat_hidden() and m.who != Rhythia.cid and not is_blocked_chat(last_chat_id) and preload("res://scripts/ui/ChatMention.gd").mentions_me(m.orig, self):
			Globals.notify(Globals.NOTIFY_INFO, m.text, "%s mentioned you" % m.name)

# --- friends and blocking (savia_web social.js) ---------------------------------
# Your friends, friend requests and who you blocked, by player number. The
# server sends social_state when you sign in and whenever they change.
# A blocked player's chat lines are folded away in every chat box
# (BlockedChat.gd): "1 blocked message  Show". Right-click a name in chat
# (ChatReactions.gd) to add a friend or block; the Friends window
# (FriendsWindow.gd) has the lists.
signal social_changed
signal blocked_changed # (only when who you blocked changed: the chats fold or unfold)
var friends: Array = [] # [{number, name, avatar_url, online}]
var friend_requests_in: Array = []
var friend_requests_out: Array = []
var blocked_players: Array = []
var _blocked_set := {} # number -> true
var chat_author := {} # chat line id -> the writer's player number
var shown_blocked := {} # chat line ids you chose to see (Show)

func _note_chat_author(mid: String, number):
	if mid == "" or number == null:
		return
	chat_author[mid] = int(number)
	while chat_author.size() > 1000:
		chat_author.erase(chat_author.keys()[0])

func chat_number(mid: String) -> int:
	return int(chat_author.get(mid, -1))

func is_blocked_number(number: int) -> bool:
	return number > 0 and _blocked_set.has(number)

# a chat line by someone you blocked (and not one you chose to see)
func is_blocked_chat(mid: String) -> bool:
	return mid != "" and is_blocked_number(chat_number(mid))

# "self", "friends", "incoming", "outgoing", "blocked" or "none"
func relation(number: int) -> String:
	if number <= 0:
		return "none"
	if number == my_player_number:
		return "self"
	if _blocked_set.has(number):
		return "blocked"
	for pair in [[friends, "friends"], [friend_requests_in, "incoming"], [friend_requests_out, "outgoing"]]:
		for p in pair[0]:
			if p is Dictionary and int(p.get("number", -1)) == number:
				return pair[1]
	return "none"

# action: "request", "accept", "decline", "cancel", "remove", "block", "unblock"
func social_action(action: String, number: int):
	if number <= 0 or not _connected():
		Globals.notify(Globals.NOTIFY_WARN, "Connect to the server first.", "Friends")
		return
	var types := {"request": "friend_request", "accept": "friend_accept", "decline": "friend_decline", "cancel": "friend_cancel", "remove": "friend_remove", "block": "block", "unblock": "unblock"}
	if types.has(action):
		_send({"type": types[action], "number": number})

# Block, after "are you sure" (the chat's name menu, the Spectate list, the
# Friends window): who is their name, or "" for "player #n"
const BLOCK_TEXT := "Block %s? Their chat messages get folded away for you (click Show to see one), they can't send you friend requests or lobby invites, and any friendship ends. They aren't told."
func confirm_block(number: int, who: String = ""):
	if number <= 0:
		return
	if who == "":
		who = "player #%d" % number
	Globals.confirm_prompt.open(BLOCK_TEXT % who, "Block", [{text = "Cancel"}, {text = "Block"}])
	var ok = yield(Globals.confirm_prompt, "option_selected")
	Globals.confirm_prompt.close()
	if int(ok) == 1:
		social_action("block", number)

func refresh_social():
	if _connected():
		_send({"type": "social_get"})

func _on_social_state(msg: Dictionary):

	friends = _people(msg.get("friends"))
	friend_requests_in = _people(msg.get("incoming"))
	friend_requests_out = _people(msg.get("outgoing"))
	blocked_players = _people(msg.get("blocked"))
	var was: Array = _blocked_set.keys()
	_blocked_set = {}
	for p in blocked_players:
		_blocked_set[int(p.get("number", -1))] = true
	was.sort()
	var now: Array = _blocked_set.keys()
	now.sort()
	if was != now:
		emit_signal("blocked_changed")
	var news = msg.get("news")
	if news is Dictionary and not Rhythia.offline_mode: # (Offline Mode: they wait in Online > Friends)
		var who := Globals.s(news.get("name", "Someone"))
		if Globals.s(news.get("kind", "")) == "friend_request":
			Globals.notify(Globals.NOTIFY_INFO, "%s sent you a friend request. Accept it in the chat's DMs tab (the eye button) or in Online > Friends." % who, "Friend request", 8)
		elif Globals.s(news.get("kind", "")) == "friend_accepted":
			Globals.notify(Globals.NOTIFY_SUCCEED, "You and %s are friends now." % who, "Friends")
	emit_signal("social_changed")

func _people(v) -> Array:
	var out := []
	if v is Array:
		for p in v:
			if p is Dictionary and p.get("number") != null:
				out.append({number = int(p.number), name = Globals.s(p.get("name", "")), avatar_url = Globals.s(p.get("avatar_url", "")) if p.get("avatar_url") != null else "", online = bool(p.get("online", false))})
	return out

# --- direct messages, announcements so far (savia_web dms.js) -------------------
# Friends can message each other: the chat's DMs tab (SpectatePage.gd) and the
# Friends window's Message button. The server keeps a conversation's last
# messages, so they're there after a restart and reach someone who was away.
# Announcements: the server's last ones, for the chat's Announcements tab.
signal dm_message(number)        # a new message in the conversation with that player
signal dm_list_changed           # the conversations, their previews or unread counts
signal dm_history_loaded(number)
signal players_found(q, players) # (adding a friend by name: [{number, name, avatar_url, relation}])
signal announcements_changed
var dms_supported := false
var find_supported := false
var dm_conversations: Array = [] # newest first: {number, name, avatar_url, online, friends, last_text, last_from, last_ts, unread}
var dm_threads := {}             # number -> [{id, from, name, text, ts}] (once asked for)
var dm_unread_total := 0
var dm_open_with := 0            # the conversation on screen (its messages count as read)
var dm_list_open := false        # the DMs tab is on screen: a new message shows there, no notification
var announcements: Array = []    # oldest first: {text, from_name, ts}
const DM_THREAD_MAX := 300
# The conversations and the announcements are asked for once the server has
# said what it can do (server_hello) AND you're signed in (auth_ok), whichever
# comes last: the server drops these when they come before the sign-in.
var _hello_seen := false
var _signed_in := false
var _news_supported := false
func _dm_start():
	if not (_hello_seen and _signed_in):
		return
	dm_threads = {} # (a new connection: read again when a conversation is opened)
	request_dm_list()
	if _news_supported:
		_send({"type": "announcements_get"})

func send_dm(number: int, text: String):
	text = text.strip_edges()
	if number <= 0 or text == "":
		return
	if not _connected() or not dms_supported:
		Globals.notify(Globals.NOTIFY_WARN, "Connect to the server first." if not _connected() else "This server doesn't have direct messages yet.", "Direct message")
		return
	_send({"type": "dm_send", "number": number, "text": text.substr(0, 300)})

func request_dm_list():
	if _connected() and dms_supported:
		_send({"type": "dm_list"})

func request_dm_history(number: int):
	if number > 0 and _connected() and dms_supported:
		_send({"type": "dm_history", "number": number})

func mark_dm_read(number: int):
	for c in dm_conversations:
		if int(c.number) == number and int(c.unread) > 0:
			dm_unread_total = int(max(0, dm_unread_total - int(c.unread)))
			c.unread = 0
			if _connected() and dms_supported:
				_send({"type": "dm_read", "number": number})
			emit_signal("dm_list_changed")
			return

func find_players(q: String):
	q = q.strip_edges()
	if q != "" and _connected() and find_supported:
		_send({"type": "player_find", "q": q.substr(0, 64)})

func dm_conversation(number: int):
	for c in dm_conversations:
		if int(c.number) == number:
			return c
	return null

# a friend's (or anyone you have a conversation with) name, "" not known
func dm_name(number: int) -> String:
	var c = dm_conversation(number)
	if c != null and String(c.name) != "":
		return String(c.name)
	for p in friends:
		if int(p.number) == number:
			return String(p.name)
	return ""

func _dm_person(number: int) -> Dictionary:
	for p in friends:
		if int(p.number) == number:
			return p
	return {}

func _on_dm_message(msg: Dictionary):
	var with := int(msg.get("with", 0))
	var from := int(msg.get("from", 0))
	if with <= 0:
		return
	var m := {id = Globals.s(msg.get("id", "")), from = from, name = Globals.s(msg.get("name", "")), text = Globals.s(msg.get("text", "")), ts = float(msg.get("ts", 0))}
	if dm_threads.has(with):
		var th: Array = dm_threads[with]
		for old in th:
			if String(old.id) != "" and String(old.id) == String(m.id):
				return # (seen already: a second copy of the game signed in)
		th.append(m)
		while th.size() > DM_THREAD_MAX:
			th.pop_front()
	var mine: bool = from == my_player_number
	var seen: bool = mine or dm_open_with == with
	var c = dm_conversation(with)
	if c == null:
		var p := _dm_person(with)
		c = {number = with, name = String(p.get("name", m.name if not mine else "")), avatar_url = String(p.get("avatar_url", "")), online = bool(p.get("online", true)), friends = true, last_text = "", last_from = 0, last_ts = 0.0, unread = 0}
	else:
		dm_conversations.erase(c)
	c.last_text = m.text
	c.last_from = from
	c.last_ts = m.ts
	if not mine and String(m.name) != "":
		c.name = m.name
	if not seen:
		c.unread = int(c.unread) + 1
		dm_unread_total += 1
	dm_conversations.push_front(c)
	if dm_open_with == with and not mine and _connected():
		_send({"type": "dm_read", "number": with})
	emit_signal("dm_message", with)
	emit_signal("dm_list_changed")
	# (not in the middle of a map, and not while it's on screen)
	if not seen and not dm_list_open and not Rhythia.in_map and not Rhythia.chat_hidden():
		Globals.notify(Globals.NOTIFY_INFO, m.text, "Message from %s" % (m.name if m.name != "" else "player #%d" % from), 6)

func _on_dm_list(msg: Dictionary):
	var out := []
	var v = msg.get("conversations")
	if v is Array:
		for c in v:
			if c is Dictionary and c.get("number") != null:
				out.append({number = int(c.number), name = Globals.s(c.get("name", "")), avatar_url = Globals.s(c.get("avatar_url", "")) if c.get("avatar_url") != null else "",
					online = bool(c.get("online", false)), friends = bool(c.get("friends", true)), last_text = Globals.s(c.get("last_text", "")),
					last_from = int(c.get("last_from", 0)), last_ts = float(c.get("last_ts", 0)), unread = int(c.get("unread", 0))})
	dm_conversations = out
	dm_unread_total = 0
	for c in out:
		if int(c.number) == dm_open_with:
			c.unread = 0
		dm_unread_total += int(c.unread)
	emit_signal("dm_list_changed")

func _on_dm_history(msg: Dictionary):
	var number := int(msg.get("number", 0))
	if number <= 0:
		return
	var th := []
	var v = msg.get("messages")
	if v is Array:
		for m in v:
			if m is Dictionary:
				th.append({id = Globals.s(m.get("id", "")), from = int(m.get("from", 0)), name = "", text = Globals.s(m.get("text", "")), ts = float(m.get("ts", 0))})
	dm_threads[number] = th
	emit_signal("dm_history_loaded", number)

func _on_announcements(msg: Dictionary):
	var out := []
	var v = msg.get("list")
	if v is Array:
		for a in v:
			if a is Dictionary and Globals.s(a.get("text", "")) != "":
				out.append({text = Globals.s(a.get("text", "")), from_name = Globals.s(a.get("from_name", "")), ts = float(a.get("ts", 0))})
	announcements = out
	emit_signal("announcements_changed")

# --- chat reactions (ChatReactions.gd draws them) ------------------------------
# Each chat line has an id from the server ("" from an older server); a
# reaction is toggled with send_chat_reaction and everyone gets the counts.
signal chat_reactions_changed(mid)
var ranked_map_info := {} # song id -> {xp, ranked_at} (the map list sorts)
var last_chat_id := ""
var chat_reactions := {} # line id -> {counts: {emoji: n}, mine: [emoji]}

# Staff (Owner / Admin tag): right-click a name in chat (ChatReactions.gd)
# to delete that message for everyone, or chat ban whoever wrote it.
signal chat_message_deleted(mid)
func staff_delete_chat(mid: String):
	if mid != "" and _connected():
		_send({"type": "staff_chat_delete", "id": mid})

# minutes: how long (0: until lifted in the admin panel)
func staff_chat_ban(mid: String, minutes: int = 0):
	if mid != "" and _connected():
		var m := {"type": "staff_chat_ban", "id": mid}
		if minutes > 0:
			m["minutes"] = minutes
		_send(m)

# the game's /mute and /unmute (ChatCommands.gd): the server answers with staff_result
func staff_mute(who: String, length: String, reason: String = ""):
	if who != "" and length != "" and _connected():
		var m := {"type": "staff_mute", "who": who.substr(0, 64), "duration": length.substr(0, 40)}
		if reason != "":
			m["reason"] = reason.substr(0, 200)
		_send(m)

func staff_unmute(who: String):
	if who != "" and _connected():
		_send({"type": "staff_unmute", "who": who.substr(0, 64)})

# a mute over a year: how long, in the server's words ("2 centuries", "1 eon")
var chat_ban_words := ""

# banned from chat or not, and how long is left (ms; null: no end)
func _set_chat_ban(banned: bool, left_ms):
	var end_ticks := 0
	if banned and left_ms != null and float(left_ms) > 0.0:
		end_ticks = OS.get_ticks_msec() + int(float(left_ms))
	if banned == chat_banned and abs(end_ticks - chat_ban_end_ticks) < 2000:
		return
	chat_banned = banned
	chat_ban_end_ticks = end_ticks
	emit_signal("chat_ban_changed", chat_banned)

# "2h 13m", "3d 4h", "45s": how long a chat ban has left ("" when it has no end)
func chat_ban_left_text() -> String:
	if not chat_banned or chat_ban_end_ticks <= 0:
		return ""
	if chat_ban_words != "":
		return chat_ban_words # (decades, centuries, eons: the server's words)
	var s: int = int(max(1, ceil(float(chat_ban_end_ticks - OS.get_ticks_msec()) / 1000.0)))
	var d: int = s / 86400
	var h: int = (s % 86400) / 3600
	var m: int = (s % 3600) / 60
	if d > 0:
		return ("%dd %dh" % [d, h]) if h > 0 else ("%dd" % d)
	if h > 0:
		return ("%dh %dm" % [h, m]) if m > 0 else ("%dh" % h)
	if m > 0:
		return "%dm" % m
	return "%ds" % s

# the chat boxes' time left brought up to date (the server lifts the ban itself
# when it's up, and says so)
func _on_chat_ban_refresh():
	if chat_banned and chat_ban_end_ticks > 0:
		emit_signal("chat_ban_changed", chat_banned)

func _on_chat_deleted(mid: String):
	if mid == "":
		return
	for hist in [global_chat_history, lobby_chat_history]:
		for i in range(hist.size() - 1, -1, -1):
			if hist[i] is Dictionary and String(hist[i].get("mid", "")) == mid:
				hist.remove(i)
	chat_reactions.erase(mid)
	emit_signal("chat_message_deleted", mid)

func send_chat_reaction(mid: String, emoji: String):
	if mid == "" or not _connected():
		return
	_send({"type": "chat_react", "id": mid, "emoji": emoji})

func _on_chat_reactions(msg: Dictionary):
	var mid := Globals.s(msg.get("id", ""))
	if mid == "":
		return
	var r: Dictionary = chat_reactions.get(mid, {"counts": {}, "mine": []})
	var counts = msg.get("reactions", {})
	r.counts = counts if counts is Dictionary else {}
	if msg.get("mine") is Array:
		r.mine = msg.mine
	chat_reactions[mid] = r
	while chat_reactions.size() > 400:
		chat_reactions.erase(chat_reactions.keys()[0])
	emit_signal("chat_reactions_changed", mid)

# Watching someone (Spectate tab) who plays with Spin: you see it their way, the
# camera turning with their cursor, whatever your own Spin setting is (yours
# stays as it is: Rhythia.spin_now() reads this). In VR your head is the camera,
# so it only says they're on Spin there.
func _apply_watch_spin(mods: Dictionary):
	if not watch_mode:
		return
	var on := bool(mods.get("spin", false))
	Rhythia.set_meta("watch_spin_theirs", on)
	if on and not Rhythia.vr:
		Rhythia.set_meta("spec_spin", true)
	elif Rhythia.has_meta("spec_spin"):
		Rhythia.remove_meta("spec_spin")

func _clear_watch_spin():
	for k in ["spec_spin", "watch_spin_theirs"]:
		if Rhythia.has_meta(k):
			Rhythia.remove_meta(k)

func watched_player_spins() -> bool:
	return watch_mode and Rhythia.has_meta("watch_spin_theirs") and bool(Rhythia.get_meta("watch_spin_theirs"))

# Your cursor each frame while you play (NoteManager), up to about 120 a
# second: the next update carries them all (pts: ms, x, y, ms, x, y...), so a
# spectator's cursor follows every move however the updates are spaced
var _live_pts: Array = []
func live_sample(chart_ms: float, x: float, y: float):
	var n: int = _live_pts.size()
	if n >= 3 and chart_ms - float(_live_pts[n - 3]) < 8.0:
		return
	if n >= 3 and chart_ms < float(_live_pts[n - 3]):
		_live_pts.clear() # (their map time went back: a seek or a restart)
	_live_pts.append(stepify(chart_ms, 0.1))
	_live_pts.append(stepify(x, 0.0001))
	_live_pts.append(stepify(y, 0.0001))
	while _live_pts.size() > 45:
		for _i in range(3):
			_live_pts.pop_front()

func send_live_state(x: float, y: float, combo: int, combo_level: int, energy_pct: float, lvl_progress_pct: float, chart_ms: float, vr_pose = null, paused: bool = false, drift = null):
	if not broadcasting():
		_live_pts.clear()
		return
	var msg := {
		"type": "update_live_state", "x": x, "y": y, "combo": combo, "combo_level": combo_level,
		"energy_pct": energy_pct, "lvl_progress_pct": lvl_progress_pct, "ms": chart_ms,
	}
	if _live_pts.size() >= 3:
		msg["pts"] = _live_pts
		_live_pts = []
	if vr_pose is Array:
		msg["vr"] = vr_pose # in VR: head and hands, for spectators
	if paused:
		msg["paused"] = true # (paused or counting back in: spectators show Paused and wait)
	if drift is Vector2 and drift != Vector2.ZERO:
		msg["dx"] = clamp(drift.x, -10.0, 10.0) # the buffer cursor's offset (spectators see it, and parallax follows it)
		msg["dy"] = clamp(drift.y, -10.0, 10.0)
	_send(msg)
func notify_passed():
	if not broadcasting():
		return
	_send({"type": "player_passed"})

func notify_failed():
	if not broadcasting():
		return

	for p in players:
		if int(p.get("peer_id", -1)) == local_peer_id:
			p["failed"] = true
	_send({"type": "player_failed"})

func report_missing_map():
	if not lobby_active:
		return
	_send({"type": "missing_map"})

func report_spectate_target(target_peer_id: int):
	if not lobby_active:
		return
	_send({"type": "set_spectate_target", "target_peer_id": target_peer_id})

# --- spectating with the watched player's settings (SpectateSettings.gd) -------
# peer id -> the display settings that player sent ({} if they sent none, e.g.
# an older game)
var player_view_settings: Dictionary = {}
var _spectate_load_target: int = -1

# Your display settings, for anyone who watches you (sent when a round starts).
# light: someone started watching in the middle of a song. Only the settings,
# and only files already hashed: reading and hashing your background, mesh or
# sounds there took the whole file in one frame, and your game stuttered the
# moment someone watched you. (At a song's start everything is sent.)
func send_view_settings(light := false):
	if not broadcasting():
		return
	if not light:
		upload_cursor_picture()
		upload_spectate_assets()
	_send({"type": "set_view_settings", "settings": _collect_view_settings(light)})

func _collect_view_settings(light: bool) -> Dictionary:
	if light:
		Engine.set_meta("spec_light", true)
	var out: Dictionary = load("res://scripts/SpectateSettings.gd").collect()
	if light:
		Engine.remove_meta("spec_light")
	return out

# Your cursor picture to the server once (it keeps it by the file's hash), so
# spectators watching with your settings see your cursor.
const CURSOR_URL := "https://chromia.lol/savia-cursor"
var _cursor_sent: String = ""
# your own border picture and note mesh, for spectators (sent once each; the
# server keeps them by hash: savia_web src/spectateassets.js)
const SPECTATE_ASSET_URL := "https://chromia.lol/savia-spectate-asset"
var _assets_sent := {} # kind -> sha256 sent

func upload_spectate_assets():
	var spec = load("res://scripts/SpectateSettings.gd")
	# backgrounds: pictures, videos and the layout (each file once)
	for a in spec.own_background_assets():
		for u in a.uploads:
			_upload_asset_file(u[0], u[1], u[2])
	var sends := [["border", "border", spec.own_border_file()], ["mesh", "mesh", spec.own_mesh_file()], ["font", "font", spec.own_font_file(String(Rhythia.hud_font))],
		["hit_sound", "sound", spec.own_sound_file("hit")], ["miss_sound", "sound", spec.own_sound_file("miss")]]
	if String(Rhythia.vr_hand) == "custom":
		for hf in spec.own_hand_files():
			sends.append([hf[0], "mesh", hf[1]]) # (VR hand models: .obj like a note mesh)
	for snd in sends:
		var key: String = snd[0]
		var kind: String = snd[1]
		var file: String = snd[2]
		if file == "":
			continue
		var f := File.new()
		var sha: String = load("res://scripts/SpectateSettings.gd").sha_of(file)
		if sha == "" or _assets_sent.get(key, "") == sha or f.open(file, File.READ) != OK:
			continue
		var data: PoolByteArray = f.get_buffer(f.get_len())
		f.close()
		_assets_sent[key] = sha
		var http := HTTPRequest.new()
		http.use_threads = not OS.has_feature("JavaScript") # (big files: never on the game's main thread; the browser version has no threads: the download never finished there)
		add_child(http)
		http.connect("request_completed", self, "_on_asset_uploaded", [http, key])
		var url: String = "%s/%s?client_id=%s" % [SPECTATE_ASSET_URL, kind, String(Rhythia._ensure_client_id()).http_escape()]
		if http.request_raw(url, ["Content-Type: application/octet-stream"], true, HTTPClient.METHOD_POST, data) != OK:
			http.queue_free()
			_assets_sent.erase(key)

func _on_asset_uploaded(result, code, _headers, _body, http, kind):
	http.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_assets_sent.erase(kind) # (tried again next song)

# one background file (sent once per hash a session)
func _upload_asset_file(kind: String, file: String, sha: String):
	var key := "%s:%s" % [kind, sha]
	if sha == "" or _assets_sent.has(key):
		return
	var f := File.new()
	if f.open(file, File.READ) != OK:
		return
	var data: PoolByteArray = f.get_buffer(f.get_len())
	f.close()
	_assets_sent[key] = sha
	var http := HTTPRequest.new()
	http.use_threads = not OS.has_feature("JavaScript") # (big files: never on the game's main thread; the browser version has no threads: the download never finished there)
	add_child(http)
	http.connect("request_completed", self, "_on_asset_uploaded", [http, key])
	var url: String = "%s/%s?client_id=%s" % [SPECTATE_ASSET_URL, kind, String(Rhythia._ensure_client_id()).http_escape()]
	if http.request_raw(url, ["Content-Type: application/octet-stream"], true, HTTPClient.METHOD_POST, data) != OK:
		http.queue_free()
		_assets_sent.erase(key)

# Watching someone: their border picture / mesh downloaded into the cache
# (tried a few times: they may still be uploading it). The first load of a
# watch waits for them a moment (spectate_assets_ready).
var _asset_downloads := {} # "sha.ext" -> tries left
var _asset_kinds := {} # "sha.ext" -> kind (border / mesh / font hold the first load; background media don't)
const _BLOCKING_ASSETS := ["border", "mesh", "font", "sound"] # (sounds: small, and a replay on the website started before its hit / miss sound was here played the game's own)
const SPECTATE_ASSET_WAIT := 1.5 # (seconds the first load of a watch waits for their border / mesh / font / sounds)
var _asset_cache_tidied := false

func fetch_spectate_assets(settings):
	if not (settings is Dictionary):
		return
	var spec = load("res://scripts/SpectateSettings.gd")
	_tidy_asset_cache()
	var wanted := []
	for pair in [["border", "border_image", "png"], ["mesh", "mesh_file", "obj"], ["mesh", "vr_hand_file", "obj"], ["mesh", "vr_hand_left_file", "obj"]]:
		wanted.append([pair[0], String(settings.get(pair[1], "")).to_lower(), pair[2]])
	var fp: Array = spec.font_file_parts(String(settings.get("hud_font_file", "")))
	if not fp.empty() and String(settings.get("hud_font", "")) == "custom":
		wanted.append(["font", fp[0], fp[1]])
	for k in ["custombg_image", "panobg_image", "hud_panel_image"]:
		var v: String = String(settings.get(k, "")).to_lower()
		if v.find(".") == 64:
			wanted.append(["media", v.left(64), v.right(65)])
	for sk in ["hit_sound_file", "miss_sound_file"]:
		var sp: Array = spec.sound_file_parts(String(settings.get(sk, "")))
		if not sp.empty():
			wanted.append(["sound", sp[0], sp[1]])
	var lv: String = String(settings.get("bg_layers", "")).to_lower()
	if lv != "none" and lv != "":
		wanted.append(["bglayers", lv, "json"])
		_queue_layout_media(spec.cached_asset(lv, "json")) # (a layout already here: its files)
	for w in wanted:
		_queue_asset_download(w[0], w[1], w[2])

func _queue_asset_download(kind: String, sha: String, ext: String):
	var spec = load("res://scripts/SpectateSettings.gd")
	if sha.length() != 64 or not sha.is_valid_hex_number() or ext == "" or spec.cached_asset(sha, ext) != "":
		return
	var key: String = "%s.%s" % [sha, ext]
	if _asset_downloads.has(key):
		return
	_asset_downloads[key] = 4
	_asset_kinds[key] = kind
	_download_asset(kind, sha, ext)

# a downloaded Background Editor layout: the files it names
func _queue_layout_media(layout_path: String):
	if layout_path == "":
		return
	var f := File.new()
	if f.open(layout_path, File.READ) != OK:
		return
	var parsed = JSON.parse(f.get_as_text())
	f.close()
	if parsed.error != OK or not (parsed.result is Dictionary) or not (parsed.result.get("layers", null) is Array):
		return
	for l in parsed.result.layers:
		var fname: String = String(l.get("file", "")) if l is Dictionary else ""
		if fname.find(".") == 64:
			_queue_asset_download("media", fname.left(64).to_lower(), fname.right(65).to_lower())

func _download_asset(kind: String, sha: String, ext: String):
	var spec = load("res://scripts/SpectateSettings.gd")
	var dir_path: String = Globals.p(spec.ASSET_CACHE)
	Directory.new().make_dir_recursive(dir_path)
	var http := HTTPRequest.new()
	http.use_threads = not OS.has_feature("JavaScript") # (big files: never on the game's main thread; the browser version has no threads: the download never finished there)
	http.download_file = dir_path.plus_file("%s.%s.part" % [sha, ext])
	add_child(http)
	http.connect("request_completed", self, "_on_asset_downloaded", [http, kind, sha, ext])
	if http.request("%s/%s/%s.%s" % [SPECTATE_ASSET_URL, kind, sha, ext]) != OK:
		http.queue_free()
		_asset_downloads.erase("%s.%s" % [sha, ext])

func _on_asset_downloaded(result, code, _headers, _body, http, kind, sha, ext):
	http.queue_free()
	var key: String = "%s.%s" % [sha, ext]
	var dir_path: String = Globals.p(load("res://scripts/SpectateSettings.gd").ASSET_CACHE)
	var part: String = dir_path.plus_file(key + ".part")
	var d := Directory.new()
	# (a border is stored re-encoded by the server, so its name isn't its
	# file's sha256 any more: a PNG is taken as it comes)
	var ok: bool = result == HTTPRequest.RESULT_SUCCESS and code == 200 and (File.new().get_sha256(part) == sha or (kind == "border" and _is_png(part)))
	if ok:
		d.rename(part, dir_path.plus_file(key))
		if kind == "bglayers":
			_queue_layout_media(dir_path.plus_file(key)) # (before this one counts as done)
		_asset_downloads.erase(key)
		_asset_kinds.erase(key)
		_assets_arrived()
		return
	d.remove(part)
	var left: int = int(_asset_downloads.get(key, 0)) - 1
	if left <= 0:
		_asset_downloads.erase(key)
		_asset_kinds.erase(key)
		_assets_arrived() # (given up: load without it)
		return
	_asset_downloads[key] = left
	yield(get_tree().create_timer(0.5), "timeout")
	_download_asset(kind, sha, ext)

static func _is_png(path: String) -> bool:
	var f := File.new()
	if f.open(path, File.READ) != OK:
		return false
	var b := f.get_buffer(8)
	f.close()
	return b.size() == 8 and b[0] == 0x89 and b[1] == 0x50 and b[2] == 0x4E and b[3] == 0x47

# the files the first load of a watch waits for are here (their background
# pictures / videos aren't waited for: they show once they've downloaded)
func spectate_assets_ready() -> bool:
	for key in _asset_downloads:
		if String(_asset_kinds.get(key, "")) in _BLOCKING_ASSETS:
			return false
	return true

# the first load of a watch was waiting for them
func _assets_arrived():
	if _watch_wait_t > 0.0 and watch_mode and spectate_assets_ready() and has_player_settings(_spectate_load_target):
		_watch_wait_t = 0.0
		_scene_transition_now()

# old downloads (a week) go, so the cache doesn't grow forever
func _tidy_asset_cache():
	if _asset_cache_tidied:
		return
	_asset_cache_tidied = true
	var dir_path: String = Globals.p(load("res://scripts/SpectateSettings.gd").ASSET_CACHE)
	var d := Directory.new()
	if d.open(dir_path) != OK:
		return
	var f := File.new()
	var now := OS.get_unix_time()
	d.list_dir_begin(true, true)
	var n := d.get_next()
	while n != "":
		var p: String = dir_path.plus_file(n)
		if not d.current_is_dir() and (n.ends_with(".part") or now - f.get_modified_time(p) > 7 * 86400):
			d.remove(p)
		n = d.get_next()
	d.list_dir_end()

func upload_cursor_picture():
	var pic: String = load("res://scripts/SpectateSettings.gd").own_cursor_file()
	if pic == "":
		return
	var f := File.new()
	var sha: String = load("res://scripts/SpectateSettings.gd").sha_of(pic)
	if sha == "" or sha == _cursor_sent or f.open(pic, File.READ) != OK:
		return
	var data: PoolByteArray = f.get_buffer(f.get_len())
	f.close()
	if data.size() > 2 * 1024 * 1024:
		return
	_cursor_sent = sha
	var http := HTTPRequest.new()
	http.use_threads = not OS.has_feature("JavaScript") # (big files: never on the game's main thread; the browser version has no threads: the download never finished there)
	add_child(http)
	http.connect("request_completed", self, "_on_cursor_uploaded", [http])
	var url: String = "%s?client_id=%s" % [CURSOR_URL, String(Rhythia._ensure_client_id()).http_escape()]
	if http.request_raw(url, ["Content-Type: application/octet-stream"], true, HTTPClient.METHOD_POST, data) != OK:
		http.queue_free()
		_cursor_sent = ""

func _on_cursor_uploaded(result, code, _headers, _body, http):
	http.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_cursor_sent = "" # (tried again next song)

# Playing alone: your display settings go to the server at the start of the
# song, so whoever starts watching from the Spectate tab sees it your way
# right away (servers with the Spectate tab only; a lobby uses the above).
var _solo_settings_sent := false # (this song's settings are on the server already)
func send_solo_view_settings(light := false):
	_solo_settings_sent = false
	if lobby_active or presence_supported != 1 or not _connected() or not Rhythia.allow_spectators:
		return
	if not light: # (mid-song: send_view_settings)
		upload_cursor_picture()
		upload_spectate_assets()
	_send({"type": "set_view_settings", "settings": _collect_view_settings(light)})
	_solo_settings_sent = true

# a song starts (not in a lobby): while you're watched, the server takes it as
# a restart and moves your watchers to this play (Retry used to leave them on
# the old one, so following never picked the new one up)
func send_play_started():
	if lobby_active or watch_mode or presence_supported != 1 or not _connected():
		return
	_send({"type": "play_started"})

func request_player_settings(peer_id: int):
	if lobby_active and peer_id > 0 and peer_id != local_peer_id:
		if watch_mode and player_view_settings.has(peer_id):
			return # (the server sent them with the start)
		_send({"type": "get_player_settings", "peer_id": peer_id})

func has_player_settings(peer_id: int) -> bool:
	var s = player_view_settings.get(peer_id, {})
	return s is Dictionary and not s.empty()

# The next song load goes straight into spectating (a late join, or switching
# between their settings and yours): songload keeps the settings put on for it.
func spectate_load_pending() -> bool:
	return _late_join_pending

func consume_spectate_target() -> int:
	var t = _spectate_load_target
	_spectate_load_target = -1
	return t

# Builds the song scene again, spectating peer_id (the settings to watch with
# are already on). Most settings are read when the scene is built.
func reload_into_spectate(peer_id: int):
	if not lobby_active or not bool(lobby_state.get("started", false)):
		return
	_late_join_pending = true
	_spectate_load_target = peer_id
	get_tree().paused = false
	_scene_transition_now()

func request_map(song_id: String):
	if not lobby_active or song_id == "":
		return
	_send({"type": "request_map", "song_id": song_id})

func report_round_loaded():
	if not lobby_active:
		return
	_send({"type": "player_loaded_round"})

var _map_readiness_checked_song_id: String = ""

var _late_join_pending: bool = false

func consume_late_join_pending() -> bool:
	var was_pending = _late_join_pending
	_late_join_pending = false
	return was_pending

func _check_map_readiness():
	var song_id = String(lobby_state.get("song_id", ""))
	if song_id == "" or song_id == _map_readiness_checked_song_id or is_host:
		return
	_map_readiness_checked_song_id = song_id
	var song = Rhythia.registry_song.get_song_loose(song_id) if Rhythia.registry_song else false
	if song:
		_send({"type": "map_ready", "song_id": song_id})
		if _late_join_pending:
			if watch_mode and _watch_first_load and load("res://scripts/SpectateSettings.gd").prefer_theirs() and has_player_settings(_spectate_load_target) and not spectate_assets_ready():
				_watch_wait_t = SPECTATE_ASSET_WAIT # their border / mesh are downloading: load once they're here
				return
			if watch_mode and _watch_first_load and load("res://scripts/SpectateSettings.gd").prefer_theirs() and not has_player_settings(_spectate_load_target):
				# Spectate tab: their settings are on the way (they send them
				# when someone starts watching); load once with them
				request_player_settings(_spectate_load_target)
				_watch_wait_t = 1.5
				return
			request_player_settings(get_first_place_peer_id())
			_scene_transition_now()
	else:
		report_missing_map()
		request_map(song_id)

var _last_scrolled_song_id: String = ""
func _try_scroll_map_list(song_id: String):
	if is_host or song_id == "" or song_id == _last_scrolled_song_id:
		return
	var map_list = Rhythia.menu_node("Main/Maps/MapRegistry/S/VBoxContainer")
	if map_list == null or not map_list.has_method("scroll_to_song"):
		return

	if map_list.scroll_to_song(song_id):
		_last_scrolled_song_id = song_id

func _start_map_upload(song_id: String):
	print("[furria] _start_map_upload(", song_id, ") is_host=", is_host, " active=", _map_upload_active)
	if _map_upload_active:
		print("[furria] upload aborted: already have one in flight for ", _map_upload_song_id)
		return
	if not is_host and watchers_count <= 0:
		print("[furria] upload aborted: this client isn't the host (server shouldn't have asked)")
		return
	var song = Rhythia.registry_song.get_song_loose(song_id) if Rhythia.registry_song else false
	if not song or not ("filePath" in song):
		print("[furria] upload aborted: song not found in local registry for id ", song_id)
		return
	var f = File.new()
	var open_err = f.open(song.filePath, File.READ)
	if open_err != OK:
		print("[furria] upload aborted: couldn't open ", song.filePath, " (error ", open_err, ")")
		return
	var size: int = f.get_len()
	if size > MAP_SEND_MAX_BYTES:
		# The server takes maps up to 60 MB. A 1.3 GB map was read whole and
		# made into text here (twice its size again) for someone watching: the
		# game ran out of memory and closed, three times. Not read now: the
		# server is told its size, refuses it and tells whoever was waiting.
		f.close()
		Rhythia.trail("not sending the map to the server for someone else: %d MB, the server takes %d MB at most" % [size / 1048576, MAP_SEND_MAX_BYTES / 1048576])
		_send({"type": "upload_map_start", "song_id": song_id, "total_bytes": int(min(size, 999999999))})
		return
	print("[furria] uploading ", song.filePath, " — ", size, " bytes")
	Rhythia.trail("sending the map to the server for someone else (%d KB)" % int(size / 1024))
	_map_upload_file = f
	_map_upload_size = size
	_map_upload_chunk = ""
	_map_upload_song_id = song_id
	_map_upload_pos = 0
	_map_upload_active = true
	_map_upload_last_progress_msec = OS.get_ticks_msec()
	var start_err = _send({"type": "upload_map_start", "song_id": song_id, "total_bytes": size})
	if start_err != OK:
		push_error("[furria] upload_map_start failed to send: %s" % start_err)
		_abort_map_upload("Failed to start uploading the map to the server.")

# the biggest map the server takes (its SAVIA_MAX_MAP_BYTES, 60 MB)
const MAP_SEND_MAX_BYTES: int = 60 * 1024 * 1024
const _MAP_UPLOAD_STALL_TIMEOUT_MSEC: int = 15000
var _map_upload_last_progress_msec: int = 0
var _map_upload_next_attempt_msec: int = 0

const _MAP_CHUNK_RETRY_COOLDOWN_MSEC: int = 50

func _process_map_upload_step():
	if not _map_upload_active:
		return
	if OS.get_ticks_msec() < _map_upload_next_attempt_msec:
		return
	var done = _map_upload_pos >= _map_upload_size and _map_upload_chunk == ""
	var payload: Dictionary
	if done:
		payload = {"type": "upload_map_end", "song_id": _map_upload_song_id}
	else:
		if _map_upload_chunk == "":
			if _map_upload_file == null:
				_abort_map_upload("Failed to upload the map to the server.")
				return
			var n: int = int(min(_MAP_UPLOAD_RAW, _map_upload_size - _map_upload_pos))
			_map_upload_chunk = Marshalls.raw_to_base64(_map_upload_file.get_buffer(n))
		payload = {"type": "upload_map_chunk", "song_id": _map_upload_song_id, "chunk": _map_upload_chunk}

	var send_err = _send(payload)
	if send_err != OK:
		_map_upload_next_attempt_msec = OS.get_ticks_msec() + _MAP_CHUNK_RETRY_COOLDOWN_MSEC
		if OS.get_ticks_msec() - _map_upload_last_progress_msec < _MAP_UPLOAD_STALL_TIMEOUT_MSEC:
			return
		push_error("[furria] map upload stalled (%s), giving up: %s" % [payload.type, send_err])
		_abort_map_upload("Failed to upload the map to the server.")
		return

	_map_upload_last_progress_msec = OS.get_ticks_msec()
	if done:
		_map_upload_active = false
		_map_upload_song_id = ""
		_close_map_upload_file()
		return
	_map_upload_pos = int(min(_map_upload_pos + _MAP_UPLOAD_RAW, _map_upload_size))
	_map_upload_chunk = ""
	if _map_upload_pos >= _map_upload_size:
		_close_map_upload_file()
	emit_signal("map_upload_progress", _map_upload_song_id, _map_upload_pos, _map_upload_size)

func _close_map_upload_file():
	if _map_upload_file != null:
		_map_upload_file.close()
		_map_upload_file = null

func _abort_map_upload(reason: String):
	var song_id = _map_upload_song_id
	_map_upload_active = false
	_map_upload_song_id = ""
	_map_upload_chunk = ""
	_close_map_upload_file()
	if song_id != "":
		_send({"type": "cancel_map_upload", "song_id": song_id})
	emit_signal("lobby_error", reason)

var _map_publish_start_sent: bool = false
var _map_publish_meta: Dictionary = {}
var _publish_queue: Array = []

func publish_map_to_server(song_id: String):
	if song_id == "":
		return
	if _map_publish_active:
		if not _publish_queue.has(song_id):
			_publish_queue.append(song_id)
		return
	_start_map_publish(song_id)

# --- ranked maps whose file on the server isn't the ranked version ------------------
# A ranked map's file on the server can be an older version than the one that
# was ranked (ranked again after its notes changed, or the server already had
# another copy). Everyone then gets that file, passes on it don't count, and
# "Get the ranked version" downloads the same wrong file. The server keeps a
# list of those (it reads its files' notes itself, and a game that finds one
# tells it: report_ranked_file_mismatch). Every game asks for the list when it
# starts (a ranker's after ranking too) and publishes its own copy of each one
# whose notes are the ranked ones; the server checks the notes before taking it.
var _stale_only_asked := false
var _stale_asked_once := false

# the notes' fingerprint of a map file, read afresh ("" when it can't be)
static func fresh_chart_hash(path: String) -> String:
	if path.get_extension().to_lower() != "sspm" or not File.new().file_exists(path):
		return ""
	var s = Song.new()
	if s.load_from_sspm(path) is String:
		return ""
	return s.compute_chart_hash()

func ask_stale_ranked():
	_stale_only_asked = true
	list_unpublished_ranked_maps()

func report_ranked_file_mismatch(song_id: String, found_chart_hash: String):
	if song_id == "" or found_chart_hash == "":
		return
	_ensure_connected_then_send({"type": "ranked_file_mismatch", "client_id": Rhythia.cid, "song_id": song_id, "chart_hash": found_chart_hash})

func _on_stale_ranked(stale):
	if not (stale is Array) or stale.empty() or Rhythia.registry_song == null:
		return
	var sent := 0
	for e in stale:
		if not (e is Dictionary):
			continue
		var want := Globals.s(e.get("content_hash", ""))
		var song = Rhythia.registry_song.get_song_loose(Globals.s(e.get("song_id", "")))
		if want == "" or not song or not ("filePath" in song) or song.is_online:
			continue
		if fresh_chart_hash(String(song.filePath)) != want:
			continue # (not the ranked version either)
		publish_map_to_server(String(song.id))
		sent += 1
	Rhythia.trail("ranked maps waiting for their ranked version: %d, published from here: %d" % [stale.size(), sent])
	if sent > 0:
		Globals.notify(Globals.NOTIFY_INFO, "The server had an older version of %d ranked map%s. Your copy is the ranked one, so it's being published in its place." % [sent, "" if sent == 1 else "s"], "Ranked maps")

func _advance_publish_queue():
	if _publish_queue.size() == 0:
		return
	_start_map_publish(_publish_queue.pop_front())

func _start_map_publish(song_id: String):
	var song = Rhythia.registry_song.get_song_loose(song_id) if Rhythia.registry_song else false
	if not song or not ("filePath" in song):
		emit_signal("lobby_error", "Couldn't find that map locally to publish it.")
		_advance_publish_queue()
		return
	var f = File.new()
	if f.open(song.filePath, File.READ) != OK:
		emit_signal("lobby_error", "Couldn't open the map file to publish it.")
		_advance_publish_queue()
		return
	if f.get_len() > MAP_SEND_MAX_BYTES:
		# (the server refuses it, and reading a map that size can run the game out of memory)
		f.close()
		emit_signal("lobby_error", "This map is too big to publish: the server takes maps up to %d MB." % (MAP_SEND_MAX_BYTES / 1048576))
		_advance_publish_queue()
		return
	var bytes = f.get_buffer(f.get_len())
	f.close()
	_map_publish_b64 = Marshalls.raw_to_base64(bytes)
	_map_publish_song_id = song_id
	_map_publish_pos = 0
	_map_publish_active = true
	_map_publish_start_sent = false
	_map_publish_meta = {"total_bytes": bytes.size(), "name": song.name, "creator": song.creator, "difficulty": song.difficulty,
		# (the notes' fingerprint: a ranked map's file is only replaced by the ranked version, see _on_stale_ranked)
		"chart_hash": fresh_chart_hash(String(song.filePath))}
	_map_publish_last_progress_msec = OS.get_ticks_msec()
	if _client.get_connection_status() == NetworkedMultiplayerPeer.CONNECTION_DISCONNECTED:
		_connecting_intent = "generic"
		_last_connect_try = -100000 # publishing isn't rate-limited
		_connect_socket()

var _map_publish_next_attempt_msec: int = 0

func _process_map_publish_step():
	if not _map_publish_active:
		return
	if _client.get_connection_status() != NetworkedMultiplayerPeer.CONNECTION_CONNECTED:
		# Server unreachable, or the connection dropped mid-upload: give up with
		# an error instead of staying on "Uploading..." (and blocking every later
		# upload) until the game is restarted.
		if _map_publish_start_sent or OS.get_ticks_msec() - _map_publish_last_progress_msec >= 30000:
			_abort_map_publish("Couldn't reach the server to upload the map.")
		return
	if OS.get_ticks_msec() < _map_publish_next_attempt_msec:
		return

	if not _map_publish_start_sent:
		var start_err = _send({
			"type": "publish_map_start", "song_id": _map_publish_song_id,
			"total_bytes": _map_publish_meta.total_bytes, "client_id": Rhythia.cid,
			"name": _map_publish_meta.name, "creator": _map_publish_meta.creator, "difficulty": _map_publish_meta.difficulty,
			"chart_hash": String(_map_publish_meta.get("chart_hash", "")),
		})
		if start_err != OK:
			_map_publish_next_attempt_msec = OS.get_ticks_msec() + _MAP_CHUNK_RETRY_COOLDOWN_MSEC
			if OS.get_ticks_msec() - _map_publish_last_progress_msec < 15000:
				return
			_abort_map_publish("Failed to start publishing the map to the server.")
			return
		_map_publish_start_sent = true
		_map_publish_last_progress_msec = OS.get_ticks_msec()
		return

	var done = _map_publish_pos >= _map_publish_b64.length()
	var payload: Dictionary
	if done:
		payload = {"type": "upload_map_end", "song_id": _map_publish_song_id}
	else:
		var chunk_end = min(_map_publish_pos + _MAP_CHUNK_SIZE, _map_publish_b64.length())
		var chunk = _map_publish_b64.substr(_map_publish_pos, chunk_end - _map_publish_pos)
		payload = {"type": "upload_map_chunk", "song_id": _map_publish_song_id, "chunk": chunk}

	var send_err = _send(payload)
	if send_err != OK:
		_map_publish_next_attempt_msec = OS.get_ticks_msec() + _MAP_CHUNK_RETRY_COOLDOWN_MSEC
		if OS.get_ticks_msec() - _map_publish_last_progress_msec < 15000:
			return
		_abort_map_publish("Failed to publish the map to the server.")
		return

	_map_publish_last_progress_msec = OS.get_ticks_msec()
	if done:
		var finished_id = _map_publish_song_id
		_map_publish_active = false
		_map_publish_song_id = ""
		_map_publish_b64 = ""
		emit_signal("map_publish_complete", finished_id)
		_advance_publish_queue()
		return
	_map_publish_pos = payload.chunk.length() + _map_publish_pos
	emit_signal("map_publish_progress", _map_publish_song_id, _map_publish_pos, _map_publish_b64.length())

func _abort_map_publish(reason: String):
	var song_id = _map_publish_song_id
	_map_publish_active = false
	_map_publish_song_id = ""
	_map_publish_b64 = ""
	if song_id != "":
		_send({"type": "cancel_map_upload", "song_id": song_id})
	emit_signal("lobby_error", reason)
	_advance_publish_queue()

func get_map_publish_status(song_id: String):
	if song_id == "":
		return
	_ensure_connected_then_send({"type": "get_map_publish_status", "song_id": song_id})

func _finish_map_download(song_id: String):
	var full_b64 = PoolStringArray(_map_download_chunks).join("")
	_map_download_chunks = []
	_map_download_song_id = ""
	var bytes = Marshalls.base64_to_raw(full_b64)
	print("[furria] map_download_end ", song_id, " — decoded ", bytes.size(), " of ", _map_download_total_bytes, " declared bytes")
	if bytes.size() == 0:
		if watch_mode:
			end_watch("Their map didn't download.")
			return
		emit_signal("lobby_error", "Received an empty map download.")
		return
	if _map_download_total_bytes > 0 and bytes.size() < _map_download_total_bytes * 0.95:
		push_error("[furria] map download size mismatch: got %d, expected %d" % [bytes.size(), _map_download_total_bytes])
		if watch_mode:
			end_watch("Their map didn't download completely.")
			return
		emit_signal("lobby_error", "The map download was incomplete — try again.")
		return
	var dir = Directory.new()
	var path = "user://maps/%s.sspm" % song_id
	if _map_download_watch_only:
		dir.make_dir_recursive(WATCH_ONLY_DIR)
		path = "%s/%d%d.sspm" % [WATCH_ONLY_DIR, OS.get_unix_time(), randi() % 100000]
		_watch_only_maps.append([song_id, path])
	else:
		dir.make_dir_recursive("user://maps")
	var f = File.new()
	if f.open(path, File.WRITE) != OK:
		emit_signal("lobby_error", "Couldn't save the downloaded map.")
		return
	f.store_buffer(bytes)
	f.close()

	if Rhythia.registry_song:
		Rhythia.registry_song.check_and_remove_id(song_id)
	var song = Rhythia.registry_song.add_sspm_map(path) if Rhythia.registry_song else null
	print("[furria] add_sspm_map(", path, ") -> ", "OK" if song else "FAILED")
	if song and _map_download_watch_only and not _watch_only_maps.empty():
		_watch_only_maps[-1][0] = String(song.id) # (it's listed under the id in the file, which can differ from the one sent)
	if song:
		emit_signal("map_download_complete", song_id)

		if lobby_active and String(lobby_state.get("song_id", "")) == song_id:
			_send({"type": "map_ready", "song_id": song_id})
			_try_scroll_map_list(song_id)
			if _late_join_pending:
				_scene_transition_now()
	else:
		emit_signal("lobby_error", "Downloaded map failed to import.")

func all_players_ready() -> bool:
	for p in players:
		if not bool(p.get("map_ready", false)):
			return false
	return true

# Who to spectate: the best of those still playing (not you, not failed, not
# done, not joined late, not spectating someone themselves). If nobody is
# still playing, the best of those who didn't fail.
func get_first_place_peer_id() -> int:
	var candidates = []
	for p in players:
		var pid = int(p.get("peer_id", -1))
		if pid == local_peer_id or bool(p.get("failed", false)):
			continue
		if bool(p.get("finished", false)) or bool(p.get("late_join", false)) or int(p.get("spectate_target", -1)) != -1:
			continue
		candidates.append(p)
	if candidates.size() == 0:
		for p in players:
			if int(p.get("peer_id", -1)) != local_peer_id and not bool(p.get("failed", false)):
				candidates.append(p)
	if candidates.size() == 0:
		return -1
	candidates.sort_custom(self, "_sort_players_for_first")
	return int(candidates[0].get("peer_id", -1))

func _sort_players_for_first(a, b) -> bool:
	var acc_a = float(a.get("accuracy", 0.0))
	var acc_b = float(b.get("accuracy", 0.0))
	if acc_a != acc_b:
		return acc_a > acc_b
	var score_a = int(a.get("score", 0))
	var score_b = int(b.get("score", 0))
	if score_a != score_b:
		return score_a > score_b
	return String(a.get("name", "")) < String(b.get("name", ""))


# The name set on the website (savia_web profile.js): the server sends it when
# the game connects and again when it changes. It's the name in lobbies, chat
# and the menu; with none set, your Discord name comes back.
func _apply_server_name(msg: Dictionary):
	_apply_discord_name(Globals.s(msg.get("discord_name", "")).strip_edges())
	var custom := Globals.s(msg.get("custom_name", "")).strip_edges()
	var before := Globals.s(Rhythia.website_name)
	if custom == before:
		return
	Rhythia.website_name = custom
	if custom != "":
		player_name = custom
		_save_player_name()
	elif player_name == before:
		# the website name was taken away: your Discord name again
		var du = Rhythia.discord_user if typeof(Rhythia.discord_user) == TYPE_DICTIONARY else {}
		var nm := Globals.s(du.get("display_name", ""))
		player_name = nm if nm != "" else Globals.s(du.get("username", "Player"))
		_save_player_name()
	Rhythia.emit_signal("discord_login_changed") # (the menu shows names again)

# Your Discord name as the server has it now (it asks Discord): the copy saved
# at Discord sign-in stayed old after a name change on Discord, and so did
# your name in the menu.
func _apply_discord_name(dn: String):
	if dn == "" or typeof(Rhythia.discord_user) != TYPE_DICTIONARY or not Rhythia.discord_user.has("id"):
		return
	var old_dn := Globals.s(Rhythia.discord_user.get("display_name", ""))
	if old_dn == "":
		old_dn = Globals.s(Rhythia.discord_user.get("username", ""))
	if old_dn == dn:
		return
	Rhythia.discord_user["display_name"] = dn
	Rhythia._save_discord_profile()
	if Globals.s(Rhythia.website_name) == "" and (player_name == old_dn or player_name == "Player"):
		player_name = dn
		_save_player_name()
	Rhythia.emit_signal("discord_login_changed")

func _handle_message(msg: Dictionary):
	if Globals.s(msg.get("type", "")).begins_with("collab_") or Globals.s(msg.get("type", "")).begins_with("cmap_"):
		emit_signal("collab_event", msg) # (the map editor's collab handles these)
		return
	if Globals.s(msg.get("type", "")).begins_with("sd_"):
		emit_signal("dungeon_event", msg)
		return
	if Globals.s(msg.get("type", "")).begins_with("vdeafen_"):
		emit_signal("vdeafen_event", msg)
		return
	if Globals.s(msg.get("type", "")).begins_with("sm_"):
		emit_signal("steal_event", msg)
		return
	match Globals.s(msg.get("type", "")):
		"auth_ok", "display_name_changed":
			if msg.has("staff"):
				i_am_staff = bool(msg.get("staff"))
				Rhythia.is_staff = i_am_staff
			if msg.has("tester"):
				Rhythia.set_site_tester(bool(msg.get("tester"))) # (a tester on the website: test builds)
			if msg.has("perms"):
				_set_perms(msg.get("perms"))
			if msg.has("game_admin"):
				game_admin = bool(msg.get("game_admin"))
			if msg.get("player_number") != null:
				my_player_number = int(msg.get("player_number")) # (the Profile page falls back to it)
			_apply_server_name(msg)
			if Globals.s(msg.get("type", "")) == "auth_ok":
				_send({"type": "social_get"}) # (friends and blocked: social_state)
				# (asked again now that the server knows who this is: the first answer, from
				# before signing in, has neither your days nor whether you pick the maps)
				# (no client_id on it: the server knows this connection by now, and an id sent
				# again made it look the connection up a second time, as an older game's)
				_send({"type": "get_advent"})
				_signed_in = true
				_dm_start()
			if msg.has("chat_banned"):
				chat_ban_words = Globals.s(msg.get("chat_ban_left_words", ""))
				_set_chat_ban(bool(msg.get("chat_banned")), msg.get("chat_ban_left_ms"))
		"chat_ban":
			chat_ban_words = Globals.s(msg.get("left_words", ""))
			_set_chat_ban(bool(msg.get("banned", false)), msg.get("left_ms"))
		"lobby_created":
			lobby_code = Globals.s(msg.get("code", ""))
			local_peer_id = int(msg.get("peer_id", -1))
			is_host = true
			lobby_active = true

			if Rhythia.selected_song != null:
				set_lobby_song(Rhythia.selected_song)
			push_current_mods()
			enforce_mp_hitwindow()
			emit_signal("lobby_created", lobby_code)
			emit_signal("lobby_state_changed")
		"lobby_joined":
			lobby_code = Globals.s(msg.get("code", ""))
			local_peer_id = int(msg.get("peer_id", -1))
			is_host = false
			lobby_active = true
			_late_join_pending = bool(msg.get("started", false))
			if bool(msg.get("watch", false)):
				# from the Spectate tab: watching one player (in their lobby, or
				# a watch room the server makes around a solo player)
				watch_mode = true
				watch_target_name = Globals.s(msg.get("target_name", ""))
				_spectate_load_target = int(msg.get("target_peer", -1))
				_watch_first_load = true
				# their mods (speed!) come with the next state: always put on, also
				# when switching to them from inside the last song you watched
				# (skipped then, the song ran at your speed: 1x for their 1.45x)
				_watch_mods_pending = true
				# (switching to someone else: their map is checked again, and the
				# last player's look isn't used for them)
				_map_readiness_checked_song_id = ""
				player_view_settings.erase(_spectate_load_target)
				# the song scene starts loading now, while their settings and
				# files come (songload finds it ready)
				RQueue.queue_resource("res://scenes/song.tscn")
				_watch_requested_at = 0
				if watch_target_name != "":
					follow_name = watch_target_name
				if _watch_cancelled:
					_watch_cancelled = false
					_send({"type": "stop_watching"})
					_finish_watch_locally()
					return
			enforce_mp_hitwindow()
			emit_signal("lobby_joined", lobby_code)
			emit_signal("lobby_state_changed")
		"lobby_state":
			if not lobby_active:
				return # (a lobby you just left)
			lobby_state = msg.get("state", lobby_state)
			players = msg.get("players", players)
			var specs = msg.get("spectators", [])
			lobby_spectators = specs if specs is Array else []

			for p in players:
				if int(p.get("peer_id", -1)) == local_peer_id:
					is_host = bool(p.get("is_host", is_host))

			if not is_host:
				_apply_mods_locally(lobby_state.get("mods", {}), _watch_mods_pending)
				_apply_watch_spin(lobby_state.get("mods", {}))
				if not lobby_state.get("mods", {}).empty():
					_watch_mods_pending = false
			_check_map_readiness()
			_try_scroll_map_list(String(lobby_state.get("song_id", "")))
			emit_signal("lobby_state_changed")
		"game_started":
			lobby_state = msg.get("state", lobby_state)
			Rhythia.coop_now = coop_on() # (co-op: never sent as a pass)
			print("[furria] applying mods before transition: ", lobby_state.get("mods", {}))
			if not is_host:
				_apply_mods_locally(lobby_state.get("mods", {}))
				_apply_watch_spin(lobby_state.get("mods", {}))
			enforce_mp_hitwindow() # (55 or 58 ms in multiplayer)
			# the host's lead-in, for this game only (the host: their own)
			var host_lead: float = float(lobby_state.get("mods", {}).get("lead_in_ms", Rhythia.LOBBY_LEAD_IN_MS))
			Rhythia.apply_lobby_lead_in(Rhythia.lead_in_ms if is_host else host_lead)
			print("[furria] Rhythia.mod_speed_level after apply: ", Rhythia.mod_speed_level)
			var t = get_tree().create_timer(0.4)
			t.connect("timeout", self, "_scene_transition_now")
			emit_signal("game_started")
		"skip_triggered":
			emit_signal("skip_triggered", float(msg.get("target_ms", 0)))
		"error":
			var reason := Globals.s(msg.get("reason", "Unknown error"))
			if reason.find("Unknown message type") != -1 or reason.find("hello") != -1 or reason.find("presence") != -1:
				# an older server without the Spectate tab: nothing to show
				if reason.find("hello") != -1 or reason.find("presence") != -1:
					_set_presence_supported(0)
				return
			if watch_mode and not lobby_active:
				_finish_watch_locally()
			emit_signal("lobby_error", reason)
			if not lobby_active:
				close_lobby()
				emit_signal("lobby_state_changed") # e.g. a failed join: the panel kept saying "Joining lobby..."
		"player_settings":
			var sp = int(msg.get("peer_id", -1))
			var ss = msg.get("settings", null)
			player_view_settings[sp] = ss if ss is Dictionary else {}
			fetch_spectate_assets(player_view_settings[sp])
			emit_signal("player_settings_received", sp)
			if _watch_wait_t > 0.0 and watch_mode and sp == _spectate_load_target:
				if not has_player_settings(sp) or spectate_assets_ready():
					# (none to wait for: an empty answer loads straight away too)
					_watch_wait_t = 0.0
					_scene_transition_now()
				else:
					_watch_wait_t = max(_watch_wait_t, SPECTATE_ASSET_WAIT) # (their border / mesh downloading)
		"coop_hits":
			var hn = msg.get("n", [])
			var mn = msg.get("m", [])
			emit_signal("coop_received", int(msg.get("peer_id", -1)), hn if hn is Array else [], mn if mn is Array else [])
		"live_state":
			var peer_id = int(msg.get("peer_id", -1))
			_live_state_cache[peer_id] = msg
			if peer_id != local_peer_id and coop_on():
				var lp = msg.get("pts", null)
				emit_signal("coop_partner_pts", peer_id, lp if lp is Array and lp.size() >= 3 else [float(msg.get("ms", 0.0)), float(msg.get("x", 0.0)), float(msg.get("y", 0.0))])
			emit_signal("live_state_received",
				peer_id, float(msg.get("x", 0)), float(msg.get("y", 0)), int(msg.get("combo", 0)), int(msg.get("combo_level", 1)),
				int(msg.get("score", 0)), int(msg.get("hits", 0)), int(msg.get("misses", 0)), int(msg.get("total_notes", 0)),
				float(msg.get("energy_pct", 0.0)), float(msg.get("lvl_progress_pct", 0.0)), float(msg.get("ms", 0.0)))
		"player_failed":
			var fp = int(msg.get("peer_id", -1))
			for p in players:
				if int(p.get("peer_id", -1)) == fp:
					p["failed"] = true
			emit_signal("player_failed", fp)
		"player_missing_map":
			var mmp = int(msg.get("peer_id", -1))
			for p in players:
				if int(p.get("peer_id", -1)) == mmp:
					p["missing_map"] = true
			emit_signal("player_missing_map", mmp)
		"request_map_upload":
			var upload_song_id = Globals.s(msg.get("song_id", ""))
			print("[furria] received request_map_upload for ", upload_song_id)
			if upload_song_id != "" and bool(msg.get("watch", false)) and not bool(Rhythia.get("share_maps_with_spectators")) and not bool(msg.get("private", false)):
				# someone watching from the Spectate tab doesn't have the map:
				# not sent (Settings > Online > Share My Maps With Spectators).
				# A newer server asks for a private copy instead ("private"): it
				# keeps that in memory for the watch only, so that one is sent.
				_send({"type": "decline_map_upload", "song_id": upload_song_id})
			elif upload_song_id != "":
				_start_map_upload(upload_song_id)
		"map_download_start":
			_map_download_song_id = Globals.s(msg.get("song_id", ""))
			_map_download_chunks = []
			_map_download_chars_received = 0
			_map_download_total_bytes = int(msg.get("total_bytes", 0))
			_map_download_watch_only = bool(msg.get("watch_only", false))
			print("[furria] map_download_start ", _map_download_song_id, " (", _map_download_total_bytes, " bytes)")
			emit_signal("map_download_started", _map_download_song_id)
			emit_signal("map_download_progress", _map_download_song_id, 0, _map_download_total_bytes)
		"map_download_chunk":
			if Globals.s(msg.get("song_id", "")) == _map_download_song_id:
				var chunk_str = Globals.s(msg.get("chunk", ""))
				_map_download_chunks.append(chunk_str)
				_map_download_chars_received += chunk_str.length()
				var approx_bytes = int(_map_download_chars_received * 0.75)
				emit_signal("map_download_progress", _map_download_song_id, approx_bytes, _map_download_total_bytes)
		"map_download_end":
			var dl_song_id = Globals.s(msg.get("song_id", ""))
			if dl_song_id == _map_download_song_id and dl_song_id != "":
				_finish_map_download(dl_song_id)
		"map_unavailable":
			print("[furria] map_unavailable: ", Globals.s(msg.get("reason", "")))
			if watch_mode:
				end_watch("Couldn't get their map: " + Globals.s(msg.get("reason", "it isn't available.")))
				return
			emit_signal("lobby_error", Globals.s(msg.get("reason", "That map isn't available.")))
		"server_hello":
			var feats = msg.get("features", [])
			_set_presence_supported(1 if (feats is Array and feats.has("presence")) else 0)
			collab_supported = feats is Array and feats.has("collab")
			collab_maps_supported = feats is Array and feats.has("collab_maps")
			replay_vr_supported = feats is Array and feats.has("replay_vr")
			replay_vr_hand_supported = feats is Array and feats.has("replay_vr_hand")
			translate_supported = feats is Array and feats.has("translate")
			dms_supported = feats is Array and feats.has("dms")
			find_supported = feats is Array and feats.has("player_find")
			_news_supported = feats is Array and feats.has("announcements")
			_hello_seen = true
			_dm_start()
			# reconnected in the middle of a song (a network blip, a server
			# restart): the server lost your settings with the old connection,
			# so whoever starts watching would see it their own way
			if presence_supported == 1 and Rhythia.in_map and not lobby_active and not watch_mode and not _solo_settings_sent:
				call_deferred("send_solo_view_settings", true)
		"view_settings_wanted":
			# (someone started watching and the server has no settings of yours)
			if Rhythia.in_map and not lobby_active and not watch_mode:
				send_solo_view_settings(true)
		"online_players":
			var lst = msg.get("players", [])
			online_players = lst if lst is Array else []
			if _solo_song():
				_drop_online_list() # (see there)
			# (a list without "you" doesn't make you nobody: the number is kept)
			if msg.get("you") != null and int(msg.get("you")) > 0:
				my_player_number = int(msg.get("you"))
			if _number_probe:
				# (the list was only asked for to learn your number: no more of it,
				# unless a page wants it by now)
				_number_probe = false
				if not _online_subscribed and _connected():
					_send({"type": "unsubscribe_online"})
			i_am_staff = bool(msg.get("you_staff", false))
			Rhythia.is_staff = i_am_staff
			if msg.has("you_perms"):
				_set_perms(msg.get("you_perms"))
			emit_signal("online_players_received", online_players, my_player_number)
			_check_follow(online_players)
		"spectate_denied":
			_watch_requested_at = 0
			_watch_cancelled = false
			if watch_mode and not lobby_active:
				_finish_watch_locally()
			emit_signal("spectate_denied", Globals.s(msg.get("reason", "You can't watch them right now.")))
		"watch_ended":
			var why := Globals.s(msg.get("reason", ""))
			if why == "disabled":
				follow_number = -1 # (they don't want spectators: no following either)
			var again := follow_number
			end_watch(Globals.s(msg.get("text", "They stopped playing.")))
			# they restarted the map: watch the new play right away (once the
			# menu is back), not when the online list next says they're playing
			if why == "restarted" and again > 0:
				_rewatch_after_restart(again)
		"watchers_changed":
			var was := watchers_count
			watchers_count = int(msg.get("count", 0))
			var nm = msg.get("names", [])
			watcher_names = nm if nm is Array else []
			if watchers_count != was:
				Rhythia.trail("watched by %d (was %d)" % [watchers_count, was])
			if watchers_count > 0 and was == 0 and Rhythia.in_map:
				# so they see it your way (playing alone, the server has had them
				# since the song started and gives them to whoever watches: sending
				# them again mid-song only made the game stutter)
				if lobby_active or not _solo_settings_sent:
					send_view_settings(true)
				var game = get_tree().current_scene.find_node("Game", true, false) if get_tree().current_scene else null
				if game != null and game.has_method("_sync_lobby_stats"):
					game._sync_lobby_stats()
			if watchers_count > was and not watcher_names.empty():
				pass # (no pop-up: the Spectators list in the top left shows who's watching)
			emit_signal("watchers_changed", watchers_count, watcher_names)
		"round_ended":
			if watch_mode:
				end_watch("The round ended.")
				return
			emit_signal("round_ended")
		"all_players_loaded":
			emit_signal("all_players_loaded")
		"lobby_closed":
			if watch_mode:
				end_watch("The lobby closed.")
				return
			close_lobby()
		"social_state":
			_on_social_state(msg)
		"dm_message":
			_on_dm_message(msg)
		"dm_list":
			_on_dm_list(msg)
		"dm_history":
			_on_dm_history(msg)
		"dm_unread":
			# (read on another copy of the game)
			var dm_c = dm_conversation(int(msg.get("number", 0)))
			if dm_c != null:
				dm_c.unread = int(msg.get("unread", 0))
			dm_unread_total = int(msg.get("total", 0))
			emit_signal("dm_list_changed")
		"dm_result":
			if not bool(msg.get("ok", false)) and Globals.s(msg.get("error", "")) != "":
				Globals.notify(Globals.NOTIFY_WARN, Globals.s(msg.get("error", "")), "Direct message")
		"player_found":
			var pf = msg.get("players")
			emit_signal("players_found", Globals.s(msg.get("q", "")), pf if pf is Array else [])
		"announcements":
			_on_announcements(msg)
		"social_result":
			if not bool(msg.get("ok", false)) and Globals.s(msg.get("error", "")) != "":
				Globals.notify(Globals.NOTIFY_WARN, Globals.s(msg.get("error", "")), "Friends")
			elif Globals.s(msg.get("message", "")) != "":
				Globals.notify(Globals.NOTIFY_SUCCEED, Globals.s(msg.get("message", "")), "Friends")
		"chat_message":
			var lm_peer_id = int(msg.get("peer_id", -1))
			_note_chat_author(Globals.s(msg.get("id", "")), msg.get("player_number"))
			_chat_in({kind = "lobby", who = lm_peer_id, name = Globals.s(msg.get("name", "")), text = Globals.s(msg.get("text", "")), ts = float(msg.get("ts", 0)), mid = Globals.s(msg.get("id", ""))}, lm_peer_id != local_peer_id)
		"global_chat_message":
			var gm_client_id = Globals.s(msg.get("client_id", ""))
			_note_chat_author(Globals.s(msg.get("id", "")), msg.get("player_number"))
			_chat_in({kind = "global", who = gm_client_id, name = Globals.s(msg.get("name", "")), text = Globals.s(msg.get("text", "")), ts = float(msg.get("ts", 0)), mid = Globals.s(msg.get("id", "")), rngdle = bool(msg.get("rngdle", false))}, gm_client_id != Rhythia.cid)
		"translated":
			_chat_translated(msg)
		"chat_reactions":
			_on_chat_reactions(msg)
		"chat_deleted":
			_on_chat_deleted(Globals.s(msg.get("id", "")))
		"staff_result":
			Globals.notify(Globals.NOTIFY_SUCCEED if bool(msg.get("ok", false)) else Globals.NOTIFY_WARN, Globals.s(msg.get("text", "")), "Chat")
		"announcement":
			var announce_text = Globals.s(msg.get("text", ""))
			var announce_from = Globals.s(msg.get("from_name", ""))
			emit_signal("announcement_received", announce_text, announce_from, float(msg.get("ts", 0)))
			if announce_text != "":
				announcements.append({text = announce_text, from_name = announce_from, ts = float(msg.get("ts", 0))})
				while announcements.size() > 50:
					announcements.pop_front()
				emit_signal("announcements_changed")
			if Rhythia.in_map:
				_pending_announcement = {"text": announce_text, "from_name": announce_from}
			else:
				_show_announcement_banner(announce_text, announce_from)
		"public_lobbies":
			emit_signal("public_lobbies_received", msg.get("lobbies", []))
		"casino":
			# (a duel challenge while the casino isn't open: said, so it is seen)
			if Globals.s(msg.get("op", "")) == "nudge" and Globals.s(msg.get("note", "")) != "" and get_tree().root.find_node("CasinoLayer", true, false) == null:
				Globals.notify(Globals.NOTIFY_INFO, Globals.s(msg.note).substr(0, 200) + " (/casino in the chat)", "Casino", 8)
			emit_signal("casino_update", msg)
		"cards":
			var cl = msg.get("cards", [])
			emit_signal("cards_received", cl if cl is Array else [], Globals.s(msg.get("chosen", "default")))
		"card_set":
			emit_signal("card_message", "Your card is set.", true)
		"card_denied":
			emit_signal("card_message", Globals.s(msg.get("reason", "You can't use that card.")), false)
		"card_code":
			# A secret code's answer (Inventory & Misc > Codes). What it unlocked
			# gets a notice, once: a card the player had already (the same code
			# typed again) is only said in the page. An older server doesn't say
			# which are new (is_new): everything counts as new then.
			var code_cards: Array = msg.get("cards", []) if msg.get("cards") is Array else []
			if bool(msg.get("ok", false)):
				var fresh := []
				var had := []
				for c in code_cards:
					if not (c is Dictionary):
						continue
					var cname: String = Globals.s(c.get("name", "Card"))
					if bool(c.get("is_new", true)):
						fresh.append(cname)
						var with_frame: bool = c.get("frame") is Dictionary
						Globals.notify(Globals.NOTIFY_SUCCEED, ("The %s card and its frame are yours. Pick them in Inventory & Misc." if with_frame else "The %s card is yours. Pick it in Inventory & Misc > Cards.") % cname, "Unlocked!", 8)
					else:
						had.append(cname)
				var said := []
				if not fresh.empty():
					said.append("Unlocked: %s!" % PoolStringArray(fresh).join(", "))
				if not had.empty():
					said.append("You already have: %s." % PoolStringArray(had).join(", "))
				var code_text: String = PoolStringArray(said).join(" ") if not said.empty() else "That code is right, but there is nothing new in it for you."
				emit_signal("card_message", code_text, not fresh.empty())
				emit_signal("code_result", true, code_text, code_cards)
			else:
				var why: String = Globals.s(msg.get("reason", "That code doesn't unlock anything."))
				emit_signal("card_message", why, false)
				emit_signal("code_result", false, why, [])
		"frames":
			var fl = msg.get("frames", [])
			emit_signal("frames_received", fl if fl is Array else [], Globals.s(msg.get("chosen", "default")))
		"frame_set":
			emit_signal("frame_message", "Your frame is set.", true)
			emit_signal("my_frame_changed", msg.get("frame"))
		"frame_denied":
			emit_signal("frame_message", Globals.s(msg.get("reason", "You can't use that frame.")), false)
		"lobby_invite":
			Rhythia.trail("lobby invite received")
			_on_lobby_invite(msg)
		"invite_result":
			if bool(msg.get("ok", false)):
				Globals.notify(Globals.NOTIFY_SUCCEED, "Invited %s to your lobby." % Globals.s(msg.get("name", "them")), "Lobby invite")
			else:
				Globals.notify(Globals.NOTIFY_WARN, Globals.s(msg.get("reason", "Couldn't invite them.")), "Lobby invite")
		"game_admin":
			game_admin = bool(msg.get("on", false)) # (an owner gave or took it: at once)
		"ranker_status":
			if msg.has("staff"):
				i_am_staff = bool(msg.get("staff"))
				Rhythia.is_staff = i_am_staff
			if msg.has("tester"):
				Rhythia.set_site_tester(bool(msg.get("tester")))
			if msg.has("perms"):
				_set_perms(msg.get("perms"))
			if msg.has("game_admin"):
				game_admin = bool(msg.get("game_admin"))
			emit_signal("ranker_status_received", bool(msg.get("is_ranker", false)))
			# (every game, not just a ranker's: whoever has the ranked version fixes it)
			if not _stale_asked_once:
				_stale_asked_once = true
				ask_stale_ranked()
		"map_rank_info":
			emit_signal("map_rank_info_received", Globals.s(msg.get("song_id", "")), bool(msg.get("ranked", false)), int(msg.get("xp", 0)), Globals.s(msg.get("content_hash", "")))
		"my_map_stats":
			emit_signal("my_map_stats_received", Globals.s(msg.get("song_id", "")), bool(msg.get("has_passed", false)), int(msg.get("best_xp", 0)), int(msg.get("best_sp", 0)))
		"client_id_rotated":
			Rhythia.apply_rotated_client_id(Globals.s(msg.get("new_client_id", "")))
		"ranked_maps":
			# each ranked map's SP value and when it was ranked (newer servers)
			if msg.get("maps") is Array:
				ranked_map_info = {}
				for m in msg.maps:
					if m is Dictionary:
						ranked_map_info[Globals.s(m.get("song_id", ""))] = {"xp": float(m.get("xp", 0)), "ranked_at": float(m.get("ranked_at", 0))}
			emit_signal("ranked_maps_received", msg.get("song_ids", []))
		"motd":
			motd_song_id = Globals.s(msg.get("song_id", ""))
			motd_name = Globals.s(msg.get("song_name", ""))
			motd_day = Globals.s(msg.get("day", ""))
			motd_completed = bool(msg.get("completed", false))
			motd_count = int(msg.get("count", 0))
			emit_signal("motd_changed")
		"advent":
			advent = msg
			_advent_days = {}
			for d in msg.get("days", []):
				if d is Dictionary and bool(d.get("unlocked", false)) and Globals.s(d.get("song_id", "")) != "":
					_advent_days[Globals.s(d.song_id)] = int(d.get("day", 0))
			# (a test build's Christmas menu and song come and go with what the server says,
			# its pretend switch included: Seasonal.gd)
			var S = load("res://scripts/ui/menu/Seasonal.gd")
			if S.set_server(bool(msg.get("on", false))):
				Rhythia.emit_signal("wave_menu_changed", Rhythia.wave_menu)
				get_tree().call_group("menu_song", "_season_changed")
			emit_signal("advent_changed")
			# (the test server, told once to whoever can switch its pretending: where the switch is)
			if bool(msg.get("test", false)) and bool(msg.get("can_pick", false)) and not _advent_told:
				_advent_told = true
				var td: int = int(msg.get("test_day", 0))
				Globals.notify(Globals.NOTIFY_INFO, "Test server: %s. The green Christmas button beside the map search opens the calendar; the pretend switch is its bottom row." % (("pretending it's %d December" % td) if td > 0 else "pretending is off"), "Christmas (test)")
		"advent_pick":
			emit_signal("advent_pick_result", bool(msg.get("ok", false)), Globals.s(msg.get("error", "")), Globals.s(msg.get("song_name", "")))
		"admin_motd_ok":
			emit_signal("admin_motd_result", true, "")
		"admin_motd_list":
			emit_signal("motd_list_received", Globals.s(msg.get("op", "")), bool(msg.get("ok", false)), Globals.s(msg.get("error", "")), Globals.s(msg.get("song_name", "")), msg.list if msg.get("list") is Array else [])
		"admin_motd_denied":
			emit_signal("admin_motd_result", false, Globals.s(msg.get("reason", "")))
		"unpublished_ranked_maps":
			# (asked for by the game itself, for the stale ones only: the ranker's
			# "missing maps" button isn't answered then)
			if _stale_only_asked:
				_stale_only_asked = false
			else:
				emit_signal("unpublished_ranked_maps_received", msg.get("song_ids", []))
			_on_stale_ranked(msg.get("stale", []))
		"set_map_rank_ok":
			emit_signal("set_map_rank_result", true, Globals.s(msg.get("song_id", "")), int(msg.get("xp", 0)))
			# (ranked with other notes than the server's file has: publish this copy)
			ask_stale_ranked()
		"rank_denied":
			emit_signal("set_map_rank_result", false, "", 0)
		"map_publish_status":
			emit_signal("map_publish_status_received", Globals.s(msg.get("song_id", "")), bool(msg.get("published", false)))
		"admin_denied":
			emit_signal("lobby_error", "Admin action denied — check your admin key.")

func _scene_transition_now():
	if not lobby_active:
		return
	if _late_join_pending and (_spectate_load_target == -1 or _watch_first_load):
		_watch_first_load = false
		var spec = load("res://scripts/SpectateSettings.gd")
		var first = _spectate_load_target if (watch_mode and _spectate_load_target != -1) else get_first_place_peer_id()
		if spec.prefer_theirs() and first != -1 and has_player_settings(first):
			spec.apply(player_view_settings[first], first)
	if lobby_state.has("song_id") and lobby_state.song_id != "":
		var song = Rhythia.registry_song.get_song_loose(String(lobby_state.song_id)) if Rhythia.registry_song else null
		var _n_notes: int = -1
		if song:
			Rhythia.lock_song_notes(song) # the star rater may be reading this map's notes
			var got = song.read_notes()
			Rhythia.unlock_song_notes(song)
			_n_notes = got.size() if got is Array else 0
		if song and _n_notes == 0:
			print("[furria] cached song ", lobby_state.song_id, " has 0 notes — treating as missing, re-requesting")
			if song.note_count <= 0:
				_send({"type": "report_corrupt_map", "song_id": lobby_state.song_id})
			if Rhythia.registry_song:
				Rhythia.registry_song.check_and_remove_id(lobby_state.song_id)
			song = null
		if song:
			Rhythia.selected_song = song
			if not watch_mode:
				# (watching: the menu is about to go, so it isn't rebuilt for
				# this map, nor its stars worked out, while the song loads)
				Rhythia.emit_signal("selected_song_changed", song)
		else:
			emit_signal("lobby_error", "You don't have this map — downloading it now...")
			report_missing_map()
			request_map(lobby_state.song_id)
			return
	get_tree().change_scene("res://scenes/loaders/songload.tscn")


# --- Online, and the Spectate tab --------------------------------------------------
# Servers from Savia server 2.1 on keep a list of who's online and what they
# play, and let anyone watch anyone (in a lobby or not). The game says hello
# when it connects; a server that answers with server_hello gets a lasting
# connection and your presence (menu / playing what, spectators allowed),
# re-sent whenever it changes. Older servers just see the hello and nothing
# changes for them.
#
# Watching from the Spectate tab looks to the rest of the game like a late
# join into a lobby (lobby_joined with watch): the spectate code in HUD.gd
# works as it is. watch_mode marks it; the menu loading (menuload.gd) ends
# it, and the server saying it ended brings you back to the menu, with your
# own mods back.
#
# When someone watches you outside a lobby (watchers_count > 0), the game
# sends your live state, stats and display settings as it does in a lobby.

var presence_supported: int = -1 # -1 not known yet, 0 no, 1 yes
var online_players: Array = []
var my_player_number: int = -1
var watch_mode: bool = false
var i_am_staff: bool = false # Owner / Administrator: may watch players with spectators off (Spectate anyway)
var lobby_spectators: Array = [] # lobby_state.spectators: {peer_id, name, target}
var watch_target_name: String = ""
var watchers_count: int = 0
var watcher_names: Array = []
var _watch_first_load: bool = false
var _watch_wait_t: float = 0.0
var reopen_spectate_tab: bool = false # the menu opens on the Spectate tab after watching
var _watch_mods_backup = null
var _watch_mods_pending := false # a new watch: its first mods go on whatever (_apply_mods_locally force)
var _online_subscribed: bool = false
var _presence_sent: String = ""
var _presence_t: float = 0.0
var _presence_hello_t: float = -1.0
var _presence_retry_t: float = 3.0 # the first connect, a moment after the game starts
var _presence_failures: int = 0

# --- co-op lobbies (NoteManager's co-op part) ------------------------------------
# Two players, one play (two at most: the server keeps a third out). The mode
# says how the notes are shared: "any", "alternate" or "sides".
var _pending_coop := false
var _pending_coop_mode := "any"
const COOP_MODES := ["any", "alternate", "sides"]
const COOP_MODE_NAMES := {"any": "Any note", "alternate": "Take turns", "sides": "Left / right halves"}

func coop_on() -> bool:
	return lobby_active and bool(lobby_state.get("coop", false))

# Co-op: everyone plays with the host's hit window (55 or 58 ms; anything else
# or none from an older host: 55), scaled with speed if the host's is.
# -> [ms, scaled with speed]. NoteManager uses it for the round; your own
# setting isn't changed.
func coop_hitwindow() -> Array:
	var m = lobby_state.get("mods", {})
	var hw := 55.0
	var with_speed := true
	if m is Dictionary:
		var v = m.get("hitwindow_ms", 55.0)
		if (v is float or v is int) and is_equal_approx(float(v), 58.0):
			hw = 58.0
		with_speed = bool(m.get("speed_hitwindow", true))
	return [hw, with_speed]

func coop_mode() -> String:
	var m := String(lobby_state.get("coop_mode", "any"))
	return m if m in COOP_MODES else "any"

# the players' peer ids in order: a player's slot is their place in it (0 first)
func _coop_peers() -> Array:
	var ids := []
	for p in players:
		var pid := int(p.get("peer_id", -1))
		if pid >= 0:
			ids.append(pid)
	ids.sort()
	return ids

func coop_slot() -> int:
	return coop_slot_of(local_peer_id)

func coop_slot_of(peer_id: int) -> int:
	var i: int = _coop_peers().find(peer_id)
	return i if i >= 0 else 0

func coop_count() -> int:
	return _coop_peers().size()

func coop_peer_name(peer_id: int) -> String:
	for p in players:
		if int(p.get("peer_id", -1)) == peer_id:
			return Globals.s(p.get("name", "Player"))
	return "Player"

# how often the others' cursors come in a co-op round (the server's
# lobbies.js coopGapMs): every update up to 4 players, then less often
func coop_gap_ms() -> int:
	var n := coop_count()
	if n <= 4:
		return 0
	return int(min(500.0, round(33.0 * n / 4.0)))

func coop_partner_name() -> String:
	for p in players:
		if int(p.get("peer_id", -1)) != local_peer_id:
			return Globals.s(p.get("name", "Partner"))
	return "Partner"

# the host: co-op on or off, and its mode (before a round)
func set_coop(on: bool, mode: String = ""):
	var msg := {"type": "set_coop", "on": on}
	if mode != "":
		msg["mode"] = mode
	_send(msg)

func send_coop(hits: Array, misses: Array):
	if not coop_on() or (hits.empty() and misses.empty()):
		return
	var msg := {"type": "coop_hits", "n": hits}
	if not misses.empty():
		msg["m"] = misses
	_send(msg)

# sending your play to whoever watches you (in a lobby, or watched alone)
func broadcasting() -> bool:
	if lobby_active:
		return not watch_mode
	return watchers_count > 0

# Your player number comes with the list of who's online, which is only asked
# for while a page that shows it is open (Spectate, Online). Things that are
# yours by your number (a hand in Settings > VR only player #3 has) were
# therefore missing until you had opened one of those pages. So the list is
# asked for once after connecting, just for the number, and stopped again.
var _number_probe := false
func _ask_my_number():
	if my_player_number > 0 or _number_probe or Rhythia.cid == "" or presence_supported != 1 or not _connected():
		return
	if _online_subscribed:
		return # (the list is coming anyway)
	_number_probe = true
	# (with your id: the server answers "you" only to a connection it knows)
	_send({"type": "subscribe_online", "client_id": Rhythia.cid})

func _set_presence_supported(v: int):
	if presence_supported == v:
		if v == 1:
			_ask_my_number() # (connected again: asked again if it's still not known)
		return
	presence_supported = v
	if v == 1:
		_presence_failures = 0
		_send_presence(true)
		if _online_subscribed:
			_send({"type": "subscribe_online"})
		_ask_my_number()
	emit_signal("presence_support_changed", v == 1)

func _connected() -> bool:
	return _client.get_connection_status() == NetworkedMultiplayerPeer.CONNECTION_CONNECTED

# The servers can't be reached: the game's connection to them (it's kept open
# all the time, and tried again when it's lost) has been down for a while, or
# this is a page that can't reach them at all. Maps show their offline RP
# then, whatever the Show RP on Maps setting says (Savia.map_rp_shown).
const OFFLINE_AFTER := 12.0
var servers_offline := false
var _unreached_t := 0.0
var _embedded := -1
func _offline_tick(delta: float):
	var off := false
	if _connected():
		_unreached_t = 0.0
	elif presence_supported == 0:
		_unreached_t = 0.0 # (an older server: only connected to when needed, so no telling)
	else:
		_unreached_t += delta
		off = _unreached_t >= OFFLINE_AFTER
	if not off:
		if _embedded < 0: # (asked of the page once)
			_embedded = 1 if Online.is_embedded() else 0
		off = _embedded == 1
	if off != servers_offline:
		servers_offline = off
		if Rhythia != null:
			Rhythia.emit_signal("show_map_rp_changed") # (the map's screen redoes its RP line)

func _presence_tick(delta: float):
	if Rhythia == null or String(Rhythia.cid) == "":
		return
	if _connected():
		if presence_supported == -1:
			if _presence_hello_t < 0.0:
				_presence_hello_t = 0.0
			_presence_hello_t += delta
			if _presence_hello_t > 8.0:
				_set_presence_supported(0) # no answer: an older server
		_presence_t += delta
		if _presence_t >= 1.0:
			_presence_t = 0.0
			_send_presence(false)
		if _watch_wait_t > 0.0:
			_watch_wait_t -= delta
			if _watch_wait_t <= 0.0 and watch_mode:
				_scene_transition_now() # (their settings didn't come: yours)
		return
	_presence_hello_t = -1.0
	_presence_sent = ""
	if presence_supported == 0:
		return # an older server: connects only when needed, as before
	if _client.get_connection_status() == NetworkedMultiplayerPeer.CONNECTION_CONNECTING:
		return
	# Not in the middle of a song you play by yourself: starting a connection
	# takes the game's own thread for a moment (7 to 16 ms on a computer, more
	# on a headset or a phone), a stutter every time it's tried, and with the
	# server out of reach it was tried again and again through the song. It
	# is tried when the song is over. (A lobby's round or watching someone
	# needs the connection now: tried as before.)
	if Rhythia.in_map and not lobby_active and not watch_mode:
		return
	_presence_retry_t -= delta
	if _presence_retry_t <= 0.0:
		# reconnect: soon at first, then less often while the server is down
		_presence_failures += 1
		_presence_retry_t = min(10.0 * _presence_failures, 120.0)
		_connecting_intent = "generic"
		_last_connect_try = -100000
		_connect_socket()

func _presence_name() -> String:
	var n := ""
	if Rhythia.discord_user is Dictionary:
		n = String(Rhythia.discord_user.get("display_name", ""))
		if n == "" or n == "Null":
			n = String(Rhythia.discord_user.get("username", ""))
	if n == "" and player_name != "Player":
		n = player_name
	return n.substr(0, 32)

func _presence_device() -> String:
	if Rhythia.vr:
		return "quest" if OS.has_feature("quest") else "vr"
	if OS.has_feature("JavaScript"):
		return "web"
	if OS.has_feature("Android") or OS.has_feature("iOS"):
		return "mobile"
	return "pc"

func _presence_now() -> Dictionary:
	var spectating_someone := watch_mode
	var game = null
	if Rhythia.in_map and get_tree().current_scene != null:
		game = get_tree().current_scene.find_node("Game", true, false)
		var hud = game.get_node_or_null("HUD") if game != null else null
		if hud != null and hud.get("spectating") == true: # (null when the HUD has no such value: bool(null) is an error)
			spectating_someone = true
	var playing: bool = Rhythia.in_map and not Rhythia.replaying and not spectating_someone and Rhythia.selected_song != null
	var p := {
		"type": "presence", "client_id": Rhythia.cid, "name": _presence_name(),
		"status": "playing" if playing else "menu",
		"allow_spectate": bool(Rhythia.allow_spectators) and not Rhythia.offline_mode,
		"allow_invites": bool(Rhythia.get("allow_lobby_invites") != false) and not Rhythia.offline_mode, # (Settings > Online)
		# Offline Mode: counted (players on, map plays) but shown to nobody
		"offline": bool(Rhythia.offline_mode),
		# Settings > Online > Share My Maps With Spectators: the server sends
		# nobody watching you your map (not even a copy it already has)
		"share_maps": bool(Rhythia.get("share_maps_with_spectators")),
		"device": _presence_device(),
	}
	if playing:
		var s = Rhythia.selected_song
		p["song_id"] = String(s.id).substr(0, 200)
		p["song_name"] = String(s.name).substr(0, 200)
		p["song_creator"] = String(s.get("creator") if s.get("creator") != null else "").substr(0, 100)
		var d = s.get("difficulty")
		p["difficulty"] = clamp(float(d), -1.0, 100.0) if d != null else -1.0
		p["mods"] = _collect_current_mods()
		_presence_progress(p, game, s)
	return p

# Where you are in the map, for others' Spectate tab: your map time is sent
# only when it isn't where the clock says (a start, a pause, a skip, a
# restart), with the map's length and the speed; the server works out the rest.
var _pos_ms := 0.0
var _pos_t := 0
var _pos_paused := false
var _pos_song := ""
func _presence_progress(p: Dictionary, game, s):
	var nm = game.get_node_or_null("Spawn") if game != null else null
	if nm == null or nm.get("ms") == null or nm.get("speed_multi") == null:
		return
	var ms: float = float(nm.ms)
	var spd: float = max(float(nm.speed_multi), 0.01)
	var paused: bool = nm.get("pause_state") != null and float(nm.pause_state) < 0.0
	var now := OS.get_ticks_msec()
	var guess: float = _pos_ms + (0.0 if _pos_paused else float(now - _pos_t) * spd)
	var sid := String(s.id)
	if sid != _pos_song or paused != _pos_paused or abs(ms - guess) > 1500.0:
		_pos_ms = ms
		_pos_t = now
		_pos_paused = paused
		_pos_song = sid
	p["pos_ms"] = round(_pos_ms)
	p["len_ms"] = max(float(s.last_ms), 0.0) if s.get("last_ms") != null else 0.0
	p["speed"] = stepify(spd, 0.0001)
	p["paused"] = _pos_paused

func _send_presence(force: bool):
	if presence_supported != 1 or not _connected():
		return
	var p := _presence_now()
	var key := JSON.print(p)
	if key == _presence_sent and not force:
		return
	_presence_sent = key
	_send(p)

# right away (a setting changed, a song started)
func update_presence():
	_send_presence(false)

# Following: after a watch ends (they finished, failed or left the map) you
# watch them again as soon as they start playing, while you're in the menu.
# It stops when you leave (Stop watching), when you play a map yourself, when
# they turn spectators off, or after FOLLOW_GIVE_UP_MSEC without them playing.
var follow_number: int = -1
var _follow_ended_at: int = 0
var _follow_last_seen: int = 0
var _follow_tried_at: int = 0
const FOLLOW_GIVE_UP_MSEC := 15 * 60 * 1000

func _check_follow(list: Array):
	if follow_number <= 0 or watch_mode or lobby_active:
		return
	var now := OS.get_ticks_msec()
	if Rhythia.in_map:
		# (right after a watch ends the game is still on its way back to the menu)
		if now - _follow_ended_at > 8000:
			follow_number = -1 # you're playing yourself
		return
	if now - _follow_last_seen > FOLLOW_GIVE_UP_MSEC:
		follow_number = -1
		return
	if now - _follow_tried_at < 3000:
		return
	for p in list:
		if not (p is Dictionary) or int(p.get("number", -1)) != follow_number:
			continue
		if Globals.s(p.get("status", "")) != "playing":
			_follow_last_seen = now
			return
		# a song they started after the last watch ended (not the one that just ended)
		var since_ms: int = int(p.get("since_s", 0)) * 1000
		if since_ms > now - _follow_ended_at:
			return
		var can: bool = bool(p.get("can_spectate", false)) or (i_am_staff and bool(p.get("can_spectate_staff", false)))
		if not can:
			return
		_follow_tried_at = now
		Globals.notify(Globals.NOTIFY_INFO, "%s is playing again: watching." % Globals.s(p.get("name", "They")), "Spectating")
		spectate_player(follow_number)
		return

# Playing a map by yourself: the list of who's online isn't wanted, and it is
# the server's biggest message (every player online, their card, frame and
# song: tens of kilobytes on a busy evening, about once a second), read and
# taken apart in the middle of the song's frames: a small stutter each time.
# It kept coming for the rest of the session after you had watched or followed
# someone, or started a song with the Spectate window open (nothing told the
# server to stop). It is stopped when a song starts and whenever one arrives
# in a song; the Spectate window asks for it again when it is opened.
func _solo_song() -> bool:
	return Rhythia.in_map and not lobby_active and not watch_mode and OS.get_ticks_msec() - _follow_ended_at > 8000

func _drop_online_list():
	if not _online_subscribed and not _connected():
		return
	_online_subscribed = false
	follow_number = -1 # (you're playing yourself)
	if _connected():
		_send({"type": "unsubscribe_online"})

func subscribe_online():
	_online_subscribed = true
	if presence_supported == 1 and _connected():
		_send({"type": "subscribe_online"})
	elif not _connected():
		_presence_retry_t = 0.0

func unsubscribe_online():
	# while following someone the list keeps coming: it's how following sees
	# them start their next song (closing the Spectate window used to stop it)
	if follow_number > 0 and not lobby_active:
		return
	_online_subscribed = false
	if _connected():
		_send({"type": "unsubscribe_online"})

func spectate_player(number: int) -> bool:
	if Rhythia.offline_mode:
		emit_signal("spectate_denied", OFFLINE_TEXT)
		return false
	if lobby_active and not watch_mode:
		emit_signal("spectate_denied", "Leave your lobby first.")
		return false
	if presence_supported != 1 or not _connected():
		emit_signal("spectate_denied", "Not connected to the server.")
		return false
	if _watch_mods_backup == null:
		_watch_mods_backup = _collect_current_mods()
	if follow_number != number:
		follow_number = number
		follow_name = ""
	for p in online_players:
		if p is Dictionary and int(p.get("number", -1)) == number:
			follow_name = Globals.s(p.get("name", ""))
	_follow_last_seen = OS.get_ticks_msec()
	_watch_requested_at = OS.get_ticks_msec()
	_watch_cancelled = false
	_send({"type": "spectate_player", "number": number, "name": _presence_name() if _presence_name() != "" else player_name, "client_id": Rhythia.cid})
	return true

# you leave (back to the menu)
func stop_watching():
	follow_number = -1 # (you left: no following)
	if not watch_mode:
		if _watch_requested_at > 0:
			# asked but not in yet: leave as soon as the server puts you in
			_watch_requested_at = 0
			_watch_cancelled = true
			if _connected():
				_send({"type": "stop_watching"})
		return
	if _connected():
		_send({"type": "stop_watching"})
	var loading: bool = not Rhythia.in_map
	_finish_watch_locally()
	if loading:
		# their song was loading: back to the menu instead
		var scene = get_tree().current_scene
		if scene != null and scene.name != "Menu" and scene.name != "VRMenuHolder":
			get_tree().paused = false
			get_tree().change_scene("res://scenes/loaders/menuload.tscn")

# --- the bar while you spectate outside a map ---------------------------------------
# (joining, their song loading, or following them to their next song): what's
# happening and a Stop button. In a map the HUD has its own Stop watching.
var follow_name: String = ""
var _watch_requested_at: int = 0
var _watch_cancelled: bool = false
var _stop_canvas: CanvasLayer = null
var _stop_label: Label = null

func _stop_bar_text() -> String:
	if Rhythia.in_map:
		return ""
	var who: String = watch_target_name if watch_target_name != "" else (follow_name if follow_name != "" else "them")
	if watch_mode:
		return "Loading %s's song..." % who
	if _watch_requested_at > 0 and OS.get_ticks_msec() - _watch_requested_at < 20000:
		return "Joining %s..." % who
	if follow_number > 0:
		return "Following %s: you'll watch their next song" % who
	return ""

func _update_stop_bar():
	var text := _stop_bar_text()
	if text == "":
		if _stop_canvas != null and is_instance_valid(_stop_canvas):
			_stop_canvas.visible = false
		return
	if _stop_canvas != null and not is_instance_valid(_stop_canvas):
		_stop_canvas = null # (it was on a VR menu screen that's gone)
	if _stop_canvas == null:
		_build_stop_bar()
	_place_stop_bar()
	_stop_label.text = text
	_stop_canvas.visible = true

# VR: the bar goes on the menu's floating screen (the flat window isn't in
# the headset), where the pointer can press Stop; elsewhere here, on top.
func _place_stop_bar():
	var want: Node = self
	if Rhythia.vr:
		var m = Rhythia.menu_node()
		if m != null and m.get_viewport() != get_tree().root:
			want = m.get_viewport()
	if _stop_canvas.get_parent() != want:
		if _stop_canvas.get_parent() != null:
			_stop_canvas.get_parent().remove_child(_stop_canvas)
		want.add_child(_stop_canvas)

func _build_stop_bar():
	_stop_canvas = CanvasLayer.new()
	_stop_canvas.layer = 140
	_stop_canvas.pause_mode = PAUSE_MODE_PROCESS
	add_child(_stop_canvas)
	var bar := PanelContainer.new()
	bar.anchor_left = 0.5
	bar.anchor_right = 0.5
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar.margin_bottom = -18
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.075, 0.068, 0.1, 0.96)
	style.border_color = Color(ANNOUNCE_ACCENT.r, ANNOUNCE_ACCENT.g, ANNOUNCE_ACCENT.b, 0.4)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.shadow_color = Color(0, 0, 0, 0.4)
	style.shadow_size = 10
	style.content_margin_left = 16
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	bar.add_stylebox_override("panel", style)
	_stop_canvas.add_child(bar)
	var h := HBoxContainer.new()
	h.add_constant_override("separation", 14)
	bar.add_child(h)
	_stop_label = Label.new()
	_stop_label.add_font_override("font", _announce_font("res://assets/font/Lato/Lato-Bold.ttf", 16))
	_stop_label.add_color_override("font_color", Color(0.898039, 0.94902, 1, 1))
	_stop_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(_stop_label)
	var stop := Button.new()
	stop.text = "Stop"
	stop.focus_mode = Control.FOCUS_NONE
	stop.theme = load("res://uitheme.tres")
	stop.add_font_override("font", _announce_font("res://assets/font/Lato/Lato-Bold.ttf", 15))
	stop.connect("pressed", self, "stop_watching")
	h.add_child(stop)

func _rewatch_after_restart(number: int):
	yield(get_tree().create_timer(1.0), "timeout")
	if follow_number != number or watch_mode or lobby_active:
		return
	_follow_tried_at = OS.get_ticks_msec()
	spectate_player(number)

# the server ended it (they finished, failed, left, turned spectators off)
func end_watch(text: String):
	if not watch_mode:
		return
	var in_song: bool = Rhythia.in_map
	if _connected():
		_send({"type": "stop_watching"}) # (out of their lobby, if it was one)
	_finish_watch_locally()
	_follow_ended_at = OS.get_ticks_msec()
	_follow_last_seen = _follow_ended_at
	if follow_number > 0:
		subscribe_online() # (to see when they play again)
		text += " You'll watch them again when they play."
	Globals.notify(Globals.NOTIFY_INFO, text, "Spectating")
	# back to the menu, also when their song was still loading (that load
	# would otherwise go on and start the map for you to play)
	var scene = get_tree().current_scene
	if in_song or (scene != null and scene.name != "Menu" and scene.name != "VRMenuHolder"):
		get_tree().paused = false
		get_tree().change_scene("res://scenes/loaders/menuload.tscn")

# the watch-only maps go (a moment later: the song may still be closing)
func _forget_watch_only_maps():
	if _watch_only_maps.empty():
		return
	var gone := _watch_only_maps.duplicate()
	_watch_only_maps = []
	yield(get_tree().create_timer(3.0), "timeout")
	for m in gone:
		# (only if it's still this copy: following them into the same map
		# again within these seconds downloads a new one)
		var item = Rhythia.registry_song.get_item(String(m[0]), Globals.SEARCH_ID) if Rhythia.registry_song else null
		if item and String(item.get("filePath")) == String(m[1]):
			Rhythia.registry_song.check_and_remove_id(String(m[0]))
		Directory.new().remove(String(m[1]))
	var list = Rhythia.menu_node("Main/Maps/MapRegistry/S/VBoxContainer")
	if list != null and list.has_method("refresh_songs"):
		list.refresh_songs()

# at start: anything left from a watch that didn't end normally
func _clear_watch_only_dir():
	var d := Directory.new()
	if d.open(WATCH_ONLY_DIR) != OK:
		return
	d.list_dir_begin(true, true)
	var n := d.get_next()
	while n != "":
		d.remove(WATCH_ONLY_DIR.plus_file(n))
		n = d.get_next()
	d.list_dir_end()

func _finish_watch_locally():
	call_deferred("_forget_watch_only_maps")
	if watch_mode:
		reopen_spectate_tab = true
	watch_mode = false
	_watch_wait_t = 0.0
	_watch_first_load = false
	watch_target_name = ""
	_late_join_pending = false
	# leave the lobby state without dropping the connection
	lobby_active = false
	is_host = false
	lobby_code = ""
	local_peer_id = -1
	players = []
	lobby_spectators = []
	lobby_state = {"song_id": "", "song_name": "", "started": false, "host_name": ""}
	_map_readiness_checked_song_id = ""
	lobby_chat_history = []
	player_view_settings = {}
	_spectate_load_target = -1
	if _watch_mods_backup is Dictionary:
		_apply_mods_locally(_watch_mods_backup)
	_watch_mods_backup = null
	_clear_watch_spin()
	emit_signal("lobby_state_changed")
