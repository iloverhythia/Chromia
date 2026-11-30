extends PanelContainer

# The casino in the game: the Discord bot's /casino as a window (the chat's
# /casino opens it: ChatCommands.gd). The same chips, games, daily bonus,
# gifts and leaderboard as the Discord server's /casino: they're your linked
# Discord account's (the server's casino.js gameApi; LobbyManager.casino_send
# and casino_update). Without a linked Discord it says so.
#
# Pages: the casino (your chips and level, the daily bonus, the games, and the
# buttons to the other pages), a game's table (what it pays, your bet with
# half / double / max / a typed one, the buttons that play it and what
# happened), a game with steps in progress (blackjack, mines, higher or lower,
# video poker, towers, and crash: the rocket flies live, CrashView below),
# the leaderboard, giving chips, the rules, your profile (or another
# player's), achievements and badges, items and the shop, bonuses, duels.

const OnlineStyle = preload("res://scripts/ui/menu/OnlineStyle.gd")
const CARD_FONT := "res://assets/font/Noto_Sans_JP/NotoSansJP-Medium.otf" # (has ♠ ♥ ♦ ♣)
const GOLD := Color("#f2c14e")
const WIN := Color("#4caf7d")
const LOSE := Color("#d9534f")
const RED_SUIT := Color("#e0505a")
const HORSES := [["Comet", "2.4"], ["Biscuit", "3.8"], ["Thunder", "5.3"], ["Noodle", "8"], ["Long Shot", "19"]]

var S
var lm
var _state := {} # the server's: bal, daily_ready, daily_next, streak, bet, list, current...
var _page := "hub" # hub, table, current, top, give, help, profile, ach, items, bonus, duels
var _game := "" # the table's game
var _result = null # the last round of a game played in one go
var _current = null # a game with steps (in progress, or just over)
var _board = null
var _help := ""
var _profile = null
var _ach := []
var _items := []
var _crash = null # the rocket's picture while a crash game is on the page (CrashView)
var _duels_sig := "" # the duels as last drawn (the page is only redrawn when they change)
var _poll := 0.0
var _note := "" # a line from the server: what the daily bonus gave, a gift...
var _error := ""
var _chips: Label
var _body: VBoxContainer
var _msg: Label
var _bet_box: LineEdit
var _f_card: DynamicFont
var _f_big: DynamicFont

static func open(host: Node):
	if host == null or not is_instance_valid(host) or not host.is_inside_tree():
		return null
	var tree = host.get_tree()
	var old = tree.root.find_node("CasinoLayer", true, false)
	if old != null:
		old.queue_free()
	var layer := CanvasLayer.new()
	layer.layer = 110
	layer.name = "CasinoLayer"
	# (on the screen the chat is on: in VR the menu screen)
	host.get_viewport().add_child(layer)
	var dim := ColorRect.new()
	dim.add_to_group("wheel_blocker") # (the map list behind it does not scroll: Savia.wheel_blocked)
	dim.color = Color(0, 0, 0, 0.55)
	dim.anchor_right = 1
	dim.anchor_bottom = 1
	layer.add_child(dim)
	var w = load("res://scripts/ui/CasinoWindow.gd").new()
	w.name = "Casino"
	layer.add_child(w)
	dim.connect("gui_input", w, "_on_dim")
	return w

func _init():
	S = OnlineStyle.new()
	_f_card = DynamicFont.new()
	_f_card.font_data = load(CARD_FONT)
	_f_card.size = 22
	_f_big = DynamicFont.new()
	_f_big.font_data = load(CARD_FONT)
	_f_big.size = 34
	add_stylebox_override("panel", OnlineStyle.flat(S.WINDOW_BG, 6, Color(1, 1, 1, 0.1), 1, 20, 16))
	var v := VBoxContainer.new()
	v.add_constant_override("separation", 10)
	add_child(v)
	var head := HBoxContainer.new()
	head.add_constant_override("separation", 10)
	v.add_child(head)
	var t: Label = S.heading("Casino")
	head.add_child(t)
	_chips = S.label("", S.f_bold, GOLD)
	_chips.size_flags_horizontal = SIZE_EXPAND_FILL
	_chips.size_flags_vertical = SIZE_SHRINK_CENTER
	head.add_child(_chips)
	var x := Button.new()
	x.text = "Close"
	S.button(x, false, true)
	x.connect("pressed", self, "close")
	head.add_child(x)
	_msg = S.label("", S.f_regular, S.DIM, true)
	_msg.visible = false
	v.add_child(_msg)
	var sc := ScrollContainer.new()
	sc.scroll_horizontal_enabled = false
	sc.size_flags_vertical = SIZE_EXPAND_FILL
	S.scroll(sc)
	v.add_child(sc)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = SIZE_EXPAND_FILL
	_body.add_constant_override("separation", 10)
	sc.add_child(_body)

func _ready():
	lm = get_node_or_null("/root/LobbyManager")
	if lm != null and lm.has_signal("casino_update"):
		lm.connect("casino_update", self, "_on_update")
		_send("state")
	get_viewport().connect("size_changed", self, "_place")
	call_deferred("_place")
	_body.add_child(S.label("Opening the casino...", S.f_regular, S.DIM))

func _place():
	var vp := get_viewport_rect().size
	rect_size = Vector2(min(720.0, vp.x - 40.0), min(680.0, vp.y - 50.0))
	rect_position = ((vp - rect_size) / 2.0).floor()

func _on_dim(ev):
	if ev is InputEventMouseButton and ev.pressed:
		close()

func _input(ev):
	if ev is InputEventKey and ev.pressed and ev.scancode == KEY_ESCAPE:
		close()
		get_tree().set_input_as_handled()

func close():
	var layer = get_parent()
	if layer is CanvasLayer:
		layer.queue_free()
	else:
		queue_free()

# --- the server's answers ---------------------------------------------------------------

func _on_update(msg: Dictionary):
	var op := Globals.s(msg.get("op", ""))
	if op == "nudge":
		# (a duel: someone challenged you, or answered yours)
		_send("duels")
		return
	var st = msg.get("state")
	if st is Dictionary:
		_state = st
	# (the duels page asking how its duels are going: nothing new, nothing redrawn)
	if op == "duels" and _page == "duels" and msg.get("ok", false) and to_json(_state.get("duels", [])) == _duels_sig:
		_chips.text = _chips_text(_state.get("bal", 0))
		return
	_error = "" if msg.get("ok", false) else Globals.s(msg.get("error", ""))
	_note = Globals.s(msg.get("note", "")) if msg.get("note") is String else ""
	if msg.get("result") is Dictionary:
		_result = msg.result
		_page = "table"
	if msg.get("current") is Dictionary:
		var cur: Dictionary = msg.current
		if Globals.s(cur.get("kind", "")) == "crash" and op == "step":
			# (the rocket, looked at again: its picture goes on by itself; nothing is redrawn until it is over)
			if _page != "current":
				return
			if not bool(cur.get("done", false)) and _crash != null and is_instance_valid(_crash) and _crash.game_id == Globals.s(cur.get("id", "")):
				_current = cur
				_crash.sync(cur)
				return
		_current = cur
		_page = "current"
	elif op == "step" and not msg.get("ok", false):
		_current = null
		_page = "table" if _game != "" else "hub"
	if msg.get("board") is Dictionary:
		_board = msg.board
		_page = "top"
	if msg.get("help") is String:
		_help = msg.help
		_page = "help"
	if msg.get("profile") is Dictionary:
		_profile = msg.profile
		_page = "profile"
	if msg.get("achievements") is Array:
		_ach = msg.achievements
		_page = "ach"
	if msg.get("items") is Array:
		_items = msg.items
		if op != "weekly":
			_page = "items"
	if op in ["duels", "duel", "duel_answer", "duel_pick"] and (msg.get("ok", false) or _page == "duels"):
		_page = "duels"
	# (a game with steps left open, here or on Discord: back to it)
	if op == "state" and _state.get("current") is Dictionary and not bool(_state.current.get("done", false)):
		_current = _state.current
		_game = Globals.s(_current.get("game", ""))
		_page = "current"
	_render()

func _send(op: String, payload: Dictionary = {}):
	if lm != null:
		var m := payload.duplicate()
		m["v"] = 2 # (this window knows towers and the live rocket)
		lm.casino_send(op, m)

# the duels page asks how its duels are going while one is waiting
func _process(delta: float):
	if _page != "duels":
		return
	_poll += delta
	if _poll < 3.0:
		return
	_poll = 0.0
	for d in _state.get("duels", []):
		if d is Dictionary and Globals.s(d.get("state", "")) != "done":
			_send("duels")
			return

# --- drawing ----------------------------------------------------------------------------

static func _fmt(n) -> String:
	return Globals.comma_sep(int(n))

static func _chips_text(n) -> String:
	return "%s %s" % [_fmt(n), "chip" if int(n) == 1 else "chips"]

# 2 -> "2", 1.5 -> "1.5"
static func _num(m) -> String:
	var f := float(m)
	return str(int(f)) if f == floor(f) else str(f)

static func _x(m) -> String:
	return "x%.2f" % (floor(float(m) * 100.0 + 0.000001) / 100.0)

