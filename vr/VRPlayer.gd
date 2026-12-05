extends Spatial
class_name VRPlayer

onready var origin: Spatial = $Origin
onready var head: Camera = $Origin/Head
onready var left_hand: Spatial = $Origin/LeftHand
onready var left_ray: RayCast = $Origin/LeftHand/Ray
onready var right_hand: Spatial = $Origin/RightHand
onready var right_ray: RayCast = $Origin/RightHand/Ray

var primary_ray: RayCast

func update_primary_ray():
	if Rhythia.vr_left_handed:
		primary_ray = left_ray
		left_ray.enabled = true
		right_ray.enabled = false
	else:
		primary_ray = right_ray
		left_ray.enabled = false
		right_ray.enabled = true

func _ready():
	origin.visible = false
	if Rhythia.fake_vr:
		origin = $FakeOrigin
		head = $FakeOrigin/Head
		left_hand = $FakeOrigin/LeftHand
		left_ray = $FakeOrigin/LeftHand/Ray
		right_hand = $FakeOrigin/RightHand
		right_ray = $FakeOrigin/RightHand/Ray
	origin.visible = true
	_ray_base = [left_ray.transform, right_ray.transform]
	for h in [left_hand, right_hand]:
		var mi = h.get_node_or_null("Mesh")
		if mi:
			_hand_default.append([mi, mi.mesh, mi.transform, mi.get_surface_material(0)])
	apply_hand()
	# the headset's settings once VR is up and drawing (the plugin's foveation
	# works on the eye images, which exist only then)
	get_tree().create_timer(1.5).connect("timeout", self, "apply_xr_settings")
	get_tree().connect("node_added", self, "_on_node_added")
	Rhythia.connect("vr_passthrough_changed", self, "apply_passthrough_scene")
	update_primary_ray()
	_restore_play_lock()
	_setup_hand_tracking()
	set_process(true)
	pause_mode = PAUSE_MODE_PROCESS

func _process(delta):
	if Input.is_action_just_pressed("vr_switch_hands"):
		Rhythia.vr_left_handed = not Rhythia.vr_left_handed
		update_primary_ray()
	_lock_presses()
	_hold_recenter(delta)
	_haptics_tick(delta)
	_watch_for_reset(delta)
	_apply_grip()
	_apply_hand_rot()
	_check_own_hand()
	if not Rhythia.fake_vr:
		_place_eye()
	primary_ray.force_raycast_update()
	primary_ray.update_beam()

# --- Recentering ---------------------------------------------------------------
# Puts the game where you're looking: the menu screen (or the grid in a song)
# straight ahead of the way you face, and lower or higher by how far down or up
# you look, whatever your real height or where you stand.
#
# It happens when the headset's view jumps all at once (resetting the boundary
# / "Reset view" on a Meta Quest, SteamVR's reset), once when VR starts, and
# when you hold the recenter button (A / X) for a second.
#
# Loading a song or the menu (failing, restarting) can stall the game for a
# moment, and your head moves on meanwhile: that is not a reset. So the jump
# check pauses while a scene changes and for slow frames.
const EYE_HEIGHT := 2.0          # game units (the fake VR head sits there too)
const THIRD_OFFSET := Vector3(-2.0, 1.0, 1.2) # 3rd person spectating: left, up, back (game units)
const JUMP_MOVE := 0.25          # game units in one frame (12 cm at world scale 2)
const JUMP_TURN := deg2rad(15.0) # in one frame (heads don't turn that fast)
const SETTLE_FRAMES := 8         # wait for the new pose to settle first
const MAX_LOOK_DOWN := deg2rad(60.0)
const MAX_LOOK_UP := deg2rad(40.0)

var _last_head = null # Transform
var _recenter_in := 45 # first recenter shortly after VR starts
var _ignore := 0
var _pitch := 0.0 # how far down (-) / up (+) you looked at the last recenter
const HOLD_TIME := 1.0 # seconds the recenter button has to be held
const SLOW_FRAME := 0.05 # seconds: a stall, not a reset
const SCENE_QUIET := 60 # frames after a scene change without the jump check
var _held := 0.0
var _hold_done := false
var _hold_label = null # Label3D in front of you while holding
var _scene_id := 0

func _hold_recenter(delta: float):
	if not Input.is_action_pressed("vr_recenter"):
		_held = 0.0
		_hold_done = false
		_show_hold("")
		return
	if _hold_done:
		return
	_held += delta
	if Rhythia.vr_play_lock:
		if _held > 0.4:
			_show_hold("Play area locked (press 5 times quickly to unlock)")
		return
	if _held >= HOLD_TIME:
		_hold_done = true
		recenter_to_head()
		_show_hold("Recentered", 0.8)
	elif _held > 0.15:
		var n := int(_held / HOLD_TIME * 10.0)
		_show_hold("Hold to recenter  " + "|".repeat(n) + ".".repeat(10 - n))

