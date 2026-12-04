extends Spatial

# Siamese Dungeon: a boss (and the champions that end some stages, which are
# small bosses). What it is comes from the world's "boss" entry in
# Siamese.PLANETS: its health, size, and for each third of its health a list
# of attacks that it goes through in order, faster each time.
#
#   aim      a burst of shots at you            fan      a spread of shots, twice
#   ring     shots in every direction, low: jump   ring2  three rings, turned
#   charge   stops, glows, then runs you down   summon   calls enemies
#   zones    the ground under you and around lights up, then bursts
#   pools    the same, and the pools stay and slow you
#   rain     many bursts over a few seconds
#   sweep    a beam along the ground that turns: jump it
#   rockets  slow shots that follow you          spikes   a line of bursts at you
#   pull     drags you towards it, then a ring
#
# Like an enemy it goes for the nearest player (SdPlanet.foe_for), and in the
# others' games it is a puppet (puppet_step) whose hits go to the host.

const Siamese = preload("res://scripts/siamese/Siamese.gd")

var planet
var game
var art
var D := {}
var title := ""
var pos := Vector3()
var vel := Vector3()
var hp := 1.0
var max_hp := 1.0
var dmg := 10.0
var spd := 3.0
var r := 2.0
var h := 4.0
var fly := 0.0
var tpos := Vector3()
var trad := 2.0
var dead := false
var t := 0.0
var gap := 2.5
var busy := 0.0
var atk_i := 0
var check := 1.0 # the health it goes back to when the player dies (the start of this third)
var gave := 1.0 # (it drops health each tenth of its own that it loses)
var rage := 1.0
var events := [] # [when, method, args]
var charge_t := 0.0
var charge_dir := Vector3()
var charge_hits := {} # (who this charge has run into)
var wind := 0.0
var beam_t := 0.0
var beam_a := 0.0
var beam_dir := 1.0
var beam_tick := 0.0
var pull_t := 0.0
var spawn_t := 1.6
var champion := false
var side := 1.0
var side_t := 0.0
var _parts := []
var _flash := 0.0
var _white: Material
var _beam: MeshInstance = null
var _core: MeshInstance = null
var _core_base := Vector3.ONE
var _spin := []
var _orbs := [] # [node, angle, how far out, how high]
var _shadow: MeshInstance = null
var tballs := [] # [height, radius]: what a shot can hit (see SdScene.raycast)
var aim_y := 2.0
var _c0: Color
var _c1: Color
var uid := 0
var ref := [] # (what it is: SdPlanet._make_boss)
var puppet := false
var foe_id := -1
var foe_t := 0.0
var net_to := Vector3()
var net_rot := 0.0
var net_beam := [false, 0.0, false] # (drawn: the beam on, its angle, still warming)
var net_wind := false

func setup(planet_, def: Dictionary, at: Vector3, hp_scale: float, dmg_scale: float, champion_: bool = false):
	planet = planet_
	game = planet.game
	art = planet.art
	D = def
	champion = champion_
	title = def.name
	max_hp = float(def.hp) * hp_scale
	hp = max_hp
	dmg = 9.0 * dmg_scale * float(def.get("dmg", 1.0))
	spd = def.spd
	r = def.r
	h = def.h
	fly = def.fly
	pos = at
	pos.y = fly
	_c0 = def.col[0]
	_c1 = def.col[1]
	_white = art.mat(Color(1, 1, 1), 3.0)
	_build()
	if _core != null:
		_core_base = _core.scale
	translation = pos
	scale = Vector3.ONE * 0.05
	tpos = pos + Vector3(0, aim_y, 0)
	_beam = art.part("cube", art.mat(Color(_c1.r, _c1.g, _c1.b, 0.85), 0.0, true), Vector3(), Vector3.ONE)
	_beam.visible = false
	planet.add_child(_beam)

