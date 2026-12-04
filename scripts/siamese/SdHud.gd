extends Control

# Siamese Dungeon: what is drawn over the 3D picture. The crosshair, health
# and bullets, the keis you hold, which stage it is and what is left of it, a
# boss's health, the lines the face says (typed out, a click for the next),
# the touch buttons on a phone, and the pause window.

const Siamese = preload("res://scripts/siamese/Siamese.gd")

var game
var k := 1.0 # the screen's height / 720
var fade := 0.0
var stick := Vector2()
var stick_at := Vector2()
var safe := [0.0, 0.0, 0.0, 0.0] # phones: what the notch / rounded corners / home bar take, left top right bottom (in the HUD's own units)

var _hit_t := 0.0
var _banner := ["", "", 0.0, 1.0]
var _lines := []
var _line_i := 0
var _typed := 0.0
var _done = null
var _hurts := []
var _flash := Color(1, 1, 1, 0)
var _pause: Control = null
var _sens: HSlider = null
var _back_btn: Button = null
var _coin_pop := [0, 0.0] # the coins just earned, and how long they are still shown
var _shard_pop := [0, 0.0] # (the same for Savvys Shards)
const SHARD_TABS := ["sgun", "abil", "savatar", "god"]
const SHARD_COL := Color("7af0ff")
var _shop: Control = null
var _shop_tab := "gun"
var _shop_kind := "shop"
var _shop_scroll: ScrollContainer = null
var _shop_sel := ""
var _shop_rows := {}
var _shop_box: VBoxContainer = null
var _shop_info: Label = null
var _shop_act: Button = null
var _shop_coins: Label = null
var _shop_tabs := {}

func _ready():
	anchor_right = 1.0
	anchor_bottom = 1.0
	mouse_filter = MOUSE_FILTER_IGNORE

func talking() -> bool:
	return _line_i < _lines.size()

# lines: what the face says, one box each. done: [object, "method"] called after the last
func say(lines: Array, done = null):
	_lines = lines
	_line_i = 0
	_typed = 0.0
	_done = done
	if game.headless:
		# (nobody reads it)
		_lines = []
		_finish()

func _finish():
	var d = _done
	_done = null
	if d != null and is_instance_valid(d[0]):
		d[0].call(d[1])

func next_line():
	if not talking():
		return
	if _typed < _lines[_line_i].length():
		_typed = 9999.0
		return
	_line_i += 1
	_typed = 0.0
	if not talking():
		_lines = []
		_line_i = 0
		_finish()

func banner(text: String, sub: String = "", secs: float = 2.5):
	_banner = [text, sub, secs, secs]

func hitmark():
	_hit_t = 0.14

func hurt_from(from: Vector3):
	if from != Vector3():
		_hurts.append([from, 1.0])
		if _hurts.size() > 6:
			_hurts.pop_front()

func flash(col: Color):
	_flash = col

func shard_pop(n: int):
	_shard_pop = [n + (int(_shard_pop[0]) if _shard_pop[1] > 0.0 else 0), 2.0]

func coin_pop(n: int):
	_coin_pop = [n + (int(_coin_pop[0]) if _coin_pop[1] > 0.0 else 0), 1.6]

func _process(delta: float):
	k = max(0.3, rect_size.y / 720.0)
	if game.touch_mode:
		_safe_area()
	_hit_t = max(0.0, _hit_t - delta)
	_banner[2] = max(0.0, _banner[2] - delta)
	_flash.a = max(0.0, _flash.a - delta * 1.6)
	_coin_pop[1] = max(0.0, _coin_pop[1] - delta)
	_shard_pop[1] = max(0.0, _shard_pop[1] - delta)
	for h in _hurts:
		h[1] -= delta * 0.9
	while not _hurts.empty() and _hurts[0][1] <= 0.0:
		_hurts.pop_front()
	if talking() and not game.paused:
		var before := int(_typed)
		_typed += delta * 46.0
		if int(_typed) / 3 != before / 3 and _typed < _lines[_line_i].length():
			game.sfx("blip", -9.0, rand_range(0.8, 1.25))

# the part of a phone's screen nothing covers, in the HUD's units (the screen's
# pixels are scaled to the menu's size on phones: Savia.apply_mobile_layout)
func _safe_area():
	var win := OS.window_size
	var sa := OS.get_window_safe_area()
	if win.x < 1.0 or win.y < 1.0 or sa.size.x < 1.0 or sa.size.y < 1.0:
		safe = [0.0, 0.0, 0.0, 0.0]
		return
	var sx := rect_size.x / win.x
	var sy := rect_size.y / win.y
	safe = [max(0.0, sa.position.x) * sx, max(0.0, sa.position.y) * sy, max(0.0, win.x - sa.end.x) * sx, max(0.0, win.y - sa.end.y) * sy]

# "click" as it is said on this device
func click_word() -> String:
	if game.vr != null:
		return "trigger"
	return "tap" if game.touch_mode else "click"

func _f(size: float, heavy: bool = false) -> Font:
	return game.art.font(int(max(8.0, size * k)), heavy)

func _text(f: Font, pos: Vector2, s: String, col: Color, align: int = 0):
	var w := f.get_string_size(s).x
	if align == 1:
		pos.x -= w * 0.5
	elif align == 2:
		pos.x -= w
	draw_string(f, pos + Vector2(1.5, 2.0) * k, s, Color(0, 0, 0, 0.7 * col.a))
	draw_string(f, pos, s, col)

func _bar(r: Rect2, frac: float, col: Color, back: Color = Color(0, 0, 0, 0.55)):
	draw_rect(r.grow(2.0 * k), back)
	draw_rect(Rect2(r.position, Vector2(r.size.x * clamp(frac, 0.0, 1.0), r.size.y)), col)

func _wrap(f: Font, s: String, width: float) -> Array:
	var out := []
	var line := ""
	for w in s.split(" "):
		var t: String = w if line == "" else line + " " + w
		if f.get_string_size(t).x > width and line != "":
			out.append(line)
			line = w
		else:
			line = t
	if line != "":
		out.append(line)
	return out