func _show_hold(text: String, keep: float = 0.0):
	if Rhythia.fake_vr:
		return
	if _hold_label == null or not is_instance_valid(_hold_label):
		if text == "":
			return
		_hold_label = Label3D.new()
		_hold_label.pixel_size = 0.0025
		_hold_label.font = DynamicFont.new()
		_hold_label.font.font_data = load("res://assets/font/Lato/Lato-Bold.ttf")
		_hold_label.font.size = 48
		_hold_label.modulate = Color(1, 0.86, 0.98)
		_hold_label.outline_modulate = Color(0, 0, 0, 0.8)
		_hold_label.no_depth_test = true
		_hold_label.fixed_size = false
		_hold_label.transform.origin = Vector3(0, -0.25, -1.6)
		head.add_child(_hold_label)
	if keep > 0.0:
		_hold_label.text = text
		_hold_label.visible = true
		get_tree().create_timer(keep).connect("timeout", self, "_hide_hold", [text])
		return
	if text == "" and _hold_label.text == "Recentered":
		return # the "Recentered" note stays a moment
	_hold_label.text = text
	_hold_label.visible = text != ""

func _hide_hold(text: String):
	if _hold_label != null and is_instance_valid(_hold_label) and _hold_label.text == text:
		_hold_label.text = ""
		_hold_label.visible = false

# Eye height so the content sits along your gaze: looking down puts it lower
# in front of you, looking up higher. Kept when the scene changes (menu <->
# song), so each gets placed the same way.
func _place_eye():
	# the menu screen tilts back to face you when you look down at it
	if is_instance_valid(Rhythia.vr_menu) and Rhythia.vr_menu.has_meta("home"):
		var home: Transform = Rhythia.vr_menu.get_meta("home")
		var want := Transform(home.basis.rotated(Vector3.RIGHT, _pitch), home.origin)
		if not Rhythia.vr_menu.transform.is_equal_approx(want):
			Rhythia.vr_menu.transform = want
	var c: Vector3 = to_local(_content_point())
	var dist: float = max(Vector2(c.x, c.z).length(), 0.5)
	var eye: float = c.y - dist * tan(_pitch)
	if is_nan(eye) or is_inf(eye):
		eye = EYE_HEIGHT
	# (_lock_frame: a locked play area's placement from before a restart)
	# (the VR height setting: metres, in game units)
	eye += float(Rhythia.vr_height) * ARVRServer.world_scale
	var want_o := Transform(Basis(), Vector3(0, eye, 0)) * _lock_frame
	# watching someone in 3rd person (HUD.gd): behind and to the left of their
	# avatar, turned toward the grid, like the alternate replay camera
	if Rhythia.has_meta("vr_third_person") and bool(Rhythia.get_meta("vr_third_person")):
		want_o = Transform(Basis(Vector3.UP, deg2rad(-25.0)), THIRD_OFFSET) * want_o
	if not origin.transform.is_equal_approx(want_o):
		origin.transform = want_o

func _watch_for_reset(delta: float):
	if Rhythia.fake_vr:
		return
	var t: Transform = head.transform
	if t.origin == Vector3.ZERO and t.basis == Basis():
		return # no pose from the headset yet
	var sc = get_tree().current_scene
	var sid: int = sc.get_instance_id() if sc != null else 0
	if sid != _scene_id:
		_scene_id = sid
		_ignore = max(_ignore, SCENE_QUIET) # a song or the menu is loading
	if delta > SLOW_FRAME:
		_ignore = max(_ignore, 2) # a stall: the head kept moving meanwhile
	if _ignore > 0:
		_ignore -= 1
	elif _last_head != null:
		var moved: float = t.origin.distance_to(_last_head.origin)
		var f0: Vector3 = -_last_head.basis.z
		var f1: Vector3 = -t.basis.z
		var turned: float = Vector2(f0.x, f0.z).angle_to(Vector2(f1.x, f1.z)) if Vector2(f0.x, f0.z).length() > 0.1 and Vector2(f1.x, f1.z).length() > 0.1 else 0.0
		if (moved > JUMP_MOVE or abs(turned) > JUMP_TURN) and _recenter_in == 0 and not Rhythia.vr_play_lock:
			Rhythia.trail("VR view jumped (moved %.2f, turned %d deg): recentering" % [moved, int(rad2deg(abs(turned)))])
			_recenter_in = SETTLE_FRAMES
	_last_head = t
	if _recenter_in > 0 and Rhythia.vr_play_lock and Rhythia.vr_play_lock_frame.size() == 12:
		_recenter_in = 0 # locked: nothing moves
	# (VR started with the game, Meta Quest: not before the settings are read.
	# A locked play area's placement is in them, and a recenter first would
	# move what it is measured from.)
	if _recenter_in > 0 and not Rhythia.vr_boot_hold:
		_recenter_in -= 1
		if _recenter_in == 0:
			recenter_to_head()
			if Rhythia.vr_play_lock:
				_save_play_lock() # (locked before there was a placement to keep)

