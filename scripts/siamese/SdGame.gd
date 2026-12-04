extends Control

# Siamese Dungeon: the game itself (see Siamese.gd for what it is).
#
# This holds the 3D picture (a viewport with a world of its own, so nothing of
# the menu is in it), the player and the pistol, the keys / mouse / touch, the
# save, and whichever place is being walked in (`scene`: SdHub or SdPlanet).
#
# Everything that happens goes through step(dt), with nothing depending on the
# clock or on drawing, so a test can run the game many times faster than it is
# played and without a window: `bot` (set by the test) is asked each step what
# to press. That is how the length of the worlds was measured.

const Siamese = preload("res://scripts/siamese/Siamese.gd")

const EYE := 1.62
const PR := 0.42
const SPEED := 7.2
const JUMP := 9.0
const Gear = preload("res://scripts/siamese/SdGear.gd")

var art
var hud
var vpc: ViewportContainer
var vp: Node # (a Viewport with a world of its own; in VR a Spatial in the headset's world)
var cam: Camera
var env: Environment
var scene = null
var scene_kind := ""
var planet_i := -1
var base := 1 # which hall: 1 the first, 2 the second base (past the rocket)
var _air_jumps := 0 # (Double Jump: jumps left in the air)
var _jump_was := false
var _second_t := 0.0 # (Second Wind: seconds until it works again)
var data := {}
var time := 0.0
var headless := false
var bot = null
var from_nuke := false # (the bomb's white clears off it: no fade from black)

# the player
var ppos := Vector3(0, 0, 4)
var pvel := Vector3()
var push := Vector3()
var yaw := 0.0
var pitch := 0.0
var vy := 0.0
var grounded := true
var hp := 100.0
var max_hp := 100.0
var alive := true
var dead_t := 0.0
var hurt_flash := 0.0
var unhurt_t := 0.0 # seconds since the last hit (health comes back slowly after a few)
var slow_t := 0.0
var bob := 0.0

# the gun in the hand (one of Siamese.GUNS: see set_gun)
var gun := {}
var ammo := 12
var burst_left := 0
var burst_t := 0.0
var shop_on := false
var shop_kind := "shop" # which window is open: "shop" (guns, avatars), "ups" (Breckens Upgrades), "punch" (Jarv a Punch)
var net = null # (the other players: SdNet.gd)
var cloud = null # (the save on the server, for your account: SdCloud.gd)
# third person (C): the camera over your shoulder, and you as the others see you
var third := false
var _self: Spatial = null # (your avatar, in third person)
var _self_model: Spatial = null
var _self_av := ""
var _self_t := 0.0
var _self_walk := 0.0
# Solo or multiplayer: asked when the dungeon opens (hud.show_mode, pick_mode).
# Solo: nobody else, your own stage and wave in each world, kept in your save.
# Multiplayer: everybody in the same place, and each world is where the server
# says it is (the same stage and wave for everyone: SdNet.spot).
var multi := false
var picking := false
var fired := [] # where this step's shots ended (SdNet tells the others)
var thrown := [] # what you threw since the last send: [x, y, z, vx, vy, vz, grav, look, boom] (SdNet: the others see it fly)
var _ghosts := [] # the others' throws, flying here: [node, where, velocity, grav, life, boom]
var _rockets := [] # what the launchers throw: [node, where, speed, damage, how wide it bursts, how much it drops, seconds left]
var _grng := RandomNumberGenerator.new()
var _coin_snd := 0.0
var _boom_snd := 0.0 # (bursts: one boom sound every so often, however many)
var reload_t := 0.0
var cool := 0.0
var recoil := 0.0
var rapid_t := 0.0
var double_t := 0.0
var shield_t := 0.0
var shots_fired := 0
var shots_hit := 0
var hurt_by := {}

# what is pressed
var in_move := Vector2()
var in_fire := false
var in_jump := false
var look := Vector2()
var paused := false
var touch_mode := false
var vr = null # (SdVr.gd: in VR, you stand in the dungeon yourself)
var _keys := {}
var _fingers := {} # index -> ["stick", origin] / ["look"] / ["fire"] / ["jump"]
var _closing := false
var _hidden := []
var _mouse_was := 0
var _music_bus := -1
var _music_was_mute := false
var _menu_scene: Node = null

var _gun: Spatial
var _gun_model: Spatial = null
var _muzzle := Vector3(0, 0.026, -0.2)
var _flash: MeshInstance
var _flash_light: OmniLight
var _tracers := []
var _tracer_i := 0
var _puffs := []
var _puff_i := 0
var _players := []
var _voices := [] # the keis' noise: the nearest of them are heard, one player each
var _player_i := 0
var _drone: AudioStreamPlayer
var _fade := 0.0 # 1 = black
var _fade_dir := 0.0
var _goto = null
var _save_t := 0.0

func _ready():
	anchor_right = 1.0
	anchor_bottom = 1.0
	mouse_filter = MOUSE_FILTER_STOP
	pause_mode = PAUSE_MODE_PROCESS
	focus_mode = FOCUS_ALL
	if art == null:
		art = load(Siamese.DIR + "SdArt.gd").new()
	art.make_all()
	_load()
	var in_vr: bool = not headless and load(Siamese.DIR + "SdVr.gd").can(get_tree())
	touch_mode = not in_vr and not headless and is_phone()
	if in_vr:
		third = false
		vp = Spatial.new()
		vp.name = "World"
		add_child(vp)
	else:
		_make_vp()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.ambient_light_energy = 1.0
	env.fog_enabled = true
	env.fog_depth_enabled = true
	env.fog_depth_curve = 1.0
	if not touch_mode and not in_vr and not headless and OS.get_current_video_driver() == OS.VIDEO_DRIVER_GLES3:
		# (what shines by itself spills a little light around it)
		env.glow_enabled = true
		env.glow_intensity = 0.7
		env.glow_strength = 1.05
		env.glow_bloom = 0.0
		env.glow_hdr_threshold = 1.0
		env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
		env.set("glow_levels/3", true)
		env.set("glow_levels/5", true)
	if not in_vr:
		# (in VR the headset's camera has it: the VR menu's world keeps its own)
		var we := WorldEnvironment.new()
		we.environment = env
		vp.add_child(we)
	cam = Camera.new()
	cam.fov = 78.0
	cam.near = 0.06
	cam.far = 420.0
	cam.current = not in_vr
	vp.add_child(cam)
	if in_vr:
		vr = load(Siamese.DIR + "SdVr.gd").new()
		vr.name = "Vr"
		add_child(vr)
		vr.begin(self)
	_grng.seed = 20261203
	_make_gun()
	_make_fx()

	hud = load(Siamese.DIR + "SdHud.gd").new()
	hud.game = self
	if vr != null:
		vr.hud_vp.add_child(hud)
	else:
		add_child(hud)
	_ready_rest()

# phones and tablets (Savia.detect_device: not the Quest, which is VR)
func is_phone() -> bool:
	var r = get_node_or_null("/root/Rhythia")
	if r != null and typeof(r.get("dev")) == TYPE_STRING and String(r.get("dev")) != "":
		return String(r.get("dev")) == "mobile"
	if OS.has_feature("quest"):
		return false
	return OS.has_touchscreen_ui_hint() or OS.get_name() == "Android" or OS.get_name() == "iOS"

func _make_vp():
	vpc = ViewportContainer.new()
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
	vp.render_target_update_mode = Viewport.UPDATE_ALWAYS
	vp.msaa = Viewport.MSAA_DISABLED if touch_mode else Viewport.MSAA_2X
	vp.gui_disable_input = true
	vpc.add_child(vp)

func _ready_rest():
	var bus_: String = Siamese.bus(-1.0 if headless else float(data.vol))
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.bus = bus_
		add_child(p)
		_players.append(p)
	if not headless:
		_make_voices()
	_drone = AudioStreamPlayer.new()
	_drone.bus = bus_
	_drone.volume_db = -15.0
	add_child(_drone)
	if headless:
		# (the timing test: nothing is drawn)
		if vp is Viewport:
			vp.render_target_update_mode = Viewport.UPDATE_DISABLED
		if vpc != null:
			vpc.visible = false
		hud.visible = false
	else:
		_drone.stream = art.sound("drone")
		_drone.play()
		_take_over()
		net = load(Siamese.DIR + "SdNet.gd").new()
		net.game = self
		add_child(net)
		cloud = load(Siamese.DIR + "SdCloud.gd").new()
		cloud.game = self
		add_child(cloud)
	enter_hub(true)
	if net != null and net.can():
		# (the choice is on the screen until one is taken: nothing moves behind it)
		picking = true
		paused = true
		_grab(false)
		hud.show_mode(true)
	if not from_nuke:
		_fade = 1.0
		_fade_dir = -1.4

