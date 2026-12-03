extends "res://scripts/siamese/SdScene.gd"

# Siamese Dungeon: the hall. A stone room: at its far end a gate with five
# locks and, floating in front of it on two wings, the face. Along the other
# walls five portals, one to each world. The face explains the place the first
# time; with all five keis the locks open with a click each, the gate slides
# apart, and behind it is nothing.

const Siamese = preload("res://scripts/siamese/Siamese.gd")
const Gear = preload("res://scripts/siamese/SdGear.gd")

const HX := 15.0
const HZ := 12.0
const HH := 8.0
const PORTALS := [
	[Vector3(-14.3, 0, -3.5), PI * 0.5],
	[Vector3(-14.3, 0, 5.0), PI * 0.5],
	[Vector3(0, 0, 11.3), PI],
	[Vector3(14.3, 0, 5.0), -PI * 0.5],
	[Vector3(14.3, 0, -3.5), -PI * 0.5],
	[Vector3(5.2, 0, 11.3), PI]] # (the sixth: endless mode)
const SHOP := Vector3(-4.6, 0, 10.6) # the stall
const STAND := Vector3(-11.4, 0, 8.6) # where what you wear and hold is shown
const UPS := Vector3(10.6, 0, 10.6) # Breckens Upgrades: the stall with the cat
const PUNCH := Vector3(10.6, 0, -10.7) # the Jarv a Punch machine

class Clickable:
	var tpos := Vector3()
	var trad := 0.5
	var what := ""
	var i := 0
	func shot(_d, _p):
		pass

var npc: Spatial
var _wings := []
var _npc_t := 0.0
var _npc := Clickable.new()
var _locks := []
var _lock_nodes := []
var _lock_keis := []
var _portal_labels := []
var _orbs := []
var _doors := []
var _bar: Spatial
var _gate := 0.0 # 0 shut .. 1 open
var _gate_going := false
var _t := 0.0
var _aim = null
var _near := -1
var _ending := 0 # 0 not, 1 the gate is opening, 2 said
var _shop := Clickable.new()
var _keeper: Spatial
var _ups := Clickable.new()
var _brecken: Spatial
var _punch := Clickable.new()
var _punch_root: Spatial
var _punch_gun: Spatial = null
var _punch_id := ""
var _punch_rolls := []
var _punch_light: OmniLight
var _punch_zap := 0.0
var _stand: Spatial
var _stand_av: Spatial = null
var _stand_gun: Spatial = null
var _stand_what := ["", ""]

