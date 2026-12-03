extends Control

# Steal a Map (the Online page's Steal a Map button): a 3D game for everybody
# online. The server runs it (savia_web's src/stealamap.js); this only draws
# what it says, moves your player and sends what you press.
#
# Everybody has a base, one of eight plots along a conveyor. Ranked maps ride
# the conveyor, each worth what its SP and difficulty make it (rarer the more
# SP: common, uncommon, rare, epic, legendary, mythic, secret). Walk up to one
# and press E to buy it: it goes on a pad in your base and makes cash every
# second. Walk into someone else's base and press E by one of their maps to
# pick it up, then carry it home to keep it. F hits whoever is in front of you
# (a thief drops what they carry and it goes back), L locks your base for a
# minute (nobody can come in; then two minutes before it can be locked again),
# X twice sells the map on the pad you are standing at for half its price.
# C: the camera behind you or your own eyes. Esc: the menu.
#
# Your cash, your maps and your numbers are kept on the server for your
# account; maps make cash only while you are here. Not in VR.

const Gear = preload("res://scripts/siamese/SdGear.gd")
const Siamese = preload("res://scripts/siamese/Siamese.gd")
const RARITY := {
	"common": Color("b8bcc8"), "uncommon": Color("5ad06a"), "rare": Color("4aa8ff"), "epic": Color("b15aff"),
	"legendary": Color("ffb02a"), "mythic": Color("ff3a5a"), "secret": Color("fff6c0"),
}
const SPEED := 8.0
const CARRY_SPEED := 6.0
const STUN_SPEED := 0.0
const EYE := 1.6
const REACH := 3.6
const HIT_REACH := 3.0
const G := 24.0

var art
var vp: Viewport
var cam: Camera
var env: Environment
var hud: Control
var _lm: Node = null
var _snd: AudioStreamPlayer

var me := -1
var my_plot := -1
var layout := {}
var joined := false
var _join_t := 0.0
var ppos := Vector3()
var yaw := 0.0
var pitch := -0.2
var vy := 0.0
var look := Vector2()
var third := true
var _keys := {}
var touch_mode := false

var world: Spatial = null
var plots := [] # the server's: {owner, name, slots, locked, taking} (+ lock_until: msec)
var plot_nodes := [] # {root, sign, pads, items, wall, floor}
var belt := {} # id -> {item, t0, node}
var others := {} # id -> {node, model, label, to, yaw, carry, carry_node, stun, t, walk, name}
var cash := 0
var inc := 0
var stats := {}
var lock_wait := 0.0
var carry_item := ""
var carry_node: Spatial = null
var stun_until := 0
var _msgs := [] # [text, color, seconds left]
var _send_t := 0.0
var _sell_armed := -1
var _sell_t := 0.0
var _prompt := ""
var _self: Spatial = null
var _self_model: Spatial = null
var _self_t := 0.0
var _self_walk := 0.0
var _catalog := {} # song id -> item (every map seen: what carried ones are)

var paused := false
var _pause: Control = null
var _closing := false
var _hidden := []
var _menu_scene: Node = null
var _mouse_was := 0
var _music_bus := -1
var _music_was_mute := false

func _ready():
	anchor_right = 1.0
	anchor_bottom = 1.0
	mouse_filter = MOUSE_FILTER_STOP
	pause_mode = PAUSE_MODE_PROCESS
	focus_mode = FOCUS_ALL
	touch_mode = OS.has_touchscreen_ui_hint() or OS.get_name() == "Android" or OS.get_name() == "iOS"
	art = load("res://scripts/siamese/SdArt.gd").new()
	art.make_all()
	var vpc := ViewportContainer.new()
	vpc.anchor_right = 1.0
	vpc.anchor_bottom = 1.0
	vpc.stretch = true
	vpc.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(vpc)
	vp = Viewport.new()
	vp.own_world = true
	vp.world = World.new()
	vp.size = Vector2(1280, 720)
	vp.shadow_atlas_size = 0
	vp.msaa = Viewport.MSAA_DISABLED if touch_mode else Viewport.MSAA_2X
	vp.gui_disable_input = true
	vpc.add_child(vp)
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("6fb6ff")
	env.ambient_light_color = Color(0.75, 0.8, 0.9)
	env.ambient_light_energy = 0.9
	env.fog_enabled = true
	env.fog_color = Color("a8d4ff")
	env.fog_depth_begin = 60.0
	env.fog_depth_end = 160.0
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight.new()
	sun.light_energy = 1.0
	sun.rotation = Vector3(-0.9, 0.6, 0)
	vp.add_child(sun)
	cam = Camera.new()
	cam.fov = 75.0
	cam.near = 0.08
	cam.far = 300.0
	cam.current = true
	vp.add_child(cam)
	hud = Control.new()
	hud.anchor_right = 1.0
	hud.anchor_bottom = 1.0
	hud.mouse_filter = MOUSE_FILTER_IGNORE
	hud.connect("draw", self, "_draw_hud")
	add_child(hud)
	_snd = AudioStreamPlayer.new()
	add_child(_snd)
	_lm = get_node_or_null("/root/LobbyManager")
	if _lm != null and _lm.has_signal("steal_event"):
		_lm.connect("steal_event", self, "_on_event")
	_take_over()
	_say("Steal a Map: joining...", Color(1, 1, 1), 3.0)