# --- taking the screen from the menu, and giving it back -------------------------

func _take_over():
	var tree := get_tree()
	_menu_scene = tree.current_scene
	if _menu_scene != null and _menu_scene != self and not _menu_scene.is_a_parent_of(self):
		# (nothing of the menu is drawn while it is covered)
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
	if headless or touch_mode or vr != null:
		return
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE)

func leave():
	if _closing:
		return
	_closing = true
	if vr != null:
		vr.end()
	if scene != null and scene.has_method("keep"):
		scene.keep()
	save_now()
	if net != null:
		net.gone()
	for c in _hidden:
		if is_instance_valid(c):
			c.visible = true
	_hidden.clear()
	if _music_bus >= 0:
		AudioServer.set_bus_mute(_music_bus, _music_was_mute)
	if not headless:
		Input.set_mouse_mode(_mouse_was)
	var layer = get_parent()
	if layer is CanvasLayer:
		layer.queue_free()
	else:
		queue_free()

func _exit_tree():
	if not _closing:
		_closing = true
		if vr != null:
			vr.end()
		for c in _hidden:
			if is_instance_valid(c):
				c.visible = true
		if _music_bus >= 0:
			AudioServer.set_bus_mute(_music_bus, _music_was_mute)

# --- the save ---------------------------------------------------------------------

func _load():
	data = {}
	var f := File.new()
	if not headless and f.file_exists(Siamese.SAVE) and f.open(Siamese.SAVE, File.READ) == OK:
		var v = parse_json(f.get_as_text())
		f.close()
		if v is Dictionary:
			data = v
	_fix_data()

# the save made whole and safe (also after the server's came in: cloud_loaded)
func _fix_data():
	for k in ["keis", "open"]:
		var a = data.get(k)
		if not (a is Array) or a.size() != 5:
			data[k] = [false, false, false, false, false]
	var st = data.get("stage")
	if not (st is Array) or st.size() != 5:
		data["stage"] = [0, 0, 0, 0, 0]
	for i in 5:
		data.stage[i] = int(clamp(int(data.stage[i]), 0, Siamese.STAGES))
		data.keis[i] = bool(data.keis[i])
		data.open[i] = bool(data.open[i])
	# (ver 2: everyone's place in the worlds was put back to the start; coins and what they bought stayed)
	if int(data.get("ver", 1)) < 2:
		data["ver"] = 2
		data["stage"] = [0, 0, 0, 0, 0]
		data["prog"] = [null, null, null, null, null]
	# the second base: its keis and stages, Savvys Shards, abilities, the rocket
	for k2 in ["keis2", "stage2", "prog2"]:
		var a2 = data.get(k2)
		if not (a2 is Array) or a2.size() != 5:
			data[k2] = [false, false, false, false, false] if k2 == "keis2" else ([0, 0, 0, 0, 0] if k2 == "stage2" else [null, null, null, null, null])
	for i in 5:
		data.keis2[i] = bool(data.keis2[i])
		data.stage2[i] = int(clamp(int(data.stage2[i]), 0, Siamese.STAGES2))
		if not (data.prog2[i] is Dictionary) or int(data.prog2[i].get("stage", -1)) != int(data.stage2[i]):
			data.prog2[i] = null
	data["shards"] = int(max(0, int(data.get("shards", 0))))
	data["rocket"] = bool(data.get("rocket", false))
	var ab := []
	var had_ab = data.get("abil")
	if had_ab is Array:
		for a in Siamese.ABILITIES:
			if had_ab.has(a.id):
				ab.append(a.id)
	data["abil"] = ab
	data["base"] = 2 if int(data.get("base", 1)) == 2 and data.rocket else 1
	data["played"] = float(data.get("played", 0.0))
	data["sens"] = clamp(float(data.get("sens", 1.0)), 0.2, 4.0)
	data["vol"] = clamp(float(data.get("vol", 1.0)), 0.0, 1.0)
	data["noise"] = clamp(float(data.get("noise", 0.4)), 0.0, 1.0)
	data["intro"] = bool(data.get("intro", false))
	data["done"] = bool(data.get("done", false))
	data["kills"] = int(data.get("kills", 0))
	data["deaths"] = int(data.get("deaths", 0))
	# Jarvis coins, and what they bought
	data["coins"] = int(max(0, int(data.get("coins", 0))))
	data["earned"] = int(max(0, int(data.get("earned", 0))))
	data["best"] = int(max(0, int(data.get("best", 0)))) # (endless mode: the furthest wave)
	for pair in [["guns", Siamese.GUNS + Siamese.SHARD_GUNS], ["avatars", Siamese.AVATARS + Siamese.SHARD_AVATARS]]:
		var have := [pair[1][0].id]
		var got = data.get(pair[0])
		if got is Array:
			for it in pair[1]:
				if got.has(it.id) and not have.has(it.id):
					have.append(it.id)
		data[pair[0]] = have
	if not data.guns.has(String(data.get("gun", ""))):
		data["gun"] = Siamese.GUNS[0].id
	if not data.avatars.has(String(data.get("avatar", ""))):
		data["avatar"] = Siamese.AVATARS[0].id
	# where each world was left: {stage, wave, nests, timer, boss}
	var pg = data.get("prog")
	if not (pg is Array) or pg.size() != 5:
		pg = [null, null, null, null, null]
	for i in 5:
		if not (pg[i] is Dictionary) or int(pg[i].get("stage", -1)) != int(data.stage[i]):
			pg[i] = null
	data["prog"] = pg
	# Breckens Upgrades (a level each) and Jarv a Punch (a level for each gun you own)
	var ups := {}
	var had = data.get("ups")
	for u in Siamese.UPGRADES:
		ups[u.id] = int(clamp(int(had.get(u.id, 0)) if had is Dictionary else 0, 0, int(u.max)))
	data["ups"] = ups
	var punch := {}
	had = data.get("punch")
	if had is Dictionary:
		for id in data.guns:
			var lv := int(clamp(int(had.get(id, 0)), 0, Siamese.PUNCH_MAX))
			if lv > 0:
				punch[id] = lv
	data["punch"] = punch
	third = bool(data.get("third", false)) and vr == null
	gun = gun_now(data.gun)
	if gun.get("admin", false) and not cheats_ok():
		gun = gun_now(Siamese.GUNS[0].id)
	ammo = int(gun.mag)

# the server's save is in (SdCloud): what is in your hand and on you follows it
func cloud_loaded():
	_fix_data()
	set_gun(String(data.gun))
	max_hp = _max_hp()
	hp = min(hp, max_hp)
	save_now()
	if net != null:
		net.changed()

func save_now():
	if cloud != null:
		cloud.changed()
	if headless:
		return
	var f := File.new()
	if f.open(Siamese.SAVE, File.WRITE) == OK:
		f.store_string(to_json(data))
		f.close()

# --- coins, and what they buy -----------------------------------------------------

# (`raw`: as given, without Breckens Upgrades' coin multiplier)
# (raw: no Coin Multi; from_cheat: the cheats page's, which the server checks)
func add_coins(n: int, raw: bool = false, from_cheat: bool = false):
	if n <= 0:
		return
	if not raw:
		n = int(round(n * up_mul("coin") * (1.25 if has_abil("golden") else 1.0)))
	data.coins += n
	data.earned += n
	if cloud != null:
		if from_cheat:
			cloud.cheat(n)
		else:
			cloud.earned(n)
	if hud != null:
		hud.coin_pop(n)
	if _coin_snd <= 0.0:
		_coin_snd = 0.12
		sfx("pickup", -13.0, 1.9)

func owns(what: String, id: String) -> bool:
	return (data.guns if what == "gun" else data.avatars).has(id)

# buys it (if it is not yours yet and you can pay) and takes it in hand / puts it on.
# -> "" when done, or why not
func take(what: String, id: String) -> String:
	if what == "up":
		return _take_up(id)
	if what == "punch":
		return _take_punch(id)
	if what == "god":
		sfx("warn", -4.0, 0.6)
		return "YOU'LL NEVER BE ABLE TO."
	if what == "abil":
		return _take_abil(id)
	if what == "sgun" or what == "savatar":
		return _take_shard(what, id)
	var it: Dictionary = Siamese.gun(id) if what == "gun" else Siamese.avatar(id)
	if it.id != id:
		return "There is no such thing."
	if not owns(what, id):
		if int(data.coins) < int(it.price):
			return "You need %d more Jarvis coins." % (int(it.price) - int(data.coins))
		data.coins -= int(it.price)
		(data.guns if what == "gun" else data.avatars).append(id)
		if cloud != null:
			cloud.spent(what, id, int(it.price))
		sfx("unlock", -3.0)
	if what == "gun":
		set_gun(id)
	else:
		data.avatar = id
	save_now()
	if net != null:
		net.changed()
	return ""