# Where the game's content is (menu screen or grid centre), in world space.
func _content_point() -> Vector3:
	if is_instance_valid(Rhythia.vr_menu) and Rhythia.vr_menu.is_inside_tree() and Rhythia.vr_menu.has_meta("home"):
		var home: Transform = Rhythia.vr_menu.get_meta("home")
		return Rhythia.vr_menu.get_parent().global_transform.xform(home.origin)
	return Vector3.ZERO # songs: the grid is around the world's centre

# Controller grip (Settings > VR): the pointer's angle and offset on the hand.
# The left hand gets the mirror image of the right hand's setting.
var _ray_base := []
var _grip_applied = null
func _apply_grip():
	if _ray_base.size() != 2:
		return
	var key = [Rhythia.vr_grip_rot, Rhythia.vr_grip_pos, hand_tracked.duplicate()]
	if key == _grip_applied:
		return
	_grip_applied = key
	var r: Vector3 = Rhythia.vr_grip_rot
	var p: Vector3 = Rhythia.vr_grip_pos * 0.02 # cm -> game units (world scale 2)
	for i in range(2):
		var left := i == 0
		var base: Transform = _ray_base[i]
		var rot := Vector3(deg2rad(r.x), deg2rad(-r.y if left else r.y), deg2rad(-r.z if left else r.z))
		var off := Vector3(-p.x if left else p.x, p.y, p.z)
		var ray: Spatial = left_ray if left else right_ray
		if hand_tracked[i]:
			ray.transform = base # (a tracked hand: the controller's grip doesn't apply)
			continue
		ray.transform = Transform(base.basis * Basis(rot), base.origin + off)

func recenter_to_head():
	if Rhythia.fake_vr:
		return
	# how far up / down you look (before the reset straightens it out)
	var fwd: Vector3 = -head.global_transform.basis.z.normalized()
	var pitch: float = clamp(asin(clamp(fwd.y, -1.0, 1.0)), -MAX_LOOK_DOWN, MAX_LOOK_UP)
	# head to the origin, facing forward (keeps the floor level / tilt)
	_lock_frame = Transform() # (the new centre replaces a restored one)
	ARVRServer.center_on_hmd(ARVRServer.RESET_BUT_KEEP_TILT, false)
	_pitch = pitch
	_place_eye()
	Rhythia.trail("VR recentered (looking %d deg %s)" % [int(abs(rad2deg(pitch))), "down" if pitch < 0 else "up"])
	_last_head = null
	_ignore = 3 # the recenter itself makes the pose jump
	_recenter_in = 0

# --- Locking the play area -------------------------------------------------------
# Press the recenter button 5 times quickly: the play area is locked. Nothing
# moves it any more (holding the recenter button, a view reset on the
# headset), and it stays where it is when you quit and open the game again,
# as long as the headset's own boundary / room setup is the same. 5 quick
# presses again unlock it. Also Settings > VR > Play area.
#
# The placement kept is the headset's reference frame at the moment you lock
# (where the last recenter put things). After a restart the headset starts
# without one, so it goes on the Origin node instead (_lock_frame).
const LOCK_PRESSES := 5
const LOCK_WINDOW := 2.5 # seconds for all 5 presses
var _presses := []
var _lock_frame := Transform()

func _lock_presses():
	if not Input.is_action_just_pressed("vr_recenter"):
		return
	var now := OS.get_ticks_msec() / 1000.0
	_presses.append(now)
	while _presses.size() > LOCK_PRESSES:
		_presses.pop_front()
	if _presses.size() == LOCK_PRESSES and now - float(_presses[0]) <= LOCK_WINDOW:
		_presses.clear()
		set_play_lock(not Rhythia.vr_play_lock)

func set_play_lock(on: bool):
	Rhythia.vr_play_lock = on
	if on:
		_save_play_lock()
	_recenter_in = 0
	_hold_done = true # (the last press isn't the start of a hold-to-recenter)
	_show_hold("Play area locked" if on else "Play area unlocked", 1.5)
	_buzz(0.7, 0.15)
	Rhythia.trail("VR play area " + ("locked" if on else "unlocked"))
	Rhythia.save_settings()

func _save_play_lock():
	if Rhythia.fake_vr:
		Rhythia.vr_play_lock_frame = transform_to_array(Transform())
		return
	Rhythia.vr_play_lock_frame = transform_to_array(_lock_frame * ARVRServer.get_reference_frame())
	Rhythia.vr_play_lock_pitch = _pitch