# --- the menu behind, and giving it back ------------------------------------------

func _take_over():
	_menu_scene = get_tree().current_scene
	if _menu_scene != null and not _menu_scene.is_a_parent_of(self):
		for c in _menu_scene.get_children():
			if c is CanvasItem and c.visible:
				c.visible = false
				_hidden.append(c)
	_music_bus = AudioServer.get_bus_index("Music")
	if _music_bus >= 0:
		_music_was_mute = AudioServer.is_bus_mute(_music_bus)
		AudioServer.set_bus_mute(_music_bus, true)
	_mouse_was = Input.get_mouse_mode()
	_grab(true)
	grab_focus()

func _grab(on: bool):
	if touch_mode:
		return
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE)

func leave():
	if _closing:
		return
	_closing = true
	_send({"type": "sm_leave"})
	for c in _hidden:
		if is_instance_valid(c):
			c.visible = true
	_hidden.clear()
	if _music_bus >= 0:
		AudioServer.set_bus_mute(_music_bus, _music_was_mute)
	Input.set_mouse_mode(_mouse_was)
	var layer = get_parent()
	if layer is CanvasLayer:
		layer.queue_free()
	else:
		queue_free()

func _exit_tree():
	if not _closing:
		_closing = true
		for c in _hidden:
			if is_instance_valid(c):
				c.visible = true
		if _music_bus >= 0:
			AudioServer.set_bus_mute(_music_bus, _music_was_mute)

# --- the server ------------------------------------------------------------------

func _usable() -> bool:
	if _lm == null:
		return false
	var rh = get_node_or_null("/root/Rhythia")
	return rh == null or not bool(rh.get("offline_mode"))

func _send(d: Dictionary, first: bool = false):
	if _usable():
		_lm.dungeon_send(d, first)

func _on_event(msg: Dictionary):
	if _closing:
		return
	match String(msg.get("type", "")):
		"sm_room":
			me = int(msg.get("you", -1))
			my_plot = int(msg.get("plot", 0))
			layout = msg.get("layout", {}) if msg.get("layout") is Dictionary else {}
			_build_world()
			plots = []
			for i in _plot_count():
				plots.append({"plot": i, "owner": null})
			var pl = msg.get("plots", [])
			if pl is Array:
				for p in pl:
					if p is Dictionary:
						_plot_in(p)
			for id in others.keys():
				_drop_other(int(id))
			var ps = msg.get("players", [])
			if ps is Array:
				for p in ps:
					_add_other(p)
			for id in belt.keys():
				_belt_gone(int(id))
			var bs = msg.get("belt", [])
			if bs is Array:
				for b in bs:
					_belt_add(b)
			var spot := _plot_spot(my_plot)
			ppos = Vector3(spot.x, 0, spot.y + (6.0 if spot.y < 0 else -6.0))
			yaw = 0.0 if spot.y > 0 else PI
			joined = true
			carry_item = ""
			_say("Your base is the gold one. Buy maps off the conveyor (E), steal others' (E in their base), carry them home.", Color("ffe27a"), 7.0)
		"sm_me":
			cash = int(msg.get("cash", cash))
			inc = int(msg.get("inc", inc))
			lock_wait = float(msg.get("lock_wait", 0)) / 1000.0
			stats = msg
		"sm_plot":
			if joined:
				_plot_in(msg)
		"sm_belt":
			if not joined:
				return
			if msg.get("add") is Dictionary:
				_belt_add(msg.add)
			if msg.has("gone"):
				_belt_gone(int(msg.gone))
				if int(msg.get("by", -1)) == me:
					_say("Bought! It's on a pad in your base.", Color("7dff9a"), 2.5)
					_play("unlock")
		"sm_in":
			if joined:
				_add_other(msg.get("p"))
		"sm_out":
			_drop_other(int(msg.get("id", -1)))
		"sm_tick":
			var m = msg.get("m", [])
			if m is Array:
				for e in m:
					if e is Array and e.size() >= 7 and others.has(int(e[0])):
						var o = others[int(e[0])]
						o.to = Vector3(float(e[1]), float(e[2]), float(e[3]))
						o.yaw = float(e[4])
						_set_carry(o, String(e[5]) if typeof(e[5]) == TYPE_STRING else "")
						o.stun = int(e[6]) != 0
		"sm_fx":
			_fx(msg)

