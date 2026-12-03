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
	func shot(d, p):
		if dead:
			return
		hp -= d
		planet.game.puff(p, planet.P.enemy[1], 0.6, 0.2)
		planet.game.sfx("hit", -10.0, 0.6)
		if hp <= 0.0:
			dead = true
			planet.nest_died(self)

var index := 0
var endless := false
var P := {}
var stage := 0 # (in endless mode: the wave, from 0)
var _mix := [] # (endless mode: this wave's kinds)
var _big := "" # (endless mode: what comes after this wave's enemies: "", "champion", "boss")
var _resume = null # where this world was left (game.data.prog), used by the first _begin()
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
	endless = index >= Siamese.PLANETS.size()
	P = Siamese.ENDLESS if endless else Siamese.PLANETS[index]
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
	if endless:
		stage = 0
	else:
		stage = int(game.data.stage[index])
		_resume = game.data.prog[index]
	_begin()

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

func _build_rocks(count: int, ring_only: bool = false):
	for c in _rocks.get_children():
		c.queue_free()
	solids.clear()
	for n in nests:
		solids.append(n.solid)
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
	return int(ceil(float(Siamese.COINS.get(k, 2)) * mul))

# the kinds this stage has: its own mix, and (from the fourth stage) the world's own kind
func _roster() -> Array:
	if endless:
		return _mix
	var ro: Array = Siamese.STAGE_MIX[stage % Siamese.STAGE_MIX.size()].duplicate()
	var native: String = Siamese.NATIVE[index]
	if stage >= 3 and not ro.has(native):
		ro.append(native)
	return ro

# "runners, spitters and bombers"
func _roster_words() -> String:
	var names := []
	for k in _roster():
		names.append(String(Siamese.KIND_NAMES.get(k, k)))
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
	if endless:
		return
	if game.data.keis[index] or phase == "clear" or phase == "kei" or phase == "won" or phase == "gone" or stage != int(game.data.stage[index]):
		game.data.prog[index] = null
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
	game.data.prog[index] = pg

func _begin():
	_clear_all()
	game.heal(9999.0)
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
	if stage >= Siamese.STAGES:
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
	if left != "":
		game.hud.banner("STAGE %d" % (stage + 1), "where you left it: " + left, 3.2)
	else:
		game.hud.banner("STAGE %d" % (stage + 1), "%s: %s" % [_roster_words(), sub], 3.2)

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
	game.hud.banner("WAVE %d" % n, sub, 2.8)

func _begin_boss(back = null):
	kind = "boss"
	_build_rocks(8, true)
	phase = "boss_intro"
	phase_t = 3.5
	_boss_back = back.boss if back != null and back.get("boss") is Array else []
	var B: Dictionary = P.boss
	game.hud.banner(B.name, B.sub, 3.8)
	game.sfx("roar", -4.0, 0.8)

func _add_nest(i: int, count: int):
	var a: float = i * TAU / count + rng.randf() * 0.5
	var d := rng.randf_range(22.0, 34.0)
	var n := Nest.new()
	n.planet = self
	n.max_hp = 260.0 * hp_scale()
	n.hp = n.max_hp
	n.tpos = Vector3(cos(a) * d, 1.4, sin(a) * d)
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

func nest_died(n):
	targets.erase(n)
	nests.erase(n)
	solids.erase(n.solid)
	game.puff(n.tpos, P.enemy[1], 7.0, 0.6)
	game.sfx("boom", -6.0, 1.3)
	n.node.queue_free()
	_drop(n.tpos, "hp")
	_give(25 + 5 * index, n.tpos)
	keep()
	game.hud.banner("", "%d nests left" % nests.size() if nests.size() > 0 else "the nests are gone: finish them off", 2.0)

# the cheats page (staff: SdGame.cheats_ok): every enemy and nest gone, or the
# stage counted as done
func cheat_kill_all():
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
	enemies.append(e)
	targets.append(e)
	return e

# somewhere out of reach of the player, not inside a rock
func _spawn_point() -> Vector3:
	var pp: Vector3 = game.ppos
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
		game.data.kills += 1
		_give(coins_for(e.kind), e.pos + Vector3(0, e.h * 0.5, 0))
	game.puff(e.pos + Vector3(0, e.h * 0.5, 0), P.enemy[1], e.r * 4.0, 0.35)
	if e.ai == "bomb":
		blast(e.pos, 3.9, e.dmg, true)
	else:
		game.sfx("kill", -8.0, rand_range(0.85, 1.2))
	if e.K.has("split"):
		for i in int(e.K.n):
			var a: float = i * TAU / float(e.K.n)
			var m = spawn_enemy(e.K.split, e.pos + Vector3(cos(a), 0, sin(a)) * 0.9)
			m.spawn_t = 0.25
	if by_player:
		var roll := rng.randf()
		if e.kind == "brute" or roll < (0.16 if kind == "onslaught" else 0.11):
			_drop(e.pos, "hp")
		elif roll < 0.19:
			_drop(e.pos, ["rapid", "double", "shield"][rng.randi() % 3])
	e.queue_free()