# VR starting with the play area locked: the saved placement instead of a
# recenter
func _restore_play_lock():
	if not Rhythia.vr_play_lock or Rhythia.vr_play_lock_frame.size() != 12:
		return
	_lock_frame = array_to_transform(Rhythia.vr_play_lock_frame)
	_pitch = Rhythia.vr_play_lock_pitch
	_recenter_in = 0
	Rhythia.trail("VR play area locked: placement from last time")

static func transform_to_array(t: Transform) -> Array:
	var b := t.basis
	return [b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z, t.origin.x, t.origin.y, t.origin.z]

static func array_to_transform(a: Array) -> Transform:
	return Transform(Vector3(a[0], a[1], a[2]), Vector3(a[3], a[4], a[5]), Vector3(a[6], a[7], a[8]), Vector3(a[9], a[10], a[11]))

# --- Hand tracking (Meta Quest) ------------------------------------------------
# Put the controllers down and the game follows your hands. The OpenXR plugin
# then drops the controllers and adds "Tracked Left Hand" / "Tracked Right
# Hand" controllers (ids 3 and up), which point the way your hand points
# (Meta's hand aim). LeftHand / RightHand are switched over to those, so the
# beam, the menu pointer and the cursor in a song follow the hand, and back to
# the controllers once they're picked up again. Index finger pinch clicks, the
# left hand's menu gesture (palm up, pinch) pauses; the other pinches do
# nothing (Savia.apply_vr_binds). Your hands are drawn as their joints
# (TrackedHand.gd) in place of the hand model.
const TRACKED_HAND_NAMES := ["Tracked Left Hand", "Tracked Right Hand"]
const HAND_PINCH := 7 # index pinch (the plugin reports it as the A / X button)
var hand_tracked := [false, false]
var _tracked_hand_nodes := []

static func is_tracked_hand(c) -> bool:
	return c is ARVRController and TRACKED_HAND_NAMES.has(String(c.get_controller_name()))

func _setup_hand_tracking():
	if Rhythia.fake_vr or not (left_hand is ARVRController):
		return
	ARVRServer.connect("tracker_added", self, "_on_trackers_changed")
	ARVRServer.connect("tracker_removed", self, "_on_trackers_changed")
	var TH = load("res://vr/TrackedHand.gd")
	for k in 2:
		var n = TH.make(k)
		if n != null:
			origin.add_child(n)
			_tracked_hand_nodes.append(n)
	_pick_controllers()

var _pick_queued := false
func _on_trackers_changed(_name = "", _type = 0, _id = 0):
	if not _pick_queued:
		_pick_queued = true
		call_deferred("_pick_controllers")

func _pick_controllers():
	_pick_queued = false
	var have_ctrl := [false, false]
	var hand_ids := [0, 0]
	for i in ARVRServer.get_tracker_count():
		var t = ARVRServer.get_tracker(i)
		if t == null or t.get_type() != ARVRServer.TRACKER_CONTROLLER:
			continue
		var id: int = t.get_tracker_id()
		var k: int = TRACKED_HAND_NAMES.find(String(t.get_name()))
		if k >= 0:
			hand_ids[k] = id
		elif id == 1 or id == 2:
			have_ctrl[id - 1] = true
	var was: Array = hand_tracked.duplicate()
	for k in 2:
		var node: ARVRController = left_hand if k == 0 else right_hand
		var want: int = k + 1
		if not have_ctrl[k] and hand_ids[k] > 0:
			want = hand_ids[k]
		hand_tracked[k] = want != k + 1
		if node.controller_id != want:
			node.controller_id = want
		var mi = node.get_node_or_null("Mesh")
		if mi:
			mi.visible = not hand_tracked[k] # (your hand is drawn instead)
	if was != hand_tracked:
		Rhythia.trail("VR hand tracking: left %s, right %s" % ["hand" if hand_tracked[0] else "controller", "hand" if hand_tracked[1] else "controller"])
	# (the buttons: a hand's pinches aren't a controller's buttons)
	Rhythia.apply_vr_binds()

# --- Hands -------------------------------------------------------------------
# Settings > VR > Hands: "default" (the box), "paw" (PawHand.gd, built in),
# "ball" (BallHand.gd, a white sphere) or
# "custom": vr_hand.obj (and its .mtl / textures) in the user folder, the right
# hand's model in metres with the controller at the origin, -Z forward (where
# the pointer goes), +Y up. The left hand gets the mirror image, or its own
# vr_hand_left.obj. Without an .mtl colour it takes the default hand look.
# The default hand is in docs/vr_hand (same layout) to start from.
var _hand_default := [] # [MeshInstance, mesh, transform, material] per hand
var _hand_shown := ""