# A boss is a picture standing up and facing you: the first four worlds' are
# assets/images/siamese/boss1..4, the last world's is Siamese himself (the
# face, with wings), a champion is a giant enemy with a crown. Around the
# picture: a shadow, a glow that swells before a charge, lights going round.
func _build():
	var glow = art.mat(_c1, 2.6)
	var id: String = D.get("look", "champion" if champion else planet.P.id)
	var tex: Texture = art.enemy
	var tall := h * 1.12
	match id:
		"mercury":
			tex = art.bosses[3]
		"venus":
			tex = art.bosses[2]
			tall = h * 1.2
		"mars":
			tex = art.bosses[0]
			tall = h * 1.25
		"uranus":
			tex = art.bosses[1]
			tall = h * 1.15
		"jupiter":
			tex = art.face
			tall = h * 0.95
		"saturn", "neptune", "pluto", "ceres", "orcus":
			tex = art.bosses2[["saturn", "neptune", "pluto", "ceres", "orcus"].find(id)]
			tall = h * 1.15
	var asp: float = float(tex.get_width()) / float(tex.get_height())
	var wide := tall * asp
	var m = art.sprite_mat(tex)
	var hot = art.sprite_mat(tex, Color(1, 1, 1), true)
	var pic: MeshInstance = art.part("quad", m, Vector3(0, tall * 0.5, 0), Vector3(wide, tall, 1.0))
	add_child(pic)
	_parts.append([pic, m, hot])
	_shadow = art.spot(Color(0, 0, 0, 0.55), max(wide, r * 2.0) * 1.5)
	add_child(_shadow)
	_core = art.spot(Color(_c1.r, _c1.g, _c1.b, 0.3), max(wide, r * 2.0) * 2.4, true, 0.06)
	add_child(_core)
	var l := OmniLight.new()
	l.light_color = _c1
	l.light_energy = 0.7
	l.omni_range = r * 6.0
	l.translation = Vector3(0, tall * 0.5, 1.0)
	add_child(l)
	# what is shot at: balls up the middle of the picture
	var br: float = clamp(wide * 0.42, 0.6, tall * 0.5)
	var n := int(max(1.0, ceil(tall / (br * 1.5))))
	for k in n:
		tballs.append([lerp(br, tall - br, (k + 0.5) / n) if n > 1 else tall * 0.5, br])
	trad = br
	aim_y = tall * 0.55
	# lights going round it
	for k in 3:
		var orb: MeshInstance = art.part("sphere", glow, Vector3(), Vector3.ONE * r * 0.16)
		orb.add_child(art.part("quad", art.halo_mat(Color(_c1.r, _c1.g, _c1.b, 0.4)), Vector3(), Vector3.ONE * 3.0))
		add_child(orb)
		_orbs.append([orb, k * TAU / 3.0, max(wide * 0.5, r) + 0.9, tall * (0.3 + 0.2 * k)])
	match id:
		"uranus": # (its ring, on its side like the planet's)
			var tilt := Spatial.new()
			tilt.translation = Vector3(0, tall * 0.5, 0)
			tilt.rotation.z = deg2rad(98.0)
			add_child(tilt)
			tilt.add_child(art.part("cyl", art.mat(Color(_c1.r, _c1.g, _c1.b, 0.16), 0.5), Vector3(), Vector3(tall * 0.9, 0.04, tall * 0.9)))
			_spin.append([tilt, 0.0, 0])
		"jupiter": # (Siamese: wings, a halo gone red, the storm turning under him)
			var wm = art.pic_mat(art.wing)
			for sx in [-1.0, 1.0]:
				var w: MeshInstance = art.part("quad", wm, Vector3(sx * wide * 0.95, tall * 0.62, -0.1), Vector3(sx * wide * 1.3, wide * 1.3, 1.0))
				add_child(w)
				_spin.append([w, sx, 0])
			add_child(art.part("cyl", art.mat(Color(1.0, 0.25, 0.15), 3.0), Vector3(0, tall * 1.12, 0), Vector3(wide * 0.6, 0.06, wide * 0.6)))
			for k in 3:
				var d: MeshInstance = art.part("cyl", art.mat(Color(_c1.r, _c1.g * (0.6 + k * 0.2), _c1.b, 0.25), 1.0), Vector3(0, -0.4 - k * 0.5, 0), Vector3(r * (3.6 - k * 0.6), 0.04, r * (3.6 - k * 0.6)))
				add_child(d)
				_spin.append([d, 1.0 if k != 1 else -1.0, k + 5])
		"champion":
			for a in 5:
				var an2: float = a * TAU / 5.0
				add_child(art.part("cone", glow, Vector3(cos(an2) * wide * 0.2, tall * 1.04, sin(an2) * wide * 0.2), Vector3(0.16, h * 0.16, 0.16)))

func frac() -> float:
	return clamp(hp / max_hp, 0.0, 1.0)

