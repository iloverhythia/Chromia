extends Node

var _status_error_until_msec: int = 0

var lobby_canvas: CanvasLayer
var lobby_panel: PanelContainer
var lobby_status_label: Label
var lobby_error_label: Label
var lobby_code_label: Label
var lobby_map_label: Label
var lobby_player_label: Label
var lobby_name_input: LineEdit
var discord_button: Button
var discord_status_label: Label
var account_button: Button # (owners: make / switch to the alt account, Savia.gd check_accounts)
var xp_total_label: Label
var sp_total_label: Label
var rp_total_label: Label
var rp_top_box: VBoxContainer
var profile_canvas: CanvasLayer
var profile_toggle_button: Button
var profile_panel: PanelContainer
var leaderboard_list_box: VBoxContainer
var _leaderboard_loaded: bool = false
var leaderboard_mode_additive_btn: Button
var leaderboard_mode_weighted_btn: Button
var _leaderboard_mode: int = 1 # 1 Weighted (SP, shown first), 0 Additive (XP), 2 Trophies, 3 Top Passes
var leaderboard_mode_trophies_btn: Button
var leaderboard_mode_passes_btn: Button
# Trophies (the ranked maps each player is #1 on) and Top Passes (everyone's
# best pass on each ranked map, by SP): the website's tabs of the same names
var _leaderboard_entries_trophies: Array = []
var _leaderboard_entries_passes: Array = []
var _lb_kind_loaded := {}
var trophy_total_label: Label
var _leaderboard_weighted_loaded: bool = false
var _leaderboard_entries_additive: Array = []
var _leaderboard_entries_weighted: Array = []

var lobby_code_input: LineEdit
var lobby_host_button: Button
var lobby_join_button: Button
var lobby_start_button: Button
var lobby_toggle_button: Button
var lobby_close_button: Button
var lobby_leave_button: Button
var lobby_map_button: Button
var lobby_selected_map_label: Label

var lobby_setup_box: VBoxContainer
var lobby_active_box: VBoxContainer
var lobby_player_list_box: VBoxContainer
var lobby_copy_code_button: Button

var lobby_public_checkbox: CheckBox
var lobby_coop_checkbox: CheckBox # co-op: up to 100 players, one play (LobbyManager coop_*)
var lobby_coop_mode: OptionButton
const LOBBY_COOP_MODES := ["any", "sides", "alternate"] # (the order in the list)
var lobby_browse_button: Button
var lobby_public_list_box: VBoxContainer
var _lobby_public_scroll: ScrollContainer
var _browsing_public: bool = false

var lobby_chat_box: VBoxContainer
var lobby_chat_log_box: VBoxContainer
var lobby_chat_scroll: ScrollContainer
var lobby_chat_input: LineEdit
var lobby_chat_send: Button = null # (grey while banned from chat: ChatBan.gd)
const LOBBY_CHAT_MAX_LINES: int = 200

var global_chat_box: VBoxContainer
var global_chat_log_box: VBoxContainer
var global_chat_scroll: ScrollContainer
var global_chat_input: LineEdit
const GLOBAL_CHAT_MAX_LINES: int = 200

var _rebinding_action: String = ""
var _rebinding_button: Button = null

var ranker_canvas: CanvasLayer
var ranker_toggle_button: Button
var ranker_panel: PanelContainer
var ranker_song_label: Label
var ranker_xp_input: SpinBox
var ranker_status_label: Label
var ranker_republish_button: Button
var ranker_republish_status_label: Label

func _build_lobby_ui():
	if lobby_canvas != null:
		return
	var ui_theme = load("res://uitheme.tres")
	lobby_canvas = CanvasLayer.new()
	lobby_canvas.layer = 2
	add_child(lobby_canvas)

	lobby_toggle_button = Button.new()
	lobby_toggle_button.text = " Online"
	lobby_toggle_button.rect_min_size = Vector2(120, 36)
	lobby_toggle_button.theme = ui_theme
	lobby_toggle_button.connect("pressed", self, "_toggle_lobby_panel")
	lobby_canvas.add_child(lobby_toggle_button)

	lobby_panel = PanelContainer.new()
	lobby_panel.add_to_group("wheel_blocker") # (scrolling its chat doesn't scroll the maps: Savia.wheel_blocked)
	lobby_panel.rect_size = Vector2(340, 600)
	lobby_panel.rect_min_size = Vector2(340, 600)
	lobby_panel.theme = ui_theme
	lobby_panel.visible = false
	lobby_canvas.add_child(lobby_panel)

	var margin = MarginContainer.new()
	margin.add_constant_override("margin_left", 26)
	margin.add_constant_override("margin_right", 16)
	margin.add_constant_override("margin_top", 14)
	margin.add_constant_override("margin_bottom", 26)
	margin.rect_min_size = lobby_panel.rect_min_size
	lobby_panel.add_child(margin)

	var body_scroll = ScrollContainer.new()
	body_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(body_scroll)

	var vbox = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_constant_override("separation", 10)
	vbox.theme = ui_theme
	body_scroll.add_child(vbox)

	var header_hbox = HBoxContainer.new()
	var title = Label.new()
	title.text = "Online Lobby"
	title.add_font_override("font", load("res://assets/font/Lato/Lato-Bold.ttf"))
	header_hbox.add_child(title)
	var header_spacer = Control.new()
	header_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_hbox.add_child(header_spacer)
	lobby_status_label = Label.new()
	lobby_status_label.text = "Not in a lobby"
	lobby_status_label.theme = ui_theme
	lobby_status_label.clip_text = true
	lobby_status_label.rect_min_size = Vector2(120, 0)
	header_hbox.add_child(lobby_status_label)
	vbox.add_child(header_hbox)

	lobby_error_label = Label.new()
	lobby_error_label.autowrap = true
	lobby_error_label.visible = false
	lobby_error_label.theme = ui_theme
	lobby_error_label.add_color_override("font_color", Color(1, 0.55, 0.45))
	lobby_error_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(lobby_error_label)

	vbox.add_child(HSeparator.new())

	lobby_setup_box = VBoxContainer.new()
	lobby_setup_box.add_constant_override("separation", 8)
	vbox.add_child(lobby_setup_box)

	lobby_public_checkbox = CheckBox.new()
	lobby_public_checkbox.text = "Public lobby"
	lobby_public_checkbox.pressed = true
	lobby_public_checkbox.theme = ui_theme
	lobby_setup_box.add_child(lobby_public_checkbox)

	lobby_coop_checkbox = CheckBox.new()
	lobby_coop_checkbox.text = "Co-op (up to 100 players)"
	lobby_coop_checkbox.hint_tooltip = "Everyone in the lobby plays the map together as one team: you all see every note and any of you can hit it, with one score, and when one of you fails you all fail. Co-op plays don't count for the leaderboards."
	lobby_coop_checkbox.theme = ui_theme
	lobby_setup_box.add_child(lobby_coop_checkbox)
	lobby_coop_mode = OptionButton.new()
	lobby_coop_mode.theme = ui_theme
	lobby_coop_mode.add_item("Any note: every cursor goes anywhere")
	lobby_coop_mode.add_item("Left / right: each keeps to a part of the grid")
	lobby_coop_mode.add_item("Take turns: the notes go round the players (you only see yours)")
	lobby_coop_mode.hint_tooltip = "How you share the notes. Any note: everyone sees every note and any cursor can hit any of them. Left / right: everyone sees every note; with two players your cursor can't cross the middle line (the middle column is for both), with three or more each player keeps to one column (shared when there are more than three of you). Take turns: the notes go round the players in turn, and you only see yours."
	lobby_coop_mode.visible = false
	lobby_setup_box.add_child(lobby_coop_mode)
	lobby_coop_checkbox.connect("toggled", self, "_on_lobby_coop_toggled")

	lobby_code_input = LineEdit.new()
	lobby_code_input.placeholder_text = "Enter lobby code to join"
	lobby_code_input.rect_min_size = Vector2(0, 34)
	lobby_code_input.theme = ui_theme
	lobby_setup_box.add_child(lobby_code_input)

	var host_hbox = HBoxContainer.new()
	host_hbox.add_constant_override("separation", 8)
	lobby_host_button = _make_button("Host Lobby", ui_theme)
	lobby_host_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lobby_host_button.connect("pressed", self, "_on_host_lobby_pressed")
	host_hbox.add_child(lobby_host_button)
	lobby_join_button = _make_button("Join Lobby", ui_theme)
	lobby_join_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lobby_join_button.connect("pressed", self, "_on_join_lobby_pressed")
	host_hbox.add_child(lobby_join_button)
	lobby_setup_box.add_child(host_hbox)

	# Steal a Map (scripts/stealmap/SmGame.gd): everybody online, one place
	var steal_button = _make_button("Steal a Map", ui_theme)
	steal_button.hint_tooltip = "A 3D game with everybody online: buy ranked maps off the conveyor (the more SP, the more they make), steal other players' maps from their bases, carry them home."
	steal_button.connect("pressed", self, "_on_steal_a_map")
	lobby_setup_box.add_child(steal_button)
	lobby_browse_button = _make_button("Browse Public Lobbies", ui_theme)
	lobby_browse_button.connect("pressed", self, "_on_browse_public_pressed")
	lobby_setup_box.add_child(lobby_browse_button)

	var public_scroll = ScrollContainer.new()
	public_scroll.rect_min_size = Vector2(0, 110)
	public_scroll.size_flags_vertical = Control.SIZE_FILL
	public_scroll.visible = false
	lobby_setup_box.add_child(public_scroll)
	lobby_public_list_box = VBoxContainer.new()
	lobby_public_list_box.add_constant_override("separation", 4)
	lobby_public_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	public_scroll.add_child(lobby_public_list_box)
	_lobby_public_scroll = public_scroll

	lobby_active_box = VBoxContainer.new()
	lobby_active_box.add_constant_override("separation", 8)
	lobby_active_box.visible = false
	vbox.add_child(lobby_active_box)

	var code_row = HBoxContainer.new()
	code_row.add_constant_override("separation", 8)
	var code_caption = Label.new()
	code_caption.text = "Lobby Code"
	code_caption.theme = ui_theme
	code_row.add_child(code_caption)
	var code_spacer = Control.new()
	code_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_row.add_child(code_spacer)
	lobby_code_label = Label.new()
	lobby_code_label.text = "-"
	lobby_code_label.add_font_override("font", load("res://assets/font/Lato/Lato-Bold.ttf"))
	code_row.add_child(lobby_code_label)
	lobby_copy_code_button = _make_button(" Copy ", ui_theme)
	lobby_copy_code_button.connect("pressed", self, "_on_copy_code_pressed")
	code_row.add_child(lobby_copy_code_button)
	lobby_active_box.add_child(code_row)

	# (one line each, ending in "…" when the name is long: EllipsisLabel.gd)
	lobby_map_label = load("res://scripts/ui/EllipsisLabel.gd").new()
	lobby_map_label.full = "Map: none"
	lobby_map_label.theme = ui_theme
	lobby_active_box.add_child(lobby_map_label)

	lobby_map_button = _make_button("Use Current Map", ui_theme)
	lobby_map_button.connect("pressed", self, "_on_use_current_map_pressed")
	lobby_active_box.add_child(lobby_map_button)

	lobby_selected_map_label = load("res://scripts/ui/EllipsisLabel.gd").new()
	lobby_selected_map_label.full = "Selected: none"
	lobby_selected_map_label.theme = ui_theme
	lobby_active_box.add_child(lobby_selected_map_label)

	vbox.add_child(HSeparator.new())

	var players_caption = Label.new()
	players_caption.text = "Players"
	players_caption.theme = ui_theme
	vbox.add_child(players_caption)

	var scroll = ScrollContainer.new()
	scroll.rect_min_size = Vector2(0, 130)
	scroll.rect_size = Vector2(0, 130)
	scroll.size_flags_vertical = Control.SIZE_FILL
	vbox.add_child(scroll)

	lobby_player_list_box = VBoxContainer.new()
	lobby_player_list_box.add_constant_override("separation", 4)
	lobby_player_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(lobby_player_list_box)

	lobby_chat_box = VBoxContainer.new()
	lobby_chat_box.add_constant_override("separation", 8)
	vbox.add_child(lobby_chat_box)

	lobby_chat_box.add_child(HSeparator.new())

	var chat_caption = Label.new()
	chat_caption.text = "Chat"
	chat_caption.theme = ui_theme
	lobby_chat_box.add_child(chat_caption)

	lobby_chat_scroll = ScrollContainer.new()
	lobby_chat_scroll.rect_min_size = Vector2(0, 110)
	lobby_chat_scroll.rect_size = Vector2(0, 110)
	lobby_chat_scroll.size_flags_vertical = Control.SIZE_FILL
	lobby_chat_box.add_child(lobby_chat_scroll)

	lobby_chat_log_box = VBoxContainer.new()
	lobby_chat_log_box.add_constant_override("separation", 2)
	lobby_chat_log_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lobby_chat_scroll.add_child(lobby_chat_log_box)

	var chat_row = HBoxContainer.new()
	chat_row.add_constant_override("separation", 8)
	lobby_chat_input = LineEdit.new()
	lobby_chat_input.placeholder_text = "Message... (/help for commands)"
	lobby_chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lobby_chat_input.max_length = 300
	preload("res://scripts/ui/Emoji.gd").field(lobby_chat_input) # (emoji show as you type)
	lobby_chat_input.connect("text_entered", self, "_on_lobby_chat_submitted")
	chat_row.add_child(lobby_chat_input)
	var emoji_button = preload("res://scripts/ui/ChatReactions.gd").picker_button(lobby_chat_input, 20)
	emoji_button.theme = ui_theme
	chat_row.add_child(emoji_button)
	var chat_send_button = _make_button("Send", ui_theme)
	chat_send_button.connect("pressed", self, "_on_lobby_chat_send_pressed")
	chat_row.add_child(chat_send_button)
	lobby_chat_send = chat_send_button
	var lm_ban = get_node_or_null("/root/LobbyManager")
	if lm_ban != null:
		lm_ban.connect("chat_ban_changed", self, "_apply_chat_ban")
	_apply_chat_ban()
	lobby_chat_box.add_child(chat_row)

	vbox.add_child(HSeparator.new())

	lobby_start_button = _make_button("Start Game", ui_theme)
	lobby_start_button.rect_min_size = Vector2(0, 40)
	lobby_start_button.connect("pressed", self, "_on_start_game_pressed")
	vbox.add_child(lobby_start_button)

	var footer_hbox = HBoxContainer.new()
	footer_hbox.add_constant_override("separation", 8)
	lobby_leave_button = _make_button("Leave Lobby", ui_theme)
	lobby_leave_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lobby_leave_button.connect("pressed", self, "_on_leave_lobby_pressed")
	footer_hbox.add_child(lobby_leave_button)
	lobby_close_button = _make_button("Close Panel", ui_theme)
	lobby_close_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lobby_close_button.connect("pressed", self, "_on_close_lobby_ui_pressed")
	footer_hbox.add_child(lobby_close_button)
	vbox.add_child(footer_hbox)

	vbox.add_child(HSeparator.new())

	global_chat_box = VBoxContainer.new()
	global_chat_box.add_constant_override("separation", 8)
	vbox.add_child(global_chat_box)

	var global_chat_caption = Label.new()
	global_chat_caption.text = "Global Chat"
	global_chat_caption.add_font_override("font", load("res://assets/font/Lato/Lato-Bold.ttf"))
	global_chat_box.add_child(global_chat_caption)

	global_chat_scroll = ScrollContainer.new()
	global_chat_scroll.rect_min_size = Vector2(0, 110)
	global_chat_scroll.rect_size = Vector2(0, 110)
	global_chat_scroll.size_flags_vertical = Control.SIZE_FILL
	global_chat_box.add_child(global_chat_scroll)

	global_chat_log_box = VBoxContainer.new()
	global_chat_log_box.add_constant_override("separation", 2)
	global_chat_log_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	global_chat_scroll.add_child(global_chat_log_box)

	var global_chat_row = HBoxContainer.new()
	global_chat_row.add_constant_override("separation", 8)
	global_chat_input = LineEdit.new()
	global_chat_input.placeholder_text = "Message everyone..."
	global_chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	global_chat_input.max_length = 300
	preload("res://scripts/ui/Emoji.gd").field(global_chat_input) # (emoji show as you type)
	global_chat_input.connect("text_entered", self, "_on_global_chat_submitted")
	global_chat_row.add_child(global_chat_input)
	preload("res://scripts/ui/ChatMention.gd").attach(global_chat_input, _get_lobby_manager()) # (@ + Tab: names)
	var global_chat_send_button = _make_button("Send", ui_theme)
	global_chat_send_button.connect("pressed", self, "_on_global_chat_send_pressed")
	global_chat_row.add_child(global_chat_send_button)
	global_chat_box.add_child(global_chat_row)

	_apply_chat_mute_visibility()
	_replay_chat_history()

func _replay_chat_history():
	var lobby_manager = _get_lobby_manager()
	if lobby_manager == null:
		return
	var newest: String = String(lobby_manager.get("last_chat_id")) if lobby_manager.get("last_chat_id") != null else ""
	for entry in lobby_manager.lobby_chat_history:
		lobby_manager.last_chat_id = String(entry.get("mid", "")) # (each line keeps its own id for reactions)
		_on_chat_message_received(entry.peer_id, entry.name, entry.text, entry.ts)
	for entry in lobby_manager.global_chat_history:
		lobby_manager.last_chat_id = String(entry.get("mid", ""))
		_on_global_chat_message_received(entry.client_id, entry.name, entry.text, entry.ts)
	if lobby_manager.get("last_chat_id") != null:
		lobby_manager.last_chat_id = newest
	yield(get_tree(), "idle_frame")
	yield(get_tree(), "idle_frame")
	if lobby_chat_scroll != null:
		lobby_chat_scroll.scroll_vertical = int(lobby_chat_scroll.get_v_scrollbar().max_value)
	if global_chat_scroll != null:
		global_chat_scroll.scroll_vertical = int(global_chat_scroll.get_v_scrollbar().max_value)

func _make_button(text: String, ui_theme: Theme) -> Button:
	var b = Button.new()
	b.text = text
	b.theme = ui_theme
	b.rect_min_size = Vector2(0, 36)
	return b

func _get_lobby_manager():
	return get_node_or_null("/root/LobbyManager")

func _load_admin_ui_hidden() -> bool:
	var config = ConfigFile.new()
	if config.load("user://settings.cfg") != OK:
		return false
	return bool(config.get_value("admin", "ui_hidden", false))

func _save_admin_ui_hidden(hidden: bool):
	var config = ConfigFile.new()
	config.load("user://settings.cfg")
	config.set_value("admin", "ui_hidden", hidden)
	config.save("user://settings.cfg")

