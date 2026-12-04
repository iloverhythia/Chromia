extends Spatial

# Siamese Dungeon: one enemy. What it is comes from Siamese.KINDS (how it
# behaves, how much it takes and gives) and from the world it is on (its
# colours, how much tougher it is there). It is the enemy's picture standing
# up and facing you (see _build), walks on the flat ground by hand (no
# physics) and is hit as a ball (tpos, trad).
#
#   chase   walks at you and hits when close (a moment of wind-up: step back)
#   zig     the same, weaving
#   shoot   keeps its distance, strafes, spits slow shots
#   fly     circles overhead and shoots
#   bomb    runs at you, flashes, blows up (also when shot: it hurts its friends)
#   brute   slow, a lot of health, slams the ground around it
#   snipe   stands far off, charges up, one fast shot
#   charge  closes in, flashes, then runs straight through where you stood
#   lob     keeps far away and drops bursts on where you are going
#   blink   walks at you, and every few seconds is suddenly next to you
#   heal    hurts nobody: keeps away and mends the others (destroy it first)
#
# It goes for the nearest player (SdPlanet.foe_for). In another player's game
# it is a puppet: drawn where the host's game says it is (puppet_step), and a
# hit on it is sent to the host (SdPlanet.send_hit).

const Siamese = preload("res://scripts/siamese/Siamese.gd")

var planet
var game
var art
var kind := ""
var K := {}
var ai := ""
var pos := Vector3()
var vel := Vector3()
var hp := 1.0
var max_hp := 1.0
var dmg := 1.0
var spd := 1.0
var r := 0.5
var h := 1.0
var tpos := Vector3()
var trad := 0.5
var dead := false
var t := 0.0
var cd := 0.0
var wind := 0.0
var st := 0.0
var mode := 0
var side := 1.0
var side_t := 0.0
var spawn_t := 0.7
var run := Vector3() # (a charger: the way it is running)
var phase := 0.0
var _parts := []
var _flash := 0.0
var _white: Material
var _eye: MeshInstance = null
var _shadow: MeshInstance = null
var _wings := []
var tpos_y := 0.5
var _c0: Color
var _c1: Color
var uid := 0
var puppet := false
var foe_id := -1
var foe_t := 0.0
var last_by := -1 # (who hit it last: their coins)
var net_to := Vector3()
var net_rot := 0.0

func setup(planet_, kind_: String, at: Vector3, hp_scale: float, dmg_scale: float):
	planet = planet_
	game = planet.game
	art = planet.art
	kind = kind_
	K = Siamese.kind(kind)
	ai = K.ai
	r = K.r
	h = K.h
	max_hp = K.hp * hp_scale
	hp = max_hp
	dmg = K.dmg * dmg_scale
	spd = K.spd * planet.rng.randf_range(0.9, 1.1)
	pos = at
	if ai == "fly":
		pos.y = 2.8
	phase = planet.rng.randf() * TAU
	side = 1.0 if planet.rng.randf() < 0.5 else -1.0
	cd = planet.rng.randf_range(1.0, float(K.get("cd", 2.0)))
	if ai == "blink":
		side_t = planet.rng.randf_range(1.5, 3.0)
	trad = max(r, h * 0.5) * 1.05
	_c0 = planet.P.enemy[0]
	_c1 = planet.P.enemy[1]
	_build()
	translation = pos
	scale = Vector3.ONE * 0.05
	_aim_point()

func _aim_point():
	tpos = pos + Vector3(0, tpos_y, 0)