func shot(damage: float, point: Vector3):
	if dead or spawn_t > 0.0:
		return
	if puppet:
		_flash = 0.07
		for p in _parts:
			p[0].material_override = p[2]
		game.puff(point, _c1, 0.7, 0.2)
		game.sfx("hit", -10.0, rand_range(0.7, 0.85))
		planet.send_hit(uid, damage)
		return
	hp -= damage
	_flash = 0.07
	for p in _parts:
		p[0].material_override = p[2]
	game.puff(point, _c1, 0.7, 0.2)
	game.sfx("hit", -10.0, rand_range(0.7, 0.85))
	if frac() < gave - 0.1 and hp > 0.0:
		gave -= 0.1
		planet.drop_health(pos + Vector3(planet.rng.randf_range(-3.0, 3.0), 0, planet.rng.randf_range(-3.0, 3.0)))
	for ph in D.phases:
		if frac() <= float(ph.to) and float(ph.to) < check:
			check = float(ph.to)
	if hp <= 0.0:
		dead = true
		_beam.visible = false
		planet.boss_died(self)

# the player died: health back to the start of the third it had reached, and start over from `at`
func back(at: Vector3):
	hp = max(hp, max_hp * check)
	events.clear()
	wind = 0.0
	charge_t = 0.0
	beam_t = 0.0
	pull_t = 0.0
	busy = 0.0
	gap = 3.0
	vel = Vector3()
	pos = Vector3(at.x, fly, at.z)
	translation = pos
	_beam.visible = false

func _phase() -> Dictionary:
	var f := frac()
	var ph: Array = D.phases
	for i in ph.size():
		if f > float(ph[i].to):
			return ph[i]
	return ph[ph.size() - 1]

func _after(delay: float, method: String, args: Array = []):
	events.append([t + delay, method, args])

func step(dt: float):
	_anim(dt)
	if spawn_t > 0.0:
		spawn_t -= dt
		scale = Vector3.ONE * clamp(1.0 - spawn_t / 1.6, 0.05, 1.0)
		translation = pos
		return
	_fight(dt)

# what moves on it whatever it is doing
func _anim(dt: float):
	t += dt
	if _flash > 0.0:
		_flash -= dt
		if _flash <= 0.0:
			for p in _parts:
				p[0].material_override = p[1]
	for s in _spin:
		if s[2] >= 5:
			s[0].rotation.y += dt * s[1] * 1.5
		elif s[1] == 0.0:
			s[0].rotation.y += dt * 0.6
		else:
			s[0].rotation.z = s[1] * (0.15 + sin(t * 7.0) * 0.3)
	for o in _orbs:
		o[1] += dt * 1.7
		o[0].translation = Vector3(cos(o[1]) * o[2], o[3] + sin(o[1] * 2.0) * 0.4, sin(o[1]) * o[2])
	if _shadow != null and fly > 0.0:
		_shadow.translation.y = 0.03 - pos.y
	if _core != null:
		# (the glowing part beats, and swells before a charge)
		_core.scale = _core_base * (1.0 + sin(t * 5.0) * 0.08 + (0.35 if wind > 0.0 else 0.0))

# another player's game: where the host's game says it is
func puppet_step(dt: float):
	wind = 1.0 if net_wind else 0.0
	_anim(dt)
	if spawn_t > 0.0:
		spawn_t -= dt
		scale = Vector3.ONE * clamp(1.0 - spawn_t / 1.6, 0.05, 1.0)
	elif scale.x < 1.0:
		scale = Vector3.ONE
	var k: float = min(1.0, dt * 8.0)
	pos = net_to if pos.distance_to(net_to) > 12.0 else pos.linear_interpolate(net_to, k)
	translation = pos
	rotation.y = lerp_angle(rotation.y, net_rot, k)
	tpos = pos + Vector3(0, aim_y, 0)
	if bool(net_beam[0]):
		var a: float = float(net_beam[1])
		var d := Vector3(sin(a), 0, cos(a))
		var length: float = planet.bound_r * 2.0
		_beam.visible = true
		_beam.translation = Vector3(pos.x, 0.45, pos.z) + d * length * 0.5
		_beam.rotation = Vector3(0, a, 0)
		var thick := 0.12 if bool(net_beam[2]) else 0.7
		_beam.scale = Vector3(thick, thick, length)
	elif _beam.visible:
		_beam.visible = false

