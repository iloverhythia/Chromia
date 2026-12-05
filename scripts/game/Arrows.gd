extends Spatial

# A Chromia map's arrows (ChromiaMap.arrows_of) in a song: each shows from its
# time for as long as it stays, fading in and out, at its place on the grid,
# pointing its way, in its size and color with a dark outline. In the grid's
# own space like the lyrics (Lyrics.gd): it turns and moves with the grid, in
# VR too. Only to look at: nothing is judged.

const CM = preload("res://scripts/content/ChromiaMap.gd")
const GRID := 3.04 # (the grid's width, song.tscn's Outer)
const OUTLINE := 0.06 # (of the arrow's length)

var arrows := []
var spawn: Spatial = null
var _nodes := {} # index in arrows -> [Spatial, fill material, outline material]
var _fill_mesh: ArrayMesh
var _out_mesh: ArrayMesh

# added by the note spawner when the song's map has arrows
static func attach(spawn_node: Spatial):
	var song = Rhythia.selected_song
	if song == null or spawn_node == null:
		return
	var list: Array = CM.arrows_of(CM.read_song(song))
	if list.empty():
		return
	var a = load("res://scripts/game/Arrows.gd").new()
	a.name = "Arrows"
	a.arrows = list
	a.spawn = spawn_node
	spawn_node.add_child(a)

func _ready():
	_fill_mesh = _mesh(CM.arrow_shape())
	_out_mesh = _mesh(CM.arrow_outline_shape(OUTLINE))

static func _mesh(pts: PoolVector2Array) -> ArrayMesh:
	var m := ArrayMesh.new()
	var idx: PoolIntArray = Geometry.triangulate_polygon(pts)
	if idx.size() < 3:
		return m
	var verts := PoolVector3Array()
	for p in pts:
		verts.append(Vector3(p.x, p.y, 0.0))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_INDEX] = idx
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

static func _mat(priority: int) -> SpatialMaterial:
	var m := SpatialMaterial.new()
	m.flags_unshaded = true
	m.flags_transparent = true
	m.params_cull_mode = SpatialMaterial.CULL_DISABLED
	m.render_priority = priority
	return m

func _make(st: Dictionary) -> Array:
	var root := Spatial.new()
	# (the middle of the grid is (1, -1) in the spawner's space)
	root.translation = Vector3(1.0 + float(st.x) * GRID / 2.0, -1.0 + float(st.y) * GRID / 2.0, float(st.z))
	root.rotation_degrees = Vector3(0, 0, float(st.rot))
	var l: float = GRID * CM.ARROW_LENGTH * float(st.size)
	root.scale = Vector3(l, l, 1.0)
	var fm := _mat(1)
	var om := _mat(0)
	var outline := MeshInstance.new()
	outline.mesh = _out_mesh
	outline.material_override = om
	outline.translation = Vector3(0, 0, -0.002)
	root.add_child(outline)
	var fill := MeshInstance.new()
	fill.mesh = _fill_mesh
	fill.material_override = fm
	root.add_child(fill)
	add_child(root)
	return [root, fm, om]

func _process(_delta):
	if spawn == null or not is_instance_valid(spawn):
		return
	var ms: float = float(spawn.get("ms"))
	for i in range(arrows.size()):
		var a: Array = arrows[i]
		var al: float = CM.arrow_alpha(a, ms) if float(a[0]) <= ms else 0.0
		var n = _nodes.get(i)
		if al <= 0.003:
			if n != null:
				n[0].visible = false
			continue
		if n == null:
			n = _make(a[1])
			_nodes[i] = n
		n[0].visible = true
		var st: Dictionary = a[1]
		var c: Color = CM.color_of(st.color, "ffffffff")
		var oc: Color = CM.color_of(st.outline, "b4000000")
		n[1].albedo_color = Color(c.r, c.g, c.b, c.a * al)
		n[2].albedo_color = Color(oc.r, oc.g, oc.b, oc.a * al)