# --- Savvys Shards (the second base), and what they buy ------------------------------

func add_shards(n: int):
	if n <= 0:
		return
	if has_abil("magnet"):
		n = int(ceil(n * 1.5))
	data.shards = int(data.get("shards", 0)) + n
	if cloud != null:
		cloud.shards(n)
	if hud != null and hud.has_method("shard_pop"):
		hud.shard_pop(n)
	sfx("pickup", -9.0, 2.4)

func has_abil(id: String) -> bool:
	var a = data.get("abil")
	return a is Array and a.has(id)

# a shard gun or a shard avatar: bought with shards, then in hand / worn like the others
func _take_shard(what: String, id: String) -> String:
	var gun_ := what == "sgun"
	var it: Dictionary = Siamese.gun(id) if gun_ else Siamese.avatar(id)
	if it.id != id:
		return "There is no such thing."
	var kind := "gun" if gun_ else "avatar"
	if not owns(kind, id):
		if int(data.shards) < int(it.price):
			return "You need %d more Savvys Shards." % (int(it.price) - int(data.shards))
		data.shards -= int(it.price)
		(data.guns if gun_ else data.avatars).append(id)
		if cloud != null:
			cloud.spent(kind, id, int(it.price), 0, "shards")
		sfx("unlock", -3.0, 1.2)
	if gun_:
		set_gun(id)
	else:
		data.avatar = id
	save_now()
	if net != null:
		net.changed()
	return ""

func _take_abil(id: String) -> String:
	var A := Siamese.ability(id)
	if A.empty():
		return "There is no such thing."
	if has_abil(id):
		return "It is yours already."
	if int(data.shards) < int(A.price):
		return "You need %d more Savvys Shards." % (int(A.price) - int(data.shards))
	data.shards -= int(A.price)
	data.abil.append(id)
	if cloud != null:
		cloud.spent("abil", id, int(A.price), 0, "shards")
	sfx("unlock", -3.0, 1.4)
	save_now()
	return ""

# an enemy you destroyed (Lifesteal)
func killed_one():
	if has_abil("lifesteal") and alive:
		heal(5.0)

# --- where you are in a world: the first base's saves (0..4) or the second's (6..10)

func w_stage(i: int) -> int:
	if i >= Siamese.BASE2:
		return int(data.stage2[i - Siamese.BASE2])
	return int(data.stage[i]) if i >= 0 and i < 5 else 0

func w_prog(i: int):
	if i >= Siamese.BASE2:
		return data.prog2[i - Siamese.BASE2]
	return data.prog[i] if i >= 0 and i < 5 else null

func w_kei(i: int) -> bool:
	if i >= Siamese.BASE2:
		return bool(data.keis2[i - Siamese.BASE2])
	return bool(data.keis[i]) if i >= 0 and i < 5 else false

# key: "stage", "prog" or "keis"
func w_set(key: String, i: int, v):
	if i >= Siamese.BASE2:
		data[key + "2"][i - Siamese.BASE2] = v
	elif i >= 0 and i < 5:
		data[key][i] = v

# --- Breckens Upgrades, and Jarv a Punch --------------------------------------------

func up(id: String) -> int:
	var u = data.get("ups")
	return int(u.get(id, 0)) if u is Dictionary else 0

func up_mul(id: String) -> float:
	return Siamese.up_value(id, up(id))

func punched(gun_id: String) -> int:
	var u = data.get("punch")
	return int(u.get(gun_id, 0)) if u is Dictionary else 0

# The gun as it is in your hand: the shop's gun with its Jarv a Punch levels
# and Breckens Upgrades counted in. (`gun` is always one of these.)
func gun_now(id: String) -> Dictionary:
	var G: Dictionary = Siamese.gun(id).duplicate()
	var lv := 0 if G.get("admin", false) else punched(String(G.id))
	G["dmg"] = float(G.dmg) * pow(Siamese.PUNCH_DMG, lv) * up_mul("dmg")
	G["gap"] = float(G.gap) * up_mul("rate")
	G["mag"] = int(ceil(float(G.mag) * up_mul("mag") * (1.0 + 0.1 * lv)))
	G["reload"] = float(G.reload) * up_mul("reload")
	var steady := up_mul("aim")
	if G.has("spread"):
		G["spread"] = float(G.spread) * steady
	G["kick"] = float(G.get("kick", 1.0)) * steady
	if G.has("proj"):
		G["proj"] = float(G.proj) * (1.0 + 0.05 * up("aim"))
	if lv > 0:
		G["punch"] = lv
		G["name"] = "JARV'D %s %s" % [String(G.name), Siamese.ROMAN[lv]]
	return G

func _max_hp() -> float:
	return 100.0 + 10.0 * keis_owned() + up_mul("hp")

# after an upgrade or a punch: what is in your hand is counted again
func _regun(remodel: bool = false):
	var id := String(gun.id)
	gun = gun_now(id)
	ammo = int(gun.mag)
	reload_t = 0.0
	if remodel and not headless and cam != null:
		_make_gun()
	var was := max_hp
	max_hp = _max_hp()
	hp = min(max_hp, hp + max(0.0, max_hp - was))

func _take_up(id: String) -> String:
	var U := Siamese.upgrade(id)
	if U.id != id:
		return "There is no such thing."
	var lv := up(id)
	if lv >= int(U.max):
		return "It is as high as it goes."
	var cost := Siamese.up_price(id, lv)
	if int(data.coins) < cost:
		return "You need %d more Jarvis coins." % (cost - int(data.coins))
	data.coins -= cost
	data.ups[id] = lv + 1
	if cloud != null:
		cloud.spent("up", id, cost, lv)
	sfx("unlock", -3.0, 1.0 + 0.03 * lv)
	_regun()
	save_now()
	return ""

func _take_punch(id: String) -> String:
	if Siamese.gun(id).id != id or Siamese.gun(id).get("admin", false) or not owns("gun", id):
		return "That gun is not yours."
	var lv := punched(id)
	if lv >= Siamese.PUNCH_MAX:
		return "It is as high as it goes."
	var cost := Siamese.punch_price(id, lv)
	if int(data.coins) < cost:
		return "You need %d more Jarvis coins." % (cost - int(data.coins))
	data.coins -= cost
	data.punch[id] = lv + 1
	if cloud != null:
		cloud.spent("punch", id, cost, lv)
	sfx("unlock", -2.0, 0.6)
	sfx("zap", -6.0, 0.5)
	if String(gun.id) == id:
		_regun(true)
	save_now()
	return ""

func set_gun(id: String):
	gun = gun_now(id)
	if gun.get("admin", false) and not cheats_ok():
		gun = gun_now(Siamese.GUNS[0].id)
	data.gun = gun.id
	ammo = int(gun.mag)
	reload_t = 0.0
	burst_left = 0
	cool = 0.25
	if not headless and cam != null:
		_make_gun()
		sfx("reload", -8.0, 1.2)

# the next (or the one before) of the guns you own
func next_gun(dir: int = 1):
	if not alive:
		return
	var order := []
	for g in Siamese.GUNS + Siamese.SHARD_GUNS:
		if data.guns.has(g.id):
			order.append(g.id)
	if cheats_ok():
		for g in Siamese.ADMIN_GUNS:
			order.append(g.id)
	if order.size() < 2:
		return
	var i := order.find(String(gun.id))
	set_gun(order[(i + dir + order.size()) % order.size()])
	if hud != null:
		hud.banner("", String(gun.name), 1.0)
	if net != null:
		net.changed()

func open_shop(on: bool = true, kind: String = "shop"):
	if shop_on == on or _closing or headless:
		return
	shop_on = on
	if on:
		shop_kind = kind
	in_fire = false
	in_move = Vector2()
	in_jump = false
	_keys.clear()
	hud.show_shop(on, shop_kind)
	_grab(not on)
	if not on:
		save_now()

# (which: 1 the first base's, 2 the second's, 0 all of them)
func keis_owned(which: int = 0) -> int:
	var n := 0
	if which != 2:
		for k in data.keis:
			if k:
				n += 1
	if which != 1:
		for k in data.get("keis2", []):
			if k:
				n += 1
	return n

# --- going places -----------------------------------------------------------------

func enter_hub(first: bool = false):
	if first:
		base = int(data.get("base", 1))
	var h = load(Siamese.DIR + "SdHub.gd").new()
	h.base = base
	_set_scene(h, "hub", -1)
	ppos = Vector3(0, 0, 5)
	yaw = 0.0
	pitch = 0.0
	if scene.has_method("arrive"):
		scene.arrive(first)

# the rocket: away from one base to the other (to: the base it lands at)
func enter_trip(to: int):
	var t = load(Siamese.DIR + "SdTrip.gd").new()
	t.to = to
	_set_scene(t, "trip", -1)
	ppos = Vector3(0, 0, 0)
	yaw = 0.0
	pitch = 0.0

