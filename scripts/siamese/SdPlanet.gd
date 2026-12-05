extends "res://scripts/siamese/SdScene.gd"

# Siamese Dungeon: one of the five worlds. A round arena with rocks, twelve
# stages and then the boss. A stage is one of:
#
#   sweep      three waves: destroy them all
#   nests      nests keep hatching enemies until the nests are destroyed
#   onslaught  they keep coming for a few minutes, then destroy what is left
#   champion   two waves, then a small boss
#
# Each stage has more and tougher enemies than the one before, and its own
# kinds of them (Siamese.STAGE_MIX). Where you are is remembered: leave and
# come back to the same stage and the same wave of it (keep()). What you
# destroy gives Jarvis coins (coins_for). Dying does not undo everything: the wave you were on
# starts again, nests already destroyed stay destroyed, an onslaught gets 45
# seconds longer, and a boss goes back to the start of the third of its
# health it had reached. The boss drops the world's kei: pick it up and you
# are taken back to the hall.
#
# The place itself also does something: Mercury's sun flares (stand in a
# rock's shadow), acid rains on Venus, dust storms blind on Mars, Uranus is
# ice with gusts of wind, lightning strikes on Jupiter.
#
# The sixth place (index 5) is endless mode: waves without end, each with more
# and tougher enemies than the last, a champion every fifth and one of the
# five bosses every tenth. Dying ends the run; the furthest wave is kept.
#
# Together: everybody in the same world fights the same enemies. One game
# runs them (the host: SdNet.is_host) and sends what happens ten times a
# second; the others draw it (enemies and bosses as puppets: Enemy.puppet) and
# send their hits to the host. The enemies go for whichever player is nearest
# (foe_for), and what hurts another player is sent to them. Clearing a stage
# counts for everyone there. With others there a death does not set the world
# back; only when everyone is down at once (_everyone_down). See the end.
#
# How long a world takes is set by HP_TUNE / COUNT_TUNE / BOSS_TUNE below: with
# a pretend player that aims like a person (the bot test) each world comes to
# about an hour.

const Siamese = preload("res://scripts/siamese/Siamese.gd")
const Enemy = preload("res://scripts/siamese/SdEnemy.gd")
const Boss = preload("res://scripts/siamese/SdBoss.gd")

const R := 46.0
const TYPES := ["sweep", "sweep", "nests", "sweep", "onslaught", "champion", "sweep", "nests", "onslaught", "sweep", "nests", "champion"]
const HP_TUNE := 1.2
const COUNT_TUNE := 1.25
const BOSS_TUNE := 1.0
const SUN := Vector3(0.74, 0.42, 0.52)

class Nest:
	var tpos := Vector3()
	var trad := 1.75
	var hp := 100.0
	var max_hp := 100.0
	var node: Spatial
	var planet
	var t := 0.0
	var dead := false
	var solid := []
	var uid := 0
	var last_by := -1
	func shot(d, p):
		if dead:
			return
		if not planet.is_host():
			planet.game.puff(p, planet.P.enemy[1], 0.6, 0.2)
			planet.game.sfx("hit", -10.0, 0.6)
			planet.send_hit(uid, d)
			return
		last_by = planet.who_shoots()
		hp -= d
		planet.game.puff(p, planet.P.enemy[1], 0.6, 0.2)
		planet.game.sfx("hit", -10.0, 0.6)
		if hp <= 0.0:
			dead = true
			planet.nest_died(self)

var index := 0
var endless := false
var two := false # (one of the second base's worlds: 20 stages, shards for every wave)
var stages := 12 # (how many before the boss)
var P := {}
var stage := 0 # (in endless mode: the wave, from 0)
var _mix := [] # (endless mode: this wave's kinds)
var _big := "" # (endless mode: what comes after this wave's enemies: "", "champion", "boss")
var _resume = null # where this world was left (game.data.prog), used by the first _begin()
# Multiplayer: where this world is, is the server's (SdNet.spot), not your
# save's: the same stage and wave for everybody. The world waits for the
# server's answer (_await), the host's game starts from that spot and tells
# the server as it goes on (keep()).
var shared := false
var _await := false
var _await_t := 0.0
var _keep_t := 0.0
var _boss_back := [] # (a boss that was left part way: how far down each was)
var _coins := [] # coins flying to you: [node, where, speed, age]
var phase := ""
var phase_t := 0.0
var kind := "sweep"
var enemies := []
var bosses := []
var nests := []
var shots := []
var zones := []
var pickups := []
var queue := []
var waves := []
var wave := 0
var cap := 8
var spawn_cd := 0.0
var timer := 0.0
var timer_full := 0.0
var rng := RandomNumberGenerator.new()
var hazard_t := 20.0
var hazard_on := 0.0
var hazard_tick := 0.0
var wind_dir := Vector3()
var warn := ""
var stage_secs := 0.0
var total_boss_hp := 1.0
var times := [] # seconds each stage took (the test reads it)
var _rocks: Spatial
var _kei: Spatial = null
var _weather: CPUParticles = null
var _fog_far := 80.0
var _shot_mats := {}

func _ready():
	endless = index == Siamese.PLANETS.size()
	two = index >= Siamese.BASE2
	stages = Siamese.stages(index)
	P = Siamese.world(index)
	gravity = P.gravity
	slip = P.slip
	bound_r = R
	rng.seed = 7919 * (index + 1)
	_fog_far = P.fog_far
	var e: Environment = game.env
	e.background_color = P.sky
	if not game.headless:
		# the sky: this world's colour overhead, its haze at the horizon
		var sky := ProceduralSky.new()
		var top: Color = P.sky
		var hor: Color = P.fog
		sky.sky_top_color = top.darkened(0.25) if index != 0 else top
		sky.sky_horizon_color = hor.lightened(0.12)
		sky.sky_curve = 0.18
		sky.sky_energy = 1.0
		sky.ground_horizon_color = hor
		sky.ground_bottom_color = hor.darkened(0.3)
		sky.ground_energy = 1.0
		sky.sun_color = P.light
		sky.sun_latitude = rad2deg(asin(SUN.normalized().y))
		sky.sun_longitude = rad2deg(atan2(SUN.x, SUN.z)) + 180.0
		sky.sun_angle_min = 7.0 if index == 0 else 1.2
		sky.sun_angle_max = 24.0 if index == 0 else 50.0
		sky.sun_curve = 0.08
		sky.sun_energy = 4.0 if index == 0 else 1.1
		sky.texture_size = ProceduralSky.TEXTURE_SIZE_512
		sky.radiance_size = Sky.RADIANCE_SIZE_32
		e.background_sky = sky
		e.background_mode = Environment.BG_SKY
		e.ambient_light_sky_contribution = 0.0
		_make_weather()
	e.ambient_light_color = P.ambient
	e.ambient_light_energy = 1.0
	e.fog_color = P.fog
	e.fog_depth_begin = 8.0
	e.fog_depth_end = _fog_far
	var sun := DirectionalLight.new()
	sun.light_color = P.light
	sun.light_energy = P.light_e
	sun.shadow_enabled = false
	add_child(sun)
	sun.look_at_from_position(SUN * 50.0, Vector3(), Vector3.UP)
	_build_ground()
	_build_sky()
	_rocks = Spatial.new()
	add_child(_rocks)
	shared = bool(game.multi) and game.net != null and game.net.can()
	if shared:
		stage = 0
		phase = "wait"
		_await = true
		return
	if endless:
		stage = 0
	else:
		stage = game.w_stage(index)
		_resume = game.w_prog(index)
	_begin()

# multiplayer: this game is the host and starts the world from where the server says it is
func _start_from(spot):
	_await = false
	stage = 0
	_resume = null
	if spot is Dictionary:
		stage = int(clamp(int(spot.get("stage", 0)), 0, 100000 if endless else stages))
		var back: Dictionary = spot.duplicate()
		back["stage"] = stage
		_resume = back
	_begin()

# the server did not answer: the world is played alone after all, from your own save
func _alone():
	_await = false
	shared = false
	if not endless:
		stage = game.w_stage(index)
		_resume = game.w_prog(index)
	_begin()
	game.hud.banner("NO ANSWER FROM THE SERVER", "you are on your own here", 4.0)

# where the world is now, for the server (null: nothing to say yet)
func _spot():
	if _await or phase == "wait" or phase == "intro" or phase == "boss_intro":
		return null
	if endless:
		return {"stage": 0 if (phase == "over" or phase == "gone") else stage, "wave": 0}
	if phase == "kei" or phase == "won" or phase == "gone":
		return {"stage": 0, "wave": 0} # (the boss is down: the world starts over for everybody)
	if phase == "clear":
		return {"stage": int(min(stage + 1, stages)), "wave": 0}
	var pg := {"stage": stage, "wave": wave}
	match kind:
		"nests":
			pg["nests"] = nests.size()
		"onslaught":
			pg["timer"] = int(ceil(timer))
		"boss":
			var cs := []
			for b in bosses:
				cs.append(b.check)
			pg["boss"] = cs
	return pg

# --- the place ---------------------------------------------------------------------

func _build_ground():
	var g: Array = art.ground(P.id, P.ground, P.crack, 100 + index)
	var m := SpatialMaterial.new()
	m.albedo_texture = g[0]
	m.uv1_scale = Vector3(16, 16, 1)
	m.roughness = 0.35 if slip > 0.0 else 0.95
	m.metallic = 0.25 if slip > 0.0 else 0.0
	if g[1] != null:
		m.emission_enabled = true
		m.emission_texture = g[1]
		m.emission = Color(0, 0, 0)
		m.emission_energy = 1.6
	var size := (R + 5.0) * 2.0 if index == 4 else 400.0
	if index == 4:
		# a platform above the clouds
		add_child(art.part("cyl", m, Vector3(0, -1.0, 0), Vector3(size, 2.0, size)))
		add_child(art.part("cyl", art.mat(P.kei, 1.5), Vector3(0, -0.02, 0), Vector3(R * 2.0 + 1.0, 0.08, R * 2.0 + 1.0)))
		add_child(art.part("cyl", m, Vector3(0, 0.0, 0), Vector3(R * 2.0, 0.1, R * 2.0)))
	else:
		m.uv1_scale = Vector3(60, 60, 1)
		add_child(art.part("cube", m, Vector3(0, -0.5, 0), Vector3(size, 1.0, size)))
		# the edge: a ring of big rocks
		var rock = art.rock_mat(P.id + "e", P.rock.darkened(0.15), 340 + index)
		for i in 34:
			var a: float = i * TAU / 34.0 + rng.randf() * 0.08
			var hh := rng.randf_range(6.0, 13.0)
			var kind_ := "cone" if (index == 3 or rng.randf() < 0.3) else ("cube" if rng.randf() < 0.5 else "cyl")
			add_child(art.part(kind_, rock, Vector3(cos(a) * (R + 4.5), hh * 0.5 - 0.5, sin(a) * (R + 4.5)), Vector3(rng.randf_range(7.0, 11.0), hh, rng.randf_range(7.0, 11.0)), Vector3(0, rng.randf() * TAU, 0)))