func apply_hand():
	var want: String = Rhythia.vr_hand
	# (breck's snow leopard paw: player #3 only; the Furry paws until the game
	# knows who you are, _check_own_hand puts it on then)
	if want == "snowleopard" and not load("res://vr/SnowLeopardPaw.gd").allowed():
		want = "paw"
	if want == _hand_shown:
		return
	var meshes = null # [left, right]
	if want == "paw":
		var right = load("res://vr/PawHand.gd").build()
		meshes = [_mirrored(right), right]
	elif want == "ball":
		var ball = load("res://vr/BallHand.gd").build()
		meshes = [ball, ball]
	elif load("res://vr/ExtraHands.gd").has(want):
		meshes = load("res://vr/ExtraHands.gd").pair(want) # (glove, robot, skeleton, crystal)
	elif want == "custom":
		meshes = _custom_hand_meshes()
		if meshes == null:
			want = "default"
	elif want == "built":
		# (made in the Hand Creator: vr/HandCreator.gd)
		meshes = load("res://vr/HandCreator.gd").pair(Rhythia.vr_hand_design)
		if meshes == null:
			want = "default"
	_hand_shown = want
	# the beam starts at the paw's toes (the ray itself is unchanged)
	for ray in [left_ray, right_ray]:
		if "start_gap" in ray:
			ray.start_gap = 0.0
			var XH = load("res://vr/ExtraHands.gd")
			if want == "paw" or want == "ball" or want == "built" or XH.has(want):
				var tip: float = load("res://vr/PawHand.gd").TIP if want == "paw" else (load("res://vr/BallHand.gd").TIP if want == "ball" else (load("res://vr/HandCreator.gd").tip(Rhythia.vr_hand_design) if want == "built" else XH.tip(want)))
				ray.start_gap = max(0.0, ray.transform.origin.z + tip * UNITS_PER_M)
	for i in range(_hand_default.size()):
		var d: Array = _hand_default[i]
		var mi: MeshInstance = d[0]
		var outline = mi.get_node_or_null("Outline")
		var trail = mi.get_node_or_null("HandTrail")
		if meshes == null:
			mi.mesh = d[1]
			mi.transform = d[2]
			mi.set_meta("hand_base", d[2])
			mi.set_surface_material(0, d[3])
			if outline:
				outline.visible = true
			if trail:
				trail.transform = Transform()
			continue
		var mesh: Mesh = meshes[i]
		mi.mesh = mesh
		mi.transform = Transform(Basis().scaled(Vector3(UNITS_PER_M, UNITS_PER_M, UNITS_PER_M)), Vector3.ZERO)
		mi.set_meta("hand_base", mi.transform)
		for k in range(mesh.get_surface_count()):
			# its own material (paw, .mtl colour / texture), or the default hand look
			mi.set_surface_material(k, null if mesh.surface_get_material(k) != null else d[3])
		if outline:
			outline.visible = false
		if trail:
			trail.transform = Transform(Basis().scaled(Vector3(0.02, 0.02, 0.06)), Vector3.ZERO)
	Rhythia.trail("VR hands: " + want)
	_hand_rot_applied = null # (the model changed: turned again)

# The Hand Creator changed the hand being worn: built again
func refresh_built_hand():
	if Rhythia.vr_hand == "built":
		_hand_shown = ""
		apply_hand()

# A hand only one player has (SnowLeopardPaw.gd): put on once the game knows
# it's them (checked every 2 s while it isn't on).
var _own_hand_at := 0
func _check_own_hand():
	if Rhythia.vr_hand != "snowleopard" or _hand_shown == "snowleopard":
		return
	var now := OS.get_ticks_msec()
	if now < _own_hand_at:
		return
	_own_hand_at = now + 2000
	if load("res://vr/SnowLeopardPaw.gd").allowed():
		apply_hand()

# Settings > VR > Hands > Hand direction: the hand model turned around the
# controller (the beam isn't moved: that's Controller grip). The left hand gets
# the mirror image of the right hand's setting.
var _hand_rot_applied = null
func _apply_hand_rot():
	if _hand_rot_applied == Rhythia.vr_hand_rot:
		return
	_hand_rot_applied = Rhythia.vr_hand_rot
	var r: Vector3 = Rhythia.vr_hand_rot
	for i in range(_hand_default.size()):
		var mi: MeshInstance = _hand_default[i][0]
		var base: Transform = mi.get_meta("hand_base") if mi.has_meta("hand_base") else _hand_default[i][2]
		var left := i == 0
		var rot := Basis(Vector3(deg2rad(r.x), deg2rad(-r.y if left else r.y), deg2rad(-r.z if left else r.z)))
		mi.transform = Transform(rot, Vector3.ZERO) * base