func _fx(msg: Dictionary):
	var by := int(msg.get("by", -1))
	match String(msg.get("k", "")):
		"far":
			_say("Get closer.", Color(1, 0.8, 0.6), 1.5)
		"cash":
			_say("Not enough cash.", Color(1, 0.5, 0.45), 1.8)
		"full":
			_say("Your base is full: sell one (X twice at its pad).", Color(1, 0.5, 0.45), 3.0)
			carry_item = ""
		"gone":
			_say("Someone got it first.", Color(1, 0.8, 0.6), 1.5)
		"locked":
			_say("That base is locked.", Color(1, 0.5, 0.45), 1.8)
		"sold":
			_say("Sold for $%s." % _commas(int(msg.get("cash", 0))), Color("7dff9a"), 2.0)
			_play("pickup")
		"grab":
			if by == me:
				carry_item = String(msg.get("item", ""))
				_say("Got it! Now get it home to your base.", Color("ffe27a"), 3.0)
				_play("pickup")
			elif int(msg.get("from", -1)) == me:
				_say("%s is stealing %s from you! Hit them (F)." % [_name_of(by), String(msg.get("name", "a map"))], Color(1, 0.4, 0.4), 4.0)
				_play("warn")
		"stolen":
			if by == me:
				carry_item = ""
				_say("Stolen! %s is yours." % String(msg.get("name", "")), Color("7dff9a"), 3.0)
				_play("unlock")
			elif int(msg.get("from", -1)) == me:
				_say("%s stole %s from you." % [_name_of(by), String(msg.get("name", "a map"))], Color(1, 0.4, 0.4), 4.0)
		"hit":
			if int(msg.get("to", -1)) == me:
				stun_until = OS.get_ticks_msec() + 1800
				_say("You got hit!", Color(1, 0.5, 0.45), 1.5)
				_play("hurt")
			elif by == me:
				_play("hit")
		"dropped":
			if by == me:
				carry_item = ""
				_say("You dropped it: it went back.", Color(1, 0.6, 0.5), 2.5)

func _name_of(id: int) -> String:
	return String(others[id].name) if others.has(id) else "Someone"

# --- the place ---------------------------------------------------------------------

func _plot_count() -> int:
	var p = layout.get("plots", [])
	return p.size() if p is Array else 0

func _plot_spot(i: int) -> Vector2:
	var p = layout.get("plots", [])
	if p is Array and i >= 0 and i < p.size():
		return Vector2(float(p[i][0]), float(p[i][1]))
	return Vector2()

# (the server's slotPos: two rows of four at the back of the plot)
func _slot_pos(plot: int, slot: int) -> Vector3:
	var sp := _plot_spot(plot)
	var side := -1.0 if sp.y < 0 else 1.0
	var col := slot % 4
	var row := slot / 4
	return Vector3(sp.x - 6.0 + col * 4.0, 0, sp.y + side * (2.0 + row * 3.5))

func _half() -> float:
	return float(layout.get("plot_half", 8))

func _belt_len() -> float:
	return float(layout.get("belt_len", 44))

func _build_world():
	if world != null:
		world.queue_free()
	world = Spatial.new()
	vp.add_child(world)
	plot_nodes = []
	# grass, the conveyor down the middle
	world.add_child(art.part("cube", art.mat(Color("4f9a4a")), Vector3(0, -0.5, 0), Vector3(160, 1, 110)))
	var L := _belt_len()
	world.add_child(art.part("cube", art.mat(Color("2a2c33")), Vector3(0, 0.12, 0), Vector3(L * 2.0 + 6.0, 0.24, 3.4)))
	for i in int(L * 2.0 / 4.0) + 1:
		world.add_child(art.part("cube", art.mat(Color("ffd23c"), 0.6), Vector3(-L + i * 4.0, 0.26, 0), Vector3(0.4, 0.04, 2.6)))
	world.add_child(art.part("cube", art.mat(Color("7a3ac8"), 0.4), Vector3(-L - 3.0, 1.6, 0), Vector3(1.0, 3.2, 4.0)))
	world.add_child(art.part("cube", art.mat(Color("7a3ac8"), 0.4), Vector3(L + 3.0, 1.6, 0), Vector3(1.0, 3.2, 4.0)))
	var h := _half()
	for i in _plot_count():
		var sp := _plot_spot(i)
		var root := Spatial.new()
		world.add_child(root)
		var mine := i == my_plot
		var floor_ := art.part("cube", art.mat(Color("d8b44a") if mine else Color("8f98a8")), Vector3(sp.x, 0.08, sp.y), Vector3(h * 2.0, 0.16, h * 2.0))
		root.add_child(floor_)
		var pads := []
		for s in int(layout.get("slots", 8)):
			var p := _slot_pos(i, s)
			var pad := art.part("cyl", art.mat(Color("3a3d46")), p + Vector3(0, 0.22, 0), Vector3(2.2, 0.12, 2.2))
			root.add_child(pad)
			pads.append(pad)
		var sign_ := Label3D.new()
		sign_.font = art.font(64, true)
		sign_.pixel_size = 0.012
		sign_.billboard = SpatialMaterial.BILLBOARD_FIXED_Y
		var side := -1.0 if sp.y < 0 else 1.0
		sign_.translation = Vector3(sp.x, 4.4, sp.y - side * (h - 0.5)) # (at the front, by the conveyor)
		sign_.modulate = Color("ffe27a") if mine else Color(1, 1, 1)
		sign_.outline_modulate = Color(0, 0, 0, 0.85)
		root.add_child(sign_)
		var wall := art.part("cube", art.mat(Color(1.0, 0.2, 0.25, 0.25), 1.2, true), Vector3(sp.x, 2.0, sp.y), Vector3(h * 2.0 + 0.2, 4.0, h * 2.0 + 0.2))
		wall.visible = false
		root.add_child(wall)
		plot_nodes.append({"root": root, "sign": sign_, "pads": pads, "items": [], "wall": wall})