func _build_sky():
	match P.id:
		"mercury", "endless":
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = art.mesh("cube")
			mm.instance_count = 140
			for i in 140:
				var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.05, 1.0), rng.randf_range(-1, 1)).normalized()
				mm.set_instance_transform(i, Transform(Basis().scaled(Vector3.ONE * rng.randf_range(0.6, 1.6)), d * 380.0))
			var mmi := MultiMeshInstance.new()
			mmi.multimesh = mm
			mmi.material_override = art.mat(Color(1, 1, 1), 0.0, true)
			add_child(mmi)
		"venus":
			for i in 7:
				var a: float = i * TAU / 7.0 + 0.3
				var hh := rng.randf_range(18.0, 30.0)
				add_child(art.part("cone", art.mat(P.rock.darkened(0.3)), Vector3(cos(a) * 62.0, hh * 0.5, sin(a) * 62.0), Vector3(26, hh, 26)))
				add_child(art.part("sphere", art.mat(Color("ff7a18"), 3.0), Vector3(cos(a) * 62.0, hh, sin(a) * 62.0), Vector3(5, 3, 5)))
		"mars":
			add_child(art.part("ball", art.mat(Color("b8a090"), 0.0, true), Vector3(-0.5, 0.6, -0.6).normalized() * 340.0, Vector3.ONE * 16.0))
			add_child(art.part("ball", art.mat(Color("9a8a80"), 0.0, true), Vector3(0.6, 0.45, -0.3).normalized() * 340.0, Vector3.ONE * 9.0))
			for i in 9:
				var a2: float = i * TAU / 9.0
				var hh2 := rng.randf_range(10.0, 22.0)
				add_child(art.part("cyl", art.mat(P.rock.darkened(0.1)), Vector3(cos(a2) * 78.0, hh2 * 0.5, sin(a2) * 78.0), Vector3(rng.randf_range(18, 30), hh2, rng.randf_range(18, 30))))
		"uranus":
			var ring = art.part("cyl", art.mat(Color(1, 1, 1, 0.22), 0.0, true), Vector3(0, 120, 0), Vector3(900, 0.02, 900), Vector3(0, 0, deg2rad(74.0)))
			add_child(ring)
			var ring2 = art.part("cyl", art.mat(Color(0.8, 1, 1, 0.14), 0.0, true), Vector3(0, 120, 0), Vector3(1100, 0.02, 1100), Vector3(0, 0, deg2rad(74.0)))
			add_child(ring2)
		"saturn":
			# its rings across the sky, and the planet itself low over the edge
			for k in 3:
				var rc := Color(1.0, 0.88 - k * 0.06, 0.6 - k * 0.08, 0.26 - k * 0.05)
				add_child(art.part("cyl", art.mat(rc, 0.0, true), Vector3(0, 70 + k * 2, 0), Vector3(700 + k * 160, 0.02, 700 + k * 160), Vector3(0, 0, deg2rad(16.0))))
			add_child(art.part("ball", art.mat(Color("d8b878"), 0.0, true), Vector3(0.7, 0.32, -0.6).normalized() * 330.0, Vector3.ONE * 120.0))
			_build_stars(120)
		"neptune":
			add_child(art.part("ball", art.mat(Color("2a5aff"), 0.0, true), Vector3(-0.5, 0.45, -0.7).normalized() * 330.0, Vector3.ONE * 150.0))
			add_child(art.part("ball", art.mat(Color("0c1a5a"), 0.0, true), Vector3(-0.42, 0.5, -0.7).normalized() * 320.0, Vector3(30, 18, 30)))
			for i in 8:
				var a3: float = i * TAU / 8.0
				var hh3 := rng.randf_range(14.0, 26.0)
				add_child(art.part("cone", art.mat(Color("bfe4ff")), Vector3(cos(a3) * 70.0, hh3 * 0.5, sin(a3) * 70.0), Vector3(16, hh3, 16)))
		"pluto":
			_build_stars(180)
			add_child(art.part("ball", art.mat(Color("8a8078"), 0.0, true), Vector3(0.4, 0.5, -0.75).normalized() * 340.0, Vector3.ONE * 60.0))
			add_child(art.part("ball", art.mat(Color("fff4e0"), 0.0, true), Vector3(-0.6, 0.3, 0.7).normalized() * 380.0, Vector3.ONE * 3.0))
		"ceres":
			_build_stars(160)
			# the belt: rocks hanging in the sky
			for i in 40:
				var d4 := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.15, 0.7), rng.randf_range(-1, 1)).normalized()
				add_child(art.part("cube", art.mat(Color("5a5a60")), d4 * rng.randf_range(200.0, 320.0), Vector3.ONE * rng.randf_range(3.0, 12.0), Vector3(rng.randf() * TAU, rng.randf() * TAU, 0)))
		"orcus":
			_build_stars(90)
			add_child(art.part("ball", art.mat(Color("ff2a4a"), 0.0, true), Vector3(0.3, 0.55, -0.8).normalized() * 340.0, Vector3.ONE * 40.0))
			for i in 9:
				var a5: float = i * TAU / 9.0
				var hh5 := rng.randf_range(16.0, 34.0)
				add_child(art.part("cone", art.mat(P.rock.darkened(0.3)), Vector3(cos(a5) * 64.0, hh5 * 0.5, sin(a5) * 64.0), Vector3(14, hh5, 14)))
				add_child(art.part("sphere", art.mat(Color("ff2a4a"), 3.0), Vector3(cos(a5) * 64.0, hh5, sin(a5) * 64.0), Vector3(3, 2, 3)))
		"jupiter":
			# the planet's bands all around, and below
			var img := Image.new()
			img.create(1, 64, false, Image.FORMAT_RGB8)
			img.lock()
			var cols := [Color("e8c9a0"), Color("c98a5a"), Color("f2e2c4"), Color("a8643c"), Color("d9b088"), Color("8a4a2e")]
			for y in 64:
				var k: float = y / 64.0 * 9.0 + sin(y * 0.9) * 0.4
				var c: Color = cols[int(k) % cols.size()].linear_interpolate(cols[(int(k) + 1) % cols.size()], k - floor(k))
				img.set_pixel(0, y, c)
			img.unlock()
			var t := ImageTexture.new()
			t.create_from_image(img, Texture.FLAG_FILTER)
			var m := SpatialMaterial.new()
			m.albedo_texture = t
			m.flags_unshaded = true
			m.params_cull_mode = SpatialMaterial.CULL_DISABLED
			add_child(art.part("ball", m, Vector3(), Vector3.ONE * 700.0))
			add_child(art.part("ball", art.mat(Color("b8301c"), 0.0, true), Vector3(0.3, -0.25, -0.9).normalized() * 330.0, Vector3(120, 60, 60)))

func _build_stars(n: int):
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = art.mesh("cube")
	mm.instance_count = n
	for i in n:
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.05, 1.0), rng.randf_range(-1, 1)).normalized()
		mm.set_instance_transform(i, Transform(Basis().scaled(Vector3.ONE * rng.randf_range(0.6, 1.6)), d * 380.0))
	var mmi := MultiMeshInstance.new()
	mmi.multimesh = mm
	mmi.material_override = art.mat(Color(1, 1, 1), 0.0, true)
	add_child(mmi)

# (pre: the nests the host's rocks were built around, when another game builds them)
func _build_rocks(count: int, ring_only: bool = false, pre = null):
	for c in _rocks.get_children():
		c.queue_free()
	solids.clear()
	var around := []
	if pre is Array:
		for s in pre:
			if s is Array and s.size() >= 4:
				around.append([float(s[0]), float(s[1]), float(s[2]), float(s[3])])
	else:
		for n in nests:
			around.append(n.solid)
	_rocks_args = [count, ring_only, around.duplicate(true)]
	for s in around:
		solids.append(s)
	var rock_solids := []
	var rr := RandomNumberGenerator.new()
	rr.seed = 1000 * (index + 1) + stage * 31 + (500 if ring_only else 0)
	var rock = art.rock_mat(P.id, P.rock, 300 + index)
	var rock2 = art.rock_mat(P.id + "2", P.rock.darkened(0.2), 320 + index)
	var shade = art.spot_mat(Color(0, 0, 0, 0.5))
	var away := Vector3(-SUN.x, 0, -SUN.z).normalized()
	var tries := 0
	var made := 0
	while made < count and tries < 400:
		tries += 1
		var a := rr.randf() * TAU
		var d := rr.randf_range(9.0, R - 4.0)
		if ring_only:
			a = made * TAU / count
			d = 26.0
		var x := cos(a) * d
		var z := sin(a) * d
		var low := rr.randf() < 0.35 and not ring_only
		var rad := rr.randf_range(1.2, 2.2) if low else rr.randf_range(1.4, 3.2)
		var hh := rr.randf_range(0.9, 1.4) if low else rr.randf_range(5.5, 9.5)
		if not free_spot(x, z, rad + 2.6):
			continue
		made += 1
		solids.append([x, z, rad, hh])
		rock_solids.append([x, z, rad, hh])
		var kind_ := "cyl"
		if index == 3 and not low:
			kind_ = "cone"
		elif rr.randf() < 0.4:
			kind_ = "cube"
		var sc := Vector3(rad * 2.0, hh, rad * 2.0)
		if kind_ == "cube":
			sc = Vector3(rad * 1.6, hh, rad * 1.6)
		elif kind_ == "cone":
			sc = Vector3(rad * 2.6, hh * 1.3, rad * 2.6)
		var rm = rock if made % 2 == 0 else rock2
		_rocks.add_child(art.part(kind_, rm, Vector3(x, hh * (0.65 if kind_ == "cone" else 0.5), z), sc, Vector3(0, rr.randf() * TAU, 0)))
		# (smaller pieces leaning on it, rubble at its foot, and its shadow away from the sun)
		for k in 2 + rr.randi() % 3:
			var an := rr.randf() * TAU
			var pr: float = rad * rr.randf_range(0.35, 0.7)
			var ph: float = hh * rr.randf_range(0.2, 0.6) if not low else hh * rr.randf_range(0.4, 0.8)
			var pd: float = rad * rr.randf_range(0.55, 0.85)
			_rocks.add_child(art.part("cube" if rr.randf() < 0.6 else kind_, rm, Vector3(x + cos(an) * pd, ph * 0.42, z + sin(an) * pd), Vector3(pr * 1.5, ph, pr * 1.5), Vector3(rr.randf_range(-0.25, 0.25), rr.randf() * TAU, rr.randf_range(-0.25, 0.25))))
		if not game.headless:
			var len_: float = min(hh * 1.3, 9.0) + rad
			var shq: MeshInstance = art.part("quad", shade, Vector3(x, 0.04, z) + away * (len_ * 0.5 - rad * 0.4), Vector3(rad * 3.0, len_ + rad, 1.0), Vector3(-PI * 0.5, 0, 0))
			shq.rotation.y = atan2(away.x, away.z)
			_rocks.add_child(shq)
	# (what stands now: the rocks and the nests there still are)
	solids.clear()
	for n in nests:
		solids.append(n.solid)
	for s in rock_solids:
		solids.append(s)

# --- stages ------------------------------------------------------------------------

func hp_scale() -> float:
	if endless:
		return (1.0 + 0.1 * stage) * HP_TUNE
	return float(P.diff) * (1.0 + 0.03 * stage) * HP_TUNE

func dmg_scale() -> float:
	if endless:
		return min(0.5 + 0.03 * stage, 1.9)
	return (0.55 + 0.015 * stage) * (0.85 + 0.15 * float(P.diff))

# Jarvis coins for one of them: more on the harder worlds and deeper into endless mode
func coins_for(k: String) -> int:
	var mul := 1.0 + (0.05 * stage if endless else 0.25 * index)
	return int(ceil(float(Siamese.kind_coins(k)) * mul))