func _draw():
	var g = game
	if g == null or g.scene == null:
		return
	var W := rect_size.x
	var H := rect_size.y
	var c := Vector2(W, H) * 0.5
	# hurt: red at the edges, and where it came from
	if g.hurt_flash > 0.0:
		var a: float = g.hurt_flash * 0.45
		var e := 90.0 * k
		draw_rect(Rect2(0, 0, W, e), Color(0.9, 0.05, 0.05, a * 0.6))
		draw_rect(Rect2(0, H - e, W, e), Color(0.9, 0.05, 0.05, a * 0.6))
		draw_rect(Rect2(0, 0, e, H), Color(0.9, 0.05, 0.05, a * 0.6))
		draw_rect(Rect2(W - e, 0, e, H), Color(0.9, 0.05, 0.05, a * 0.6))
		draw_rect(Rect2(0, 0, W, H), Color(0.8, 0.0, 0.0, a * 0.25))
	var fw: Vector3 = g.forward()
	var rt := Vector3(cos(g.yaw), 0, -sin(g.yaw))
	for h in _hurts:
		var d: Vector3 = h[0] - g.ppos
		var rel := atan2(d.dot(rt), d.dot(fw))
		var at := c + Vector2(sin(rel), -cos(rel)) * 110.0 * k
		var n := Vector2(sin(rel), -cos(rel))
		var s := Vector2(-n.y, n.x)
		draw_colored_polygon(PoolVector2Array([at + n * 16.0 * k, at - n * 4.0 * k + s * 14.0 * k, at - n * 4.0 * k - s * 14.0 * k]), Color(1, 0.15, 0.1, min(1.0, h[1] * 1.5)))
	if not g.alive:
		draw_rect(Rect2(0, 0, W, H), Color(0.4, 0, 0, min(0.55, g.dead_t * 0.4)))

	var info: Dictionary = g.scene.hud_info()
	# the crosshair
	if g.alive and not talking() and not g.shop_on and g.vr == null:
		var col := Color(1, 1, 1, 0.9)
		var gap: float = (6.0 + g.recoil * 7.0) * k
		var l := 8.0 * k
		var w := max(1.5, 2.0 * k)
		draw_line(c + Vector2(gap, 0), c + Vector2(gap + l, 0), col, w)
		draw_line(c - Vector2(gap, 0), c - Vector2(gap + l, 0), col, w)
		draw_line(c + Vector2(0, gap), c + Vector2(0, gap + l), col, w)
		draw_line(c - Vector2(0, gap), c - Vector2(0, gap + l), col, w)
		draw_rect(Rect2(c - Vector2(w, w) * 0.5, Vector2(w, w)), col)
		if _hit_t > 0.0:
			var hc := Color(1.0, 0.3, 0.2, _hit_t / 0.14)
			for sgn in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
				draw_line(c + sgn * 7.0 * k, c + sgn * 15.0 * k, hc, w * 1.3)

	# health, bullets
	var f_num := _f(30, true)
	var f_small := _f(15)
	var sl: float = safe[0]
	var st: float = safe[1]
	var sr: float = safe[2]
	var sb: float = safe[3]
	var hx := 28.0 * k + sl
	var hy := H - 44.0 * k - sb
	_bar(Rect2(hx, hy, 260.0 * k, 16.0 * k), g.hp / g.max_hp, Color("ff4a4a") if g.hp / g.max_hp > 0.3 else Color("ff9a2a"))
	_text(f_num, Vector2(hx, hy - 10.0 * k), str(int(ceil(g.hp))), Color(1, 1, 1))
	_text(f_small, Vector2(hx + 92.0 * k, hy - 12.0 * k), "HEALTH", Color(1, 1, 1, 0.6))
	var bx := W - 28.0 * k - sr
	if g.touch_mode:
		bx = W * 0.5 + 200.0 * k
	if g.reload_t > 0.0:
		_text(f_small, Vector2(bx, hy - 12.0 * k), "RELOADING", Color("ffd23c"), 2)
		_bar(Rect2(bx - 160.0 * k, hy, 160.0 * k, 16.0 * k), 1.0 - g.reload_t / float(g.gun.reload), Color("ffd23c"))
	else:
		_text(f_num, Vector2(bx, hy + 16.0 * k), "%d / %d" % [g.ammo, int(g.gun.mag)], Color(1, 1, 1), 2)
		_text(f_small, Vector2(bx, hy - 14.0 * k), String(g.gun.name), Color(1, 1, 1, 0.6), 2)
	var by := hy - 46.0 * k
	for b in [["RAPID FIRE", g.rapid_t, Color("ffd23c")], ["DOUBLE DAMAGE", g.double_t, Color("ff5a4a")], ["SHIELD", g.shield_t, Color("5ad0ff")]]:
		if b[1] > 0.0:
			_text(f_small, Vector2(hx, by), "%s  %d" % [b[0], int(ceil(b[1]))], b[2])
			by -= 20.0 * k

	# Jarvis coins (and what was just earned), who else is here
	var cx := (96.0 if g.touch_mode else 22.0) * k + sl
	var cs := 34.0 * k
	if g.art.coin != null:
		draw_texture_rect(g.art.coin, Rect2(cx, 12.0 * k + st, cs, cs), false)
	var f_coin := _f(24, true)
	var coins := _commas(int(g.data.coins))
	_text(f_coin, Vector2(cx + cs + 8.0 * k, 38.0 * k + st), coins, Color("ffd23c"))
	if _coin_pop[1] > 0.0:
		_text(_f(18, true), Vector2(cx + cs + 18.0 * k + f_coin.get_string_size(coins).x, 36.0 * k + st - (1.6 - _coin_pop[1]) * 6.0 * k), "+%d" % int(_coin_pop[0]), Color(1.0, 0.95, 0.6, min(1.0, _coin_pop[1] * 2.0)))
	var wy := 66.0
	if bool(g.data.get("rocket", false)) or int(g.data.get("shards", 0)) > 0:
		# Savvys Shards: a small cyan diamond and the count
		var sc := Vector2(cx + cs * 0.5, 62.0 * k + st)
		var shr := cs * 0.36
		draw_colored_polygon(PoolVector2Array([sc + Vector2(0, -shr * 1.3), sc + Vector2(shr, 0), sc + Vector2(0, shr * 1.3), sc + Vector2(-shr, 0)]), SHARD_COL)
		draw_colored_polygon(PoolVector2Array([sc + Vector2(0, -shr * 1.3), sc + Vector2(shr * 0.45, 0), sc + Vector2(0, shr * 1.3), sc + Vector2(-shr * 0.2, 0)]), Color("6a2aff"))
		var shards := _commas(int(g.data.shards))
		var f_sh := _f(19, true)
		_text(f_sh, Vector2(cx + cs + 8.0 * k, 69.0 * k + st), shards, SHARD_COL)
		if _shard_pop[1] > 0.0:
			_text(_f(16, true), Vector2(cx + cs + 16.0 * k + f_sh.get_string_size(shards).x, 68.0 * k + st - (2.0 - _shard_pop[1]) * 6.0 * k), "+%d shards" % int(_shard_pop[0]), Color(0.7, 1.0, 1.0, min(1.0, _shard_pop[1] * 2.0)))
		wy = 94.0
	if g.net != null:
		var who: String = g.net.status()
		if who != "":
			_text(f_small, Vector2(cx, wy * k + st), who, Color(1, 1, 1, 0.6))

	# the keis
	var ks := 46.0 * k
	for i in 5:
		var tex = g.art.keis[i] if i < g.art.keis.size() else null
		if tex == null:
			continue
		var r := Rect2(W - (5 - i) * (ks * 0.72) - 22.0 * k - sr, 12.0 * k + st, ks, ks)
		draw_texture_rect(tex, r, false, Color(1, 1, 1, 1) if g.data.keis[i] else Color(0, 0, 0, 0.5))

	# where we are and what is left
	var title: String = info.get("title", "")
	if title != "":
		_text(_f(17, true), Vector2(c.x, 30.0 * k), title, Color(1, 1, 1, 0.85), 1)
	var line: String = info.get("line", "")
	if line != "":
		_text(_f(15), Vector2(c.x, 52.0 * k), line, Color(1, 1, 1, 0.7), 1)
	var boss = info.get("boss")
	if boss != null:
		var bw := min(W * 0.6, 640.0 * k)
		_bar(Rect2(c.x - bw * 0.5, 84.0 * k, bw, 14.0 * k), boss[1], Color("d02a2a"))
		_text(_f(20, true), Vector2(c.x, 78.0 * k), boss[0], Color("ffd9d0"), 1)
	var warn: String = info.get("warn", "")
	if warn != "":
		var wa: float = 0.55 + 0.45 * sin(OS.get_ticks_msec() * 0.012)
		_text(_f(22, true), Vector2(c.x, H * 0.24), warn, Color(1.0, 0.75, 0.2, wa), 1)

	# big words
	if _banner[2] > 0.0:
		var ba: float = clamp(min(_banner[2] * 2.0, (_banner[3] - _banner[2]) * 4.0), 0.0, 1.0)
		_text(_f(56, true), Vector2(c.x, H * 0.36), _banner[0], Color(1, 1, 1, ba), 1)
		if _banner[1] != "":
			_text(_f(20), Vector2(c.x, H * 0.36 + 34.0 * k), _banner[1], Color(1, 0.9, 0.7, ba), 1)

	# a hint
	var pr: String = g.scene.prompt()
	if pr != "" and not talking() and g.alive and not g.shop_on:
		if pr.begins_with("click:"):
			pr = ("tap USE:" if g.touch_mode else click_word() + ":") + pr.substr(6)
		_text(_f(18), Vector2(c.x, H - 120.0 * k - sb), pr, Color(1, 1, 1, 0.9), 1)

	if g.touch_mode and not g.paused and not g.shop_on:
		_draw_touch(W, H)

	# what the face says
	if talking():
		var bwid := min(W - 40.0 * k, 820.0 * k)
		var bh := 150.0 * k
		var box := Rect2(c.x - bwid * 0.5, H - bh - 26.0 * k - sb, bwid, bh)
		draw_rect(box, Color(0.04, 0.03, 0.06, 0.9))
		draw_rect(box, Color("ffd23c"), false, max(1.0, 2.0 * k))
		var fs := 112.0 * k
		draw_texture_rect(g.art.face, Rect2(box.position + Vector2(16.0 * k, (bh - fs) * 0.5), Vector2(fs, fs)), false)
		var tx := box.position.x + fs + 34.0 * k
		_text(_f(17, true), Vector2(tx, box.position.y + 30.0 * k), "SIAMESE", Color("ffd23c"))
		var ft := _f(19)
		var shown: String = _lines[_line_i].substr(0, int(_typed))
		var yy := box.position.y + 60.0 * k
		for ln in _wrap(ft, shown, box.end.x - tx - 18.0 * k):
			_text(ft, Vector2(tx, yy), ln, Color(1, 1, 1))
			yy += 25.0 * k
		if _typed >= _lines[_line_i].length():
			_text(_f(13), Vector2(box.end.x - 14.0 * k, box.end.y - 12.0 * k), click_word(), Color(1, 1, 1, 0.45 + 0.3 * sin(OS.get_ticks_msec() * 0.006)), 2)

	if _flash.a > 0.0:
		draw_rect(Rect2(0, 0, W, H), _flash)
	if fade > 0.0:
		draw_rect(Rect2(0, 0, W, H), Color(0, 0, 0, fade))