# the trip is over: the hall of that base
func landed(to: int):
	base = to
	data.base = to
	if to == 2:
		data.rocket = true
	save_now()
	go("hub")

# the name of where you are, for the server ("" for nowhere: the rocket)
func room_name() -> String:
	if scene_kind == "hub":
		return "hub2" if base == 2 else "hub"
	if scene_kind == "planet":
		return "p%d" % planet_i
	return ""

# i: 0..4 the five worlds, 5 the place of endless mode, 6..10 the second base's worlds
func enter_planet(i: int):
	base = 2 if i >= Siamese.BASE2 else 1
	var s = load(Siamese.DIR + "SdPlanet.gd").new()
	s.index = i
	_set_scene(s, "planet", i)
	ppos = Vector3(0, 0, 0)
	yaw = 0.0
	pitch = 0.0

func _set_scene(s, kind: String, i: int):
	for r in _rockets:
		r[0].queue_free()
	_rockets.clear()
	if scene != null:
		scene.leaving() # (first: a host's last word on where the world is still goes out)
	if net != null:
		net.scene_gone()
	if scene != null:
		vp.remove_child(scene)
		scene.queue_free()
	if shop_on:
		open_shop(false)
	scene = s
	scene_kind = kind
	planet_i = i
	s.game = self
	s.art = art
	vp.add_child(s)
	pvel = Vector3()
	push = Vector3()
	vy = 0.0
	max_hp = _max_hp()
	hp = max_hp
	alive = true
	ammo = int(gun.mag)
	reload_t = 0.0
	burst_left = 0
	rapid_t = 0.0
	double_t = 0.0
	shield_t = 0.0
	slow_t = 0.0
	if _drone != null and not headless:
		_drone.pitch_scale = 1.0 if kind != "planet" else [1.19, 0.89, 1.0, 1.33, 0.75, 0.6, 1.1, 0.8, 1.25, 0.95, 0.68][int(clamp(i, 0, 10))]
	if net != null:
		net.enter(room_name())

# with the screen going black in between
func go(kind: String, i: int = -1):
	if _goto != null:
		return
	if headless:
		if kind == "hub":
			enter_hub()
		elif kind == "trip":
			enter_trip(i)
		else:
			enter_planet(i)
		return
	_goto = [kind, i]
	_fade_dir = 3.0
	sfx("portal")

# --- each frame -------------------------------------------------------------------

func _process(delta: float):
	if _closing or headless:
		return
	# (pulled into a map or another screen by the game: this is over)
	var cs := get_tree().current_scene
	if cs != _menu_scene or (get_node_or_null("/root/Rhythia") != null and bool(get_node("/root/Rhythia").get("in_map"))):
		leave()
		return
	if _fade_dir != 0.0:
		_fade = clamp(_fade + _fade_dir * delta, 0.0, 1.0)
		if _fade >= 1.0 and _goto != null:
			var g = _goto
			_goto = null
			if g[0] == "hub":
				enter_hub()
			elif g[0] == "trip":
				enter_trip(g[1])
			elif g[0] == "leave":
				leave()
				return
			else:
				enter_planet(g[1])
			_fade_dir = -2.0
		elif _fade <= 0.0 or _fade >= 1.0:
			_fade_dir = 0.0
	if vr != null:
		vr.read(delta)
	if not paused or menu_walk():
		if not shop_on and (vr == null or vr.fake):
			_read_keys()
		step(min(delta, 0.05))
	_show(delta)
	_kei_noise(delta)
	_save_t += delta
	if _save_t > 20.0:
		_save_t = 0.0
		save_now()

func step(dt: float):
	time += dt
	data.played += dt
	_second_t = max(0.0, _second_t - dt)
	if bot != null:
		bot.think(self, dt)
	yaw -= look.x
	pitch = clamp(pitch - look.y, -1.45, 1.45)
	look = Vector2()
	if alive and bot == null and vr == null and aimbot_on():
		_aimbot()
	elif alive and touch_mode and in_fire and bot == null:
		_touch_assist(dt)
	hurt_flash = max(0.0, hurt_flash - dt * 1.8)
	slow_t = max(0.0, slow_t - dt)
	rapid_t = max(0.0, rapid_t - dt)
	double_t = max(0.0, double_t - dt)
	shield_t = max(0.0, shield_t - dt)
	recoil = max(0.0, recoil - dt * 7.0)
	if alive:
		_move(dt)
		_gun_step(dt)
		unhurt_t += dt
		var mend := up("regen")
		if unhurt_t > 5.0 - 0.3 * mend and hp < max_hp:
			hp = min(max_hp, hp + 4.0 * (1.0 + 0.3 * mend) * dt)
	else:
		dead_t += dt
		# (endless mode together: down until the wave is over: SdPlanet.hold_dead)
		if dead_t > 2.6 and not (scene != null and scene.has_method("hold_dead") and scene.hold_dead()):
			alive = true
			hp = max_hp
			if scene != null and scene.has_method("restart"):
				scene.restart()
	if scene != null:
		scene.step(dt)
	if not _rockets.empty():
		_step_rockets(dt)
	if not _ghosts.empty():
		_step_ghosts(dt)
	_coin_snd = max(0.0, _coin_snd - dt)
	_boom_snd = max(0.0, _boom_snd - dt)

# --- cheats: only for staff with the "dungeon_cheats" permission (the
# server's perms.js: the Admin role has it, Moderator doesn't; owners have
# everything). The pause menu's CHEATS page (SdHud.show_cheats) sets them;
# they are kept in data.cheats but do nothing for anyone without the permission.
#   aimbot  the aim snaps onto the thing to shoot nearest the middle of the
#           screen that the gun can reach and see (T turns it on and off)
#   speed   walking speed x1..x6        jump   jump height x1..x4
#   fly     no falling: Space goes up, Shift down
#   god     nothing hurts               ammo   no running out, no reloading
#   rapid   fires three times as fast   dmg    damage x1..x50
const AIMBOT_TRIES := 6 # (lines of sight checked a step at most)

# (staff with Dungeon cheats, or a game admin: the owner's switch on the player)
func cheats_ok() -> bool:
	var lm = get_node_or_null("/root/LobbyManager")
	if lm == null:
		return false
	if bool(lm.get("game_admin")):
		return true
	return lm.has_method("has_perm") and lm.has_perm("dungeon_cheats")

func cheat(id: String):
	if not cheats_ok():
		return null
	var c = data.get("cheats", {})
	return c.get(id, null) if c is Dictionary else null

func cheat_on(id: String) -> bool:
	var v = cheat(id)
	return typeof(v) == TYPE_BOOL and v

func cheat_num(id: String, lo: float, hi: float) -> float:
	var v = cheat(id)
	if typeof(v) != TYPE_REAL and typeof(v) != TYPE_INT:
		return lo
	return clamp(float(v), lo, hi)

func set_cheat(id: String, v):
	if not cheats_ok():
		return
	if not (data.get("cheats") is Dictionary):
		data["cheats"] = {}
	data.cheats[id] = v

func aimbot_on() -> bool:
	return cheat_on("aimbot")

func toggle_aimbot():
	if not cheats_ok():
		return
	set_cheat("aimbot", not aimbot_on())
	if hud != null:
		hud.banner("AIMBOT ON" if aimbot_on() else "AIMBOT OFF", "T turns it " + ("off" if aimbot_on() else "on"), 1.4)

# the CHEATS page's buttons
func cheat_coins(n: int):
	if cheats_ok():
		add_coins(n, true, true)

func cheat_dj_gun():
	if cheats_ok():
		set_gun("dj")
		if hud != null:
			hud.banner("DJ'S FACE", "good luck to them", 1.6)
		if net != null:
			net.changed()

func cheat_heal():
	if cheats_ok():
		heal(9999.0)

func cheat_kill_all():
	if cheats_ok() and scene != null and scene.has_method("cheat_kill_all"):
		scene.cheat_kill_all()

func cheat_skip():
	if cheats_ok() and scene != null and scene.has_method("cheat_skip"):
		scene.cheat_skip()

# where to aim at a target: the middle of something tall, else its centre
func _aim_point(tg) -> Vector3:
	var balls = tg.get("tballs")
	if balls is Array and not balls.empty():
		var b: Array = balls[balls.size() / 2]
		return Vector3(tg.pos.x, tg.pos.y + float(b[0]), tg.pos.z)
	return tg.tpos