# the kinds this stage has: its own mix, and (from the fourth stage) the world's own kind
func _roster() -> Array:
	if endless:
		return _mix
	return Siamese.roster(index, stage)

# "runners, spitters and bombers"
func _roster_words() -> String:
	var names := []
	for k in _roster():
		names.append(Siamese.kind_name(k))
	if names.size() < 2:
		return PoolStringArray(names).join("")
	var last: String = names.pop_back()
	return PoolStringArray(names).join(", ") + " and " + last

func _count_kind(k: String) -> int:
	var n := 0
	for e in enemies:
		if e.kind == k:
			n += 1
	return n

# one more of this stage's kinds for an onslaught or a nest (not too many of the big or the healing ones)
func _pick_kind() -> String:
	var ro := _roster()
	var k: String = ro[rng.randi() % ro.size()]
	if k == "brute" and (rng.randf() < 0.75 or _count_kind("brute") >= 2):
		k = _plain(ro)
	elif k == "healer" and _count_kind("healer") >= 2:
		k = _plain(ro)
	elif (k == "charger" or k == "blinker") and _count_kind(k) >= 4:
		k = _plain(ro)
	return k

# the kind there can be any number of (the first of the stage's kinds that is not one of the few)
func _plain(ro: Array) -> String:
	for k in ro:
		if not (k in ["brute", "healer", "charger", "blinker"]):
			return k
	return "grunt"

# a wave: `count` enemies of the kinds this stage has (brutes and healers only a few)
func _wave(count: int) -> Array:
	var ro := _roster()
	var out := []
	var few := {"brute": 0 if (stage < 3 and not endless) else 1 + stage / 5, "healer": 2 + stage / 8,
		"charger": 3 + stage / 4, "blinker": 3 + stage / 4}
	var had := {}
	for i in count:
		var k: String = ro[rng.randi() % ro.size()]
		if few.has(k):
			if int(had.get(k, 0)) >= int(few[k]):
				k = _plain(ro)
			else:
				had[k] = int(had.get(k, 0)) + 1
		out.append(k)
	return out

# Where this world is now, kept for the next visit: the stage, the wave of it,
# the nests still standing, the time left of an onslaught, how far down the
# boss is. (Not in endless mode: leaving that ends the run.)
func keep():
	if shared:
		if is_host() and game.net != null:
			var sp = _spot()
			if sp != null:
				game.net.send_spot(sp)
		return
	if endless or not is_host():
		return
	if phase == "clear" or phase == "kei" or phase == "won" or phase == "gone" or stage != game.w_stage(index):
		game.w_set("prog", index, null)
		return
	if phase == "intro" or phase == "boss_intro":
		return # (nothing new yet: what was kept stays)
	var pg := {"stage": stage, "wave": wave}
	match kind:
		"nests":
			pg["nests"] = nests.size()
		"onslaught":
			pg["timer"] = int(ceil(timer))
		"boss":
			var cs := []
			for b in bosses:
				cs.append(b.check)
			pg["boss"] = cs
	game.w_set("prog", index, pg)

func _begin():
	_clear_all()
	heal_all(9999.0)
	stage_secs = 0.0
	warn = ""
	hazard_on = 0.0
	hazard_t = rng.randf_range(18.0, 28.0)
	var back = _resume
	_resume = null
	if endless:
		_begin_round()
		return
	if not (back is Dictionary) or int(back.get("stage", -1)) != stage:
		back = null
	if stage >= stages:
		_begin_boss(back)
		return
	kind = TYPES[stage % TYPES.size()]
	var nest_count := 3 + stage / 4
	var nests_now := nest_count
	if kind == "nests":
		if back != null and back.has("nests"):
			nests_now = int(clamp(int(back.nests), 0, nest_count))
		for i in nests_now:
			_add_nest(i, nest_count)
	_build_rocks(20 + (stage * 3) % 7) # (after the nests: around them)
	waves = []
	wave = 0
	queue = []
	cap = 7 + stage / 3
	var n := int(round((13.0 + stage * 0.7) * COUNT_TUNE))
	var sub := ""
	var left := ""
	match kind:
		"sweep":
			waves = [_wave(n), _wave(n + 2), _wave(n + 4)]
			sub = "three waves"
		"nests":
			waves = [_wave(int(n * 0.6))]
			cap = 5 + stage / 4
			sub = "destroy the %d nests" % nest_count
			if nests_now < nest_count:
				left = "%d nests left" % nests_now if nests_now > 0 else "the nests are gone: finish them off"
		"onslaught":
			timer = 170.0 + stage * 6.0
			timer_full = timer
			if back != null and back.has("timer"):
				timer = clamp(float(back.timer), 5.0, timer_full)
				left = "%d:%02d to go" % [int(timer) / 60, int(timer) % 60]
			cap = 5 + stage / 4 # (fewer at once than in a wave: it does not let up)
			sub = "they keep coming for %d:%02d" % [int(timer_full) / 60, int(timer_full) % 60]
		"champion":
			waves = [_wave(int(n * 0.8)), _wave(int(n * 0.9))]
			sub = "two waves, then their champion"
	if back != null and (kind == "sweep" or kind == "champion") and int(back.get("wave", 0)) > 1:
		# (the waves before the one you were on are done)
		wave = int(clamp(int(back.wave) - 1, 0, waves.size()))
		left = "wave %d" % (wave + 1) if wave < waves.size() else "their champion"
	phase = "intro"
	phase_t = 3.0
	_world_changed()
	if left != "":
		banner_all("STAGE %d" % (stage + 1), "where you left it: " + left, 3.2)
	else:
		banner_all("STAGE %d" % (stage + 1), "%s: %s" % [_roster_words(), sub], 3.2)

# endless mode: the next wave
func _begin_round():
	kind = "endless"
	var n := stage + 1
	if int(game.data.best) < n:
		game.data.best = n
	if stage % 5 == 0:
		_build_rocks(18 + (stage / 5 * 3) % 7)
	# its kinds: a few of all there are, more of them the further it goes
	var all: Array = Siamese.COINS.keys()
	all.erase("mite")
	all.sort()
	_mix = []
	var want := int(clamp(2 + stage / 3, 2, 6))
	while _mix.size() < want:
		var k: String = all[rng.randi() % all.size()]
		if not _mix.has(k) and not (k == "brute" and stage < 3) and not (k == "healer" and _mix.empty()):
			_mix.append(k)
	_big = ""
	waves = []
	wave = 0
	queue = []
	cap = int(min(7 + stage / 3, 16))
	var sub := _roster_words()
	if n % 10 == 0:
		_big = "boss"
		sub = "something big is coming"
	else:
		var count := int(min(8 + stage * 2, 46))
		if n % 5 == 0:
			_big = "champion"
			count = int(count * 0.7)
			sub += ", then a champion"
		waves = [_wave(count)]
	phase = "intro"
	phase_t = 2.6
	_world_changed()
	banner_all("WAVE %d" % n, sub, 2.8)

func _begin_boss(back = null):
	kind = "boss"
	_build_rocks(8, true)
	phase = "boss_intro"
	phase_t = 3.5
	_boss_back = back.boss if back != null and back.get("boss") is Array else []
	var B: Dictionary = P.boss
	_world_changed()
	banner_all(B.name, B.sub, 3.8)
	esfx("roar", -4.0, 0.8, Vector3())

func _add_nest(i: int, count: int):
	var a: float = i * TAU / count + rng.randf() * 0.5
	var d := rng.randf_range(22.0, 34.0)
	var n = _make_nest(Vector3(cos(a) * d, 1.4, sin(a) * d))
	n.uid = next_uid()

func _make_nest(at: Vector3):
	var n := Nest.new()
	n.planet = self
	n.max_hp = 260.0 * hp_scale()
	n.hp = n.max_hp
	n.tpos = at
	n.node = Spatial.new()
	n.node.translation = Vector3(n.tpos.x, 0, n.tpos.z)
	n.node.add_child(art.part("sphere", art.mat(P.enemy[0]), Vector3(0, 1.2, 0), Vector3(3.2, 2.8, 3.2)))
	n.node.add_child(art.part("sphere", art.mat(P.enemy[1], 2.5), Vector3(0, 1.5, 0), Vector3(1.9, 2.4, 1.9)))
	for k in 5:
		var an: float = k * TAU / 5.0
		n.node.add_child(art.part("cone", art.mat(P.enemy[0].darkened(0.3)), Vector3(cos(an) * 1.5, 0.9, sin(an) * 1.5), Vector3(0.7, 2.2, 0.7), Vector3(0, -an, -0.5)))
	add_child(n.node)
	n.solid = [n.tpos.x, n.tpos.z, 1.2, 2.4] # (inside the ball a shot hits: it must not shield itself)
	n.t = rng.randf_range(1.0, 3.0)
	nests.append(n)
	targets.append(n)
	return n

func nest_died(n):
	_nest_gone(n)
	epuff(n.tpos, P.enemy[1], 7.0, 0.6)
	esfx("boom", -6.0, 1.3, n.tpos)
	_drop(n.tpos, "hp")
	give_to(n.last_by if n.last_by >= 0 else my_id(), 25 + 5 * index, n.tpos)
	keep()
	banner_all("", "%d nests left" % nests.size() if nests.size() > 0 else "the nests are gone: finish them off", 2.0)

func _nest_gone(n):
	targets.erase(n)
	nests.erase(n)
	solids.erase(n.solid)
	n.node.queue_free()

# the cheats page (staff: SdGame.cheats_ok): every enemy and nest gone, or the
# stage counted as done
func cheat_kill_all():
	if not is_host():
		for t in targets:
			send_hit(t.uid, 1e7)
		return
	for e in enemies.duplicate():
		if not e.dead:
			e.die(true)
	for n in nests.duplicate():
		n.shot(n.hp + 1.0, n.tpos)
	for b in bosses.duplicate():
		if not b.dead:
			b.spawn_t = 0.0
			b.shot(b.hp + 1.0, b.tpos)

func cheat_skip():
	if not is_host():
		cheat_kill_all()
		return
	if endless or kind == "boss" or phase == "clear" or phase == "kei" or phase == "won" or phase == "gone":
		cheat_kill_all() # (a boss: its kei drops as usual)
		return
	for e in enemies.duplicate():
		if not e.dead:
			e.die(false)
	for b in bosses.duplicate():
		targets.erase(b)
		b.cleanup()
		b.queue_free()
	bosses.clear()
	queue = []
	_stage_clear()

func alive_count() -> int:
	return enemies.size()

func spawn_enemy(k: String, at: Vector3):
	var e = Enemy.new()
	at = resolve(Vector3(at.x, 0, at.z), 1.0)
	add_child(e)
	e.setup(self, k, at, hp_scale(), dmg_scale())
	e.uid = next_uid()
	enemies.append(e)
	targets.append(e)
	return e

# somewhere out of reach of the player (one of them), not inside a rock
func _spawn_point() -> Vector3:
	var pp: Vector3 = game.ppos
	if _foes.size() > 1:
		pp = _foes[rng.randi() % _foes.size()].pos
	for i in 20:
		var a := rng.randf() * TAU
		var d := rng.randf_range(17.0, 32.0)
		var x := pp.x + cos(a) * d
		var z := pp.z + sin(a) * d
		if x * x + z * z < (R - 3.0) * (R - 3.0) and free_spot(x, z, 1.2):
			return Vector3(x, 0, z)
	var a2 := rng.randf() * TAU
	return Vector3(cos(a2) * (R - 6.0), 0, sin(a2) * (R - 6.0))