# what each kind looks like: [tint of the picture, how tall it stands (in its own heights), how many pictures]
const LOOKS := {
	"grunt": [Color(1, 1, 1), 1.25, 1],
	"runner": [Color(1.0, 0.72, 0.5), 1.35, 1],
	"spitter": [Color(0.66, 1.0, 0.55), 1.3, 1],
	"floater": [Color(0.68, 0.88, 1.0), 1.45, 1],
	"bomber": [Color(1.0, 0.42, 0.36), 1.4, 1],
	"brute": [Color(0.72, 0.56, 0.9), 1.25, 1],
	"splitter": [Color(0.55, 1.0, 0.86), 1.2, 2],
	"mite": [Color(0.55, 1.0, 0.86), 1.5, 1],
	"sniper": [Color(1.0, 0.6, 1.0), 1.3, 1],
	"charger": [Color(1.0, 0.86, 0.35), 1.2, 1],
	"mortar": [Color(0.62, 0.72, 0.62), 1.25, 1],
	"blinker": [Color(0.78, 0.55, 1.0), 1.3, 1],
	"healer": [Color(0.55, 1.0, 0.62), 1.25, 1],
	# (the second base's: darker, and a crown of lit spikes)
	"stalker": [Color(1.0, 0.5, 0.3), 1.3, 1],
	"gunner": [Color(0.45, 0.85, 0.4), 1.3, 1],
	"drone": [Color(0.45, 0.7, 1.0), 1.4, 1],
	"titan": [Color(0.55, 0.35, 0.8), 1.25, 1],
	"hive": [Color(0.35, 0.85, 0.7), 1.2, 3],
	"lancer": [Color(0.9, 0.4, 0.9), 1.3, 1],
	"crusher": [Color(1.0, 0.7, 0.2), 1.2, 1],
	"howitzer": [Color(0.45, 0.6, 0.45), 1.25, 1],
	"wraith": [Color(0.6, 0.4, 1.0), 1.3, 1],
}
# (which of the first kinds a second base's kind is dressed like)
const LOOK_AS := {"stalker": "runner", "gunner": "spitter", "drone": "floater", "titan": "brute", "hive": "splitter",
	"lancer": "sniper", "crusher": "charger", "howitzer": "mortar", "wraith": "blinker"}

# Every enemy is the enemy's picture, always facing you; the kinds differ in
# size and colour and in what they carry (wings, a glowing mouth, a fuse...).
func _build():
	var L: Array = LOOKS.get(kind, LOOKS.grunt)
	var tex: Texture = art.enemy
	var asp: float = float(tex.get_width()) / float(tex.get_height())
	var sh: float = h * float(L[1])
	var dress: String = LOOK_AS.get(kind, kind)
	var sw: float = sh * asp * (0.8 if dress == "sniper" else 1.0)
	var m = art.sprite_mat(tex, L[0])
	_white = art.sprite_mat(tex, Color(1, 1, 1), true)
	var glow = art.mat(_c1, 2.6)
	for n in int(L[2]):
		var off := 0.0 if int(L[2]) == 1 else (n - (int(L[2]) - 1) * 0.5) * sw * 0.84 / max(1.0, int(L[2]) - 1.0)
		var mi: MeshInstance = art.part("quad", m, Vector3(off, sh * (0.5 if n == 0 else 0.44), 0.02 * n), Vector3(sw, sh * (1.0 if n == 0 else 0.88), 1.0))
		add_child(mi)
		_parts.append([mi, m])
	# its shadow, and a glow of this world's colour so it is seen from far off
	_shadow = art.spot(Color(0, 0, 0, 0.5), max(r * 2.6, sw * 1.5))
	add_child(_shadow)
	add_child(art.spot(Color(_c1.r, _c1.g, _c1.b, 0.3), max(r * 4.2, sw * 2.4), true, 0.05))
	if LOOK_AS.has(kind):
		for a in 5:
			var an0: float = a * TAU / 5.0
			add_child(art.part("cone", glow, Vector3(cos(an0) * sw * 0.22, sh * 1.03, sin(an0) * 0.1), Vector3(0.1, 0.34, 0.1), Vector3(sin(an0) * 0.3, 0, -cos(an0) * 0.3)))
	match dress:
		"spitter": # (what it spits glows in front of it)
			_eye = art.part("sphere", glow, Vector3(0, sh * 0.62, r * 0.55), Vector3.ONE * r * 0.5)
			add_child(_eye)
		"floater":
			var wm = art.pic_mat(art.wing)
			for sx in [-1.0, 1.0]:
				var w: MeshInstance = art.part("quad", wm, Vector3(sx * sw * 0.95, sh * 0.62, -0.05), Vector3(sx * sw * 1.5, sw * 1.5, 1.0))
				add_child(w)
				_wings.append([w, sx])
			_eye = art.part("sphere", glow, Vector3(0, sh * 0.08, 0), Vector3(r * 0.7, r * 0.35, r * 0.7))
			add_child(_eye)
		"bomber": # (a lit ball around it that swells before it goes off)
			_eye = art.part("sphere", art.mat(Color(1.0, 0.25, 0.1, 0.45), 2.4), Vector3(0, sh * 0.5, 0), Vector3.ONE * r * 1.5)
			add_child(_eye)
			add_child(art.part("sphere", art.mat(Color(1.0, 0.9, 0.4), 3.0), Vector3(0, sh * 1.02, 0), Vector3.ONE * 0.14))
		"brute":
			_eye = art.part("sphere", glow, Vector3(0, sh * 0.2, r * 0.5), Vector3.ONE * r * 0.5)
			add_child(_eye)
			for a in 6:
				var an: float = a * TAU / 6.0
				add_child(art.part("cone", art.mat(_c0.darkened(0.3)), Vector3(cos(an) * r * 1.1, 0.25, sin(an) * r * 1.1), Vector3(0.3, 0.6, 0.3)))
		"sniper": # (the light over its head grows as it takes aim)
			_eye = art.part("sphere", glow, Vector3(0, sh + r * 0.5, 0), Vector3.ONE * r * 0.9)
			add_child(_eye)
		"charger": # (two horns, and a light between them that swells before it runs)
			for sx in [-1.0, 1.0]:
				add_child(art.part("cone", art.mat(Color("f4f0e6")), Vector3(sx * sw * 0.42, sh * 1.02, 0.05), Vector3(0.16, 0.5, 0.16), Vector3(0.5, 0, -sx * 0.45)))
			_eye = art.part("sphere", glow, Vector3(0, sh * 0.98, 0.1), Vector3.ONE * r * 0.5)
			add_child(_eye)
		"mortar": # (a tube on its back)
			add_child(art.part("cyl", art.mat(_c0.darkened(0.2)), Vector3(0, sh * 0.8, -0.2), Vector3(0.36, 1.0, 0.36), Vector3(-0.5, 0, 0)))
			_eye = art.part("sphere", glow, Vector3(0, sh * 0.8 + 0.44, -0.44), Vector3.ONE * 0.3)
			add_child(_eye)
		"blinker": # (rings of light around it)
			for k2 in 2:
				add_child(art.part("cyl", art.mat(Color(_c1.r, _c1.g, _c1.b, 0.5), 2.0), Vector3(0, sh * (0.3 + 0.4 * k2), 0), Vector3(sw * 1.5, 0.02, sw * 1.5), Vector3(0.3 - 0.6 * k2, 0, 0.2)))
		"healer": # (a green cross over its head)
			var green = art.mat(Color("3dff6a"), 2.6)
			_eye = art.part("cube", green, Vector3(0, sh + 0.45, 0), Vector3(0.5, 0.16, 0.16))
			_eye.add_child(art.part("cube", green, Vector3(), Vector3(0.32, 3.1, 1.0)))
			add_child(_eye)
	tpos_y = sh * 0.5
	trad = max(sh * 0.46, r)