func _clear():
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()

func _render():
	_clear()
	_crash = null
	if not bool(_state.get("linked", true)) or (_state.empty() and _error != ""):
		_chips.text = ""
		_msg.visible = false
		var l = S.label(_error if _error != "" else "Link Discord (Profile) to play the casino.", S.f_bold, S.TEXT, true)
		_body.add_child(l)
		_body.add_child(S.label("Your chips are your Discord account's: the same as the Discord server's /casino.", S.f_regular, S.DIM, true))
		return
	_chips.text = "%s" % _chips_text(_state.get("bal", 0))
	var line := _error if _error != "" else _note
	_msg.text = line
	_msg.visible = line != ""
	_msg.add_color_override("font_color", LOSE if _error != "" else WIN)
	match _page:
		"table": _draw_table()
		"current": _draw_current()
		"top": _draw_top()
		"give": _draw_give()
		"help": _draw_help()
		"profile": _draw_profile()
		"ach": _draw_ach()
		"items": _draw_items()
		"bonus": _draw_bonus()
		"duels": _draw_duels()
		_: _draw_hub()

func _row(sep: int = 6) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_constant_override("separation", sep)
	_body.add_child(h)
	return h

func _btn(parent: Control, text: String, method: String, binds: Array = [], accent: bool = false, disabled: bool = false) -> Button:
	var b: Button = S.make_button(text, self, method, binds, accent, true)
	b.rect_min_size.y = 40
	b.disabled = disabled
	b.focus_mode = Control.FOCUS_NONE
	parent.add_child(b)
	return b

func _text(t: String, col = null, f: Font = null) -> Label:
	var l = S.label(t, f if f != null else S.f_regular, col if col is Color else S.TEXT, true)
	_body.add_child(l)
	return l

func _back_row():
	var h := _row()
	_btn(h, "Games", "_go_hub")

# the casino's first page
func _draw_hub():
	var place = _state.get("place")
	_text("Your chips: %s%s" % [_chips_text(_state.get("bal", 0)), ("  ·  #%d on the leaderboard" % int(place)) if place != null else ""], S.TEXT, S.f_bold)
	if int(_state.get("games", 0)) > 0:
		_text("Games played: %s  ·  biggest win: %s" % [_fmt(_state.games), _chips_text(_state.get("best", 0))], S.DIM)
	if _state.has("level"):
		var lh := _row(10)
		var ll = S.label("Level %d" % int(_state.level), S.f_bold, GOLD)
		ll.size_flags_vertical = SIZE_SHRINK_CENTER
		lh.add_child(ll)
		lh.add_child(_bar(float(_state.get("level_xp", 0)), float(_state.get("level_need", 1)), 220))
		var xl = S.label("%s / %s XP" % [_fmt(_state.get("level_xp", 0)), _fmt(_state.get("level_need", 0))], S.f_small, S.DIM)
		xl.size_flags_vertical = SIZE_SHRINK_CENTER
		lh.add_child(xl)
		var extra := PoolStringArray()
		var names := PoolStringArray()
		for b in _state.get("badges", []):
			if b is Dictionary:
				names.append(Globals.s(b.get("name", "")))
		if names.size() > 0:
			extra.append("Badges: " + names.join(", "))
		var buffs = _state.get("buffs", {})
		if buffs is Dictionary and int(buffs.get("charm", 0)) > 0:
			extra.append("lucky charm: %d games left" % int(buffs.charm))
		if buffs is Dictionary and int(buffs.get("xp", 0)) > 0:
			extra.append("double XP: %d games left" % int(buffs.xp))
		if extra.size() > 0:
			_text(extra.join("  ·  "), S.DIM)
	var waiting := _duels_waiting()
	if waiting > 0:
		_btn(_row(), "A duel challenge is waiting for you" if waiting == 1 else "%d duel challenges are waiting for you" % waiting, "_go_page", ["duels"], true)
	var dh := _row(10)
	if bool(_state.get("daily_ready", false)):
		_btn(dh, "Collect your daily bonus", "_daily", [], true)
	else:
		var left: int = int(max(0, int(_state.get("daily_next", 0)) - int(_state.get("now", 0))))
		var hrs: int = left / 3600000
		var mins: int = (left % 3600000) / 60000
		var b = _btn(dh, "Daily bonus in %dh %dm" % [hrs, mins], "_daily")
		b.hint_tooltip = "Comes back 20 hours after the last one"
	if int(_state.get("streak", 0)) > 1:
		var st = S.label("%d days in a row" % int(_state.streak), S.f_small, S.DIM)
		st.size_flags_vertical = SIZE_SHRINK_CENTER
		dh.add_child(st)
	if _state.get("current") is Dictionary and not bool(_state.current.get("done", false)):
		var ch := _row()
		_btn(ch, "Back to your %s game" % _game_name(Globals.s(_state.current.get("game", ""))), "_resume", [], true)
	var more := _row(8)
	if _state.has("level"):
		_btn(more, "Bonuses", "_go_page", ["bonus"], bool(_state.get("weekly_ready", false)) or bool(_state.get("cashback_ready", false)))
		_btn(more, "Duels", "_go_page", ["duels"])
		_btn(more, "Profile", "_profile_of", [""])
		_btn(more, "Achievements", "_send", ["achievements"])
		_btn(more, "Items & shop", "_send", ["items"])
	var more2 := _row(8)
	_btn(more2, "Leaderboard", "_top", ["bal"])
	_btn(more2, "Give chips", "_go_give")
	_btn(more2, "How it works", "_help_page")
	_text("Pick a game. Chips are play money: they can't be bought or cashed in.", S.DIM)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_constant_override("hseparation", 8)
	grid.add_constant_override("vseparation", 8)
	_body.add_child(grid)
	for g in _state.get("list", []):
		if not (g is Dictionary):
			continue
		# (a button with the name over what it is: a Button's own text is one line)
		var b := Button.new()
		S.button(b, false, true)
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.rect_min_size = Vector2(0, 62)
		b.focus_mode = Control.FOCUS_NONE
		b.clip_text = true
		b.connect("pressed", self, "_pick", [Globals.s(g.get("id", ""))])
		var lv := VBoxContainer.new()
		lv.anchor_right = 1
		lv.anchor_bottom = 1
		lv.margin_left = 12
		lv.margin_right = -8
		lv.alignment = BoxContainer.ALIGN_CENTER
		lv.add_constant_override("separation", 0)
		lv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(lv)
		var nl = S.label(Globals.s(g.get("name", "")), S.f_bold, S.TEXT)
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lv.add_child(nl)
		var wl = S.label(Globals.s(g.get("what", "")), S.f_small, S.DIM)
		wl.clip_text = true
		wl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lv.add_child(wl)
		grid.add_child(b)

# a thin bar: how far along (a level's experience)
func _bar(part: float, of: float, width: float) -> Control:
	var back := ColorRect.new()
	back.color = S.FIELD_BG
	back.rect_min_size = Vector2(width, 10)
	back.size_flags_vertical = SIZE_SHRINK_CENTER
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := ColorRect.new()
	fill.color = GOLD
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.rect_size = Vector2(max(0.0, width * clamp(part / max(1.0, of), 0.0, 1.0)), 10)
	back.add_child(fill)
	return back

func _duels_waiting() -> int:
	var n := 0
	for d in _state.get("duels", []):
		if d is Dictionary and Globals.s(d.get("state", "")) == "open" and not bool(d.get("mine", false)):
			n += 1
	return n

func _game_info(id: String) -> Dictionary:
	for g in _state.get("list", []):
		if g is Dictionary and Globals.s(g.get("id", "")) == id:
			return g
	return {}

func _game_name(id: String) -> String:
	return Globals.s(_game_info(id).get("name", id))

# a game's table: what it pays, the bet, the buttons that play it, what happened
func _draw_table():
	var info := _game_info(_game)
	_text(Globals.s(info.get("name", "")), S.ACCENT, S.f_head)
	_text(Globals.s(info.get("pays", "")), S.DIM)
	if _result is Dictionary and Globals.s(_result.get("game", "")) == _game:
		_draw_result(_result)
	var b := _row(6)
	var bl = S.label("Bet: %s" % _chips_text(_state.get("bet", 0)), S.f_bold, GOLD)
	bl.size_flags_vertical = SIZE_SHRINK_CENTER
	b.add_child(bl)
	_btn(b, "½", "_bet", ["half"])
	_btn(b, "×2", "_bet", ["dbl"])
	_btn(b, "Max", "_bet", ["max"])
	_bet_box = LineEdit.new()
	_bet_box.placeholder_text = "Bet"
	_bet_box.rect_min_size = Vector2(90, 40)
	S.field(_bet_box)
	_bet_box.connect("text_entered", self, "_bet_typed")
	b.add_child(_bet_box)
	_btn(b, "Set", "_bet_typed", [""])
	_play_buttons()
	_back_row()

