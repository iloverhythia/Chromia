extends Node

# Siamese Dungeon: the save kept on the server for your account (the server's
# src/dungeonsave.js): Jarvis coins, what they bought, the keis, the stages and
# the numbers. The game plays from its own copy (SdGame.data, also saved on
# this device); the server's is the one that counts.
#
# When the dungeon opens the server's save is asked for (the very first time,
# this device's save goes up instead, once) and put into the copy. After that
# coins earned, purchases and progress go to the server as they happen; when
# it refuses something (coins that aren't there, more earned in a minute than
# can be) the whole save comes back and the copy is put right.
#
# Without the server (Offline Mode, no connection, an older server) the
# device's save is played as before; what is earned or bought then is not on
# the server, and goes when the server's save comes in next time.

const KEYS := ["coins", "earned", "guns", "avatars", "ups", "punch", "keis", "stage", "best", "kills", "deaths", "played", "done",
	"shards", "keis2", "stage2", "rocket", "abil"] # (the second base's)

var game
var loaded := false # (the server's save is in the copy)
var admin := false # (a game admin: the server says so with the save)
var _lm: Node = null
var _ask_t := 0.0
var _ask_wait := 1.0
var _earn := 0
var _shard := 0 # (Savvys Shards earned, not sent yet)
var _earn_t := 0.0
var _prog_t := 0.0
var _prog_due := false

func _ready():
	pause_mode = PAUSE_MODE_PROCESS
	_lm = get_node_or_null("/root/LobbyManager")
	if _lm != null and _lm.has_signal("dungeon_event"):
		_lm.connect("dungeon_event", self, "_on_event")
	else:
		_lm = null

func _usable() -> bool:
	if _lm == null or not _lm.has_method("_connected") or not _lm._connected():
		return false
	var rh = get_node_or_null("/root/Rhythia")
	return rh != null and not bool(rh.get("offline_mode")) and String(rh.get("cid")) != ""

func _process(delta: float):
	if game == null:
		return
	if not loaded:
		# (asked again, less and less often: an older server never answers)
		_ask_t -= delta
		if _ask_t <= 0.0 and _usable():
			_ask_wait = min(_ask_wait * 2.0, 60.0)
			_ask_t = _ask_wait
			_lm.dungeon_send({"type": "sd_save_get", "local": _mine()})
		return
	_earn_t -= delta
	if (_earn > 0 or _shard > 0) and _earn_t <= 0.0:
		_earn_t = 1.0
		_send_earned()
	_prog_t -= delta
	if _prog_due and _prog_t <= 0.0 and _usable():
		_prog_t = 3.0
		_prog_due = false
		_lm.dungeon_send({"type": "sd_prog", "p": _mine()})

func _mine() -> Dictionary:
	var d := {}
	for k in KEYS:
		d[k] = game.data.get(k)
	return d

func _send_earned():
	if _earn > 0 and _usable():
		_lm.dungeon_send({"type": "sd_earn", "n": _earn})
		_earn = 0
	if _shard > 0 and _usable():
		_lm.dungeon_send({"type": "sd_shard", "n": _shard})
		_shard = 0

# Savvys Shards earned (sent with the coins)
func shards(n: int):
	if loaded and n > 0:
		_shard += n

# coins earned (sent together, once a second)
func earned(n: int):
	if loaded and n > 0:
		_earn += n

# a purchase: "gun", "avatar", "up" (an upgrade from level lv), "punch" (a gun from level lv)
# (cur "shards": paid with Savvys Shards, at the Shard Shop; what can be "abil" too)
func spent(what: String, id: String, cost: int, lv: int = 0, cur: String = ""):
	if not loaded or not _usable():
		return
	_send_earned() # (what was earned first: it may be what pays)
	var m := {"type": "sd_spend", "what": what, "id": id, "cost": int(max(0, cost)), "lv": lv}
	if cur != "":
		m["cur"] = cur
	_lm.dungeon_send(m)

# coins from the cheats page (the server checks they are a game admin)
func cheat(n: int):
	if not loaded or not _usable():
		return
	_send_earned()
	_lm.dungeon_send({"type": "sd_cheat", "n": n})

# the game saved: the keis, the stages and the numbers go up too (every few seconds at most)
func changed():
	if loaded:
		_prog_due = true

func _on_event(msg: Dictionary):
	if game == null or not is_instance_valid(game):
		return
	if String(msg.get("type", "")) != "sd_save":
		return
	admin = bool(msg.get("admin", false))
	var s = msg.get("save")
	if s is Dictionary:
		_earn = 0
		_shard = 0
		for k in KEYS:
			if s.has(k):
				game.data[k] = s[k]
		game.cloud_loaded()
	loaded = true