# --- touch ------------------------------------------------------------------------

func _buttons(W: float, H: float) -> Array:
	var R: float = W - safe[2]
	var B: float = H - safe[3]
	return [
		["fire", Vector2(R - 128.0 * k, B - 158.0 * k), 70.0 * k, "FIRE"],
		["jump", Vector2(R - 285.0 * k, B - 90.0 * k), 50.0 * k, "JUMP"],
		["use", Vector2(R - 272.0 * k, B - 228.0 * k), 44.0 * k, "USE"],
		["reload", Vector2(R - 116.0 * k, B - 304.0 * k), 40.0 * k, "R"],
		["gun", Vector2(R - 214.0 * k, B - 340.0 * k), 38.0 * k, "GUN"],
		["cam", Vector2(R - 330.0 * k, B - 330.0 * k), 32.0 * k, "CAM"],
		["pause", Vector2(safe[0] + 48.0 * k, safe[1] + 48.0 * k), 32.0 * k, "II"]]

func touch_role(pos: Vector2) -> String:
	for b in _buttons(rect_size.x, rect_size.y):
		if pos.distance_to(b[1]) < b[2] * 1.15:
			return b[0]
	if pos.x < rect_size.x * 0.42:
		stick_at = pos
		return "stick"
	return "look"

func _draw_touch(W: float, H: float):
	var f := _f(15, true)
	for b in _buttons(W, H):
		draw_circle(b[1], b[2], Color(1, 1, 1, 0.1))
		draw_arc(b[1], b[2], 0, TAU, 40, Color(1, 1, 1, 0.45), max(1.0, 2.0 * k))
		_text(f, b[1] + Vector2(0, 6.0 * k), b[3], Color(1, 1, 1, 0.7), 1)
	var at := stick_at if stick != Vector2() else Vector2(safe[0] + 160.0 * k, H - safe[3] - 160.0 * k)
	draw_arc(at, 70.0 * k, 0, TAU, 40, Color(1, 1, 1, 0.3), max(1.0, 2.0 * k))
	draw_circle(at + stick * 70.0 * k, 30.0 * k, Color(1, 1, 1, 0.25))