func _ready():
	gravity = 1.0
	bound_box = Rect2(-HX, -HZ, HX * 2.0, HZ * 2.0)
	var e: Environment = game.env
	e.background_color = Color("050408")
	e.ambient_light_color = Color("6a5f80")
	e.ambient_light_energy = 0.85
	e.fog_color = Color("0a0810")
	e.fog_depth_begin = 12.0
	e.fog_depth_end = 70.0

	var g: Array = art.ground("hub", [Color("3a3644"), Color("5a5566"), Color("26232e")], Color(0, 0, 0, 0), 11)
	var stone := SpatialMaterial.new()
	stone.albedo_texture = g[0]
	stone.uv1_scale = Vector3(6, 5, 1)
	stone.roughness = 0.95
	var wall := SpatialMaterial.new()
	wall.albedo_texture = g[0]
	wall.albedo_color = Color(0.72, 0.68, 0.8)
	wall.uv1_scale = Vector3(5, 2, 1)
	wall.roughness = 1.0
	var dark = art.mat(Color("17141d"))
	var gold = art.mat(Color("d9a93a"), 0.25)
	var iron = art.mat(Color("2b2a33"))
	add_child(art.part("cube", stone, Vector3(0, -0.25, 0), Vector3(HX * 2.0, 0.5, HZ * 2.0)))
	add_child(art.part("cube", dark, Vector3(0, HH + 0.25, 0), Vector3(HX * 2.0, 0.5, HZ * 2.0)))
	add_child(art.part("cube", wall, Vector3(-HX - 0.25, HH * 0.5, 0), Vector3(0.5, HH, HZ * 2.0)))
	add_child(art.part("cube", wall, Vector3(HX + 0.25, HH * 0.5, 0), Vector3(0.5, HH, HZ * 2.0)))
	add_child(art.part("cube", wall, Vector3(0, HH * 0.5, HZ + 0.25), Vector3(HX * 2.0, HH, 0.5)))
	# the far wall, with the gate's opening in it
	add_child(art.part("cube", wall, Vector3(-9.5, HH * 0.5, -HZ - 0.25), Vector3(11.0, HH, 0.5)))
	add_child(art.part("cube", wall, Vector3(9.5, HH * 0.5, -HZ - 0.25), Vector3(11.0, HH, 0.5)))
	add_child(art.part("cube", wall, Vector3(0, 7.0, -HZ - 0.25), Vector3(8.0, 2.0, 0.5)))
	# the room behind the gate: black, and empty
	var black = art.mat(Color("020203"))
	add_child(art.part("cube", black, Vector3(0, 3.0, -HZ - 6.3), Vector3(8.4, 6.4, 0.4)))
	add_child(art.part("cube", black, Vector3(-4.2, 3.0, -HZ - 3.2), Vector3(0.4, 6.4, 6.4)))
	add_child(art.part("cube", black, Vector3(4.2, 3.0, -HZ - 3.2), Vector3(0.4, 6.4, 6.4)))
	add_child(art.part("cube", black, Vector3(0, 6.2, -HZ - 3.2), Vector3(8.4, 0.4, 6.4)))
	add_child(art.part("cube", art.mat(Color("1b1922")), Vector3(0, -0.2, -HZ - 3.2), Vector3(8.4, 0.4, 6.4)))
	add_child(art.part("cube", art.mat(Color("2a2732")), Vector3(0, 0.5, -HZ - 3.4), Vector3(1.2, 1.0, 1.2)))
	var nothing := _label("NOTHING", 30, Color(1, 1, 1, 0.8))
	nothing.translation = Vector3(0, 1.75, -HZ - 3.4)
	nothing.pixel_size = 0.012
	add_child(nothing)

	# pillars, and torches on four of them
	for x in [-7.0, 7.0]:
		for z in [-6.0, 0.5, 7.0]:
			add_child(art.part("cyl", wall, Vector3(x, HH * 0.5, z), Vector3(1.4, HH, 1.4)))
			add_child(art.part("cyl", iron, Vector3(x, 0.25, z), Vector3(1.8, 0.5, 1.8)))
			solids.append([x, z, 0.75, HH])
			if z != 0.5:
				var tx: float = x - sign(x) * 0.85
				add_child(art.part("cube", iron, Vector3(tx, 3.0, z), Vector3(0.12, 0.5, 0.12)))
				add_child(art.part("sphere", art.mat(Color("ff9a2a"), 3.0), Vector3(tx, 3.4, z), Vector3(0.34, 0.46, 0.34)))
				var l := OmniLight.new()
				l.translation = Vector3(tx - sign(x) * 0.4, 3.6, z)
				l.light_color = Color("ffa040")
				l.light_energy = 1.5
				l.omni_range = 13.0
				l.set_meta("torch", true)
				add_child(l)
	var glow := OmniLight.new()
	glow.translation = Vector3(0, 4.5, -8.0)
	glow.light_color = Color("fff0c0")
	glow.light_energy = 1.1
	glow.omni_range = 12.0
	add_child(glow)

	# the gate: two slabs, a bar across them with the five locks
	for sx in [-1.0, 1.0]:
		var door := Spatial.new()
		door.translation = Vector3(sx * 2.0, 3.0, -HZ + 0.05)
		door.add_child(art.part("cube", iron, Vector3(), Vector3(4.0, 6.0, 0.35)))
		for yy in [-2.2, 0.0, 2.2]:
			door.add_child(art.part("cube", gold, Vector3(0, yy, 0.19), Vector3(3.7, 0.12, 0.04)))
		door.add_child(art.part("cube", gold, Vector3(-sx * 1.9, 0, 0.19), Vector3(0.1, 5.8, 0.04)))
		add_child(door)
		_doors.append(door)
	add_child(art.part("cube", gold, Vector3(-4.15, 3.0, -HZ + 0.1), Vector3(0.3, 6.3, 0.5)))
	add_child(art.part("cube", gold, Vector3(4.15, 3.0, -HZ + 0.1), Vector3(0.3, 6.3, 0.5)))
	add_child(art.part("cube", gold, Vector3(0, 6.15, -HZ + 0.1), Vector3(8.6, 0.3, 0.5)))
	_bar = Spatial.new()
	_bar.translation = Vector3(0, 1.7, -HZ + 0.4)
	_bar.add_child(art.part("cube", art.mat(Color("3a3844")), Vector3(), Vector3(7.6, 1.0, 0.3)))
	add_child(_bar)
	for i in 5:
		var x: float = (i - 2) * 1.45
		var col: Color = Siamese.PLANETS[i].kei
		var lock := Spatial.new()
		lock.translation = Vector3(x, 0, 0.17)
		lock.add_child(art.part("cube", art.mat(col.darkened(0.25), 0.3), Vector3(), Vector3(0.9, 0.9, 0.06)))
		lock.add_child(art.part("cube", art.mat(Color("15141a")), Vector3(0, 0, 0.02), Vector3(0.74, 0.74, 0.06)))
		lock.add_child(art.part("cyl", black, Vector3(0, 0.1, 0.05), Vector3(0.24, 0.04, 0.24), Vector3(PI * 0.5, 0, 0)))
		lock.add_child(art.part("cube", black, Vector3(0, -0.12, 0.05), Vector3(0.1, 0.3, 0.02)))
		_bar.add_child(lock)
		_lock_nodes.append(lock)
		var kq = art.part("quad", art.pic_mat(art.keis[i]), Vector3(0, 0, 0.12), Vector3(0.8, 0.8, 0.8))
		kq.visible = game.data.open[i]
		lock.add_child(kq)
		_lock_keis.append(kq)
		var c := Clickable.new()
		c.what = "lock"
		c.i = i
		c.trad = 0.6
		c.tpos = Vector3(x, 1.7, -HZ + 0.6)
		_locks.append(c)
		targets.append(c)

	# the face
	npc = Spatial.new()
	npc.translation = Vector3(0, 2.4, -7.6)
	add_child(npc)
	npc.add_child(art.part("quad", art.pic_mat(art.face), Vector3(), Vector3(1.7, 1.7, 1.7)))
	var wm = art.pic_mat(art.wing)
	for sx in [-1.0, 1.0]:
		var hinge := Spatial.new()
		hinge.translation = Vector3(sx * 0.62, 0.1, -0.06)
		var w = art.part("quad", wm, Vector3(sx * 0.95, 0.45, 0), Vector3(sx * 2.0, 2.0, 2.0))
		hinge.add_child(w)
		npc.add_child(hinge)
		_wings.append(hinge)
	var halo = art.part("cyl", art.mat(Color("ffe27a"), 2.5), Vector3(0, 1.15, 0), Vector3(1.0, 0.03, 1.0))
	npc.add_child(halo)
	_npc.what = "npc"
	_npc.trad = 1.1
	targets.append(_npc)

	# the portals
	for i in 5:
		var P: Dictionary = Siamese.PLANETS[i]
		var root := Spatial.new()
		root.translation = PORTALS[i][0]
		root.rotation.y = PORTALS[i][1]
		add_child(root)
		root.add_child(art.part("cube", iron, Vector3(-1.45, 2.2, 0), Vector3(0.5, 4.4, 0.6)))
		root.add_child(art.part("cube", iron, Vector3(1.45, 2.2, 0), Vector3(0.5, 4.4, 0.6)))
		root.add_child(art.part("cube", iron, Vector3(0, 4.6, 0), Vector3(3.6, 0.5, 0.7)))
		root.add_child(art.part("cube", art.mat(P.kei, 1.2), Vector3(0, 4.6, 0.36), Vector3(3.2, 0.12, 0.04)))
		var cleared := false # (a world whose kei you have can be played again)
		var sw = art.part("quad", art.portal_mat(P.kei, P.sky.lightened(0.1)) if not cleared else art.mat(Color("0c0b10")), Vector3(0, 2.2, 0.1), Vector3(2.5, 4.2, 1.0))
		root.add_child(sw)
		var orb = art.part("ball", art.mat(P.ground[1].linear_interpolate(P.kei, 0.35), 0.35), Vector3(0, 5.7, 0.2), Vector3.ONE * 1.1)
		root.add_child(orb)
		_orbs.append(orb)
		if not cleared:
			var pl := OmniLight.new()
			pl.translation = Vector3(0, 2.2, 1.6)
			pl.light_color = P.kei
			pl.light_energy = 0.9
			pl.omni_range = 6.0
			root.add_child(pl)
		var lb := _label(P.name, 44, P.kei.lightened(0.3))
		lb.translation = Vector3(0, 7.0, 0.3)
		root.add_child(lb)
		var st := _label("", 22, Color(1, 1, 1, 0.85))
		st.translation = Vector3(0, 6.55, 0.3)
		root.add_child(st)
		st.text = _portal_text(i)
		_portal_labels.append(st)

	# the sixth portal: endless mode
	var E: Dictionary = Siamese.ENDLESS
	var er := Spatial.new()
	er.translation = PORTALS[5][0]
	er.rotation.y = PORTALS[5][1]
	add_child(er)
	er.add_child(art.part("cube", iron, Vector3(-1.45, 2.2, 0), Vector3(0.5, 4.4, 0.6)))
	er.add_child(art.part("cube", iron, Vector3(1.45, 2.2, 0), Vector3(0.5, 4.4, 0.6)))
	er.add_child(art.part("cube", iron, Vector3(0, 4.6, 0), Vector3(3.6, 0.5, 0.7)))
	er.add_child(art.part("cube", art.mat(E.kei, 1.2), Vector3(0, 4.6, 0.36), Vector3(3.2, 0.12, 0.04)))
	er.add_child(art.part("quad", art.portal_mat(E.kei, Color("1a0a3a")), Vector3(0, 2.2, 0.1), Vector3(2.5, 4.2, 1.0)))
	var epl := OmniLight.new()
	epl.translation = Vector3(0, 2.2, 1.6)
	epl.light_color = E.kei
	epl.light_energy = 0.9
	epl.omni_range = 6.0
	er.add_child(epl)
	var elb := _label("ENDLESS", 44, Color("d8c8ff"))
	elb.translation = Vector3(0, 5.75, 0.3)
	er.add_child(elb)
	var est := _label(_portal_text(5), 22, Color(1, 1, 1, 0.85))
	est.translation = Vector3(0, 5.3, 0.3)
	er.add_child(est)
	_portal_labels.append(est)

	# the shop: a stall with Jarvis (the coin) behind it, and a stand beside it
	var wood = art.mat(Color("5a3a22"))
	var sr := Spatial.new()
	sr.translation = SHOP
	add_child(sr)
	sr.add_child(art.part("cube", wood, Vector3(0, 0.55, 0), Vector3(3.2, 1.1, 0.8)))
	sr.add_child(art.part("cube", gold, Vector3(0, 1.12, 0), Vector3(3.4, 0.08, 1.0)))
	for sx in [-1.0, 1.0]:
		sr.add_child(art.part("cube", wood, Vector3(sx * 1.55, 1.9, 0.3), Vector3(0.14, 3.8, 0.14)))
	sr.add_child(art.part("cube", art.mat(Color("8a1c16")), Vector3(0, 3.75, 0.1), Vector3(3.6, 0.5, 1.3), Vector3(-0.2, 0, 0)))
	sr.add_child(art.part("cube", gold, Vector3(0, 3.5, -0.52), Vector3(3.6, 0.08, 0.08)))
	for i in 3:
		sr.add_child(art.part("quad", art.pic_mat(art.coin), Vector3(-1.0 + i * 1.0, 1.42, -0.15), Vector3(0.44, 0.44, 0.44), Vector3(0, PI, 0)))
	var board := _label("JARVIS SHOP", 40, Color("ffd23c"))
	board.translation = Vector3(0, 4.45, 0)
	sr.add_child(board)
	var board2 := _label("guns and avatars", 20, Color(1, 1, 1, 0.8))
	board2.translation = Vector3(0, 4.05, 0)
	sr.add_child(board2)
	_keeper = Spatial.new()
	_keeper.translation = Vector3(0, 2.3, 0.5)
	_keeper.add_child(art.part("quad", art.sprite_mat(art.coin), Vector3(), Vector3(1.5, 1.5, 1.5)))
	sr.add_child(_keeper)
	var sl := OmniLight.new()
	sl.translation = Vector3(0, 2.6, -1.6)
	sl.light_color = Color("ffd88a")
	sl.light_energy = 1.2
	sl.omni_range = 7.0
	sr.add_child(sl)
	solids.append([SHOP.x - 0.9, SHOP.z, 0.8, 1.2])
	solids.append([SHOP.x + 0.9, SHOP.z, 0.8, 1.2])
	_shop.what = "shop"
	_shop.trad = 1.5
	_shop.tpos = SHOP + Vector3(0, 1.7, 0.2)
	targets.append(_shop)
	_stand = Spatial.new()
	_stand.translation = STAND
	add_child(_stand)
	_stand.add_child(art.part("cyl", iron, Vector3(0, 0.15, 0), Vector3(2.2, 0.3, 2.2)))
	_stand.add_child(art.part("cyl", art.mat(Color("7a5a1c")), Vector3(0, 0.31, 0), Vector3(2.0, 0.04, 2.0)))
	_stand.add_child(art.part("cyl", art.mat(Color("2b2a33")), Vector3(0, 0.32, 0), Vector3(1.8, 0.04, 1.8)))
	var stl := OmniLight.new()
	stl.translation = Vector3(1.2, 3.0, -2.2)
	stl.light_color = Color("fff0d8")
	stl.light_energy = 0.9
	stl.omni_range = 8.0
	_stand.add_child(stl)
	solids.append([STAND.x, STAND.z, 1.1, 2.4])
	show_on_stand("", "")
	_build_ups(wood, gold)
	_build_punch(iron, gold)

	if _all_open():
		_gate = 1.0
		_ending = 2
	_place_gate()