func _play_buttons():
	var again = _result is Dictionary and Globals.s(_result.get("game", "")) == _game
	match _game:
		"slots":
			_btn(_row(), "Spin again" if again else "Spin", "_play", ["slots", ""], true)
		"coinflip":
			var h := _row()
			_btn(h, "Heads", "_play", ["coinflip", "heads"], true)
			_btn(h, "Tails", "_play", ["coinflip", "tails"], true)
		"dice":
			var h := _row()
			_btn(h, "Over 7 (x2.3)", "_play", ["dice", "over"], true)
			_btn(h, "Under 7 (x2.3)", "_play", ["dice", "under"], true)
			_btn(h, "Exactly 7 (x5.8)", "_play", ["dice", "seven"], true)
		"baccarat":
			var h := _row()
			_btn(h, "Player (x2)", "_play", ["baccarat", "player"], true)
			_btn(h, "Banker (x1.95)", "_play", ["baccarat", "banker"], true)
			_btn(h, "Tie (x9)", "_play", ["baccarat", "tie"], true)
		"roulette":
			var h := _row()
			_btn(h, "Red", "_play", ["roulette", "red"], true)
			_btn(h, "Black", "_play", ["roulette", "black"], true)
			_btn(h, "Odd", "_play", ["roulette", "odd"])
			_btn(h, "Even", "_play", ["roulette", "even"])
			var h2 := _row()
			_btn(h2, "1-18", "_play", ["roulette", "low"])
			_btn(h2, "19-36", "_play", ["roulette", "high"])
			_btn(h2, "1st 12", "_play", ["roulette", "first"])
			_btn(h2, "2nd 12", "_play", ["roulette", "second"])
			_btn(h2, "3rd 12", "_play", ["roulette", "third"])
			var h3 := _row()
			var nb := LineEdit.new()
			nb.placeholder_text = "0 to 36"
			nb.rect_min_size = Vector2(90, 40)
			if _state.get("num") != null:
				nb.text = str(int(_state.num))
			S.field(nb)
			h3.add_child(nb)
			var go = _btn(h3, "Bet on this number (x36)", "_play_number", [nb], true)
			nb.connect("text_entered", self, "_number_entered", [nb])
			go.hint_tooltip = "One number from 0 to 36 pays x36"
		"crash":
			_text("Launch and press Cash out yourself, or pick where it cashes out by itself.", S.DIM)
			var h := _row()
			_btn(h, "Launch", "_play", ["crash", "0"], true)
			for t in [1.5, 2, 3, 5, 10]:
				_btn(h, "Auto x%s" % str(t), "_play", ["crash", str(t)])
			var h2 := _row()
			var cb := LineEdit.new()
			cb.placeholder_text = "e.g. 2.5"
			cb.rect_min_size = Vector2(90, 40)
			if _state.get("cash") != null:
				cb.text = str(_state.cash)
			S.field(cb)
			h2.add_child(cb)
			_btn(h2, "Launch, cashing out here by itself", "_play_crash", [cb])
		"towers":
			_btn(_row(), "Start climbing", "_play", ["towers", ""], true)
		"wheel":
			_btn(_row(), "Spin again" if again else "Spin", "_play", ["wheel", ""], true)
		"scratch":
			_btn(_row(), "Another card" if again else "Scratch", "_play", ["scratch", ""], true)
		"highcard":
			_btn(_row(), "Draw again" if again else "Draw", "_play", ["highcard", ""], true)
		"plinko":
			var h := _row()
			_btn(h, "Low risk (up to x5.6)", "_play", ["plinko", "low"], true)
			_btn(h, "Medium (up to x13)", "_play", ["plinko", "medium"], true)
			_btn(h, "High (up to x29)", "_play", ["plinko", "high"], true)
		"keno":
			_text("How many numbers? (They're picked for you.)", S.DIM)
			var h := _row()
			for n in [1, 2, 3, 4, 5]:
				_btn(h, "%d %s" % [n, "number" if n == 1 else "numbers"], "_play", ["keno", str(n)], true)
		"horses":
			var h := _row()
			for k in HORSES.size():
				_btn(h, "%s x%s" % [HORSES[k][0], HORSES[k][1]], "_play", ["horses", str(k)], true)
		"rps":
			var h := _row()
			for r in ["rock", "paper", "scissors"]:
				_btn(h, r.capitalize(), "_play", ["rps", r], true)
		"mines":
			_text("How many of the 20 tiles are mines? (More mines: bigger prizes.)", S.DIM)
			var h := _row()
			for n in [1, 3, 5, 10, 15]:
				_btn(h, "%d %s" % [n, "mine" if n == 1 else "mines"], "_play", ["mines", str(n)], n == int(_state.get("mines", 3)))
		"higherlower":
			_btn(_row(), "Play again" if again else "Start", "_play", ["higherlower", ""], true)
		_:
			_btn(_row(), "Deal again" if again else "Deal", "_play", [_game, ""], true)

# what a game played in one go did
func _draw_result(r: Dictionary):
	var box := PanelContainer.new()
	var pay := int(r.get("pay", 0))
	var stake := int(r.get("stake", 0))
	var col: Color = WIN if pay > stake else (S.DIM if pay == stake else LOSE)
	box.add_stylebox_override("panel", OnlineStyle.flat(S.CARD_BG, 6, col, 2, 16, 12))
	_body.add_child(box)
	var v := VBoxContainer.new()
	v.add_constant_override("separation", 6)
	box.add_child(v)
	match Globals.s(r.get("game", "")):
		"slots":
			var h := HBoxContainer.new()
			h.alignment = BoxContainer.ALIGN_CENTER
			h.add_constant_override("separation", 14)
			v.add_child(h)
			for k in r.get("keys", []):
				var t := TextureRect.new()
				t.texture = load("res://scripts/ui/Emoji.gd")._texture(String(k))
				t.expand = true
				t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				t.rect_min_size = Vector2(56, 56)
				h.add_child(t)
		"dice":
			var h := HBoxContainer.new()
			h.alignment = BoxContainer.ALIGN_CENTER
			h.add_constant_override("separation", 10)
			v.add_child(h)
			for d in r.get("dice", []):
				h.add_child(_tile(str(int(d)), Color(0.95, 0.95, 0.97), Color(0.08, 0.08, 0.1)))
		"roulette":
			var c := Globals.s(r.get("colour", ""))
			var bg := Color("#c0392b") if c == "red" else (Color("#1e8449") if c == "green" else Color("#1c1c22"))
			var h := HBoxContainer.new()
			h.alignment = BoxContainer.ALIGN_CENTER
			v.add_child(h)
			h.add_child(_tile(str(int(r.get("number", 0))), bg, Color(1, 1, 1)))
		"coinflip":
			var l = S.label(Globals.s(r.get("side", "")).to_upper(), _f_big, GOLD)
			l.align = Label.ALIGN_CENTER
			v.add_child(l)
		"crash":
			var l = S.label("Crashed at %s" % _x(r.get("point", 1)), _f_big, WIN if bool(r.get("win", false)) else LOSE)
			l.align = Label.ALIGN_CENTER
			v.add_child(l)
		"baccarat":
			var tot = r.get("totals", [0, 0])
			v.add_child(_hand_row("Player (%d)" % int(tot[0]), r.get("player", [])))
			v.add_child(_hand_row("Banker (%d)" % int(tot[1]), r.get("banker", [])))
		"wheel":
			var h := HBoxContainer.new()
			h.alignment = BoxContainer.ALIGN_CENTER
			h.add_constant_override("separation", 6)
			v.add_child(h)
			var segs: Array = r.get("segments", [])
			for k in segs.size():
				var on = k == int(r.get("index", -1))
				h.add_child(_tile("x%s" % _num(segs[k]), GOLD if on else Color(0.14, 0.13, 0.18), Color(0.08, 0.08, 0.1) if on else S.DIM, 64))
		"plinko":
			var pv := PlinkoView.new()
			pv.setup(r, S.f_small, GOLD, S.DIM)
			v.add_child(pv)
		"keno":
			var grid := GridContainer.new()
			grid.columns = 10
			grid.add_constant_override("hseparation", 4)
			grid.add_constant_override("vseparation", 4)
			v.add_child(grid)
			var spots: Array = r.get("spots", [])
			var drawn: Array = r.get("drawn", [])
			for n in range(1, int(r.get("numbers", 40)) + 1):
				var mine = spots.has(float(n)) or spots.has(n)
				var out = drawn.has(float(n)) or drawn.has(n)
				var bg := WIN if (mine and out) else (S.ACCENT.darkened(0.35) if mine else (GOLD.darkened(0.45) if out else Color(0.12, 0.11, 0.15)))
				var cell := _tile(str(n), bg, Color(1, 1, 1) if (mine or out) else S.DIM, 40)
				cell.rect_min_size = Vector2(40, 36)
				grid.add_child(cell)
			v.add_child(S.label("Green: yours and drawn. Pink: yours. Gold: drawn.", S.f_small, S.DIM))
		"scratch":
			var grid := GridContainer.new()
			grid.columns = 3
			grid.add_constant_override("hseparation", 6)
			grid.add_constant_override("vseparation", 6)
			grid.size_flags_horizontal = SIZE_SHRINK_CENTER
			v.add_child(grid)
			var mult := float(r.get("mult", 0))
			for c in r.get("cells", []):
				var on = mult > 0 and float(c) == mult
				grid.add_child(_tile("x%s" % _num(c), GOLD if on else Color(0.14, 0.13, 0.18), Color(0.08, 0.08, 0.1) if on else S.TEXT, 72))
		"horses":
			var names: Array = r.get("names", [])
			var order: Array = r.get("order", [])
			for place in order.size():
				var k := int(order[place])
				var yours = k == int(r.get("pick", -1))
				var nm := Globals.s(names[k]) if k < names.size() else "?"
				v.add_child(S.label("%d.  %s%s" % [place + 1, nm, "  (yours)" if yours else ""], S.f_bold if (yours or place == 0) else S.f_regular, GOLD if place == 0 else (S.ACCENT if yours else S.DIM)))
		"rps":
			var l = S.label("%s  vs  %s" % [Globals.s(r.get("pick", "")).to_upper(), Globals.s(r.get("house", "")).to_upper()], _f_big, GOLD)
			l.align = Label.ALIGN_CENTER
			v.add_child(l)
		"highcard":
			v.add_child(_hand_row("You", [r.get("you")]))
			v.add_child(_hand_row("Dealer", [r.get("dealer")]))
	var t = S.label(Globals.s(r.get("text", "")), S.f_regular, S.TEXT, true)
	v.add_child(t)
	v.add_child(S.label(_outcome(pay, stake), S.f_bold, col, true))
	for n in r.get("notes", []):
		v.add_child(S.label(Globals.s(n), S.f_regular, GOLD, true))