func _card(item: Dictionary, big: bool = true) -> Spatial:
	var n := Spatial.new()
	var col: Color = RARITY.get(String(item.get("r", "common")), Color(1, 1, 1))
	var s := 1.0 if big else 0.6
	n.add_child(art.part("cube", art.mat(col.darkened(0.25), 0.5), Vector3(0, 1.1 * s, 0), Vector3(1.3, 1.6, 0.18) * s))
	n.add_child(art.part("cube", art.mat(Color("15161a")), Vector3(0, 1.1 * s, 0), Vector3(1.1, 1.4, 0.2) * s))
	n.add_child(art.part("quad", art.halo_mat(Color(col.r, col.g, col.b, 0.45)), Vector3(0, 1.1 * s, 0), Vector3.ONE * 3.0 * s))
	if big:
		var l := Label3D.new()
		l.font = art.font(40, true)
		l.pixel_size = 0.01
		l.billboard = SpatialMaterial.BILLBOARD_ENABLED
		l.translation = Vector3(0, 2.6, 0)
		l.outline_modulate = Color(0, 0, 0, 0.9)
		l.text = "%s\n%s\n$%s   +$%s/s" % [String(item.get("r", "")).to_upper(), String(item.get("n", "")).substr(0, 34), _commas(int(item.get("price", 0))), _commas(int(item.get("inc", 0)))]
		l.modulate = col.lightened(0.2)
		n.add_child(l)
	return n

func _plot_in(p: Dictionary):
	var i := int(p.get("plot", -1))
	if i < 0 or i >= plots.size():
		return
	var owner = p.get("owner", null)
	p["lock_until"] = OS.get_ticks_msec() + int(p.get("locked", 0))
	plots[i] = p
	if i >= plot_nodes.size():
		return
	var pn: Dictionary = plot_nodes[i]
	for it in pn.items:
		if it != null and is_instance_valid(it):
			it.queue_free()
	pn.items = []
	pn.sign.text = ("YOUR BASE" if i == my_plot else String(p.get("name", ""))) if owner != null else "empty"
	pn.wall.visible = int(p.get("locked", 0)) > 0
	var slots = p.get("slots", [])
	if owner != null and slots is Array:
		for s in slots.size():
			var item = slots[s]
			if item is Dictionary:
				_catalog[String(item.get("s", ""))] = item
				var c := _card(item)
				c.translation = _slot_pos(i, s) + Vector3(0, 0.3, 0)
				world.add_child(c)
				pn.items.append(c)
			else:
				pn.items.append(null)

func _belt_add(b):
	if not (b is Dictionary) or not (b.get("item") is Dictionary):
		return
	var id := int(b.get("id", -1))
	if belt.has(id):
		return
	var item: Dictionary = b.item
	_catalog[String(item.get("s", ""))] = item
	var n := _card(item)
	world.add_child(n)
	belt[id] = {"item": item, "t0": OS.get_ticks_msec() - int(b.get("t", 0)), "node": n}

func _belt_gone(id: int):
	if belt.has(id):
		var b = belt[id]
		if is_instance_valid(b.node):
			b.node.queue_free()
		belt.erase(id)

func _belt_x(b: Dictionary) -> float:
	return -_belt_len() + (OS.get_ticks_msec() - int(b.t0)) / 1000.0 * float(layout.get("belt_speed", 3.0))