func _fight(dt: float):
	foe_t -= dt
	var F: Dictionary = planet.foe_for(self)
	var pp: Vector3 = F.pos
	var to := Vector3(pp.x - pos.x, 0, pp.z - pos.z)
	var dist := to.length()
	var dir := to / max(dist, 0.001)
	var perp := Vector3(-dir.z, 0, dir.x)
	# what was set going
	var i := 0
	while i < events.size():
		if events[i][0] <= t:
			var e = events[i]
			events.remove(i)
			callv(e[1], e[2])
		else:
			i += 1
	var want := Vector3()
	if wind > 0.0:
		# about to charge
		wind -= dt
		charge_dir = dir
		if wind <= 0.0:
			charge_t = 1.25
			charge_hits = {}
			planet.esfx("roar", -9.0, 1.5, pos)
	elif charge_t > 0.0:
		charge_t -= dt
		vel = charge_dir * 21.0
		for f in planet.foes():
			var fp: Vector3 = f.pos
			if f.alive and not charge_hits.has(int(f.id)) and Vector2(fp.x - pos.x, fp.z - pos.z).length() < r + 1.0 and fp.y < h:
				charge_hits[int(f.id)] = true
				planet.hurt_foe(f, dmg * 1.6, pos, 17.0, "charge")
		var edge := Vector2(pos.x, pos.z).length()
		if edge > planet.bound_r - r - 1.0:
			charge_t = 0.0
	else:
		side_t -= dt
		if side_t <= 0.0:
			side_t = planet.rng.randf_range(2.5, 5.0)
			side = -side
		var keep := 13.0 if fly > 0.0 else 10.0
		want = perp * side * spd * 0.6 + dir * clamp(dist - keep, -1.0, 1.0) * spd
		if beam_t > 0.0 or pull_t > 0.0:
			want = Vector3()
		vel = vel.move_toward(want, 14.0 * dt)
	pos.x += vel.x * dt
	pos.z += vel.z * dt
	if charge_t <= 0.0:
		vel = vel.move_toward(want, 30.0 * dt)
	pos.y = fly + (sin(t * 1.4) * 0.5 if fly > 0.0 else 0.0)
	var keep_y := pos.y
	pos = planet.resolve_big(pos, r)
	pos.y = keep_y
	translation = pos
	rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), min(1.0, dt * 4.0))
	tpos = pos + Vector3(0, aim_y, 0)
	_beam_step(dt, pp)
	if pull_t > 0.0:
		pull_t -= dt
		if F.alive and dist > r + 2.0:
			planet.push_foe(F, -dir * 44.0 * dt)
		if pull_t <= 0.0:
			_ring(18, 12.0, 0.0)
	# the next attack
	if busy > 0.0:
		busy -= dt
	elif F.alive:
		gap -= dt
		if gap <= 0.0:
			var ph := _phase()
			var list: Array = ph.atk
			var a: String = list[atk_i % list.size()]
			atk_i += 1
			gap = float(ph.gap) / rage
			_attack(a, pp, dir, dist, F)

func _attack(a: String, pp: Vector3, dir: Vector3, _dist: float, F: Dictionary):
	var fv: Vector3 = F.vel
	match a:
		"aim":
			for i in 4:
				_after(0.25 + i * 0.2, "_shot_at", [0.0, 12.5, "aim"])
			busy = 1.3
		"fan":
			for v in 2:
				for i in 9:
					_after(0.3 + v * 0.6, "_shot_at", [(i - 4) * 0.15, 13.0, "fan"])
			busy = 1.6
		"ring":
			_after(0.5, "_ring", [16, 11.0, 0.0])
			busy = 1.1
		"ring2":
			for v in 3:
				_after(0.4 + v * 0.55, "_ring", [18, 10.0 + v, v * 0.17])
			busy = 2.1
		"charge":
			wind = 1.1
			busy = 2.6
			planet.esfx("warn", -8.0, 0.8, pos)
		"summon":
			var kinds: Array = D.get("summon", ["grunt"])
			var n := 2 if champion else 3
			for i in n:
				if planet.alive_count() < 5:
					var an: float = planet.rng.randf() * TAU
					planet.spawn_enemy(kinds[i % kinds.size()], pos + Vector3(cos(an), 0, sin(an)) * (r + 2.5))
			planet.esfx("roar", -12.0, 1.3, pos)
			busy = 1.0
		"zones":
			planet.zone(pp + fv * 0.5, 3.2, 1.15, dmg * 1.6, _c1)
			for i in 5:
				var an2: float = planet.rng.randf() * TAU
				planet.zone(pp + Vector3(cos(an2), 0, sin(an2)) * planet.rng.randf_range(3.5, 10.0), 3.0, 1.15 + i * 0.12, dmg * 1.6, _c1)
			busy = 1.6
		"pools":
			planet.zone(pp, 3.0, 1.2, dmg * 1.2, _c1, 4.5)
			for i in 4:
				var an3: float = planet.rng.randf() * TAU
				planet.zone(pp + Vector3(cos(an3), 0, sin(an3)) * planet.rng.randf_range(4.0, 11.0), 2.8, 1.3 + i * 0.1, dmg * 1.2, _c1, 4.5)
			busy = 1.5
		"rain":
			for i in 14:
				_after(i * 0.22, "_rain_drop", [])
			busy = 3.3
		"sweep":
			beam_t = 4.6
			beam_dir = 1.0 if planet.rng.randf() < 0.5 else -1.0
			beam_a = atan2(dir.x, dir.z) - beam_dir * 1.9
			beam_tick = 0.0
			busy = 5.0
			planet.esfx("warn", -8.0, 1.2, pos)
		"rockets":
			for i in 3:
				_after(0.3 + i * 0.35, "_rocket", [i])
			busy = 1.7
		"spikes":
			var lines := [0.0] if frac() > 0.66 else [-0.4, 0.0, 0.4]
			for off in lines:
				var d2: Vector3 = dir.rotated(Vector3.UP, off)
				for i in 9:
					planet.zone(pos + d2 * (r + 1.5 + i * 3.2), 1.9, 0.55 + i * 0.11, dmg * 1.5, _c1)
			busy = 1.9
		"pull":
			pull_t = 2.8
			busy = 3.4
			planet.esfx("roar", -10.0, 0.7, pos)
		_:
			busy = 0.5