func _aimbot():
	if scene == null or shop_on or paused:
		return
	var o := eye()
	var reach: float = gun.get("range", 220.0)
	var cur := aim_dir()
	var cands := [] # [score, target, direction, distance]
	for tg in scene.targets:
		if tg == null:
			continue
		var dd = tg.get("dead")
		if typeof(dd) == TYPE_BOOL and dd:
			continue
		var to: Vector3 = _aim_point(tg) - o
		var dist: float = to.length()
		if dist < 0.3 or dist > reach:
			continue
		var d: Vector3 = to / dist
		# (nearest the crosshair first, then the nearer one)
		cands.append([cur.angle_to(d) * 10.0 + dist * 0.05, tg, d, dist])
	for _n in range(AIMBOT_TRIES):
		if cands.empty():
			return
		var bi := 0
		for i in range(1, cands.size()):
			if float(cands[i][0]) < float(cands[bi][0]):
				bi = i
		var c: Array = cands[bi]
		cands.remove(bi)
		var res: Dictionary = scene.raycast(o, c[2], float(c[3]) + 1.0)
		if res.target == c[1]:
			var d: Vector3 = c[2]
			yaw = atan2(-d.x, -d.z)
			pitch = clamp(asin(clamp(d.y, -1.0, 1.0)), -1.45, 1.45)
			return

# phones: while FIRE is held the aim is pulled, gently, toward the enemy
# nearest it (within a few degrees, and only one the gun can see): a thumb is
# not a mouse
const ASSIST_CONE := 0.16 # radians (about 9 degrees)
func _touch_assist(dt: float):
	if scene == null or shop_on or paused or hud.talking():
		return
	var o := eye()
	var cur := aim_dir()
	var reach: float = gun.get("range", 220.0)
	var best = null
	var best_a := ASSIST_CONE
	var best_d := Vector3()
	var tries := 0
	for tg in scene.targets:
		if tg == null or tg.get("what") != null:
			continue # (the hall's clickable things: no pull)
		var dd = tg.get("dead")
		if typeof(dd) == TYPE_BOOL and dd:
			continue
		var to: Vector3 = _aim_point(tg) - o
		var dist: float = to.length()
		if dist < 0.5 or dist > reach:
			continue
		var d: Vector3 = to / dist
		var a: float = cur.angle_to(d)
		if a < best_a and tries < AIMBOT_TRIES:
			tries += 1
			var res: Dictionary = scene.raycast(o, d, dist + 1.0)
			if res.target == tg:
				best = tg
				best_a = a
				best_d = d
	if best == null:
		return
	var want_yaw := atan2(-best_d.x, -best_d.z)
	var want_pitch: float = clamp(asin(clamp(best_d.y, -1.0, 1.0)), -1.45, 1.45)
	var pull: float = min(1.0, dt * 5.0)
	yaw += wrapf(want_yaw - yaw, -PI, PI) * pull
	pitch = lerp(pitch, want_pitch, pull)

func forward() -> Vector3:
	return Vector3(-sin(yaw), 0, -cos(yaw))

func aim_dir() -> Vector3:
	if vr != null:
		return -vr.aim_from().basis.z
	return Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))

func eye() -> Vector3:
	if vr != null:
		return vr.aim_from().origin
	return ppos + Vector3(0, EYE, 0)

func _move(dt: float):
	var f := forward()
	var r := Vector3(cos(yaw), 0, -sin(yaw))
	var want := f * in_move.y + r * in_move.x
	if want.length() > 1.0:
		want = want.normalized()
	var fast := cheat_num("speed", 1.0, 6.0)
	want *= SPEED * fast * up_mul("speed") * (0.7 if slow_t > 0.0 else 1.0) * (1.15 if has_abil("swift") else 1.0)
	var acc: float = (lerp(70.0, 7.0, scene.slip) if grounded else 16.0) * fast
	var flying := cheat_on("fly")
	if flying:
		acc = 70.0 * fast
	pvel = pvel.move_toward(want, acc * dt)
	if flying:
		# (Space up, Shift down, otherwise it stays where it is)
		var up := 1.0 if in_jump else 0.0
		if _keys.get(KEY_SHIFT, false):
			up -= 1.0
		vy = up * SPEED * fast
	elif grounded and in_jump:
		# (enough to clear what has to be jumped, however heavy the world)
		vy = _jump_speed()
		grounded = false
		_air_jumps = 1 if has_abil("jump2") else 0
		sfx("step", -8.0, 0.7)
	elif not grounded and in_jump and not _jump_was and _air_jumps > 0:
		# (Double Jump: once more, in the air)
		_air_jumps -= 1
		vy = _jump_speed() * 0.9
		sfx("step", -8.0, 1.0)
		puff(ppos, Color("7af0ff"), 0.8, 0.3)
	_jump_was = in_jump
	if not flying:
		vy -= Siamese.G * scene.gravity * dt
	var np := ppos + (pvel + push) * dt
	np.y = ppos.y + vy * dt
	var fl: float = scene.floor_under(Vector3(np.x, ppos.y, np.z))
	if np.y <= fl:
		np.y = fl
		vy = 0.0
		grounded = true
	else:
		grounded = false
	ppos = scene.resolve(np, PR)
	push = push.move_toward(Vector3(), 26.0 * dt)
	if grounded and pvel.length() > 1.0:
		bob += dt * pvel.length() * 1.5

func _jump_speed() -> float:
	return max(JUMP, sqrt(2.0 * Siamese.G * scene.gravity * 1.5)) * sqrt(cheat_num("jump", 1.0, 4.0)) * (sqrt(1.3) if has_abil("moon") else 1.0)

func damage() -> float:
	return float(gun.dmg) * (1.0 + 0.15 * keis_owned()) * (2.0 if double_t > 0.0 else 1.0) * cheat_num("dmg", 1.0, 50.0)

func _gun_step(dt: float):
	cool = max(0.0, cool - dt)
	if reload_t > 0.0:
		reload_t -= dt
		if reload_t <= 0.0:
			ammo = int(gun.mag)
	if burst_left > 0:
		# (the rest of a burst lets itself go)
		burst_t -= dt
		if burst_t <= 0.0:
			burst_t = 0.07
			burst_left -= 1
			if ammo > 0 and reload_t <= 0.0:
				_shoot_once()
			else:
				burst_left = 0
	if (hud != null and hud.talking()) or shop_on:
		return
	if in_fire and cool <= 0.0 and reload_t <= 0.0:
		if ammo <= 0:
			reload()
		else:
			_fire()

func reload():
	if reload_t <= 0.0 and ammo < int(gun.mag):
		reload_t = float(gun.reload)
		burst_left = 0
		sfx("reload", -6.0)

func _fire():
	# (in the hall a click on the locks, the face or the shop is a click, not a shot)
	if scene.use_at(eye(), aim_dir()):
		cool = 0.3
		return
	cool = float(gun.gap) * (0.55 if rapid_t > 0.0 else 1.0) / (3.0 if cheat_on("rapid") else 1.0)
	burst_left = int(gun.get("burst", 1)) - 1
	burst_t = 0.07
	_shoot_once()
	if vr != null:
		vr.buzz(clamp(0.25 + float(gun.dmg) * float(gun.get("pellets", 1)) / 200.0, 0.25, 0.9), 0.05)

# a little off the line, by up to `by` radians
func _off_line(d: Vector3, by: float) -> Vector3:
	var side := d.cross(Vector3.UP)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized()
	var up := side.cross(d).normalized()
	var a := _grng.randf() * TAU
	var k := sqrt(_grng.randf()) * by
	return (d + (side * cos(a) + up * sin(a)) * k).normalized()

# one shot along a line: through `pierce` things after the first. -> [did it hit, where it ended]
func _line(o: Vector3, d: Vector3, reach: float, pierce: int, dmg: float) -> Array:
	var skip := []
	var hit := false
	var end := o + d * reach
	for n in pierce + 1:
		var res: Dictionary = scene.raycast(o, d, reach, skip)
		end = res.point
		if res.target == null:
			break
		hit = true
		res.target.shot(dmg, res.point)
		skip.append(res.target)
		if n < pierce:
			end = o + d * reach
	return [hit, end]

func _shoot_once():
	var o := eye()
	var d := aim_dir()
	if not cheat_on("ammo"):
		ammo -= 1
	shots_fired += 1
	var spread: float = gun.get("spread", 0.0)
	var hit := false
	if gun.has("proj"):
		_throw(o, d)
		for _k in range(int(gun.get("volley", 1)) - 1):
			_throw(o, _off_line(d, float(gun.get("volley_spread", 0.05))))
	else:
		var reach: float = gun.get("range", 220.0)
		var dmg := damage()
		var pellets := int(gun.get("pellets", 1))
		for i in pellets:
			var res := _line(o, d if spread <= 0.0 else _off_line(d, spread), reach, int(gun.get("pierce", 0)), dmg)
			if res[0]:
				hit = true
			if not headless:
				_shot_fx(res[1], i, res[0])
	if hit:
		shots_hit += 1
		if hud != null:
			hud.hitmark()
	recoil = clamp(recoil * 0.4 + float(gun.get("kick", 1.0)), 0.0, 3.0)
	if not headless:
		_flash.visible = not gun.get("bow", false)
		_flash_light.light_energy = 2.2
		if gun.get("flame", false):
			if shots_fired % 3 == 0:
				sfx("spit", -12.0, rand_range(0.5, 0.7))
		elif gun.has("beam"):
			sfx("zap", -11.0 if float(gun.gap) < 0.3 else -3.0, 2.0 if float(gun.gap) < 0.3 else 0.7)
		else:
			var heavy: float = clamp(float(gun.dmg) * float(gun.get("pellets", 1)) / 14.0, 0.5, 12.0)
			sfx("shot", -7.0 - (4.0 if float(gun.gap) < 0.09 else 0.0), rand_range(0.94, 1.06) / pow(heavy, 0.22))
	if ammo <= 0:
		reload()