# Breckens Upgrades: a second stall, purple, and behind its counter the cat
func _build_ups(wood, gold):
	var sr := Spatial.new()
	sr.translation = UPS
	add_child(sr)
	var cloth = art.mat(Color("4a2a7a"))
	sr.add_child(art.part("cube", wood, Vector3(0, 0.55, 0), Vector3(3.2, 1.1, 0.8)))
	sr.add_child(art.part("cube", art.mat(Color("b89aff"), 0.3), Vector3(0, 1.12, 0), Vector3(3.4, 0.08, 1.0)))
	for sx in [-1.0, 1.0]:
		sr.add_child(art.part("cube", wood, Vector3(sx * 1.55, 1.9, 0.3), Vector3(0.14, 3.8, 0.14)))
	sr.add_child(art.part("cube", cloth, Vector3(0, 3.75, 0.1), Vector3(3.6, 0.5, 1.3), Vector3(-0.2, 0, 0)))
	sr.add_child(art.part("cube", gold, Vector3(0, 3.5, -0.52), Vector3(3.6, 0.08, 0.08)))
	# (what he sells, on the counter: a few glowing bottles)
	var cols := [Color("ff5a4a"), Color("ffd23c"), Color("4dff6a"), Color("4ab8ff"), Color("ff4ad0")]
	for i in cols.size():
		var bx: float = -1.2 + i * 0.6
		sr.add_child(art.part("cyl", art.mat(cols[i], 1.4), Vector3(bx, 1.3, -0.12), Vector3(0.16, 0.26, 0.16)))
		sr.add_child(art.part("cyl", art.mat(Color("2b2a33")), Vector3(bx, 1.47, -0.12), Vector3(0.07, 0.1, 0.07)))
	_brecken = Spatial.new()
	_brecken.translation = Vector3(0, 2.25, 0.55)
	_brecken.add_child(art.part("quad", art.sprite_mat(art.brecken), Vector3(), Vector3(1.75, 2.24, 1.0)))
	sr.add_child(_brecken)
	var board := _label("BRECKENS UPGRADES", 38, Color("d8c8ff"))
	board.translation = Vector3(0, 4.45, 0)
	sr.add_child(board)
	var board2 := _label("damage, coins, speed and more", 20, Color(1, 1, 1, 0.8))
	board2.translation = Vector3(0, 4.05, 0)
	sr.add_child(board2)
	var sl := OmniLight.new()
	sl.translation = Vector3(0, 2.7, -1.6)
	sl.light_color = Color("cdb8ff")
	sl.light_energy = 1.2
	sl.omni_range = 7.0
	sr.add_child(sl)
	solids.append([UPS.x - 0.9, UPS.z, 0.8, 1.2])
	solids.append([UPS.x + 0.9, UPS.z, 0.8, 1.2])
	_ups.what = "ups"
	_ups.trad = 1.6
	_ups.tpos = UPS + Vector3(0, 1.8, 0.2)
	targets.append(_ups)

