extends Control

# Seasonal themes (Settings > Replays & Misc > Seasonal Themes, on by default),
# by your computer's clock. menu2.gd adds this; it removes itself when the
# season is over (or the setting is turned off).
#   Halloween (31 October): the Wave Menu turns orange / purple / green
#     (WaveMenuBG.gd) and bats and embers drift over the menu.
#   Christmas (all of December): the menu's background becomes a winter night
#     (ChristmasScene.gd: northern lights over snowy mountains and a frozen
#     lake, a cabin, a decorated tree, a snowman, Santa's sleigh); snow falls
#     over the menu, near and far, and a string of lights twinkles along the
#     top. The lights and the northern lights pulse with the menu's music.
# To see one on another day, start the game with --season=christmas (or
# --season=halloween).

const ORANGE := Color(1.0, 0.55, 0.12)
const BAT := Color(0.05, 0.02, 0.07, 0.9)
const BATS := 7
const EMBERS := 36
const FLAKES := 120
const BULBS := [Color(1.0, 0.22, 0.22), Color(0.25, 0.9, 0.35), Color(1.0, 0.8, 0.25), Color(0.35, 0.6, 1.0), Color(1.0, 0.45, 0.85)]

# the music's pulse, 0..1 (the Christmas menu listens to the Music bus: the lights and the
# northern lights brighten with it). Kept here so the background's shader can read it.
const _BEAT := [0.0]
static func get_beat() -> float:
	return _BEAT[0]

