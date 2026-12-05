extends Node
# Rotate Right / Rotate Left mods (Rhythia.mod_rotate_right / _left), added by
# Game.gd: the whole playfield (grid, notes, cursor, HUD) turns around the
# grid's middle, clockwise or anticlockwise, DEG_PER_S degrees per second of
# the song (so it stops while paused, and a faster speed mod turns it faster).
# The camera and the world stay where they are.
#
# The cursor's input is turned the same way (Cursor.gd rot_angle), so moving
# your mouse or finger right still moves the cursor right on the screen. In VR
# the cursor is where the controller points at the grid, so that just works.
# Hits are worked out in the grid's own space, so they're as before, and
# replays keep the cursor in the grid's space too.

const DEG_PER_S := 12.0 # (a full turn in 30 s)

var game: Spatial
var spawn: Spatial
var cursor: Node
var dir := -1.0 # -1: clockwise (Rotate Right), 1: anticlockwise (Rotate Left)
var _base: Transform
var _pivot := Vector3.ZERO

func _ready():
	if game == null or spawn == null:
		return
	_base = game.transform
	# the grid's middle, in the game's space (the notes sit around (1, -1) in
	# the spawn's own space: NoteManager's 360 turns them about it too)
	_pivot = spawn.transform.xform(Vector3(1, -1, 0))

static func angle_at(ms: float, d: float) -> float:
	return deg2rad(DEG_PER_S) * (ms / 1000.0) * d

func _process(_delta):
	if game == null or not is_instance_valid(game) or spawn == null or not is_instance_valid(spawn):
		return
	var a := angle_at(float(spawn.get("ms")), dir)
	var turn := Transform(Basis(Vector3(0, 0, 1), a), Vector3.ZERO)
	game.transform = _base * Transform(Basis(), _pivot) * turn * Transform(Basis(), -_pivot)
	if cursor != null and is_instance_valid(cursor):
		cursor.rot_angle = a

func _exit_tree():
	if game != null and is_instance_valid(game):
		game.transform = _base