func boss_died(b):
	bosses.erase(b)
	targets.erase(b)
	game.puff(b.tpos, b._c1, b.r * 7.0, 0.9)
	game.sfx("boom", -2.0, 0.7)
	b.cleanup()
	var at: Vector3 = b.pos
	if kind == "boss":
		_give(600 + 200 * index, at + Vector3(0, 2.0, 0))
	elif endless and not b.champion:
		_give(300 + 20 * stage, at + Vector3(0, 2.0, 0))
	else:
		_give(150 + (10 * stage if endless else 40 * index), at + Vector3(0, 2.0, 0))
	b.queue_free()
	if kind == "boss":
		if bosses.empty():
			for e in enemies.duplicate():
				e.die(false)
			_clear_shots()
			phase = "kei"
			_spawn_kei(Vector3(at.x, 0, at.z))
			game.hud.banner(P.boss.name + " IS DESTROYED", "take the kei", 4.0)
		else:
			for o in bosses:
				o.rage = 1.5
			game.hud.banner("", "one left, and it is angry", 2.5)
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

# the player died: back to the last thing that was finished (see the top)
func restart():
	game.ppos = Vector3(0, 0, 0)
	game.pvel = Vector3()
	game.push = Vector3()
	game.heal(9999.0)
	if endless:
		# (the run is over)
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
		game.save_now()
		game.hud.banner("THE RUN IS OVER", "you got to wave %d. Your best is wave %d." % [stage + 1, int(game.data.best)], 4.0)
		return
	if phase != "fight" and phase != "boss":
		return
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

# what the screen says under YOU DIED
func death_note() -> String:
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
	}
	var w: Array = W[P.id]
	_weather = CPUParticles.new()
	_weather.amount = int(w[0]) if not game.touch_mode else int(w[0]) / 2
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

func shoot(from: Vector3, dir: Vector3, speed: float, dmg: float, col: Color, radius: float = 0.24, homing: float = 0.0, life: float = 6.0, why: String = "shot"):
	if shots.size() > 140:
		return
	var n = art.part("sphere", _shot_mat(col), from, Vector3.ONE * radius * 2.0)
	if not game.headless:
		n.add_child(art.part("quad", art.halo_mat(Color(col.r, col.g, col.b, 0.75)), Vector3(), Vector3.ONE * 3.4))
	add_child(n)
	shots.append([n, from, dir * speed, dmg, life, radius, homing, why])

# a circle on the ground that bursts after `delay` (and may stay as a pool for `linger` seconds)
func zone(at: Vector3, radius: float, delay: float, dmg: float, col: Color, linger: float = 0.0):
	if zones.size() > 60:
		return
	var m := SpatialMaterial.new()
	m.flags_unshaded = true
	m.flags_transparent = true
	m.albedo_color = Color(col.r, col.g, col.b, 0.15)
	var n = art.part("disc", m, Vector3(at.x, 0.06, at.z), Vector3(radius * 2.0, 1.0, radius * 2.0))
	add_child(n)
	zones.append([n, Vector3(at.x, 0, at.z), radius, delay, dmg, linger, 0.0, m, col, delay])

func blast(at: Vector3, radius: float, dmg: float, hurts_enemies: bool = false):
	game.puff(at + Vector3(0, 0.8, 0), Color(1.0, 0.6, 0.2), radius * 2.2, 0.45)
	game.sfx("boom", -7.0, 1.7)
	var d: float = game.ppos.distance_to(at)
	if d < radius:
		game.hurt(dmg * (1.0 - d / radius * 0.6), at, 9.0, "blast")
	if hurts_enemies:
		for e in enemies.duplicate():
			if not e.dead and e.pos.distance_to(at) < radius:
				e.shot(60.0, e.tpos)

