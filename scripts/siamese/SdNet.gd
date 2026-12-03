extends Node

# Siamese Dungeon: the other players. There are no lobbies: everybody who is
# in the same place (the hall, one of the worlds, endless mode) sees everybody
# else there, as their avatar with their name over it, walking about and
# shooting. It goes over the game's own connection to the server (LobbyManager;
# the server's side is savia_web's src/dungeon.js): where you are is sent ten
# times a second while you move, and the others' places come back the same
# way.
#
# The enemies are shared too. The server makes one player in each place its
# host (the one who has been there longest; `host`). The host's game runs the
# enemies, the stage and the waves (SdPlanet: is_host) and sends them ten
# times a second (send_world -> the others' SdPlanet.net_world); the others'
# games draw them and send their hits to the host (send_host -> the host's
# SdPlanet.net_hit). When the host goes, the next one's game takes over from
# what it was drawing (SdPlanet.net_role).
#
# Without the server (Offline Mode, an old server, no connection, the small
# test project) none of this does anything and the dungeon is played alone.

const Siamese = preload("res://scripts/siamese/Siamese.gd")
const Gear = preload("res://scripts/siamese/SdGear.gd")

var game
var room := ""
var joined := false
var me := -1 # (your number here: the server's connection id)
var host := -1 # (whose game runs this place's enemies)
# Where this place's world is, by the server (stage, wave, ..: SdPlanet.keep):
# the same for everybody, and still there when everyone has left. `spots`: all
# the worlds', by place ("p0".."p5"), for the hall's portals.
var spot = null
var ever := false # (the server has answered at least once: it knows the dungeon)
var spots := {}
var _host_quiet := 0.0 # (seconds without the host's world)
var _host_mute := false # (the host's game is an older one that sends none: every game runs its own)
var others := {} # id -> {node, model, name, av, gun, to, yaw, pitch, t, walk, alive, vel, at}
var _lm: Node = null
var _send_t := 0.0
var _join_t := 0.0
var _join_wait := 2.0
var _last := []
var _still_t := 0.0
var _shot_snd := 0.0

func _ready():
	pause_mode = PAUSE_MODE_PROCESS
	_lm = get_node_or_null("/root/LobbyManager")
	if _lm != null and _lm.has_signal("dungeon_event"):
		_lm.connect("dungeon_event", self, "_on_event")
	else:
		_lm = null

# is there a server to play together on (not in Offline Mode, not in the small test project)
func can() -> bool:
	if _lm == null:
		return false
	var rh = get_node_or_null("/root/Rhythia")
	return rh == null or not bool(rh.get("offline_mode"))

# and was multiplayer chosen (the choice when the dungeon opens: SdGame.multi)
func _usable() -> bool:
	return can() and game != null and bool(game.multi)

# what the screen says about it ("" for nothing)
func status() -> String:
	if not joined:
		return ""
	if others.empty():
		return "nobody else is here right now"
	return "1 other player is here" if others.size() == 1 else "%d other players are here" % others.size()

# does this game run the enemies? (alone, offline, or before the server has answered: yes)
func is_host() -> bool:
	return not joined or host < 0 or host == me or _host_mute

# are there other players here
func crowd() -> bool:
	return joined and not others.empty()

# the other players, for the enemies to go for: [{id, pos, vel, alive}]
func people() -> Array:
	var out := []
	for id in others:
		var o = others[id]
		out.append({"id": int(id), "pos": o.to, "vel": o.vel, "alive": o.alive})
	return out

func person(id: int):
	return others.get(id, null)

# the host's world, to everyone else here (or to one of them)
func send_world(d: Dictionary, to: int = -1):
	if not joined or not _usable() or not is_host():
		return
	var msg := {"type": "sd_w", "d": d}
	if to >= 0:
		msg["to"] = to
	_lm.dungeon_send(msg)

# where the world has got to, for the server to keep (the host says)
func send_spot(d: Dictionary):
	if not joined or not _usable() or host != me:
		return
	spot = d
	spots[room] = d
	_lm.dungeon_send({"type": "sd_keep", "d": d})

# your hits and pickups, to the host
func send_host(d: Dictionary):
	if not joined or not _usable() or is_host():
		return
	_lm.dungeon_send({"type": "sd_h", "d": d})

func _scene_call(method: String, args: Array = []):
	if game != null and game.scene != null and game.scene.has_method(method):
		game.scene.callv(method, args)

func _me() -> Array:
	return [stepify(game.ppos.x, 0.01), stepify(game.ppos.y, 0.01), stepify(game.ppos.z, 0.01), stepify(game.yaw, 0.01), stepify(game.pitch, 0.01)]

# into a place: "hub", "p0".."p4" (the worlds), "p5" (endless mode)
func enter(room_: String):
	room = room_
	joined = false
	spot = null
	_join_t = 0.0
	_join_wait = 2.0
	_forget()

