extends "res://assets/worlds/roblox/rbx_space.gd"
# Roblox Rhythia space "Rift" (RiftScript): a city torn open by a rift; the big
# neon triangle and the sprites take the note colour on every hit.

func _init():
	slug = "rift"
	calm = true
	look = {"ambient": Color(0.45, 0.52, 0.58), "sun": 0.4, "sky": 0.6}

var _glass: ShaderMaterial = null
var _eye_rest := Vector3()

# (the triangle the city shows in goes with the space)
func space_moved(off: Vector3):
	if _glass != null:
		_glass.set_shader_param("eye", _eye_rest + off)

func space_init():
	_portal_view()
	_set_color(Color8(0, 255, 255), false)

# Roblox only shows the city and its sky through the triangle: around it you
# see the stars. The city is made of Glass that is 5% see-through (which is
# how Roblox hides it there); drawn that way here, its pieces would cover each
# other in the wrong order, so they are drawn solid and only inside the
# triangle, and the sphere of sky around the city becomes a flat backdrop that
# just fills the triangle.
func _portal_view():
	if space_obj == null or space_obj.geo == null:
		return
	var kids = space_obj.geo.get_children()
	if kids.size() < 3:
		return
	kids[0].visible = false  # the clouds painted inside the sphere
	kids[2].visible = false  # the sphere
	# (the two invisible Glass panes beside the triangle, which do that hiding
	# in Roblox, and anything else fully see-through, must stay invisible)
	for k in kids:
		if k is MultiMeshInstance and k.multimesh != null and k.multimesh.color_format != MultiMesh.COLOR_NONE:
			for i in range(k.multimesh.instance_count):
				if k.multimesh.get_instance_color(i).a < 0.02:
					k.multimesh.set_instance_transform(i, Transform(Basis().scaled(Vector3.ZERO), Vector3.ZERO))
	# seen from the player's spot, the triangle (a little inside the frame's
	# outer edge) that the city may show in
	var eye: Vector3 = space_obj.get_cframe().affine_inverse().xform(Vector3(7.5, 3, 0))
	var pts = [Vector3(446.25, 292.0, 63.1), Vector3(446.25, -182.0, 63.1 - 287.0), Vector3(446.25, -182.0, 63.1 + 287.0)]
	var glass = material(0)
	var sh = Shader.new()
	var code: String = _shader("lit", "opaque", "back").code
	code = code.replace("void fragment() {", "uniform vec3 eye;\nuniform vec3 pn0;\nuniform vec3 pn1;\nuniform vec3 pn2;\nvarying vec3 wpos;\nvoid vertex() {\n\twpos = (WORLD_MATRIX * vec4(VERTEX, 1.0)).xyz;\n}\nvoid fragment() {\n\tvec3 fe = wpos - eye;\n\tif (dot(fe, pn0) < 0.0 || dot(fe, pn1) < 0.0 || dot(fe, pn2) < 0.0) { discard; }")
	sh.code = code
	glass.shader = sh
	glass.set_meta("blend", "opaque")
	var gx: Transform = space_obj.geo.global_transform
	var we: Vector3 = gx.xform(eye)
	var mid: Vector3 = gx.xform((pts[0] + pts[1] + pts[2]) / 3.0) - we
	glass.set_shader_param("eye", we)
	_glass = glass
	_eye_rest = we
	for i in range(3):
		var nrm: Vector3 = (gx.xform(pts[i]) - we).cross(gx.xform(pts[(i + 1) % 3]) - we).normalized()
		if nrm.dot(mid) < 0.0:
			nrm = -nrm
		glass.set_shader_param("pn" + str(i), nrm)
	# and a flat backdrop far behind the city that just fills that triangle
	var far_x = -1150.0
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for q in pts:
		var d: Vector3 = q - eye
		st.add_vertex(eye + d * ((far_x - eye.x) / d.x))
	var mi = MeshInstance.new()
	mi.mesh = st.commit()
	var m = SpatialMaterial.new()
	m.flags_unshaded = true
	m.params_cull_mode = SpatialMaterial.CULL_DISABLED
	m.albedo_color = Color8(40, 135, 200)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	space_obj.geo.add_child(mi)

func space_hit(col):
	_set_color(col, true)

func _set_color(c: Color, anim: bool):
	var neon = space_obj.at("Colored/Neon")
	if anim:
		tween(group_obj("spr"), {"Color": c}, 0.275)
		if neon != null:
			tween(neon, {"Color": c}, 0.275)
	else:
		group_color("spr", c)
		if neon != null:
			neon.set_color(c)