# what one shot looks like: a line to where it ended, or a lick of flame
func _shot_fx(end: Vector3, i: int, did_hit: bool):
	if gun.get("flame", false):
		var from := _muzzle_at()
		for k in 3:
			var f: float = (k + 1) / 3.0
			puff(from.linear_interpolate(end, f) + Vector3(rand_range(-0.2, 0.2), rand_range(-0.1, 0.3), rand_range(-0.2, 0.2)) * f, Color(1.0, 0.75 - 0.4 * f, 0.15, 0.9), 0.5 + 1.2 * f, 0.22)
		return
	if i < 4:
		var col := Color(1.0, 0.85, 0.45, 0.8)
		var wide := 0.018
		if gun.has("beam"):
			col = gun.beam
			col.a = 0.9
			wide = 0.03 if float(gun.gap) < 0.3 else 0.09
		elif gun.get("bow", false):
			col = Color(0.9, 0.9, 1.0, 0.7)
		_tracer(end, col, wide, 0.06 if float(gun.gap) < 0.3 else 0.22)
		if fired.size() < 6:
			fired.append(end)
	if did_hit or i == 0:
		puff(end, Color(1.0, 0.9, 0.5), 0.35, 0.15)

# a launcher: something that flies and bursts where it lands
func _throw(o: Vector3, d: Vector3):
	var from := o + d * 0.6 - Vector3(0, 0.12, 0)
	var look := 2 if gun.get("face", false) else (1 if gun.get("coin", false) else 0)
	var grav: float = gun.get("grav", 0.0)
	var n: Spatial = _projectile(look, from, grav)
	var v: Vector3 = d * float(gun.proj) + Vector3(0, 3.0 * grav, 0)
	_rockets.append([n, from, v, damage(), float(gun.boom), grav, 5.0])
	# (the others see it fly: SdNet sends it with your place)
	if not headless and thrown.size() < 12:
		thrown.append([stepify(from.x, 0.01), stepify(from.y, 0.01), stepify(from.z, 0.01), stepify(v.x, 0.01), stepify(v.y, 0.01), stepify(v.z, 0.01), grav, look, float(gun.boom)])

# what flies: 0 a ball (dark if it drops, glowing if it flies straight), 1 a Jarvis coin, 2 DJ's face
func _projectile(look: int, from: Vector3, grav: float) -> Spatial:
	var n: Spatial
	if look == 2 and art.dj != null:
		n = art.part("quad", art.sprite_mat(art.dj, Color(0.8, 0.8, 0.8)), from, Vector3.ONE * 1.4)
	elif look == 1 and art.coin != null:
		n = art.part("quad", art.sprite_mat(art.coin), from, Vector3.ONE * 0.7)
	else:
		n = art.part("sphere", art.mat(Color("2a2c33") if grav > 0.0 else Color("ff9a2a"), 0.0 if grav > 0.0 else 2.5), from, Vector3.ONE * 0.26)
	if not headless and look != 2:
		n.add_child(art.part("quad", art.halo_mat(Color(1.0, 0.7, 0.3, 0.7)), Vector3(), Vector3.ONE * 3.0))
	vp.add_child(n)
	return n

# another player's throw (SdNet): it flies here too, and bursts where it lands
# (what it hits is counted in their game; this one only shows it)
func ghost(from: Vector3, v: Vector3, grav: float, look: int, boom: float):
	if headless or _ghosts.size() >= 120:
		return
	_ghosts.append([_projectile(look, from, grav), from, v, grav, 5.0, boom])

func _step_ghosts(dt: float):
	var i := 0
	while i < _ghosts.size():
		var r = _ghosts[i]
		r[2].y -= Siamese.G * 0.6 * r[3] * dt
		r[4] -= dt
		var v: Vector3 = r[2]
		var l := v.length() * dt
		var res: Dictionary = scene.raycast(r[1], v.normalized(), l + 0.3) if scene != null else {"dist": 1e9, "point": r[1]}
		if res.dist < l + 0.29 or r[4] <= 0.0:
			var at: Vector3 = res.point
			var rad: float = min(float(r[5]), 5.5)
			puff(at + Vector3(0, 0.3, 0), Color(1.0, 0.85, 0.5), rad * 1.3, 0.25)
			puff(at + Vector3(0, 0.5, 0), Color(1.0, 0.5, 0.15), rad * 2.2, 0.5)
			if _boom_snd <= 0.0:
				_boom_snd = 0.08
				sfx("boom", -6.0 - min(at.distance_to(ppos), 40.0) * 0.3, 1.5)
			r[0].queue_free()
			_ghosts.remove(i)
		else:
			r[1] += v * dt
			r[0].translation = r[1]
			i += 1

func _step_rockets(dt: float):
	var i := 0
	while i < _rockets.size():
		var r = _rockets[i]
		r[2].y -= Siamese.G * 0.6 * r[5] * dt
		r[6] -= dt
		var v: Vector3 = r[2]
		var l := v.length() * dt
		var res: Dictionary = scene.raycast(r[1], v.normalized(), l + 0.3)
		if res.dist < l + 0.29 or r[6] <= 0.0:
			burst(res.point, r[3], r[4])
			r[0].queue_free()
			_rockets.remove(i)
		else:
			r[1] += v * dt
			r[0].translation = r[1]
			if not headless and r[5] <= 0.0 and int(r[6] * 30.0) % 2 == 0:
				puff(r[1] - v.normalized() * 0.5, Color(1.0, 0.6, 0.2, 0.7), 0.5, 0.25)
			i += 1

# a burst of yours: everything within `radius` is hit (less at the edge)
func burst(at: Vector3, dmg: float, radius: float):
	var any := false
	for tg in scene.targets.duplicate():
		var c: Vector3 = tg.tpos
		var tr: float = tg.trad
		var balls = tg.get("tballs")
		if balls != null and not balls.empty():
			c = Vector3(tg.pos.x, clamp(at.y, tg.pos.y, tg.pos.y + balls[balls.size() - 1][0]), tg.pos.z)
			tr = balls[0][1]
		var dd: float = max(0.0, c.distance_to(at) - tr)
		if dd < radius:
			any = true
			tg.shot(dmg * (1.0 - 0.5 * dd / radius), c)
	if any:
		shots_hit += 1
		if hud != null:
			hud.hitmark()
	if not headless:
		# (no bigger than a rocket's: a wide burst many times a second, DJ'S FACE, made the screen white)
		puff(at + Vector3(0, 0.3, 0), Color(1.0, 0.85, 0.5), min(radius, 5.5) * 1.3, 0.25)
		puff(at + Vector3(0, 0.5, 0), Color(1.0, 0.5, 0.15), min(radius, 5.5) * 2.2, 0.5)
		if _boom_snd <= 0.0:
			_boom_snd = 0.08
			sfx("boom", -6.0, 1.5)

# why: what did it (kept in hurt_by, which the balance test reads)
func hurt(dmg: float, from: Vector3 = Vector3(), knock: float = 0.0, why: String = ""):
	if not alive or scene_kind != "planet" or cheat_on("god"):
		return
	if shield_t > 0.0:
		dmg *= 0.3
	if has_abil("armor"):
		dmg *= 0.8
	if hp - dmg <= 0.0 and has_abil("second") and _second_t <= 0.0:
		# (Second Wind: not this time)
		_second_t = 60.0
		dmg = max(0.0, hp - 1.0)
		shield_t = max(shield_t, 3.0)
		if hud != null:
			hud.banner("", "SECOND WIND", 1.6)
		sfx("unlock", -6.0, 1.6)
	hp -= dmg
	unhurt_t = 0.0
	hurt_by[why] = float(hurt_by.get(why, 0.0)) + dmg
	hurt_flash = min(1.0, hurt_flash + 0.35 + dmg * 0.02)
	if knock > 0.0:
		var k := ppos - from
		k.y = 0.0
		if k.length() > 0.01:
			push += k.normalized() * knock
	if hud != null:
		hud.hurt_from(from)
	sfx("hurt", -5.0)
	if vr != null:
		vr.buzz(0.8, 0.12)
	elif touch_mode and data.get("buzz", true):
		Input.vibrate_handheld(int(clamp(40.0 + dmg * 2.0, 40.0, 120.0)))
	if hp <= 0.0:
		hp = 0.0
		alive = false
		dead_t = 0.0
		in_fire = false
		data.deaths += 1
		if hud != null:
			hud.banner("YOU DIED", scene.death_note() if scene != null and scene.has_method("death_note") else "", 2.4)