func _build_profile_ui():
	if profile_canvas != null:
		return
	var ui_theme = load("res://uitheme.tres")
	profile_canvas = CanvasLayer.new()
	profile_canvas.layer = 2
	add_child(profile_canvas)

	profile_toggle_button = Button.new()
	profile_toggle_button.text = "Profile"
	profile_toggle_button.rect_min_size = Vector2(100, 32)
	profile_toggle_button.anchor_top = 1.0
	profile_toggle_button.anchor_bottom = 1.0
	profile_toggle_button.margin_left = 16
	profile_toggle_button.margin_right = 116
	profile_toggle_button.margin_top = -48
	profile_toggle_button.margin_bottom = -50
	profile_toggle_button.theme = ui_theme
	profile_toggle_button.connect("pressed", self, "_toggle_profile_panel")
	profile_canvas.add_child(profile_toggle_button)

	# The panel on the right of the Profile page (Profile / Leaderboard / Stats).
	# It looks like the "Your Profile" side next to it and the Online page
	# (OnlineStyle.gd): the same dark panel, tabs, pink headings and row cards.
	var S = _online_style()
	profile_panel = PanelContainer.new()
	profile_panel.rect_min_size = Vector2(340, 360)
	profile_panel.anchor_top = 1.0
	profile_panel.anchor_bottom = 1.0
	profile_panel.margin_left = 16
	profile_panel.margin_right = 356
	profile_panel.margin_top = -420
	profile_panel.margin_bottom = -60
	profile_panel.theme = ui_theme
	# (as solid as the Online page's panel, and "Your Profile" beside it: ProfilePage.gd)
	profile_panel.add_stylebox_override("panel", S.flat(S.WINDOW_BG, 8, Color(1, 1, 1, 0.07), 1, 16, 14))
	profile_panel.visible = false
	profile_canvas.add_child(profile_panel)

	var root = VBoxContainer.new()
	root.add_constant_override("separation", 10)
	profile_panel.add_child(root)

	var tab_row = HBoxContainer.new()
	tab_row.add_constant_override("separation", 8)
	root.add_child(tab_row)
	root.add_child(S.rule())

	# (the pages still sit in a TabContainer, its own tab bar hidden)
	var tabs = TabContainer.new()
	tabs.name = "ProfileTabs"
	tabs.tabs_visible = false
	tabs.add_stylebox_override("panel", StyleBoxEmpty.new())
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(tabs)
	profile_tabs = tabs

	var pscroll = S.scroll(ScrollContainer.new())
	pscroll.name = "Profile"
	tabs.add_child(pscroll)
	var pvbox = VBoxContainer.new()
	pvbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pvbox.add_constant_override("separation", 12)
	pscroll.add_child(pvbox)

	var discord_hbox = HBoxContainer.new()
	discord_hbox.add_constant_override("separation", 12)
	discord_button = S.make_button("Connect Discord", self, "_on_discord_button_pressed", [], true)
	discord_hbox.add_child(discord_button)
	account_button = S.make_button("Make alt account", self, "_on_account_button_pressed", [], false)
	account_button.visible = false
	discord_hbox.add_child(account_button)
	discord_status_label = S.label("", S.f_regular, S.DIM, true)
	discord_status_label.valign = Label.VALIGN_CENTER
	discord_status_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	discord_hbox.add_child(discord_status_label)
	pvbox.add_child(discord_hbox)

	var tiles = GridContainer.new()
	tiles.columns = 5
	tiles.add_constant_override("hseparation", 8)
	tiles.add_constant_override("vseparation", 8)
	pvbox.add_child(tiles)
	xp_total_label = S.tile(tiles, Globals.comma_sep(int(Rhythia.jp)), "XP")
	sp_total_label = S.tile(tiles, Globals.comma_sep(int(Rhythia.sp)), "SP")
	# trophies: the ranked maps you're #1 on, with the little trophy (Trophy.gd)
	trophy_total_label = S.tile(tiles, Globals.comma_sep(int(Rhythia.trophies)), "Trophies", "Ranked maps where you have the #1 pass")
	var tv: Control = trophy_total_label.get_parent()
	var trow = HBoxContainer.new()
	trow.add_constant_override("separation", 4)
	trow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.add_child(trow)
	tv.move_child(trow, 0)
	tv.remove_child(trophy_total_label)
	trow.add_child(load("res://scripts/ui/Trophy.gd").icon(float(S.f_bold.get_height()) * 0.8))
	trow.add_child(trophy_total_label)
	trophy_total_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL # (it clips its text: it needs the room)
	trophy_total_label.add_color_override("font_color", load("res://scripts/ui/Trophy.gd").GOLD)
	if not Rhythia.is_connected("trophies_changed", self, "_on_trophies_changed"):
		Rhythia.connect("trophies_changed", self, "_on_trophies_changed")
	# Offline RP: earned on this computer, works with the servers down.
	rp_total_label = S.tile(tiles, "0", "RP", "Rhythia Points, earned offline from passes. Your best play on each map counts; play n is worth 97%^(n-1).")
	var ms = int(Rhythia.get_lifetime_stats().get("play_time_ms", 0))
	S.tile(tiles, _fmt_duration(ms), "Time played", "Time spent actually playing maps (since stats started being tracked)")

	# Level / Prestige (offline, like BeatLeader): scripts/PlayerLevel.gd
	var level_card = PanelContainer.new()
	level_card.add_stylebox_override("panel", S.flat(S.CARD_BG, 4, Color(1, 1, 1, 0.04), 1))
	pvbox.add_child(level_card)
	var level_bar = preload("res://scripts/ui/menu/LevelBar.gd").new()
	level_bar.name = "LevelBar"
	level_card.add_child(level_bar)
	level_bar.use_style(S)

	lobby_name_input = LineEdit.new()
	lobby_name_input.placeholder_text = "Your display name"
	lobby_name_input.text = "Player"
	lobby_name_input.rect_min_size = Vector2(0, 34)
	lobby_name_input.theme = ui_theme
	lobby_name_input.connect("text_changed", self, "_on_lobby_name_changed")
	# (the old name box: hidden. Your name is your account's (Discord, or the
	# website profile); this still holds the name lobbies are hosted / joined with)
	lobby_name_input.visible = false
	pvbox.add_child(lobby_name_input)

	var rp_head = HBoxContainer.new()
	var rp_title = S.heading("Top 10 RP plays")
	rp_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rp_head.add_child(rp_title)
	var rp_reset = S.make_button("Reset RP", self, "_on_reset_rp", [], false, true)
	rp_reset.hint_tooltip = "Forget every offline RP play and start your RP from 0 (your XP, SP and level stay)"
	rp_reset.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rp_head.add_child(rp_reset)
	pvbox.add_child(rp_head)
	rp_top_box = VBoxContainer.new()
	rp_top_box.add_constant_override("separation", 6)
	pvbox.add_child(rp_top_box)
	var rp_store = preload("res://scripts/RhythiaPoints.gd").get_store()
	rp_store.connect("changed", self, "_refresh_rp")
	_refresh_rp()

	var lvbox = VBoxContainer.new()
	lvbox.name = "Leaderboard"
	lvbox.add_constant_override("separation", 12)
	tabs.add_child(lvbox)

	var lb_head = HBoxContainer.new()
	var lb_title = S.heading("Top players")
	lb_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lb_head.add_child(lb_title)
	var refresh_btn = S.make_button("Refresh", self, "_on_refresh_leaderboard_pressed", [], false, true)
	refresh_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lb_head.add_child(refresh_btn)
	lvbox.add_child(lb_head)

	var mode_hbox = HBoxContainer.new()
	mode_hbox.add_constant_override("separation", 8)
	# Weighted (SP) first, as on the website. The one that's on is `disabled`
	# (_update_leaderboard_mode_buttons), so that state is the lit one here
	leaderboard_mode_weighted_btn = S.make_button("Weighted", self, "_on_leaderboard_mode_pressed", [1], false, true)
	leaderboard_mode_weighted_btn.hint_tooltip = "Ranked by SP"
	leaderboard_mode_additive_btn = S.make_button("Additive", self, "_on_leaderboard_mode_pressed", [0], false, true)
	leaderboard_mode_additive_btn.hint_tooltip = "Ranked by XP"
	leaderboard_mode_trophies_btn = S.make_button("Trophies", self, "_on_leaderboard_mode_pressed", [2], false, true)
	leaderboard_mode_trophies_btn.hint_tooltip = "Ranked by trophies: the ranked maps each player is #1 on"
	leaderboard_mode_passes_btn = S.make_button("Top Passes", self, "_on_leaderboard_mode_pressed", [3], false, true)
	leaderboard_mode_passes_btn.hint_tooltip = "Everyone's best pass on each ranked map, by SP"
	for mb in [leaderboard_mode_weighted_btn, leaderboard_mode_additive_btn, leaderboard_mode_trophies_btn, leaderboard_mode_passes_btn]:
		mb.add_stylebox_override("disabled", S.flat(Color(S.LILAC.r, S.LILAC.g, S.LILAC.b, 0.3), 3, S.LILAC, 1, 12, 4))
		mb.add_color_override("font_color_disabled", S.TEXT)
		mode_hbox.add_child(mb)
	# (the plays on one kind of device: LbModes.gd)
	leaderboard_device = S.dropdown(load("res://scripts/ui/LbModes.gd").make(self, "_on_leaderboard_device"))
	mode_hbox.add_child(leaderboard_device)
	lvbox.add_child(mode_hbox)
	_update_leaderboard_mode_buttons()

	var leaderboard_scroll = S.scroll(ScrollContainer.new())
	leaderboard_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lvbox.add_child(leaderboard_scroll)

	leaderboard_list_box = VBoxContainer.new()
	leaderboard_list_box.add_constant_override("separation", 8)
	leaderboard_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	leaderboard_scroll.add_child(leaderboard_list_box)
	# (profile pictures load for the rows in view: _lb_load_pics)
	leaderboard_scroll.get_v_scrollbar().connect("value_changed", self, "_lb_pics_soon")
	leaderboard_list_box.connect("visibility_changed", self, "_lb_pics_soon")
	_build_leaderboard_rows(leaderboard_list_box, [], "sp", "SP")

	# Stats (used to be its own sidebar page)
	var stats_tab = preload("res://prefabs/menu/stats_page.tscn").instance()
	stats_tab.name = "Stats"
	stats_tab.compact = true
	stats_tab.style = S
	tabs.add_child(stats_tab)

	# the tabs, as on the Online page
	_profile_tab_btns = []
	for i in range(tabs.get_child_count()):
		var tb: Button = S.tab(Button.new())
		tb.text = tabs.get_child(i).name
		tb.rect_min_size = Vector2(0, 44)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.pressed = i == 0
		tb.connect("pressed", self, "_show_profile_tab", [i])
		tab_row.add_child(tb)
		_profile_tab_btns.append(tb)

	tabs.connect("tab_changed", self, "_on_profile_tab_changed")

	profile_canvas.visible = not _load_profile_ui_hidden()

func _toggle_profile_panel():
	profile_panel.visible = not profile_panel.visible

var profile_tabs: TabContainer
var _profile_tab_btns := []
func _show_profile_tab(i: int):
	if profile_tabs == null:
		return
	profile_tabs.current_tab = int(clamp(i, 0, profile_tabs.get_child_count() - 1))
	_mark_profile_tab()

func _mark_profile_tab():
	for j in range(_profile_tab_btns.size()):
		_profile_tab_btns[j].pressed = j == profile_tabs.current_tab

func _on_profile_tab_changed(tab_index: int):
	_mark_profile_tab()
	if tab_index == 1 and not _leaderboard_loaded:
		_leaderboard_loaded = true
		_update_leaderboard_mode_buttons()
		Rhythia.fetch_leaderboard() # (both: switching shows the other at once)
		if not _leaderboard_weighted_loaded:
			_leaderboard_weighted_loaded = true
			Rhythia.fetch_leaderboard_sp()

var leaderboard_device: OptionButton
func _on_leaderboard_device():
	_leaderboard_entries_additive = []
	_leaderboard_entries_weighted = []
	_leaderboard_weighted_loaded = true
	_leaderboard_entries_trophies = []
	_leaderboard_entries_passes = []
	_lb_kind_loaded.clear()
	_build_leaderboard_rows(leaderboard_list_box, [], "sp", "SP")
	Rhythia.fetch_leaderboard()
	Rhythia.fetch_leaderboard_sp()
	if _leaderboard_mode >= 2:
		_fetch_lb_kind(_leaderboard_mode)

func _on_refresh_leaderboard_pressed():
	if _leaderboard_mode == 1:
		Rhythia.fetch_leaderboard_sp()
	elif _leaderboard_mode >= 2:
		_fetch_lb_kind(_leaderboard_mode)
	else:
		Rhythia.fetch_leaderboard()

# the Trophies (2) and Top Passes (3) boards, from the website's API
func _fetch_lb_kind(mode: int):
	_lb_kind_loaded[mode] = true
	var http := HTTPRequest.new()
	http.timeout = 15
	add_child(http)
	http.connect("request_completed", self, "_on_lb_kind_received", [http, mode])
	var dev: String = load("res://scripts/ui/LbModes.gd").query()
	var url: String = Rhythia.PUBLIC_LB_URL + "trophies?limit=100" + dev if mode == 2 else Rhythia.PUBLIC_LB_URL.replace("/leaderboard/", "/top-passes") + "?limit=100" + dev
	if http.request(url) != OK:
		http.queue_free()
		_lb_kind_loaded.erase(mode)

func _on_lb_kind_received(_result, code, _headers, body, http: HTTPRequest, mode: int):
	http.queue_free()
	var rows := []
	if code == 200:
		var p := JSON.parse(body.get_string_from_utf8())
		if p.error == OK and p.result is Dictionary:
			var list = p.result.get("entries" if mode == 2 else "passes", [])
			if list is Array:
				for e in list:
					if e is Dictionary:
						rows.append(e)
	else:
		_lb_kind_loaded.erase(mode) # (tried again next time the tab opens)
	if mode == 2:
		_leaderboard_entries_trophies = rows
	else:
		_leaderboard_entries_passes = rows
	if _leaderboard_mode == mode:
		_show_lb_mode()

func _show_lb_mode():
	match _leaderboard_mode:
		1: _build_leaderboard_rows(leaderboard_list_box, _leaderboard_entries_weighted, "sp", "SP")
		2: _build_leaderboard_rows(leaderboard_list_box, _leaderboard_entries_trophies, "trophies", "")
		3: _build_leaderboard_rows(leaderboard_list_box, _leaderboard_entries_passes, "passes", "")
		_: _build_leaderboard_rows(leaderboard_list_box, _leaderboard_entries_additive, "xp", "XP")

func _on_trophies_changed():
	if trophy_total_label != null and is_instance_valid(trophy_total_label):
		trophy_total_label.text = Globals.comma_sep(int(Rhythia.trophies))

func _on_leaderboard_mode_pressed(mode: int):
	_leaderboard_mode = mode
	_update_leaderboard_mode_buttons()
	_show_lb_mode()
	if mode == 1 and not _leaderboard_weighted_loaded:
		_leaderboard_weighted_loaded = true
		Rhythia.fetch_leaderboard_sp()
	elif mode >= 2 and not _lb_kind_loaded.has(mode):
		_fetch_lb_kind(mode)

func _update_leaderboard_mode_buttons():
	if leaderboard_mode_additive_btn == null or leaderboard_mode_weighted_btn == null:
		return
	leaderboard_mode_additive_btn.disabled = _leaderboard_mode == 0
	leaderboard_mode_weighted_btn.disabled = _leaderboard_mode == 1
	if leaderboard_mode_trophies_btn != null:
		leaderboard_mode_trophies_btn.disabled = _leaderboard_mode == 2
	if leaderboard_mode_passes_btn != null:
		leaderboard_mode_passes_btn.disabled = _leaderboard_mode == 3

# the names you go by (to light your own row on the leaderboard)
func _my_names() -> Array:
	var names := []
	for n in [Rhythia.website_name, Rhythia.discord_user.get("username", ""), Rhythia.discord_user.get("display_name", "")]:
		if String(n).strip_edges() != "":
			names.append(String(n).strip_edges().to_lower())
	return names

# a leaderboard row's level, as "Lv 32" or "P1 Lv 32" with a prestige. The
# server sends {level, prestige, exp, need, progress} (older ones: a number)
static func _lb_int(v) -> int:
	return int(v) if (v is int or v is float) else (int(String(v)) if v is String else 0)

static func _lb_level_text(v) -> String:
	var lvl := 0
	var prestige := 0
	if v is Dictionary:
		var l = v.get("level", 0)
		var p = v.get("prestige", 0)
		lvl = int(l) if (l is int or l is float) else 0
		prestige = int(p) if (p is int or p is float) else 0
	elif v is int or v is float:
		lvl = int(v)
	if lvl <= 0 and prestige <= 0:
		return ""
	return ("P%d Lv %d" % [prestige, lvl]) if prestige > 0 else ("Lv %d" % lvl)

const LB_MEDALS = [Color(1, 0.84, 0.3), Color(0.8, 0.84, 0.9), Color(0.87, 0.6, 0.38)]
const LB_SITE := "https://chromia.lol"
const LB_RANKED_TEAM := Color(1, 0.431, 0.29) # (the website's "Ranked Team" orange)

# a country's flag from its two letters ("US"), from the emoji pack; null when unknown
static func _lb_flag(code) -> Texture:
	var c := String(code).to_upper() if code is String else ""
	if c.length() != 2:
		return null
	var a := c.ord_at(0) - 65
	var b := c.ord_at(1) - 65
	if a < 0 or a > 25 or b < 0 or b > 25:
		return null
	return load("res://scripts/ui/Emoji.gd")._texture("%x-%x" % [0x1F1E6 + a, 0x1F1E6 + b])

# The leaderboard's rows, with what the website's leaderboard shows: place,
# country, profile picture, name with their tag and Ranked Team, level and
# ranked plays, the XP / SP and the lead over the next player. A click opens
# their profile on the website.
var _lb_pics := [] # [row, slot, name, url]: pictures still to load (as their rows come into view)
func _build_leaderboard_rows(list_box: VBoxContainer, entries: Array, value_key: String = "xp", unit: String = "XP"):
	if list_box == null:
		return
	var S = _online_style()
	for child in list_box.get_children():
		list_box.remove_child(child)
		child.queue_free()
	_lb_pics.clear()
	if list_box.get_parent() is ScrollContainer:
		list_box.get_parent().scroll_vertical = 0 # (a new list starts at its top)
	if entries.size() == 0:
		list_box.add_child(S.label("No leaderboard data yet.", S.f_regular, S.DIM))
		return
	var me := _my_names()
	# (no empty flag slots before any country is known)
	var flags := false
	for e in entries:
		if e is Dictionary and _lb_flag(e.get("country")) != null:
			flags = true
			break
	for i in range(entries.size()):
		if entries[i] is Dictionary:
			_lb_row(list_box, entries, i, value_key, unit, me, flags)
	_lb_pics_soon()