func enemy_died(e, by_player: bool):
	enemies.erase(e)
	targets.erase(e)
	if by_player:
		if e.last_by == my_id() or e.last_by < 0:
			game.data.kills += 1
			game.killed_one()
		elif crowd():
			_ev.append(["kill", e.last_by])
		give_to(e.last_by if e.last_by >= 0 else my_id(), coins_for(e.kind), e.pos + Vector3(0, e.h * 0.5, 0))
	epuff(e.pos + Vector3(0, e.h * 0.5, 0), P.enemy[1], e.r * 4.0, 0.35)
	if e.ai == "bomb":
		blast(e.pos, 3.9, e.dmg, true)
	else:
		esfx("kill", -8.0, rand_range(0.85, 1.2), e.pos)
	if e.K.has("split"):
		for i in int(e.K.n):
			var a: float = i * TAU / float(e.K.n)
			var m = spawn_enemy(e.K.split, e.pos + Vector3(cos(a), 0, sin(a)) * 0.9)
			m.spawn_t = 0.25
	if by_player:
		var roll := rng.randf()
		var luck := 2.0 if game.has_abil("lucky") else 1.0
		if e.kind == "brute" or e.kind == "titan" or roll < (0.16 if kind == "onslaught" else 0.11) * luck:
			_drop(e.pos, "hp")
		elif roll < 0.19 * luck:
			_drop(e.pos, ["rapid", "double", "shield"][rng.randi() % 3])
	e.queue_free()

func boss_died(b):
	bosses.erase(b)
	targets.erase(b)
	epuff(b.tpos, b._c1, b.r * 7.0, 0.9)
	esfx("boom", -2.0, 0.7, b.pos)
	b.cleanup()
	var at: Vector3 = b.pos
	if kind == "boss":
		give_to("all", 600 + 200 * index, at + Vector3(0, 2.0, 0))
		if two and bosses.size() <= 1:
			shards_all(100 + 50 * (index - Siamese.BASE2))
	elif endless and not b.champion:
		give_to("all", 300 + 20 * stage, at + Vector3(0, 2.0, 0))
	else:
		give_to("all", 150 + (10 * stage if endless else 40 * index), at + Vector3(0, 2.0, 0))
	b.queue_free()
	if kind == "boss":
		if bosses.empty():
			for e in enemies.duplicate():
				e.die(false)
			_clear_shots()
			phase = "kei"
			keep()
			_spawn_kei(Vector3(at.x, 0, at.z))
			banner_all(P.boss.name + " IS DESTROYED", "take the kei", 4.0)
		else:
			for o in bosses:
				o.rage = 1.5
			banner_all("", "one left, and it is angry", 2.5)
	else:
		_drop(at, "hp")
		_drop(at + Vector3(1.5, 0, 0), ["rapid", "double", "shield"][rng.randi() % 3])

# Jarvis coins: counted at once, and a coin or two is seen flying to you
func _give(n: int, at: Vector3):
	game.add_coins(n)
	if game.headless or art.coin == null:
		return
	for i in int(clamp(1 + n / 12, 1, 6)):
		if _coins.size() >= 40:
			break
		var c = art.part("quad", art.sprite_mat(art.coin), at, Vector3.ONE * 0.42)
		add_child(c)
		_coins.append([c, at, Vector3(rng.randf_range(-3.0, 3.0), rng.randf_range(4.0, 7.5), rng.randf_range(-3.0, 3.0)), 0.0])

func _step_coins(dt: float, pp: Vector3):
	var i := 0
	var chest := pp + Vector3(0, 1.0, 0)
	while i < _coins.size():
		var c = _coins[i]
		c[3] += dt
		if c[3] < 0.35:
			c[2].y -= 18.0 * dt
			c[1] += c[2] * dt
		else:
			c[1] = c[1].linear_interpolate(chest, min(1.0, dt * (6.0 + c[3] * 14.0)))
		if c[3] > 1.3 or (c[3] > 0.35 and c[1].distance_to(chest) < 0.6):
			c[0].queue_free()
			_coins.remove(i)
		else:
			c[0].translation = c[1]
			i += 1

func _spawn_kei(at: Vector3):
	if crowd() and is_host():
		_ev.append(["kei", stepify(at.x, 0.01), stepify(at.z, 0.01)])
	if _kei != null:
		_kei.queue_free()
	_kei = Spatial.new()
	_kei.translation = resolve(at, 1.0) + Vector3(0, 1.5, 0)
	_kei.add_child(art.part("quad", art.pic_mat(art.keis[index]), Vector3(), Vector3.ONE * 1.8))
	var l := OmniLight.new()
	l.light_color = P.kei
	l.light_energy = 2.0
	l.omni_range = 9.0
	_kei.add_child(l)
	add_child(_kei)

func _clear_shots():
	for s in shots:
		s[0].queue_free()
	shots.clear()
	for z in zones:
		z[0].queue_free()
	zones.clear()

func _clear_all():
	for e in enemies:
		e.queue_free()
	enemies.clear()
	for b in bosses:
		b.cleanup()
		b.queue_free()
	bosses.clear()
	for n in nests:
		n.node.queue_free()
	nests.clear()
	targets.clear()
	_clear_shots()
	for p in pickups:
		p[0].queue_free()
	pickups.clear()
	for c in _coins:
		c[0].queue_free()
	_coins.clear()
	if _kei != null:
		_kei.queue_free()
		_kei = null

# the player died: back to the last thing that was finished (see the top).
# With others here only you come back: the world goes back only when everyone
# is down at once (_everyone_down).
func restart():
	game.ppos = Vector3(0, 0, 0)
	game.pvel = Vector3()
	game.push = Vector3()
	game.heal(9999.0)
	if crowd() or not is_host():
		return
	if endless:
		_run_over()
	else:
		_world_reset()

# endless mode: the run is over
func _run_over():
	if endless:
		if phase == "over" or phase == "gone":
			return
		for e in enemies:
			targets.erase(e)
			e.queue_free()
		enemies.clear()
		for b in bosses:
			targets.erase(b)
			b.cleanup()
			b.queue_free()
		bosses.clear()
		_clear_shots()
		queue = []
		phase = "over"
		phase_t = 4.0
		keep()
		game.save_now()
		game.hud.banner("THE RUN IS OVER", "you got to wave %d. Your best is wave %d." % [stage + 1, int(game.data.best)], 4.0)
		if crowd():
			_ev.append(["over", stage + 1])
		return

# the wave starts again (see the top)
func _world_reset():
	if phase != "fight" and phase != "boss":
		return
	if crowd():
		_ev.append(["reset"])
	for e in enemies:
		targets.erase(e)
		e.queue_free()
	enemies.clear()
	_clear_shots()
	for p in pickups:
		p[0].queue_free()
	pickups.clear()
	warn = ""
	hazard_on = 0.0
	hazard_t = rng.randf_range(18.0, 28.0)
	game.env.ambient_light_energy = 1.0
	spawn_cd = 2.5
	var n := 0
	for b in bosses:
		b.back(Vector3((n * 2 - (bosses.size() - 1)) * 7.0, 0, -20.0))
		n += 1
	match kind:
		"onslaught":
			timer = min(timer_full, timer + 45.0)
		"nests":
			queue = []
			for ne in nests:
				ne.hp = ne.max_hp
				ne.t = rng.randf_range(4.0, 8.0)
		"sweep", "champion":
			if bosses.empty() and wave >= 1 and wave <= waves.size():
				queue = waves[wave - 1].duplicate()
	_world_changed()

# what the screen says under YOU DIED
func death_note() -> String:
	if crowd():
		return "back when the wave is over" if endless else "back in a moment: the others fight on"
	if endless:
		return "wave %d" % (stage + 1)
	if not bosses.empty():
		return "it gets some of its health back"
	match kind:
		"onslaught":
			return "45 seconds longer"
		"nests":
			return "the nests that are left heal"
	return "the wave starts again"

func leaving():
	keep()
	game.save_now()
	game.env.fog_depth_end = 80.0
	game.env.background_mode = Environment.BG_COLOR
	game.env.background_sky = null

# what is in the air: embers, acid rain, dust, snow, storm sparks (it stays around the player)
#   [how many, colour, added light, which way, how fast it falls, speed, -, size, seconds]
func _make_weather():
	var W := {
		"mercury": [70, Color(1.0, 0.55, 0.2, 0.9), true, Vector3(0.3, 1, 0.1), 0.0, 1.1, 0.5, 0.16, 6.0],
		"venus": [150, Color(0.82, 1.0, 0.3, 0.7), true, Vector3(0.15, -1, 0), 9.8, 11.0, 2.0, 0.1, 1.6],
		"mars": [110, Color(0.95, 0.72, 0.5, 0.55), false, Vector3(1, 0.04, 0.3), 0.0, 7.0, 3.0, 0.2, 3.5],
		"uranus": [170, Color(1, 1, 1, 0.9), false, Vector3(0.5, -1, 0.2), 1.2, 3.2, 1.2, 0.13, 5.0],
		"jupiter": [120, Color(0.8, 0.6, 1.0, 0.8), true, Vector3(1, -0.5, 0.2), 4.0, 12.0, 4.0, 0.12, 2.2],
		"endless": [90, Color(0.7, 0.5, 1.0, 0.8), true, Vector3(0.1, 1, 0.1), 0.0, 0.8, 0.4, 0.14, 7.0],
		"saturn": [120, Color(1.0, 0.85, 0.5, 0.6), false, Vector3(1, 0.05, 0.4), 0.0, 6.0, 3.0, 0.16, 3.6],
		"neptune": [170, Color(0.6, 0.85, 1.0, 0.8), false, Vector3(1, -0.3, 0.2), 1.0, 9.0, 3.0, 0.12, 3.0],
		"pluto": [150, Color(1, 1, 1, 0.9), false, Vector3(0.2, -1, 0.1), 0.6, 1.4, 0.6, 0.1, 7.0],
		"ceres": [80, Color(0.9, 0.95, 1.0, 0.7), true, Vector3(0.1, 1, 0.1), 0.0, 0.7, 0.4, 0.12, 7.0],
		"orcus": [130, Color(1.0, 0.25, 0.35, 0.85), true, Vector3(0.2, 1, 0.1), 0.0, 1.6, 0.6, 0.15, 5.0],
	}
	var w: Array = W.get(P.id, W.endless)
	_weather = CPUParticles.new()
	_weather.amount = int(w[0]) if not game.touch_mode and game.vr == null else int(w[0]) / 2
	_weather.lifetime = float(w[8])
	_weather.preprocess = float(w[8])
	_weather.local_coords = false
	_weather.emission_shape = CPUParticles.EMISSION_SHAPE_BOX
	_weather.emission_box_extents = Vector3(22, 7, 22)
	_weather.direction = (w[3] as Vector3).normalized()
	_weather.spread = 12.0
	_weather.gravity = Vector3(0, -float(w[4]), 0)
	_weather.initial_velocity = float(w[5])
	_weather.initial_velocity_random = 0.4
	_weather.scale_amount = float(w[7])
	_weather.scale_amount_random = 0.5
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	_weather.mesh = q
	_weather.material_override = art.speck_mat(w[1], w[2])
	_weather.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	add_child(_weather)

# --- shots, bursts, things to pick up -----------------------------------------------

