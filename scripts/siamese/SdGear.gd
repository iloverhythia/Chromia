extends Reference

# Siamese Dungeon: what is bought in the shop, as things to look at. Guns
# (Siamese.GUNS: the one in your hand, and the one on the shop's stand) and
# avatars (Siamese.AVATARS: what the other players see you as, and what stands
# on the shop's stand). Everything is put together from the few plain shapes
# SdArt has: no model files.

const Siamese = preload("res://scripts/siamese/Siamese.gd")

# --- guns ---------------------------------------------------------------------------

# A gun pointing away from you (-z), its grip down. The end of its barrel is
# kept as the node's "muzzle" (where the flash and the line of a shot start).
static func gun_model(art, G: Dictionary) -> Spatial:
	var root := Spatial.new()
	var one := _one_gun(art, G)
	root.add_child(one)
	var L: Array = G.look
	var muzzle := Vector3(0, 0.024, -(float(L[0]) - 0.06 + float(L[1])))
	if G.get("dual", false):
		# (the second one, in the other hand)
		var two := _one_gun(art, G)
		two.translation = Vector3(-0.3, 0, 0)
		root.add_child(two)
	root.set_meta("muzzle", muzzle)
	return root

static func _one_gun(art, G: Dictionary) -> Spatial:
	var n := Spatial.new()
	var L: Array = G.look
	var bl: float = L[0]
	var brl: float = L[1]
	var bt: float = L[2]
	var nb: int = L[3]
	var body = art.mat(L[7])
	var acc = art.mat(L[8])
	# (Jarv a Punch: its second colour turns to a glowing pink-gold, more each level, and a lit line runs along it)
	var pl := int(G.get("punch", 0))
	if pl > 0:
		var hot: Color = L[8].linear_interpolate(Color("c03aa0") if pl < 6 else Color("b88a2a"), 0.25 + 0.03 * pl)
		acc = art.mat(hot, 0.1 + 0.03 * pl)
	var dark = art.mat(Color("1d1f25"))
	var front: float = -(bl - 0.06)
	# the body, a darker frame under it, the grip, the trigger guard
	n.add_child(art.part("cube", body, Vector3(0, 0.022, front * 0.5 + 0.03), Vector3(0.036 + bt * 0.4, 0.044 + bt * 0.5, bl)))
	n.add_child(art.part("cube", dark, Vector3(0, -0.008, front * 0.5 + 0.035), Vector3(0.032, 0.026, bl * 0.86)))
	n.add_child(art.part("cube", acc, Vector3(0, -0.075, 0.045), Vector3(0.034, 0.12, 0.052), Vector3(0.3, 0, 0)))
	n.add_child(art.part("cube", dark, Vector3(0, -0.04, -0.02), Vector3(0.012, 0.012, 0.07)))
	# the barrels
	for i in nb:
		var off := Vector3(0, 0.024, 0)
		if nb == 2:
			off.x = (i * 2 - 1) * bt * 0.62
		elif nb > 2:
			var a: float = i * TAU / nb
			off += Vector3(cos(a), sin(a), 0) * bt * 1.7
		n.add_child(art.part("cyl", dark if nb < 3 else body, off + Vector3(0, 0, front - brl * 0.5), Vector3(bt * 2.0, brl, bt * 2.0), Vector3(PI * 0.5, 0, 0)))
	if nb > 2:
		n.add_child(art.part("cyl", dark, Vector3(0, 0.024, front - brl * 0.5), Vector3(bt * 1.6, brl * 0.9, bt * 1.6), Vector3(PI * 0.5, 0, 0)))
		n.add_child(art.part("cyl", acc, Vector3(0, 0.024, front - brl * 0.85), Vector3(bt * 6.0, 0.02, bt * 6.0), Vector3(PI * 0.5, 0, 0)))
	if bool(L[4]): # the stock
		n.add_child(art.part("cube", acc, Vector3(0, 0.0, 0.17), Vector3(0.032, 0.06, 0.2), Vector3(-0.12, 0, 0)))
		n.add_child(art.part("cube", acc, Vector3(0, -0.02, 0.27), Vector3(0.034, 0.1, 0.03)))
	match int(L[5]): # what the bullets are in
		1:
			n.add_child(art.part("cube", dark, Vector3(0, -0.07, front * 0.45), Vector3(0.026, 0.11, 0.045), Vector3(-0.15, 0, 0)))
		2:
			n.add_child(art.part("cyl", dark, Vector3(0, -0.03, front * 0.4), Vector3(0.1, 0.05, 0.1), Vector3(0, 0, PI * 0.5)))
	if bool(L[6]): # the scope
		n.add_child(art.part("cyl", dark, Vector3(0, 0.075 + bt * 0.3, front * 0.4), Vector3(0.032, min(bl * 0.55, 0.2), 0.032), Vector3(PI * 0.5, 0, 0)))
		n.add_child(art.part("cyl", art.mat(Color("6ad0ff"), 1.6), Vector3(0, 0.075 + bt * 0.3, front * 0.4 + min(bl * 0.275, 0.1)), Vector3(0.026, 0.004, 0.026), Vector3(PI * 0.5, 0, 0)))
	else:
		n.add_child(art.part("cube", art.mat(Color("ffd23c"), 1.5), Vector3(0, 0.05 + bt * 0.25, front + 0.01), Vector3(0.008, 0.012, 0.01)))
	if G.get("bow", false):
		n.add_child(art.part("cube", acc, Vector3(0, 0.03, front - brl * 0.6), Vector3(0.4, 0.014, 0.022)))
		n.add_child(art.part("cube", art.mat(Color("e9e6df")), Vector3(0, 0.03, front - brl * 0.2), Vector3(0.38, 0.004, 0.004)))
	if G.has("beam"):
		var bc: Color = G.beam
		n.add_child(art.part("cube", art.mat(bc, 2.6), Vector3(0, 0.05 + bt * 0.25, front * 0.5), Vector3(0.012, 0.008, bl * 0.8)))
		n.add_child(art.part("sphere", art.mat(bc, 3.0), Vector3(0, 0.024, front - brl), Vector3.ONE * bt * 2.6))
	if G.get("flame", false):
		n.add_child(art.part("sphere", art.mat(Color("6ab8ff"), 3.0), Vector3(0, -0.012, front - brl + 0.01), Vector3.ONE * 0.022))
		n.add_child(art.part("cyl", acc, Vector3(0, -0.05, 0.1), Vector3(0.07, 0.2, 0.07), Vector3(PI * 0.5, 0, 0)))
	if pl > 0:
		var line = art.mat(Color("ff4ad0") if pl < 6 else Color("ffe27a"), 1.0 + 0.1 * pl)
		for sx in [-1.0, 1.0]:
			n.add_child(art.part("cube", line, Vector3(sx * (0.019 + bt * 0.2), 0.03, front * 0.5 + 0.03), Vector3(0.003, 0.008, bl * 0.9)))
	if G.get("coin", false) and art.coin != null:
		for sx in [-1.0, 1.0]:
			n.add_child(art.part("quad", art.pic_mat(art.coin), Vector3(sx * (0.022 + bt * 0.2), 0.022, front * 0.5 + 0.03), Vector3(0.1, 0.1, 0.1), Vector3(0, sx * PI * 0.5, 0)))
	return n