func _lb_row(list_box: VBoxContainer, entries: Array, i: int, value_key: String, unit: String, me: Array, flags: bool):
	var S = _online_style()
	var e: Dictionary = entries[i]
	var nm: String = Globals.s(e.get("name", "Player"))
	var mine: bool = me.has(nm.strip_edges().to_lower())
	var number := _lb_int(e.get("number", 0))

	var p = PanelContainer.new()
	var normal = S.flat(S.CARD_HOVER if mine else S.CARD_BG, 4, S.LILAC if mine else Color(1, 1, 1, 0.04), 1, 12, 8)
	var hover = S.flat(S.CARD_HOVER, 4, S.LILAC if mine else Color(1, 1, 1, 0.14), 1, 12, 8)
	p.add_stylebox_override("panel", normal)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if number > 0 and not Rhythia.vr:
		p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		p.hint_tooltip = "Open %s's profile on the website" % nm
		p.connect("mouse_entered", p, "add_stylebox_override", ["panel", hover])
		p.connect("mouse_exited", p, "add_stylebox_override", ["panel", normal])
		p.connect("gui_input", self, "_on_lb_row_input", [number])
	list_box.add_child(p)
	var h = HBoxContainer.new()
	h.add_constant_override("separation", 10)
	p.add_child(h)

	var rk = S.label("#%d" % (i + 1), S.f_bold, LB_MEDALS[i] if i < LB_MEDALS.size() else S.DIM)
	rk.rect_min_size = Vector2(32, 0)
	h.add_child(rk)

	if flags:
		var fl = TextureRect.new()
		fl.expand = true
		fl.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		fl.rect_min_size = Vector2(22, 22)
		fl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		fl.texture = _lb_flag(e.get("country"))
		if fl.texture != null:
			fl.hint_tooltip = String(e.get("country")).to_upper()
			fl.mouse_filter = Control.MOUSE_FILTER_PASS
		else:
			fl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(fl)

	# their picture: the initial for now, the picture once the row is in view
	var slot = Control.new()
	slot.rect_min_size = Vector2(36, 36)
	slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(S.initial(nm))
	h.add_child(slot)
	var url = e.get("avatar_url")
	if url is String and url != "":
		_lb_pics.append([p, slot, nm, url])

	# name, tag and Ranked Team over level and ranked plays; it fits the room
	# that's left without cutting anything in half (LbRowText.gd)
	var tag_node: Control = null
	var tag = e.get("tag")
	if tag is Dictionary and String(tag.get("text", "")).strip_edges() != "":
		var tc := String(tag.get("color", "")) if tag.get("color") is String else ""
		tag_node = S.badge(Globals.s(tag.get("text")), Color(tc) if tc.is_valid_html_color() else S.LILAC)
	var lv := _lb_level_text(e.get("level"))
	var long_bits := PoolStringArray()
	var short_bits := PoolStringArray()
	if lv != "":
		long_bits.append(lv)
		short_bits.append(lv)
	if e.has("pass_count"):
		var pc := _lb_int(e.get("pass_count"))
		long_bits.append("%s ranked %s" % [Globals.comma_sep(pc), "play" if pc == 1 else "plays"])
		short_bits.append("%s %s" % [Globals.comma_sep(pc), "play" if pc == 1 else "plays"])
	var variants := [long_bits.join("  ·  "), short_bits.join("  ·  ")]
	if lv != "":
		variants.append(lv)
	if value_key == "passes":
		# Top Passes: the map, the accuracy and the speed under the name
		var song := Globals.s(e.get("song_name", "")).strip_edges()
		var acc := "%.2f%%" % (float(e.get("accuracy", 0.0)) * 100.0)
		var spd := "%.2fx" % float(e.get("speed", 1.0))
		variants = ["%s  ·  %s  ·  %s" % [song, acc, spd], "%s  ·  %s" % [song, acc], song]
	var text = load("res://scripts/ui/menu/LbRowText.gd").new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text.setup(S, nm, tag_node, e.get("is_ranker") == true, LB_RANKED_TEAM, variants)
	h.add_child(text)

	var right = VBoxContainer.new()
	right.add_constant_override("separation", 0)
	right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(right)
	if value_key == "passes":
		# (a pass: its SP; no lead, the passes are of different maps)
		var spl = S.label("%s SP" % Globals.comma_sep(_lb_int(e.get("sp", 0))), S.f_bold, S.ACCENT)
		spl.align = Label.ALIGN_RIGHT
		right.add_child(spl)
		var ml := _lb_int(e.get("misses", 0))
		var mis = S.label("%d %s" % [ml, "miss" if ml == 1 else "misses"], S.f_small, S.DIM)
		mis.align = Label.ALIGN_RIGHT
		right.add_child(mis)
		return
	var value := _lb_int(e.get(value_key, 0))
	if value_key == "trophies":
		var T = load("res://scripts/ui/Trophy.gd")
		var tr: HBoxContainer = T.row(value, S.f_bold, T.GOLD)
		tr.alignment = BoxContainer.ALIGN_END
		right.add_child(tr)
	else:
		var val = S.label("%s %s" % [Globals.comma_sep(value), unit], S.f_bold, S.ACCENT)
		val.align = Label.ALIGN_RIGHT
		right.add_child(val)
	# (the lead over the next player, as on the website)
	if i + 1 < entries.size() and entries[i + 1] is Dictionary:
		var lead = S.label("+%s" % Globals.comma_sep(int(max(value - _lb_int(entries[i + 1].get(value_key, 0)), 0))), S.f_small, S.DIM)
		lead.align = Label.ALIGN_RIGHT
		right.add_child(lead)

var _lb_press_at := Vector2(-1000, -1000)
func _on_lb_row_input(ev: InputEvent, number: int):
	if not (ev is InputEventMouseButton) or ev.button_index != BUTTON_LEFT:
		return
	if ev.pressed:
		_lb_press_at = ev.global_position
	elif _lb_press_at.distance_to(ev.global_position) < 8.0: # (a click, not the end of a drag)
		_lb_press_at = Vector2(-1000, -1000)
		OS.shell_open(LB_SITE + "/profile?id=%d" % number)

# Pictures are loaded for the rows you can see (a few at a time), and the rest
# as you scroll to them: not a hundred downloads when the list opens
var _lb_pics_queued := false
func _lb_pics_soon(_v = null):
	if _lb_pics_queued or _lb_pics.empty() or not is_inside_tree():
		return
	_lb_pics_queued = true
	get_tree().create_timer(0.08).connect("timeout", self, "_lb_load_pics")

func _lb_load_pics():
	_lb_pics_queued = false
	if _lb_pics.empty() or leaderboard_list_box == null or not leaderboard_list_box.is_visible_in_tree():
		return
	var S = _online_style()
	var sc: Control = leaderboard_list_box.get_parent()
	var view := Rect2(sc.rect_global_position, sc.rect_size).grow(160)
	var left := []
	var started := 0
	for it in _lb_pics:
		if not is_instance_valid(it[0]):
			continue
		if started < 6 and view.intersects(Rect2(it[0].rect_global_position, it[0].rect_size)):
			for c in it[1].get_children():
				c.queue_free()
			it[1].add_child(S.avatar(it[2], it[3], self))
			started += 1
		else:
			left.append(it)
	_lb_pics = left
	if started >= 6:
		_lb_pics_soon() # (more of them are in view)

func _on_leaderboard_received(entries: Array):
	_leaderboard_entries_additive = entries
	if _leaderboard_mode == 0:
		_build_leaderboard_rows(leaderboard_list_box, entries, "xp", "XP")

func _on_leaderboard_sp_received(entries: Array):
	_leaderboard_entries_weighted = entries
	if _leaderboard_mode == 1:
		_build_leaderboard_rows(leaderboard_list_box, entries, "sp", "SP")

func _load_profile_ui_hidden() -> bool:
	var config = ConfigFile.new()
	if config.load("user://settings.cfg") != OK:
		return false
	return bool(config.get_value("profile", "ui_hidden", false))

func _save_profile_ui_hidden(hidden: bool):
	var config = ConfigFile.new()
	config.load("user://settings.cfg")
	config.set_value("profile", "ui_hidden", hidden)
	config.save("user://settings.cfg")

func _build_ranker_ui():
	if ranker_canvas != null:
		return
	var ui_theme = load("res://uitheme.tres")
	ranker_canvas = CanvasLayer.new()
	ranker_canvas.layer = 11
	add_child(ranker_canvas)

	ranker_toggle_button = Button.new()
	ranker_toggle_button.text = "Rank Map"
	ranker_toggle_button.rect_min_size = Vector2(110, 32)
	ranker_toggle_button.rect_position = Vector2(114, 16)
	ranker_toggle_button.theme = ui_theme
	ranker_toggle_button.connect("pressed", self, "_toggle_ranker_panel")
	ranker_canvas.add_child(ranker_toggle_button)

	ranker_panel = PanelContainer.new()
	ranker_panel.rect_size = Vector2(320, 260)
	ranker_panel.rect_min_size = Vector2(320, 260)
	ranker_panel.rect_position = Vector2(114, 56)
	ranker_panel.theme = ui_theme
	ranker_panel.visible = false
	ranker_canvas.add_child(ranker_panel)

	var margin = MarginContainer.new()
	margin.add_constant_override("margin_left", 20)
	margin.add_constant_override("margin_right", 16)
	margin.add_constant_override("margin_top", 14)
	margin.add_constant_override("margin_bottom", 20)
	ranker_panel.add_child(margin)

	var vbox = VBoxContainer.new()
	vbox.add_constant_override("separation", 8)
	margin.add_child(vbox)

	var title = Label.new()
	title.text = "Rank Selected Map"
	title.add_font_override("font", load("res://assets/font/Lato/Lato-Bold.ttf"))
	vbox.add_child(title)

	ranker_song_label = Label.new()
	ranker_song_label.text = "Selected: none"
	ranker_song_label.autowrap = true
	ranker_song_label.theme = ui_theme
	vbox.add_child(ranker_song_label)

	var xp_hbox = HBoxContainer.new()
	xp_hbox.add_constant_override("separation", 8)
	var xp_label = Label.new()
	xp_label.text = "XP:"
	xp_label.theme = ui_theme
	xp_hbox.add_child(xp_label)
	ranker_xp_input = SpinBox.new()
	ranker_xp_input.min_value = 0
	ranker_xp_input.max_value = 1000000000000000
	ranker_xp_input.step = 1
	ranker_xp_input.rect_min_size = Vector2(120, 32)
	ranker_xp_input.theme = ui_theme
	ranker_xp_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	xp_hbox.add_child(ranker_xp_input)
	vbox.add_child(xp_hbox)

	var set_rank_btn = _make_button("Set Rank", ui_theme)
	set_rank_btn.connect("pressed", self, "_on_set_map_rank_pressed")
	vbox.add_child(set_rank_btn)

	ranker_status_label = Label.new()
	ranker_status_label.autowrap = true
	ranker_status_label.theme = ui_theme
	vbox.add_child(ranker_status_label)

	vbox.add_child(HSeparator.new())

	ranker_republish_button = _make_button("Republish Missing Ranked Maps", ui_theme)
	ranker_republish_button.connect("pressed", self, "_on_republish_missing_pressed")
	vbox.add_child(ranker_republish_button)

	ranker_republish_status_label = Label.new()
	ranker_republish_status_label.autowrap = true
	ranker_republish_status_label.theme = ui_theme
	vbox.add_child(ranker_republish_status_label)

	ranker_canvas.visible = not _load_admin_ui_hidden()
	call_deferred("_place_rank_button")

func _toggle_ranker_panel():
	ranker_panel.visible = not ranker_panel.visible
	if ranker_panel.visible:
		ranker_canvas.visible = true
		if _panels_embedded:
			call_deferred("_position_ranker_panel")
		_refresh_ranker_panel_for_selected_song()

# Opens the Rank panel just under the Rank button, sized to its contents.
func _position_ranker_panel():
	if ranker_panel == null or ranker_toggle_button == null or not ranker_toggle_button.is_inside_tree():
		return
	# Wrapping labels need a width before the panel can measure its height.
	for l in [ranker_song_label, ranker_status_label, ranker_republish_status_label]:
		if l != null: l.rect_min_size.x = 280
	ranker_panel.rect_min_size = Vector2(320, 0)
	ranker_panel.rect_size = Vector2(320, 0)
	var under: Control = rst_button if rst_button != null and ranker_toggle_button.get_parent() == rst_box else ranker_toggle_button
	var r: Rect2 = under.get_global_rect()
	var vs: Vector2 = get_viewport().get_visible_rect().size
	move_child(ranker_panel, get_child_count() - 1)
	var size: Vector2 = ranker_panel.rect_size
	ranker_panel.rect_position = Vector2(
		clamp(r.position.x, 8, vs.x - size.x - 8),
		clamp(r.position.y + r.size.y + 6, 8, vs.y - size.y - 8))

func _refresh_ranker_panel_for_selected_song():
	if ranker_song_label == null:
		return
	ranker_song_label.text = "Selected: %s" % _get_selected_song_name()
	var lobby_manager = _get_lobby_manager()
	if lobby_manager != null and Rhythia.selected_song != null:
		lobby_manager.get_map_rank(String(Rhythia.selected_song.id))
	ranker_status_label.text = ""

func _on_set_map_rank_pressed():
	if Rhythia.selected_song == null:
		ranker_status_label.text = "No map selected."
		return
	var lobby_manager = _get_lobby_manager()
	if lobby_manager == null:
		return
	ranker_status_label.text = "Setting..."
	lobby_manager.set_map_rank(String(Rhythia.selected_song.id), _get_selected_song_name(), int(ranker_xp_input.value), Rhythia.selected_song.compute_chart_hash())
	lobby_manager.publish_map_to_server(String(Rhythia.selected_song.id))

# Asked again every 10 s until the server answers: when the server was down
# (or restarting) as the menu opened, the one question used to get lost and
# the Rank Map button never showed until the game was restarted.
var _ranker_status_answered: bool = false
func _ask_ranker_status():
	var lobby_manager = _get_lobby_manager()
	if _ranker_status_answered or lobby_manager == null or not is_inside_tree():
		return
	lobby_manager.check_ranker_status()
	get_tree().create_timer(10.0).connect("timeout", self, "_ask_ranker_status")

func _on_ranker_status_received(is_ranker: bool):
	_ranker_status_answered = true
	if not is_ranker:
		# (a "no" from before the sign-in: the permissions already here say yes)
		var lm = _get_lobby_manager()
		if lm == null or not lm.has_perm("ranking"):
			return
	_build_ranker_ui()
	var lobby_manager = _get_lobby_manager()
	if lobby_manager != null and not lobby_manager.is_connected("map_rank_info_received", self, "_on_map_rank_info_received"):
		lobby_manager.connect("map_rank_info_received", self, "_on_map_rank_info_received")
		lobby_manager.connect("set_map_rank_result", self, "_on_set_map_rank_result_received")
		lobby_manager.connect("unpublished_ranked_maps_received", self, "_on_unpublished_ranked_maps_received")

func _on_republish_missing_pressed():
	var lobby_manager = _get_lobby_manager()
	if lobby_manager == null:
		return
	ranker_republish_status_label.text = "Checking for ranked maps missing from the server..."
	lobby_manager.list_unpublished_ranked_maps()

func _on_unpublished_ranked_maps_received(song_ids: Array):
	if ranker_republish_status_label == null:
		return
	var lobby_manager = _get_lobby_manager()
	if song_ids.size() == 0:
		ranker_republish_status_label.text = "Every ranked map is already on the server."
		return
	var queued = 0
	for song_id in song_ids:
		if Rhythia.registry_song and Rhythia.registry_song.get_item(String(song_id), Globals.SEARCH_ID):
			lobby_manager.publish_map_to_server(String(song_id))
			queued += 1
	if queued > 0:
		ranker_republish_status_label.text = "%d ranked maps missing from the server — uploading %d you have locally..." % [song_ids.size(), queued]
	else:
		ranker_republish_status_label.text = "%d ranked maps missing from the server, but you don't have any of them locally." % song_ids.size()

func _compute_auto_xp(note_count: int, last_ms: float) -> int:
	var duration_s = last_ms / 1000.0
	if note_count <= 0 or duration_s <= 0:
		return 0
	var nps = note_count / duration_s
	var xp = 0.32 * pow(nps, 1.8) * pow(duration_s, 0.3)
	return int(clamp(round(xp), 1, 10000))

func _on_map_rank_info_received(song_id: String, ranked: bool, xp: int, _content_hash: String):
	if ranker_status_label == null or Rhythia.selected_song == null or String(Rhythia.selected_song.id) != song_id:
		return
	if ranked:
		ranker_xp_input.value = xp
		ranker_status_label.text = "Currently ranked: %d XP" % xp
	else:
		var suggested = _compute_auto_xp(Rhythia.selected_song.note_count, Rhythia.selected_song.last_ms)
		ranker_xp_input.value = suggested
		ranker_status_label.text = "Not currently ranked. Suggested: %d XP." % suggested

func _on_set_map_rank_result_received(ok: bool, song_id: String, xp: int):
	if ranker_status_label == null:
		return
	ranker_status_label.text = ("Set to %d XP." % xp) if ok else "Failed — you may have been removed as a ranker."

func _unhandled_input(event: InputEvent):
	if _rebinding_action != "":
		if event is InputEventKey and event.pressed and not event.echo:
			if event.scancode != KEY_ESCAPE:
				_set_action_key(_rebinding_action, event)
			_cancel_keybind_rebind()
			get_tree().set_input_as_handled()
			return
		if event is InputEventMouseButton and event.pressed:
			_cancel_keybind_rebind()
			return

	if event is InputEventKey and event.pressed and not event.echo and event.scancode == KEY_A and event.control and event.shift:
		if ranker_canvas != null:
			ranker_canvas.visible = not ranker_canvas.visible
			_save_admin_ui_hidden(not ranker_canvas.visible)

	if event.is_action_pressed("toggle_profile") and not event.echo and profile_canvas != null:
		profile_canvas.visible = not profile_canvas.visible
		_save_profile_ui_hidden(not profile_canvas.visible)


func _build_keybinds_settings_tab():
	var tab_container = get_node_or_null("Main/Settings/S/F/TabContainer")
	if tab_container == null or tab_container.has_node("Keybinds"):
		return
	var ui_theme = load("res://uitheme.tres")

	var tab = VBoxContainer.new()
	tab.name = "Keybinds"
	tab.add_constant_override("separation", 4)

	var margin = MarginContainer.new()
	margin.add_constant_override("margin_left", 16)
	margin.add_constant_override("margin_right", 16)
	margin.add_constant_override("margin_top", 12)
	margin.add_constant_override("margin_bottom", 12)
	tab.add_child(margin)

	var list = VBoxContainer.new()
	list.add_constant_override("separation", 6)
	margin.add_child(list)

	var hint = Label.new()
	hint.text = "\"Yo, I got that reference\""
	hint.theme = ui_theme
	hint.autowrap = true
	list.add_child(hint)
	# every keybind off at once (each row's On turns one off)
	var all_off = CheckBox.new()
	all_off.text = "Turn all keybinds off"
	all_off.theme = ui_theme
	all_off.hint_tooltip = "None of these keys (or controller buttons) do anything while this is on"
	all_off.pressed = bool(_keybind_config().get_value("keybinds_off", "_all", false))
	all_off.connect("toggled", self, "_on_all_keybinds_off")
	list.add_child(all_off)
	list.add_child(HSeparator.new())
	_keybind_rows = []

	for action in Rhythia.KEYBIND_ACTIONS:
		if not InputMap.has_action(action):
			continue
		var row = HBoxContainer.new()
		row.add_constant_override("separation", 10)

		var name_label = Label.new()
		name_label.text = action
		name_label.theme = ui_theme
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)

		var key_btn = _make_button(_get_action_key_text(action), ui_theme)
		key_btn.rect_min_size = Vector2(160, 32)
		key_btn.connect("pressed", self, "_on_keybind_button_pressed", [key_btn, action])
		row.add_child(key_btn)

		var on_box = CheckBox.new()
		on_box.text = "On"
		on_box.theme = ui_theme
		on_box.hint_tooltip = "Turn this keybind off (its key does nothing)"
		on_box.pressed = not bool(_keybind_config().get_value("keybinds_off", action, false))
		on_box.connect("toggled", self, "_on_keybind_toggled", [action])
		row.add_child(on_box)
		_keybind_rows.append([action, key_btn, on_box])

		list.add_child(row)

	_refresh_keybind_rows()
	tab_container.add_child(tab)
	tab_container.connect("tab_changed", self, "_on_settings_tab_changed")

var _keybind_rows := [] # [action, key button, On box]

func _keybind_config() -> ConfigFile:
	var c = ConfigFile.new()
	c.load("user://settings.cfg")
	return c

func _on_keybind_toggled(on: bool, action: String):
	Rhythia.set_keybind_on(action, on)
	_refresh_keybind_rows()

func _on_all_keybinds_off(off: bool):
	Rhythia.set_keybind_on("_all", not off)
	_refresh_keybind_rows()

func _refresh_keybind_rows():
	for r in _keybind_rows:
		if is_instance_valid(r[1]):
			r[1].text = _get_action_key_text(r[0]) if Rhythia.keybind_on(r[0]) else "(off)"
			r[1].disabled = not Rhythia.keybind_on(r[0])