func _shot_mat(col: Color) -> Material:
	var key := col.to_html(false)
	if not _shot_mats.has(key):
		_shot_mats[key] = art.mat(col, 0.0, true)
	return _shot_mats[key]

# (foe: who a homing shot follows)
func shoot(from: Vector3, dir: Vector3, speed: float, dmg: float, col: Color, radius: float = 0.24, homing: float = 0.0, life: float = 6.0, why: String = "shot", foe: int = -1):
	if shots.size() > 140:
		return
	_add_shot(from, dir * speed, dmg, col, radius, homing, life, why, foe)
	if crowd() and is_host():
		_ev.append(["shot", _v(from), _v(dir * speed), stepify(dmg, 0.01), col.to_html(), radius, homing, life, why, foe])

func _add_shot(from: Vector3, vel: Vector3, dmg: float, col: Color, radius: float, homing: float, life: float, why: String, foe: int):
	var n = art.part("sphere", _shot_mat(col), from, Vector3.ONE * radius * 2.0)
	if not game.headless:
		n.add_child(art.part("quad", art.halo_mat(Color(col.r, col.g, col.b, 0.75)), Vector3(), Vector3.ONE * 3.4))
	add_child(n)
	shots.append([n, from, vel, dmg, life, radius, homing, why, foe])

# a circle on the ground that bursts after `delay` (and may stay as a pool for `linger` seconds)
# (own: the world's own weather around you, in your game only: the enemies' are everyone's)
func zone(at: Vector3, radius: float, delay: float, dmg: float, col: Color, linger: float = 0.0, own: bool = false):
	if zones.size() > 60:
		return
	_add_zone(at, radius, delay, dmg, col, linger, own)
	if not own and crowd() and is_host():
		_ev.append(["zone", stepify(at.x, 0.01), stepify(at.z, 0.01), radius, delay, stepify(dmg, 0.01), col.to_html(), linger])

func _add_zone(at: Vector3, radius: float, delay: float, dmg: float, col: Color, linger: float, own: bool):
	var m := SpatialMaterial.new()
	m.flags_unshaded = true
	m.flags_transparent = true
	m.albedo_color = Color(col.r, col.g, col.b, 0.15)
	var n = art.part("disc", m, Vector3(at.x, 0.06, at.z), Vector3(radius * 2.0, 1.0, radius * 2.0))
	add_child(n)
	zones.append([n, Vector3(at.x, 0, at.z), radius, delay, dmg, linger, 0.0, m, col, delay, own])

func blast(at: Vector3, radius: float, dmg: float, hurts_enemies: bool = false):
	epuff(at + Vector3(0, 0.8, 0), Color(1.0, 0.6, 0.2), radius * 2.2, 0.45)
	esfx("boom", -7.0, 1.7, at)
	for f in _foes:
		if not f.alive:
			continue
		var fp: Vector3 = f.pos
		var d: float = fp.distance_to(at)
		if d < radius:
			hurt_foe(f, dmg * (1.0 - d / radius * 0.6), at, 9.0, "blast")
	if hurts_enemies:
		for e in enemies.duplicate():
			if not e.dead and e.pos.distance_to(at) < radius:
				e.shot(60.0, e.tpos)

func _drop(at: Vector3, what: String):
	var uid := next_uid()
	_drop_local(at, what, uid)
	if crowd() and is_host():
		_ev.append(["drop", uid, what, stepify(at.x, 0.01), stepify(at.z, 0.01)])

func _drop_local(at: Vector3, what: String, uid: int):
	var cols := {"hp": Color("4dff6a"), "rapid": Color("ffd23c"), "double": Color("ff5a4a"), "shield": Color("5ad0ff")}
	var n := Spatial.new()
	n.translation = Vector3(at.x, 0.7, at.z)
	n.add_child(art.part("cube", art.mat(cols[what], 2.0), Vector3(), Vector3.ONE * (0.5 if what == "hp" else 0.62), Vector3(0.6, 0, 0.6)))
	if what == "hp":
		n.add_child(art.part("cube", art.mat(Color(1, 1, 1), 2.0), Vector3(), Vector3(0.62, 0.16, 0.16)))
		n.add_child(art.part("cube", art.mat(Color(1, 1, 1), 2.0), Vector3(), Vector3(0.16, 0.62, 0.16)))
	if not game.headless:
		n.add_child(art.part("quad", art.halo_mat(Color(cols[what].r, cols[what].g, cols[what].b, 0.6)), Vector3(), Vector3.ONE * 1.8))
		n.add_child(art.spot(Color(cols[what].r, cols[what].g, cols[what].b, 0.5), 2.2, true, -0.62))
	add_child(n)
	pickups.append([n, n.translation, what, 0.0, uid])

func drop_health(at: Vector3):
	var p := resolve(Vector3(at.x, 0, at.z), 0.8)
	_drop(p, "hp")

func _take(what: String):
	match what:
		"hp":
			game.heal(26.0)
		"rapid":
			game.rapid_t = 12.0
		"double":
			game.double_t = 12.0
		"shield":
			game.shield_t = 12.0
	game.sfx("pickup", -5.0, 1.0 if what == "hp" else 1.3)

# --- each step -----------------------------------------------------------------------

func step(dt: float):
	if _await:
		_await_t += dt
		if _await_t > (8.0 if game.net != null and game.net.ever else 3.0):
			_alone()
		return
	phase_t -= dt
	var pp: Vector3 = game.ppos
	_gather_foes()
	var host := is_host()
	if phase != "intro" and phase != "clear" and phase != "kei" and phase != "won" and game.alive:
		stage_secs += dt
	if host:
		_host_phase(dt, pp)
	else:
		_drawn_phase(dt)
	for e in enemies.duplicate():
		if not e.dead:
			if e.puppet:
				e.puppet_step(dt)
			else:
				e.step(dt)
	if host:
		_separate()
	for b in bosses.duplicate():
		if not b.dead:
			if b.puppet:
				b.puppet_step(dt)
			else:
				b.step(dt)
	_step_shots(dt, pp)
	_step_zones(dt, pp)
	_step_pickups(dt, pp)
	if not _coins.empty():
		_step_coins(dt, pp)
	if host:
		_keep_t += dt
		if _keep_t > 10.0:
			_keep_t = 0.0
			keep()
	if _weather != null:
		_weather.translation = pp + Vector3(0, 5.0, 0) + game.pvel * 0.6
	if phase == "fight" or phase == "boss":
		_hazard(dt, pp)
	if host:
		if crowd():
			_everyone_down()
			_send(dt)
		else:
			_ev.clear()
	else:
		_flush_hits(dt)

# the stage going on (the host's game)
func _host_phase(dt: float, pp: Vector3):
	match phase:
		"intro":
			if phase_t <= 0.0:
				phase = "fight"
				_next_wave()
		"fight":
			_fight(dt)
		"clear":
			if phase_t <= 0.0:
				stage += 1
				_begin()
		"over":
			if phase_t <= 0.0:
				phase = "gone"
				game.go("hub")
		"boss_intro":
			if phase_t <= 0.0:
				phase = "boss"
				var B: Dictionary = P.boss
				var count := 2 if B.get("twin", false) else 1
				total_boss_hp = 0.0
				if not _boss_back.empty():
					count = int(min(count, _boss_back.size())) # (a twin that was destroyed stays destroyed)
				for i in count:
					var b = _make_boss(["world", i], Vector3((i * 2 - (count - 1)) * 7.0, 0, -18.0))
					total_boss_hp += b.max_hp
					if i < _boss_back.size():
						b.check = clamp(float(_boss_back[i]), 0.05, 1.0)
						b.hp = b.max_hp * b.check
						b.gave = b.check
				if count == 1 and B.get("twin", false):
					total_boss_hp *= 2.0
					bosses[0].rage = 1.5
				_boss_back = []
				_world_changed()
		"boss":
			pass
		"kei":
			if _kei_step(dt, pp):
				times.append(stage_secs)
				phase = "won"
				phase_t = 4.5
		"won":
			if phase_t <= 0.0:
				phase = "gone"
				game.go("hub")

# the kei: turning where the boss fell; walk into it to take it (everyone has
# their own: each one who takes it has it)
func _kei_step(dt: float, pp: Vector3) -> bool:
	if _kei == null:
		return false
	_kei.rotation.y += dt * 2.2
	_kei.translation.y = 1.5 + sin(game.time * 2.0) * 0.25
	var d := Vector2(pp.x - _kei.translation.x, pp.z - _kei.translation.z).length()
	if d >= 1.9 or not game.alive:
		return false
	_kei.queue_free()
	_kei = null
	game.w_set("keis", index, true)
	if not shared:
		# (the world starts over: it can be played again)
		game.w_set("stage", index, 0)
		game.w_set("prog", index, null)
	game.save_now()
	game.sfx("unlock")
	game.sfx("pickup", 0.0, 0.8)
	game.hud.banner("KEI OBTAINED", "the kei of %s: %d of 5" % [P.name, game.keis_owned(2 if two else 1)], 4.5)
	return true

func _next_wave():
	if wave < waves.size():
		queue = waves[wave].duplicate()
		wave += 1
		if waves.size() > 1:
			banner_all("", "wave %d of %d" % [wave, waves.size()], 1.8)
		if wave > 1:
			heal_all(20.0) # (a breath between waves)
			if two:
				shards_all(Siamese.wave_shards(index, stage))
	keep()

func _fight(dt: float):
	spawn_cd -= dt
	if kind == "onslaught":
		timer -= dt
		if timer > 0.0 and spawn_cd <= 0.0 and enemies.size() < cap:
			spawn_cd = 1.1
			spawn_enemy(_pick_kind(), _spawn_point())
		if timer <= 0.0 and enemies.empty():
			_stage_clear()
		return
	if not queue.empty() and spawn_cd <= 0.0 and enemies.size() < cap:
		spawn_cd = 0.45
		spawn_enemy(queue.pop_back(), _spawn_point())
	if kind == "nests":
		for n in nests:
			n.t -= dt
			n.node.scale = Vector3.ONE * (1.0 + sin(game.time * 3.0 + n.tpos.x) * 0.04)
			if n.t <= 0.0:
				n.t = 8.0
				if enemies.size() < cap:
					var k2 := _pick_kind()
					if k2 == "brute":
						k2 = _roster()[0]
					var a := rng.randf() * TAU
					spawn_enemy(k2, n.tpos + Vector3(cos(a), 0, sin(a)) * 2.6)
		if nests.empty() and enemies.empty() and queue.empty():
			_stage_clear()
		return
	if queue.empty() and enemies.empty() and bosses.empty():
		if wave < waves.size():
			_next_wave()
		elif endless:
			if _big == "champion":
				_big = ""
				_spawn_champion()
			elif _big == "boss":
				_big = ""
				_spawn_endless_boss()
			else:
				_round_clear()
		elif kind == "champion" and wave == waves.size():
			wave += 1
			_spawn_champion()
			keep()
		else:
			_stage_clear()

func _champion_def() -> Dictionary:
	return {"name": "CHAMPION OF " + P.name, "sub": "", "hp": 1500.0 * (1.0 + stage * 0.05), "r": 1.5, "h": 3.6, "spd": 3.3, "fly": 0.0,
		"col": P.enemy, "look": "champion", "summon": [_roster()[0]],
		"phases": [{"to": 0.5, "gap": 1.6, "atk": ["ring", "charge", "aim", "summon"]}, {"to": 0.0, "gap": 1.2, "atk": ["ring2", "charge", "zones", "summon", "fan"]}]}