func _custom_hand_meshes():
	var right_path: String = Globals.p("user://vr_hand.obj")
	var f := File.new()
	if not f.file_exists(right_path):
		return null
	var ObjParse = load("res://scripts/content/resources/ObjParse.gd")
	var right = ObjParse.load_obj(right_path)
	if right == null or right.get_surface_count() == 0:
		Rhythia.trail("VR hand: couldn't read vr_hand.obj")
		return null
	var left = null
	var left_path: String = Globals.p("user://vr_hand_left.obj")
	if f.file_exists(left_path):
		left = ObjParse.load_obj(left_path)
	if left == null or left.get_surface_count() == 0:
		left = _mirrored(right)
	return [left, right]

# --- Graphics (Settings > VR > Graphics) --------------------------------------
# Meta Quest (OpenXR plugin): foveated rendering (the edges of each eye drawn
# at lower resolution, where the lenses blur them anyway) and the display
# refresh rate. Glow: a full-screen blur per eye, costly on the headset, so off
# there unless turned on.
func apply_xr_settings():
	var cfg = Rhythia.vr_xr_config
	if cfg == null:
		return
	if Rhythia.vr_boot_hold:
		return # (VR started with the game: once the settings are read, Rhythia._vr_settings_ready)
	# the plugin's set_foveation_level(level, dynamic) takes both: called
	# with one, native code reads a missing argument and the app crashed
	if cfg.has_method("set_foveation_level"):
		var lvl: int = Rhythia.vr_foveation_now() # (Auto: by the render resolution)
		cfg.set_foveation_level(lvl, lvl > 0)
	if _base_hz <= 0.0 and cfg.has_method("get_refresh_rate"):
		# (the headset's own rate, before anything is asked of it)
		_base_hz = float(cfg.get_refresh_rate())
		Engine.set_meta("vr_base_hz", _base_hz)
	var unlocked := _unlocked_rate()
	apply_refresh()
	Rhythia.trail("VR graphics: foveation %d%s, refresh %s" % [Rhythia.vr_foveation_now(), " (auto)" if Rhythia.vr_foveation < 0 else "", ("unlocked %s" % str(unlocked)) if unlocked > 0 else (str(Rhythia.vr_refresh) if Rhythia.vr_refresh > 0 else "default")])

# The refresh rate: the one the settings ask for (Unlock refresh rate, or a
# rate picked in Settings > VR), no higher than the one Frame Smoothing holds
# the headset at when it kept dropping frames (scripts/game/SteadyRate.gd).
const SteadyRate = preload("res://scripts/game/SteadyRate.gd")
var _base_hz := 0.0
var _fs_held := false # (a lower rate was set for Frame Smoothing in this session)

# what the settings ask for (0: the headset's own rate)
static func wanted_rate() -> float:
	var u := _unlocked_rate()
	if u > 0.0:
		return u
	if Rhythia.vr_refresh > 0.0:
		var rs: Array = refresh_rates()
		if rs.empty():
			return float(Rhythia.vr_refresh)
		for r in rs:
			if abs(float(r) - Rhythia.vr_refresh) < 0.5:
				return float(r)
		# (a rate the headset doesn't list, such as 240: asked for all the
		# same, and apply_refresh says what the headset made of it)
		return float(Rhythia.vr_refresh)
	return 0.0

func _target_rate() -> float:
	var want := wanted_rate()
	var cap: float = SteadyRate.cap()
	if cap <= 0.0:
		# (let go of: back to the headset's own rate if nothing else is asked)
		return want if want > 0.0 or not _fs_held else _base_hz
	if want <= 0.0:
		want = _base_hz
	if want <= 0.0:
		return 0.0
	var best := 0.0
	for r in refresh_rates():
		if float(r) <= min(want, cap) + 0.5:
			best = float(r)
	return best if best > 0.0 else want

func apply_refresh():
	var cfg = Rhythia.vr_xr_config
	if cfg == null or not cfg.has_method("set_refresh_rate"):
		return
	var want := _target_rate()
	if want <= 0.0:
		return
	_fs_held = SteadyRate.cap() > 0.0
	_refresh_refused = 0
	_refresh_wait = 0
	if not (cfg.has_method("get_refresh_rate") and abs(float(cfg.get_refresh_rate()) - want) < 0.5):
		cfg.set_refresh_rate(want)
		_tell_rate_soon(want)
	if _unlocked_rate() > 0.0 or _fs_held:
		_watch_refresh()