# --- the pause window ---------------------------------------------------------------

func _btn(text: String, method: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = FOCUS_NONE
	b.rect_min_size = Vector2(340, 52) * k
	b.add_font_override("font", _f(20, true))
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.1, 0.08, 0.14, 0.95)
	st.border_color = Color("ffd23c")
	st.set_border_width_all(2)
	st.set_corner_radius_all(4)
	var hv: StyleBoxFlat = st.duplicate()
	hv.bg_color = Color(0.3, 0.22, 0.08, 0.98)
	b.add_stylebox_override("normal", st)
	b.add_stylebox_override("hover", hv)
	b.add_stylebox_override("pressed", hv)
	b.add_stylebox_override("focus", StyleBoxEmpty.new())
	b.connect("pressed", self, method)
	return b

const VR_HELP := "gun hand: trigger fire / pick    grip next gun    B/Y reload    stick: turn, up to jump\nother hand: stick walk    trigger jump    grip previous gun    B/Y pause    (hold A/X: recenter)"

func show_pause(on: bool, page: String = ""):
	if _pause != null:
		_pause.queue_free()
		_pause = null
	if not on:
		return
	k = max(0.3, rect_size.y / 720.0)
	_pause = ColorRect.new()
	_pause.color = Color(0, 0, 0, 0.72)
	_pause.anchor_right = 1.0
	_pause.anchor_bottom = 1.0
	add_child(_pause)
	var cc := CenterContainer.new()
	cc.anchor_right = 1.0
	cc.anchor_bottom = 1.0
	_pause.add_child(cc)
	var v := VBoxContainer.new()
	v.add_constant_override("separation", int(12 * k))
	cc.add_child(v)
	var t := Label.new()
	t.text = "SETTINGS" if page == "settings" else "SIAMESE DUNGEON"
	t.align = Label.ALIGN_CENTER
	t.add_font_override("font", _f(40, true))
	t.add_color_override("font_color", Color("ffd23c"))
	v.add_child(t)
	if page == "settings":
		_slider(v, "vol", "volume", 0.0, 1.0, 0.01)
		_slider(v, "noise", "kei noise amount", 0.0, 1.0, 0.125)
		_slider(v, "sens", "look speed", 0.2, 4.0, 0.05)
		var gap := Control.new()
		gap.rect_min_size = Vector2(0, 6) * k
		v.add_child(gap)
		v.add_child(_btn("BACK", "_p_back"))
		return
	var sub := Label.new()
	var secs := int(game.data.played)
	sub.text = "keis %d / 5      Jarvis coins %s      time in here %d:%02d:%02d      deaths %d" % [game.keis_owned(1), _commas(int(game.data.coins)), secs / 3600, (secs / 60) % 60, secs % 60, game.data.deaths]
	if bool(game.data.get("rocket", false)):
		sub.text += "\nsecond base keis %d / 5      Savvys Shards %s" % [game.keis_owned(2), _commas(int(game.data.shards))]
	sub.align = Label.ALIGN_CENTER
	sub.add_font_override("font", _f(15))
	v.add_child(sub)
	v.add_child(_btn("RESUME", "_p_resume"))
	v.add_child(_btn("SETTINGS", "_p_settings"))
	if game.scene_kind == "planet":
		v.add_child(_btn("BACK TO THE DUNGEON", "_p_hub"))
	elif game.net != null and game.net.can():
		v.add_child(_btn("SWITCH TO SOLO" if game.multi else "SWITCH TO MULTIPLAYER", "_p_mode"))
	v.add_child(_btn("LEAVE TO CHROMIA", "_p_leave"))
	if game.cheats_ok():
		v.add_child(_btn("CHEATS", "_p_cheats"))
	var help := Label.new()
	help.text = VR_HELP if game.vr != null and not game.vr.fake else "drag on the left to walk, on the right to look; hold FIRE and drag to aim (it pulls toward a kei near your aim); CAM: third person" if game.touch_mode else "WASD walk    mouse look    click fire    space jump    R reload    Q or wheel: next gun    E use    C camera    Esc pause" + ("    T aimbot" if game.cheats_ok() else "")
	help.align = Label.ALIGN_CENTER
	if game.touch_mode:
		help.autowrap = true
		help.rect_min_size = Vector2(min(760.0 * k, rect_size.x - 60.0 * k), 0)
	help.add_font_override("font", _f(14))
	help.modulate.a = 0.7
	v.add_child(help)
	var note := Label.new()
	note.text = "Leaving a world keeps the stage and the wave you are on." if game.planet_i != 5 else "Leaving endless mode ends the run."
	note.align = Label.ALIGN_CENTER
	note.add_font_override("font", _f(13))
	note.modulate.a = 0.5
	v.add_child(note)

# One line of the Settings page: what it is and how much, and a slider under
# it. `what` is the name it is kept under in the saved game.
func _slider(v: VBoxContainer, what: String, title: String, lo: float, hi: float, step_: float):
	var l := Label.new()
	l.align = Label.ALIGN_CENTER
	l.add_font_override("font", _f(16))
	v.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step_
	s.value = float(game.data[what])
	s.focus_mode = FOCUS_NONE
	s.rect_min_size = Vector2(420, 30) * k
	s.connect("value_changed", self, "_p_set", [what, title, l])
	v.add_child(s)
	l.text = _set_words(what, title)

func _set_words(what: String, title: String) -> String:
	var x: float = float(game.data[what])
	match what:
		"vol":
			return "%s   %d%%" % [title, int(round(x * 100.0))]
		"noise":
			var n := int(round(x * 8.0))
			if n == 0:
				return "%s   silent" % title
			return "%s   %d at once" % [title, n]
	return "%s   %.2f" % [title, x]

func _p_set(x: float, what: String, title: String, l: Label):
	game.data[what] = x
	if what == "vol":
		Siamese.bus(x)
	if is_instance_valid(l):
		l.text = _set_words(what, title)

func _p_settings():
	show_pause(true, "settings")

func _p_back():
	game.save_now()
	show_pause(true)

# --- solo or multiplayer: asked when the dungeon opens ---------------------------------