func _muzzle() -> Vector3:
	return pos + Vector3(0, h * 0.55, 0)

func _shot_at(off: float, speed: float, why: String):
	if dead:
		return
	var from := _muzzle()
	var F: Dictionary = planet.foe_for(self)
	var fp: Vector3 = F.pos
	var fv: Vector3 = F.vel
	var target: Vector3 = fp + Vector3(0, 1.0, 0)
	var tt: float = from.distance_to(target) / speed
	target += fv * tt * 0.6
	var d := (target - from).normalized().rotated(Vector3.UP, off)
	planet.shoot(from + d * r, d, speed, dmg, _c1, 0.34, 0.0, 6.0, why, int(F.id))
	planet.esfx("spit", -11.0, 0.7, from)

# shots in every direction along the ground (jump them)
func _ring(n: int, speed: float, turn: float):
	if dead:
		return
	for i in n:
		var an: float = turn + i * TAU / n
		var d := Vector3(cos(an), 0, sin(an))
		planet.shoot(Vector3(pos.x, 0.5, pos.z) + d * r, d, speed, dmg, _c1, 0.3, 0.0, 6.0, "ring")
	planet.esfx("zap", -9.0, 0.6, pos)

func _rain_drop():
	if dead:
		return
	var an: float = planet.rng.randf() * TAU
	var pp: Vector3 = planet.foe_for(self).pos
	planet.zone(pp + Vector3(cos(an), 0, sin(an)) * planet.rng.randf_range(0.0, 14.0), 2.5, 1.25, dmg * 1.5, _c1)

func _rocket(i: int):
	if dead:
		return
	var an: float = (i - 1.0) * 0.8
	var d := Vector3(sin(rotation.y + an), 0.5, cos(rotation.y + an)).normalized()
	planet.shoot(_muzzle() + Vector3(0, h * 0.3, 0), d, 8.5, dmg * 1.1, Color(1.0, 0.5, 0.2), 0.4, 0.95, 4.8, "rocket", int(planet.foe_for(self).id))
	planet.esfx("spit", -9.0, 0.5, pos)

# the turning beam: it hurts along its whole length unless you are in the air
func _beam_step(dt: float, pp: Vector3):
	if beam_t <= 0.0:
		if _beam.visible:
			_beam.visible = false
		return
	beam_t -= dt
	var warm: bool = beam_t > 3.8
	if not warm:
		beam_a += beam_dir * 0.95 * dt
	var d := Vector3(sin(beam_a), 0, cos(beam_a))
	var length: float = planet.bound_r * 2.0
	_beam.visible = true
	_beam.translation = Vector3(pos.x, 0.45, pos.z) + d * length * 0.5
	_beam.rotation = Vector3(0, beam_a, 0)
	var thick := 0.12 if warm else 0.7
	_beam.scale = Vector3(thick, thick, length)
	if warm:
		return
	beam_tick -= dt
	if beam_tick > 0.0:
		return
	for f in planet.foes():
		var fp: Vector3 = f.pos
		if not f.alive or fp.y >= 0.75:
			continue
		var rel := Vector3(fp.x - pos.x, 0, fp.z - pos.z)
		var along := rel.dot(d)
		var off := (rel - d * along).length()
		if along > 0.0 and off < 0.9:
			planet.hurt_foe(f, dmg * 1.5, pos, 0.0, "beam")
			beam_tick = 0.45

func cleanup():
	if _beam != null and is_instance_valid(_beam):
		_beam.queue_free()