# A rate that isn't one the headset lists (240 Hz): a moment after asking, the
# rate it is really at is read back and said, once for each rate asked.
var _rate_told := 0.0
func _tell_rate_soon(want: float):
	var listed := false
	for r in refresh_rates():
		if abs(float(r) - want) < 0.5:
			listed = true
	if listed or abs(_rate_told - want) < 0.5:
		return
	_rate_told = want
	yield(get_tree().create_timer(1.5), "timeout")
	var cfg = Rhythia.vr_xr_config
	if cfg == null or not cfg.has_method("get_refresh_rate") or not is_inside_tree():
		return
	var got: float = float(cfg.get_refresh_rate())
	var offers := PoolStringArray()
	for r in refresh_rates():
		offers.append(str(int(round(float(r)))))
	Rhythia.trail("VR refresh: asked for %d Hz, the headset is at %d Hz (it offers %s)" % [int(round(want)), int(round(got)), offers.join(", ")])
	if abs(got - want) < 0.5:
		Globals.notify(Globals.NOTIFY_SUCCEED, "The headset took %d Hz." % int(round(want)), "Refresh rate")
	else:
		Globals.notify(Globals.NOTIFY_WARN, "The headset didn't take %d Hz: it is running at %d Hz. The rates it offers the game: %s." % [int(round(want)), int(round(got)), offers.join(", ") if offers.size() > 0 else "none"], "Refresh rate", 10)

# Unlock refresh rate: the highest rate the headset offers (0: not on, or the
# headset doesn't say)
static func _unlocked_rate() -> float:
	if not Rhythia.vr_refresh_unlock:
		return 0.0
	var rates: Array = refresh_rates()
	return float(rates[-1]) if not rates.empty() else 0.0

# Headsets can drop back to their default rate (after sleeping, the system
# menu, a guardian / boundary pop-up): checked every few seconds and put back.
var _refresh_timer: Timer = null
func _watch_refresh():
	if _refresh_timer != null:
		return
	_refresh_timer = Timer.new()
	_refresh_timer.wait_time = 5.0
	_refresh_timer.pause_mode = PAUSE_MODE_PROCESS
	_refresh_timer.autostart = true
	_refresh_timer.connect("timeout", self, "_check_refresh")
	add_child(_refresh_timer)

# A headset that keeps refusing the rate (another app holding it at its own, a
# rate it can't do just now) is no longer asked every five seconds for as long
# as the game runs: each ask can cost a hitch. After three refusals in a row
# it is left alone for a minute, then asked again.
var _refresh_refused := 0
var _refresh_wait := 0
func _check_refresh():
	var want := _target_rate()
	var cfg = Rhythia.vr_xr_config
	if want <= 0.0 or cfg == null or not cfg.has_method("set_refresh_rate"):
		return
	if _unlocked_rate() <= 0.0 and not _fs_held:
		return
	if cfg.has_method("get_refresh_rate") and abs(float(cfg.get_refresh_rate()) - want) < 0.5:
		_refresh_refused = 0
		_refresh_wait = 0
		return
	if _refresh_wait > 0:
		_refresh_wait -= 1
		return
	_refresh_refused += 1
	if _refresh_refused >= 3:
		Rhythia.trail("VR refresh: the headset stays at %s Hz, not the %d asked for; asked again in a minute" % [str(cfg.get_refresh_rate()) if cfg.has_method("get_refresh_rate") else "?", int(round(want))])
		_refresh_refused = 0
		_refresh_wait = 12 # (checks of five seconds)
	cfg.set_refresh_rate(want)

static func refresh_rates() -> Array:
	var cfg = Rhythia.vr_xr_config
	if cfg != null and cfg.has_method("get_available_refresh_rates"):
		var out := []
		for r in cfg.get_available_refresh_rates():
			out.append(float(r))
		out.sort()
		return out
	return []

static func glow_on() -> bool:
	if Rhythia.vr_glow >= 0:
		return Rhythia.vr_glow == 1
	return not OS.has_feature("quest")

# --- Passthrough (Savia.gd apply_vr_passthrough): what's drawn over your room ------
# With passthrough on, nothing of the game's surroundings is drawn: every
# environment's background is "clear" (see-through on the headset; its real
# background is kept on it and put back when passthrough goes off), and the
# song's background (the "Space" the song scene adds) is hidden. What you play
# with is untouched: the grid, the notes, the cursor, the HUD, your hands.
func _passthrough_env(e: Environment):
	if e == null:
		return
	if Rhythia.vr_passthrough_active:
		if not e.has_meta("pt_bg"):
			e.set_meta("pt_bg", e.background_mode)
		e.background_mode = Environment.BG_CLEAR_COLOR
	elif e.has_meta("pt_bg"):
		e.background_mode = int(e.get_meta("pt_bg"))
		e.remove_meta("pt_bg")

func _passthrough_space(space: Node):
	var show: bool = not Rhythia.vr_passthrough_active
	if space is Spatial:
		space.visible = show
	else:
		for c in space.get_children():
			if c is Spatial:
				c.visible = show

static func _world_envs(n: Node, out: Array):
	if n is WorldEnvironment:
		out.append(n)
	for c in n.get_children():
		_world_envs(c, out)