# --- avatars ------------------------------------------------------------------------

static func _shiny(col: Color, glow: float) -> SpatialMaterial:
	var m := SpatialMaterial.new()
	m.albedo_color = col
	m.roughness = 0.25
	m.metallic = 0.5
	m.emission_enabled = true
	m.emission = col
	m.emission_energy = glow
	return m

# A player as the others see them: stands on y = 0, looks along -z, about 1.9
# tall. Its legs and arms are kept ("legs", "arms": each [left, right], turning
# at the hip and the shoulder) so pose() can walk it.
static func avatar_model(art, A: Dictionary) -> Spatial:
	var root := Spatial.new()
	var body := Spatial.new()
	body.scale = Vector3.ONE * 0.93
	root.add_child(body)
	var suit_c: Color = A.suit
	var trim_c: Color = A.trim
	var suit = _shiny(suit_c, 0.25) if A.get("shine", false) else art.mat(suit_c)
	var suit2 = art.mat(suit_c.darkened(0.14))
	var trim = art.mat(trim_c, 1.4 if A.get("glow", false) else 0.0)
	var dark = art.mat(Color("17181c"))
	var visor = _shiny(A.visor, 0.9 if A.get("glow", false) else 0.3)
	var helmet: bool = String(A.head) == "helmet"
	# legs
	var legs := []
	for sx in [-1.0, 1.0]:
		var hip := Spatial.new()
		hip.translation = Vector3(sx * 0.13, 0.92, 0)
		hip.add_child(art.part("cyl", suit, Vector3(0, -0.4, 0), Vector3(0.21, 0.8, 0.21)))
		hip.add_child(art.part("cyl", trim, Vector3(0, -0.42, 0), Vector3(0.225, 0.05, 0.225)))
		hip.add_child(art.part("cube", suit2, Vector3(0, -0.85, -0.04), Vector3(0.21, 0.15, 0.33)))
		body.add_child(hip)
		legs.append(hip)
	# the body
	body.add_child(art.part("cube", suit, Vector3(0, 1.24, 0), Vector3(0.52, 0.62, 0.32)))
	body.add_child(art.part("cube", suit2, Vector3(0, 0.95, 0), Vector3(0.54, 0.1, 0.34)))
	if A.get("robe", false):
		body.add_child(art.part("cone", suit, Vector3(0, 0.56, 0), Vector3(1.1, 1.1, 1.0)))
		body.add_child(art.part("cube", trim, Vector3(0, 0.98, 0), Vector3(0.56, 0.06, 0.36)))
	if helmet:
		# the box on the chest, the two round plugs under it, the pack on the back
		body.add_child(art.part("cube", art.mat(suit_c.lightened(0.12)), Vector3(0, 1.32, -0.19), Vector3(0.26, 0.2, 0.08)))
		body.add_child(art.part("cube", dark, Vector3(-0.05, 1.27, -0.232), Vector3(0.1, 0.04, 0.01)))
		body.add_child(art.part("cube", suit2, Vector3(0, 1.32, -0.232), Vector3(0.012, 0.19, 0.008)))
		for sx in [-1.0, 1.0]:
			body.add_child(art.part("cyl", dark, Vector3(sx * 0.09, 1.1, -0.165), Vector3(0.09, 0.03, 0.09), Vector3(PI * 0.5, 0, 0)))
		body.add_child(art.part("cube", suit2, Vector3(0, 1.12, -0.17), Vector3(0.36, 0.02, 0.01), Vector3(0, 0, 0.25)))
	if A.get("pack", false):
		body.add_child(art.part("cube", suit, Vector3(0, 1.4, 0.27), Vector3(0.52, 0.8, 0.24)))
		body.add_child(art.part("cube", suit2, Vector3(0, 1.6, 0.395), Vector3(0.4, 0.02, 0.01)))
		body.add_child(art.part("cube", dark, Vector3(-0.27, 1.62, 0.25), Vector3(0.02, 0.07, 0.07)))
	if A.get("cape", false):
		body.add_child(art.part("cube", trim, Vector3(0, 0.98, 0.21), Vector3(0.56, 1.05, 0.03), Vector3(0.12, 0, 0)))
	# arms (the right one holds the gun out)
	var arms := []
	for sx in [-1.0, 1.0]:
		var sh := Spatial.new()
		sh.translation = Vector3(sx * 0.34, 1.47, 0)
		sh.add_child(art.part("sphere", suit, Vector3(), Vector3.ONE * 0.24))
		sh.add_child(art.part("cyl", suit, Vector3(0, -0.3, 0), Vector3(0.175, 0.6, 0.175)))
		sh.add_child(art.part("cyl", trim, Vector3(0, -0.55, 0), Vector3(0.19, 0.05, 0.19)))
		sh.add_child(art.part("sphere", suit2, Vector3(0, -0.66, 0), Vector3(0.19, 0.22, 0.19)))
		if helmet and sx < 0.0:
			# (the flag on the shoulder)
			sh.add_child(art.part("cube", art.mat(Color("c8281e")), Vector3(-0.09, -0.12, 0), Vector3(0.01, 0.08, 0.12)))
			sh.add_child(art.part("cube", art.mat(Color("2a3a8a")), Vector3(-0.092, -0.1, 0.03), Vector3(0.01, 0.04, 0.05)))
		if sx > 0.0:
			sh.add_child(art.part("cube", dark, Vector3(0, -0.72, -0.06), Vector3(0.05, 0.26, 0.08)))
			sh.add_child(art.part("cube", art.mat(Color("9aa0ad")), Vector3(0, -0.86, -0.04), Vector3(0.04, 0.1, 0.05)))
		body.add_child(sh)
		arms.append(sh)
	# the head
	var hy := 1.8
	var top := hy + 0.26
	var head := Spatial.new()
	head.translation = Vector3(0, hy, 0)
	body.add_child(head)
	body.add_child(art.part("cyl", trim if helmet else suit2, Vector3(0, 1.57, 0), Vector3(0.3, 0.07, 0.3)))
	match String(A.head):
		"helmet":
			head.add_child(art.part("ball", suit, Vector3(), Vector3.ONE * 0.52))
			head.add_child(art.part("ball", visor, Vector3(0, 0.0, -0.085), Vector3(0.42, 0.38, 0.4)))
			head.add_child(art.part("cyl", suit2, Vector3(0.27, 0.0, 0), Vector3(0.1, 0.03, 0.1), Vector3(0, 0, PI * 0.5)))
			head.add_child(art.part("cyl", suit2, Vector3(-0.27, 0.0, 0), Vector3(0.1, 0.03, 0.1), Vector3(0, 0, PI * 0.5)))
		"box":
			head.add_child(art.part("cube", suit, Vector3(), Vector3(0.44, 0.38, 0.4)))
			for sx in [-1.0, 1.0]:
				head.add_child(art.part("cube", visor, Vector3(sx * 0.1, 0.03, -0.2), Vector3(0.1, 0.07, 0.03)))
			head.add_child(art.part("cube", dark, Vector3(0, -0.1, -0.2), Vector3(0.2, 0.03, 0.02)))
			head.add_child(art.part("cyl", dark, Vector3(0, 0.27, 0), Vector3(0.02, 0.18, 0.02)))
			head.add_child(art.part("sphere", trim, Vector3(0, 0.38, 0), Vector3.ONE * 0.07))
			top = hy + 0.42
		"alien":
			head.add_child(art.part("ball", suit, Vector3(0, 0.06, 0), Vector3(0.56, 0.62, 0.52)))
			for sx in [-1.0, 1.0]:
				head.add_child(art.part("sphere", visor, Vector3(sx * 0.13, 0.05, -0.2), Vector3(0.17, 0.24, 0.1), Vector3(0, 0, sx * 0.5)))
				head.add_child(art.part("cyl", suit2, Vector3(sx * 0.12, 0.44, 0), Vector3(0.02, 0.2, 0.02), Vector3(0, 0, -sx * 0.3)))
				head.add_child(art.part("sphere", trim, Vector3(sx * 0.15, 0.54, 0), Vector3.ONE * 0.06))
			top = hy + 0.58
		"knight":
			head.add_child(art.part("cyl", suit, Vector3(0, -0.02, 0), Vector3(0.42, 0.36, 0.42)))
			head.add_child(art.part("ball", suit, Vector3(0, 0.14, 0), Vector3(0.42, 0.3, 0.42)))
			head.add_child(art.part("cube", visor, Vector3(0, 0.02, -0.2), Vector3(0.28, 0.05, 0.04)))
			head.add_child(art.part("cube", visor, Vector3(0, -0.07, -0.2), Vector3(0.04, 0.16, 0.04)))
			head.add_child(art.part("prism", trim, Vector3(0, 0.36, 0.04), Vector3(0.05, 0.26, 0.34)))
			top = hy + 0.5
		_:
			if String(A.head).begins_with("pic:"):
				var which := String(A.head).substr(4)
				var tex: Texture = art.face
				if which == "kei":
					tex = art.kei
				elif which == "coin" and art.coin != null:
					tex = art.coin
				var asp: float = float(tex.get_width()) / float(tex.get_height())
				head.add_child(art.part("quad", art.sprite_mat(tex), Vector3(0, 0.08, 0), Vector3(0.72 * asp, 0.72, 1.0)))
				top = hy + 0.46
			else:
				# a plain head (its "visor" colour is the skin)
				var skin = art.mat(A.visor)
				if A.get("band", false):
					head.add_child(art.part("ball", suit, Vector3(), Vector3.ONE * 0.42))
					head.add_child(art.part("cube", skin, Vector3(0, 0.03, -0.17), Vector3(0.26, 0.08, 0.08)))
					head.add_child(art.part("cyl", trim, Vector3(0, 0.1, 0), Vector3(0.43, 0.05, 0.43)))
					head.add_child(art.part("cube", trim, Vector3(0.08, 0.02, 0.26), Vector3(0.04, 0.05, 0.22), Vector3(0.5, 0.2, 0)))
				else:
					head.add_child(art.part("ball", skin, Vector3(), Vector3.ONE * 0.42))
				for sx in [-1.0, 1.0]:
					head.add_child(art.part("sphere", dark if not A.get("glow", false) else art.mat(Color("ffd23c"), 3.0), Vector3(sx * 0.075, 0.03, -0.195), Vector3.ONE * 0.05))
	if A.get("hat", false):
		head.add_child(art.part("disc", suit2, Vector3(0, 0.16, 0), Vector3(0.74, 1.0, 0.74)))
		head.add_child(art.part("cone", suit, Vector3(0, 0.46, 0), Vector3(0.42, 0.6, 0.42), Vector3(0.12, 0, 0)))
		head.add_child(art.part("cyl", trim, Vector3(0, 0.2, 0), Vector3(0.43, 0.06, 0.43)))
		top = hy + 0.78
	if A.get("horns", false):
		for sx in [-1.0, 1.0]:
			head.add_child(art.part("cone", trim, Vector3(sx * 0.17, 0.24, 0), Vector3(0.1, 0.3, 0.1), Vector3(0, 0, -sx * 0.5)))
		top = hy + 0.42
	if A.get("crown", false):
		head.add_child(art.part("cyl", _shiny(Color("ffd23c"), 0.8), Vector3(0, 0.5, 0), Vector3(0.34, 0.1, 0.34)))
		for i in 5:
			var a: float = i * TAU / 5.0
			head.add_child(art.part("cone", _shiny(Color("ffd23c"), 0.8), Vector3(cos(a) * 0.15, 0.6, sin(a) * 0.15), Vector3(0.07, 0.14, 0.07)))
		top = hy + 0.7
	if A.get("halo", false):
		top += 0.14
		head.add_child(art.part("cyl", art.mat(Color("ffe27a"), 2.5), Vector3(0, top - hy, 0), Vector3(0.44, 0.025, 0.44)))
		head.add_child(art.part("cyl", suit if not helmet else dark, Vector3(0, top - hy, 0), Vector3(0.34, 0.03, 0.34)))
	if A.has("wings") and art.wing != null:
		var wm: SpatialMaterial = art.pic_mat(art.wing).duplicate()
		wm.albedo_color = A.wings
		for sx in [-1.0, 1.0]:
			body.add_child(art.part("quad", wm, Vector3(sx * 0.62, 1.5, 0.22), Vector3(sx * 1.15, 1.15, 1.0), Vector3(0, -sx * 0.35, 0)))
	root.set_meta("legs", legs)
	root.set_meta("arms", arms)
	root.set_meta("head", head)
	root.set_meta("top", top * 0.93)
	pose(root, 0.0, 0.0, 0.0)
	return root

# walk: 0 standing .. 1 walking, t: the time, pitch: where it aims (up is more)
static func pose(root: Spatial, t: float, walk: float, pitch: float):
	var legs: Array = root.get_meta("legs")
	var arms: Array = root.get_meta("arms")
	var s := sin(t * 9.0) * 0.6 * walk
	legs[0].rotation.x = s
	legs[1].rotation.x = -s
	arms[0].rotation = Vector3(-s * 0.8, 0, -0.12)
	arms[1].rotation = Vector3(1.45 + clamp(pitch, -1.2, 1.2), 0, 0.08)
	var head: Spatial = root.get_meta("head")
	head.rotation.x = clamp(pitch, -0.6, 0.6)