func _add_other(p):
	if not (p is Dictionary) or world == null:
		return
	var id := int(p.get("id", -1))
	if id == me or id < 0:
		return
	_drop_other(id)
	var node := Spatial.new()
	var model: Spatial = Gear.avatar_model(art, Siamese.avatar("astronaut"))
	node.add_child(model)
	node.add_child(art.spot(Color(0, 0, 0, 0.5), 1.3))
	var l := Label3D.new()
	l.text = String(p.get("name", "")).substr(0, 32)
	l.font = art.font(30, true)
	l.pixel_size = 0.008
	l.billboard = SpatialMaterial.BILLBOARD_ENABLED
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.translation = Vector3(0, float(model.get_meta("top")) + 0.35, 0)
	node.add_child(l)
	var pl = p.get("p", [])
	var to := Vector3()
	var yw := 0.0
	if pl is Array and pl.size() >= 4:
		to = Vector3(float(pl[0]), float(pl[1]), float(pl[2]))
		yw = float(pl[3])
	node.translation = to
	world.add_child(node)
	var o := {"node": node, "model": model, "label": l, "to": to, "yaw": yw, "carry": "", "carry_node": null, "stun": false, "t": 0.0, "walk": 0.0, "name": l.text}
	others[id] = o
	var c = p.get("carry", null)
	_set_carry(o, String(c) if typeof(c) == TYPE_STRING else "")

func _drop_other(id: int):
	if others.has(id):
		var o = others[id]
		if is_instance_valid(o.node):
			o.node.queue_free()
		others.erase(id)

func _set_carry(o: Dictionary, song: String):
	if String(o.carry) == song:
		return
	o.carry = song
	if o.carry_node != null and is_instance_valid(o.carry_node):
		o.carry_node.queue_free()
	o.carry_node = null
	if song != "":
		var c := _card(_catalog.get(song, {"r": "common", "n": song}), false)
		c.translation = Vector3(0, float(o.model.get_meta("top")) + 0.1, 0)
		o.node.add_child(c)
		o.carry_node = c

# --- every frame ---------------------------------------------------------------------

func _process(delta: float):
	if _closing:
		return
	var cs := get_tree().current_scene
	if cs != _menu_scene:
		leave()
		return
	if not joined:
		_join_t -= delta
		if _join_t <= 0.0:
			_join_t = 3.0
			_send({"type": "sm_join"}, true)
	elif _lm != null and _lm.has_method("_connected") and not _lm._connected():
		joined = false
		_say("Connection lost: joining again...", Color(1, 0.7, 0.5), 3.0)
	if joined and not paused:
		_move(delta)
		_send_t -= delta
		if _send_t <= 0.0:
			_send_t = 0.1
			_send({"type": "sm_pos", "p": [stepify(ppos.x, 0.01), stepify(ppos.y, 0.01), stepify(ppos.z, 0.01), stepify(yaw, 0.01)]})
		_prompt = _what_e()
	_animate(delta)
	_show(delta)
	var i := 0
	while i < _msgs.size():
		_msgs[i][2] -= delta
		if _msgs[i][2] <= 0.0:
			_msgs.remove(i)
		else:
			i += 1
	if _sell_t > 0.0:
		_sell_t -= delta
		if _sell_t <= 0.0:
			_sell_armed = -1
	hud.update()

func _forward() -> Vector3:
	return Vector3(-sin(yaw), 0, -cos(yaw))

func _move(delta: float):
	yaw -= look.x
	pitch = clamp(pitch - look.y, -1.3, 1.1)
	look = Vector2()
	var stunned := OS.get_ticks_msec() < stun_until
	var m := Vector2()
	if _keys.get(KEY_W, false) or _keys.get(KEY_UP, false):
		m.y += 1.0
	if _keys.get(KEY_S, false) or _keys.get(KEY_DOWN, false):
		m.y -= 1.0
	if _keys.get(KEY_D, false) or _keys.get(KEY_RIGHT, false):
		m.x += 1.0
	if _keys.get(KEY_A, false) or _keys.get(KEY_LEFT, false):
		m.x -= 1.0
	var f := _forward()
	var r := Vector3(cos(yaw), 0, -sin(yaw))
	var want := f * m.y + r * m.x
	if want.length() > 1.0:
		want = want.normalized()
	var speed := STUN_SPEED if stunned else (CARRY_SPEED if carry_item != "" else SPEED)
	var np := ppos + want * speed * delta
	if ppos.y <= 0.0 and _keys.get(KEY_SPACE, false) and not stunned:
		vy = 8.0
	vy -= G * delta
	np.y = max(0.0, ppos.y + vy * delta)
	if np.y <= 0.0:
		vy = 0.0
	np.x = clamp(np.x, -58.0, 58.0)
	np.z = clamp(np.z, -38.0, 38.0)
	# (a locked base that is not yours: kept out)
	var h := _half()
	for i in plots.size():
		if i == my_plot or plots[i].get("owner") == null or OS.get_ticks_msec() >= int(plots[i].get("lock_until", 0)):
			continue
		var sp := _plot_spot(i)
		if abs(np.x - sp.x) <= h + 0.3 and abs(np.z - sp.y) <= h + 0.3:
			np = Vector3(ppos.x, np.y, ppos.z)
	ppos = np
	_self_walk = lerp(_self_walk, clamp(want.length() * speed / 6.0, 0.0, 1.0), min(1.0, delta * 8.0))