var _mode: Control = null

func show_mode(on: bool):
	if _mode != null:
		_mode.queue_free()
		_mode = null
	if not on:
		return
	k = max(0.3, rect_size.y / 720.0)
	_mode = ColorRect.new()
	_mode.color = Color(0.02, 0.01, 0.04, 0.9)
	_mode.anchor_right = 1.0
	_mode.anchor_bottom = 1.0
	add_child(_mode)
	var cc := CenterContainer.new()
	cc.anchor_right = 1.0
	cc.anchor_bottom = 1.0
	_mode.add_child(cc)
	var v := VBoxContainer.new()
	v.add_constant_override("separation", int(10 * k))
	cc.add_child(v)
	var t := Label.new()
	t.text = "SIAMESE DUNGEON"
	t.align = Label.ALIGN_CENTER
	t.add_font_override("font", _f(44, true))
	t.add_color_override("font_color", Color("ffd23c"))
	v.add_child(t)
	var q := Label.new()
	q.text = "how do you want to play?"
	q.align = Label.ALIGN_CENTER
	q.add_font_override("font", _f(18))
	v.add_child(q)
	for it in [["MULTIPLAYER", "_m_multi", "Everyone who is in here, together. No lobbies. Each world is at the same stage\nand wave for everybody, and you all fight the same enemies."],
			["SOLO", "_m_solo", "Only you. Your own stage and wave in each world, kept on this device."]]:
		var gap := Control.new()
		gap.rect_min_size = Vector2(0, 8) * k
		v.add_child(gap)
		var b := _btn(it[0], it[1])
		b.rect_min_size = Vector2(460, 60) * k
		v.add_child(b)
		var d := Label.new()
		d.text = it[2]
		d.align = Label.ALIGN_CENTER
		d.add_font_override("font", _f(14))
		d.modulate.a = 0.75
		v.add_child(d)
	var note := Label.new()
	note.text = "Your Jarvis coins, guns, avatars and keis are the same in both. You can switch in the hall (pause)."
	note.align = Label.ALIGN_CENTER
	note.add_font_override("font", _f(13))
	note.modulate.a = 0.5
	v.add_child(note)

func _m_multi():
	game.pick_mode(true)

func _m_solo():
	game.pick_mode(false)

func _p_mode():
	game.set_paused(false)
	game.pick_mode(not game.multi)
	banner("MULTIPLAYER" if game.multi else "SOLO", "everyone's worlds" if game.multi else "your own worlds", 2.5)

func _p_resume():
	game.set_paused(false)

func _p_hub():
	game.set_paused(false)
	game.go("hub")

func _p_leave():
	game.set_paused(false)
	game.save_now()
	game.leave()

func _p_cheats():
	show_cheats()

# --- cheats (staff with the "dungeon_cheats" permission: SdGame.cheats_ok) ------------
# A page in place of the pause menu: switches, sliders and a few buttons.
const CHEAT_SWITCHES := [["aimbot", "Aimbot (T)"], ["god", "God mode"], ["ammo", "Infinite ammo"], ["rapid", "Rapid fire (x3)"], ["fly", "Fly (Space up, Shift down)"]]
const CHEAT_SLIDERS := [["speed", "Speed", 1.0, 6.0], ["jump", "Jump", 1.0, 4.0], ["dmg", "Damage", 1.0, 50.0]]

func show_cheats():
	show_pause(false)
	if not game.cheats_ok():
		return
	k = max(0.3, rect_size.y / 720.0)
	_pause = ColorRect.new()
	_pause.color = Color(0, 0, 0, 0.78)
	_pause.anchor_right = 1.0
	_pause.anchor_bottom = 1.0
	add_child(_pause)
	var cc := CenterContainer.new()
	cc.anchor_right = 1.0
	cc.anchor_bottom = 1.0
	_pause.add_child(cc)
	var v := VBoxContainer.new()
	v.add_constant_override("separation", int(8 * k))
	cc.add_child(v)
	var t := Label.new()
	t.text = "CHEATS"
	t.align = Label.ALIGN_CENTER
	t.add_font_override("font", _f(36, true))
	t.add_color_override("font_color", Color("ff5a4a"))
	v.add_child(t)
	var sub := Label.new()
	sub.text = "staff only (admins)"
	sub.align = Label.ALIGN_CENTER
	sub.add_font_override("font", _f(14))
	sub.modulate.a = 0.7
	v.add_child(sub)
	for c in CHEAT_SWITCHES:
		var cb := CheckBox.new()
		cb.text = c[1]
		cb.focus_mode = FOCUS_NONE
		cb.pressed = game.cheat_on(c[0])
		cb.add_font_override("font", _f(18))
		cb.connect("toggled", self, "_c_switch", [c[0]])
		v.add_child(cb)
	for s in CHEAT_SLIDERS:
		var h := HBoxContainer.new()
		var l := Label.new()
		l.rect_min_size = Vector2(150, 0) * k
		l.add_font_override("font", _f(16))
		h.add_child(l)
		var sl := HSlider.new()
		sl.min_value = s[2]
		sl.max_value = s[3]
		sl.step = 0.5
		sl.rect_min_size = Vector2(260, 24) * k
		sl.focus_mode = FOCUS_NONE
		sl.value = game.cheat_num(s[0], s[2], s[3])
		l.text = "%s  x%s" % [s[1], str(sl.value)]
		sl.connect("value_changed", self, "_c_slider", [s[0], s[1], l])
		h.add_child(sl)
		v.add_child(h)
	var row := HBoxContainer.new()
	row.add_constant_override("separation", int(8 * k))
	row.add_child(_small_btn("+1,000 coins", "_c_coins", [1000]))
	row.add_child(_small_btn("+10,000 coins", "_c_coins", [10000]))
	row.add_child(_small_btn("Full health", "_c_heal"))
	v.add_child(row)
	v.add_child(_btn("TAKE DJ'S FACE (GUN)", "_c_dj"))
	if game.scene_kind == "planet":
		var row2 := HBoxContainer.new()
		row2.add_constant_override("separation", int(8 * k))
		row2.add_child(_small_btn("Kill everything", "_c_kill"))
		row2.add_child(_small_btn("Skip this stage", "_c_skip"))
		v.add_child(row2)
	v.add_child(_btn("BACK", "_c_back"))

func _c_switch(on: bool, id: String):
	game.set_cheat(id, on)

func _c_slider(val: float, id: String, label: String, l: Label):
	game.set_cheat(id, val)
	l.text = "%s  x%s" % [label, str(val)]