# Two small white pictures everything round and glowing is drawn with (snow, lamps, light):
# "soft" fades from its middle, "disc" is a plain dot with a smooth edge. Drawing a picture
# many times costs the graphics card one job; drawing as many circles costs one each.
const _TEX := {}
static func dot_texture(kind: String) -> Texture:
	if _TEX.has(kind):
		return _TEX[kind]
	var n := 64
	var img := Image.new()
	img.create(n, n, false, Image.FORMAT_RGBA8)
	img.lock()
	for y in range(n):
		for x in range(n):
			var d := Vector2(x + 0.5 - n * 0.5, y + 0.5 - n * 0.5).length() / (n * 0.5)
			var a: float = pow(clamp(1.0 - d, 0.0, 1.0), 2.0) if kind == "soft" else clamp((1.0 - d) * n * 0.25, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	img.unlock()
	var tex := ImageTexture.new()
	tex.create_from_image(img, Texture.FLAG_FILTER)
	_TEX[kind] = tex
	return tex

# Is it Christmas time? A released game goes by the calendar (December), and by the server
# once it has opened the first Christmas map (10 PM Central on 30 November). A TEST build goes
# only by what the test server says (savia_web advent.js: its pretend switch, or the real
# date when that is off), never by this computer's clock: with pretending off, nothing
# Christmas shows. What the server said last is remembered, so the menu doesn't change a
# moment after it opens.
const _SERVER := [-2] # -2: not looked up yet, -1: never told, 0: no, 1: yes
const _SERVER_FILE := "user://christmas_server.txt"
const _LIVE := [false] # (the server has said so since the game started)
static func _test_build() -> bool:
	return String(load("res://scripts/BuildChannel.gd").CHANNEL) == "test"

static func _server() -> int:
	if _SERVER[0] == -2:
		_SERVER[0] = -1
		var f := File.new()
		if f.open(_SERVER_FILE, File.READ) == OK:
			var t := f.get_as_text().strip_edges()
			f.close()
			if t == "0" or t == "1":
				_SERVER[0] = int(t)
	return _SERVER[0]

# LobbyManager, when the server says whether the Christmas maps are on -> whether that
# changed anything here
static func set_server(on: bool) -> bool:
	var v := 1 if on else 0
	var before := christmas_time()
	_LIVE[0] = true
	if _server() != v:
		_SERVER[0] = v
		var f := File.new()
		if f.open(_SERVER_FILE, File.WRITE) == OK:
			f.store_string(String(v))
			f.close()
	return christmas_time() != before

static func christmas_time() -> bool:
	if _test_build():
		return _server() == 1
	# (a released game: December by its own clock, and already from the evening before, when
	# the server opens the first Christmas map at 10 PM Central)
	return int(OS.get_date().month) == 12 or (_LIVE[0] and _SERVER[0] == 1)

# the festive menu song plays (MenuMusic.gd). This one doesn't ask the Seasonal Themes
# setting: the song has its own switch, the menu music's.
static func festive() -> bool:
	return christmas_time()

# "halloween", "christmas" or ""
static func season() -> String:
	if not Rhythia.get("seasonal_themes"):
		return ""
	# (a phone whose last start ended while the menu was opening: MenuGuard.gd)
	if load("res://scripts/MenuGuard.gd").level() >= 1:
		return ""
	for a in OS.get_cmdline_args():
		if String(a).begins_with("--season="):
			return String(a).trim_prefix("--season=").to_lower()
	var d := OS.get_date()
	if int(d.month) == 10 and int(d.day) == 31:
		return "halloween"
	if christmas_time():
		return "christmas"
	# (test builds: from 28 November)
	if int(d.month) == 11 and int(d.day) >= 28 and load("res://scripts/BuildChannel.gd").CHANNEL == "test":
		return "christmas"
	return ""

static func halloween() -> bool:
	return season() == "halloween"

static func christmas() -> bool:
	return season() == "christmas"

static func install(menu: Node):
	if menu == null or menu.has_node("Seasonal") or not (halloween() or christmas()):
		return
	var s = load("res://scripts/ui/menu/Seasonal.gd").new()
	s.name = "Seasonal"
	menu.add_child(s)
	if christmas() and not menu.has_node("ChristmasScene"):
		# the scenery: just in front of the background, behind everything else
		var scene = load("res://scripts/ui/menu/ChristmasScene.gd").new()
		scene.name = "ChristmasScene"
		menu.add_child(scene)
		var bg = menu.get_node_or_null("WaveBG")
		menu.move_child(scene, bg.get_index() + 1 if bg != null else 0)

var _season := ""
var _bats := []    # [pos, velocity, size, flap phase]
var _embers := []  # [pos, speed, size, sway phase, life]
var _flakes := []  # [pos, fall speed, size, sway phase, how near (0 far off, 1, 2 right in front)]
var _soft: Texture
var _disc: Texture
var _t := 0.0
var _rng := RandomNumberGenerator.new()
# listening to the menu's music (Christmas)
var _spectrum: AudioEffectSpectrumAnalyzer = null
var _spectrum_now = null
var _loudness := 0.0
var _listen_check := 0.0

func _ready():
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_preset(PRESET_WIDE)
	_rng.randomize()
	_season = season()
	if _season == "halloween":
		for i in range(BATS):
			_bats.append(_new_bat(true))
		for i in range(EMBERS):
			_embers.append(_new_ember(true))
	else:
		for i in range(FLAKES):
			_flakes.append(_new_flake(true))
		_listen()
	Rhythia.connect("wave_menu_changed", self, "_on_setting")

func _on_setting(_v = null):
	if season() != _season:
		queue_free()

# The music's pulse: a listener on the Music bus for as long as this menu is up (taken off
# again in _exit_tree). It only measures; the sound is not changed.
func _listen():
	var bus := AudioServer.get_bus_index("Music")
	if bus < 0 or Rhythia.vr:
		return
	if _spectrum == null:
		_spectrum = AudioEffectSpectrumAnalyzer.new()
		_spectrum.buffer_length = 0.1
		_spectrum.fft_size = AudioEffectSpectrumAnalyzer.FFT_SIZE_512
	# (the menu sets its sound buses up again as it opens, which drops the listener: _hear looks
	# every couple of seconds and comes back here when it is gone)
	for i in range(AudioServer.get_bus_effect_count(bus)):
		if AudioServer.get_bus_effect(bus, i) == _spectrum:
			_spectrum_now = AudioServer.get_bus_effect_instance(bus, i)
			return
	AudioServer.add_bus_effect(bus, _spectrum)
	_spectrum_now = AudioServer.get_bus_effect_instance(bus, AudioServer.get_bus_effect_count(bus) - 1)

func _exit_tree():
	_BEAT[0] = 0.0
	if _spectrum == null:
		return
	var bus := AudioServer.get_bus_index("Music")
	if bus >= 0:
		for i in range(AudioServer.get_bus_effect_count(bus)):
			if AudioServer.get_bus_effect(bus, i) == _spectrum:
				AudioServer.remove_bus_effect(bus, i)
				break
	_spectrum = null
	_spectrum_now = null

# the bass against its own recent level: a kick stands out, a steady hum doesn't
func _hear(delta: float):
	if _spectrum == null:
		return
	_listen_check += delta
	if _listen_check > 2.0:
		_listen_check = 0.0
		_listen()
	if _spectrum_now == null:
		return
	var m: Vector2 = _spectrum_now.get_magnitude_for_frequency_range(30.0, 180.0)
	var e: float = clamp((linear2db(max(m.x, m.y) + 0.00001) + 60.0) / 50.0, 0.0, 1.0)
	_loudness = lerp(_loudness, e, min(1.0, delta * 1.5))
	var pulse: float = clamp((e - _loudness) * 4.5 + e * 0.2, 0.0, 1.0)
	_BEAT[0] = max(pulse, _BEAT[0] - delta * 2.5)

func _new_flake(anywhere: bool) -> Array:
	var sz: Vector2 = get_viewport_rect().size
	var y: float = _rng.randf_range(-20, sz.y) if anywhere else -20.0
	# most are far off, small and slow; a few drift right past, big and out of focus
	var pick := _rng.randf()
	var near := 0 if pick < 0.6 else (1 if pick < 0.9 else 2)
	var s: float = _rng.randf_range(1.2, 2.2) if near == 0 else (_rng.randf_range(2.6, 4.4) if near == 1 else _rng.randf_range(9.0, 17.0))
	var fall: float = _rng.randf_range(22, 36) + [8.0, 34.0, 90.0][near]
	return [Vector2(_rng.randf_range(-30, sz.x + 30), y), fall, s, _rng.randf() * TAU, near]

func _new_bat(anywhere: bool) -> Array:
	var sz: Vector2 = get_viewport_rect().size
	var dir := 1.0 if _rng.randf() < 0.5 else -1.0
	var x: float = _rng.randf_range(0, sz.x) if anywhere else (-60.0 if dir > 0 else sz.x + 60.0)
	var y: float = _rng.randf_range(sz.y * 0.05, sz.y * 0.55)
	var v := Vector2(dir * _rng.randf_range(40, 95), _rng.randf_range(-8, 8))
	return [Vector2(x, y), v, _rng.randf_range(9, 20), _rng.randf() * TAU]

func _new_ember(anywhere: bool) -> Array:
	var sz: Vector2 = get_viewport_rect().size
	var y: float = _rng.randf_range(sz.y * 0.4, sz.y) if anywhere else sz.y + 8.0
	return [Vector2(_rng.randf_range(0, sz.x), y), _rng.randf_range(14, 40), _rng.randf_range(1.2, 3.2), _rng.randf() * TAU, 0.0]

func _process(delta):
	if not is_visible_in_tree():
		return
	_t += delta
	_hear(delta)
	var sz: Vector2 = get_viewport_rect().size
	for i in range(_bats.size()):
		var b: Array = _bats[i]
		b[0] += b[1] * delta + Vector2(0, sin(_t * 1.7 + b[3]) * 10.0 * delta)
		b[3] += delta * 9.0
		if b[0].x < -80 or b[0].x > sz.x + 80:
			_bats[i] = _new_bat(false)
	for i in range(_embers.size()):
		var e: Array = _embers[i]
		e[4] += delta
		e[0] += Vector2(sin(_t * 0.8 + e[3]) * 8.0, -e[1]) * delta
		if e[0].y < sz.y * 0.25:
			_embers[i] = _new_ember(false)
	if not _flakes.empty():
		# the wind comes and goes; the pointer pushes the snow near it aside
		var gust: float = 10.0 + 22.0 * sin(_t * 0.23) + 14.0 * sin(_t * 0.071 + 1.0)
		var pointer: Vector2 = get_viewport().get_mouse_position()
		var push: bool = not Rhythia.vr
		for i in range(_flakes.size()):
			var f: Array = _flakes[i]
			var depth: float = 0.5 + 0.5 * f[4]
			f[0] += Vector2(sin(_t * 0.6 + f[3]) * 14.0 + gust * depth, f[1]) * delta
			f[3] += delta * 0.4
			if push:
				var away: Vector2 = f[0] - pointer
				var far: float = away.length()
				if far < 90.0 and far > 0.5:
					f[0] += away / far * (1.0 - far / 90.0) * 260.0 * delta
			if f[0].y > sz.y + 24 or f[0].x > sz.x + 60 or f[0].x < -60:
				_flakes[i] = _new_flake(false)
				if f[0].y <= sz.y + 24:
					# (blown off one side: it comes back in from the other)
					_flakes[i][0] = Vector2(-40.0 if f[0].x > 0 else sz.x + 40.0, _rng.randf_range(0, sz.y))
	update()

func _draw():
	if _season == "christmas":
		_draw_christmas()
		return
	var sz: Vector2 = get_viewport_rect().size
	for e in _embers:
		# fade in at the bottom, out as they rise
		var a: float = clamp(e[4] * 0.8, 0.0, 1.0) * clamp((e[0].y - sz.y * 0.25) / (sz.y * 0.4), 0.0, 1.0)
		draw_circle(e[0], e[2] * 2.4, Color(ORANGE.r, ORANGE.g * 0.8, ORANGE.b, 0.08 * a))
		draw_circle(e[0], e[2], Color(1.0, 0.7, 0.3, 0.55 * a))
	for b in _bats:
		_draw_bat(b[0], b[2], sin(b[3]), b[1].x < 0)

# a bat: body and two wings with scalloped edges, flapping (f -1..1)
func _draw_bat(p: Vector2, s: float, f: float, left: bool):
	var lift := f * 0.55
	for side in [-1.0, 1.0]:
		var pts := PoolVector2Array()
		pts.append(p + Vector2(side * 0.15, -0.1) * s)
		pts.append(p + Vector2(side * 0.9, -0.55 - lift) * s)
		pts.append(p + Vector2(side * 1.6, -0.25 - lift * 1.4) * s)
		pts.append(p + Vector2(side * 1.25, 0.15 - lift * 0.8) * s)
		pts.append(p + Vector2(side * 0.95, 0.0 - lift * 0.5) * s)
		pts.append(p + Vector2(side * 0.7, 0.3 - lift * 0.4) * s)
		pts.append(p + Vector2(side * 0.45, 0.1 - lift * 0.2) * s)
		pts.append(p + Vector2(side * 0.15, 0.3) * s)
		if side < 0:
			pts.invert()
		draw_colored_polygon(pts, BAT)
	draw_circle(p + Vector2(0, 0.05) * s, 0.28 * s, BAT)
	draw_circle(p + Vector2(0, -0.28) * s, 0.2 * s, BAT)
	# ears
	draw_colored_polygon(PoolVector2Array([p + Vector2(-0.18, -0.35) * s, p + Vector2(-0.12, -0.62) * s, p + Vector2(-0.02, -0.4) * s]), BAT)
	draw_colored_polygon(PoolVector2Array([p + Vector2(0.18, -0.35) * s, p + Vector2(0.12, -0.62) * s, p + Vector2(0.02, -0.4) * s]), BAT)
	# eyes, orange
	var eye := 0.05 * s
	draw_circle(p + Vector2(-0.08 if not left else -0.1, -0.3) * s, max(1.0, eye), ORANGE)
	draw_circle(p + Vector2(0.08 if not left else 0.06, -0.3) * s, max(1.0, eye), ORANGE)

# --- Christmas -------------------------------------------------------------------
func _draw_christmas():
	var sz: Vector2 = get_viewport_rect().size
	if _soft == null:
		_soft = dot_texture("soft")
		_disc = dot_texture("disc")
	# far snow first (small, sharp), then the nearer (soft), then the few right in front
	for f in _flakes:
		if f[4] == 0:
			draw_texture_rect(_disc, Rect2(f[0] - Vector2(f[2], f[2]), Vector2(f[2], f[2]) * 2.0), false, Color(1, 1, 1, 0.6))
	for f in _flakes:
		if f[4] != 0:
			var r: float = f[2] * 1.7
			draw_texture_rect(_soft, Rect2(f[0] - Vector2(r, r), Vector2(r, r) * 2.0), false, Color(1, 1, 1, 0.95 if f[4] == 1 else 0.3))
	_draw_lights(sz)

# a string of lights along the top: the wire sags between hooks, each bulb
# twinkles on its own and brightens with the music
func _draw_lights(sz: Vector2):
	var spacing := 54.0
	var hooks := int(ceil(sz.x / (spacing * 4))) + 1
	var span: float = sz.x / float(hooks - 1) if hooks > 1 else sz.x
	var sag := 16.0
	var top := 6.0
	var wire := PoolVector2Array()
	var steps := int(sz.x / 8.0) + 1
	for i in range(steps + 1):
		var x := float(i) / steps * sz.x
		var u := fmod(x, span) / span
		wire.append(Vector2(x, top + sag * 4.0 * u * (1.0 - u)))
	draw_polyline(wire, Color(0.08, 0.16, 0.08, 0.95), 2.0, true)
	var n := int(sz.x / spacing) + 1
	var at := []
	var tw := []
	for i in range(n):
		var x := (i + 0.5) * spacing
		if x > sz.x:
			break
		var u := fmod(x, span) / span
		at.append(Vector2(x, top + sag * 4.0 * u * (1.0 - u)))
		tw.append(clamp(0.55 + 0.45 * sin(_t * (1.3 + fmod(i * 0.37, 1.1)) + i * 1.9) + _BEAT[0] * 0.6, 0.0, 1.0))
	# (all the glows, then all the sockets, then all the bulbs: each kind is one job for the card)
	for i in range(at.size()):
		var c: Color = BULBS[i % BULBS.size()]
		var r: float = 17.0 + 5.0 * _BEAT[0]
		draw_texture_rect(_soft, Rect2(at[i] + Vector2(-r, 9.0 - r), Vector2(r, r) * 2.0), false, Color(c.r, c.g, c.b, 0.6 * tw[i]))
	for i in range(at.size()):
		draw_rect(Rect2(at[i] + Vector2(-2.5, 1), Vector2(5, 4)), Color(0.15, 0.2, 0.15))
	for i in range(at.size()):
		var c: Color = BULBS[i % BULBS.size()]
		draw_texture_rect(_disc, Rect2(at[i] + Vector2(-4.2, 3.5), Vector2(8.4, 11.5)), false, c.darkened(0.5 * (1.0 - tw[i])).lightened(0.25 * tw[i]))
		draw_texture_rect(_disc, Rect2(at[i] + Vector2(-2.6, 5.2), Vector2(2.6, 3.4)), false, Color(1, 1, 1, 0.6 * tw[i]))