func apply_passthrough_scene():
	var root: Viewport = get_tree().root
	# (the environment a scene without its own falls back on)
	if root.world != null:
		_passthrough_env(root.world.fallback_environment)
	var envs := []
	_world_envs(root, envs)
	for we in envs:
		_passthrough_env(we.environment)
	var cs = get_tree().current_scene
	var space = cs.get_node_or_null("Space") if cs != null and cs.has_node("Game") else null
	if space != null:
		_passthrough_space(space)
	# the menu's surroundings (vrmenu.gd)
	var menu = Rhythia.vr_menu.get_parent() if is_instance_valid(Rhythia.vr_menu) else null
	if menu != null and menu.has_method("apply_env"):
		menu.apply_env()

func _on_node_added(n: Node):
	if n is WorldEnvironment:
		call_deferred("_tune_env", n) # after its scene has set it up
	elif n.name == "Space" and Rhythia.vr_passthrough_active and n.get_parent() != null and n.get_parent().has_node("Game"):
		_passthrough_space(n) # (a song's background: not drawn over your room)
	elif n is Viewport and n.name.ends_with("VP") and n.get_parent() != null and n.get_parent().name == "HUD":
		# the song HUD's panels are drawn into 2D-only viewports: no 3D pass
		# and no multisampling (4x on each, redrawn as the numbers change)
		n.disable_3d = true
		n.msaa = Viewport.MSAA_DISABLED
	elif n.name == "Game" and n.has_signal("hit") and not n.is_connected("hit", self, "_on_hit"):
		n.connect("hit", self, "_on_hit")
		n.connect("miss", self, "_on_miss")

func _tune_env(we):
	if not is_instance_valid(we) or we.environment == null:
		return
	var e: Environment = we.environment
	# the effects that cost the most per eye; glow only if wanted, and cheaper
	e.ssao_enabled = false
	e.ss_reflections_enabled = false
	e.dof_blur_far_enabled = false
	e.dof_blur_near_enabled = false
	if not glow_on():
		e.glow_enabled = false
	else:
		e.glow_high_quality = false
		e.glow_bicubic_upscale = false
	_passthrough_env(e)
	if Rhythia.vr_passthrough_active and get_tree().root.world != null:
		_passthrough_env(get_tree().root.world.fallback_environment)

# --- Haptics (Settings > VR > Haptics) ----------------------------------------
# A short buzz in the pointing hand on each hit, a stronger one on a miss.
var _rumble_left := 0.0
var _rumble_hand = null

func _on_hit(_col = null):
	_buzz(Rhythia.vr_haptics * 0.6, 0.035)

func _on_miss(_col = null):
	if Rhythia.vr_haptic_miss:
		_buzz(Rhythia.vr_haptics, 0.09)

func _buzz(strength: float, time: float):
	if strength <= 0.0 or Rhythia.fake_vr:
		return
	var hand = left_hand if Rhythia.vr_left_handed else right_hand
	if _rumble_hand != null and _rumble_hand != hand and is_instance_valid(_rumble_hand):
		_rumble_hand.rumble = 0.0
	_rumble_hand = hand
	if "rumble" in hand:
		hand.rumble = clamp(strength, 0.0, 1.0)
	_rumble_left = max(_rumble_left, time)

func _haptics_tick(delta: float):
	if _rumble_left <= 0.0:
		return
	_rumble_left -= delta
	if _rumble_left <= 0.0 and _rumble_hand != null and is_instance_valid(_rumble_hand) and "rumble" in _rumble_hand:
		_rumble_hand.rumble = 0.0

const UNITS_PER_M := 2.0

# The mirror image (left from right): x flipped, triangles turned back around.
static func _mirrored(m: Mesh) -> Mesh:
	var out := ArrayMesh.new()
	for i in range(m.get_surface_count()):
		var a: Array = m.surface_get_arrays(i)
		var v: PoolVector3Array = a[Mesh.ARRAY_VERTEX]
		for k in range(v.size()):
			v[k] = Vector3(-v[k].x, v[k].y, v[k].z)
		a[Mesh.ARRAY_VERTEX] = v
		if a[Mesh.ARRAY_NORMAL] != null:
			var n: PoolVector3Array = a[Mesh.ARRAY_NORMAL]
			for k in range(n.size()):
				n[k] = Vector3(-n[k].x, n[k].y, n[k].z)
			a[Mesh.ARRAY_NORMAL] = n
		a[Mesh.ARRAY_TANGENT] = null
		var idx = a[Mesh.ARRAY_INDEX]
		if idx == null or idx.size() == 0:
			idx = PoolIntArray()
			for k in range(v.size()):
				idx.append(k)
		for k in range(0, idx.size() - 2, 3):
			var t = idx[k + 1]
			idx[k + 1] = idx[k + 2]
			idx[k + 2] = t
		a[Mesh.ARRAY_INDEX] = idx
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		out.surface_set_material(i, m.surface_get_material(i))
	return out