func _c_coins(n: int):
	game.cheat_coins(n)

func _c_dj():
	game.cheat_dj_gun()
	game.set_paused(false)

func _c_heal():
	game.cheat_heal()

func _c_kill():
	game.cheat_kill_all()
	game.set_paused(false)

func _c_skip():
	game.cheat_skip()
	game.set_paused(false)

func _c_back():
	show_pause(true)

func _p_sens(v: float):
	game.data.sens = v

# --- the shop -----------------------------------------------------------------------
# A panel on the left; on the right the hall's stand shows what is picked
# (SdHub.show_on_stand, and the camera looks at it: SdGame._show).

static func _commas(n: int) -> String:
	var t := str(n)
	var out := ""
	while t.length() > 3:
		out = "," + t.substr(t.length() - 3) + out
		t = t.substr(0, t.length() - 3)
	return t + out

func _flat(bg: Color, border: Color, width: int = 2) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = bg
	st.border_color = border
	st.set_border_width_all(width)
	st.set_corner_radius_all(4)
	st.content_margin_left = 12.0 * k
	st.content_margin_right = 12.0 * k
	st.content_margin_top = 5.0 * k
	st.content_margin_bottom = 5.0 * k
	return st

func _small_btn(text: String, method: String, binds: Array = []) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = FOCUS_NONE
	b.add_font_override("font", _f(17, true))
	b.add_stylebox_override("normal", _flat(Color(0.1, 0.08, 0.14, 0.95), Color(1, 1, 1, 0.25)))
	b.add_stylebox_override("hover", _flat(Color(0.3, 0.22, 0.08, 0.98), Color("ffd23c")))
	b.add_stylebox_override("pressed", _flat(Color(0.3, 0.22, 0.08, 0.98), Color("ffd23c")))
	b.add_stylebox_override("disabled", _flat(Color(0.08, 0.07, 0.1, 0.9), Color(1, 1, 1, 0.12)))
	b.add_stylebox_override("focus", StyleBoxEmpty.new())
	b.connect("pressed", self, method, binds)
	return b

func show_shop(on: bool, kind: String = "shop"):
	if _shop != null:
		_shop.queue_free()
		_shop = null
		_shop_rows = {}
	if not on:
		return
	_shop_kind = kind
	if kind == "ups":
		_shop_tab = "up"
	elif kind == "punch":
		_shop_tab = "punch"
	elif kind == "shards":
		if not SHARD_TABS.has(_shop_tab):
			_shop_tab = "sgun"
	elif _shop_tab != "avatar":
		_shop_tab = "gun"
	var tint := Color("ffd23c")
	if kind == "ups":
		tint = Color("cdb8ff")
	elif kind == "punch":
		tint = Color("ff8ae6")
	elif kind == "shards":
		tint = SHARD_COL
	k = max(0.3, rect_size.y / 720.0)
	_shop = Control.new()
	_shop.anchor_right = 1.0
	_shop.anchor_bottom = 1.0
	_shop.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_shop)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.02 + (safe[0] / max(1.0, rect_size.x) if game.touch_mode else 0.0)
	panel.anchor_right = 0.62 if game.touch_mode else 0.47
	panel.anchor_top = 0.03
	panel.anchor_bottom = 0.97
	panel.add_stylebox_override("panel", _flat(Color(0.04, 0.03, 0.06, 0.93), tint))
	_shop.add_child(panel)
	var v := VBoxContainer.new()
	v.add_constant_override("separation", int(8 * k))
	panel.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	var t := Label.new()
	t.text = {"ups": "BRECKENS UPGRADES", "punch": "JARV A PUNCH", "shards": "SAVVYS SHARDS"}.get(kind, "JARVIS SHOP")
	t.add_font_override("font", _f(30 if kind == "shop" else 26, true))
	t.add_color_override("font_color", tint)
	t.size_flags_horizontal = SIZE_EXPAND_FILL
	t.clip_text = true
	top.add_child(t)
	var ci := TextureRect.new()
	ci.texture = game.art.coin
	ci.expand = true
	ci.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ci.rect_min_size = Vector2(30, 30) * k
	ci.visible = kind != "shards"
	top.add_child(ci)
	_shop_coins = Label.new()
	_shop_coins.add_font_override("font", _f(24, true))
	_shop_coins.add_color_override("font_color", Color("ffd23c") if kind != "shards" else SHARD_COL)
	top.add_child(_shop_coins)
	var tabs := HBoxContainer.new()
	tabs.add_constant_override("separation", int(8 * k))
	v.add_child(tabs)
	_shop_tabs = {}
	if kind == "shop" or kind == "shards":
		var pairs := [["gun", "GUNS"], ["avatar", "AVATARS"]] if kind == "shop" else [["sgun", "GUNS"], ["abil", "ABILITIES"], ["savatar", "AVATARS"], ["god", "GODJARVIS"]]
		for pair in pairs:
			var tb := _small_btn(pair[1], "_shop_tab_to", [pair[0]])
			tb.size_flags_horizontal = SIZE_EXPAND_FILL
			tabs.add_child(tb)
			_shop_tabs[pair[0]] = tb
	else:
		# (who you are talking to, and what he or it has to say)
		if kind == "ups":
			var who := TextureRect.new()
			who.texture = game.art.brecken_flat
			who.expand = true
			who.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			who.rect_min_size = Vector2(58, 74) * k
			tabs.add_child(who)
		var say := Label.new()
		say.autowrap = true
		say.size_flags_horizontal = SIZE_EXPAND_FILL
		say.valign = Label.VALIGN_CENTER
		say.add_font_override("font", _f(15))
		say.add_color_override("font_color", Color(1, 1, 1, 0.8))
		say.text = "Brecken: \"What you buy from me you keep, and it works with every gun.\"" if kind == "ups" else "Put in a gun you own. It comes out stronger: x%s damage and a tenth more in the magazine, up to %d times." % [str(Siamese.PUNCH_DMG), Siamese.PUNCH_MAX]
		tabs.add_child(say)
	tabs.add_child(_small_btn("CLOSE", "_shop_close"))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = SIZE_EXPAND_FILL
	sc.scroll_horizontal_enabled = false
	v.add_child(sc)
	_shop_scroll = sc
	_shop_box = VBoxContainer.new()
	_shop_box.size_flags_horizontal = SIZE_EXPAND_FILL
	_shop_box.add_constant_override("separation", int(5 * k))
	sc.add_child(_shop_box)
	_shop_info = Label.new()
	_shop_info.autowrap = true
	_shop_info.rect_min_size = Vector2(0, 84) * k
	_shop_info.add_font_override("font", _f(15))
	v.add_child(_shop_info)
	_shop_act = _small_btn("", "_shop_do")
	_shop_act.rect_min_size = Vector2(0, 50) * k
	_shop_act.add_font_override("font", _f(21, true))
	v.add_child(_shop_act)
	_shop_fill()