# what E would do now ("" for nothing): buy the nearest map on the conveyor, or take one from another base
func _what_e() -> String:
	var b = _near_belt()
	if b != null:
		var it: Dictionary = belt[b].item
		return "E  Buy %s  ($%s, +$%s/s)" % [String(it.get("n", "")).substr(0, 30), _commas(int(it.get("price", 0))), _commas(int(it.get("inc", 0)))]
	var g = _near_grab()
	if g != null:
		var it2 = plots[g[0]].slots[g[1]]
		if OS.get_ticks_msec() < int(plots[g[0]].get("lock_until", 0)):
			return "Locked"
		return "E  Steal %s" % String(it2.get("n", "")).substr(0, 30)
	var s := _near_own()
	if s >= 0:
		return "X X  Sell for $%s" % _commas(int(plots[my_plot].slots[s].get("price", 0)) / 2)
	return ""

func _near_belt():
	var best = null
	var bd := REACH
	for id in belt:
		var d: float = Vector2(ppos.x - _belt_x(belt[id]), ppos.z).length()
		if d < bd:
			bd = d
			best = id
	return best

func _near_grab():
	if carry_item != "":
		return null
	var best = null
	var bd := REACH - 0.3
	for i in plots.size():
		if i == my_plot or plots[i].get("owner") == null:
			continue
		var slots = plots[i].get("slots", [])
		if not (slots is Array):
			continue
		for s in slots.size():
			if not (slots[s] is Dictionary):
				continue
			var d: float = Vector2(ppos.x, ppos.z).distance_to(Vector2(_slot_pos(i, s).x, _slot_pos(i, s).z))
			if d < bd:
				bd = d
				best = [i, s]
	return best

func _near_own() -> int:
	if my_plot < 0 or my_plot >= plots.size():
		return -1
	var slots = plots[my_plot].get("slots", [])
	if not (slots is Array):
		return -1
	for s in slots.size():
		if slots[s] is Dictionary and Vector2(ppos.x, ppos.z).distance_to(Vector2(_slot_pos(my_plot, s).x, _slot_pos(my_plot, s).z)) < 2.0:
			return s
	return -1

func _press_e():
	var b = _near_belt()
	if b != null:
		_send({"type": "sm_buy", "id": int(b)})
		return
	var g = _near_grab()
	if g != null:
		_send({"type": "sm_grab", "plot": int(g[0]), "slot": int(g[1])})

func _press_f():
	var best = null
	var bd := HIT_REACH
	for id in others:
		var d: float = Vector2(ppos.x, ppos.z).distance_to(Vector2(others[id].to.x, others[id].to.z))
		if d < bd:
			bd = d
			best = id
	_self_t += 0.6 # (a swing)
	if best != null:
		_send({"type": "sm_hit", "id": int(best)})
	_play("whistle")

func _press_x():
	var s := _near_own()
	if s < 0:
		return
	if _sell_armed == s and _sell_t > 0.0:
		_send({"type": "sm_sell", "slot": s})
		_sell_armed = -1
	else:
		_sell_armed = s
		_sell_t = 1.5
		_say("Press X again to sell it.", Color(1, 0.85, 0.5), 1.5)

func _animate(delta: float):
	for id in belt.keys():
		var b = belt[id]
		var x := _belt_x(b)
		if x > _belt_len() + 1.0:
			_belt_gone(int(id))
			continue
		b.node.translation = Vector3(x, 0.3, 0)
		b.node.rotation.y += delta * 0.8
	for id in others:
		var o = others[id]
		if not is_instance_valid(o.node):
			continue
		var at: Vector3 = o.node.translation
		var step: Vector3 = (o.to - at) * min(1.0, delta * 10.0)
		if at.distance_to(o.to) > 10.0:
			step = o.to - at
		o.node.translation = at + step
		var sp: float = Vector2(step.x, step.z).length() / max(delta, 0.001)
		o.walk = lerp(o.walk, clamp(sp / 4.0, 0.0, 1.0), min(1.0, delta * 8.0))
		o.t += delta * (0.4 + o.walk)
		o.node.rotation = Vector3(0, lerp_angle(o.node.rotation.y, o.yaw, min(1.0, delta * 12.0)), 0.5 if o.stun else 0.0)
		Gear.pose(o.model, o.t, o.walk, 0.0)
		if o.carry_node != null and is_instance_valid(o.carry_node):
			o.carry_node.rotation.y += delta * 1.5
	for i in plots.size():
		if i < plot_nodes.size():
			plot_nodes[i].wall.visible = plots[i].get("owner") != null and OS.get_ticks_msec() < int(plots[i].get("lock_until", 0))