func shot(damage: float, point: Vector3):
	if dead:
		return
	if puppet:
		_flash = 0.09
		for p in _parts:
			p[0].material_override = _white
		game.puff(point, _c1, 0.5, 0.18)
		game.sfx("hit", -10.0, rand_range(0.9, 1.1))
		planet.send_hit(uid, damage)
		return
	last_by = planet.who_shoots()
	hp -= damage
	_flash = 0.09
	for p in _parts:
		p[0].material_override = _white
	game.puff(point, _c1, 0.5, 0.18)
	if hp <= 0.0:
		die(true)
	else:
		game.sfx("hit", -10.0, rand_range(0.9, 1.1))

func die(by_player: bool = false):
	if dead:
		return
	dead = true
	planet.enemy_died(self, by_player)

func step(dt: float):
	t += dt
	if _flash > 0.0:
		_flash -= dt
		if _flash <= 0.0:
			for p in _parts:
				p[0].material_override = p[1]
	if spawn_t > 0.0:
		spawn_t -= dt
		scale = Vector3.ONE * clamp(1.0 - spawn_t / 0.7, 0.05, 1.0)
		translation = pos
		return
	foe_t -= dt
	var F: Dictionary = planet.foe_for(self)
	var pp: Vector3 = F.pos
	var to := Vector3(pp.x - pos.x, 0, pp.z - pos.z)
	var dist := to.length()
	var dir := to / max(dist, 0.001)
	var perp := Vector3(-dir.z, 0, dir.x)
	var want := Vector3()
	cd -= dt
	var can_see: bool = F.alive
	match ai:
		"chase", "zig", "blink":
			want = dir * spd
			if ai == "zig":
				want = (dir + perp * sin(t * 4.0 + phase) * 0.9).normalized() * spd
			if ai == "blink":
				st -= dt
				side_t -= dt
				if st > 0.0:
					want = Vector3() # (it has just arrived: a moment before it does anything)
				elif side_t <= 0.0 and dist > 7.0 and can_see and wind <= 0.0:
					side_t = planet.rng.randf_range(3.2, 4.6)
					var ba: float = planet.rng.randf() * TAU
					planet.epuff(pos + Vector3(0, h * 0.5, 0), _c1, 1.6, 0.3)
					pos = planet.resolve(Vector3(pp.x + cos(ba) * 6.0, 0, pp.z + sin(ba) * 6.0), r)
					planet.epuff(pos + Vector3(0, h * 0.5, 0), _c1, 1.6, 0.3)
					planet.esfx("zap", -14.0, 1.8, pos)
					vel = Vector3()
					want = Vector3()
					st = 0.9
					cd = max(cd, 0.6)
			if wind > 0.0:
				want = Vector3()
				wind -= dt
				if wind <= 0.0:
					cd = 0.9
					if dist < r + 1.5 and abs(pp.y - pos.y) < 2.3 and can_see:
						planet.hurt_foe(F, dmg, pos, 5.0, kind)
			elif dist < r + 0.95 and cd <= 0.0 and can_see and (ai != "blink" or st <= 0.0):
				wind = 0.32
			elif dist < r + 0.6:
				want = Vector3()
		"shoot":
			side_t -= dt
			if side_t <= 0.0:
				side_t = planet.rng.randf_range(1.5, 3.5)
				side = -side
			if dist > 17.0:
				want = dir * spd
			elif dist < 9.0:
				want = -dir * spd
			else:
				want = perp * side * spd * 0.8
			if cd <= 0.0 and dist < 36.0 and can_see:
				var muzzle := pos + Vector3(0, h * 0.6, 0) + dir * r
				if not planet.blocked(muzzle, pp + Vector3(0, 1.0, 0)):
					_shoot(muzzle, F, float(K.shot), 0.5)
				cd = float(K.cd) * planet.rng.randf_range(0.8, 1.25)
		"fly":
			var ty := 2.9 + sin(t * 1.3 + phase) * 0.9
			pos.y += (ty - pos.y) * min(1.0, dt * 2.0)
			want = perp * side * spd * 0.85 + dir * clamp(dist - 10.0, -1.0, 1.0) * spd * 0.7
			if cd <= 0.0 and dist < 34.0 and can_see:
				_shoot(pos + Vector3(0, h * 0.2, 0), F, float(K.shot), 0.35)
				cd = float(K.cd) * planet.rng.randf_range(0.8, 1.25)
		"bomb":
			if mode == 0:
				want = dir * spd
				if dist < 2.5 and can_see:
					mode = 1
					st = 0.7
					planet.esfx("warn", -10.0, 1.4, pos)
			else:
				st -= dt
				if _eye != null:
					_eye.scale = Vector3.ONE * r * (1.5 + sin(t * 40.0) * 0.4)
				if st <= 0.0:
					die(false)
					return
		"brute":
			if st > 0.0:
				st -= dt
			else:
				want = dir * spd
				if dist < 4.0 and cd <= 0.0 and can_see:
					planet.zone(pos, 4.6, 0.85, dmg, _c1)
					st = 1.3
					cd = 3.2
		"charge":
			# mode 0 closing in, 1 winding up, 2 running, 3 getting its breath back
			st -= dt
			match mode:
				0:
					want = dir * spd
					if dist < 13.0 and cd <= 0.0 and can_see:
						mode = 1
						st = 0.85
						run = Vector3()
						planet.esfx("warn", -12.0, 1.8, pos)
				1:
					if _eye != null:
						_eye.scale = Vector3.ONE * r * (0.5 + (0.85 - st) * 1.2)
					# (where it will run is fixed a moment before it goes: a step to the side and it misses)
					if st <= 0.35 and run == Vector3():
						run = dir
					if st <= 0.0:
						mode = 2
						st = 0.85
				2:
					want = run * 17.0
					vel = want
					if dist < r + 1.0 and abs(pp.y - pos.y) < 2.0 and can_see:
						planet.hurt_foe(F, dmg, pos, 9.0, kind)
						mode = 3
						st = 1.3
					elif st <= 0.0:
						mode = 3
						st = 1.0
				3:
					if _eye != null:
						_eye.scale = Vector3.ONE * r * 0.5
					if st <= 0.0:
						mode = 0
						cd = 2.5
		"lob":
			side_t -= dt
			if side_t <= 0.0:
				side_t = planet.rng.randf_range(2.0, 4.0)
				side = -side
			if dist > 26.0:
				want = dir * spd
			elif dist < 14.0:
				want = -dir * spd
			else:
				want = perp * side * spd * 0.6
			if cd <= 0.0 and dist < 40.0 and can_see:
				planet.zone(pp + F.vel * 0.75, 3.0, 1.25, dmg, _c1)
				planet.epuff(pos + Vector3(0, h, 0), _c1, 1.2, 0.3)
				planet.esfx("spit", -11.0, 0.6, pos)
				cd = float(K.cd) * planet.rng.randf_range(0.85, 1.2)
		"heal":
			if dist < 13.0:
				want = -dir * spd
			elif dist > 22.0:
				want = dir * spd
			else:
				want = perp * side * spd * 0.5
			if _eye != null:
				_eye.rotation.y = t * 2.0
			if cd <= 0.0:
				cd = 1.0
				var worst = null
				var low := 0.999
				for o in planet.enemies:
					if o != self and not o.dead and o.kind != "healer" and o.pos.distance_to(pos) < 11.0:
						var f: float = o.hp / o.max_hp
						if f < low:
							low = f
							worst = o
				if worst != null:
					worst.hp = min(worst.max_hp, worst.hp + 12.0 * max_hp / float(K.hp))
					planet.epuff(worst.tpos, Color(0.3, 1.0, 0.45), 1.2, 0.35)
					planet.eline(pos + Vector3(0, tpos_y, 0), worst.tpos, Color(0.3, 1.0, 0.45, 0.8), 0.05, 0.25)
		"snipe":
			if dist < 16.0:
				want = -dir * spd
			elif dist > 30.0:
				want = dir * spd
			if _eye != null:
				_eye.scale = Vector3.ONE * r * (0.9 + clamp(1.2 - cd, 0.0, 1.2) * 0.9)
			if cd <= 0.0 and can_see:
				var m2 := pos + Vector3(0, h * 0.95, 0) + dir * r * 2.0
				if dist < 60.0 and not planet.blocked(m2, pp + Vector3(0, 1.0, 0)):
					_shoot(m2, F, float(K.shot), 0.0)
					planet.esfx("zap", -12.0, 1.5, pos)
				cd = float(K.cd) * planet.rng.randf_range(0.85, 1.2)
	vel = vel.move_toward(want, 22.0 * dt)
	pos.x += vel.x * dt
	pos.z += vel.z * dt
	pos = planet.resolve(pos, r)
	translation = pos
	if dist > 0.3:
		rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), min(1.0, dt * 8.0))
	if ai == "chase" or ai == "zig" or ai == "brute" or ai == "blink" or (ai == "charge" and mode == 0):
		# (a little hop in the walk)
		translation.y = pos.y + abs(sin(t * spd * 1.6 + phase)) * 0.12 * (1.0 if want != Vector3() else 0.0)
	if _shadow != null and pos.y > 0.01:
		_shadow.translation.y = 0.03 - translation.y
	for w in _wings:
		w[0].rotation.z = w[1] * sin(t * 18.0 + phase) * 0.45
	_aim_point()