func _on_settings_tab_changed(_tab_index):
	_cancel_keybind_rebind()

func _get_action_key_text(action: String) -> String:
	for event in InputMap.get_action_list(action):
		if event is InputEventKey:
			return event.as_text()
	return "(unbound)"

func _on_keybind_button_pressed(btn: Button, action: String):
	if _rebinding_button != null and _rebinding_button != btn:
		_rebinding_button.text = _get_action_key_text(_rebinding_action)
	_rebinding_action = action
	_rebinding_button = btn
	btn.text = "Press a key..."

func _cancel_keybind_rebind():
	if _rebinding_button != null:
		_rebinding_button.text = _get_action_key_text(_rebinding_action)
	_rebinding_action = ""
	_rebinding_button = null

func _set_action_key(action: String, event: InputEventKey):
	InputMap.action_erase_events(action)
	var new_event = InputEventKey.new()
	new_event.scancode = event.scancode
	InputMap.action_add_event(action, new_event)
	var config = ConfigFile.new()
	config.load("user://settings.cfg")
	config.set_value("keybinds", action, event.scancode)
	config.save("user://settings.cfg")
	if _rebinding_button != null:
		_rebinding_button.text = _get_action_key_text(action)

# (staff tools in the game: the MOTD button; the admin panel is on the website)
func _on_perms_changed():
	_update_motd_button()
	# The ranker check can be answered before the game has signed in (the
	# server then says no, and it isn't asked again): the ranking permission
	# coming with the sign-in builds Rank Map too.
	var lm = _get_lobby_manager()
	if ranker_canvas == null and lm != null and lm.has_perm("ranking"):
		_on_ranker_status_received(true)

func _update_lobby_ui(_code = null): # lobby_joined passes the lobby code
	var lobby_manager = _get_lobby_manager()
	if lobby_canvas == null or lobby_manager == null:
		return
	var lobby_active = lobby_manager.lobby_active
	var is_host = lobby_manager.is_host

	lobby_start_button.disabled = not lobby_active or not is_host or not lobby_manager.all_players_ready()
	lobby_start_button.text = "Start Game" if (not lobby_active or lobby_manager.all_players_ready()) else "Waiting for maps..."
	lobby_leave_button.disabled = not lobby_active
	lobby_host_button.disabled = lobby_active or Rhythia.offline_mode
	lobby_join_button.disabled = lobby_active or Rhythia.offline_mode
	if _offline_box != null and is_instance_valid(_offline_box):
		_offline_box.visible = Rhythia.offline_mode

	lobby_setup_box.visible = not lobby_active
	lobby_active_box.visible = lobby_active
	lobby_chat_box.visible = lobby_active and not Rhythia.mute_lobby_chat

	if lobby_error_label.visible and OS.get_ticks_msec() >= _status_error_until_msec:
		lobby_error_label.visible = false

	if not lobby_active:
		lobby_status_label.text = "Not in a lobby"
		for child in lobby_player_list_box.get_children():
			child.queue_free()
		_clear_lobby_chat()
		return

	var state = lobby_manager.lobby_state
	lobby_status_label.text = "Hosting a lobby" if is_host else "In a lobby"
	if lobby_manager.coop_on():
		# (co-op: how the notes are shared, and that it doesn't count)
		var coop_n: int = lobby_manager.coop_count()
		lobby_status_label.text = "%s co-op lobby: %s (%d player%s, not ranked)" % ["Hosting a" if is_host else "In a", lobby_manager.COOP_MODE_NAMES.get(lobby_manager.coop_mode(), "Any note"), coop_n, "" if coop_n == 1 else "s"]
	lobby_code_label.text = lobby_manager.lobby_code
	lobby_map_label.full = "Map: %s" % (state.get("song_name", "") if state.get("song_name", "") != "" else "none yet")
	lobby_selected_map_label.full = ("Your selected map: %s" % _get_selected_song_name()) if is_host else "The host picks the map"
	lobby_map_button.disabled = not is_host
	if lobby_pick_button != null and is_instance_valid(lobby_pick_button):
		lobby_pick_button.visible = is_host

	_rebuild_player_list(lobby_manager.players, lobby_manager.local_peer_id)

func _format_mods(mods: Dictionary) -> String:
	if mods.empty():
		return "none"
	var parts = []
	if mods.get("nofail", false): parts.append("Nofail")
	var speed_level = mods.get("speed_level", Globals.SPEED_NORMAL)
	if speed_level != Globals.SPEED_NORMAL:
		match speed_level:
			Globals.SPEED_MMMM: parts.append("Speed----")
			Globals.SPEED_MMM: parts.append("Speed---")
			Globals.SPEED_MM: parts.append("Speed--")
			Globals.SPEED_M: parts.append("Speed-")
			Globals.SPEED_P: parts.append("Speed+")
			Globals.SPEED_PP: parts.append("Speed++")
			Globals.SPEED_PPP: parts.append("Speed+++")
			Globals.SPEED_PPPP: parts.append("Speed++++")
			Globals.SPEED_CUSTOM: parts.append("Speed %s%%" % [mods.get("speed_custom", 1.0) * 100])
	if mods.get("sudden_death", false): parts.append("SuddenDeath")
	if mods.get("extra_energy", false): parts.append("Energy+")
	if mods.get("no_regen", false): parts.append("NoRegen")
	if mods.get("mirror_x", false) or mods.get("mirror_y", false):
		var mirrorst = "Mirror"
		if mods.get("mirror_x", false): mirrorst += "X"
		if mods.get("mirror_y", false): mirrorst += "Y"
		parts.append(mirrorst)
	if mods.get("ghost", false): parts.append("Ghost")
	if mods.get("nearsighted", false): parts.append("Nearsight")
	if mods.get("hardrock", false): parts.append("Hard Rock")
	if mods.get("harderrock", false): parts.append("Harder Rock")
	if mods.get("hard_mode", false): parts.append("Hard Mode")
	if mods.get("true_flashlight", false): parts.append("True Flashlight")
	elif mods.get("flashlight", false): parts.append("Flashlight")
	if mods.get("mod_360", false): parts.append("360%s%s" % [" Shuffle" if mods.get("mod_360_shuffle", false) else "", "" if is_equal_approx(float(mods.get("mod_360_speed", 1)), 1.0) else " x%s" % mods.get("mod_360_speed", 1)])
	if mods.get("strobe", false): parts.append("Strobe!!!")
	if mods.get("blox_saber", false): parts.append("Blox Saber")
	if mods.get("drunk", false): parts.append("Drunk")
	if mods.get("rotate_right", false): parts.append("Rotate Right")
	if mods.get("rotate_left", false): parts.append("Rotate Left")
	if mods.get("flip_right", false): parts.append("Flip Right")
	if mods.get("flip_left", false): parts.append("Flip Left")
	var start_offset = float(mods.get("start_offset", 0.0))
	if start_offset != 0.0: parts.append("Start %+dms" % int(start_offset))

	if parts.size() == 0:
		return "none"
	var txt = ""
	for i in range(parts.size()):
		if i != 0: txt += ", "
		txt += parts[i]
	return txt

func _make_player_tag_label(p: Dictionary) -> Label:
	var tag_text = Globals.s(p.get("tag_text", ""))
	if tag_text == "":
		return null
	var tag_color_str = Globals.s(p.get("tag_color", ""))
	var tag_color = Color(tag_color_str) if tag_color_str != "" else Color(1, 1, 1)
	var label = Label.new()
	label.text = "● [%s]" % tag_text
	label.add_color_override("font_color", tag_color)
	return label

func _rebuild_player_list(players: Array, local_peer_id: int):
	var S = _online_style()
	for child in lobby_player_list_box.get_children():
		child.queue_free()
	if players.size() == 0:
		lobby_player_list_box.add_child(S.label("Waiting for players...", S.f_small, S.DIM))
		return
	var lobby_manager = _get_lobby_manager()
	var viewer_is_host = lobby_manager != null and lobby_manager.is_host
	for p in players:
		var row = S.card(lobby_player_list_box)
		var pname: String = Globals.s(p.get("name", "Player"))
		row.add_child(S.avatar(pname, Globals.s(p.get("avatar_url", "")), self))
		var texts := VBoxContainer.new()
		texts.add_constant_override("separation", 0)
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(texts)
		var you: bool = int(p.get("peer_id", -1)) == local_peer_id
		# (a long name ends in "…" instead of pushing the card's buttons out)
		# the name, and their trophies by it (the ranked maps they're #1 on: Trophy.gd)
		var name_row := HBoxContainer.new()
		name_row.add_constant_override("separation", 8)
		var nl = S.fit_label(pname + ("  (you)" if you else ""), S.f_bold, S.TEXT)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_row.add_child(nl)
		var tro = p.get("trophies")
		if tro is int or tro is float: # (also 0; an older server sends none)
			var TR = load("res://scripts/ui/Trophy.gd")
			name_row.add_child(TR.row(int(tro), S.f_bold, TR.GOLD))
		texts.add_child(name_row)
		var state := "Ready"
		var col: Color = S.PLAYING
		if p.get("missing_map", false):
			state = "Downloading the map..."
			col = S.BAD
		elif not p.get("map_ready", false):
			state = "Checking the map..."
			col = S.WAITING
		texts.add_child(S.label(state, S.f_small, col))
		var tag_label = _make_player_tag_label(p)
		if tag_label != null:
			tag_label.add_font_override("font", S.f_small)
			tag_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(tag_label)
		if p.get("is_host", false):
			row.add_child(S.badge("HOST", S.PINK))
		var target_peer_id = int(p.get("peer_id", -1))
		if viewer_is_host and not p.get("is_host", false) and target_peer_id != local_peer_id:
			var b = S.make_button("Make host", self, "_on_make_host_pressed", [target_peer_id], false, true)
			b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(b)

func _on_make_host_pressed(target_peer_id: int):
	var lobby_manager = _get_lobby_manager()
	if lobby_manager != null:
		lobby_manager.transfer_host(target_peer_id)

func _on_copy_code_pressed():
	var lobby_manager = _get_lobby_manager()
	if lobby_manager != null and lobby_manager.lobby_code != "":
		OS.clipboard = lobby_manager.lobby_code
		lobby_status_label.text = "Code copied!"

func _apply_chat_ban(_b = null):
	preload("res://scripts/ui/ChatBan.gd").apply(lobby_chat_input, lobby_chat_send, preload("res://scripts/ui/ChatBan.gd").banned())

func _on_lobby_chat_send_pressed():
	_send_lobby_chat_from_input()

func _on_lobby_chat_submitted(_text: String):
	_send_lobby_chat_from_input()

func _send_lobby_chat_from_input():
	if lobby_chat_input == null:
		return
	var text = lobby_chat_input.text
	var lobby_manager = _get_lobby_manager()
	# /share, /profile, /report, /help (ChatCommands.gd)
	if lobby_manager != null and preload("res://scripts/ui/ChatCommands.gd").handle(self, text, lobby_manager, "send_chat_message"):
		pass
	elif lobby_manager != null:
		lobby_manager.send_chat_message(text)
	lobby_chat_input.text = ""
	lobby_chat_input.grab_focus()

func _on_chat_message_received(peer_id: int, name: String, text: String, _ts: float):
	if lobby_chat_log_box == null or Rhythia.mute_lobby_chat:
		return
	var lobby_manager = _get_lobby_manager()
	var is_you = lobby_manager != null and peer_id == lobby_manager.local_peer_id
	# (a RichTextLabel, so emoji show as pictures: Emoji.gd)
	var line = RichTextLabel.new()
	line.fit_content_height = true
	line.scroll_active = false
	line.selection_enabled = true
	line.mouse_filter = Control.MOUSE_FILTER_PASS
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_color_override("default_color", Color(0.65, 0.85, 1.0) if is_you else Color(1, 1, 1))
	var lf = lobby_chat_input.get_font("font") if lobby_chat_input != null else null
	if lf != null:
		line.add_font_override("normal_font", lf)
	line.set_meta("chat", [name, text, String(lobby_manager.get("last_chat_id")) if lobby_manager != null and lobby_manager.get("last_chat_id") != null else ""])
	_draw_lobby_line(line)
	# (someone you blocked: folded away, "1 blocked message  Show")
	preload("res://scripts/ui/BlockedChat.gd").place(lobby_chat_log_box, line, String(line.get_meta("chat")[2]), lobby_manager)
	preload("res://scripts/ui/BlockedChat.gd").trim(lobby_chat_log_box, LOBBY_CHAT_MAX_LINES)
	if lobby_chat_scroll != null:
		yield(get_tree(), "idle_frame")
		lobby_chat_scroll.scroll_vertical = int(lobby_chat_scroll.get_v_scrollbar().max_value)

func _draw_lobby_line(line: RichTextLabel):
	var d: Array = line.get_meta("chat")
	var lf = lobby_chat_input.get_font("font") if lobby_chat_input != null else null
	var px: int = int(lf.get_height()) if lf != null else 18
	line.clear()
	var who: bool = preload("res://scripts/ui/ChatReactions.gd").name_start(line, String(d[2]), String(d[0]), _get_lobby_manager()) # (staff: right-click)
	line.add_text(String(d[0]) + ": ")
	preload("res://scripts/ui/ChatReactions.gd").name_end(line, who)
	preload("res://scripts/ui/ChatCommands.gd").add_text(line, String(d[1]), px) # (emoji, share links)
	preload("res://scripts/ui/ChatReactions.gd").add(line, String(d[2]), _get_lobby_manager(), int(px * 0.85)) # (reactions)

# someone reacted to a lobby chat line: that line is drawn again
func _on_lobby_chat_reactions(mid: String):
	if lobby_chat_log_box == null or mid == "":
		return
	for line in lobby_chat_log_box.get_children():
		if line is RichTextLabel and line.has_meta("chat") and String(line.get_meta("chat")[2]) == mid:
			_draw_lobby_line(line)

# a message deleted by staff: its line goes (lobby chat and the small global chat)
func _on_chat_deleted(mid: String):
	for box in [lobby_chat_log_box, global_chat_log_box]:
		if box == null or not is_instance_valid(box):
			continue
		for line in box.get_children():
			var lm_id := ""
			if line.has_meta("chat"):
				lm_id = String(line.get_meta("chat")[2])
			elif line.has_meta("chat_mid"):
				lm_id = String(line.get_meta("chat_mid"))
			if lm_id != "" and lm_id == mid:
				line.queue_free()

func _clear_lobby_chat():
	if lobby_chat_log_box == null:
		return
	for child in lobby_chat_log_box.get_children():
		child.queue_free()

# you blocked or unblocked someone: both chats drawn again from their history
# (their lines folded away, or back)
func _on_blocked_changed():
	for box in [lobby_chat_log_box, global_chat_log_box]:
		if box == null or not is_instance_valid(box):
			continue
		for child in box.get_children():
			box.remove_child(child)
			child.queue_free()
	_replay_chat_history()

func _on_global_chat_send_pressed():
	_send_global_chat_from_input()

func _on_global_chat_submitted(_text: String):
	_send_global_chat_from_input()

func _send_global_chat_from_input():
	if global_chat_input == null:
		return
	var text = global_chat_input.text
	var lobby_manager = _get_lobby_manager()
	if lobby_manager != null and preload("res://scripts/ui/ChatCommands.gd").handle(self, text, lobby_manager, "send_global_chat_message"):
		pass
	elif lobby_manager != null:
		lobby_manager.send_global_chat_message(text)
	global_chat_input.text = ""
	global_chat_input.grab_focus()

func _on_global_chat_message_received(client_id: String, name: String, text: String, _ts: float):
	if global_chat_log_box == null or Rhythia.chat_hidden():
		return
	var is_you = client_id != "" and client_id == Rhythia.cid
	var line = Label.new()
	line.text = "%s: %s" % [name, preload("res://scripts/ui/ChatCommands.gd").plain(text)]
	line.autowrap = true
	if global_chat_input != null and global_chat_input.has_font_override("font"):
		line.add_font_override("font", global_chat_input.get_font("font"))
	if is_you:
		line.add_color_override("font_color", Color(0.65, 0.85, 1.0))
	elif preload("res://scripts/ui/ChatMention.gd").mentions_me(text, _get_lobby_manager()):
		line.add_color_override("font_color", Color(1.0, 0.55, 0.75)) # (you're mentioned)
	var glm = _get_lobby_manager()
	var gmid: String = String(glm.get("last_chat_id")) if glm != null and glm.get("last_chat_id") != null else ""
	preload("res://scripts/ui/BlockedChat.gd").place(global_chat_log_box, line, gmid, glm) # (blocked: folded away)
	if glm != null:
		preload("res://scripts/ui/ChatReactions.gd").moderate_label(line, gmid, name, glm) # (right-click: friend / block; staff: delete / ban)
	preload("res://scripts/ui/BlockedChat.gd").trim(global_chat_log_box, GLOBAL_CHAT_MAX_LINES)
	if global_chat_scroll != null:
		yield(get_tree(), "idle_frame")
		global_chat_scroll.scroll_vertical = int(global_chat_scroll.get_v_scrollbar().max_value)

# Profile and Online live on their own pages in the left sidebar. The panels
# built above are moved into those pages and stretched to fill them.
const ONLINE_PAGE_INDEX = 8
var _panels_embedded: bool = false

func _fill_page(c: Control, l: float, t: float, r: float, b: float):
	c.anchor_left = 0; c.anchor_top = 0; c.anchor_right = 1; c.anchor_bottom = 1
	c.margin_left = l; c.margin_top = t; c.margin_right = -r; c.margin_bottom = -b
	c.rect_min_size = Vector2()

func _embed_panels_in_pages():
	var online_page = get_node_or_null("Main/Online")
	var profile_page = get_node_or_null("Main/Profile")
	if online_page == null or profile_page == null or lobby_panel == null or profile_panel == null:
		return
	_panels_embedded = true

	lobby_canvas.remove_child(lobby_panel)
	online_page.add_child(lobby_panel)
	_fill_page(lobby_panel, 70, 24, 24, 60)
	if lobby_panel.get_child_count() > 0:
		lobby_panel.get_child(0).rect_min_size = Vector2()
	lobby_panel.visible = true
	lobby_toggle_button.visible = false
	if lobby_close_button != null:
		lobby_close_button.text = "Back to Maps"
	_layout_online_columns()
	_place_rank_button()

	var slot = profile_page.get_slot() if profile_page.has_method("get_slot") else profile_page
	profile_canvas.remove_child(profile_panel)
	slot.add_child(profile_panel)
	_fill_page(profile_panel, 0, 0, 0, 0)
	profile_panel.visible = true
	profile_toggle_button.visible = false

var _online_root: VBoxContainer
var _online_header: Control
var _online_cols: Control

# The Rank Map button sits in the top bar, just left of the Search box, and
# only shows while a map's screen is open. Its panel opens right under it.
func _place_rank_button():
	if ranker_toggle_button == null:
		return
	if ranker_panel != null and ranker_panel.get_parent() != self:
		ranker_panel.get_parent().remove_child(ranker_panel)
		add_child(ranker_panel)
	if not _ensure_rst():
		return
	ranker_toggle_button.text = "Rank Map"
	ranker_toggle_button.hint_tooltip = "Rank this map (set its XP)"
	_put_in_rst(ranker_toggle_button)
	_update_rank_button()