func _show(delta: float):
	var eye := ppos + Vector3(0, EYE, 0)
	var d := Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
	if third:
		var back: Vector3 = eye - d * 5.0 + Vector3(0, 1.2, 0)
		back.y = max(back.y, 0.5)
		cam.look_at_from_position(back, eye + d * 6.0, Vector3.UP)
	else:
		cam.translation = eye
		cam.rotation = Vector3(pitch, yaw, 0)
	# you, in third person (carrying what you took)
	if _self == null:
		_self = Spatial.new()
		_self_model = Gear.avatar_model(art, Siamese.avatar("astronaut"))
		_self.add_child(_self_model)
		_self.add_child(art.spot(Color(0, 0, 0, 0.5), 1.3))
		vp.add_child(_self)
	_self.visible = third and joined
	_self.translation = ppos
	_self.rotation = Vector3(0, yaw, 0.5 if OS.get_ticks_msec() < stun_until else 0.0)
	_self_t += delta * (0.4 + _self_walk)
	Gear.pose(_self_model, _self_t, _self_walk, pitch)
	if carry_item != "":
		if carry_node == null or not is_instance_valid(carry_node) or carry_node.get_meta("s") != carry_item:
			if carry_node != null and is_instance_valid(carry_node):
				carry_node.queue_free()
			carry_node = _card(_catalog.get(carry_item, {"r": "common", "n": carry_item}), false)
			carry_node.set_meta("s", carry_item)
			_self.add_child(carry_node)
		carry_node.translation = Vector3(0, float(_self_model.get_meta("top")) + 0.1, 0)
		carry_node.visible = third
	elif carry_node != null and is_instance_valid(carry_node):
		carry_node.queue_free()
		carry_node = null

# --- the screen ----------------------------------------------------------------------

func _say(text: String, col: Color, secs: float):
	_msgs.append([text, col, secs])
	while _msgs.size() > 4:
		_msgs.pop_front()

func _play(name: String):
	var s = art.sound(name)
	if s != null:
		_snd.stream = s
		_snd.volume_db = -8.0
		_snd.play()