# Jarv a Punch: a heavy machine against the far wall. A lit chamber in its
# middle (the gun that is picked turns in it), two rollers on top, pipes.
func _build_punch(iron, gold):
	var pr := Spatial.new()
	pr.translation = PUNCH
	add_child(pr)
	_punch_root = pr
	var hull = art.mat(Color("3a1c4a"))
	var pink = art.mat(Color("ff4ad0"), 2.2)
	pr.add_child(art.part("cube", iron, Vector3(0, 0.2, 0), Vector3(3.4, 0.4, 1.7)))
	pr.add_child(art.part("cube", hull, Vector3(0, 0.75, 0), Vector3(3.0, 0.9, 1.4)))
	pr.add_child(art.part("cube", gold, Vector3(0, 1.22, 0), Vector3(3.1, 0.06, 1.5)))
	# (the chamber: open to the front, glowing inside)
	for sx in [-1.0, 1.0]:
		pr.add_child(art.part("cube", hull, Vector3(sx * 1.15, 1.85, 0), Vector3(0.7, 1.2, 1.4)))
		pr.add_child(art.part("cube", gold, Vector3(sx * 0.79, 1.85, 0.69), Vector3(0.06, 1.2, 0.06)))
	pr.add_child(art.part("cube", art.mat(Color("1a0a22")), Vector3(0, 1.85, -0.55), Vector3(1.6, 1.2, 0.3)))
	pr.add_child(art.part("cube", art.mat(Color("b02a8e"), 0.45), Vector3(0, 1.85, -0.38), Vector3(1.5, 1.1, 0.04)))
	pr.add_child(art.part("cube", hull, Vector3(0, 2.75, 0), Vector3(3.0, 0.6, 1.4)))
	pr.add_child(art.part("cube", gold, Vector3(0, 2.46, 0.69), Vector3(1.6, 0.06, 0.06)))
	pr.add_child(art.part("cube", gold, Vector3(0, 3.07, 0), Vector3(3.1, 0.06, 1.5)))
	for sx in [-1.0, 1.0]:
		var roll = art.part("cyl", art.mat(Color("d9a93a"), 0.3), Vector3(sx * 0.8, 3.45, 0), Vector3(0.6, 1.0, 0.6), Vector3(PI * 0.5, 0, 0))
		pr.add_child(roll)
		_punch_rolls.append(roll)
		pr.add_child(art.part("cube", iron, Vector3(sx * 0.8, 3.25, 0), Vector3(0.2, 0.4, 1.1)))
		pr.add_child(art.part("cyl", iron, Vector3(sx * 1.62, 1.7, -0.3), Vector3(0.16, 3.0, 0.16)))
		pr.add_child(art.part("ball", pink, Vector3(sx * 1.62, 3.3, -0.3), Vector3.ONE * 0.3))
	for i in 3:
		pr.add_child(art.part("quad", art.pic_mat(art.coin), Vector3(-0.9 + i * 0.9, 0.75, 0.71), Vector3(0.5, 0.5, 0.5)))
	var board := _label("JARV A PUNCH", 40, Color("ff8ae6"))
	board.translation = Vector3(0, 4.45, 0.3)
	pr.add_child(board)
	var board2 := _label("makes a gun of yours stronger", 20, Color(1, 1, 1, 0.8))
	board2.translation = Vector3(0, 4.05, 0.3)
	pr.add_child(board2)
	_punch_light = OmniLight.new()
	_punch_light.translation = Vector3(0, 2.0, 1.4)
	_punch_light.light_color = Color("ff6ad8")
	_punch_light.light_energy = 0.6
	_punch_light.omni_range = 5.5
	pr.add_child(_punch_light)
	solids.append([PUNCH.x - 0.85, PUNCH.z, 0.9, 3.2])
	solids.append([PUNCH.x + 0.85, PUNCH.z, 0.9, 3.2])
	_punch.what = "punch"
	_punch.trad = 1.7
	_punch.tpos = PUNCH + Vector3(0, 1.8, 0.4)
	targets.append(_punch)