func _drop(at: Vector3, what: String):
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
	pickups.append([n, n.translation, what, 0.0])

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
	phase_t -= dt
	var pp: Vector3 = game.ppos
	if phase != "intro" and phase != "clear" and phase != "kei" and phase != "won" and game.alive:
		stage_secs += dt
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
					var b = Boss.new()
					add_child(b)
					b.setup(self, B, Vector3((i * 2 - (count - 1)) * 7.0, 0, -18.0), BOSS_TUNE, 0.9 + 0.2 * float(P.diff))
					if i == 1:
						b.gap = 4.0
						b.atk_i = 2 # (the twins don't do the same thing at once)
					bosses.append(b)
					targets.append(b)
					total_boss_hp += b.max_hp
					if i < _boss_back.size():
						b.check = clamp(float(_boss_back[i]), 0.05, 1.0)
						b.hp = b.max_hp * b.check
						b.gave = b.check
				if count == 1 and B.get("twin", false):
					total_boss_hp *= 2.0
					bosses[0].rage = 1.5
				_boss_back = []
		"boss":
			pass
		"kei":
			if _kei != null:
				_kei.rotation.y += dt * 2.2
				_kei.translation.y = 1.5 + sin(game.time * 2.0) * 0.25
				var d := Vector2(pp.x - _kei.translation.x, pp.z - _kei.translation.z).length()
				if d < 1.9:
					_kei.queue_free()
					_kei = null
					game.data.keis[index] = true
					game.data.stage[index] = Siamese.STAGES
					game.save_now()
					game.sfx("unlock")
					game.sfx("pickup", 0.0, 0.8)
					game.hud.banner("KEI OBTAINED", "the kei of %s: %d of 5" % [P.name, game.keis_owned()], 4.5)
					times.append(stage_secs)
					phase = "won"
					phase_t = 4.5
		"won":
			if phase_t <= 0.0:
				phase = "gone"
				game.go("hub")
	for e in enemies.duplicate():
		if not e.dead:
			e.step(dt)
	_separate()
	for b in bosses.duplicate():
		if not b.dead:
			b.step(dt)
	_step_shots(dt, pp)
	_step_zones(dt, pp)
	_step_pickups(dt, pp)
	if not _coins.empty():
		_step_coins(dt, pp)
	_keep_t += dt
	if _keep_t > 10.0:
		_keep_t = 0.0
		keep()
	if _weather != null:
		_weather.translation = pp + Vector3(0, 5.0, 0) + game.pvel * 0.6
	if phase == "fight" or phase == "boss":
		_hazard(dt, pp)

func _next_wave():
	if wave < waves.size():
		queue = waves[wave].duplicate()
		wave += 1
		if waves.size() > 1:
			game.hud.banner("", "wave %d of %d" % [wave, waves.size()], 1.8)
		if wave > 1:
			game.heal(20.0) # (a breath between waves)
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

func _spawn_champion():
	var ch := {"name": "CHAMPION OF " + P.name, "sub": "", "hp": 1500.0 * (1.0 + stage * 0.05), "r": 1.5, "h": 3.6, "spd": 3.3, "fly": 0.0,
		"col": P.enemy, "look": "champion", "summon": [_roster()[0]],
		"phases": [{"to": 0.5, "gap": 1.6, "atk": ["ring", "charge", "aim", "summon"]}, {"to": 0.0, "gap": 1.2, "atk": ["ring2", "charge", "zones", "summon", "fan"]}]}
	var b = Boss.new()
	add_child(b)
	b.setup(self, ch, _spawn_point(), (0.7 + 0.3 * float(P.diff)) * BOSS_TUNE, dmg_scale(), true)
	bosses.append(b)
	targets.append(b)
	total_boss_hp = b.max_hp
	game.hud.banner("", "their champion", 2.2)
	game.sfx("roar", -7.0, 1.1)

# endless mode, every tenth wave: one of the five worlds' bosses (in turn, tougher each time round)
func _spawn_endless_boss():
	var n := (stage + 1) / 10
	var src: Dictionary = Siamese.PLANETS[(n - 1) % Siamese.PLANETS.size()]
	var B: Dictionary = src.boss.duplicate()
	B["look"] = src.id
	var count := 2 if B.get("twin", false) else 1
	total_boss_hp = 0.0
	for i in count:
		var b = Boss.new()
		add_child(b)
		b.setup(self, B, Vector3((i * 2 - (count - 1)) * 7.0, 0, -18.0), 0.35 + 0.2 * (n - 1), 1.0 + 0.1 * (n - 1))
		if i == 1:
			b.gap = 4.0
			b.atk_i = 2
		bosses.append(b)
		targets.append(b)
		total_boss_hp += b.max_hp
	game.hud.banner(B.name, "", 3.0)
	game.sfx("roar", -4.0, 0.8)

# endless mode: a wave is done
func _round_clear():
	times.append(stage_secs)
	_clear_shots()
	_give(20 + 10 * (stage + 1), game.ppos + game.forward() * 2.0 + Vector3(0, 1.0, 0))
	game.heal(30.0)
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
	game.data.stage[index] = stage + 1
	game.data.prog[index] = null
	_give(60 + 15 * stage + 20 * index, game.ppos + game.forward() * 2.0 + Vector3(0, 1.0, 0))
	game.save_now()
	_clear_shots()
	var f: Vector3 = game.ppos + game.forward() * 3.0
	_drop(f, "hp")
	game.hud.banner("STAGE CLEAR", "%d of %d" % [stage + 1, Siamese.STAGES] if stage + 1 < Siamese.STAGES else "the boss is next", 3.5)
	game.sfx("pickup", -2.0, 0.7)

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