# ---- MOTD: today's Map of the Day (admins: the game has the admin key).
# Next to Rank Map, while a map's screen is open. Ranks the map too (with the
# Rank panel's XP, or the server's suggestion) when it isn't ranked yet.
var motd_button: Button = null
var motd_list_button: Button = null # (the list of the ones to come: MotdList.gd)
func _update_motd_list_button(lm):
	var show: bool = lm != null and lm.has_perm("ranking")
	if motd_list_button == null:
		if not show or not _ensure_rst():
			return
		motd_list_button = Button.new()
		motd_list_button.name = "MotdListButton"
		motd_list_button.text = "MOTD list"
		motd_list_button.hint_tooltip = "The Maps of the Day to come: add this map, put them in order, remove one"
		motd_list_button.rect_min_size = Vector2(0, 28)
		motd_list_button.focus_mode = Control.FOCUS_NONE
		motd_list_button.add_color_override("font_color", Color(1, 0.9, 0.05))
		motd_list_button.add_color_override("font_color_hover", Color(1, 0.95, 0.4))
		motd_list_button.connect("pressed", self, "_on_motd_list_pressed")
		_put_in_rst(motd_list_button)
		lm.connect("motd_list_received", self, "_on_motd_list")
	if motd_list_button.visible != show:
		motd_list_button.visible = show

func _on_motd_list_pressed():
	preload("res://scripts/ui/MotdList.gd").open_on(motd_list_button, funcref(self, "_motd_list_add"))

func _motd_list_add():
	var lm = _get_lobby_manager()
	if lm == null or Rhythia.selected_song == null:
		return
	var m := {op = "add", song_id = String(Rhythia.selected_song.id), song_name = _get_selected_song_name().substr(0, 200), content_hash = Rhythia.selected_song.compute_chart_hash()}
	var xp := _motd_xp()
	if xp > 0:
		m["xp"] = xp
	lm.motd_list_op(m)
	lm.publish_map_to_server(String(Rhythia.selected_song.id)) # (everyone can then download it)

func _on_motd_list(op: String, ok: bool, error: String, song_name: String, _list: Array):
	if op == "add":
		Globals.notify(Globals.NOTIFY_SUCCEED if ok else Globals.NOTIFY_WARN, "%s is on the Map of the Day list." % song_name if ok else error, "Map of the Day list")

# The Christmas maps (December): a button beside the search box that opens their
# calendar (AdventWindow.gd), with how many of the 25 you have done on it.
var advent_button: Button = null
func _update_advent_button(lm):
	# (breck sees it before December too: the maps have to be picked before their days come)
	var show: bool = lm != null and (lm.advent_shown() or bool(lm.advent.get("can_pick", false)))
	if advent_button == null:
		if not show:
			return
		var row = get_node_or_null("Main/Maps/MapRegistry/T")
		if row == null:
			return
		advent_button = Button.new()
		advent_button.name = "AdventButton"
		advent_button.hint_tooltip = "The Christmas maps: a new one opens every day until Christmas. Pass all 25 for a badge, a card and a wreath frame."
		advent_button.rect_min_size = Vector2(0, 28)
		advent_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		advent_button.size_flags_horizontal = 0
		advent_button.focus_mode = Control.FOCUS_NONE
		var like = row.get_node_or_null("Random")
		if like != null:
			advent_button.theme = like.theme
		# (its own look, so it can't be missed among the grey buttons: dark green, a red edge)
		var OS_ = preload("res://scripts/ui/menu/OnlineStyle.gd")
		var box = OS_.flat(Color(0.05, 0.36, 0.2), 4, Color(0.89, 0.19, 0.25), 2, 10, 2)
		var box_hover = OS_.flat(Color(0.08, 0.46, 0.26), 4, Color(1.0, 0.4, 0.45), 2, 10, 2)
		advent_button.add_stylebox_override("normal", box)
		advent_button.add_stylebox_override("hover", box_hover)
		advent_button.add_stylebox_override("pressed", box_hover)
		advent_button.add_stylebox_override("focus", StyleBoxEmpty.new())
		for cname in ["font_color", "font_color_hover", "font_color_pressed"]:
			advent_button.add_color_override(cname, Color(1, 1, 1))
		advent_button.connect("pressed", self, "_on_advent_pressed")
		row.add_child(advent_button)
		var search = row.get_node_or_null("Search")
		if search != null:
			row.move_child(advent_button, search.get_index())
	# (the pickers set the maps in it: it is in their RST menu)
	var picker: bool = lm != null and bool(lm.advent.get("can_pick", false))
	if picker and _ensure_rst():
		if advent_button.get_parent() != rst_box:
			_put_in_rst(advent_button)
	elif advent_button.get_parent() != null and advent_button.get_parent() == rst_box:
		var row0 = get_node_or_null("Main/Maps/MapRegistry/T")
		if row0 != null:
			rst_box.remove_child(advent_button)
			advent_button.size_flags_horizontal = 0
			advent_button.rect_min_size = Vector2(0, 28)
			row0.add_child(advent_button)
			var s0 = row0.get_node_or_null("Search")
			if s0 != null:
				row0.move_child(advent_button, s0.get_index())
	if advent_button.visible != show:
		advent_button.visible = show
	if show:
		var text := "Christmas %d/%d" % [int(lm.advent.get("done", 0)), int(lm.advent.get("total", 25))]
		if bool(lm.advent.get("test", false)) and bool(lm.advent.get("can_pick", false)):
			# (the test server, for the pickers: the calendar has the pretend switch)
			text += "  (test: pretend %s)" % ("day %d" % int(lm.advent.get("test_day", 0)) if int(lm.advent.get("test_day", 0)) > 0 else "off")
		if advent_button.text != text:
			advent_button.text = text

func _on_advent_pressed():
	preload("res://scripts/ui/AdventWindow.gd").open_on(advent_button)

func _update_motd_button():
	var lm = _get_lobby_manager()
	_update_advent_button(lm)
	_update_motd_list_button(lm)
	var show: bool = lm != null and lm.has_admin_key() and _map_screen_open()
	var admin: bool = lm != null and lm.has_admin_key()
	if motd_button == null:
		if not admin or not _ensure_rst():
			_update_rst()
			return
		motd_button = Button.new()
		motd_button.name = "MotdButton"
		motd_button.text = "MOTD"
		motd_button.hint_tooltip = "Make this map today's Map of the Day (ranked, at the top of everyone's maps)"
		motd_button.focus_mode = Control.FOCUS_NONE
		motd_button.add_color_override("font_color", Color(1, 0.9, 0.05))
		motd_button.add_color_override("font_color_hover", Color(1, 0.95, 0.4))
		motd_button.connect("pressed", self, "_on_motd_pressed")
		_put_in_rst(motd_button)
		if not lm.is_connected("admin_motd_result", self, "_on_motd_result"):
			lm.connect("admin_motd_result", self, "_on_motd_result")
	# (in the RST menu while you have the admin key; it works on the open map)
	if motd_button.visible != admin:
		motd_button.visible = admin
	var is_it: bool = show and lm.is_motd(String(Rhythia.selected_song.id))
	var off: bool = not show or is_it
	if motd_button.disabled != off:
		motd_button.disabled = off
		motd_button.hint_tooltip = "This is today's Map of the Day" if is_it else ("Make this map today's Map of the Day (ranked, at the top of everyone's maps)" if show else "Open a map's screen to make it the Map of the Day")
	_update_rst()

# ---- RST (staff): one button left of the Search box that opens a small menu
# with the staff buttons that each used to sit in the bar: MOTD, MOTD list,
# Rank Map and, for the Christmas map pickers, the Christmas calendar (where
# they set the maps). It only shows for staff. MOTD and Rank Map work on the
# map whose screen is open (greyed out without one).
const RST_ORDER := ["MotdButton", "MotdListButton", "RankMap", "AdventButton"]
var rst_button: Button = null
var rst_layer: Control = null
var rst_menu: PanelContainer = null
var rst_box: VBoxContainer = null

func _ensure_rst() -> bool:
	if rst_button != null and is_instance_valid(rst_button):
		return true
	var row = get_node_or_null("Main/Maps/MapRegistry/T")
	if row == null:
		return false
	var like = row.get_node_or_null("Random")
	rst_button = Button.new()
	rst_button.name = "RstButton"
	rst_button.text = "RST"
	rst_button.hint_tooltip = "Staff tools: MOTD, MOTD list, Rank Map, Christmas maps"
	rst_button.rect_min_size = Vector2(46, 28) # (the bar squeezes its buttons: "RST" was cut to "RS")
	rst_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rst_button.size_flags_horizontal = 0
	rst_button.focus_mode = Control.FOCUS_NONE
	rst_button.visible = false
	if like != null:
		rst_button.theme = like.theme
	rst_button.add_color_override("font_color", Color(1, 0.9, 0.05))
	rst_button.add_color_override("font_color_hover", Color(1, 0.95, 0.4))
	rst_button.connect("pressed", self, "_on_rst_pressed")
	row.add_child(rst_button)
	var search = row.get_node_or_null("Search")
	if search != null:
		row.move_child(rst_button, search.get_index())
	row.call_deferred("queue_sort")
	# the menu: over everything, closed by a click anywhere else
	rst_layer = Control.new()
	rst_layer.name = "RstLayer"
	rst_layer.anchor_right = 1
	rst_layer.anchor_bottom = 1
	rst_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rst_layer.visible = false
	var catcher := Control.new()
	catcher.anchor_right = 1
	catcher.anchor_bottom = 1
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	catcher.add_to_group("wheel_blocker")
	catcher.connect("gui_input", self, "_on_rst_outside")
	rst_layer.add_child(catcher)
	rst_menu = PanelContainer.new()
	rst_menu.name = "RstMenu"
	if like != null:
		rst_menu.theme = like.theme
	rst_menu.add_stylebox_override("panel", preload("res://scripts/ui/menu/OnlineStyle.gd").flat(Color(0.05, 0.05, 0.07, 0.97), 6, Color(1, 0.9, 0.05, 0.5), 1, 8, 8))
	rst_layer.add_child(rst_menu)
	rst_box = VBoxContainer.new()
	rst_box.add_constant_override("separation", 6)
	rst_menu.add_child(rst_box)
	add_child(rst_layer)
	return true

# a staff button goes into the RST menu, full width; using it closes the menu
func _put_in_rst(b: Button):
	if b == null or rst_box == null:
		return
	if b.get_parent() != rst_box:
		if b.get_parent() != null:
			b.get_parent().remove_child(b)
		rst_box.add_child(b)
	if b == ranker_toggle_button:
		b.name = "RankMap"
	if rst_button != null and rst_button.theme != null:
		b.theme = rst_button.theme
	b.rect_min_size = Vector2(180, 32)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_FILL
	if not b.is_connected("pressed", self, "_close_rst"):
		b.connect("pressed", self, "_close_rst", [], CONNECT_DEFERRED)
	var i := 0
	for n in RST_ORDER:
		var c = rst_box.get_node_or_null(n)
		if c != null:
			rst_box.move_child(c, i)
			i += 1

# the RST button shows while anything is in its menu
func _update_rst():
	if rst_button == null or not is_instance_valid(rst_button):
		return
	var any := false
	for c in rst_box.get_children():
		if c is Control and c.visible:
			any = true
			break
	if rst_button.visible != any:
		rst_button.visible = any
		var row = rst_button.get_parent()
		if row is Container:
			row.queue_sort()
	if not any and rst_layer.visible:
		rst_layer.visible = false

func _on_rst_pressed():
	if rst_layer.visible:
		_close_rst()
		return
	move_child(rst_layer, get_child_count() - 1)
	rst_layer.visible = true
	rst_menu.rect_size = Vector2()
	call_deferred("_place_rst_menu")

func _place_rst_menu():
	if rst_menu == null or rst_button == null:
		return
	var r: Rect2 = rst_button.get_global_rect()
	var vs: Vector2 = get_viewport().get_visible_rect().size
	var size: Vector2 = rst_menu.get_combined_minimum_size()
	rst_menu.rect_size = size
	rst_menu.rect_global_position = Vector2(
		clamp(r.position.x, 8, vs.x - size.x - 8),
		clamp(r.position.y + r.size.y + 6, 8, vs.y - size.y - 8))

func _close_rst():
	if rst_layer != null:
		rst_layer.visible = false

func _on_rst_outside(ev: InputEvent):
	if (ev is InputEventMouseButton and ev.pressed) or (ev is InputEventScreenTouch and ev.pressed):
		_close_rst()

func _on_motd_pressed():
	var lm = _get_lobby_manager()
	if lm == null or Rhythia.selected_song == null:
		return
	var xp := _motd_xp()
	lm.admin_set_motd(String(Rhythia.selected_song.id), _get_selected_song_name(), xp, Rhythia.selected_song.compute_chart_hash())
	lm.publish_map_to_server(String(Rhythia.selected_song.id)) # (everyone can then download it)
	Globals.notify(Globals.NOTIFY_INFO, "Making %s the Map of the Day..." % _get_selected_song_name(), "Map of the Day")

func _motd_xp() -> int:
	var xp: int = int(ranker_xp_input.value) if ranker_xp_input != null else 0
	if xp <= 0:
		# (not ranked yet and no XP set: the server's suggestion, from this
		# map's notes per second and length; a ranked map keeps its own XP)
		var song = Rhythia.selected_song
		var secs: float = float(song.last_ms) / 1000.0
		if int(song.note_count) > 0 and secs > 0:
			var nps: float = float(song.note_count) / secs
			xp = int(clamp(round(0.32 * pow(nps, 1.8) * pow(secs, 0.3)), 1, 10000))
	return xp

func _on_motd_result(ok: bool, reason: String):
	if ok:
		Globals.notify(Globals.NOTIFY_SUCCEED, "It's today's Map of the Day (ranked, at the top of everyone's maps).", "Map of the Day")
		var lm = _get_lobby_manager()
		if lm != null:
			lm.get_motd()
			lm.list_ranked_maps()
		return
	var text := "The server said no (%s)." % reason
	if reason == "needs_xp":
		text = "This map isn't ranked and the server doesn't have its file yet: set its XP in Rank Map first (or press MOTD again in a moment, once it's uploaded)."
	Globals.notify(Globals.NOTIFY_WARN, text, "Map of the Day")

func _map_screen_open() -> bool:
	var maps = get_node_or_null("Main/Maps")
	var results = get_node_or_null("Main/Maps/Results")
	return maps != null and results != null and maps.is_visible_in_tree() and results.visible and Rhythia.selected_song != null

func _update_rank_button():
	if ranker_toggle_button == null or not _panels_embedded:
		return
	if rst_box == null or ranker_toggle_button.get_parent() != rst_box:
		# (not in the RST menu yet: the server said you're a ranker before the
		# map list was there, so it stayed where it was made, out of sight)
		_place_rank_button()
		return
	var open: bool = _map_screen_open()
	if not ranker_toggle_button.visible:
		ranker_toggle_button.visible = true
	if ranker_toggle_button.disabled == open:
		ranker_toggle_button.disabled = not open
		ranker_toggle_button.hint_tooltip = "Rank this map (set its XP)" if open else "Open a map's screen to rank it"
	if not open and ranker_panel != null:
		ranker_panel.visible = false
	_update_rst()

func _column_panel(parent: Control, ratio: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.28)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	panel.add_stylebox_override("panel", sb)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = ratio
	parent.add_child(panel)
	var v := VBoxContainer.new()
	v.add_constant_override("separation", 8)
	panel.add_child(v)
	return v

func _move_to(n: Node, new_parent: Node):
	if n == null: return
	if n.get_parent() != null: n.get_parent().remove_child(n)
	new_parent.add_child(n)

func _grow(c: Control, min_h: float = 80):
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.rect_min_size = Vector2(0, min_h)

# The lobby panel was one long scrolling column. On its own page it's split
# into three columns that fill the window: lobby controls | players | chats.
func _layout_online_columns():
	var S = _online_style()
	var vbox = lobby_setup_box.get_parent()
	var body_scroll = vbox.get_parent()
	var margin = body_scroll.get_parent()
	var header = vbox.get_child(0)
	var player_scroll = lobby_player_list_box.get_parent()
	var players_caption = vbox.get_child(player_scroll.get_index() - 1)
	var footer = lobby_leave_button.get_parent()

	# the window: the Spectate window's dark panel
	lobby_panel.add_stylebox_override("panel", S.flat(S.WINDOW_BG, 4, Color(1, 1, 1, 0.07), 1))
	for side in ["left", "right", "top", "bottom"]:
		margin.add_constant_override("margin_" + side, 28)
	margin.add_constant_override("margin_top", 22)

	var root := VBoxContainer.new()
	root.add_constant_override("separation", 14)
	margin.add_child(root)
	_online_root = root

	# header: the big title with the status under it (like the Profile page)
	var head := HBoxContainer.new()
	head.add_constant_override("separation", 12)
	root.add_child(head)
	_online_header = head
	var titles := VBoxContainer.new()
	titles.add_constant_override("separation", 0)
	head.add_child(titles)
	titles.add_child(S.title("Online"))
	_move_to(lobby_status_label, titles)
	lobby_status_label.add_font_override("font", S.f_small)
	lobby_status_label.add_color_override("font_color", S.DIM)
	lobby_status_label.rect_min_size = Vector2()
	lobby_status_label.clip_text = false
	head.add_child(S.spacer())
	# Friends (FriendsWindow.gd): friends, friend requests, who you blocked
	_friends_button = S.make_button("Friends", self, "_open_friends", [], false, true)
	_friends_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_friends_button)
	var flm = _get_lobby_manager()
	if flm != null and flm.has_signal("social_changed") and not flm.is_connected("social_changed", self, "_update_friends_button"):
		flm.connect("social_changed", self, "_update_friends_button")
	_update_friends_button()
	header.queue_free()
	_move_to(lobby_error_label, root)
	lobby_error_label.add_font_override("font", S.f_bold)
	root.add_child(S.rule())

	var cols := HBoxContainer.new()
	cols.add_constant_override("separation", 16)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(cols)
	_online_cols = cols

	# left: play together (not in a lobby) or your lobby
	var left = S.section(cols, 1.25)
	_move_to(lobby_setup_box, left)
	_move_to(lobby_active_box, left)
	_build_online_setup(S)
	_build_online_active(S, players_caption, player_scroll, footer)

	# right: the chats
	var right = S.section(cols, 1.0)
	_move_to(lobby_chat_box, right)
	lobby_chat_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_style_chat_box(S, lobby_chat_box, lobby_chat_scroll, lobby_chat_input, lobby_chat_send, "Lobby chat")
	_move_to(global_chat_box, right)
	global_chat_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_style_chat_box(S, global_chat_box, global_chat_scroll, global_chat_input, null, "Global chat")

	# Whatever is left in the old column (separators) goes away.
	margin.remove_child(body_scroll)
	body_scroll.queue_free()
	var online_page = get_node_or_null("Main/Online")
	if online_page != null and not online_page.is_connected("visibility_changed", self, "_on_online_page_shown"):
		online_page.connect("visibility_changed", self, "_on_online_page_shown")

var _ost = null
var _friends_button: Button = null
func _open_friends():
	var lm = _get_lobby_manager()
	var tab: String = "requests" if lm != null and not lm.friend_requests_in.empty() else ""
	preload("res://scripts/ui/FriendsWindow.gd").open_on(_friends_button if _friends_button != null else self, tab)

# "Friends (2)": two friend requests waiting
func _update_friends_button():
	if _friends_button == null or not is_instance_valid(_friends_button):
		return
	var lm = _get_lobby_manager()
	var n: int = lm.friend_requests_in.size() if lm != null and lm.get("friend_requests_in") != null else 0
	_friends_button.text = "Friends (%d)" % n if n > 0 else "Friends"

func _online_style():
	if _ost == null:
		_ost = load("res://scripts/ui/menu/OnlineStyle.gd").new()
	return _ost

