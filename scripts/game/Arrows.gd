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
var _cols := [] # per arrow: [fill Color, outline Color] (read once, not every frame)
var _next := 0 # the first arrow not started yet (arrows are in time order)
var _active := [] # [index in arrows, node] of the arrows started and not over yet
var _free := [] # nodes of arrows that are over, to use again
var _last_ms := -1.0e20
var _warm = null # (one arrow drawn see-through at the start: see _ready)
var _warm_frames := 0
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
	for a in arrows:
		var st: Dictionary = a[1]
		_cols.append([CM.color_of(st.color, "ffffffff"), CM.color_of(st.outline, "b4000000")])
	# the first arrow drawn makes its shader; done now, at the start, so the
	# song doesn't stop for it when the first arrow shows
	_warm = _make()
	_set_alpha(_warm, Color(1, 1, 1, 0), Color(0, 0, 0, 0))
	_warm[0].visible = true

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

# a node for an arrow: [Spatial, fill material, outline material, alpha shown]
func _make() -> Array:
	var root := Spatial.new()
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
	root.visible = false
	add_child(root)
	return [root, fm, om, -1.0]

func _take(st: Dictionary) -> Array:
	var n: Array = _free.pop_back() if not _free.empty() else _make()
	var root: Spatial = n[0]
	# (the middle of the grid is (1, -1) in the spawner's space)
	root.translation = Vector3(1.0 + float(st.x) * GRID / 2.0, -1.0 + float(st.y) * GRID / 2.0, float(st.z))
	root.rotation_degrees = Vector3(0, 0, float(st.rot))
	var l: float = GRID * CM.ARROW_LENGTH * float(st.size)
	root.scale = Vector3(l, l, 1.0)
	root.visible = false
	n[3] = -1.0
	return n

func _give_back(n: Array):
	n[0].visible = false
	_free.append(n)

static func _set_alpha(n: Array, c: Color, oc: Color):
	n[1].albedo_color = c
	n[2].albedo_color = oc

func _process(_delta):
	if _warm != null:
		_warm_frames += 1
		if _warm_frames > 3:
			_give_back(_warm)
			_warm = null
	if spawn == null or not is_instance_valid(spawn):
		return
	var ms: float = float(spawn.get("ms"))
	if ms < _last_ms - 1.0:
		# (went back, e.g. a restart in practice: from the first arrow again)
		for e in _active:
			_give_back(e[1])
		_active = []
		_next = 0
	_last_ms = ms
	# only the arrows that have started and aren't over are looked at
	while _next < arrows.size() and float(arrows[_next][0]) <= ms:
		_active.append([_next, null])
		_next += 1
	var i := 0
	while i < _active.size():
		var e: Array = _active[i]
		var a: Array = arrows[e[0]]
		var dur: float = float(a[1].dur)
		if dur > 0.0 and ms - float(a[0]) >= dur:
			if e[1] != null:
				_give_back(e[1])
			_active[i] = _active[_active.size() - 1]
			_active.pop_back()
			continue
		i += 1
		var al: float = CM.arrow_alpha(a, ms)
		if e[1] == null:
			if al <= 0.003:
				continue
			e[1] = _take(a[1])
		var n: Array = e[1]
		if abs(al - float(n[3])) < 0.002:
			continue
		n[3] = al
		n[0].visible = al > 0.003
		var c: Color = _cols[e[0]][0]
		var oc: Color = _cols[e[0]][1]
		_set_alpha(n, Color(c.r, c.g, c.b, c.a * al), Color(oc.r, oc.g, oc.b, oc.a * al))