func _spawn_champion():
	var b = _make_boss(["champion"], _spawn_point())
	total_boss_hp = b.max_hp
	_world_changed()
	banner_all("", "their champion", 2.2)
	esfx("roar", -7.0, 1.1, b.pos)

# a boss from what it is (ref: so another game can make the same one)
#   ["world", i]       this world's boss (i: which of the twins)
#   ["champion"]       a stage's champion
#   ["endless", n, i]  endless mode's n-th boss
func _make_boss(ref: Array, at: Vector3):
	var b = Boss.new()
	add_child(b)
	var what := String(ref[0])
	var i := 0
	match what:
		"champion":
			b.setup(self, _champion_def(), at, (0.7 + 0.3 * float(P.diff)) * BOSS_TUNE, dmg_scale(), true)
		"endless":
			var n := int(ref[1])
			i = int(ref[2]) if ref.size() > 2 else 0
			var src: Dictionary = Siamese.PLANETS[(n - 1) % Siamese.PLANETS.size()]
			var B: Dictionary = src.boss.duplicate()
			B["look"] = src.id
			b.setup(self, B, at, 0.35 + 0.2 * (n - 1), 1.0 + 0.1 * (n - 1))
		_:
			i = int(ref[1]) if ref.size() > 1 else 0
			b.setup(self, P.boss, at, BOSS_TUNE, 0.9 + 0.2 * float(P.diff))
	if i == 1:
		b.gap = 4.0
		b.atk_i = 2 # (the twins don't do the same thing at once)
	b.ref = ref
	b.uid = next_uid()
	bosses.append(b)
	targets.append(b)
	return b

# endless mode, every tenth wave: one of the five worlds' bosses (in turn, tougher each time round)
func _spawn_endless_boss():
	var n := (stage + 1) / 10
	var src: Dictionary = Siamese.PLANETS[(n - 1) % Siamese.PLANETS.size()]
	var B: Dictionary = src.boss.duplicate()
	B["look"] = src.id
	var count := 2 if B.get("twin", false) else 1
	total_boss_hp = 0.0
	for i in count:
		var b = _make_boss(["endless", n, i], Vector3((i * 2 - (count - 1)) * 7.0, 0, -18.0))
		total_boss_hp += b.max_hp
	_world_changed()
	banner_all(B.name, "", 3.0)
	esfx("roar", -4.0, 0.8, Vector3())

# endless mode: a wave is done
func _round_clear():
	times.append(stage_secs)
	_clear_shots()
	give_to("all", 20 + 10 * (stage + 1), game.ppos + game.forward() * 2.0 + Vector3(0, 1.0, 0))
	heal_all(30.0)
	if crowd():
		# (endless mode together: the ones who were down are back for the next wave)
		game.revive()
		_ev.append(["revive"])
	if (stage + 1) % 3 == 0:
		_drop(game.ppos + game.forward() * 3.0, "hp")
	stage += 1
	stage_secs = 0.0
	game.save_now()
	_begin_round()

func _stage_clear():
	times.append(stage_secs)
	phase = "clear"
	phase_t = 5.0
	if shared:
		keep()
	else:
		game.w_set("stage", index, int(max(game.w_stage(index), stage + 1)))
		game.w_set("prog", index, null)
	if crowd():
		_ev.append(["clear", stage])
	give_to("all", 60 + 15 * stage + 20 * index, game.ppos + game.forward() * 2.0 + Vector3(0, 1.0, 0))
	if two:
		shards_all(Siamese.wave_shards(index, stage) * 2) # (the stage's last wave, and the stage)
	game.save_now()
	_clear_shots()
	var f: Vector3 = game.ppos + game.forward() * 3.0
	_drop(f, "hp")
	banner_all("STAGE CLEAR", "%d of %d" % [stage + 1, stages] if stage + 1 < stages else "the boss is next", 3.5)
	esfx("pickup", -2.0, 0.7, Vector3())

# enemies don't stand in each other
func _separate():
	var n := enemies.size()
	for i in n:
		var a = enemies[i]
		for j in range(i + 1, n):
			var b = enemies[j]
			var dx: float = b.pos.x - a.pos.x
			var dz: float = b.pos.z - a.pos.z
			var need: float = a.r + b.r
			var d2 := dx * dx + dz * dz
			if d2 < need * need and d2 > 0.0001:
				var d := sqrt(d2)
				var k := (need - d) * 0.5 / d
				a.pos.x -= dx * k
				a.pos.z -= dz * k
				b.pos.x += dx * k
				b.pos.z += dz * k

func _step_shots(dt: float, _pp: Vector3):
	var host := is_host()
	var i := 0
	while i < shots.size():
		var s = shots[i]
		if s[6] > 0.0:
			# (follows its player, turning only so fast)
			var chest: Vector3 = _foe_pos(int(s[8])) + Vector3(0, 0.95, 0)
			var want: Vector3 = (chest - s[1]).normalized() * s[2].length()
			s[2] = s[2].linear_interpolate(want, min(1.0, s[6] * dt)).normalized() * s[2].length()
		s[1] += s[2] * dt
		s[4] -= dt
		var p: Vector3 = s[1]
		var gone: bool = s[4] <= 0.0 or p.y < 0.05 or p.x * p.x + p.z * p.z > (R + 3.0) * (R + 3.0)
		if not gone:
			# (the body is a line from the feet to the head; the host's game says who is hurt)
			for f in _foes:
				if not f.alive:
					continue
				var fp: Vector3 = f.pos
				var dy: float = clamp(p.y, fp.y + 0.2, fp.y + 1.7)
				if Vector3(p.x - fp.x, p.y - dy, p.z - fp.z).length() < s[5] + 0.45:
					if host:
						hurt_foe(f, s[3], p - s[2] * 0.1, 2.0, s[7])
					gone = true
					break
			if not gone:
				for so in solids:
					if p.y < so[3]:
						var dx: float = p.x - so[0]
						var dz: float = p.z - so[1]
						if dx * dx + dz * dz < so[2] * so[2]:
							gone = true
							break
		if gone:
			s[0].queue_free()
			shots.remove(i)
		else:
			s[0].translation = p
			i += 1

func _in_zone(z, p: Vector3, alive: bool) -> bool:
	return alive and Vector2(p.x - z[1].x, p.z - z[1].z).length() < z[2] and p.y < 1.5

func _step_zones(dt: float, pp: Vector3):
	var host := is_host()
	var i := 0
	while i < zones.size():
		var z = zones[i]
		var own: bool = z[10]
		z[6] += dt
		var inside: bool = _in_zone(z, pp, game.alive)
		var done := false
		if z[3] > 0.0:
			z[3] -= dt
			var k: float = 1.0 - z[3] / z[9]
			z[7].albedo_color.a = 0.12 + 0.45 * k * k
			if z[3] <= 0.0:
				if own:
					if inside:
						game.hurt(z[4], z[1], 0.0, "zone")
				elif host:
					for f in _foes:
						if _in_zone(z, f.pos, f.alive):
							hurt_foe(f, z[4], z[1], 0.0, "zone")
				game.puff(z[1] + Vector3(0, 1.0, 0), z[8], z[2] * 2.0, 0.3)
				game.sfx("zap" if z[5] <= 0.0 else "spit", -10.0, rand_range(0.8, 1.1))
				if z[5] <= 0.0:
					done = true
				else:
					z[6] = 0.0
					z[7].albedo_color.a = 0.5
		else:
			# a pool that stays (it slows whoever is in it, in their own game)
			if inside:
				game.slow_t = 0.4
			z[9] -= dt
			if z[9] <= 0.0:
				z[9] = 0.5
				if own:
					if inside:
						game.hurt(z[4] * 0.3, Vector3(), 0.0, "pool")
				elif host:
					for f in _foes:
						if _in_zone(z, f.pos, f.alive):
							hurt_foe(f, z[4] * 0.3, Vector3(), 0.0, "pool")
			if z[6] > z[5]:
				done = true
			elif z[6] > z[5] - 1.0:
				z[7].albedo_color.a = 0.5 * (z[5] - z[6])
		if done:
			z[0].queue_free()
			zones.remove(i)
		else:
			i += 1

func _step_pickups(dt: float, pp: Vector3):
	var i := 0
	while i < pickups.size():
		var p = pickups[i]
		p[3] += dt
		var d := Vector2(pp.x - p[1].x, pp.z - p[1].z).length()
		if d < 4.0 and d > 0.01 and game.alive:
			p[1] += Vector3(pp.x - p[1].x, 0, pp.z - p[1].z) / d * 9.0 * dt
		p[0].translation = p[1] + Vector3(0, sin(p[3] * 3.0) * 0.15, 0)
		p[0].rotation.y += dt * 2.5
		if d < 1.3 and game.alive and pp.y < 2.5:
			_take(p[2])
			if is_host():
				if crowd():
					_ev.append(["untake", int(p[4])])
			elif game.net != null:
				game.net.send_host({"take": int(p[4])})
			p[0].queue_free()
			pickups.remove(i)
		elif p[3] > 40.0:
			p[0].queue_free()
			pickups.remove(i)
		else:
			i += 1

# is the sun kept off this point by a rock
func shaded(p: Vector3) -> bool:
	var o := p + Vector3(0, 1.0, 0)
	for s in solids:
		var t := ray_cyl(o, SUN, s)
		if t >= 0.0 and t < 14.0:
			return true
	return false

# The world's weather. The host's game starts it (for everybody: the flare,
# dust and wind go to the others as "hz"; acid and lightning come down around
# every player, as circles everyone sees); each game feels it where its player is.
func _hazard(dt: float, pp: Vector3):
	var slow := 1.6 if phase == "boss" else 1.0
	var e: Environment = game.env
	if hazard_on > 0.0:
		hazard_on -= dt
		hazard_tick -= dt
		match P.hazard:
			"flare":
				if hazard_on < 4.0:
					warn = "SOLAR FLARE"
					e.ambient_light_energy = 2.4
					if hazard_tick <= 0.0:
						hazard_tick = 0.5
						if game.alive and not shaded(pp):
							game.hurt(3.0, Vector3(), 0.0, "flare")
							game.hud.flash(Color(1.0, 0.85, 0.5, 0.25))
				else:
					warn = "SOLAR FLARE COMING: GET BEHIND A ROCK"
			"dust":
				warn = "DUST STORM"
				e.fog_depth_end = lerp(e.fog_depth_end, 17.0, min(1.0, dt * 0.8))
			"wind":
				warn = "WIND"
				game.push += wind_dir * 30.0 * dt
		if hazard_on <= 0.0:
			warn = ""
			e.ambient_light_energy = 1.0
		return
	if P.hazard == "dust" and e.fog_depth_end < _fog_far:
		e.fog_depth_end = min(_fog_far, e.fog_depth_end + dt * 22.0)
	if not is_host():
		return # (the host's game says when: net_world "hz")
	hazard_t -= dt
	if hazard_t > 0.0:
		return
	match P.hazard:
		"flare":
			hazard_t = 36.0 * slow
			hazard_on = 7.5
			esfx("siren", -8.0, 1.0, Vector3())
		"acid":
			hazard_t = 9.0 * slow
			for f in _foes:
				if not f.alive:
					continue
				var fp: Vector3 = f.pos
				var fv: Vector3 = f.vel
				zone(fp + fv * 0.5, 2.6, 1.4, 9.0, Color("c8ff2e"), 3.0)
				for i in 2:
					var a := rng.randf() * TAU
					zone(fp + Vector3(cos(a), 0, sin(a)) * rng.randf_range(3.0, 9.0), 2.4, 1.5, 9.0, Color("c8ff2e"), 3.0)
		"dust":
			hazard_t = 44.0 * slow
			hazard_on = 14.0
		"wind":
			hazard_t = 15.0 * slow
			hazard_on = 4.0
			var a2 := rng.randf() * TAU
			wind_dir = Vector3(cos(a2), 0, sin(a2))
		"lightning":
			hazard_t = 4.6 * slow
			for f in _foes:
				if not f.alive:
					continue
				var fp: Vector3 = f.pos
				var fv: Vector3 = f.vel
				zone(fp + fv * 0.6, 3.0, 1.1, 15.0, Color("d8c0ff"))
				for i in 2:
					var a3 := rng.randf() * TAU
					zone(fp + Vector3(cos(a3), 0, sin(a3)) * rng.randf_range(4.0, 14.0), 2.8, 1.2, 15.0, Color("d8c0ff"))
	if hazard_on > 0.0 and crowd():
		_ev.append(["hz", hazard_on, stepify(wind_dir.x, 0.001), stepify(wind_dir.z, 0.001)])

