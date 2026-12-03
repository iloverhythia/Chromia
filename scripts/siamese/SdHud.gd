extends Control

# Siamese Dungeon: what is drawn over the 3D picture. The crosshair, health
# and bullets, the keis you hold, which stage it is and what is left of it, a
# boss's health, the lines the face says (typed out, a click for the next),
# the touch buttons on a phone, and the pause window.

var game
var k := 1.0 # the screen's height / 720
var fade := 0.0
var stick := Vector2()
var stick_at := Vector2()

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

func _process(delta: float):
	k = max(0.3, rect_size.y / 720.0)
	_hit_t = max(0.0, _hit_t - delta)
	_banner[2] = max(0.0, _banner[2] - delta)
	_flash.a = max(0.0, _flash.a - delta * 1.6)
	for h in _hurts:
		h[1] -= delta * 0.9
	while not _hurts.empty() and _hurts[0][1] <= 0.0:
		_hurts.pop_front()
	if talking() and not game.paused:
		var before := int(_typed)
		_typed += delta * 46.0
		if int(_typed) / 3 != before / 3 and _typed < _lines[_line_i].length():
			game.sfx("blip", -9.0, rand_range(0.8, 1.25))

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
	if g.alive and not talking():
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
	var hx := 28.0 * k
	var hy := H - 44.0 * k
	_bar(Rect2(hx, hy, 260.0 * k, 16.0 * k), g.hp / g.max_hp, Color("ff4a4a") if g.hp / g.max_hp > 0.3 else Color("ff9a2a"))
	_text(f_num, Vector2(hx, hy - 10.0 * k), str(int(ceil(g.hp))), Color(1, 1, 1))
	_text(f_small, Vector2(hx + 92.0 * k, hy - 12.0 * k), "HEALTH", Color(1, 1, 1, 0.6))
	var bx := W - 28.0 * k
	if g.touch_mode:
		bx = W * 0.5 + 220.0 * k
	if g.reload_t > 0.0:
		_text(f_small, Vector2(bx, hy - 12.0 * k), "RELOADING", Color("ffd23c"), 2)
		_bar(Rect2(bx - 160.0 * k, hy, 160.0 * k, 16.0 * k), 1.0 - g.reload_t / g.RELOAD, Color("ffd23c"))
	else:
		_text(f_num, Vector2(bx, hy + 16.0 * k), "%d / %d" % [g.ammo, g.MAG], Color(1, 1, 1), 2)
		_text(f_small, Vector2(bx, hy - 14.0 * k), "PISTOL", Color(1, 1, 1, 0.6), 2)
	var by := hy - 46.0 * k
	for b in [["RAPID FIRE", g.rapid_t, Color("ffd23c")], ["DOUBLE DAMAGE", g.double_t, Color("ff5a4a")], ["SHIELD", g.shield_t, Color("5ad0ff")]]:
		if b[1] > 0.0:
			_text(f_small, Vector2(hx, by), "%s  %d" % [b[0], int(ceil(b[1]))], b[2])
			by -= 20.0 * k

	# the keis
	var ks := 46.0 * k
	for i in 5:
		var tex = g.art.keis[i] if i < g.art.keis.size() else null
		if tex == null:
			continue
		var r := Rect2(W - (5 - i) * (ks * 0.72) - 22.0 * k, 12.0 * k, ks, ks)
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
	if pr != "" and not talking() and g.alive:
		_text(_f(18), Vector2(c.x, H - 120.0 * k), pr, Color(1, 1, 1, 0.9), 1)

	if g.touch_mode and not g.paused:
		_draw_touch(W, H)

	# what the face says
	if talking():
		var bwid := min(W - 40.0 * k, 820.0 * k)
		var bh := 150.0 * k
		var box := Rect2(c.x - bwid * 0.5, H - bh - 26.0 * k, bwid, bh)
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
			_text(_f(13), Vector2(box.end.x - 14.0 * k, box.end.y - 12.0 * k), "tap" if g.touch_mode else "click", Color(1, 1, 1, 0.45 + 0.3 * sin(OS.get_ticks_msec() * 0.006)), 2)

	if _flash.a > 0.0:
		draw_rect(Rect2(0, 0, W, H), _flash)
	if fade > 0.0:
		draw_rect(Rect2(0, 0, W, H), Color(0, 0, 0, fade))

# --- touch ------------------------------------------------------------------------

func _buttons(W: float, H: float) -> Array:
	return [
		["fire", Vector2(W - 120.0 * k, H - 150.0 * k), 62.0 * k, "FIRE"],
		["jump", Vector2(W - 262.0 * k, H - 88.0 * k), 44.0 * k, "JUMP"],
		["use", Vector2(W - 250.0 * k, H - 212.0 * k), 38.0 * k, "USE"],
		["reload", Vector2(W - 112.0 * k, H - 286.0 * k), 34.0 * k, "R"],
		["pause", Vector2(44.0 * k, 44.0 * k), 28.0 * k, "II"]]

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
	var at := stick_at if stick != Vector2() else Vector2(150.0 * k, H - 150.0 * k)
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

func show_pause(on: bool):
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
	t.text = "SIAMESE DUNGEON"
	t.align = Label.ALIGN_CENTER
	t.add_font_override("font", _f(40, true))
	t.add_color_override("font_color", Color("ffd23c"))
	v.add_child(t)
	var sub := Label.new()
	var secs := int(game.data.played)
	sub.text = "keis %d / 5      time in here %d:%02d:%02d      deaths %d" % [game.keis_owned(), secs / 3600, (secs / 60) % 60, secs % 60, game.data.deaths]
	sub.align = Label.ALIGN_CENTER
	sub.add_font_override("font", _f(15))
	v.add_child(sub)
	v.add_child(_btn("RESUME", "_p_resume"))
	if game.scene_kind == "planet":
		v.add_child(_btn("BACK TO THE DUNGEON", "_p_hub"))
	v.add_child(_btn("LEAVE TO CHROMIA", "_p_leave"))
	var sl := Label.new()
	sl.text = "look speed"
	sl.align = Label.ALIGN_CENTER
	sl.add_font_override("font", _f(15))
	v.add_child(sl)
	_sens = HSlider.new()
	_sens.min_value = 0.2
	_sens.max_value = 4.0
	_sens.step = 0.05
	_sens.value = game.data.sens
	_sens.rect_min_size = Vector2(340, 24) * k
	_sens.connect("value_changed", self, "_p_sens")
	v.add_child(_sens)
	var help := Label.new()
	help.text = "drag on the left to walk, on the right to look" if game.touch_mode else "WASD walk    mouse look    click fire    space jump    R reload    E use    Esc pause"
	help.align = Label.ALIGN_CENTER
	help.add_font_override("font", _f(14))
	help.modulate.a = 0.7
	v.add_child(help)
	var note := Label.new()
	note.text = "Leaving a world keeps the stages you have finished."
	note.align = Label.ALIGN_CENTER
	note.add_font_override("font", _f(13))
	note.modulate.a = 0.5
	v.add_child(note)

func _p_resume():
	game.set_paused(false)

func _p_hub():
	game.set_paused(false)
	game.go("hub")

func _p_leave():
	game.set_paused(false)
	game.save_now()
	game.leave()

func _p_sens(v: float):
	game.data.sens = v
