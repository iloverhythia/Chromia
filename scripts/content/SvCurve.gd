extends Reference
# A Chromia map's SV (scroll speed, ChromiaMap.gd) added up over time:
# pos(ms) = the speed from the start to ms. A note is (pos(note) - pos(now))
# away instead of (note - now). Made from the SV points
# [[ms, speed, transition_ms, easing_style, easing_direction], ...] (sorted) as
# straight pieces (an eased change in up to 64 of them), so pos is exact
# between them; speed(ms) is the speed at a time.
#
# (Its own script, with no static functions and nothing loaded from inside it:
# as a class inside ChromiaMap.gd, calling its static helpers and the outer
# script's easing crashed the game, "Bad code! (unknown addressing mode)".)

const SSQEMap = preload("res://scripts/editor/ssqe/SSQEMap.gd")

var ts := PoolRealArray() # times of the pieces' starts
var vs := PoolRealArray() # the speed there (straight between one and the next)
var ps := PoolRealArray() # pos there
var empty := true

func _init(points: Array = []):
	if points.empty():
		return
	empty = false
	var t := [-1000000.0]
	var v := [1.0]
	for p in points:
		var at := float(p[0])
		var to := float(p[1])
		var dur := float(p[2]) if p.size() > 2 else 0.0
		var est := int(p[3]) if p.size() > 3 else 0
		var edi := int(p[4]) if p.size() > 4 else 0
		# what's after this point's start is replaced by it
		var now := _speed_in(t, v, at)
		while t.size() > 1 and float(t[t.size() - 1]) >= at:
			t.pop_back()
			v.pop_back()
		t.append(at)
		v.append(now)
		if dur <= 0:
			t.append(at)
			v.append(to)
		else:
			var n := int(clamp(dur / 8.0, 2, 64))
			for k in range(1, n + 1):
				var e: float = SSQEMap.ease_value(0.0, 1.0, float(k) / n, est, edi)
				t.append(at + dur * float(k) / n)
				v.append(now + (to - now) * e)
	var acc := 0.0
	for i in range(t.size()):
		if i > 0:
			var a := float(v[i - 1])
			var b := a if float(t[i]) == float(t[i - 1]) else float(v[i])
			acc += (a + b) * 0.5 * (float(t[i]) - float(t[i - 1]))
		ts.append(float(t[i]))
		vs.append(float(v[i]))
		ps.append(acc)

# the speed at a time while the pieces are being made
func _speed_in(t: Array, v: Array, at: float) -> float:
	var n := t.size()
	if n == 0:
		return 1.0
	if at >= float(t[n - 1]):
		return float(v[n - 1])
	var i := n - 2
	while i >= 0:
		if float(t[i]) <= at:
			var t0 := float(t[i])
			var t1 := float(t[i + 1])
			if t1 <= t0:
				return float(v[i + 1])
			return float(v[i]) + (float(v[i + 1]) - float(v[i])) * (at - t0) / (t1 - t0)
		i -= 1
	return float(v[0])

func _piece(ms: float) -> int:
	var lo := 0
	var hi := ts.size() - 1
	if ms >= ts[hi]:
		return hi
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if ts[mid] <= ms:
			lo = mid
		else:
			hi = mid - 1
	return lo

func speed(ms: float) -> float:
	if empty:
		return 1.0
	var i := _piece(ms)
	if i + 1 >= ts.size() or ts[i + 1] <= ts[i]:
		return vs[i]
	return vs[i] + (vs[i + 1] - vs[i]) * (ms - ts[i]) / (ts[i + 1] - ts[i])

func pos(ms: float) -> float:
	if empty:
		return ms
	if ms < ts[0]:
		return ps[0] + (ms - ts[0])
	var i := _piece(ms)
	return ps[i] + (vs[i] + speed(ms)) * 0.5 * (ms - ts[i])

# the time from from_ms on when pos gets to target (cap_ms: it never does,
# the speed staying 0)
func time_at(target: float, from_ms: float, cap_ms: float) -> float:
	if empty:
		return target
	if pos(cap_ms) < target:
		return cap_ms
	var lo := from_ms
	var hi := cap_ms
	for _i in range(30):
		var mid := (lo + hi) * 0.5
		if pos(mid) < target:
			lo = mid
		else:
			hi = mid
	return hi
