extends Spatial
# A hand from the headset's hand tracking (Meta Quest), drawn as its joints and
# the bones between them. make() builds the OpenXR plugin's OpenXRHand node with
# the joint nodes it moves (named the way it looks for them); this script only
# draws those joints, in two MultiMeshes (a few draw calls per hand, not 50).
# The OpenXRHand node hides itself while that hand isn't tracked.

const FINGERS := ["Thumb", "Index", "Middle", "Ring", "Little"]
const PARTS := ["Metacarpal", "Proximal", "Intermediate", "Distal", "Tip"] # (the thumb has no Intermediate)
const HAND_SCRIPT := "res://addons/godot-openxr/config/OpenXRHand.gdns"
const JOINT_R := 0.016 # game units (8 mm at world scale 2)
const BONE_R := 0.009
const COLOR := Color(0.86, 0.9, 1.0)

var joints := []  # Spatial per joint: the wrist first
var parents := [] # index of each joint's parent joint (-1: the wrist)
var _mm_joints: MultiMesh
var _mm_bones: MultiMesh

# the OpenXRHand node for hand 0 (left) or 1 (right), to put under the ARVROrigin,
# or null where there's no hand tracking (not the Quest build)
static func make(hand: int) -> Spatial:
	if not OS.has_feature("quest") or not ResourceLoader.exists(HAND_SCRIPT):
		return null
	var ns = load(HAND_SCRIPT)
	if ns == null:
		return null
	var root = ns.new()
	if not (root is Spatial):
		return null
	root.name = "TrackedHandLeft" if hand == 0 else "TrackedHandRight"
	root.set("hand", hand)
	root.visible = false
	var wrist := Spatial.new()
	wrist.name = "Wrist"
	root.add_child(wrist)
	var js := [wrist]
	var ps := [-1]
	for f in FINGERS:
		var at: Spatial = wrist
		var at_i := 0
		for p in PARTS:
			if f == "Thumb" and p == "Intermediate":
				continue
			var j := Spatial.new()
			j.name = f + p
			at.add_child(j)
			js.append(j)
			ps.append(at_i)
			at_i = js.size() - 1
			at = j
	var drawer = load("res://vr/TrackedHand.gd").new()
	drawer.name = "Draw"
	drawer.joints = js
	drawer.parents = ps
	root.add_child(drawer)
	return root

func _ready():
	var mat := SpatialMaterial.new()
	mat.flags_unshaded = true
	mat.albedo_color = COLOR
	var s := SphereMesh.new()
	s.radius = JOINT_R
	s.height = JOINT_R * 2.0
	s.radial_segments = 8
	s.rings = 4
	s.material = mat
	var c := CylinderMesh.new()
	c.top_radius = BONE_R
	c.bottom_radius = BONE_R
	c.height = 1.0
	c.radial_segments = 6
	c.rings = 1
	c.material = mat
	_mm_joints = _multi(s, joints.size())
	_mm_bones = _multi(c, joints.size() - 1)

func _multi(mesh: Mesh, count: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = count
	var mi := MultiMeshInstance.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mm

func _process(_d):
	var root = get_parent()
	if root == null or not root.visible:
		return
	var inv := global_transform.affine_inverse()
	var at := []
	for i in joints.size():
		var p: Vector3 = (inv * joints[i].global_transform).origin
		at.append(p)
		_mm_joints.set_instance_transform(i, Transform(Basis(), p))
	var b := 0
	for i in joints.size():
		if parents[i] < 0:
			continue
		_mm_bones.set_instance_transform(b, _bone(at[parents[i]], at[i]))
		b += 1

static func _bone(a: Vector3, e: Vector3) -> Transform:
	var d := e - a
	var l := d.length()
	if l < 0.0001:
		return Transform(Basis().scaled(Vector3(0.0001, 0.0001, 0.0001)), a)
	var y := d / l
	var x := y.cross(Vector3.UP if abs(y.y) < 0.99 else Vector3.RIGHT).normalized()
	var z := x.cross(y)
	return Transform(Basis(x, y * l, z), (a + e) * 0.5)