func _join():
	if not _usable() or room == "":
		return
	_lm.dungeon_send({"type": "sd_join", "room": room, "av": String(game.data.avatar), "gun": String(game.gun.id), "p": _me()}, true)

# the place is about to be taken down (its nodes go with it)
func scene_gone():
	others.clear()
	joined = false

func _forget():
	for id in others:
		var o = others[id]
		if is_instance_valid(o.node):
			o.node.queue_free()
	others.clear()

# your avatar or your gun changed
func changed():
	if joined and _usable():
		_lm.dungeon_send({"type": "sd_look", "av": String(game.data.avatar), "gun": String(game.gun.id)})

# leaving the dungeon
func gone():
	if _lm != null and room != "":
		_lm.dungeon_send({"type": "sd_leave"})
	room = ""
	joined = false

func _process(delta: float):
	if game == null or game.scene == null:
		return
	_shot_snd = max(0.0, _shot_snd - delta)
	# (the connection may have dropped and come back: ask again until the server answers)
	if joined and _lm != null and not _lm._connected():
		joined = false
		_forget()
	if not joined and room != "":
		_join_t -= delta
		if _join_t <= 0.0:
			# (asked again, less and less often: a server that does not know the dungeon never answers)
			_join_wait = min(_join_wait * 2.0, 60.0)
			_join_t = _join_wait
			_join()
	# (a host that sends no world: an older game. Then this one runs its own enemies, as before)
	if joined and not _host_mute and host >= 0 and host != me:
		_host_quiet += delta
		if _host_quiet > 4.0:
			_host_mute = true
			_scene_call("net_role")
	_send_t -= delta
	if _send_t <= 0.0:
		_send_t = 0.1
		var shots: Array = game.fired
		game.fired = []
		var throws: Array = game.thrown
		game.thrown = []
		if joined:
			var mine := _me()
			mine.append(1 if game.alive else 0)
			_still_t += 0.1
			if mine != _last or not shots.empty() or not throws.empty() or _still_t > 5.0:
				_last = mine
				mine = mine.slice(0, 4)
				_still_t = 0.0
				var msg := {"type": "sd_pos", "p": mine, "a": 1 if game.alive else 0}
				if not shots.empty():
					var s := []
					for e in shots:
						s.append([stepify(e.x, 0.01), stepify(e.y, 0.01), stepify(e.z, 0.01)])
					msg["s"] = s
				if not throws.empty():
					msg["r"] = throws
				_lm.dungeon_send(msg)
	for id in others:
		var o = others[id]
		if not is_instance_valid(o.node):
			continue
		var at: Vector3 = o.node.translation
		var to: Vector3 = o.to
		var step: Vector3 = (to - at) * min(1.0, delta * 10.0)
		if at.distance_to(to) > 12.0:
			step = to - at # (too far to have walked: it is just there)
		o.node.translation = at + step
		var speed: float = Vector2(step.x, step.z).length() / max(delta, 0.001)
		o.walk = lerp(o.walk, clamp(speed / 4.0, 0.0, 1.0), min(1.0, delta * 8.0))
		o.t += delta * (0.4 + o.walk)
		o.node.rotation.y = lerp_angle(o.node.rotation.y, o.yaw, min(1.0, delta * 12.0))
		Gear.pose(o.model, o.t, o.walk, o.pitch)

func _add(p):
	if not (p is Dictionary) or not p.has("id") or game.scene == null:
		return
	var id := int(p.id)
	if others.has(id):
		_drop(id)
	if others.size() >= 40:
		return # (a crowd: no more are drawn)
	var art = game.art
	var node := Spatial.new()
	var av: String = String(p.get("av", "astronaut"))
	var model: Spatial = Gear.avatar_model(art, Siamese.avatar(av))
	node.add_child(model)
	node.add_child(art.spot(Color(0, 0, 0, 0.5), 1.3))
	var l := Label3D.new()
	l.text = String(p.get("name", "")).substr(0, 32)
	l.font = art.font(30, true)
	l.pixel_size = 0.008
	l.modulate = Color(1, 1, 1, 0.95)
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.billboard = SpatialMaterial.BILLBOARD_ENABLED
	l.no_depth_test = false
	l.translation = Vector3(0, float(model.get_meta("top")) + 0.3, 0)
	node.add_child(l)
	var pl = p.get("p", [])
	var to := Vector3()
	var yaw := 0.0
	var pitch := 0.0
	if pl is Array and pl.size() >= 5:
		to = Vector3(float(pl[0]), float(pl[1]), float(pl[2]))
		yaw = float(pl[3])
		pitch = float(pl[4])
	node.translation = to
	node.rotation.y = yaw
	game.scene.add_child(node)
	others[id] = {"node": node, "model": model, "name": l.text, "av": av, "gun": String(p.get("gun", "pistol")), "to": to, "yaw": yaw, "pitch": pitch, "t": 0.0, "walk": 0.0,
		"alive": int(p.get("a", 1)) != 0, "vel": Vector3(), "at": OS.get_ticks_msec()}