static func _outcome(pay: int, stake: int) -> String:
	if pay > stake:
		return "You won %s (%s more than your bet)." % [_chips_text(pay), _chips_text(pay - stake)]
	if pay == stake:
		return "Your %s are back." % _chips_text(stake)
	if pay > 0:
		return "You get %s back of your %s." % [_chips_text(pay), _fmt(stake)]
	return "You lost your %s." % _chips_text(stake)

# a square with a number or a card on it
func _tile(text: String, bg: Color, fg: Color, w: float = 56.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_stylebox_override("panel", OnlineStyle.flat(bg, 8, Color(1, 1, 1, 0.25), 1, 10, 8))
	p.rect_min_size = Vector2(w, w * 1.1)
	var l = S.label(text, _f_card, fg)
	l.align = Label.ALIGN_CENTER
	l.valign = Label.VALIGN_CENTER
	p.add_child(l)
	return p

func _card(c) -> Control:
	if not (c is Dictionary):
		return _tile("?", Color(0.25, 0.2, 0.35), Color(1, 1, 1), 48)
	return _tile("%s%s" % [Globals.s(c.get("r", "")), Globals.s(c.get("s", ""))], Color(0.97, 0.96, 0.94), RED_SUIT if bool(c.get("red", false)) else Color(0.08, 0.08, 0.1), 48)

func _hand_row(title: String, cards: Array, hidden: int = 0) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_constant_override("separation", 6)
	var l = S.label(title, S.f_bold, S.TEXT)
	l.rect_min_size.x = 130
	l.size_flags_vertical = SIZE_SHRINK_CENTER
	h.add_child(l)
	for c in cards:
		h.add_child(_card(c))
	for i in hidden:
		h.add_child(_card(null))
	return h

# a game with steps
func _draw_current():
	var c: Dictionary = _current if _current is Dictionary else {}
	if c.empty():
		_draw_hub()
		return
	var done := bool(c.get("done", false))
	_text(_game_name(Globals.s(c.get("game", ""))), S.ACCENT, S.f_head)
	_text("Bet: %s%s" % [_chips_text(c.get("stake", c.get("bet", 0))), "  (doubled)" if bool(c.get("doubled", false)) else ""], GOLD, S.f_bold)
	match Globals.s(c.get("kind", "")):
		"blackjack":
			_body.add_child(_hand_row("Dealer%s" % (("  (%d)" % int(c.dealer_total)) if c.get("dealer_total") != null else ""), c.get("dealer", []), 1 if bool(c.get("dealer_hidden", false)) else 0))
			_body.add_child(_hand_row("You  (%d)" % int(c.get("player_total", 0)), c.get("player", [])))
			if done:
				_text({"blackjack": "Blackjack!", "bust": "Over 21: bust.", "win": "You beat the dealer.", "push": "Same as the dealer.", "lose": "The dealer wins."}.get(Globals.s(c.get("result", "")), ""), S.TEXT, S.f_bold)
			else:
				var h := _row()
				_btn(h, "Hit", "_step", ["hit"], true)
				_btn(h, "Stand", "_step", ["stand"], true)
				_btn(h, "Double", "_step", ["double"], false, not bool(c.get("can_double", false)))
		"mines":
			var open: Array = c.get("open", [])
			var bombs: Array = c.get("bombs", [])
			_text("%d of the %d tiles %s. Prize now %s, next tile %s." % [int(c.get("mines", 3)), int(c.get("tiles", 20)), "is a mine" if int(c.get("mines", 3)) == 1 else "are mines", _x(c.get("mult", 1)), _x(c.get("next_mult", 1))], S.DIM)
			var grid := GridContainer.new()
			grid.columns = 5
			grid.add_constant_override("hseparation", 6)
			grid.add_constant_override("vseparation", 6)
			_body.add_child(grid)
			for t in int(c.get("tiles", 20)):
				var b := Button.new()
				var opened = open.has(float(t)) or open.has(t)
				var bomb = bombs.has(float(t)) or bombs.has(t)
				var hit = int(c.get("hit", -1)) == t
				b.text = "◆" if opened else ("✸" if bomb else "?")
				S.button(b, opened, true)
				if hit:
					b.add_stylebox_override("disabled", OnlineStyle.flat(LOSE, 4))
				elif opened:
					b.add_stylebox_override("disabled", OnlineStyle.flat(WIN.darkened(0.25), 4))
					b.add_color_override("font_color_disabled", Color(1, 1, 1))
				b.rect_min_size = Vector2(64, 52)
				b.disabled = done or opened
				b.focus_mode = Control.FOCUS_NONE
				b.add_font_override("font", _f_card)
				b.connect("pressed", self, "_step", ["p", t])
				grid.add_child(b)
			if not done:
				_btn(_row(), ("Cash out %s" % _chips_text(c.get("cash_value", 0))) if not open.empty() else "Cancel (bet back)", "_step", ["cash"], not open.empty())
			elif Globals.s(c.get("result", "")) == "boom":
				_text("A mine, after %d safe %s." % [open.size(), "tile" if open.size() == 1 else "tiles"], LOSE, S.f_bold)
		"hilo":
			var seen: Array = c.get("seen", [])
			if not seen.empty():
				_body.add_child(_hand_row("Before", seen))
			_body.add_child(_hand_row("Card", [c.get("card")]))
			_text("Right so far: %d  ·  prize %s" % [int(c.get("steps", 0)), _x(c.get("mult", 1))], S.DIM)
			if not done:
				_text("Is the next card higher or lower? (The same card loses.)", S.TEXT)
				var h := _row()
				_btn(h, ("Higher (%s)" % _x(c.hi_mult)) if float(c.get("hi_mult", 0)) > 0 else "Higher", "_step", ["hi"], true, float(c.get("hi_mult", 0)) <= 0)
				_btn(h, ("Lower (%s)" % _x(c.lo_mult)) if float(c.get("lo_mult", 0)) > 0 else "Lower", "_step", ["lo"], true, float(c.get("lo_mult", 0)) <= 0)
				_btn(h, ("Cash out %s" % _chips_text(c.get("cash_value", 0))) if int(c.get("steps", 0)) > 0 else "Cancel (bet back)", "_step", ["cash"])
			elif Globals.s(c.get("result", "")) == "wrong":
				_text("Wrong.", LOSE, S.f_bold)
		"poker":
			var hand: Array = c.get("hand", [])
			var held: Array = c.get("held", [])
			var h := _row(6)
			for k in hand.size():
				var col := VBoxContainer.new()
				col.add_constant_override("separation", 4)
				h.add_child(col)
				col.add_child(_card(hand[k]))
				if not done:
					var hb := Button.new()
					hb.text = "Held" if (k < held.size() and bool(held[k])) else "Hold"
					S.button(hb, k < held.size() and bool(held[k]), true)
					hb.focus_mode = Control.FOCUS_NONE
					hb.rect_min_size = Vector2(48, 36)
					hb.connect("pressed", self, "_step", ["h", k])
					col.add_child(hb)
			var made := Globals.s(c.get("made", ""))
			if done:
				_text(("%s: x%d." % [made, int(c.get("made_pays", 0))]) if made != "" else "Nothing: a pair of jacks or better is needed.", S.TEXT, S.f_bold)
			else:
				_text(("You have: %s. " % made if made != "" else "") + "Hold the cards you like, then Draw: the others are swapped once.", S.DIM)
				_btn(_row(), "Draw", "_step", ["draw"], true)
		"towers":
			var picks: Array = c.get("picks", [])
			var traps: Array = c.get("traps", [])
			var mults: Array = c.get("mults", [])
			var at := picks.size()
			var floors := int(c.get("floors", 8))
			var doors := int(c.get("doors", 3))
			_text("%d floors, %d doors each, one of them a trap. Floors climbed: %d  ·  prize now %s." % [floors, doors, at, _x(c.get("mult", 1))], S.DIM)
			var grid := GridContainer.new()
			grid.columns = doors + 1
			grid.add_constant_override("hseparation", 6)
			grid.add_constant_override("vseparation", 5)
			_body.add_child(grid)
			for f in range(floors - 1, -1, -1):
				for d in doors:
					var b := Button.new()
					var picked = f < at and int(picks[f]) == d
					var trap = f < traps.size() and int(traps[f]) == d
					var hit = done and Globals.s(c.get("result", "")) == "trap" and f == at and int(c.get("hit", -1)) == d
					b.text = "◆" if picked else ("✸" if trap else ("Door %d" % (d + 1) if (f == at and not done) else ""))
					S.button(b, picked, true)
					if hit:
						b.add_stylebox_override("disabled", OnlineStyle.flat(LOSE, 4))
					elif picked:
						b.add_stylebox_override("disabled", OnlineStyle.flat(WIN.darkened(0.25), 4))
						b.add_color_override("font_color_disabled", Color(1, 1, 1))
					b.rect_min_size = Vector2(96, 38)
					b.disabled = done or f != at
					b.focus_mode = Control.FOCUS_NONE
					if picked or trap:
						b.add_font_override("font", _f_card)
					b.connect("pressed", self, "_step", ["p", d])
					grid.add_child(b)
				var ml = S.label(_x(mults[f]) if f < mults.size() else "", S.f_bold, GOLD if f == at - 1 else S.DIM)
				ml.size_flags_vertical = SIZE_SHRINK_CENTER
				grid.add_child(ml)
			if not done:
				_btn(_row(), ("Cash out %s" % _chips_text(c.get("cash_value", 0))) if at > 0 else "Cancel (bet back)", "_step", ["cash"], at > 0)
			else:
				_text({"trap": "A trap on floor %d." % (at + 1), "top": "The top!", "cashed": "Cashed out at %s." % _x(c.get("mult", 1))}.get(Globals.s(c.get("result", "")), ""), LOSE if Globals.s(c.get("result", "")) == "trap" else S.TEXT, S.f_bold)
		"crash":
			var cv := CrashView.new()
			cv.setup(_f_big, S.f_small, GOLD, WIN, LOSE, S.DIM)
			cv.connect("look", self, "_step", ["look"])
			_body.add_child(cv)
			_crash = cv
			if not done:
				var h := _row()
				cv.cash_button = _btn(h, "Cash out", "_step", ["cash"], true)
				cv.cash_button.rect_min_size = Vector2(240, 48)
				if float(c.get("auto", 0)) > 0:
					var al = S.label("Cashes out by itself at %s" % _x(c.auto), S.f_regular, S.DIM)
					al.size_flags_vertical = SIZE_SHRINK_CENTER
					h.add_child(al)
				_text("The prize doubles every %d seconds. Cash out before it crashes!" % int(float(c.get("double_ms", 4000)) / 1000.0), S.DIM)
			elif Globals.s(c.get("result", "")) == "cashed":
				_text("You cashed out at %s. The rocket went on to %s." % [_x(c.get("out", 1)), _x(c.get("point", 1))], S.TEXT, S.f_bold)
			else:
				_text("The rocket crashed at %s." % _x(c.get("point", 1)), LOSE, S.f_bold)
			cv.sync(c)
	if done:
		var pay := int(c.get("pay", 0))
		var stake := int(c.get("stake", 0))
		_text(_outcome(pay, stake), WIN if pay > stake else (S.DIM if pay == stake else LOSE), S.f_bold)
		for n in c.get("notes", []):
			_text(Globals.s(n), GOLD)
		var h := _row()
		var kind := Globals.s(c.get("kind", ""))
		_btn(h, "Play again (%s)" % _fmt(_state.get("bet", 0)), "_play", [Globals.s(c.get("game", "")), str(int(c.get("mines", 3))) if kind == "mines" else (str(c.get("auto", 0)) if kind == "crash" else "")], true)
		_btn(h, "Change bet", "_pick", [Globals.s(c.get("game", ""))])
		_btn(h, "Games", "_go_hub")
	else:
		_back_row()

func _draw_top():
	var by := Globals.s(_board.get("by", "bal")) if _board is Dictionary else "bal"
	var h := _row()
	for k in [["bal", "Most chips"], ["best", "Biggest win"], ["won", "Most won"], ["level", "Highest level"], ["duels", "Most duels won"]]:
		_btn(h, k[1], "_top", [k[0]], k[0] == by)
	var rows: Array = _board.get("rows", []) if _board is Dictionary else []
	if rows.empty():
		_text("Nobody has played yet.", S.DIM)
	for r in rows:
		if not (r is Dictionary):
			continue
		var row = S.card(_body)
		var pl = S.label("#%d" % int(r.get("place", 0)), S.f_bold, GOLD if int(r.get("place", 0)) <= 3 else S.DIM)
		pl.rect_min_size.x = 44
		row.add_child(pl)
		var nm = S.label(Globals.s(r.get("name", "Player")) + ("  (you)" if bool(r.get("you", false)) else ""), S.f_bold, S.ACCENT if bool(r.get("you", false)) else S.TEXT)
		nm.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(nm)
		var val := _chips_text(r.get("value", 0))
		if by == "level":
			val = "Level %d" % int(r.get("value", 0))
		elif by == "duels":
			val = "%d won" % int(r.get("value", 0))
		row.add_child(S.label(val, S.f_bold, GOLD))
	_back_row()

func _draw_give():
	_text("Give chips", S.ACCENT, S.f_head)
	_text("You have %s. Chips go from your table to theirs (their linked Discord account's). You need %d games played; up to 100,000 a day, and after giving, the broke top-up waits a day." % [_chips_text(_state.get("bal", 0)), int(_state.get("gift_games", 10))], S.DIM)
	var h := _row()
	var who := LineEdit.new()
	who.placeholder_text = "Their player number"
	who.rect_min_size = Vector2(180, 40)
	S.field(who)
	h.add_child(who)
	var amt := LineEdit.new()
	amt.placeholder_text = "How many (or all)"
	amt.rect_min_size = Vector2(160, 40)
	S.field(amt)
	h.add_child(amt)
	_btn(h, "Give", "_give", [who, amt], true)
	_text("A player's number is on their profile and in the Spectate list.", S.DIM)
	_back_row()

func _draw_help():
	_text("How the casino works", S.ACCENT, S.f_head)
	_text(_help, S.TEXT)
	_back_row()

# --- buttons ----------------------------------------------------------------------------

func _go_hub():
	_page = "hub"
	_result = null
	_send("state")
	_render()

func _resume():
	_current = _state.get("current")
	_game = Globals.s(_current.get("game", "")) if _current is Dictionary else ""
	_page = "current"
	_render()

func _pick(game: String):
	_game = game
	_page = "table"
	_result = null
	_render()

func _daily():
	_send("daily")

func _top(by: String):
	_send("top", {"by": by})

func _go_give():
	_page = "give"
	_render()

func _help_page():
	_send("help")

func _bet(what: String):
	_send("bet", {"bet": what})

func _bet_typed(_t = ""):
	if _bet_box != null and is_instance_valid(_bet_box) and _bet_box.text.strip_edges() != "":
		_send("bet", {"bet": _bet_box.text.strip_edges().substr(0, 16)})

func _play(game: String, choice: String):
	_game = game
	var m := {"game": game, "choice": choice}
	if game == "crash":
		m["live"] = true # (the rocket flies; where it cashes out by itself is the choice, 0 for never)
	_send("play", m)

func _number_entered(_t, box: LineEdit):
	_play_number(box)

func _play_number(box: LineEdit):
	var t := box.text.strip_edges()
	if not t.is_valid_integer() or int(t) < 0 or int(t) > 36:
		_error = "A roulette number goes from 0 to 36."
		_render()
		return
	_play("roulette", "n" + t)

func _play_crash(box: LineEdit):
	_play("crash", box.text.strip_edges().replace(",", ".").substr(0, 16))

func _step(action: String, arg = null):
	var m := {"action": action}
	if arg != null:
		m["arg"] = int(arg)
	_send("step", m)

func _give(who: LineEdit, amt: LineEdit):
	var n := who.text.strip_edges().replace("#", "")
	if not n.is_valid_integer():
		_error = "Type their player number (it's on their profile)."
		_render()
		return
	_send("give", {"to": int(n), "amount": amt.text.strip_edges().substr(0, 16)})

# --- the newer pages: profile, achievements, items, bonuses, duels ----------------------------

func _go_page(page: String):
	_page = page
	_poll = 0.0
	if page == "duels":
		_send("duels")
	_render()

func _profile_of(number: String):
	_send("profile", {"to": int(number)} if number.is_valid_integer() else {})

func _profile_typed(_t, box: LineEdit):
	_profile_look(box)

func _profile_look(box: LineEdit):
	var n := box.text.strip_edges().replace("#", "")
	if not n.is_valid_integer():
		_error = "Type their player number (it's on their profile)."
		_render()
		return
	_profile_of(n)

func _draw_profile():
	var p: Dictionary = _profile if _profile is Dictionary else {}
	_text(Globals.s(p.get("name", "Player")), S.ACCENT, S.f_head)
	var lh := _row(10)
	var ll = S.label("Level %d" % int(p.get("level", 0)), S.f_bold, GOLD)
	ll.size_flags_vertical = SIZE_SHRINK_CENTER
	lh.add_child(ll)
	lh.add_child(_bar(float(p.get("level_xp", 0)), float(p.get("level_need", 1)), 220))
	var xl = S.label("%s / %s XP" % [_fmt(p.get("level_xp", 0)), _fmt(p.get("level_need", 0))], S.f_small, S.DIM)
	xl.size_flags_vertical = SIZE_SHRINK_CENTER
	lh.add_child(xl)
	var names := PoolStringArray()
	for b in p.get("badges", []):
		if b is Dictionary:
			names.append(Globals.s(b.get("name", "")))
	if names.size() > 0:
		_text("Badges: " + names.join(", "), GOLD)
	var games := int(p.get("games", 0))
	var wins := int(p.get("wins", 0))
	var wag := float(p.get("wagered", 0))
	var paid := float(p.get("paid", 0))
	var duels: Dictionary = p.get("duels", {}) if p.get("duels") is Dictionary else {}
	var tiles := GridContainer.new()
	tiles.columns = 3
	tiles.add_constant_override("hseparation", 8)
	tiles.add_constant_override("vseparation", 8)
	_body.add_child(tiles)
	S.tile(tiles, _fmt(p.get("bal", 0)), "chips" + (("  ·  #%d" % int(p.place)) if p.get("place") != null else ""))
	S.tile(tiles, _fmt(games), "games played")
	S.tile(tiles, "%d%%" % int(round(100.0 * wins / max(1, games))), "of them won")
	S.tile(tiles, _fmt(p.get("best", 0)), "biggest win")
	S.tile(tiles, "%s%s" % ["+" if paid >= wag else "-", _fmt(abs(paid - wag))], "chips up or down in all")
	S.tile(tiles, "%d  (most %d)" % [int(p.get("streak", 0)), int(p.get("best_streak", 0))], "wins in a row")
	S.tile(tiles, "%d - %d" % [int(duels.get("w", 0)), int(duels.get("l", 0))], "duels won - lost")
	S.tile(tiles, str(int(p.get("daily_streak", 0))), "daily streak")
	S.tile(tiles, "%d / %d" % [int(p.get("achievements", 0)), int(p.get("achievements_all", 0))], "achievements")
	var top: Array = p.get("top", []) if p.get("top") is Array else []
	if not top.empty():
		_text("Most played", S.PINK, S.f_bold)
	for g in top:
		if not (g is Dictionary):
			continue
		var row = S.card(_body)
		var nm = S.label(Globals.s(g.get("name", "")), S.f_bold, S.TEXT)
		nm.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(nm)
		row.add_child(S.label("%s played  ·  %d%% won  ·  best %s" % [_fmt(g.get("n", 0)), int(round(100.0 * float(g.get("w", 0)) / max(1.0, float(g.get("n", 0))))), _fmt(g.get("best", 0))], S.f_regular, S.DIM))
	var h := _row()
	var who := LineEdit.new()
	who.placeholder_text = "A player's number"
	who.rect_min_size = Vector2(180, 40)
	S.field(who)
	who.connect("text_entered", self, "_profile_typed", [who])
	h.add_child(who)
	_btn(h, "Look at their profile", "_profile_look", [who])
	_btn(h, "Mine", "_profile_of", [""])
	_back_row()

func _draw_ach():
	var got := 0
	for a in _ach:
		if a is Dictionary and bool(a.get("done", false)):
			got += 1
	_text("Achievements: %d of %d" % [got, _ach.size()], S.ACCENT, S.f_head)
	_text("Each gives chips once. Some give a badge: up to three show next to your name on Discord's /casino, your profile and the leaderboard.", S.DIM)
	for a in _ach:
		if not (a is Dictionary):
			continue
		var done := bool(a.get("done", false))
		var row = S.card(_body)
		var tick = S.label("◆" if done else "◇", _f_card, WIN if done else S.DIM)
		tick.rect_min_size.x = 28
		row.add_child(tick)
		var v := VBoxContainer.new()
		v.add_constant_override("separation", 0)
		v.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(v)
		v.add_child(S.label(Globals.s(a.get("name", "")), S.f_bold, S.TEXT if done else S.DIM))
		v.add_child(S.label(Globals.s(a.get("how", "")), S.f_small, S.DIM, true))
		var extra := "+%s" % _fmt(a.get("reward", 0))
		if Globals.s(a.get("item", "")) != "":
			extra += ", " + Globals.s(a.item).to_lower()
		var rl = S.label(extra, S.f_bold, GOLD)
		rl.size_flags_vertical = SIZE_SHRINK_CENTER
		row.add_child(rl)
		if bool(a.get("badge", false)):
			if done:
				var b := _btn(row, "Badge shown" if bool(a.get("shown", false)) else "Show badge", "_send", ["badge", {"id": Globals.s(a.get("id", ""))}], bool(a.get("shown", false)))
				b.rect_min_size.y = 34
			else:
				var bl = S.label("badge", S.f_small, S.DIM)
				bl.size_flags_vertical = SIZE_SHRINK_CENTER
				row.add_child(bl)
	_back_row()

func _draw_items():
	_text("Your items", S.ACCENT, S.f_head)
	var held := 0
	for it in _items:
		if not (it is Dictionary) or int(it.get("n", 0)) <= 0:
			continue
		held += 1
		var row = S.card(_body)
		var v := VBoxContainer.new()
		v.add_constant_override("separation", 0)
		v.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(v)
		v.add_child(S.label("%s  x%d" % [Globals.s(it.get("name", "")), int(it.n)], S.f_bold, S.TEXT))
		v.add_child(S.label(Globals.s(it.get("what", "")), S.f_small, S.DIM, true))
		if bool(it.get("use", false)):
			var b := _btn(row, "Open" if Globals.s(it.get("id", "")) == "crate" else "Use", "_send", ["use", {"id": Globals.s(it.get("id", ""))}], true)
			b.rect_min_size.y = 34
		else:
			var al = S.label("used by itself", S.f_small, S.DIM)
			al.size_flags_vertical = SIZE_SHRINK_CENTER
			row.add_child(al)
	if held == 0:
		_text("Nothing yet. Items come from the shop, mystery crates, the weekly bonus, levels and achievements.", S.DIM)
	_text("Shop", S.ACCENT, S.f_head)
	for it in _items:
		if not (it is Dictionary) or int(it.get("price", 0)) <= 0:
			continue
		var row = S.card(_body)
		var v := VBoxContainer.new()
		v.add_constant_override("separation", 0)
		v.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(v)
		v.add_child(S.label(Globals.s(it.get("name", "")), S.f_bold, S.TEXT))
		v.add_child(S.label(Globals.s(it.get("what", "")), S.f_small, S.DIM, true))
		var b := _btn(row, "Buy for %s" % _fmt(it.price), "_send", ["buy", {"id": Globals.s(it.get("id", ""))}], false, int(_state.get("bal", 0)) < int(it.price))
		b.rect_min_size.y = 34
	_back_row()

static func _wait_text(ms: float) -> String:
	var mins := int(max(0.0, ms) / 60000.0)
	if mins >= 1440:
		return "%dd %dh" % [mins / 1440, (mins % 1440) / 60]
	return "%dh %dm" % [mins / 60, mins % 60]

func _draw_bonus():
	_text("Bonuses", S.ACCENT, S.f_head)
	var now := float(_state.get("now", 0))
	var d := _row(10)
	_btn(d, "Collect your daily bonus" if bool(_state.get("daily_ready", false)) else "Daily bonus in %s" % _wait_text(float(_state.get("daily_next", 0)) - now), "_daily", [], bool(_state.get("daily_ready", false)))
	var dl = S.label("500 chips, 50 more for each day of your streak%s" % ((" (%d days now)" % int(_state.streak)) if int(_state.get("streak", 0)) > 1 else ""), S.f_small, S.DIM)
	dl.size_flags_vertical = SIZE_SHRINK_CENTER
	d.add_child(dl)
	var w := _row(10)
	_btn(w, "Collect your weekly bonus" if bool(_state.get("weekly_ready", false)) else "Weekly bonus in %s" % _wait_text(float(_state.get("weekly_next", 0)) - now), "_send", ["weekly"], bool(_state.get("weekly_ready", false)), not bool(_state.get("weekly_ready", false)))
	var wl = S.label("2,500 chips and a mystery crate", S.f_small, S.DIM)
	wl.size_flags_vertical = SIZE_SHRINK_CENTER
	w.add_child(wl)
	var c := _row(10)
	var cb := int(_state.get("cashback", 0))
	var ready := bool(_state.get("cashback_ready", false))
	_btn(c, ("Collect %s cashback" % _chips_text(cb)) if ready else "Cashback", "_send", ["cashback"], ready, not ready)
	var why := "5% of what you've lost since you last took it, once a day"
	if not ready and cb >= int(_state.get("cashback_min", 50)):
		why = "%s waiting: back in %s" % [_chips_text(cb), _wait_text(float(_state.get("cashback_next", 0)) - now)]
	elif not ready:
		why += " (%s so far; it takes %d)" % [_chips_text(cb), int(_state.get("cashback_min", 50))]
	var cl = S.label(why, S.f_small, S.DIM)
	cl.size_flags_vertical = SIZE_SHRINK_CENTER
	c.add_child(cl)
	_text("Levels: every game gives experience (more for bigger bets). Level %d gives %s chips; every 5th level a mystery crate too." % [int(_state.get("level", 0)) + 1, _fmt(200 * (int(_state.get("level", 0)) + 1))], S.DIM)
	_text("Broke? Under 100 chips with nothing on a table, the daily button tops you up to 100, once an hour.", S.DIM)
	_back_row()

func _draw_duels():
	var list: Array = _state.get("duels", []) if _state.get("duels") is Array else []
	_duels_sig = to_json(list)
	_text("Duels", S.ACCENT, S.f_head)
	_text("Challenge a player to a game for a stake each: the winner takes both. They can answer here or on Discord's /casino.", S.DIM)
	for d in list:
		if not (d is Dictionary):
			continue
		var other: Dictionary = d.get("other", {}) if d.get("other") is Dictionary else {}
		var who := Globals.s(other.get("name", "Player"))
		var what := "%s, %s each" % [Globals.s(d.get("game_name", "")), _chips_text(d.get("stake", 0))]
		var mine := bool(d.get("mine", false))
		var st := Globals.s(d.get("state", ""))
		var id := Globals.s(d.get("id", ""))
		var box := PanelContainer.new()
		var won = d.get("won")
		var edge: Color = Color(1, 1, 1, 0.08)
		if st == "done" and won != null:
			edge = WIN if bool(won) else LOSE
		elif st != "done":
			edge = GOLD
		box.add_stylebox_override("panel", OnlineStyle.flat(S.CARD_BG, 6, edge, 1, 14, 10))
		_body.add_child(box)
		var v := VBoxContainer.new()
		v.add_constant_override("separation", 6)
		box.add_child(v)
		var rounds: Array = d.get("rounds", []) if d.get("rounds") is Array else []
		if st == "open":
			v.add_child(S.label(("You challenged %s: %s. Waiting for their answer." if mine else "%s challenges you: %s.") % [who, what], S.f_bold, S.TEXT, true))
			var h := HBoxContainer.new()
			h.add_constant_override("separation", 6)
			v.add_child(h)
			if mine:
				_btn(h, "Cancel", "_send", ["duel_answer", {"id": id, "yes": false}])
			else:
				_btn(h, "Accept", "_send", ["duel_answer", {"id": id, "yes": true}], true)
				_btn(h, "Decline", "_send", ["duel_answer", {"id": id, "yes": false}])
		elif st == "rps":
			v.add_child(S.label("Rock paper scissors against %s, %s each." % [who, _chips_text(d.get("stake", 0))], S.f_bold, S.TEXT, true))
			for k in rounds.size():
				v.add_child(S.label("Round %d: %s against %s: the same." % [k + 1, Globals.s(rounds[k].get("you", "")), Globals.s(rounds[k].get("them", ""))], S.f_regular, S.DIM))
			if bool(d.get("picked", false)):
				v.add_child(S.label("You've picked. Waiting for %s." % who, S.f_regular, S.DIM))
			else:
				var h := HBoxContainer.new()
				h.add_constant_override("separation", 6)
				v.add_child(h)
				for r in ["rock", "paper", "scissors"]:
					_btn(h, r.capitalize(), "_send", ["duel_pick", {"id": id, "pick": r}], true)
		else:
			var head := "%s against %s" % [what, who]
			if won != null:
				head = ("You won %s against %s (%s)." if bool(won) else "You lost %s to %s (%s).") % [_chips_text(d.get("stake", 0)), who, Globals.s(d.get("game_name", ""))]
			v.add_child(S.label(head, S.f_bold, edge if won != null else S.TEXT, true))
			for r in rounds:
				if r is Dictionary:
					v.add_child(S.label("You: %s   ·   %s: %s" % [Globals.s(r.get("you", "")), who, Globals.s(r.get("them", ""))], S.f_regular, S.TEXT, true))
			if Globals.s(d.get("note", "")) != "":
				v.add_child(S.label(Globals.s(d.note), S.f_regular, S.DIM, true))
	_text("A new challenge", S.PINK, S.f_bold)
	var b := _row(6)
	var bl = S.label("Stake: %s each" % _chips_text(_state.get("bet", 0)), S.f_bold, GOLD)
	bl.size_flags_vertical = SIZE_SHRINK_CENTER
	b.add_child(bl)
	_btn(b, "½", "_bet", ["half"])
	_btn(b, "×2", "_bet", ["dbl"])
	_bet_box = LineEdit.new()
	_bet_box.placeholder_text = "Stake"
	_bet_box.rect_min_size = Vector2(90, 40)
	S.field(_bet_box)
	_bet_box.connect("text_entered", self, "_bet_typed")
	b.add_child(_bet_box)
	_btn(b, "Set", "_bet_typed", [""])
	var h := _row()
	var who_box := LineEdit.new()
	who_box.placeholder_text = "Their player number"
	who_box.rect_min_size = Vector2(180, 40)
	S.field(who_box)
	h.add_child(who_box)
	var gl = S.label("then the game:", S.f_regular, S.DIM)
	gl.size_flags_vertical = SIZE_SHRINK_CENTER
	h.add_child(gl)
	var gh := _row()
	for g in _state.get("duel_games", []):
		if g is Dictionary:
			var gb := _btn(gh, Globals.s(g.get("name", "")), "_duel", [who_box, Globals.s(g.get("id", ""))], true)
			gb.hint_tooltip = Globals.s(g.get("what", ""))
	_text("A player's number is on their profile and in the Spectate list. You need %d games played to challenge." % int(_state.get("gift_games", 10)), S.DIM)
	_back_row()

func _duel(who: LineEdit, game: String):
	var n := who.text.strip_edges().replace("#", "")
	if not n.is_valid_integer():
		_error = "Type their player number (it's on their profile)."
		_render()
		return
	_send("duel", {"to": int(n), "game": game})

# --- crash: the rocket, flying -----------------------------------------------------------------
# The server says when it took off (by its own clock) and what time it is there;
# the picture climbs from that by itself, and asks the server how it is going a
# few times a second (where it crashes is only told once it has). What Cash out
# pays is what the server's clock says, never less than what is shown here.
class CrashView extends Control:
	signal look
	var game_id := ""
	var cash_button: Button = null
	var _c := {}
	var _done := false
	var _have := false
	var _offset := 0.0 # the server's clock minus this device's, in ms
	var _ended := 0 # when it was over, on this device's clock
	var _ask := 0.0
	var _big: Font
	var _small: Font
	var _gold := Color(1, 0.8, 0.3)
	var _good := Color(0.3, 0.8, 0.5)
	var _bad := Color(0.9, 0.3, 0.3)
	var _dim := Color(0.6, 0.6, 0.7)
	var _stars := []

	func setup(big: Font, small: Font, gold: Color, good: Color, bad: Color, dim: Color):
		_big = big
		_small = small
		_gold = gold
		_good = good
		_bad = bad
		_dim = dim
		rect_min_size = Vector2(0, 250)
		size_flags_horizontal = SIZE_EXPAND_FILL
		rect_clip_content = true
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		for i in 46:
			_stars.append(Vector3(rng.randf(), rng.randf(), rng.randf_range(0.3, 1.0)))

	func sync(c: Dictionary):
		_c = c
		game_id = str(c.get("id", ""))
		var was := _done
		_done = bool(c.get("done", false))
		if not _done:
			# (an answer that took long makes the server's clock look older: the newest seen is the truest)
			var o: float = float(c.get("now", 0)) - float(OS.get_ticks_msec())
			_offset = o if not _have else max(_offset, o)
			_have = true
		elif not was:
			_ended = OS.get_ticks_msec()
		update()

	func _elapsed() -> float:
		return max(0.0, float(OS.get_ticks_msec()) + _offset - float(_c.get("at", 0)))

	# how far it has got, as shown
	func _mult() -> float:
		var dm: float = max(500.0, float(_c.get("double_ms", 4000)))
		if _done:
			return float(_c.get("out", 1)) if str(_c.get("result", "")) == "cashed" else float(_c.get("point", 1))
		var m: float = pow(2.0, _elapsed() / dm)
		var auto := float(_c.get("auto", 0))
		return min(m, auto) if auto > 0 else m

	func _process(delta: float):
		if not is_visible_in_tree():
			return
		update()
		if _done:
			return
		if cash_button != null and is_instance_valid(cash_button):
			cash_button.text = "Cash out %s" % Globals.comma_sep(int(floor(float(_c.get("bet", 0)) * floor(_mult() * 100.0) / 100.0)))
		_ask += delta
		if _ask >= 0.35:
			_ask = 0.0
			emit_signal("look")

	func _draw():
		var w := rect_size.x
		var h := rect_size.y
		var pad := 26.0
		draw_rect(Rect2(Vector2(), rect_size), Color(0.035, 0.03, 0.07), true)
		var dm: float = max(500.0, float(_c.get("double_ms", 4000)))
		var cashed := _done and str(_c.get("result", "")) == "cashed"
		var crashed := _done and not cashed
		var m: float = _mult()
		# (the line goes on to where it crashed once that is known)
		var tip_m: float = float(_c.get("point", m)) if _done else m
		var t_now: float = dm * log(max(1.0, tip_m)) / log(2.0)
		var span: float = max(6000.0, t_now * 1.18)
		var top: float = max(2.0, tip_m * 1.22)
		# stars drifting by
		for s in _stars:
			var sx: float = fposmod(s.x * w - t_now * 0.012 * s.z, w)
			var sy: float = fposmod(s.y * h + t_now * 0.006 * s.z, h)
			draw_rect(Rect2(sx, sy, 2, 2), Color(1, 1, 1, 0.12 + 0.3 * s.z), true)
		# lines at x2, x4, x8...
		var mark := 2.0
		while mark < top and mark < 20000.0:
			if (top - 1.0) / (mark - 1.0) < 9.0:
				var gy: float = h - pad - (mark - 1.0) / (top - 1.0) * (h - pad * 2.0)
				draw_line(Vector2(pad, gy), Vector2(w - pad, gy), Color(1, 1, 1, 0.07), 1.0)
				if _small != null:
					draw_string(_small, Vector2(4, gy + 4), "x%d" % int(mark), Color(1, 1, 1, 0.3))
			mark *= 2.0
		# the climb
		var pts := PoolVector2Array()
		var steps := 48
		for i in steps + 1:
			var t: float = t_now * float(i) / float(steps)
			var mm: float = pow(2.0, t / dm)
			pts.append(Vector2(pad + t / span * (w - pad * 2.0), h - pad - (mm - 1.0) / (top - 1.0) * (h - pad * 2.0)))
		var col: Color = _bad if crashed else (_good if cashed else _gold)
		var under := PoolVector2Array(pts)
		under.append(Vector2(pts[pts.size() - 1].x, h - pad))
		under.append(Vector2(pad, h - pad))
		if pts[pts.size() - 1].x - pad > 2.0:
			draw_colored_polygon(under, Color(col.r, col.g, col.b, 0.1))
		draw_polyline(pts, Color(col.r, col.g, col.b, 0.5 if cashed else 1.0), 3.0, true)
		var tip: Vector2 = pts[pts.size() - 1]
		var before: Vector2 = pts[pts.size() - 2]
		var dir: Vector2 = (tip - before).normalized() if tip.distance_to(before) > 0.01 else Vector2(1, -0.3).normalized()
		if cashed:
			# where you got out
			var t_out: float = dm * log(max(1.0, float(_c.get("out", 1)))) / log(2.0)
			var op := Vector2(pad + t_out / span * (w - pad * 2.0), h - pad - (float(_c.get("out", 1)) - 1.0) / (top - 1.0) * (h - pad * 2.0))
			draw_circle(op, 7.0, _good)
			draw_circle(op, 3.0, Color(1, 1, 1))
		var age: float = float(OS.get_ticks_msec() - _ended) / 1000.0
		if _done:
			# the crash: a burst where it came down
			var k: float = clamp(age / 0.7, 0.0, 1.0)
			for i in 14:
				var a: float = TAU * float(i) / 14.0 + 0.3
				var r0: float = 6.0 + 30.0 * k
				var r1: float = r0 + 16.0 * (1.0 - k) + 6.0
				draw_line(tip + Vector2(cos(a), sin(a)) * r0, tip + Vector2(cos(a), sin(a)) * r1, Color(_bad.r, _bad.g * (1.0 + 0.6 * (1.0 - k)), _bad.b, 1.0 - k * 0.75), 2.5)
			draw_circle(tip, 5.0 + 9.0 * (1.0 - k), Color(1, 0.75, 0.35, 0.9 * (1.0 - k) + 0.1))
		else:
			# the rocket, nose along the line, its flame flickering
			draw_set_transform(tip, dir.angle(), Vector2.ONE)
			var fl: float = 12.0 + 7.0 * abs(sin(float(OS.get_ticks_msec()) * 0.03))
			draw_colored_polygon(PoolVector2Array([Vector2(-9, -4), Vector2(-9 - fl, 0), Vector2(-9, 4)]), Color(1, 0.6, 0.2, 0.9))
			draw_colored_polygon(PoolVector2Array([Vector2(-9, -2.2), Vector2(-9 - fl * 0.55, 0), Vector2(-9, 2.2)]), Color(1, 0.95, 0.6))
			draw_colored_polygon(PoolVector2Array([Vector2(16, 0), Vector2(4, -6), Vector2(-10, -6), Vector2(-10, 6), Vector2(4, 6)]), Color(0.93, 0.93, 0.97))
			draw_colored_polygon(PoolVector2Array([Vector2(-4, -6), Vector2(-12, -12), Vector2(-10, -6)]), _bad)
			draw_colored_polygon(PoolVector2Array([Vector2(-4, 6), Vector2(-12, 12), Vector2(-10, 6)]), _bad)
			draw_circle(Vector2(5, 0), 2.6, Color(0.3, 0.6, 0.95))
			draw_set_transform(Vector2(), 0.0, Vector2.ONE)
		# the number
		if _big != null:
			var txt: String = "x%.2f" % (floor(m * 100.0 + 0.000001) / 100.0)
			var size: Vector2 = _big.get_string_size(txt)
			draw_string(_big, Vector2((w - size.x) / 2.0, 20.0 + size.y * 0.75), txt, col if _done else Color(1, 1, 1))
			if _small != null and _done:
				var sub: String = "Cashed out" if cashed else "Crashed"
				var ss: Vector2 = _small.get_string_size(sub)
				draw_string(_small, Vector2((w - ss.x) / 2.0, 26.0 + size.y * 0.75 + ss.y), sub, col)

# --- plinko: the ball's way down ---------------------------------------------------------------
class PlinkoView extends Control:
	var _path := []
	var _slots := []
	var _slot := 0
	var _small: Font
	var _gold := Color(1, 0.8, 0.3)
	var _dim := Color(0.6, 0.6, 0.7)
	var _start := 0

	func setup(r: Dictionary, small: Font, gold: Color, dim: Color):
		_path = r.get("path", []) if r.get("path") is Array else []
		_slots = r.get("slots", []) if r.get("slots") is Array else []
		_slot = int(r.get("slot", 0))
		_small = small
		_gold = gold
		_dim = dim
		_start = OS.get_ticks_msec()
		rect_min_size = Vector2(0, 230)
		size_flags_horizontal = SIZE_EXPAND_FILL

	func _process(_d):
		if is_visible_in_tree() and OS.get_ticks_msec() - _start < 2500:
			update()

	# the ball after `k` pegs (k may be between two pegs)
	func _ball(k: float, cx: float, dx: float, dy: float) -> Vector2:
		var rows := _path.size()
		var i: int = int(clamp(floor(k), 0, rows))
		var right := 0.0
		for j in i:
			right += float(_path[j])
		var a: Vector2 = Vector2(cx + (right - float(i) / 2.0) * dx, 14.0 + float(i) * dy)
		if i >= rows:
			return a
		var b: Vector2 = Vector2(cx + (right + float(_path[i]) - float(i + 1) / 2.0) * dx, 14.0 + float(i + 1) * dy)
		var f: float = k - float(i)
		# (a little hop off each peg)
		return a.linear_interpolate(b, f) - Vector2(0, sin(f * PI) * dy * 0.25)

	func _draw():
		var rows := _path.size()
		if rows == 0 or _slots.empty():
			return
		var w := rect_size.x
		var dx: float = min(46.0, (w - 20.0) / float(_slots.size()))
		var dy := 20.0
		var cx := w / 2.0
		for k in rows:
			for j in k + 2:
				draw_circle(Vector2(cx + (float(j) - float(k + 1) / 2.0) * dx, 14.0 + float(k) * dy + dy * 0.5), 2.5, Color(1, 1, 1, 0.35))
		var t: float = clamp(float(OS.get_ticks_msec() - _start) / 1400.0, 0.0, 1.0)
		var landed: bool = t >= 1.0
		var by: float = 14.0 + float(rows) * dy + 14.0
		for k in _slots.size():
			var x: float = cx + (float(k) - float(_slots.size() - 1) / 2.0) * dx
			var on = landed and k == _slot
			draw_rect(Rect2(x - dx / 2.0 + 2.0, by, dx - 4.0, 26.0), _gold if on else Color(1, 1, 1, 0.07), true)
			if _small != null:
				var txt: String = "x%s" % (str(int(_slots[k])) if float(_slots[k]) == floor(float(_slots[k])) else str(_slots[k]))
				var ts: Vector2 = _small.get_string_size(txt)
				draw_string(_small, Vector2(x - ts.x / 2.0, by + 18.0), txt, Color(0.08, 0.08, 0.1) if on else _dim)
		draw_circle(_ball(t * float(rows), cx, dx, dy), 7.0, Color(0.9, 0.25, 0.3))