func _shop_items() -> Array:
	match _shop_tab:
		"gun":
			return Siamese.GUNS
		"up":
			return Siamese.UPGRADES
		"punch":
			# (only the guns that are yours)
			var mine := []
			for g in Siamese.GUNS + Siamese.SHARD_GUNS:
				if game.owns("gun", String(g.id)):
					mine.append(g)
			return mine
		"sgun":
			return Siamese.SHARD_GUNS
		"savatar":
			return Siamese.SHARD_AVATARS
		"abil":
			return Siamese.ABILITIES
		"god":
			return [Siamese.GODJARVIS]
	return Siamese.AVATARS

func _shop_fill():
	for c in _shop_box.get_children():
		c.queue_free()
	_shop_rows = {}
	for it in _shop_items():
		var b := Button.new()
		b.focus_mode = FOCUS_NONE
		b.mouse_filter = MOUSE_FILTER_PASS # (a drag over the rows scrolls them)
		b.text = String(it.name)
		b.align = Button.ALIGN_LEFT
		b.rect_min_size = Vector2(0, 56 if game.touch_mode else 40) * k
		b.add_font_override("font", _f(17, true))
		b.add_stylebox_override("focus", StyleBoxEmpty.new())
		b.connect("pressed", self, "_shop_pick", [String(it.id)])
		var r := Label.new()
		r.anchor_right = 1.0
		r.anchor_bottom = 1.0
		r.margin_right = -12.0 * k
		r.align = Label.ALIGN_RIGHT
		r.valign = Label.VALIGN_CENTER
		r.mouse_filter = MOUSE_FILTER_IGNORE
		r.add_font_override("font", _f(15, true))
		b.add_child(r)
		_shop_box.add_child(b)
		_shop_rows[String(it.id)] = [b, r]
	match _shop_tab:
		"gun", "punch":
			_shop_pick(String(game.gun.id) if _shop_rows.has(String(game.gun.id)) else String(Siamese.GUNS[0].id))
		"up":
			_shop_pick(_shop_sel if _shop_rows.has(_shop_sel) else String(Siamese.UPGRADES[0].id))
		"sgun", "savatar", "abil", "god":
			var now: String = String(game.gun.id) if _shop_tab == "sgun" else String(game.data.avatar)
			_shop_pick(now if _shop_rows.has(now) else (_shop_sel if _shop_rows.has(_shop_sel) else String(_shop_items()[0].id)))
		_:
			_shop_pick(String(game.data.avatar))
	# (a long list opens at what is picked, not at its top)
	_shop_to_sel()

func _shop_to_sel():
	var box := _shop_box
	# (two frames: the rows have their places only once they were laid out)
	yield(get_tree(), "idle_frame")
	yield(get_tree(), "idle_frame")
	if _shop == null or box != _shop_box or not is_instance_valid(box) or not _shop_rows.has(_shop_sel):
		return
	var row: Control = _shop_rows[_shop_sel][0]
	if not is_instance_valid(row):
		return
	_shop_scroll.scroll_vertical = int(max(0.0, row.rect_position.y - (_shop_scroll.rect_size.y - row.rect_size.y) * 0.5))

func _shop_worn() -> String:
	if _shop_tab == "up" or _shop_tab == "punch" or _shop_tab == "abil" or _shop_tab == "god":
		return ""
	return String(game.gun.id) if _shop_tab == "gun" or _shop_tab == "sgun" else String(game.data.avatar)

# (the Shard Shop's guns and avatars: the camera goes to the stand to show them)
func shop_shows_gear() -> bool:
	return _shop != null and (_shop_tab == "sgun" or _shop_tab == "savatar")

# what a thing costs now (-1: nothing more to buy of it), and whether it is yours
func _shop_price(it: Dictionary) -> int:
	var id := String(it.id)
	if _shop_tab == "up":
		return -1 if game.up(id) >= int(it.max) else Siamese.up_price(id, game.up(id))
	if _shop_tab == "punch":
		return -1 if game.punched(id) >= Siamese.PUNCH_MAX else Siamese.punch_price(id, game.punched(id))
	if _shop_tab == "abil":
		return -1 if game.has_abil(id) else int(it.price)
	if _shop_tab == "god":
		return 0
	if _shop_tab == "sgun" or _shop_tab == "savatar":
		return -1 if game.owns("gun" if _shop_tab == "sgun" else "avatar", id) else int(it.price)
	return -1 if game.owns(_shop_tab, id) else int(it.price)

# an upgrade's worth at a level, in words
static func _up_words(id: String, level: int) -> String:
	var v := Siamese.up_value(id, level)
	match id:
		"dmg":
			return "damage x%.2f" % v
		"coin":
			return "coins x%.2f" % v
		"speed":
			return "speed +%d%%" % int(round((v - 1.0) * 100.0))
		"aim":
			return "%d%% steadier" % int(round((1.0 - v) * 100.0))
		"reload":
			return "reload %d%% quicker" % int(round((1.0 - v) * 100.0))
		"rate":
			return "fires %d%% faster" % int(round((1.0 / v - 1.0) * 100.0))
		"mag":
			return "magazine +%d%%" % int(round((v - 1.0) * 100.0))
		"hp":
			return "health +%d" % int(v)
		"regen":
			return "heals %d%% faster" % int(round((v - 1.0) * 100.0))
	return ""