static func _commas(n: int) -> String:
	var s := str(abs(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3, 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out

func _draw_hud():
	var W := hud.rect_size.x
	var H := hud.rect_size.y
	var k: float = max(0.6, H / 720.0)
	var big = art.font(int(34 * k), true)
	var mid = art.font(int(18 * k), true)
	var small = art.font(int(14 * k))
	# cash
	hud.draw_rect(Rect2(14 * k, 14 * k, 300 * k, 92 * k), Color(0, 0, 0, 0.45))
	hud.draw_string(big, Vector2(26 * k, 52 * k), "$" + _commas(cash), Color("7dff9a"))
	hud.draw_string(mid, Vector2(26 * k, 78 * k), "+$%s/s" % _commas(inc), Color("c8ffd2"))
	hud.draw_string(small, Vector2(26 * k, 98 * k), "stolen %d   robbed %d   bought %d" % [int(stats.get("stolen", 0)), int(stats.get("robbed", 0)), int(stats.get("bought", 0))], Color(1, 1, 1, 0.75))
	# your lock
	var lock_txt := ""
	if my_plot >= 0 and my_plot < plots.size() and OS.get_ticks_msec() < int(plots[my_plot].get("lock_until", 0)):
		lock_txt = "Base locked %ds" % int(ceil((int(plots[my_plot].lock_until) - OS.get_ticks_msec()) / 1000.0))
	elif lock_wait > 0.5:
		lock_txt = "Lock ready in %ds" % int(ceil(lock_wait))
	else:
		lock_txt = "L  Lock your base (60s)"
	hud.draw_string(mid, Vector2(26 * k, 132 * k), lock_txt, Color("ffb0b0") if lock_txt.begins_with("Base") else Color(1, 1, 1, 0.85))
	# who is here, by income
	var rows := []
	for i in plots.size():
		var p: Dictionary = plots[i]
		if p.get("owner") == null:
			continue
		var t := 0
		var slots = p.get("slots", [])
		if slots is Array:
			for it in slots:
				if it is Dictionary:
					t += int(it.get("inc", 0))
		rows.append([t, "YOU" if i == my_plot else String(p.get("name", ""))])
	rows.sort_custom(self, "_by_first")
	var y := 34 * k
	hud.draw_rect(Rect2(W - 260 * k, 14 * k, 246 * k, (30 + rows.size() * 22) * k), Color(0, 0, 0, 0.45))
	hud.draw_string(small, Vector2(W - 248 * k, y), "INCOME HERE", Color(1, 0.85, 0.4))
	for r in rows:
		y += 22 * k
		hud.draw_string(small, Vector2(W - 248 * k, y), "%s   +$%s/s" % [String(r[1]).substr(0, 16), _commas(int(r[0]))], Color(1, 1, 1))
	# crosshair, what E does, messages
	hud.draw_circle(Vector2(W / 2, H / 2), 2.5 * k, Color(1, 1, 1, 0.8))
	if _prompt != "":
		var pw: float = mid.get_string_size(_prompt).x
		hud.draw_rect(Rect2(W / 2 - pw / 2 - 12 * k, H * 0.72 - 26 * k, pw + 24 * k, 36 * k), Color(0, 0, 0, 0.55))
		hud.draw_string(mid, Vector2(W / 2 - pw / 2, H * 0.72), _prompt, Color(1, 1, 1))
	if carry_item != "":
		var ct := "Carrying %s: get it home!" % String(_catalog.get(carry_item, {}).get("n", "a map")).substr(0, 30)
		var cw: float = mid.get_string_size(ct).x
		hud.draw_string(mid, Vector2(W / 2 - cw / 2, H * 0.2), ct, Color("ffe27a"))
	var my := H * 0.28
	for m in _msgs:
		var tw: float = mid.get_string_size(m[0]).x
		var c: Color = m[1]
		c.a = clamp(float(m[2]), 0.0, 1.0)
		hud.draw_string(mid, Vector2(W / 2 - tw / 2, my), m[0], c)
		my += 26 * k
	hud.draw_string(small, Vector2(14 * k, H - 14 * k), "WASD walk  mouse look  space jump  E buy/steal  F hit  L lock  X X sell  C camera  Esc menu", Color(1, 1, 1, 0.6))

func _by_first(a, b) -> bool:
	return int(a[0]) > int(b[0])

# --- keys and mouse --------------------------------------------------------------------

func _input(ev):
	if _closing:
		return
	if ev is InputEventKey:
		get_tree().set_input_as_handled()
		if ev.echo:
			return
		var sc: int = ev.physical_scancode if ev.physical_scancode != 0 else ev.scancode
		_keys[sc] = ev.pressed
		if not ev.pressed:
			return
		if sc == KEY_ESCAPE:
			_set_paused(not paused)
		elif paused or not joined:
			return
		elif sc == KEY_E:
			_press_e()
		elif sc == KEY_F:
			_press_f()
		elif sc == KEY_L:
			_send({"type": "sm_lock"})
		elif sc == KEY_X:
			_press_x()
		elif sc == KEY_C:
			third = not third
		return
	if paused:
		return
	if ev is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		look += ev.relative * 0.0025
	elif ev is InputEventMouseButton and ev.pressed:
		if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
			_grab(true)
		elif ev.button_index == BUTTON_LEFT:
			_press_f()

func _set_paused(on: bool):
	paused = on
	_keys.clear()
	_grab(not on)
	if _pause != null:
		_pause.queue_free()
		_pause = null
	if not on:
		return
	_pause = ColorRect.new()
	_pause.color = Color(0, 0, 0, 0.7)
	_pause.anchor_right = 1.0
	_pause.anchor_bottom = 1.0
	add_child(_pause)
	var cc := CenterContainer.new()
	cc.anchor_right = 1.0
	cc.anchor_bottom = 1.0
	_pause.add_child(cc)
	var v := VBoxContainer.new()
	v.add_constant_override("separation", 12)
	cc.add_child(v)
	var t := Label.new()
	t.text = "STEAL A MAP"
	t.align = Label.ALIGN_CENTER
	t.add_font_override("font", art.font(40, true))
	t.add_color_override("font_color", Color("ffd23c"))
	v.add_child(t)
	var sub := Label.new()
	sub.text = "earned $%s in all    stolen %d    robbed %d" % [_commas(int(stats.get("earned", 0))), int(stats.get("stolen", 0)), int(stats.get("robbed", 0))]
	sub.align = Label.ALIGN_CENTER
	sub.add_font_override("font", art.font(16))
	v.add_child(sub)
	for b in [["RESUME", "_p_resume"], ["LEAVE", "leave"]]:
		var btn := Button.new()
		btn.text = b[0]
		btn.rect_min_size = Vector2(320, 50)
		btn.add_font_override("font", art.font(20, true))
		btn.connect("pressed", self, b[1])
		v.add_child(btn)

func _p_resume():
	_set_paused(false)