# not in a lobby: host, join by code, and the public lobbies (always listed)
func _build_online_setup(S):
	var box = lobby_setup_box
	box.add_constant_override("separation", 10)
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for c in [lobby_public_checkbox, lobby_code_input, lobby_host_button.get_parent(), lobby_browse_button, _lobby_public_scroll]:
		box.remove_child(c)
	box.add_child(S.heading("Play together"))
	box.add_child(S.label("Host a lobby and send your friends its code, or join theirs. Everyone plays the same map at the same time.", S.f_small, S.DIM, true))
	# Offline Mode (Settings > Online): what's off, and a way back
	_offline_box = HBoxContainer.new()
	_offline_box.add_constant_override("separation", 10)
	var off_text: Label = S.label("Offline Mode is on: no chat, lobbies or watching, nobody sees you online, and your scores aren't sent.", S.f_small, S.TEXT, true)
	off_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_offline_box.add_child(off_text)
	var go_online := Button.new()
	go_online.text = "Go online"
	S.button(go_online, true, true)
	go_online.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	go_online.connect("pressed", self, "_on_go_online_pressed")
	_offline_box.add_child(go_online)
	box.add_child(_offline_box)
	# invites people sent you (LobbyManager.invites): Join / Decline
	_invites_box = VBoxContainer.new()
	_invites_box.add_constant_override("separation", 6)
	box.add_child(_invites_box)
	var lmi = _get_lobby_manager()
	if lmi != null and not lmi.is_connected("invites_changed", self, "_fill_invites"):
		lmi.connect("invites_changed", self, "_fill_invites")
	_fill_invites()
	var host_row := HBoxContainer.new()
	host_row.add_constant_override("separation", 10)
	box.add_child(host_row)
	var host_btns = lobby_host_button.get_parent()
	host_btns.remove_child(lobby_host_button)
	host_btns.remove_child(lobby_join_button)
	host_btns.queue_free()
	lobby_host_button.text = "Host a lobby"
	S.button(lobby_host_button, true)
	lobby_host_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_row.add_child(lobby_host_button)
	lobby_public_checkbox.text = "Public (anyone can join)"
	S.check(lobby_public_checkbox)
	host_row.add_child(lobby_public_checkbox)
	var join_row := HBoxContainer.new()
	join_row.add_constant_override("separation", 10)
	box.add_child(join_row)
	lobby_code_input.placeholder_text = "Friend's lobby code"
	S.field(lobby_code_input)
	lobby_code_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not lobby_code_input.is_connected("text_entered", self, "_on_code_entered"):
		lobby_code_input.connect("text_entered", self, "_on_code_entered")
	join_row.add_child(lobby_code_input)
	lobby_join_button.text = "Join"
	S.button(lobby_join_button)
	lobby_join_button.rect_min_size.x = 120
	lobby_join_button.size_flags_horizontal = 0
	join_row.add_child(lobby_join_button)
	box.add_child(S.rule())
	var pub_head := HBoxContainer.new()
	box.add_child(pub_head)
	pub_head.add_child(S.heading("Public lobbies"))
	pub_head.add_child(S.spacer())
	lobby_browse_button.text = "Refresh"
	S.button(lobby_browse_button, false, true)
	lobby_browse_button.disconnect("pressed", self, "_on_browse_public_pressed")
	lobby_browse_button.connect("pressed", self, "_refresh_public_lobbies")
	pub_head.add_child(lobby_browse_button)
	box.add_child(_lobby_public_scroll)
	S.scroll(_lobby_public_scroll)
	_lobby_public_scroll.visible = true
	_lobby_public_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_lobby_public_scroll.rect_min_size = Vector2(0, 120)
	lobby_public_list_box.add_constant_override("separation", 8)

var lobby_pick_button: Button = null
func _open_lobby_map_picker():
	load("res://scripts/ui/LobbyMapPicker.gd").open_on(self)

var _invites_box: VBoxContainer = null
var _offline_box: HBoxContainer = null

func _on_go_online_pressed():
	Rhythia.set("offline_mode", false)
	Rhythia.save_settings()

# Offline Mode turned on or off: the chats hide or come back, Host / Join too
func _on_offline_mode_changed():
	_apply_chat_mute_visibility()
	_on_blocked_changed()

func _fill_invites():
	if _invites_box == null or not is_instance_valid(_invites_box):
		return
	for c in _invites_box.get_children():
		_invites_box.remove_child(c)
		c.queue_free()
	var lmi = _get_lobby_manager()
	var list: Array = lmi.current_invites() if lmi != null else []
	_invites_box.visible = not list.empty()
	if list.empty():
		return
	var S = _online_style()
	_invites_box.add_child(S.label("Invites", S.f_bold, S.PINK))
	for inv in list:
		var h: HBoxContainer = S.card(_invites_box)
		h.add_constant_override("separation", 10)
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_constant_override("separation", 0)
		h.add_child(v)
		v.add_child(S.label("%s invited you" % String(inv.from_name), S.f_bold, S.TEXT))
		var n := int(inv.lobby_size)
		var info := "%d player%s" % [n, "" if n == 1 else "s"]
		if String(inv.song_name) != "":
			info = String(inv.song_name) + "  ·  " + info
		var il: Label = S.label(info, S.f_small, S.DIM)
		il.clip_text = true
		v.add_child(il)
		var no := Button.new()
		no.text = "Decline"
		S.button(no, false, true)
		no.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		no.connect("pressed", lmi, "_drop_invite", [String(inv.code)])
		h.add_child(no)
		var yes := Button.new()
		yes.text = "Join"
		S.button(yes, true, true)
		yes.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		yes.connect("pressed", lmi, "accept_invite", [String(inv.code)])
		h.add_child(yes)

# in a lobby: its code, map, players, then Start / Leave
func _build_online_active(S, players_caption, player_scroll, footer):
	var box = lobby_active_box
	box.add_constant_override("separation", 10)
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var code_row = lobby_code_label.get_parent()
	for c in [code_row, lobby_map_label, lobby_map_button, lobby_selected_map_label]:
		box.remove_child(c)
	box.add_child(S.heading("Your lobby"))
	var top := HBoxContainer.new()
	top.add_constant_override("separation", 10)
	box.add_child(top)
	# the code, big, with Copy
	var code_card = S.card(top)
	var code_texts := VBoxContainer.new()
	code_texts.add_constant_override("separation", 0)
	code_texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_card.add_child(code_texts)
	code_texts.add_child(S.label("Lobby code", S.f_small, S.DIM))
	code_row.remove_child(lobby_code_label)
	code_texts.add_child(lobby_code_label)
	lobby_code_label.add_font_override("font", S.f_code)
	lobby_code_label.add_color_override("font_color", S.ACCENT)
	code_row.remove_child(lobby_copy_code_button)
	lobby_copy_code_button.text = "Copy"
	S.button(lobby_copy_code_button)
	lobby_copy_code_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	code_card.add_child(lobby_copy_code_button)
	code_row.queue_free()
	# the map: its name and yours over the two buttons. (Beside the names the
	# buttons left them a few pixels at the default window size, and a name
	# came out one letter a line.)
	var map_card = S.card(top)
	map_card.get_parent().size_flags_stretch_ratio = 1.4
	var map_texts := VBoxContainer.new()
	map_texts.add_constant_override("separation", 2)
	map_texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_card.add_child(map_texts)
	map_texts.add_child(lobby_map_label)
	lobby_map_label.add_font_override("font", S.f_bold)
	lobby_map_label.add_color_override("font_color", S.TEXT)
	map_texts.add_child(lobby_selected_map_label)
	lobby_selected_map_label.add_font_override("font", S.f_small)
	lobby_selected_map_label.add_color_override("font_color", S.DIM)
	var map_btns := HBoxContainer.new()
	map_btns.add_constant_override("separation", 8)
	map_texts.add_child(S.spacer(false))
	map_texts.add_child(map_btns)
	# Pick map: the lobby's own map picker (LobbyMapPicker.gd)
	lobby_pick_button = Button.new()
	lobby_pick_button.text = "Pick map"
	lobby_pick_button.hint_tooltip = "Choose the lobby's map from a list of all your maps"
	S.button(lobby_pick_button, true, true)
	lobby_pick_button.connect("pressed", self, "_open_lobby_map_picker")
	map_btns.add_child(lobby_pick_button)
	lobby_map_button.text = "Use selected"
	lobby_map_button.hint_tooltip = "Use the map selected on the Maps page"
	S.button(lobby_map_button, false, true)
	map_btns.add_child(lobby_map_button)
	box.add_child(S.rule())
	# players
	players_caption.queue_free()
	box.add_child(S.heading("Players"))
	_move_to(player_scroll, box)
	S.scroll(player_scroll)
	_grow(player_scroll, 120)
	lobby_player_list_box.add_constant_override("separation", 8)
	# start / leave
	var actions := HBoxContainer.new()
	actions.add_constant_override("separation", 10)
	box.add_child(actions)
	_move_to(lobby_start_button, actions)
	S.button(lobby_start_button, true)
	lobby_start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lobby_start_button.rect_min_size.y = 44
	footer.remove_child(lobby_leave_button)
	lobby_leave_button.size_flags_horizontal = 0
	lobby_leave_button.text = "Leave lobby"
	S.button(lobby_leave_button)
	lobby_leave_button.rect_min_size = Vector2(140, 44)
	actions.add_child(lobby_leave_button)
	# Invite players: a window listing everyone online, an Invite button each
	var invite_btn := Button.new()
	invite_btn.text = "Invite players"
	invite_btn.hint_tooltip = "Pick someone online and invite them in"
	S.button(invite_btn)
	invite_btn.rect_min_size = Vector2(150, 44)
	invite_btn.connect("pressed", self, "_open_invite_list")
	actions.add_child(invite_btn)
	actions.move_child(invite_btn, 1)
	# (Back to Maps: the sidebar does that)
	footer.get_parent().remove_child(footer)
	footer.queue_free()
	lobby_close_button = null

# Invite players: its own window (InvitePlayers.gd), a list of everyone online
func _open_invite_list():
	load("res://scripts/ui/InvitePlayers.gd").open_on(self)

func _style_chat_box(S, box: VBoxContainer, sc: ScrollContainer, input: LineEdit, send: Button, title_text: String):
	box.add_constant_override("separation", 8)
	for c in box.get_children():
		if c is Label or c is HSeparator:
			c.queue_free()
	var h = S.heading(title_text)
	box.add_child(h)
	box.move_child(h, 0)
	S.scroll(sc)
	_grow(sc, 80)
	if input != null:
		S.field(input)
		var row = input.get_parent()
		for c in row.get_children():
			if c is Button:
				# Send is the wide lilac one; the emoji button a small dark square
				# (it was as wide as Send, and cut the box's hint text short)
				var is_send: bool = c.text.strip_edges() == "Send"
				S.button(c, is_send)
				c.rect_min_size.x = 90 if is_send else 44
				if not is_send:
					# (little padding, so its picture keeps its size in the small button)
					c.add_stylebox_override("normal", S.flat(S.BTN_BG, 3, Color(0, 0, 0, 0), 0, 9, 7))
					c.add_stylebox_override("hover", S.flat(S.BTN_HOVER, 3, Color(0, 0, 0, 0), 0, 9, 7))
					c.add_stylebox_override("pressed", S.flat(S.BTN_HOVER, 3, Color(0, 0, 0, 0), 0, 9, 7))

func _on_code_entered(_t: String):
	_on_join_lobby_pressed()

# the Online page shown: the public lobbies listed (and kept up to date)
func _on_online_page_shown():
	var page = get_node_or_null("Main/Online")
	var lobby_manager = _get_lobby_manager()
	if page == null or lobby_manager == null:
		return
	if page.is_visible_in_tree():
		_fill_invites()
		_refresh_public_lobbies()
	elif _browsing_public:
		_browsing_public = false
		lobby_manager.unsubscribe_public_lobbies()

func _refresh_public_lobbies():
	var lobby_manager = _get_lobby_manager()
	_browsing_public = true
	if lobby_manager != null:
		lobby_manager.list_public_lobbies()
	if lobby_public_list_box.get_child_count() == 0:
		var S = _online_style()
		lobby_public_list_box.add_child(S.label("Looking for lobbies...", S.f_small, S.DIM))

func _show_online_page():
	var sidebar = get_node_or_null("Sidebar")
	if sidebar != null:
		sidebar.press(ONLINE_PAGE_INDEX, true)

func _layout_lobby_ui():
	if lobby_canvas == null:
		return
	if _panels_embedded:
		return
	var viewport_size = get_viewport().size
	var margin = 16

	if lobby_toggle_button != null:
		var btn_size = lobby_toggle_button.rect_size
		if btn_size == Vector2.ZERO:
			btn_size = lobby_toggle_button.rect_min_size
		lobby_toggle_button.rect_position = Vector2(
			viewport_size.x - btn_size.x - margin,
			viewport_size.y - btn_size.y - margin
		)

	if lobby_panel != null:
		var panel_size = lobby_panel.rect_size
		if panel_size == Vector2.ZERO:
			panel_size = lobby_panel.rect_min_size
		var x = viewport_size.x - panel_size.x - margin
		var y = viewport_size.y - panel_size.y - margin
		x = clamp(x, margin, viewport_size.x - panel_size.x - margin)
		y = clamp(y, margin, viewport_size.y - panel_size.y - margin)
		lobby_panel.rect_position = Vector2(x, y)

func _toggle_lobby_panel():
	if _panels_embedded:
		_show_online_page()
		return
	if lobby_panel != null:
		lobby_panel.visible = not lobby_panel.visible
		lobby_toggle_button.text = "Hide Online" if lobby_panel.visible else "Online"
		if lobby_panel.visible:
			_apply_chat_mute_visibility()
		_layout_lobby_ui()

func _apply_chat_mute_visibility():
	if global_chat_box != null:
		global_chat_box.visible = not Rhythia.chat_hidden()
	_update_lobby_ui()

func _on_close_lobby_ui_pressed():
	if _panels_embedded:
		var sidebar = get_node_or_null("Sidebar")
		if sidebar != null: sidebar.press(0)
		return
	if lobby_panel != null:
		lobby_panel.visible = false
		lobby_toggle_button.text = "Online"

func _on_leave_lobby_pressed():
	var lobby_manager = _get_lobby_manager()
	if lobby_manager != null:
		lobby_manager.close_lobby()
		_update_lobby_ui()
		if not _panels_embedded:
			lobby_panel.visible = false
		lobby_toggle_button.text = "Online"

func _on_lobby_name_changed(new_text):
	var lobby_manager = _get_lobby_manager()
	if lobby_manager != null:
		lobby_manager.set_player_name(new_text)
	_update_lobby_ui()

func _on_discord_button_pressed():
	if Rhythia.discord_user.has("username") and String(Rhythia.discord_user.username) != "":
		# signed in: the button signs out (unlinks the Discord account here)
		discord_button.disabled = true
		discord_status_label.text = "Signing out…"
		Rhythia.unlink_discord()
		return
	discord_button.disabled = true
	discord_status_label.text = "Log in from the panel…" if Rhythia.vr else "Opening your browser…"
	Rhythia.start_discord_login()

func _on_discord_login_changed():
	if discord_button == null or discord_status_label == null:
		return
	if Rhythia.discord_user.has("username") and String(Rhythia.discord_user.username) != "":
		discord_button.visible = true
		discord_button.text = "Sign out"
		discord_button.disabled = false
		_online_style().button(discord_button, false)
		discord_status_label.text = "✓ Discord: %s" % String(Rhythia.discord_user.username)
		if Rhythia.on_alt_account():
			discord_status_label.text += "  ·  on your alt"

		if not Rhythia.on_alt_account() and lobby_name_input != null and lobby_name_input.text != String(Rhythia.discord_user.username):
			lobby_name_input.text = String(Rhythia.discord_user.username)
			_on_lobby_name_changed(lobby_name_input.text)
	else:
		discord_button.visible = true
		discord_button.text = "Connect Discord"
		discord_button.disabled = false
		_online_style().button(discord_button, true)
		discord_status_label.text = Rhythia.discord_login_error
	_update_account_button()

# Owners' alt account for testing (Savia.gd, server src/alts.js): one button
# to make it, then to switch between it and the main account
func _other_account() -> Dictionary:
	for a in Rhythia.accounts:
		if String(a.get("client_id", "")) != Rhythia.cid and not bool(a.get("bot", false)):
			return a
	return {}

func _update_account_button():
	if account_button == null:
		return
	account_button.disabled = false
	var other := _other_account()
	_update_bot_button()
	if Rhythia.on_bot_account():
		account_button.visible = false # (on D. Jarvis: Back to my account)
		return
	if not other.empty():
		account_button.text = "Switch to main" if bool(other.get("main", false)) else "Switch to alt"
		account_button.hint_tooltip = "%s (#%s)" % [String(other.get("name", "")), str(other.get("number", ""))]
		account_button.visible = true
	elif Rhythia.can_make_alt:
		account_button.text = "Make alt account"
		account_button.hint_tooltip = "A second account for testing: a separate player with no staff permissions, switched to and from here"
		account_button.visible = true
	else:
		account_button.visible = false

# D. Jarvis (the official bot): admins can play as him, and come back (Savia.gd)
var bot_button: Button
func _update_bot_button():
	if account_button == null or not is_instance_valid(account_button):
		return
	if bot_button == null or not is_instance_valid(bot_button):
		var S = _online_style()
		bot_button = S.make_button("Play as D. Jarvis", self, "_on_bot_button_pressed", [], false)
		bot_button.visible = false
		account_button.get_parent().add_child(bot_button)
		account_button.get_parent().move_child(bot_button, account_button.get_index() + 1)
	bot_button.disabled = false
	if Rhythia.on_bot_account():
		bot_button.text = "Back to my account"
		bot_button.hint_tooltip = "Stop playing as D. Jarvis"
		bot_button.visible = true
	elif not Rhythia.bot_account().empty():
		bot_button.text = "Play as D. Jarvis"
		bot_button.hint_tooltip = "The official Chromia bot (admins): chat, DM and play as him; he doesn't answer by himself while you do"
		bot_button.visible = true
	else:
		bot_button.visible = false

func _on_bot_button_pressed():
	bot_button.disabled = true
	if Rhythia.on_bot_account():
		Rhythia.back_from_bot()
	else:
		Rhythia.switch_to_bot()
	_update_bot_button()

func _on_account_button_pressed():
	account_button.disabled = true
	var other := _other_account()
	if not other.empty():
		Rhythia.switch_to_account(String(other.get("client_id", "")))
	else:
		Rhythia.make_alt_account()

func _on_jp_changed(awarded):
	if xp_total_label != null:
		xp_total_label.text = Globals.comma_sep(int(Rhythia.jp))

static func _fmt_duration(ms: int) -> String:
	var sec := int(ms / 1000)
	var h := sec / 3600
	var m := (sec % 3600) / 60
	if h > 0:
		return "%dh %02dm" % [h, m]
	if m > 0:
		return "%dm %02ds" % [m, sec % 60]
	return "%ds" % sec

func _on_reset_rp():
	var store = preload("res://scripts/RhythiaPoints.gd").get_store()
	if store.plays.empty():
		Globals.notify(Globals.NOTIFY_INFO, "You have no RP yet.", "Reset RP")
		return
	Globals.confirm_prompt.open(
		"Reset your RP to 0? All %d of your RP plays are forgotten (your XP, SP and level stay). This can't be undone." % store.plays.size(),
		"Reset RP",
		[{ text = "Cancel" }, { text = "Reset RP" }]
	)
	Globals.confirm_prompt.s_alert.play()
	var response: int = yield(Globals.confirm_prompt, "option_selected")
	Globals.confirm_prompt.close()
	if response == 1:
		Globals.confirm_prompt.s_next.play()
		store.reset()
		_refresh_rp()
		Globals.notify(Globals.NOTIFY_SUCCEED, "Your RP is back to 0.", "Reset RP")
	else:
		Globals.confirm_prompt.s_back.play()