func resolve_big(p: Vector3, r: float) -> Vector3:
	return resolve(p, r)

# --- what the screen says --------------------------------------------------------------

func hud_info() -> Dictionary:
	var title := "%s   STAGE %d / %d" % [P.name, min(stage + 1, stages), stages]
	var line := ""
	var boss = null
	if kind == "boss":
		title = "%s   THE BOSS" % P.name
	if endless:
		title = "ENDLESS   WAVE %d" % (stage + 1)
	if phase == "fight":
		match kind:
			"endless":
				line = "enemies left %d      your best: wave %d" % [enemies.size() + _queue_n(), int(game.data.best)]
			"onslaught":
				line = "hold on  %d:%02d" % [int(max(timer, 0.0)) / 60, int(max(timer, 0.0)) % 60] if timer > 0.0 else "destroy the rest: %d" % enemies.size()
			"nests":
				line = "nests %d    enemies %d" % [nests.size(), enemies.size()]
			_:
				line = "wave %d / %d    enemies left %d" % [min(wave, waves.size()), waves.size(), enemies.size() + _queue_n()]
	if not bosses.empty():
		var hp := 0.0
		for b in bosses:
			hp += max(b.hp, 0.0)
		boss = [bosses[0].title, hp / max(total_boss_hp, 1.0)]
	return {"title": title, "line": line, "boss": boss, "warn": warn}

func prompt() -> String:
	if phase == "kei":
		return "the kei is where the boss fell"
	return ""

# --- together (SdNet) ------------------------------------------------------------------
# The host's game runs everything above and sends, ten times a second, where
# the enemies, bosses and nests are and how hurt (_snapshot), with what happened
# since the last time (_ev: sounds, bursts, shots, circles on the ground,
# banners, coins, health, damage to another player...). When something big
# changes (a stage begins, a boss comes) the whole world goes (_full). The
# others' games draw it (net_world) and send their hits (send_hit -> net_hit).

var _uid := 0
var _remote_shooter := -1 # (whose hit is being counted: another player's, sent to the host)
var _ev := []
var _send_t := 0.0
var _meta_t := 0.0
var _full_due := false
var _hits := []
var _hits_t := 0.0
var _rocks_args := [0, false, []]
var _q_n := 0
var _all_down := false
var _left_t := -1.0
var _drawn := false # (this game draws another's world)
var _have_world := false
var _meta_in := {}
var _foes := [] # this step's players: [{id, pos, vel, alive, me}]
var _pushes := {} # (a boss pulling another player: sent together)

func is_host() -> bool:
	return game.net == null or game.net.is_host()

func crowd() -> bool:
	return game.net != null and game.net.crowd()

func my_id() -> int:
	return int(game.net.me) if game.net != null else -1

func next_uid() -> int:
	_uid += 1
	return _uid

func who_shoots() -> int:
	return _remote_shooter if _remote_shooter >= 0 else my_id()

func _v(v: Vector3) -> Array:
	return [stepify(v.x, 0.01), stepify(v.y, 0.01), stepify(v.z, 0.01)]

func _vin(a) -> Vector3:
	if a is Array and a.size() >= 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3()

func _gather_foes():
	_foes = [{"id": my_id(), "pos": game.ppos, "vel": game.pvel, "alive": game.alive, "me": true}]
	if crowd():
		for p in game.net.people():
			p["me"] = false
			_foes.append(p)

func foes() -> Array:
	return _foes

func _foe_pos(id: int) -> Vector3:
	for f in _foes:
		if int(f.id) == id:
			return f.pos
	return game.ppos

# the player an enemy goes for: the one it went for while they are here and
# alive, looked at again every second or so (the nearest one that is alive)
func foe_for(e) -> Dictionary:
	if _foes.empty():
		_gather_foes()
	var cur = null
	for f in _foes:
		if int(f.id) == int(e.foe_id):
			cur = f
			break
	if cur == null or not cur.alive or e.foe_t <= 0.0:
		e.foe_t = 1.2
		var best = null
		var bd := 1e20
		for f in _foes:
			if not f.alive:
				continue
			var fp: Vector3 = f.pos
			var d: float = Vector2(fp.x - e.pos.x, fp.z - e.pos.z).length()
			if d < bd:
				bd = d
				best = f
		if best != null:
			cur = best
		elif cur == null:
			cur = _foes[0]
		e.foe_id = int(cur.id)
	return cur

func hurt_foe(f: Dictionary, dmg: float, from: Vector3, knock: float = 0.0, why: String = ""):
	if f.me:
		game.hurt(dmg, from, knock, why)
	elif crowd():
		_ev.append(["hurt", int(f.id), stepify(dmg, 0.01), _v(from), knock, why])

func push_foe(f: Dictionary, v: Vector3):
	if f.me:
		game.push += v
	else:
		_pushes[int(f.id)] = _pushes.get(int(f.id), Vector3()) + v

# sounds, bursts, lines, banners and health: here, and in the others' games
func esfx(n: String, db: float, pitch: float, at: Vector3):
	game.sfx(n, db, pitch)
	if crowd() and is_host():
		_ev.append(["sfx", n, db, pitch, _v(at)])

func epuff(at: Vector3, col: Color, size: float, life: float):
	game.puff(at, col, size, life)
	if crowd() and is_host():
		_ev.append(["puff", _v(at), col.to_html(), size, life])

func eline(a: Vector3, b: Vector3, col: Color, wide: float, secs: float):
	game.line_fx(a, b, col, wide, secs)
	if crowd() and is_host():
		_ev.append(["line", _v(a), _v(b), col.to_html(), wide, secs])

func banner_all(a: String, b: String, secs: float):
	game.hud.banner(a, b, secs)
	if crowd() and is_host():
		_ev.append(["ban", a, b, secs])

func heal_all(n: float):
	game.heal(n)
	if crowd() and is_host():
		_ev.append(["heal", n])

# Savvys Shards (the second base's worlds): to everyone here
func shards_all(n: int):
	game.add_shards(n)
	if crowd() and is_host():
		_ev.append(["shards", n])

# Jarvis coins: to one player (who: their id) or to everyone here ("all")
func give_to(who, n: int, at: Vector3):
	var all := typeof(who) == TYPE_STRING
	if all or int(who) == my_id():
		_give(n, at)
	if crowd() and is_host() and (all or int(who) != my_id()):
		_ev.append(["coins", who, n, _v(at)])

func _queue_n() -> int:
	return queue.size() if is_host() else _q_n

func _world_changed():
	_full_due = true

# endless mode together: down until the wave is over (or everyone is down)
func hold_dead() -> bool:
	return endless and crowd() and phase != "over" and phase != "gone"

# the host: everyone down at once: the wave starts again (endless: the run is over)
func _everyone_down():
	for f in _foes:
		if f.alive:
			_all_down = false
			return
	if _all_down:
		return
	_all_down = true
	if endless:
		_run_over()
	else:
		_world_reset()

# --- the host's side

func _snapshot() -> Dictionary:
	var es := []
	for e in enemies:
		es.append([e.uid, e.kind, stepify(e.pos.x, 0.01), stepify(e.pos.y, 0.01), stepify(e.pos.z, 0.01), stepify(e.rotation.y, 0.01), int(round(clamp(e.hp / e.max_hp, 0.0, 1.0) * 1000.0))])
	var bs := []
	for b in bosses:
		bs.append([b.uid, stepify(b.pos.x, 0.01), stepify(b.pos.y, 0.01), stepify(b.pos.z, 0.01), stepify(b.rotation.y, 0.01), int(round(b.frac() * 1000.0)),
			1 if b.beam_t > 0.0 else 0, stepify(b.beam_a, 0.001), 1 if b.beam_t > 3.8 else 0, 1 if b.wind > 0.0 else 0])
	var ns := []
	for n in nests:
		ns.append([n.uid, int(round(clamp(n.hp / n.max_hp, 0.0, 1.0) * 1000.0))])
	return {"ph": phase, "pt": stepify(phase_t, 0.01), "k": kind, "st": stage, "w": wave, "q": queue.size(), "tm": stepify(timer, 0.1), "e": es, "b": bs, "n": ns}

func _meta() -> Dictionary:
	return {"waves": waves, "queue": queue, "cap": cap, "tf": timer_full, "mix": _mix, "big": _big, "tb": total_boss_hp}

func _full() -> Dictionary:
	var d := _snapshot()
	d["full"] = 1
	d["meta"] = _meta()
	d["rocks"] = _rocks_args
	var ns := []
	for n in nests:
		ns.append([n.uid, stepify(n.tpos.x, 0.01), stepify(n.tpos.z, 0.01), n.hp, n.max_hp])
	d["nests"] = ns
	var bs := []
	for b in bosses:
		bs.append([b.uid, b.ref, stepify(b.pos.x, 0.01), stepify(b.pos.z, 0.01), b.hp, b.check, b.gave])
	d["bosses"] = bs
	var ps := []
	for p in pickups:
		ps.append([p[4], p[2], stepify(p[1].x, 0.01), stepify(p[1].z, 0.01)])
	d["picks"] = ps
	if _kei != null:
		d["kei"] = [stepify(_kei.translation.x, 0.01), stepify(_kei.translation.z, 0.01)]
	return d

func _send(dt: float):
	_send_t -= dt
	if _send_t > 0.0:
		return
	_send_t = 0.1
	var d: Dictionary = _full() if _full_due else _snapshot()
	_full_due = false
	_meta_t -= 0.1
	if _meta_t <= 0.0 and not d.has("meta"):
		_meta_t = 1.0
		d["meta"] = _meta()
	for id in _pushes:
		var v: Vector3 = _pushes[id]
		_ev.append(["push", id, stepify(v.x, 0.01), stepify(v.z, 0.01)])
	_pushes.clear()
	if not _ev.empty():
		d["ev"] = _ev.slice(0, 249) if _ev.size() > 250 else _ev
		_ev = _ev.slice(250, _ev.size() - 1) if _ev.size() > 250 else []
	game.net.send_world(d)

func _by_uid(uid: int):
	for e in enemies:
		if e.uid == uid:
			return e
	for b in bosses:
		if b.uid == uid:
			return b
	for n in nests:
		if n.uid == uid:
			return n
	return null