# back on your feet (endless mode together: a wave is over)
func revive():
	if alive:
		return
	alive = true
	hp = max_hp
	dead_t = 0.0
	ppos = Vector3()
	pvel = Vector3()
	push = Vector3()

func heal(n: float):
	hp = min(max_hp, hp + n)

# --- what is seen and heard -------------------------------------------------------

# The keis never shut up. Each of the nearest ones is heard, in its own voice
# (a little higher or lower than the next), louder the nearer it is. How many
# at once is the Settings' "kei noise amount": none at 0, eight at the top.
const VOICE_PITCH := [1.0, 0.9, 1.1, 0.84, 1.17, 0.95, 1.05, 0.88]

func _make_voices():
	if not ResourceLoader.exists(Siamese.KEI_SOUND):
		return
	var st = load(Siamese.KEI_SOUND)
	if st == null:
		return
	if st is AudioStreamOGGVorbis:
		st.loop = true
	for i in VOICE_PITCH.size():
		var p := AudioStreamPlayer.new()
		p.bus = Siamese.BUS
		p.stream = st
		p.pitch_scale = VOICE_PITCH[i]
		p.volume_db = -60.0
		add_child(p)
		_voices.append(p)

func _kei_noise(delta: float):
	if _voices.empty():
		return
	var near := []
	var want := int(round(float(data.noise) * _voices.size()))
	if want > 0 and scene_kind == "planet" and scene != null and alive and scene.get("enemies") is Array:
		for en in scene.enemies:
			if is_instance_valid(en) and not en.dead:
				var d: float = en.pos.distance_to(ppos)
				if d < 48.0:
					near.append(d)
		near.sort()
	for i in _voices.size():
		var p: AudioStreamPlayer = _voices[i]
		p.stream_paused = paused and not menu_walk()
		if i < want and i < near.size():
			if not p.playing:
				p.volume_db = -45.0
				p.play(randf() * 4.0)
			var to: float = -6.0 - float(near[i]) * 0.55 - i * 0.8
			p.volume_db = lerp(p.volume_db, to, min(1.0, delta * 6.0))
		elif p.playing:
			p.volume_db = lerp(p.volume_db, -62.0, min(1.0, delta * 4.0))
			if p.volume_db < -55.0:
				p.stop()

func sfx(name: String, db: float = 0.0, pitch_: float = 1.0):
	if headless or _players.empty():
		return
	var p: AudioStreamPlayer = _players[_player_i]
	_player_i = (_player_i + 1) % _players.size()
	p.stream = art.sound(name)
	p.volume_db = db - 4.0
	p.pitch_scale = pitch_
	p.play()

func _make_gun():
	if _gun == null:
		_gun = Spatial.new()
		if vr != null:
			vp.add_child(_gun) # (in your hand: SdVr.frame)
		else:
			cam.add_child(_gun)
		_flash = art.part("quad", art.halo_mat(Color(1.0, 0.8, 0.35, 1.0)), Vector3(), Vector3(0.3, 0.3, 0.3))
		_flash.add_child(art.part("quad", art.halo_mat(Color(1.0, 0.95, 0.8, 1.0)), Vector3(), Vector3.ONE * 0.45))
		_flash.visible = false
		_gun.add_child(_flash)
		_flash_light = OmniLight.new()
		_flash_light.light_color = Color(1.0, 0.8, 0.45)
		_flash_light.omni_range = 9.0
		_flash_light.light_energy = 0.0
		_gun.add_child(_flash_light)
	if _gun_model != null:
		_gun_model.queue_free()
	_gun_model = Gear.gun_model(art, gun)
	_gun.add_child(_gun_model)
	if gun.get("face", false) and art.dj != null:
		_gun_model.add_child(art.part("quad", art.sprite_mat(art.dj), Vector3(0, 0.17, -0.12), Vector3.ONE * 0.26))
	# (a long gun is held further out, so its stock is not in your face)
	# (in VR the gun is in your hand, as it is)
	var out := Vector3(0, 0, -0.2) if bool(gun.look[4]) and vr == null else Vector3()
	_gun_model.translation = out
	_gun_model.scale = Vector3.ONE * (0.82 if bool(gun.look[4]) and vr == null else 1.0)
	_muzzle = _gun_model.get_meta("muzzle") * _gun_model.scale.x + out
	_flash.translation = _muzzle + Vector3(0, 0, -0.02)
	var big: float = clamp(float(gun.dmg) * float(gun.get("pellets", 1)) / 40.0, 0.8, 2.2)
	_flash.scale = Vector3.ONE * 0.3 * big
	_flash_light.translation = _muzzle + Vector3(0, 0.03, -0.3)
	if gun.has("beam"):
		_flash_light.light_color = gun.beam
	else:
		_flash_light.light_color = Color(1.0, 0.8, 0.45)

func _muzzle_at() -> Vector3:
	if third:
		# (third person: shots come from your avatar's hand, not from by the camera)
		return ppos + Vector3(0, 1.35, 0) + aim_dir() * 0.7 + Vector3(cos(yaw), 0, -sin(yaw)) * 0.25
	return _gun.global_transform.xform(_muzzle)

func _make_fx():
	for i in 14:
		var m := SpatialMaterial.new()
		m.flags_unshaded = true
		m.flags_transparent = true
		m.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
		m.albedo_color = Color(1.0, 0.85, 0.45, 0.8)
		var t = art.part("cube", m)
		t.visible = false
		t.set_meta("t", 0.0)
		t.set_meta("m", m)
		vp.add_child(t)
		_tracers.append(t)
	for i in 28:
		# (a soft round light that faces the eye)
		var m2: SpatialMaterial = art.halo_mat(Color(1, 1, 1, 1)).duplicate()
		var s = art.part("quad", m2)
		s.visible = false
		vp.add_child(s)
		_puffs.append([s, 0.0, 1.0, 1.0, m2]) # node, age, life, size, material

func _tracer(to: Vector3, col: Color = Color(1.0, 0.85, 0.45, 0.8), wide: float = 0.018, secs: float = 0.06):
	line_fx(_muzzle_at(), to, col, wide, secs)

# a line of light between two points, for a moment (a shot: yours, or another player's)
func line_fx(from: Vector3, to: Vector3, col: Color, wide: float = 0.018, secs: float = 0.06):
	if headless:
		return
	var d := to - from
	var l := d.length()
	if l < 0.5:
		return
	var t: MeshInstance = _tracers[_tracer_i]
	_tracer_i = (_tracer_i + 1) % _tracers.size()
	t.visible = true
	t.set_meta("t", secs)
	t.get_meta("m").albedo_color = col
	t.look_at_from_position(from + d * 0.5, to, Vector3.UP if abs(d.normalized().y) < 0.98 else Vector3.RIGHT)
	t.scale = Vector3(wide, wide, l)

# a ball of light that swells and fades (a hit, a death, a blast)
func puff(pos: Vector3, col: Color, size: float, life: float):
	if headless:
		return
	var p = _puffs[_puff_i]
	_puff_i = (_puff_i + 1) % _puffs.size()
	p[0].translation = pos
	p[0].visible = true
	p[1] = 0.0
	p[2] = life
	p[3] = size
	p[4].albedo_color = col
	p[0].scale = Vector3.ONE * size * 0.6

