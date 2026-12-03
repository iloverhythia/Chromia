extends Spatial

# Siamese Dungeon: what the hall and the worlds have in common. The place is a
# flat floor with things standing on it. Each of those is a circle with a
# height (solids: [x, z, radius, height]); the edge is a circle (bound_r) or a
# box (bound_box). Walking, enemies and shots are checked against these by
# hand: no physics engine.

var game
var art
var solids := []
var targets := [] # things a shot can hit: they have tpos, trad and shot(damage, point)
var gravity := 1.0
var slip := 0.0
var bound_r := 0.0
var bound_box := Rect2(-10, -10, 20, 20) # (x, z)

func step(_dt: float):
	pass

# a click (or E) along this line: true if it was for something here (a lock,
# the face) and so not a shot
func use_at(_o: Vector3, _d: Vector3) -> bool:
	return false

# what the top of the screen says: {title, line, boss: [name, 0..1] or null}
func hud_info() -> Dictionary:
	return {"title": "", "line": "", "boss": null}

# a line for the bottom of the screen ("" for none)
func prompt() -> String:
	return ""

# how high the floor is under a point (the top of a low rock one stands on)
func floor_under(p: Vector3) -> float:
	var f := 0.0
	for s in solids:
		if s[3] <= p.y + 0.3 and s[3] > f:
			var dx: float = p.x - s[0]
			var dz: float = p.z - s[1]
			if dx * dx + dz * dz < s[2] * s[2]:
				f = s[3]
	return f

# p moved out of everything solid and back inside the edge
func resolve(p: Vector3, r: float) -> Vector3:
	for s in solids:
		if p.y < s[3] - 0.3:
			var dx: float = p.x - s[0]
			var dz: float = p.z - s[1]
			var need: float = s[2] + r
			var d2 := dx * dx + dz * dz
			if d2 < need * need:
				var d := sqrt(d2)
				if d < 0.001:
					dx = 1.0
					dz = 0.0
					d = 1.0
				p.x = s[0] + dx / d * need
				p.z = s[1] + dz / d * need
	if bound_r > 0.0:
		var l := sqrt(p.x * p.x + p.z * p.z)
		if l > bound_r - r:
			var k := (bound_r - r) / l
			p.x *= k
			p.z *= k
	else:
		p.x = clamp(p.x, bound_box.position.x + r, bound_box.end.x - r)
		p.z = clamp(p.z, bound_box.position.y + r, bound_box.end.y - r)
	return p

func free_spot(x: float, z: float, r: float) -> bool:
	for s in solids:
		var dx: float = x - s[0]
		var dz: float = z - s[1]
		var need: float = s[2] + r
		if dx * dx + dz * dz < need * need:
			return false
	return true

static func ray_cyl(o: Vector3, d: Vector3, s: Array) -> float:
	var ox: float = o.x - s[0]
	var oz: float = o.z - s[1]
	var a := d.x * d.x + d.z * d.z
	if a < 0.0000001:
		return -1.0
	var b := ox * d.x + oz * d.z
	var c: float = ox * ox + oz * oz - s[2] * s[2]
	var disc := b * b - a * c
	if disc < 0.0:
		return -1.0
	var t := (-b - sqrt(disc)) / a
	if t < 0.0:
		return -1.0
	var y := o.y + d.y * t
	if y < 0.0 or y > s[3]:
		return -1.0
	return t

static func ray_sphere(o: Vector3, d: Vector3, c: Vector3, r: float) -> float:
	var oc := o - c
	var b := oc.dot(d)
	var cc := oc.dot(oc) - r * r
	var disc := b * b - cc
	if disc < 0.0:
		return -1.0
	var t := -b - sqrt(disc)
	if t < 0.0:
		# (from inside: it is hit at once)
		return 0.0 if cc < 0.0 else -1.0
	return t

# how far a line gets before the floor, the edge or something solid
func ray_world(o: Vector3, d: Vector3, maxd: float) -> float:
	var best := maxd
	if d.y < -0.0001:
		var t := -o.y / d.y
		if t < best:
			best = t
	for s in solids:
		var t2 := ray_cyl(o, d, s)
		if t2 >= 0.0 and t2 < best:
			best = t2
	if bound_r <= 0.0:
		# (the hall's walls)
		if d.x > 0.0001:
			best = min(best, (bound_box.end.x - o.x) / d.x)
		elif d.x < -0.0001:
			best = min(best, (bound_box.position.x - o.x) / d.x)
		if d.z > 0.0001:
			best = min(best, (bound_box.end.y - o.z) / d.z)
		elif d.z < -0.0001:
			best = min(best, (bound_box.position.y - o.z) / d.z)
	return max(best, 0.0)

# a shot: {dist, target (or null), point}
# skip: things the line goes through (a shot that pierces)
func raycast(o: Vector3, d: Vector3, maxd: float, skip: Array = []) -> Dictionary:
	var best := ray_world(o, d, maxd)
	var hit = null
	for tg in targets:
		if not skip.empty() and skip.has(tg):
			continue
		var balls = tg.get("tballs")
		if balls != null and not balls.empty():
			# (something tall: balls up its middle, each [height, radius])
			for b in balls:
				var tb := ray_sphere(o, d, Vector3(tg.pos.x, tg.pos.y + b[0], tg.pos.z), b[1])
				if tb >= 0.0 and tb < best:
					best = tb
					hit = tg
			continue
		var t := ray_sphere(o, d, tg.tpos, tg.trad)
		if t >= 0.0 and t < best:
			best = t
			hit = tg
	return {"dist": best, "target": hit, "point": o + d * best}

# is something solid between two points
func blocked(a: Vector3, b: Vector3) -> bool:
	var d := b - a
	var l := d.length()
	if l < 0.01:
		return false
	d /= l
	for s in solids:
		var t := ray_cyl(a, d, s)
		if t >= 0.0 and t < l:
			return true
	return false

func leaving():
	pass