func _step_shots(dt: float, pp: Vector3):
	var chest := pp + Vector3(0, 0.95, 0)
	var i := 0
	while i < shots.size():
		var s = shots[i]
		if s[6] > 0.0:
			# (follows the player, turning only so fast)
			var want: Vector3 = (chest - s[1]).normalized() * s[2].length()
			s[2] = s[2].linear_interpolate(want, min(1.0, s[6] * dt)).normalized() * s[2].length()
		s[1] += s[2] * dt
		s[4] -= dt
		var p: Vector3 = s[1]
		var gone: bool = s[4] <= 0.0 or p.y < 0.05 or p.x * p.x + p.z * p.z > (R + 3.0) * (R + 3.0)
		if not gone:
			# (the body is a line from the feet to the head)
			var dy: float = clamp(p.y, pp.y + 0.2, pp.y + 1.7)
			if Vector3(p.x - pp.x, p.y - dy, p.z - pp.z).length() < s[5] + 0.45 and game.alive:
				game.hurt(s[3], p - s[2] * 0.1, 2.0, s[7])
				gone = true
			else:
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

func _step_zones(dt: float, pp: Vector3):
	var i := 0
	while i < zones.size():
		var z = zones[i]
		z[6] += dt
		var inside: bool = Vector2(pp.x - z[1].x, pp.z - z[1].z).length() < z[2] and pp.y < 1.5 and game.alive
		var done := false
		if z[3] > 0.0:
			z[3] -= dt
			var k: float = 1.0 - z[3] / z[9]
			z[7].albedo_color.a = 0.12 + 0.45 * k * k
			if z[3] <= 0.0:
				if inside:
					game.hurt(z[4], z[1], 0.0, "zone")
				game.puff(z[1] + Vector3(0, 1.0, 0), z[8], z[2] * 2.0, 0.3)
				game.sfx("zap" if z[5] <= 0.0 else "spit", -10.0, rand_range(0.8, 1.1))
				if z[5] <= 0.0:
					done = true
				else:
					z[6] = 0.0
					z[7].albedo_color.a = 0.5
		else:
			# a pool that stays
			if inside:
				game.slow_t = 0.4
				z[9] -= dt
				if z[9] <= 0.0:
					z[9] = 0.5
					game.hurt(z[4] * 0.3, Vector3(), 0.0, "pool")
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
	hazard_t -= dt
	if hazard_t > 0.0:
		return
	match P.hazard:
		"flare":
			hazard_t = 36.0 * slow
			hazard_on = 7.5
			game.sfx("siren", -8.0)
		"acid":
			hazard_t = 9.0 * slow
			zone(pp + game.pvel * 0.5, 2.6, 1.4, 9.0, Color("c8ff2e"), 3.0)
			for i in 2:
				var a := rng.randf() * TAU
				zone(pp + Vector3(cos(a), 0, sin(a)) * rng.randf_range(3.0, 9.0), 2.4, 1.5, 9.0, Color("c8ff2e"), 3.0)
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
			zone(pp + game.pvel * 0.6, 3.0, 1.1, 15.0, Color("d8c0ff"))
			for i in 2:
				var a3 := rng.randf() * TAU
				zone(pp + Vector3(cos(a3), 0, sin(a3)) * rng.randf_range(4.0, 14.0), 2.8, 1.2, 15.0, Color("d8c0ff"))

func resolve_big(p: Vector3, r: float) -> Vector3:
	return resolve(p, r)

# --- what the screen says --------------------------------------------------------------

func hud_info() -> Dictionary:
	var title := "%s   STAGE %d / %d" % [P.name, min(stage + 1, Siamese.STAGES), Siamese.STAGES]
	var line := ""
	var boss = null
	if kind == "boss":
		title = "%s   THE BOSS" % P.name
	if endless:
		title = "ENDLESS   WAVE %d" % (stage + 1)
	if phase == "fight":
		match kind:
			"endless":
				line = "enemies left %d      your best: wave %d" % [enemies.size() + queue.size(), int(game.data.best)]
			"onslaught":
				line = "hold on  %d:%02d" % [int(max(timer, 0.0)) / 60, int(max(timer, 0.0)) % 60] if timer > 0.0 else "destroy the rest: %d" % enemies.size()
			"nests":
				line = "nests %d    enemies %d" % [nests.size(), enemies.size()]
			_:
				line = "wave %d / %d    enemies left %d" % [min(wave, waves.size()), waves.size(), enemies.size() + queue.size()]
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
