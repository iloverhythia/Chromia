extends Node

# Picture frames (FrameDraw.gd), drawn once for everyone who shows the same one.
#
# A moving frame is a few hundred triangles worked out by script each time it
# is drawn. Every picture used to draw its own, about 30 times a second: with
# the Spectate window open and thirty players in it, that was most of each
# frame's time (three times slower here, and the reason the Spectate menu
# lagged in VR). Now each different frame (its look and colours) is drawn into
# a small picture of its own, and the profile pictures that show it just
# paste that picture: thirty players cost what the handful of different
# frames among them cost.
#
# A frame nobody shows any more stops being drawn after a second and is let
# go after half a minute. They move at up to 30 a second (15 on a Quest, in VR
# and on phones), and only one or two of them are drawn again in any one frame
# of the game, so many different frames on screen take turns.

const FD = preload("res://scripts/ui/FrameDraw.gd")
const SIZE := 192 # px, the cached picture (square)
const KEY := "chromia_frame_cache"
const IDLE_MS := 1000
const DROP_MS := 30000

class Painter extends Control:
	const FD2 = preload("res://scripts/ui/FrameDraw.gd")
	var frame := {}
	func _draw():
		var c := rect_size / 2.0
		FD2.draw(self, c, c.x / FD2.REACH, frame)

var _items := {} # key -> {vp, painter, used, drawn}
var _spare := [] # viewports ready to be used
const SPARE_BATCH := 8
const SPARE_KEEP := 24

# On a Quest the frames in a list hold still. Working one frame's picture out
# again is a few thousandths of a second on a computer and several times that
# on a headset, most of one of its frames (a 72 Hz headset has 14 thousandths
# for everything): with the Spectate window open, one of them was worked out
# in every frame of the game, and that, not the window's drawing, was most of
# why the player list lagged in VR. Each is now drawn once and kept.
static func still() -> bool:
	return OS.has_feature("quest") or (OS.get_name() == "Android" and bool(Rhythia.get("vr")))

static func instance(tree: SceneTree) -> Node:
	if Engine.has_meta(KEY) and is_instance_valid(Engine.get_meta(KEY)):
		return Engine.get_meta(KEY)
	var n = load("res://scripts/ui/FrameCache.gd").new()
	n.name = "FrameCache"
	n.pause_mode = Node.PAUSE_MODE_PROCESS
	Engine.set_meta(KEY, n)
	tree.root.call_deferred("add_child", n)
	return n

static func key_of(fr: Dictionary) -> String:
	return "%s|%s|%s" % [String(fr.get("style", "")), fr.get("color", Color()).to_html(), fr.get("color2", Color()).to_html()]

# the picture of this frame (premultiplied: draw it with a CanvasItemMaterial
# set to BLEND_MODE_PREMULT_ALPHA), kept moving while someone asks for it
func texture_for(fr: Dictionary) -> Texture:
	var k := key_of(fr)
	var it = _items.get(k)
	if it == null:
		# (making a viewport waits for the graphics thread, up to a frame of
		# the game: a few are made at once and one let go is used again, so a
		# list scrolled past many different frames doesn't stop at each)
		if _spare.empty():
			for i in SPARE_BATCH:
				var nv := Viewport.new()
				nv.size = Vector2(SIZE, SIZE)
				nv.transparent_bg = true
				nv.usage = Viewport.USAGE_2D
				nv.disable_3d = true
				nv.render_target_v_flip = true
				nv.render_target_clear_mode = Viewport.CLEAR_MODE_ALWAYS
				nv.render_target_update_mode = Viewport.UPDATE_DISABLED
				_spare.append(nv)
		var vp: Viewport = _spare.pop_back()
		vp.render_target_update_mode = Viewport.UPDATE_ONCE
		var p := Painter.new()
		p.frame = fr
		p.rect_size = Vector2(SIZE, SIZE)
		vp.add_child(p)
		add_child(vp)
		var tex := vp.get_texture()
		tex.flags = Texture.FLAG_FILTER
		it = {"vp": vp, "painter": p, "used": OS.get_ticks_msec(), "drawn": 0, "tex": tex, "n": 0}
		_items[k] = it
	it.used = OS.get_ticks_msec()
	return it.tex

# (a picture that shows it says so now and then: FrameView)
# -> false when it was let go (nobody showed it for a while): draw it again
func touch(fr: Dictionary) -> bool:
	var it = _items.get(key_of(fr))
	if it != null:
		it.used = OS.get_ticks_msec()
		return true
	return false

func _process(_delta):
	if _items.empty():
		return
	var now := OS.get_ticks_msec()
	var slow: bool = Rhythia.vr or OS.has_feature("quest") or Rhythia.dev == "mobile"
	var step: int = 66 if slow else 33
	# At most one of them is drawn again in a frame of the game (two on a
	# computer), the one that has waited longest: however many different
	# frames are showing, a frame of the game pays for one. (All of them at
	# once, 30 times a second, was the lag this file is here to end.)
	var left: int = 1 if slow else 2
	var held := still()
	var due := []
	for k in _items.keys():
		var it: Dictionary = _items[k]
		var idle: int = now - int(it.used)
		if idle > DROP_MS:
			it.painter.queue_free()
			remove_child(it.vp)
			it.vp.render_target_update_mode = Viewport.UPDATE_DISABLED
			if _spare.size() < SPARE_KEEP:
				_spare.append(it.vp)
			else:
				it.vp.free()
			_items.erase(k)
			continue
		if idle > IDLE_MS:
			continue # (nobody looking: it stays as it is)
		if held and int(it.n) >= 2:
			continue # (drawn, and once more to be sure it took: it stays as it is)
		if now - int(it.drawn) >= step:
			due.append(it)
	while left > 0 and not due.empty():
		var oldest := 0
		for i in range(1, due.size()):
			if int(due[i].drawn) < int(due[oldest].drawn):
				oldest = i
		var it: Dictionary = due[oldest]
		due.remove(oldest)
		it.drawn = now
		it.n = int(it.n) + 1
		it.painter.update()
		it.vp.render_target_update_mode = Viewport.UPDATE_ONCE
		left -= 1