func _show(delta: float):
	var e := eye()
	if not alive:
		e.y = max(0.35, e.y - dead_t * 1.6)
	e.y += sin(bob) * 0.035
	var viewing: bool = shop_on and scene != null and scene.has_method("shop_view")
	if vr != null:
		vr.place(delta) # (your head is the camera)
	elif viewing:
		# (a shop: looking at the stand, the stall or the machine where what you picked is shown.
		# Not after setting the rotation: the engine would then keep that rotation and only take the place.)
		var _was := cam.transform
		cam.global_transform = scene.shop_view()
	elif third:
		_third_cam(e, delta)
	else:
		cam.translation = e
		cam.rotation = Vector3(pitch + min(recoil, 1.5) * 0.018, yaw, 0.2 * min(1.0, dead_t) if not alive else 0.0)
	_show_self(delta, third and not viewing and vr == null)
	var dip: float = sin(clamp(reload_t / float(gun.reload), 0.0, 1.0) * PI)
	var rc: float = min(recoil, 1.6)
	if vr == null:
		_gun.translation = Vector3(0.15, -0.135 - dip * 0.2 + sin(bob) * 0.005, -0.36 + rc * 0.05)
		_gun.rotation = Vector3(rc * 0.25 - dip * 0.9, 0.05, 0)
	if _gun_model != null and int(gun.look[3]) > 2:
		_gun_model.rotation.z += delta * (24.0 if in_fire and reload_t <= 0.0 else 3.0) # (the barrels go round)
	_gun.visible = alive and not shop_on and not third
	if vr != null:
		vr.frame(delta, dip, rc)
	if _flash.visible and (recoil < 0.72 * float(gun.get("kick", 1.0)) or _flash_light.light_energy < 1.0):
		_flash.visible = false
	_flash_light.light_energy = max(0.0, _flash_light.light_energy - delta * 22.0)
	for t in _tracers:
		if t.visible:
			var left: float = t.get_meta("t") - delta
			t.set_meta("t", left)
			if left <= 0.0:
				t.visible = false
	for p in _puffs:
		if p[0].visible:
			p[1] += delta
			var k: float = p[1] / p[2]
			if k >= 1.0:
				p[0].visible = false
			else:
				p[0].scale = Vector3.ONE * p[3] * (0.6 + 1.4 * k)
				var c: Color = p[4].albedo_color
				c.a = 1.0 - k
				p[4].albedo_color = c
	hud.fade = 0.0 if vr != null else _fade # (VR: the dark is over your eyes, SdVr.frame)
	hud.update()

# --- third person (C) -------------------------------------------------------------

func toggle_third():
	if vr != null:
		return # (in VR you are the player)
	third = not third
	data["third"] = third
	if hud != null:
		hud.banner("", "third person" if third else "first person", 0.9)

# behind and over your right shoulder, looking at what your aim is on (so
# shots still go to the middle of the screen); nearer when a rock is in the way
func _third_cam(e: Vector3, _delta: float):
	var d := aim_dir()
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var aim_at: Vector3 = e + d * 60.0
	if scene != null:
		var res: Dictionary = scene.raycast(e, d, 60.0)
		aim_at = res.point
	var pos := e
	for back in [3.4, 2.4, 1.5, 0.8]:
		var p: Vector3 = e - d * float(back) + right * 0.55 + Vector3(0, 0.35, 0)
		p.y = max(p.y, 0.4)
		if scene == null or not scene.blocked(e, p):
			pos = p
			break
	if aim_at.distance_to(pos) < 0.5:
		aim_at = pos + d
	cam.look_at_from_position(pos, aim_at, Vector3.UP)
	if not alive:
		cam.rotation.z = 0.2 * min(1.0, dead_t)

func _show_self(delta: float, on: bool):
	if not on or headless or scene == null:
		if _self != null and is_instance_valid(_self):
			_self.visible = false
		return
	var av := String(data.get("avatar", "astronaut"))
	if _self == null or not is_instance_valid(_self) or av != _self_av:
		if _self != null and is_instance_valid(_self):
			_self.queue_free()
		_self = Spatial.new()
		_self_model = Gear.avatar_model(art, Siamese.avatar(av))
		_self.add_child(_self_model)
		_self.add_child(art.spot(Color(0, 0, 0, 0.5), 1.3))
		vp.add_child(_self)
		_self_av = av
	_self.visible = true
	_self.translation = ppos
	_self.rotation = Vector3(0, yaw, 0.0 if alive else -1.4)
	var speed: float = Vector2(pvel.x, pvel.z).length() if grounded else 0.0
	_self_walk = lerp(_self_walk, clamp(speed / 4.0, 0.0, 1.0), min(1.0, delta * 8.0))
	_self_t += delta * (0.4 + _self_walk)
	Gear.pose(_self_model, _self_t, _self_walk, pitch)

# --- keys, mouse, touch -----------------------------------------------------------

func _read_keys():
	if touch_mode or bot != null:
		return
	var m := Vector2()
	if _keys.get(KEY_W, false) or _keys.get(KEY_UP, false):
		m.y += 1.0
	if _keys.get(KEY_S, false) or _keys.get(KEY_DOWN, false):
		m.y -= 1.0
	if _keys.get(KEY_D, false) or _keys.get(KEY_RIGHT, false):
		m.x += 1.0
	if _keys.get(KEY_A, false) or _keys.get(KEY_LEFT, false):
		m.x -= 1.0
	in_move = m
	in_jump = _keys.get(KEY_SPACE, false)

# solo (false) or multiplayer (true): the choice was made, or changed in the hall's pause window
func pick_mode(m: bool):
	var was := multi
	multi = m and net != null and net.can()
	if picking:
		picking = false
		paused = false
		hud.show_mode(false)
		_grab(true)
	if net != null:
		if was and not multi:
			net.gone()
			net._forget()
		if multi and scene != null:
			net.enter(room_name())
	if scene != null and scene.has_method("net_role"):
		scene.net_role()

# multiplayer: the others don't stop, so neither does the world behind the
# pause menu, and the movement keys keep working there (the mouse is the menu's:
# no looking or firing). Solo: everything stops.
func menu_walk() -> bool:
	return paused and multi and not picking and not _closing

func set_paused(on: bool):
	if paused == on or _closing or picking:
		return
	paused = on
	if not on:
		save_now() # (the Settings page may have been changed)
	in_fire = false
	# (keys are still seen while paused, so held ones carry on after it; the
	# window losing focus forgets them: their letting go isn't seen)
	if on and not (multi and OS.is_window_focused()):
		_keys.clear()
	if on and not multi:
		in_move = Vector2()
		in_jump = false
	hud.show_pause(on)
	_grab(not on)

func use():
	if hud.talking():
		hud.next_line()
	elif scene != null and alive:
		scene.use_at(eye(), aim_dir())

func _input(ev):
	if _closing or headless or bot != null:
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
			if shop_on:
				open_shop(false)
			else:
				set_paused(not paused)
		elif paused or shop_on:
			return
		elif sc == KEY_E or sc == KEY_ENTER or sc == KEY_KP_ENTER or sc == KEY_F:
			use()
		elif sc == KEY_R:
			reload()
		elif sc == KEY_Q:
			next_gun(1)
		elif sc == KEY_T:
			toggle_aimbot()
		elif sc == KEY_C:
			toggle_third()
		elif sc == KEY_SPACE and hud.talking():
			hud.next_line()
		return
	if paused or shop_on:
		return
	if touch_mode:
		_touch(ev)
		return
	if ev is InputEventMouseMotion:
		if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED and vr == null:
			look += ev.relative * 0.0022 * data.sens
	elif ev is InputEventMouseButton and ev.pressed and (ev.button_index == BUTTON_WHEEL_UP or ev.button_index == BUTTON_WHEEL_DOWN):
		next_gun(-1 if ev.button_index == BUTTON_WHEEL_UP else 1)
	elif ev is InputEventMouseButton and ev.button_index == BUTTON_LEFT:
		if ev.pressed:
			if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
				_grab(true)
			if hud.talking():
				hud.next_line()
				return
		in_fire = ev.pressed

func _touch(ev):
	if ev is InputEventScreenTouch:
		if ev.pressed:
			var role: String = hud.touch_role(ev.position)
			if role == "pause":
				set_paused(true)
				return
			if hud.talking():
				hud.next_line()
				return
			_fingers[ev.index] = [role, ev.position]
			if role == "fire":
				in_fire = true
			elif role == "jump":
				in_jump = true
			elif role == "use":
				use()
			elif role == "reload":
				reload()
			elif role == "gun":
				next_gun(1)
			elif role == "cam":
				toggle_third()
		elif _fingers.has(ev.index):
			var f = _fingers[ev.index]
			_fingers.erase(ev.index)
			if f[0] == "stick":
				in_move = Vector2()
				hud.stick = Vector2()
			elif f[0] == "fire":
				in_fire = false
			elif f[0] == "jump":
				in_jump = false
	elif ev is InputEventScreenDrag and _fingers.has(ev.index):
		var f2 = _fingers[ev.index]
		if f2[0] == "stick":
			var v: Vector2 = (ev.position - f2[1]) / (hud.k * 70.0)
			if v.length() > 1.0:
				v = v.normalized()
			hud.stick = v
			hud.stick_at = f2[1]
			in_move = Vector2(v.x, -v.y)
		elif f2[0] == "look" or f2[0] == "fire":
			look += ev.relative * 0.0052 * data.sens / max(hud.k, 0.5)

func _notification(what):
	if (what == MainLoop.NOTIFICATION_WM_FOCUS_OUT or what == MainLoop.NOTIFICATION_APP_PAUSED) and not headless and not _closing and is_inside_tree() and hud != null:
		set_paused(true)