func _refresh_rp():
	if rp_total_label == null or not is_instance_valid(rp_total_label):
		return
	var S = _online_style()
	var store = preload("res://scripts/RhythiaPoints.gd").get_store()
	rp_total_label.text = Globals.comma_sep(int(round(store.total())))
	for c in rp_top_box.get_children():
		c.queue_free()
	var top: Array = store.top(10)
	if top.empty():
		rp_top_box.add_child(S.label("Pass a map to earn RP.", S.f_regular, S.DIM))
		return
	for i in range(top.size()):
		var p: Dictionary = top[i]
		S.row2(rp_top_box, "#%d" % (i + 1), Globals.s(p.get("name", p.id)),
			"%.2f stars  ·  %sx speed  ·  %.2f%%" % [float(p.stars), String(stepify(float(p.speed), 0.01)), float(p.acc) * 100.0],
			"%s RP" % Globals.comma_sep(int(round(float(p.rp)))))

func _exit_tree():
	Rhythia.trail("menu: out of the tree") # (everything in it has left; it is deleted next)
	load("res://scripts/ProcessScan.gd").menu_closed() # (its scan waits for the menu to be back)
	var rp_store = preload("res://scripts/RhythiaPoints.gd").get_store()
	if rp_store.is_connected("changed", self, "_refresh_rp"):
		rp_store.disconnect("changed", self, "_refresh_rp")

func _on_sp_changed(awarded):
	if sp_total_label != null:
		sp_total_label.text = Globals.comma_sep(int(Rhythia.sp))

func _on_use_current_map_pressed():
	var lobby_manager = _get_lobby_manager()
	if lobby_manager != null and lobby_manager.lobby_active and lobby_manager.is_host:
		lobby_manager.set_lobby_song(Rhythia.selected_song)
		lobby_manager.push_current_mods()
	_update_lobby_ui()

func _get_selected_song_name() -> String:
	if Rhythia.selected_song == null:
		return "none"
	if Rhythia.selected_song.has_method("get"):
		var name_value = Rhythia.selected_song.get("name")
		if name_value != null:
			return str(name_value)
	return "selected song"

func _on_host_lobby_pressed():
	var name_text = lobby_name_input.text.strip_edges()
	if name_text == "":
		name_text = "Host"
	var lobby_manager = _get_lobby_manager()
	if lobby_manager != null:
		var coop: bool = lobby_coop_checkbox != null and lobby_coop_checkbox.pressed
		var coop_mode: String = LOBBY_COOP_MODES[int(clamp(lobby_coop_mode.selected, 0, LOBBY_COOP_MODES.size() - 1))] if coop else "any"
		lobby_manager.create_lobby(name_text, lobby_public_checkbox.pressed, coop, coop_mode)
		lobby_status_label.text = "Connecting..."
		lobby_panel.visible = true
		lobby_toggle_button.text = "Hide Online"

func _on_steal_a_map():
	if Rhythia.vr:
		Globals.notify(Globals.NOTIFY_WARN, "Steal a Map isn't in VR yet.", "Steal a Map")
		return
	if Rhythia.offline_mode:
		Globals.notify(Globals.NOTIFY_WARN, "Steal a Map needs the server: Offline Mode is on.", "Steal a Map")
		return
	var layer := CanvasLayer.new()
	layer.layer = 60
	get_tree().root.add_child(layer)
	layer.add_child(load("res://scripts/stealmap/SmGame.gd").new())

func _on_lobby_coop_toggled(on: bool):
	if lobby_coop_mode != null:
		lobby_coop_mode.visible = on

func _on_join_lobby_pressed():
	var name_text = lobby_name_input.text.strip_edges()
	if name_text == "":
		name_text = "Guest"
	var code = lobby_code_input.text.strip_edges().to_upper()
	if code == "":
		lobby_status_label.text = "Enter a lobby code"
		return
	_join_by_code(code, name_text)

func _join_by_code(code: String, name_text: String):
	var lobby_manager = _get_lobby_manager()
	if lobby_manager != null and lobby_manager.join_lobby(code, name_text):
		_update_lobby_ui()
		lobby_status_label.text = "Joining lobby %s" % code
		lobby_panel.visible = true
		lobby_toggle_button.text = "Hide Online"
	else:
		lobby_status_label.text = "Failed to join lobby"

func _on_browse_public_pressed():
	_browsing_public = not _browsing_public
	lobby_code_input.visible = not _browsing_public
	_lobby_public_scroll.visible = _browsing_public
	lobby_browse_button.text = "Back" if _browsing_public else "Browse Public Lobbies"
	var lobby_manager = _get_lobby_manager()
	if _browsing_public:
		if lobby_manager != null:
			lobby_manager.list_public_lobbies()
		for child in lobby_public_list_box.get_children():
			child.queue_free()
		var loading = Label.new()
		loading.text = "Loading..."
		lobby_public_list_box.add_child(loading)
	else:
		if lobby_manager != null:
			lobby_manager.unsubscribe_public_lobbies()

func _on_public_lobbies_received(lobbies: Array):
	if not _browsing_public:
		return
	var S = _online_style()
	for child in lobby_public_list_box.get_children():
		child.queue_free()
	if lobbies.size() == 0:
		lobby_public_list_box.add_child(S.label("No public lobbies right now. Host one and it shows here for everyone.", S.f_small, S.DIM, true))
		return
	for l in lobbies:
		var row = S.card(lobby_public_list_box)
		var host: String = Globals.s(l.get("host_name", "Player"))
		row.add_child(S.initial(host))
		var texts := VBoxContainer.new()
		texts.add_constant_override("separation", 0)
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(texts)
		texts.add_child(S.label("%s's lobby" % host, S.f_bold, S.TEXT))
		var n := int(l.get("player_count", 0))
		texts.add_child(S.label("%d player%s" % [n, "" if n == 1 else "s"], S.f_small, S.DIM))
		var started = bool(l.get("started", false))
		if started:
			row.add_child(S.badge("PLAYING", S.PLAYING))
		var b = S.make_button("Spectate" if started else "Join", self, "_on_join_public_pressed", [String(l.get("code", ""))], not started, true)
		b.rect_min_size.x = 96
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(b)

func _on_join_public_pressed(code: String):
	var name_text = lobby_name_input.text.strip_edges()
	if name_text == "":
		name_text = "Guest"
	_join_by_code(code, name_text)

func _on_start_game_pressed():
	print("[furria] Start Game button pressed")
	var lobby_manager = _get_lobby_manager()
	if lobby_manager == null or not lobby_manager.is_host:
		print("[furria] aborting — lobby_manager null? ", lobby_manager == null, " is_host=", lobby_manager.is_host if lobby_manager else "n/a")
		return
	lobby_manager.push_current_mods()
	lobby_manager.start_game()

func _on_selected_song_changed(_song):
	var lobby_manager = _get_lobby_manager()
	if lobby_manager != null and lobby_manager.lobby_active and lobby_manager.is_host:
		lobby_manager.set_lobby_song(Rhythia.selected_song)
	_update_lobby_ui()
	if ranker_panel != null and ranker_panel.visible:
		_refresh_ranker_panel_for_selected_song()

func _on_lobby_created(code):
	lobby_code_label.text = code
	lobby_status_label.text = "Lobby created. Share the code."
	_update_lobby_ui()

func _on_lobby_error(reason):
	lobby_error_label.text = reason
	lobby_error_label.visible = true
	_status_error_until_msec = OS.get_ticks_msec() + 6000
	if lobby_panel != null and not lobby_panel.visible:
		lobby_panel.visible = true
		lobby_toggle_button.text = "Hide Online"

	var t = get_tree().create_timer(6.0)
	t.connect("timeout", self, "_on_error_label_timeout")

func _on_error_label_timeout():
	if OS.get_ticks_msec() >= _status_error_until_msec:
		lobby_error_label.visible = false

func _on_map_download_complete(_song_id):
	lobby_error_label.text = "Map ready."
	lobby_error_label.visible = true
	_status_error_until_msec = OS.get_ticks_msec() + 3000

func _on_map_download_progress(_song_id, bytes_received: int, total_bytes: int):
	if total_bytes <= 0:
		return
	var pct = int(clamp(float(bytes_received) / float(total_bytes), 0.0, 1.0) * 100.0)
	lobby_error_label.text = "Downloading map: %d%%" % pct
	lobby_error_label.visible = true

func _on_map_upload_progress(_song_id, bytes_sent: int, total_bytes: int):
	if total_bytes <= 0:
		return
	var pct = int(clamp(float(bytes_sent) / float(total_bytes), 0.0, 1.0) * 100.0)
	lobby_error_label.text = "Sending map to server: %d%%" % pct
	lobby_error_label.visible = true

func idle_status():

	var lobby_manager = _get_lobby_manager()
	if lobby_canvas == null or lobby_manager == null:
		return
	var lobby_active = lobby_manager.lobby_active
	var is_host = lobby_manager.is_host
	var activity = Discord.Activity.new()
	activity.set_type(Discord.ActivityType.Playing)
	activity.set_details("Main Menu")
	if OS.has_feature("debug"):
		if lobby_active:
			if is_host:
				activity.set_details("Main Menu - Developing and hosting a lobby")
				activity.set_state("Listening to music")
			else:
				activity.set_details("Main Menu - Developing and in a lobby")
				activity.set_state("Listening to music")
		else:
			activity.set_details("Main Menu - Developing")
			activity.set_state("Listening to music")
	else:
		if lobby_active:
			if is_host:
				activity.set_details("Main Menu - Hosting a lobby")
				activity.set_state("Listening to music")
			else:
				activity.set_details("Main Menu - In a lobby")
				activity.set_state("Listening to music")
		else:
			activity.set_details("Main Menu")
			activity.set_state("Listening to music")

	var assets = activity.get_assets()
	assets.set_large_image(Globals.DISCORD_ICON)

	Discord.activity_manager.update_activity(activity)

func _ready():
	# phones: without the heavy extras when the last start ended while this was opening
	load("res://scripts/MenuGuard.gd").begin(get_tree())
	# the browser version opened as the website's game view of a replay
	load("res://scripts/WebReplay.gd").menu_opened(get_tree())
	# DLLs / Cheat Engine, for the scores of the songs that follow (on a thread;
	# here and not at a song's start, where it made the game stand still)
	load("res://scripts/ProcessScan.gd").menu_opened()
	# a lobby invite that came during the song: asked about now
	var _lmi = get_node_or_null("/root/LobbyManager")
	if _lmi != null and _lmi.has_method("ask_pending_invite"):
		_lmi.call_deferred("ask_pending_invite")
	# menu music lyric volume (Settings > Video & Audio)
	var vocals = preload("res://scripts/ui/menu/MenuVocals.gd").new()
	vocals.name = "MenuVocals"
	add_child(vocals)
	var pm = get_node_or_null("Main/Maps/Results/Results/RS/H1/Info/Control/PreviewMusic")
	if pm:
		vocals.add_player(pm.get_node_or_null("Song"))
		vocals.add_player(pm.get_node_or_null("MenuSong"))
	get_tree().paused = false
	Rhythia.disarm_post_death_quick_restart()
	_build_lobby_ui()
	_build_profile_ui()
	_embed_panels_in_pages()
	_layout_lobby_ui()
	Rhythia._star_paused = false # paused while a song loads/plays (songload.gd)
	_build_keybinds_settings_tab()
	preload("res://scripts/ui/settings/BgEditor.gd").install(self)
	load("res://scripts/ui/menu/Seasonal.gd").install(self) # (Halloween bats and embers, Christmas snow and lights)
	load("res://scripts/ui/settings/MeshesTab.gd").add_tab(get_node_or_null("Main/Settings/S/F/TabContainer")) # note meshes grid + Note Builder
	load("res://scripts/ui/settings/GeneratorTab.gd").add_tab(get_node_or_null("Main/Settings/S/F/TabContainer")) # Settings Generator (learns from how you play)
	load("res://scripts/ui/settings/VRTab.gd").add_tab(get_node_or_null("Main/Settings/S/F/TabContainer")) # VR: controller grip and buttons (in VR only)
	load("res://scripts/ui/settings/FontsTab.gd").add_tab(get_node_or_null("Main/Settings/S/F/TabContainer")) # Fonts: the song HUD's font (yours is shown to spectators)
	load("res://scripts/ui/settings/TransferTab.gd").add_tab(get_node_or_null("Main/Settings/S/F/TabContainer")) # transfer code / file: settings and content to another device
	load("res://scripts/ui/settings/SkinsTab.gd").add_tab(get_node_or_null("Main/Settings/S/F/TabContainer")) # Chromia skins (.cskin): everything you have on, in one file
	load("res://scripts/ui/settings/HitEffectSettings.gd").build(get_node_or_null("Main/Settings/S/F/TabContainer")) # hit/miss effect options (Notes tab)
	var lang_tabs = get_node_or_null("Main/Settings/S/F/TabContainer")
	if lang_tabs != null and not lang_tabs.has_node("Language"):
		var lang_tab = load("res://scripts/ui/settings/LanguageTab.gd").new()
		lang_tab.name = "Language"
		lang_tabs.add_child(lang_tab)
	load("res://scripts/ui/settings/CustomBgColor.gd").attach(get_node_or_null("Main/Settings/S/F/TabContainer")) # custom bg color picker
	load("res://scripts/ui/settings/PinnedTab.gd").add_tab(get_node_or_null("Main/Settings/S/F/TabContainer")) # Pinned: the settings you pinned, first in the list (after every other tab is in)
	call_deferred("_store_transfer_hooks") # (Meta Quest store version: the transfer from the sideloaded one)
	load("res://scripts/ui/settings/TrailGradientSettings.gd").attach(self) # cursor trail gradient editor
	_setup_furry_secret()
	_setup_folder_filters()
	load("res://scripts/ui/menu/FiltersCollapse.gd").attach(self) # click "Filters" to collapse
	load("res://scripts/ui/menu/MapFiltersPage.gd").attach(self) # the Filters button and its side page
	_add_new_mod_checkboxes()
	load("res://scripts/ui/menu/SSModPanel.gd").install(get_node_or_null("Main/Maps/Results/Results/RS/H2/Mods")) # Sound Space style modifier tiles
	_center_mods()
	load("res://scripts/ui/menu/UpdateWatcher.gd").install(get_tree().root) # pops up new releases while you're in the menu
	load("res://scripts/ui/menu/SSMenu.gd").install(self) # Sound Space Mode's map grid and map screen
	load("res://scripts/ui/menu/SSHub.gd").install(self) # Sound Space Mode's main menu (in place of the sidebar)
	load("res://scripts/ui/menu/SSSkin.gd").install(self) # Sound Space Mode's look for the other pages
	load("res://scripts/ui/menu/buttons/LoadReplayButton.gd").install(self) # phones: watch a replay file
	var settings_tab_container = get_node_or_null("Main/Settings/S/F/TabContainer")
	if settings_tab_container != null and settings_tab_container.has_node("Online") and settings_tab_container.has_node("Keybinds"):
		settings_tab_container.move_child(settings_tab_container.get_node("Online"), settings_tab_container.get_node("Keybinds").get_index() + 1)
	# Settings' header: the new look with its search (Experimental > New
	# Settings UI, on by default; not over Sound Space Mode's own skin), or the
	# old one: buttons and tabs stay put, only the page scrolls
	if Rhythia.new_settings_ui and not Rhythia.sound_space_mode:
		load("res://scripts/ui/settings/SettingsNewUI.gd").install(get_node_or_null("Main/Settings"))
	else:
		load("res://scripts/ui/settings/SettingsHeader.gd").install(get_node_or_null("Main/Settings"))
	Engine.remove_meta("menu_style_dirty") # (this menu is built with the look as it is now)
	if Rhythia.has_meta("reopen_page"):
		call_deferred("_reopen_page", String(Rhythia.get_meta("reopen_page")))
		Rhythia.remove_meta("reopen_page")
	if Rhythia.has_meta("reopen_settings_tab"):
		call_deferred("_reopen_settings", String(Rhythia.get_meta("reopen_settings_tab")))
		Rhythia.remove_meta("reopen_settings_tab")
	if has_node("Main/Settings") and not has_node("Main/Settings/SettingsPreview"):
		get_node("Main/Settings").add_child(load("res://scripts/ui/settings/SettingsPreview.gd").new()) # the "Watching Auto play" preview window (Settings > UI > Settings Preview)
	var lobby_manager = _get_lobby_manager()
	if lobby_manager != null:
		if lobby_manager.lobby_active and lobby_manager.lobby_state.get("started", false):
			lobby_manager.reset_lobby_round()
		lobby_name_input.text = lobby_manager.player_name

	Rhythia.connect("selected_song_changed", self, "_on_selected_song_changed")
	Rhythia.connect("discord_login_changed", self, "_on_discord_login_changed")
	Rhythia.connect("accounts_changed", self, "_on_discord_login_changed")
	_on_discord_login_changed()
	Rhythia.connect("jp_changed", self, "_on_jp_changed")
	Rhythia.connect("sp_changed", self, "_on_sp_changed")
	Rhythia.connect("leaderboard_received", self, "_on_leaderboard_received")
	Rhythia.connect("leaderboard_sp_received", self, "_on_leaderboard_sp_received")
	Rhythia.connect("offline_mode_changed", self, "_on_offline_mode_changed")
	if lobby_manager != null:
		lobby_manager.connect("ranker_status_received", self, "_on_ranker_status_received")
		_ask_ranker_status()
		lobby_manager.connect("lobby_created", self, "_on_lobby_created")
		lobby_manager.connect("lobby_joined", self, "_update_lobby_ui")
		lobby_manager.connect("lobby_closed", self, "_update_lobby_ui")
		lobby_manager.connect("lobby_state_changed", self, "_update_lobby_ui")
		lobby_manager.connect("game_started", self, "_update_lobby_ui")
		lobby_manager.connect("lobby_error", self, "_on_lobby_error")
		lobby_manager.connect("map_download_complete", self, "_on_map_download_complete")
		lobby_manager.connect("map_download_progress", self, "_on_map_download_progress")
		lobby_manager.connect("map_upload_progress", self, "_on_map_upload_progress")
		lobby_manager.connect("public_lobbies_received", self, "_on_public_lobbies_received")
		lobby_manager.connect("chat_message_received", self, "_on_chat_message_received")
		if lobby_manager.has_signal("chat_reactions_changed") and not lobby_manager.is_connected("chat_reactions_changed", self, "_on_lobby_chat_reactions"):
			lobby_manager.connect("chat_reactions_changed", self, "_on_lobby_chat_reactions")
		if lobby_manager.has_signal("chat_message_deleted") and not lobby_manager.is_connected("chat_message_deleted", self, "_on_chat_deleted"):
			lobby_manager.connect("chat_message_deleted", self, "_on_chat_deleted")
		lobby_manager.connect("global_chat_message_received", self, "_on_global_chat_message_received")
		if lobby_manager.has_signal("blocked_changed") and not lobby_manager.is_connected("blocked_changed", self, "_on_blocked_changed"):
			lobby_manager.connect("blocked_changed", self, "_on_blocked_changed")
		# (staff permissions come after signing in: the MOTD button then)
		if lobby_manager.has_signal("perms_changed") and not lobby_manager.is_connected("perms_changed", self, "_on_perms_changed"):
			lobby_manager.connect("perms_changed", self, "_on_perms_changed")


	if AudioServer.get_bus_effect_count(AudioServer.get_bus_index("Music")) > 0:
		AudioServer.remove_bus_effect(AudioServer.get_bus_index("Music"), 0)

	$BlackFade.visible = true
	$BlackFade.color = Color(0, 0, 0, black_fade)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	if ProjectSettings.get_setting("application/config/discord_rpc"):
		var lobby_active = lobby_manager.lobby_active
		var is_host = lobby_manager.is_host
		var activity = Discord.Activity.new()
		activity.set_type(Discord.ActivityType.Playing)
		if OS.has_feature("debug"):
			if lobby_active:
				if is_host:
					activity.set_details("Main Menu - Developing and hosting a lobby")
					activity.set_state("Selecting a song")
				else:
					activity.set_details("Main Menu - Developing and in a lobby")
					activity.set_state("Selecting a song")
			else:
				activity.set_details("Main Menu - Developing")
				activity.set_state("Selecting a song")
		else:
			if lobby_active:
				if is_host:
					activity.set_details("Main Menu - Hosting a lobby")
					activity.set_state("Selecting a song")
				else:
					activity.set_details("Main Menu - In a lobby")
					activity.set_state("Selecting a song")
			else:
				activity.set_details("Main Menu")
				activity.set_state("Selecting a song")

		var assets = activity.get_assets()
		assets.set_large_image(Globals.DISCORD_ICON)

		Discord.activity_manager.update_activity(activity)

		get_tree().create_timer(300).connect("timeout", self, "idle_status")