# the gun that turns in the machine's chamber ("" for none); `flash`: it was just punched
func show_in_punch(id: String, flash: bool = false):
	if flash:
		_punch_zap = 1.0
	var key := "%s|%d" % [id, game.punched(id)]
	if key == _punch_id and _punch_gun != null:
		return
	if _punch_gun != null:
		_punch_gun.queue_free()
		_punch_gun = null
	_punch_id = key
	if id == "":
		return
	var G: Dictionary = game.gun_now(id)
	_punch_gun = Gear.gun_model(art, G)
	var size: float = float(G.look[0]) + float(G.look[1]) + (0.25 if bool(G.look[4]) else 0.0)
	_punch_gun.scale = Vector3.ONE * clamp(1.3 / size, 1.3, 3.4)
	_punch_gun.translation = Vector3(0, 1.85, 0.15)
	_punch_root.add_child(_punch_gun)

# what stands on the stand: your avatar holding your gun, or what is picked in the shop
func show_on_stand(what: String, id: String):
	if what == "punch":
		show_in_punch(id)
		return
	if what == "up":
		return
	var av: String = id if what == "avatar" else String(game.data.avatar)
	var gn: String = id if what == "gun" else String(game.gun.id)
	if _stand_av == null or _stand_what[0] != av:
		if _stand_av != null:
			_stand_av.queue_free()
		_stand_av = Gear.avatar_model(art, Siamese.avatar(av))
		_stand_av.translation = Vector3(0, 0.33, 0)
		_stand_av.rotation.y = 0.0
		_stand.add_child(_stand_av)
	if _stand_gun == null or _stand_what[1] != gn:
		if _stand_gun != null:
			_stand_gun.queue_free()
		_stand_gun = Gear.gun_model(art, Siamese.gun(gn))
		_stand.add_child(_stand_gun)
	_stand_what = [av, gn]
	# (a gun that is picked in the shop is held up in front, large; otherwise it turns beside the stand)
	if what == "gun":
		_stand_gun.translation = Vector3(0.75, 1.45, -1.5)
		_stand_gun.scale = Vector3.ONE * 2.0
	else:
		_stand_gun.translation = Vector3(1.5, 1.5, 0.4)
		_stand_gun.scale = Vector3.ONE * 3.0
	_stand_gun.visible = what != "avatar"