# another player's hits (and what they picked up)
func net_hit(from: int, d: Dictionary):
	if not is_host():
		return
	var hs = d.get("h", null)
	if hs is Array:
		for h in hs:
			if h is Array and h.size() >= 2:
				var t = _by_uid(int(h[0]))
				if t != null and not t.dead:
					_remote_shooter = from
					t.shot(clamp(float(h[1]), 0.0, 1e7), t.tpos)
					_remote_shooter = -1
	if d.has("take"):
		_unpick(int(d.take))
		if crowd():
			_ev.append(["untake", int(d.take)])

func net_newcomer(id: int):
	if is_host() and id >= 0 and game.net != null:
		game.net.send_world(_full(), id)

# who runs the world changed (you came in, or the host left)
func net_role():
	if _await:
		if game.net == null or not game.net.joined:
			return
		if is_host():
			_start_from(game.net.spot)
			return
		_await = false
	if is_host():
		if _drawn:
			_take_over()
	elif not _drawn:
		# someone else's game runs it: this game's is dropped, theirs comes
		_clear_all()
		_ev.clear()
		_drawn = true
		_have_world = false
		phase = "wait"

# this game runs the world now, from where it was drawing it
func _take_over():
	_drawn = false
	var top := _uid
	for e in enemies:
		e.puppet = false
		e.foe_t = 0.0
		e.vel = Vector3()
		top = int(max(top, e.uid))
	for b in bosses:
		b.puppet = false
		b.events.clear()
		b.busy = 0.0
		b.gap = 2.0
		top = int(max(top, b.uid))
	for n in nests:
		top = int(max(top, n.uid))
	for p in pickups:
		top = int(max(top, int(p[4])))
	_uid = top
	var m: Dictionary = _meta_in
	if m.get("waves") is Array:
		waves = m.waves.duplicate(true)
	if m.get("queue") is Array:
		queue = m.queue.duplicate()
	cap = int(m.get("cap", cap))
	timer_full = float(m.get("tf", timer_full))
	if m.get("mix") is Array:
		_mix = m.mix.duplicate()
	_big = String(m.get("big", ""))
	total_boss_hp = float(m.get("tb", total_boss_hp))
	spawn_cd = 1.5
	if phase == "wait":
		if shared and game.net != null:
			_start_from(game.net.spot)
		else:
			_begin()
	elif phase_t < 0.5:
		phase_t = 0.5
	_full_due = true

# --- the others' side

# your hits on what the host's game runs: sent together, twenty times a second at most
func send_hit(uid: int, dmg: float):
	if _hits.size() < 200:
		_hits.append([uid, stepify(dmg, 0.01)])

func _flush_hits(dt: float):
	_hits_t -= dt
	if _hits_t > 0.0 or _hits.empty() or game.net == null:
		return
	_hits_t = 0.05
	var n: int = min(40, _hits.size())
	game.net.send_host({"h": _hits.slice(0, n - 1)})
	_hits = _hits.slice(n, _hits.size() - 1) if _hits.size() > n else []

func _drawn_phase(dt: float):
	if _kei_step(dt, game.ppos):
		_left_t = 4.5
	if _left_t > 0.0:
		_left_t -= dt
		if _left_t <= 0.0:
			_left_t = -1.0
			phase = "gone"
			game.go("hub")

func net_world(d: Dictionary):
	if is_host():
		return
	if d.has("full"):
		_apply_full(d)
	if not _have_world:
		return
	_apply_snap(d)
	if d.get("meta") is Dictionary:
		_meta_in = d.meta
		if d.meta.get("waves") is Array:
			waves = d.meta.waves.duplicate(true)
		total_boss_hp = float(d.meta.get("tb", total_boss_hp))
	var ev = d.get("ev", null)
	if ev is Array:
		for e in ev:
			if e is Array and not e.empty():
				_apply_ev(e)

func _apply_full(d: Dictionary):
	_clear_all()
	_have_world = true
	_drawn = true
	_resume = null
	stage = int(d.get("st", stage))
	kind = String(d.get("k", kind))
	phase = String(d.get("ph", phase))
	phase_t = float(d.get("pt", 1.0))
	if d.get("meta") is Dictionary:
		var m: Dictionary = d.meta
		_meta_in = m
		if m.get("waves") is Array:
			waves = m.waves.duplicate(true)
		if m.get("mix") is Array:
			_mix = m.mix.duplicate()
		_big = String(m.get("big", ""))
		total_boss_hp = float(m.get("tb", 1.0))
	var ns = d.get("nests", [])
	if ns is Array:
		for v in ns:
			if v is Array and v.size() >= 5:
				var n = _make_nest(Vector3(float(v[1]), 1.4, float(v[2])))
				n.uid = int(v[0])
				n.max_hp = float(v[4])
				n.hp = float(v[3])
	var ra = d.get("rocks", null)
	if ra is Array and ra.size() >= 3 and int(ra[0]) > 0:
		_build_rocks(int(ra[0]), bool(ra[1]), ra[2])
	var bs = d.get("bosses", [])
	if bs is Array:
		for v in bs:
			if v is Array and v.size() >= 7 and v[1] is Array and not v[1].empty():
				var b = _make_boss(v[1], Vector3(float(v[2]), 0, float(v[3])))
				b.uid = int(v[0])
				b.puppet = true
				b.hp = float(v[4])
				b.check = float(v[5])
				b.gave = float(v[6])
				b.net_to = b.pos
	var ps = d.get("picks", [])
	if ps is Array:
		for v in ps:
			if v is Array and v.size() >= 4:
				_drop_local(Vector3(float(v[2]), 0, float(v[3])), String(v[1]), int(v[0]))
	var k = d.get("kei", null)
	if k is Array and k.size() >= 2:
		_spawn_kei(Vector3(float(k[0]), 0, float(k[1])))

func _apply_snap(d: Dictionary):
	phase = String(d.get("ph", phase))
	phase_t = float(d.get("pt", phase_t))
	kind = String(d.get("k", kind))
	stage = int(d.get("st", stage))
	wave = int(d.get("w", wave))
	_q_n = int(d.get("q", 0))
	timer = float(d.get("tm", timer))
	if endless and int(game.data.best) < stage + 1:
		game.data.best = stage + 1
	# the enemies: new ones made, gone ones taken away
	var seen := {}
	var es = d.get("e", [])
	if es is Array:
		var have := {}
		for e in enemies:
			have[e.uid] = e
		for v in es:
			if not (v is Array) or v.size() < 7:
				continue
			var uid := int(v[0])
			seen[uid] = true
			var e = have.get(uid, null)
			var at := Vector3(float(v[2]), float(v[3]), float(v[4]))
			if e == null:
				if not Siamese.is_kind(String(v[1])) or enemies.size() >= 200:
					continue
				e = Enemy.new()
				add_child(e)
				e.setup(self, String(v[1]), at, hp_scale(), dmg_scale())
				e.uid = uid
				e.puppet = true
				e.pos = at
				enemies.append(e)
				targets.append(e)
			e.net_to = at
			e.net_rot = float(v[5])
			e.hp = e.max_hp * float(v[6]) / 1000.0
		for e in enemies.duplicate():
			if not seen.has(e.uid):
				enemies.erase(e)
				targets.erase(e)
				e.queue_free()
	var bs = d.get("b", [])
	if bs is Array:
		var bseen := {}
		for v in bs:
			if not (v is Array) or v.size() < 10:
				continue
			bseen[int(v[0])] = true
			for b in bosses:
				if b.uid == int(v[0]):
					b.net_to = Vector3(float(v[1]), float(v[2]), float(v[3]))
					b.net_rot = float(v[4])
					b.hp = b.max_hp * float(v[5]) / 1000.0
					b.net_beam = [int(v[6]) != 0, float(v[7]), int(v[8]) != 0]
					b.net_wind = int(v[9]) != 0
		for b in bosses.duplicate():
			if not bseen.has(b.uid):
				bosses.erase(b)
				targets.erase(b)
				b.cleanup()
				b.queue_free()
	var ns = d.get("n", [])
	if ns is Array:
		var nseen := {}
		for v in ns:
			if v is Array and v.size() >= 2:
				nseen[int(v[0])] = true
				for n in nests:
					if n.uid == int(v[0]):
						n.hp = n.max_hp * float(v[1]) / 1000.0
		for n in nests.duplicate():
			if not nseen.has(n.uid):
				_nest_gone(n)

func _unpick(uid: int):
	for i in range(pickups.size() - 1, -1, -1):
		if int(pickups[i][4]) == uid:
			pickups[i][0].queue_free()
			pickups.remove(i)

func _apply_ev(e: Array):
	var me := my_id()
	match String(e[0]):
		"sfx":
			if e.size() >= 5:
				var at := _vin(e[4])
				game.sfx(String(e[1]), float(e[2]) - min(at.distance_to(game.ppos), 40.0) * 0.3, float(e[3]))
		"puff":
			if e.size() >= 5:
				game.puff(_vin(e[1]), Color(String(e[2])), float(e[3]), float(e[4]))
		"line":
			if e.size() >= 6:
				game.line_fx(_vin(e[1]), _vin(e[2]), Color(String(e[3])), float(e[4]), float(e[5]))
		"ban":
			if e.size() >= 4:
				game.hud.banner(String(e[1]), String(e[2]), float(e[3]))
		"heal":
			game.heal(float(e[1]))
		"shards":
			if e.size() >= 2:
				game.add_shards(int(e[1]))
		"coins":
			if e.size() >= 4 and (typeof(e[1]) == TYPE_STRING or int(e[1]) == me):
				_give(int(e[2]), _vin(e[3]))
		"kill":
			if int(e[1]) == me:
				game.data.kills += 1
		"hurt":
			if e.size() >= 6 and int(e[1]) == me:
				game.hurt(float(e[2]), _vin(e[3]), float(e[4]), String(e[5]))
		"push":
			if e.size() >= 4 and int(e[1]) == me:
				game.push += Vector3(float(e[2]), 0, float(e[3]))
		"shot":
			if e.size() >= 10 and shots.size() <= 140:
				var v := _vin(e[2])
				_add_shot(_vin(e[1]), v, float(e[3]), Color(String(e[4])), float(e[5]), float(e[6]), float(e[7]), String(e[8]), int(e[9]))
		"zone":
			if e.size() >= 8 and zones.size() <= 60:
				_add_zone(Vector3(float(e[1]), 0, float(e[2])), float(e[3]), float(e[4]), float(e[5]), Color(String(e[6])), float(e[7]), false)
		"drop":
			if e.size() >= 5:
				_drop_local(Vector3(float(e[3]), 0, float(e[4])), String(e[2]), int(e[1]))
		"untake":
			_unpick(int(e[1]))
		"kei":
			if e.size() >= 3:
				_spawn_kei(Vector3(float(e[1]), 0, float(e[2])))
		"clear":
			if not endless and not shared:
				game.w_set("stage", index, int(max(game.w_stage(index), int(e[1]) + 1)))
				game.w_set("prog", index, null)
				game.save_now()
		"reset":
			_clear_shots()
		"revive":
			game.revive()
		"hz":
			if e.size() >= 4:
				hazard_on = float(e[1])
				hazard_tick = 0.0
				wind_dir = Vector3(float(e[2]), 0, float(e[3]))
		"over":
			game.save_now()
			game.hud.banner("THE RUN IS OVER", "you got to wave %d. Your best is wave %d." % [int(e[1]), int(game.data.best)], 4.0)
			_left_t = 4.0