var black_fade_target: bool = false
var black_fade: float = 1
const BLACK_TOO_LONG := 8.0
var _black_for: float = 0.0

func _on_mods_changed_for_lobby():
	var lobby_manager = _get_lobby_manager()
	if lobby_manager != null and lobby_manager.lobby_active and lobby_manager.is_host:
		lobby_manager.push_current_mods()
		lobby_manager.lobby_state.mods = lobby_manager._collect_current_mods()
		_update_lobby_ui()

# back in Settings on a category after the menu was loaded again (a setting
# that changes the menu itself, like New Settings UI)
# Meta Quest, the store version (scripts/StoreTransfer.gd): after a transfer
# from the sideloaded version moved in, it says so once; and the first time
# the store version is opened it offers the transfer.
func _store_transfer_hooks():
	var MOVE = load("res://scripts/StoreTransfer.gd")
	var n: int = MOVE.take_notice()
	if n > 0:
		Globals.notify(Globals.NOTIFY_SUCCEED, "Everything from the sideloaded version is here (%d files): your account, settings, scores, maps and the rest." % n, "Transfer", 12)
		return
	if not MOVE.is_store():
		return
	var f := File.new()
	if f.file_exists(MOVE.ASKED):
		return
	if f.open(MOVE.ASKED, File.WRITE) == OK:
		f.store_string("1")
		f.close()
	yield(get_tree().create_timer(2.5), "timeout")
	if not is_inside_tree():
		return
	Globals.confirm_prompt.s_alert.play()
	Globals.confirm_prompt.open("Did you play the sideloaded Chromia VR before?\n\nEverything can come over to this store version: your account, settings, scores, level, maps, replays and the rest. It takes a code from the sideloaded version (its Settings > Transfer shows how).\n\nYou can also do it later, in Settings > Transfer.", "Welcome to Chromia", [{text = "Not now"}, {text = "Show me"}])
	var picked: int = yield(Globals.confirm_prompt, "option_selected")
	Globals.confirm_prompt.s_next.play()
	Globals.confirm_prompt.close()
	yield(Globals.confirm_prompt, "done_closing")
	if picked == 1 and is_inside_tree():
		_reopen_settings("Transfer")

func _reopen_page(page_name: String):
	var page = get_node_or_null("Main/" + page_name)
	var sidebar = get_node_or_null("Sidebar")
	if page != null and sidebar != null:
		sidebar.press_page(page)

func _reopen_settings(tab: String):
	var page = get_node_or_null("Main/Settings")
	var sidebar = get_node_or_null("Sidebar")
	if page == null or sidebar == null:
		return
	sidebar.press_page(page)
	var tabs = page.get_node_or_null("S/F/TabContainer")
	if tabs != null and tabs.has_node(tab):
		tabs.current_tab = tabs.get_node(tab).get_index()

func _process(delta):
	_update_rank_button()
	_update_motd_button()
	_layout_lobby_ui()
	if lobby_toggle_button != null:
		var sidebar = get_node_or_null("Sidebar")
		var on_main_menu = sidebar != null and sidebar.get("pages") != null and sidebar.pages.size() > 0 and bool(sidebar.pages[0].visible)
		lobby_toggle_button.visible = on_main_menu and not _panels_embedded
	if Input.is_action_just_pressed("ui_end") and Input.is_key_pressed(KEY_SHIFT):
		get_tree().change_scene("res://scenes/loaders/menuload.tscn")

	if black_fade_target and black_fade != 1:
		black_fade = min(black_fade + (delta / 0.3), 1)
		$BlackFade.color = Color(0, 0, 0, black_fade)
	elif not black_fade_target and black_fade != 0:
		black_fade = max(black_fade - (delta / 0.5), 0)
		$BlackFade.color = Color(0, 0, 0, black_fade)
	$BlackFade.visible = (black_fade != 0)
	# The menu fades to black just before it's left (a song, a profile switch,
	# a reload). If what was to follow never came, it stayed black for good
	# (in a headset: nothing at all to see). After a while it's shown again.
	if black_fade_target and black_fade == 1:
		_black_for += delta
		if _black_for > BLACK_TOO_LONG:
			_black_for = 0.0
			black_fade_target = false
			Rhythia.trail("menu was left black for %d s with nothing following: shown again" % int(BLACK_TOO_LONG))
	else:
		_black_for = 0.0


# Secret: clicking the little Chromia icon by the version text opens the
# Chromia Upgrade Tree. It's only created while open and deleted when closed,
# so it costs nothing the rest of the time.
var furry_tree = null
var _furry_layer: CanvasLayer = null
func _setup_furry_secret():
	var icon = get_node_or_null("VersionNumber/TextureRect")
	if icon == null:
		return
	icon.mouse_filter = Control.MOUSE_FILTER_STOP
	icon.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	icon.connect("gui_input", self, "_on_furry_icon_input")

func _on_furry_icon_input(ev):
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == BUTTON_LEFT:
		open_furry_tree()

func open_furry_tree():
	if furry_tree != null and is_instance_valid(furry_tree):
		return
	_furry_layer = CanvasLayer.new()
	_furry_layer.layer = 90
	_furry_layer.name = "FurrySecret"
	add_child(_furry_layer)
	furry_tree = preload("res://scripts/ui/menu/ChromiaUpgradeTree.gd").new()
	furry_tree.connect("closed", self, "_on_furry_tree_closed")
	_furry_layer.add_child(furry_tree)
	furry_tree.open()

func _on_furry_tree_closed():
	if _furry_layer != null and is_instance_valid(_furry_layer):
		_furry_layer.queue_free()
	_furry_layer = null
	furry_tree = null


# Line the modifier controls up under the "Modifiers" title: the speed row is
# centered under the title, and everything else is centered between its
# <<<< and >>>> buttons. Centering uses what's actually drawn (text and
# boxes), not the controls' full rects, which have uneven empty space.
func _center_mods():
	yield(get_tree(), "idle_frame")
	yield(get_tree(), "idle_frame")
	var row = get_node_or_null("Main/Maps/Results/Results/RS/H2/Mods/SpeedMod/C")
	if row != null:
		row.add_constant_override("separation", 3)
		# Left-aligned, so the buttons don't drift when the % text changes.
		row.alignment = BoxContainer.ALIGN_BEGIN
		# The buttons can get laid out again later, so redo it when they do.
		if not row.is_connected("sort_children", self, "_layout_mods"):
			row.connect("sort_children", self, "_layout_mods", [], CONNECT_DEFERRED)
	yield(get_tree(), "idle_frame")
	_layout_mods()
	# The window is maximized/resized after the menu opens (auto maximize), and
	# the map screen may be hidden at first: centering measured the old layout,
	# so the mods ended up off to the side. Center again whenever that changes.
	if not get_viewport().is_connected("size_changed", self, "_relayout_mods_soon"):
		get_viewport().connect("size_changed", self, "_relayout_mods_soon")
	var results = get_node_or_null("Main/Maps/Results")
	if results != null and not results.is_connected("visibility_changed", self, "_relayout_mods_soon"):
		results.connect("visibility_changed", self, "_relayout_mods_soon")
	get_tree().create_timer(1.0).connect("timeout", self, "_relayout_mods_soon")
	# Things next to the mods change size later (the History list fills in
	# after its scores load, the title's row reflows...), which left the mods
	# off-centre after a restart. Check twice a second and re-centre on change.
	if _mods_watch_timer == null:
		_mods_watch_timer = Timer.new()
		_mods_watch_timer.wait_time = 0.5
		_mods_watch_timer.autostart = true
		_mods_watch_timer.connect("timeout", self, "_mods_watch")
		add_child(_mods_watch_timer)

var _mods_watch_timer: Timer = null
var _mods_watch_key := ""
func _mods_watch():
	var results = get_node_or_null("Main/Maps/Results")
	if results == null or not results.is_visible_in_tree():
		_mods_watch_key = ""
		return
	var title = get_node_or_null("Main/Maps/Results/Results/RS/HBoxContainer/ModsTitle")
	var mods = get_node_or_null("Main/Maps/Results/Results/RS/H2/Mods")
	if title == null or mods == null:
		return
	var key := str(title.get_global_rect()) + str(mods.get_global_rect())
	var ei = get_node_or_null("Main/Maps/Results/Results/RS/H2/EndInfo")
	if ei != null:
		key += str(ei.visible) + str(ei.get_global_rect())
	var hist = get_node_or_null("Main/Maps/Results/Results").find_node("ScoreHistory", true, false)
	if hist is Control:
		key += str(hist.visible) + str(hist.get_global_rect())
	if key != _mods_watch_key:
		_mods_watch_key = key
		_relayout_mods_soon()

var _mods_relayout_pending := false
func _relayout_mods_soon():
	if _mods_relayout_pending or not is_inside_tree():
		return
	_mods_relayout_pending = true
	# wait for containers to finish laying out at the new size
	yield(get_tree(), "idle_frame")
	yield(get_tree(), "idle_frame")
	_mods_relayout_pending = false
	if is_inside_tree():
		_layout_mods()

func _layout_mods():
	var mods = get_node_or_null("Main/Maps/Results/Results/RS/H2/Mods")
	var title = get_node_or_null("Main/Maps/Results/Results/RS/HBoxContainer/ModsTitle")
	if mods == null or title == null:
		return
	var tr: Rect2 = title.get_global_rect()
	var mid: float = tr.position.x + tr.size.x / 2.0
	var scale: float = max(mods.get_global_transform().get_scale().x, 0.01)
	var speed = mods.get_node_or_null("SpeedMod")
	var row = speed.get_node_or_null("C") if speed != null else null
	if speed != null and row != null:
		_shift_to_center([speed], mid, scale, row)
		var span = null
		for n in ["MMMM", "PPPP"]:
			var b = row.get_node_or_null(n)
			if b != null and b.visible:
				span = b.get_global_rect() if span == null else span.merge(b.get_global_rect())
		if span != null:
			mid = span.position.x + span.size.x / 2.0
	var grid := []
	for c in mods.get_children():
		if c is CheckBox:
			grid.append(c)
	_shift_to_center(grid, mid, scale, null)
	for c in mods.get_children():
		if c is Control and not (c is CheckBox) and c != speed:
			_shift_to_center([c], mid, scale, null)
	_keep_mods_clear_of_pb(mods, scale)

# On narrow windows the centered mods reach into the Best Attempt / History
# column next to them; push them right until they clear it (as far as the
# column has room).
func _keep_mods_clear_of_pb(mods, scale: float):
	var screen = get_node_or_null("Main/Maps/Results/Results")
	if screen == null:
		return
	var left_edge = null
	var ei = screen.get_node_or_null("RS/H2/EndInfo")
	if ei != null and ei.visible:
		left_edge = _labels_right(ei, null)
	var hist = screen.find_node("ScoreHistory", true, false)
	if hist != null and hist is Control and hist.visible:
		var hr: Rect2 = hist.get_global_rect()
		var he = hr.end.x - 40 * scale # (the list leaves 40 px free on its right)
		left_edge = he if left_edge == null else max(left_edge, he)
	if left_edge == null:
		return
	var block = null
	for c in mods.get_children():
		block = _union_visible(c, block)
	if block == null:
		return
	var gap: float = 10.0 * scale
	var need: float = left_edge + gap - block.position.x
	if need <= 0:
		return
	var col = screen.get_node_or_null("RS")
	var right: float = col.get_global_rect().end.x if col != null else mods.get_global_rect().end.x
	var room: float = right - block.end.x
	var dx: float = min(need, max(room, 0.0))
	if dx <= 0:
		return
	for c in mods.get_children():
		if c is Control:
			c.rect_position.x += dx / scale

func _labels_right(n, best):
	if not (n is Control) or not n.visible:
		return best
	if n is Label:
		var r = _drawn_rect(n)
		if r != null:
			best = r.end.x if best == null else max(best, r.end.x)
	for c in n.get_children():
		best = _labels_right(c, best)
	return best

# Returns the drawn area after the shift.
func _shift_to_center(nodes: Array, mid: float, scale: float, measure, given = null):
	var box = given
	if box != null:
		pass
	elif measure != null:
		box = _union_visible(measure, null)
	else:
		for c in nodes:
			box = _union_visible(c, box)
	if box == null:
		return null
	var dx: float = mid - (box.position.x + box.size.x / 2.0)
	for c in nodes:
		c.rect_position.x += dx / scale
	box.position.x += dx
	return box

func _drawn_rect(n: Control):
	var r: Rect2 = n.get_global_rect()
	if n is Label:
		if n.text.strip_edges() == "":
			return null
		var w: float = min(n.get_font("font").get_string_size(n.text).x * n.get_global_transform().get_scale().x, r.size.x)
		match n.align:
			Label.ALIGN_RIGHT: return Rect2(r.end.x - w, r.position.y, w, r.size.y)
			Label.ALIGN_CENTER: return Rect2(r.position.x + (r.size.x - w) / 2.0, r.position.y, w, r.size.y)
			_: return Rect2(r.position.x, r.position.y, w, r.size.y)
	if n is CheckBox:
		var icon = n.get_icon("unchecked")
		var iw: float = (icon.get_width() if icon != null else 24) * n.get_global_transform().get_scale().x
		return Rect2(r.position, Vector2(min(iw, r.size.x), r.size.y))
	if n is BaseButton or n is Range or n is LineEdit or n is TextureRect:
		return r
	return null

func _union_visible(n, box):
	if not (n is Control) or not n.visible:
		return box
	var r = _drawn_rect(n)
	if r != null and r.size.x > 0 and r.size.y > 0:
		box = r if box == null else box.merge(r)
	for c in n.get_children():
		box = _union_visible(c, box)
	return box


# Map folders also show up as filters under "stars" in the Filters column.
func _setup_folder_filters():
	var stars = get_node_or_null("Main/Maps/Filters/StarSort")
	if stars == null:
		return
	var filters = stars.get_parent()
	var after = stars
	# "most played" sort, a copy of the "stars" checkbox (same look)
	if not filters.has_node("PlaysSort"):
		var plays = stars.duplicate(DUPLICATE_GROUPS)
		plays.set_script(load("res://scripts/ui/menu/buttons/PlaysSort.gd"))
		plays.name = "PlaysSort"
		plays.text = "most played"
		plays.stars = stars
		filters.add_child(plays)
		filters.move_child(plays, stars.get_index() + 1)
		after = plays # folder filters go under it
	var box = preload("res://scripts/ui/menu/FolderFilters.gd").new()
	box.name = "FolderFilters"
	filters.add_child(box)
	filters.move_child(box, after.get_index() + 1)
	box.setup(stars)


# Hard Mode and Flashlight get their own row under 360 / Strobe, styled like
# the existing checkboxes; the rows below move down to make room.
func _add_new_mod_checkboxes():
	var mods = get_node_or_null("Main/Maps/Results/Results/RS/H2/Mods")
	if mods == null or mods.has_node("HardModeMod"):
		return
	var left = mods.get_node_or_null("360")
	var right = mods.get_node_or_null("Strobe")
	if left == null or right == null:
		return
	var row_h: float = 30.0
	var y: float = left.rect_position.y + row_h
	for n in ["HpModel", "360Speed", "GradeSystem"]:
		var c = mods.get_node_or_null(n)
		if c != null:
			c.rect_position.y += row_h * 2
	mods.rect_min_size.y += row_h * 2
	_mod_checkbox(mods, left, "ReverseMod", "Reverse", "mod_reverse", y + row_h,
		"The map is played backwards, the song too (never ranked)")
	_mod_checkbox(mods, left, "HardModeMod", "Hard Mode", "mod_hard_mode", y,
		"Notes are smaller and so is their hitbox")
	_mod_checkbox(mods, right, "FlashlightMod", "Flashlight", "mod_flashlight", y,
		"Everything is dark except a circle around your cursor")
	_mod_checkbox(mods, right, "HarderRockMod", "Harder Rock", "mod_harderrock", y + row_h,
		"Hard Rock, but the notes spread even further out and the hit window is tighter")
	_mod_checkbox(mods, right, "TrueFlashlightMod", "True Flashlight", "mod_true_flashlight", y + row_h * 2,
		"Flashlight, and the circle closes in every 100 combo (up to 500); a miss opens it again")
	_mod_checkbox(mods, right, "BloxSaberMod", "Blox Saber", "mod_blox_saber", y + row_h * 3,
		"Pause as often as you like: no wait after unpausing before you can pause again. Scores aren't submitted (no XP, SP, RP or leaderboard)")
	_mod_checkbox(mods, left, "DrunkMod", "Drunk", "mod_drunk", y + row_h * 3,
		"Everything sways, waves and doubles (your mouse moves the cursor as always). Scores aren't submitted (no XP, SP, RP or leaderboard)")
	_mod_checkbox(mods, left, "RotateRightMod", "Rotate Right", "mod_rotate_right", y + row_h * 4,
		"The whole playfield slowly turns clockwise while you play; your cursor still moves the way your hand does")
	_mod_checkbox(mods, right, "RotateLeftMod", "Rotate Left", "mod_rotate_left", y + row_h * 4,
		"The whole playfield slowly turns anticlockwise while you play; your cursor still moves the way your hand does")
	# (same row as Rotate: ModPages puts every box in its place)
	_mod_checkbox(mods, left, "FlipRightMod", "Flip Right", "mod_flip_right", y + row_h * 4,
		"The map is turned a quarter turn to the right (clockwise), the way Mirror X flips it")
	_mod_checkbox(mods, right, "FlipLeftMod", "Flip Left", "mod_flip_left", y + row_h * 4,
		"The map is turned a quarter turn to the left (anticlockwise), the way Mirror X flips it")
	_mod_checkbox(mods, left, "Shuffle360", "360 Shuffle", "mod_360_shuffle", y + row_h * 2,
		"360, but the spin keeps changing speed and direction: the same way every time for a map (360 speed sets how fast)")
	# (more mods than fit: they're on pages now, ModPages.gd)
	load("res://scripts/ui/menu/ModPages.gd").install(mods)

func _mod_checkbox(parent: Control, like: CheckBox, node_name: String, text: String, prop: String, y: float, tip: String):
	var cb: CheckBox = like.duplicate(0)
	cb.name = node_name
	cb.set_script(preload("res://scripts/ui/menu/buttons/ModToggle.gd"))
	cb.prop = prop
	cb.rect_position.y = y
	cb.hint_tooltip = tip
	var lbl = cb.get_node_or_null("Label")
	if lbl != null:
		lbl.text = text
	parent.add_child(cb)