# where the eye is while the shop is open: in front of the stand, the stand to the right
func shop_view() -> Transform:
	var t := Transform()
	if game.shop_kind == "ups":
		# (the cat behind his counter)
		t.origin = UPS + Vector3(1.7, 2.0, -4.2)
		return t.looking_at(UPS + Vector3(1.5, 2.1, 0.5), Vector3.UP)
	if game.shop_kind == "punch":
		t.origin = PUNCH + Vector3(-1.75, 1.9, 4.6)
		return t.looking_at(PUNCH + Vector3(-1.55, 2.0, 0), Vector3.UP)
	t.origin = STAND + Vector3(1.45, 1.6, -3.3)
	return t.looking_at(STAND + Vector3(1.25, 1.3, 0), Vector3.UP)

func _label(text: String, size: int, col: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = art.font(size, true)
	l.pixel_size = 0.014
	l.modulate = col
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.billboard = SpatialMaterial.BILLBOARD_FIXED_Y
	return l

func _all_open() -> bool:
	for o in game.data.open:
		if not o:
			return false
	return true

# the first time in: the face explains
func arrive():
	if not game.data.intro:
		game.hud.say([
			"Oh. Somebody found the button.",
			"This is SIAMESE DUNGEON. Behind me is a gate with five locks. Five locks want five keis. That is K, E, I, S. I did not choose the spelling.",
			"You need to look all around the game for the 5 hidden keis. They are on Mercury, Venus, Mars, Uranus and Jupiter. The portals in this hall go there.",
			"Each world is full of things that want you gone, and a boss that is holding the kei. You get a pistol. Destroy all the enemies, destroy the boss, take the kei.",
			"What you destroy drops Jarvis coins. Jarvis has a stall at the back of this hall: better guns, and other things to look like. Other people wander in here too. Wave.",
			"Bring all five back here and click the locks. Something is behind the gate. Probably.",
			"It takes about five hours. Good luck."], [self, "_intro_done"])

func _intro_done():
	game.data.intro = true
	game.save_now()

func _talk():
	var n: int = game.keis_owned()
	if _ending == 2:
		game.hud.say(["There is still nothing in there.", "You can leave now. Esc, then Leave."])
	elif n >= 5:
		game.hud.say(["You have all five keis. Click the locks.", "And that was not me on Jupiter. That was another Siamese."])
	elif n == 0:
		game.hud.say(["No keis yet. Five portals, five worlds, five bosses, five keis.", "Walk into a portal. Mercury is the gentlest. Jupiter is not.", "Dying is not the end: you go back a wave, not a world."])
	else:
		var left := []
		for i in 5:
			if not game.data.keis[i]:
				left.append(Siamese.PLANETS[i].name.capitalize())
		game.hud.say(["%d of 5 keis. Still out there: %s." % [n, PoolStringArray(left).join(", ")]])

func _click_lock(i: int):
	if game.data.open[i]:
		return
	if game.keis_owned() < 5:
		game.hud.say(["That lock wants a kei, and you open them when you have all five. You have %d." % game.keis_owned()])
		return
	game.data.open[i] = true
	_lock_keis[i].visible = true
	game.sfx("unlock")
	game.puff(_locks[i].tpos, Siamese.PLANETS[i].kei, 1.6, 0.4)
	game.save_now()
	if _all_open():
		_ending = 1
		_gate_going = true
		game.sfx("roar", -8.0, 0.6)

func use_at(o: Vector3, d: Vector3) -> bool:
	var res := raycast(o, d, 9.0)
	var tg = res.target
	if tg == null:
		return false
	if game.hud.talking():
		return true
	if tg.what == "npc":
		_talk()
		return true
	if tg.what == "lock":
		if _ending == 0:
			_click_lock(tg.i)
		return true
	if tg.what == "shop":
		game.open_shop(true)
		return true
	if tg.what == "ups":
		game.open_shop(true, "ups")
		return true
	if tg.what == "punch":
		game.open_shop(true, "punch")
		return true
	return false

func prompt() -> String:
	if _aim != null:
		if _aim.what == "npc":
			return "click: talk"
		if _aim.what == "lock" and _ending == 0 and not game.data.open[_aim.i]:
			return "click: open the lock" if game.keis_owned() >= 5 else "a lock (%d of 5 keis)" % game.keis_owned()
		if _aim.what == "shop":
			return "click: the shop (you have %d Jarvis coins)" % int(game.data.coins)
		if _aim.what == "ups":
			return "click: Breckens Upgrades (damage, coins, speed and more, for good)"
		if _aim.what == "punch":
			return "click: Jarv a Punch (makes a gun you own stronger)"
	if _near == 5:
		return "ENDLESS MODE. It never ends: how far do you get? Walk in."
	if _near >= 0:
		var P: Dictionary = Siamese.PLANETS[_near]
		if game.data.keis[_near]:
			return "%s, %s. Its kei is yours: walk in to play it again." % [P.name, P.title]
		return "%s, %s. Walk in." % [P.name, P.title]
	return ""

# What a portal says under its name: where that world is. In multiplayer that
# is the server's word, the same for everybody (SdNet.spots); solo, your own.
func _portal_text(i: int) -> String:
	var together: bool = bool(game.multi) and game.net != null
	var pg = null
	var stage := 0
	if together:
		if not game.net.joined:
			return "asking the server..."
		pg = game.net.spots.get("p%d" % i)
		stage = int(pg.get("stage", 0)) if pg is Dictionary else 0
	elif i < 5:
		stage = int(game.data.stage[i])
		pg = game.data.prog[i]
	if i == 5:
		var best: String = "it never ends" if int(game.data.best) <= 0 else "your best: wave %d" % int(game.data.best)
		if together:
			return "everyone is on wave %d      %s" % [stage + 1, best]
		return best
	var s: String = "the boss is waiting" if stage >= Siamese.STAGES else "stage %d of %d" % [stage + 1, Siamese.STAGES]
	if stage < Siamese.STAGES and pg is Dictionary and int(pg.get("wave", 0)) > 1:
		s += ", wave %d" % int(pg.wave)
	if together:
		s = "everyone: " + s
	return s

# the server answered, or solo / multiplayer was chosen: the portals say where the worlds are
func net_role():
	for i in _portal_labels.size():
		if is_instance_valid(_portal_labels[i]):
			_portal_labels[i].text = _portal_text(i)

func hud_info() -> Dictionary:
	return {"title": "SIAMESE DUNGEON", "line": "", "boss": null}

func _place_gate():
	var k := _gate * _gate * (3.0 - 2.0 * _gate)
	_doors[0].translation.x = -2.0 - k * 3.6
	_doors[1].translation.x = 2.0 + k * 3.6
	_bar.translation.y = 1.7 + min(1.0, _gate * 3.0) * 6.5
	for c in _locks:
		c.tpos.y = _bar.translation.y

func step(dt: float):
	_t += dt
	_npc_t += dt
	var p: Vector3 = game.ppos
	# the face: up and down, wings, looking at you
	var base := Vector3(0, 2.4, -7.6)
	if _ending >= 1:
		base = Vector3(-5.2, 2.6, -8.6)
	npc.translation = npc.translation.linear_interpolate(base + Vector3(0, sin(_npc_t * 2.1) * 0.28, 0), min(1.0, dt * 2.0))
	npc.rotation.y = atan2(p.x - npc.translation.x, p.z - npc.translation.z)
	var flap := sin(_npc_t * 7.0) * 0.55
	_wings[0].rotation = Vector3(0, -flap - 0.2, 0.15)
	_wings[1].rotation = Vector3(0, flap + 0.2, -0.15)
	_npc.tpos = npc.translation
	for i in _orbs.size():
		_orbs[i].rotation.y = _t * 0.5 + i
	_keeper.translation.y = 2.3 + sin(_t * 1.7) * 0.18
	# (the cat sways a little; the machine's rollers turn, faster and brighter just after a punch)
	_brecken.translation.y = 2.25 + sin(_t * 1.3) * 0.04
	_brecken.rotation.z = sin(_t * 0.9) * 0.03
	_punch_zap = max(0.0, _punch_zap - dt * 0.8)
	for i in _punch_rolls.size():
		_punch_rolls[i].rotation.z += dt * (1.2 + _punch_zap * 26.0) * (1.0 if i == 0 else -1.0)
	_punch_light.light_energy = 0.6 + sin(_t * 3.0) * 0.12 + _punch_zap * 4.0
	if _punch_gun != null:
		_punch_gun.rotation.y = _t * (1.0 + _punch_zap * 14.0)
		if not game.shop_on or game.shop_kind != "punch":
			show_in_punch("")
	if _stand_av != null:
		_stand_av.rotation.y = sin(_t * 0.6) * 0.5 if not game.shop_on else _t * 0.9
	if _stand_gun != null:
		_stand_gun.rotation.y = _t * 1.1
	if _gate_going:
		_gate = min(1.0, _gate + dt / 3.5)
		_place_gate()
		if _gate >= 1.0:
			_gate_going = false
			_ending = 2
			game.data.done = true
			game.save_now()
			var secs := int(game.data.played)
			game.hud.banner("NOTHING", "you wasted your time", 6.0)
			game.hud.say([
				"...",
				"You receive: nothing.",
				"You wasted your time. %d hours and %d minutes of it." % [secs / 3600, (secs / 60) % 60],
				"The keis were nice though."])
	# what is aimed at (for the hint), and a portal that is walked into
	var res := raycast(game.eye(), game.aim_dir(), 9.0)
	_aim = res.target
	_near = -1
	for i in 6:
		var c: Vector3 = PORTALS[i][0]
		var dx: float = p.x - c.x
		var dz: float = p.z - c.z
		var d2 := dx * dx + dz * dz
		if d2 < (30.0 if i < 5 else 16.0):
			_near = i
			if d2 < 2.4 and not game.hud.talking():
				game.go("planet", i)