# a shot at where its player is (lead 0..1: how much of their walking is allowed for)
func _shoot(from: Vector3, F: Dictionary, speed: float, lead: float):
	var fp: Vector3 = F.pos
	var fv: Vector3 = F.vel
	var target := fp + Vector3(0, 1.05, 0)
	var tt: float = from.distance_to(target) / speed
	target += fv * tt * lead
	var d := (target - from).normalized()
	d = (d + Vector3(planet.rng.randf_range(-0.03, 0.03), planet.rng.randf_range(-0.015, 0.015), planet.rng.randf_range(-0.03, 0.03))).normalized()
	planet.shoot(from, d, speed, dmg, _c1, 0.24, 0.0, 6.0, kind, int(F.id))
	planet.esfx("spit", -13.0, rand_range(0.85, 1.15), from)

# another player's game: where the host's game says it is, a moment behind
func puppet_step(dt: float):
	t += dt
	if _flash > 0.0:
		_flash -= dt
		if _flash <= 0.0:
			for p in _parts:
				p[0].material_override = p[1]
	if spawn_t > 0.0:
		spawn_t -= dt
		scale = Vector3.ONE * clamp(1.0 - spawn_t / 0.7, 0.05, 1.0)
	elif scale.x < 1.0:
		scale = Vector3.ONE
	var k: float = min(1.0, dt * 10.0)
	var moving: bool = pos.distance_to(net_to) > 0.05
	pos = net_to if pos.distance_to(net_to) > 8.0 else pos.linear_interpolate(net_to, k)
	translation = pos
	rotation.y = lerp_angle(rotation.y, net_rot, k)
	if moving and (ai == "chase" or ai == "zig" or ai == "brute" or ai == "blink" or ai == "charge"):
		translation.y = pos.y + abs(sin(t * spd * 1.6 + phase)) * 0.12
	if _shadow != null and pos.y > 0.01:
		_shadow.translation.y = 0.03 - translation.y
	for w in _wings:
		w[0].rotation.z = w[1] * sin(t * 18.0 + phase) * 0.45
	_aim_point()