func _drop(id: int):
	if others.has(id):
		var o = others[id]
		if is_instance_valid(o.node):
			o.node.queue_free()
		others.erase(id)

func _on_event(msg: Dictionary):
	if game == null or game._closing:
		return
	match String(msg.get("type", "")):
		"sd_room":
			if String(msg.get("room", "")) != room:
				return
			_forget()
			joined = true
			_last = []
			me = int(msg.get("you", -1))
			host = int(msg.get("host", me)) # (an older server has no host: every game runs its own)
			_host_quiet = 0.0
			_host_mute = false
			ever = true
			spot = msg.get("spot") if msg.get("spot") is Dictionary else null
			if msg.get("spots") is Dictionary:
				spots = msg.spots
			var list = msg.get("players", [])
			if list is Array:
				for p in list:
					_add(p)
			_scene_call("net_role")
		"sd_in":
			if joined:
				_add(msg.get("p"))
				var np = msg.get("p")
				if np is Dictionary and is_host():
					_scene_call("net_newcomer", [int(np.get("id", -1))])
		"sd_out":
			_drop(int(msg.get("id", -1)))
		"sd_host":
			if joined:
				host = int(msg.get("id", -1))
				_host_quiet = 0.0
				_host_mute = false
				_scene_call("net_role")
		"sd_w":
			if joined and not is_host() and msg.get("d") is Dictionary:
				_host_quiet = 0.0
				_scene_call("net_world", [msg.d])
		"sd_h":
			if joined and is_host() and msg.get("d") is Dictionary:
				_scene_call("net_hit", [int(msg.get("from", -1)), msg.d])
		"sd_look":
			var id := int(msg.get("id", -1))
			if others.has(id):
				var o = others[id]
				var keep := {"id": id, "name": o.name, "av": String(msg.get("av", o.av)), "gun": String(msg.get("gun", o.gun)),
					"p": [o.to.x, o.to.y, o.to.z, o.yaw, o.pitch]}
				if keep.av != o.av:
					_add(keep)
				else:
					o.gun = keep.gun
		"sd_tick":
			if not joined:
				return
			var m = msg.get("m", [])
			if m is Array:
				for e in m:
					if e is Array and e.size() >= 6 and others.has(int(e[0])):
						var o2 = others[int(e[0])]
						var to2 := Vector3(float(e[1]), float(e[2]), float(e[3]))
						var now := OS.get_ticks_msec()
						var gap: float = max(0.05, (now - int(o2.at)) / 1000.0)
						o2.vel = (to2 - o2.to) / gap if gap < 0.6 else Vector3() # (how fast they go, for the enemies' aim)
						o2.at = now
						o2.to = to2
						o2.yaw = float(e[4])
						o2.pitch = float(e[5])
						if e.size() >= 7:
							o2.alive = int(e[6]) != 0
			var r = msg.get("r", [])
			if r is Array:
				for e3 in r:
					if e3 is Array and e3.size() >= 10 and others.has(int(e3[0])):
						game.ghost(Vector3(float(e3[1]), float(e3[2]), float(e3[3])), Vector3(float(e3[4]), float(e3[5]), float(e3[6])), float(e3[7]), int(e3[8]), float(e3[9]))
			var s = msg.get("s", [])
			if s is Array:
				for e2 in s:
					if e2 is Array and e2.size() >= 4 and others.has(int(e2[0])):
						_their_shot(others[int(e2[0])], Vector3(float(e2[1]), float(e2[2]), float(e2[3])))

# a line from their hand to where their shot ended
func _their_shot(o: Dictionary, end: Vector3):
	if not is_instance_valid(o.node):
		return
	var from: Vector3 = o.node.translation + Vector3(0, 1.35, 0) + Vector3(-sin(o.yaw), 0, -cos(o.yaw)) * 0.7
	var G: Dictionary = Siamese.gun(o.gun)
	var col := Color(1.0, 0.85, 0.45, 0.8)
	if G.has("beam"):
		col = G.beam
	game.line_fx(from, end, col, 0.03, 0.08)
	game.puff(end, Color(1.0, 0.9, 0.5), 0.5 if not G.has("boom") else float(G.boom), 0.18 if not G.has("boom") else 0.4)
	if _shot_snd <= 0.0:
		_shot_snd = 0.09
		var d: float = from.distance_to(game.ppos)
		game.sfx("shot", -14.0 - min(d, 40.0) * 0.4, 1.1)