func _shop_pick(id: String):
	_shop_sel = id
	var worn := _shop_worn()
	var in_shards: bool = SHARD_TABS.has(_shop_tab)
	var coins := int(game.data.shards) if in_shards and _shop_tab != "god" else int(game.data.coins)
	_shop_coins.text = " " + _commas(int(game.data.coins)) if not in_shards else "%s shards" % _commas(int(game.data.shards))
	var cur := "SHARDS" if in_shards else "COINS"
	var hi: Color = SHARD_COL if in_shards else Color("ffd23c")
	for key in _shop_tabs:
		_shop_tabs[key].add_color_override("font_color", hi if key == _shop_tab else Color(1, 1, 1, 0.7))
	var levels: bool = _shop_tab == "up" or _shop_tab == "punch"
	var sel := {}
	for it in _shop_items():
		var iid := String(it.id)
		var row: Array = _shop_rows[iid]
		var price := _shop_price(it)
		var mine: bool = price < 0 if not levels else true
		var here: bool = iid == id
		if here:
			sel = it
		var border := hi if here else Color(1, 1, 1, 0.14)
		var bg := Color(0.26, 0.19, 0.06, 0.95) if here else (Color(0.1, 0.12, 0.1, 0.9) if mine else Color(0.08, 0.07, 0.11, 0.9))
		for nm in ["normal", "hover", "pressed"]:
			row[0].add_stylebox_override(nm, _flat(bg.lightened(0.08) if nm == "hover" else bg, border))
		row[0].add_color_override("font_color", Color(1, 1, 1) if mine else Color(1, 1, 1, 0.75))
		if levels:
			var lv: int = game.up(iid) if _shop_tab == "up" else game.punched(iid)
			var top_lv: int = int(it.max) if _shop_tab == "up" else Siamese.PUNCH_MAX
			if price < 0:
				row[1].text = "%d / %d   MAX" % [lv, top_lv]
				row[1].add_color_override("font_color", Color("4dff6a"))
			else:
				row[1].text = "%d / %d   %s" % [lv, top_lv, _commas(price)]
				row[1].add_color_override("font_color", Color("ffd23c") if coins >= price else Color("ff6a5a"))
		elif _shop_tab == "god":
			row[1].text = "1e999 COINS"
			row[1].add_color_override("font_color", Color("ff6a5a"))
		elif iid == worn:
			row[1].text = "IN HAND" if _shop_tab == "gun" or _shop_tab == "sgun" else "WEARING"
			row[1].add_color_override("font_color", Color("4dff6a"))
		elif mine and _shop_tab == "abil":
			row[1].text = "yours, on"
			row[1].add_color_override("font_color", Color("4dff6a"))
		elif mine:
			var lv2: int = game.punched(iid) if _shop_tab == "gun" or _shop_tab == "sgun" else 0
			row[1].text = "yours" if lv2 == 0 else "yours, jarv'd %s" % Siamese.ROMAN[lv2]
			row[1].add_color_override("font_color", Color(1, 1, 1, 0.55))
		else:
			row[1].text = _commas(price)
			row[1].add_color_override("font_color", hi if coins >= price else Color("ff6a5a"))
	if sel.empty():
		return
	var cost := _shop_price(sel)
	var text := String(sel.get("desc", ""))
	if _shop_tab == "up":
		var lv3: int = game.up(id)
		text += "\nnow: %s" % (_up_words(id, lv3) if lv3 > 0 else "not bought yet")
		if cost >= 0:
			text += "      next: %s" % _up_words(id, lv3 + 1)
	elif _shop_tab == "punch":
		var lv4: int = game.punched(id)
		var G: Dictionary = game.gun_now(id)
		text = "%s\ndamage %d%s   %d in the magazine" % [String(G.name), int(G.dmg), " x%d" % int(G.pellets) if G.has("pellets") else "", int(G.mag)]
		if cost >= 0:
			text += "\nnext: JARV'D %s: damage %d, %d in the magazine" % [Siamese.ROMAN[lv4 + 1], int(float(G.dmg) * Siamese.PUNCH_DMG),
				int(ceil(float(sel.mag) * game.up_mul("mag") * (1.0 + 0.1 * (lv4 + 1))))]
	elif _shop_tab == "gun" or _shop_tab == "sgun":
		var bits := ["damage %d%s" % [int(sel.dmg), " x%d" % int(sel.pellets) if sel.has("pellets") else ""],
			"%.1f shots a second" % (float(sel.get("burst", 1)) / float(sel.gap)), "%d in the magazine" % int(sel.mag), "reload %.1f s" % float(sel.reload)]
		if int(sel.get("pierce", 0)) > 0:
			bits.append("goes through everything" if int(sel.pierce) > 20 else "goes through %d" % int(sel.pierce))
		if sel.has("boom"):
			bits.append("bursts %.1f m wide" % (float(sel.boom) * 2.0))
		if sel.has("range"):
			bits.append("reaches %d m" % int(sel.range))
		text += "\n" + PoolStringArray(bits).join("   ")
	_shop_info.text = text
	_shop_act.disabled = false
	if _shop_tab == "god":
		_shop_act.text = "BUY FOR 1e999 JARVIS COINS"
	elif _shop_tab == "abil" and cost < 0:
		_shop_act.text = "YOU HAVE IT: IT IS ALWAYS ON"
		_shop_act.disabled = true
	elif levels and cost < 0:
		_shop_act.text = "AS HIGH AS IT GOES"
		_shop_act.disabled = true
	elif levels and coins >= cost:
		_shop_act.text = ("UPGRADE FOR %s COINS" if _shop_tab == "up" else "JARV A PUNCH IT FOR %s COINS") % _commas(cost)
	elif id == worn:
		_shop_act.text = "IT IS IN YOUR HAND" if _shop_tab == "gun" or _shop_tab == "sgun" else "YOU ARE WEARING IT"
		_shop_act.disabled = true
	elif cost < 0:
		_shop_act.text = "TAKE IT" if _shop_tab == "gun" or _shop_tab == "sgun" else "WEAR IT"
	elif coins >= cost:
		_shop_act.text = "BUY FOR %s %s" % [_commas(cost), cur]
	else:
		_shop_act.text = "%s MORE %s NEEDED" % [_commas(cost - coins), cur]
		_shop_act.disabled = true
	if game.scene != null and game.scene.has_method("show_on_stand"):
		game.scene.show_on_stand({"sgun": "gun", "savatar": "avatar", "abil": "up", "god": "up"}.get(_shop_tab, _shop_tab), id)

func _shop_tab_to(tab: String):
	if tab == _shop_tab:
		return
	_shop_tab = tab
	_shop_fill()

func _shop_do():
	var why: String = game.take(_shop_tab, _shop_sel)
	_shop_pick(_shop_sel)
	if _shop_tab == "god":
		banner("YOU'LL NEVER BE ABLE TO", "it gives you nothing", 3.5)
	if why != "":
		_shop_info.text = why
	elif _shop_tab == "punch" and game.scene != null and game.scene.has_method("show_in_punch"):
		game.scene.show_in_punch(_shop_sel, true)

func _shop_close():
	game.open_shop(false)
