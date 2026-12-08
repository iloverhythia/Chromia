extends VBoxContainer

# The Credits page's people, the same as the website's credits page
# (savia_web website/credits.html): a box per role in the role's colour, with
# its badge's drawing, and everyone in it with their picture and name. Nobody
# is listed by hand: the roles are given in the website's admin panel and the
# server tells who has them (/savia-public/api/tagged), so this page and the
# website always agree. PatreonCredits.gd puts it on the page and keeps the
# old hand-written lists for when the server can't be reached.

signal loaded(ok)

const SITE := "https://chromia.lol"
const MAX_W := 1000.0
const RAINBOW := ["#a6ef7b", "#f6c98b", "#f58fb4", "#b98cf6", "#88b6fa"]

# website/assets/roles.js (and the Supporters box credits.html adds above the
# contributors). "tags": a player with that tag is in the role too.
const ROLES := [
	{"title": "Developers", "badge": "Developer", "wide": true, "color": "#989afb", "tags": ["developer", "dev", "lead developer", "lead dev", "website developer", "website dev", "web dev"]},
	{"title": "Admin", "badge": "Admin", "wide": true, "color": "#ba84f2", "tags": ["admin", "administrator"]},
	{"title": "Moderators", "badge": "Moderator", "wide": false, "color": "#d87fe2", "tags": ["moderator", "mod"]},
	{"title": "Ranked Team", "badge": "Ranked Team", "wide": true, "color": "#f99e9c", "tags": ["ranked team", "rst", "ranked savvy team"]},
	{"title": "Supporters", "badge": "Supporter", "wide": true, "color": "#f472b6", "tags": []},
	{"title": "Contributors", "badge": "Contributor", "wide": true, "color": "#f0be86", "tags": ["contributor"]},
	{"title": "Lead Tester", "badge": "Lead Tester", "wide": true, "color": "#dfd87e", "tags": ["lead tester"]},
	{"title": "Testers", "badge": "Tester", "wide": true, "color": "#b3f181", "tags": ["tester"]},
	{"title": "DJ", "badge": "DJ", "wide": false, "color": "#f0686b", "tags": ["dj", "dj role"]},
]
# each person once in the staff roles, highest first; developers left out of
# the tester and contributor lists; the DJ badge isn't listed
const STAFF := ["developer", "admin", "moderator"]
const DEV_FREE := ["contributor", "lead tester", "tester"]
const HIDDEN := ["dj"]

var _os = load("res://scripts/ui/menu/OnlineStyle.gd").new()
var _people := {} # player number -> {name, avatar_url}
var _lists := {} # role (its badge, lower case) -> [player numbers]
var _started := false
var _pics := [] # pictures still to ask for: [holder, name, url]
var _icons # a BadgeRow, only for its badge pictures (downloaded once, then kept)
var _icon_slots := {} # role -> TextureRect
var _t := 0.0

func _ready():
	add_constant_override("separation", 14)
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	set_process(false)
	_icons = load("res://scripts/ui/BadgeRow.gd").new()
	_icons.visible = false
	add_child(_icons)
	connect("visibility_changed", self, "_on_shown")
	if get_parent() is Control:
		get_parent().connect("resized", self, "_fit")
	_fit()
	call_deferred("_on_shown")

func _fit():
	var w: float = get_parent().rect_size.x if get_parent() is Control else MAX_W
	rect_min_size.x = clamp(w - 48.0, 640.0, MAX_W)

# asked for the first time the page is opened
func _on_shown():
	if _started or not is_inside_tree():
		return
	var p = get_parent()
	if p == null or not p.is_visible_in_tree():
		return
	_started = true
	_load()

func _load():
	var r := HTTPRequest.new()
	r.timeout = 20
	r.use_threads = OS.can_use_threads()
	add_child(r)
	if r.request(SITE + "/savia-public/api/tagged") != OK:
		r.queue_free()
		emit_signal("loaded", false)
		return
	var res = yield(r, "request_completed")
	r.queue_free()
	var data = null
	if res[0] == HTTPRequest.RESULT_SUCCESS and res[1] == 200:
		var parsed := JSON.parse(res[3].get_string_from_utf8())
		if parsed.error == OK and parsed.result is Dictionary:
			data = parsed.result
	if data == null or not _read(data):
		emit_signal("loaded", false)
		return
	_build()
	set_process(true)
	emit_signal("loaded", true)
	_load_icons()

static func _num(v) -> String:
	if v == null:
		return ""
	if typeof(v) == TYPE_REAL:
		return String(int(v))
	return String(v)

func _know(e: Dictionary) -> String:
	var n := _num(e.get("number"))
	if n == "":
		return ""
	var p: Dictionary = _people.get(n, {})
	if e.get("name") != null and String(e.get("name")) != "":
		p["name"] = String(e.get("name"))
	if e.get("avatar_url") != null and String(e.get("avatar_url")) != "":
		p["avatar_url"] = String(e.get("avatar_url"))
	_people[n] = p
	return n

func _role(def: Dictionary) -> String:
	return String(def.badge).to_lower()

# who is in which role (credits.html: tags, then the role badges, then the supporters)
func _read(data: Dictionary) -> bool:
	for def in ROLES:
		_lists[_role(def)] = []
	var players = data.get("players")
	if players is Array:
		for pl in players:
			if not (pl is Dictionary):
				continue
			var n := _know(pl)
			var tag := ""
			if pl.get("tag") is Dictionary and pl.tag.get("text") != null:
				tag = String(pl.tag.text).strip_edges().to_lower()
			if n == "" or tag == "":
				continue
			for def in ROLES:
				if tag in def.tags:
					if not n in _lists[_role(def)]:
						_lists[_role(def)].append(n)
					break
	var holders = data.get("role_badges")
	if holders is Array:
		for h in holders:
			if not (h is Dictionary):
				continue
			var n := _know(h)
			if n == "" or not (h.get("roles") is Array):
				continue
			for r in h.roles:
				var key := String(r).to_lower()
				if key == "supporter":
					continue # (below, in their order)
				for def in ROLES:
					if _role(def) == key or String(def.title).to_lower() == key:
						if not n in _lists[_role(def)]:
							_lists[_role(def)].append(n)
						break
	var sup = data.get("supporters")
	if sup is Array:
		for s in sup:
			if s is Dictionary:
				var n := _know(s)
				if n != "" and not n in _lists["supporter"]:
					_lists["supporter"].append(n)
	# each person once in the staff roles; developers not again below
	var seen := {}
	var devs := {}
	for r in STAFF:
		var keep := []
		for n in _lists.get(r, []):
			if seen.has(n):
				continue
			seen[n] = true
			if r == "developer":
				devs[n] = true
			keep.append(n)
		_lists[r] = keep
	for r in DEV_FREE:
		var keep := []
		for n in _lists.get(r, []):
			if not devs.has(n):
				keep.append(n)
		_lists[r] = keep
	for def in ROLES:
		if not _role(def) in HIDDEN and _lists[_role(def)].size() > 0:
			return true
	return false

func _shown() -> Array:
	var out := []
	for def in ROLES:
		if not _role(def) in HIDDEN and _lists[_role(def)].size() > 0:
			out.append(def)
	return out

# --- the page -------------------------------------------------------------------

func _build():
	var list := _shown()
	var everyone := {}
	for def in list:
		for n in _lists[_role(def)]:
			everyone[n] = true
	add_child(_header(everyone.size()))
	# roles stay in order; a one-person box is half as wide, and a half box
	# left alone on its row stretches across (credits.html render())
	var half := []
	for def in list:
		half.append(not def.wide or _lists[_role(def)].size() == 1)
	var row: HBoxContainer = null
	for i in range(list.size()):
		var full: bool
		if not half[i]:
			full = true
			row = null
		elif row != null:
			full = false
		else:
			full = i + 1 >= list.size() or not half[i + 1]
		var box := _section(list[i], full)
		if full:
			add_child(box)
			row = null
		elif row == null:
			row = HBoxContainer.new()
			row.add_constant_override("separation", 14)
			add_child(row)
			row.add_child(box)
		else:
			row.add_child(box)
			row = null
	var foot: Label = _os.label("Emoji graphics in the game's chat: Twemoji (github.com/jdecked/twemoji), licensed under CC-BY 4.0.", _os.f_small, _os.DIM)
	foot.align = Label.ALIGN_CENTER
	foot.autowrap = true
	add_child(foot)

func _panel(pad_h: float, pad_v: float) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_stylebox_override("panel", _os.flat(_os.WINDOW_BG, 8, Color(1, 1, 1, 0.08), 1, pad_h, pad_v))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return p

func _header(count: int) -> Control:
	var p := _panel(24, 26)
	var v := VBoxContainer.new()
	v.add_constant_override("separation", 10)
	p.add_child(v)
	var heart := Heart.new()
	heart.rect_min_size = Vector2(56, 56)
	heart.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(heart)
	var title: Label = _os.title("Credits")
	title.align = Label.ALIGN_CENTER
	v.add_child(title)
	var line := HBoxContainer.new()
	line.add_constant_override("separation", 0)
	line.alignment = BoxContainer.ALIGN_CENTER
	v.add_child(line)
	line.add_child(_os.label("Thanks to ", _os.f_regular, _os.DIM))
	line.add_child(_os.label("%d wonderful %s" % [count, "person" if count == 1 else "people"], _os.f_bold, _os.TEXT))
	line.add_child(_os.label(", ", _os.f_regular, _os.DIM))
	# (the website writes the name in its rainbow)
	var name := "Chromia"
	for i in range(name.length()):
		var at: float = float(i) / float(name.length() - 1) * float(RAINBOW.size() - 1)
		var c: Color = Color(RAINBOW[int(floor(at))]).linear_interpolate(Color(RAINBOW[int(min(floor(at) + 1, RAINBOW.size() - 1))]), at - floor(at))
		line.add_child(_os.label(name.substr(i, 1), _os.f_bold, c))
	line.add_child(_os.label(" was made possible.", _os.f_regular, _os.DIM))
	return p

func _section(def: Dictionary, full: bool) -> Control:
	var col := Color(String(def.color))
	var people: Array = _lists[_role(def)]
	var solo := people.size() == 1
	var p := _panel(18, 16)
	# a thin strip of the role's colour at the left edge, like the website's
	p.connect("draw", self, "_strip", [p, col])
	var v := VBoxContainer.new()
	v.add_constant_override("separation", 14)
	p.add_child(v)
	var head := HBoxContainer.new()
	head.add_constant_override("separation", 12)
	v.add_child(head)
	var tile := PanelContainer.new()
	tile.add_stylebox_override("panel", _os.flat(Color(col.r, col.g, col.b, 0.1), 9, Color(col.r, col.g, col.b, 0.45), 2))
	tile.rect_min_size = Vector2(38, 38)
	tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(tile)
	var cc := CenterContainer.new()
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(cc)
	var icon := TextureRect.new()
	icon.expand = true
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.rect_min_size = Vector2(26, 26)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cc.add_child(icon)
	_icon_slots[_role(def)] = icon
	var names := VBoxContainer.new()
	names.add_constant_override("separation", 0)
	names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(names)
	names.add_child(_os.label(String(def.title), _os.f_head, col))
	names.add_child(_os.label("%d %s" % [people.size(), "person" if solo else "people"], _os.f_small, _os.DIM))
	var grid := GridContainer.new()
	grid.columns = 1 if solo else (2 if not full or people.size() <= 2 else (4 if people.size() == 4 else 3))
	grid.add_constant_override("hseparation", 8)
	grid.add_constant_override("vseparation", 8)
	v.add_child(grid)
	for n in people:
		grid.add_child(_person(n, col, solo))
	return p

func _strip(p: Control, col: Color):
	p.draw_rect(Rect2(0, 18, 3, 38), col)

func _person(n: String, col: Color, big: bool) -> Control:
	var who: Dictionary = _people.get(n, {})
	var name := String(who.get("name", "Player " + n))
	var card := PanelContainer.new()
	var normal: StyleBoxFlat = _os.flat(_os.CARD_BG, 6, Color(1, 1, 1, 0.06), 1, 12 if not big else 14, 9 if not big else 11)
	var hover: StyleBoxFlat = _os.flat(_os.CARD_BG.linear_interpolate(Color(col.r, col.g, col.b, 1), 0.08), 6, Color(col.r, col.g, col.b, 0.45), 1, 12 if not big else 14, 9 if not big else 11)
	card.add_stylebox_override("panel", normal)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.hint_tooltip = "Open %s's profile on the website" % name
	card.connect("mouse_entered", card, "add_stylebox_override", ["panel", hover])
	card.connect("mouse_exited", card, "add_stylebox_override", ["panel", normal])
	card.connect("gui_input", self, "_on_card_input", [n])
	var h := HBoxContainer.new()
	h.add_constant_override("separation", 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(h)
	var px := 44.0 if big else 40.0
	var holder := CenterContainer.new()
	holder.rect_min_size = Vector2(px, px)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(holder)
	var url := String(who.get("avatar_url", ""))
	if url == "":
		holder.add_child(_round(_os.initial(name), px))
	else:
		_pics.append([holder, name, url, px])
	var l: Label = _os.label(name, _os.f_bold, _os.TEXT)
	l.clip_text = true
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(l)
	return card

func _round(c: Control, px: float) -> Control:
	c.rect_min_size = Vector2(px, px)
	var sb = c.get_stylebox("panel")
	if sb is StyleBoxFlat:
		sb.set_corner_radius_all(int(ceil(px / 2.0)))
	return c

# the pictures are asked for a few at a time, in the order they show
func _process(delta):
	_t += delta
	var n := 0
	while not _pics.empty() and _os._waiting.size() < 6 and n < 3:
		var e: Array = _pics.pop_front()
		n += 1
		if not is_instance_valid(e[0]):
			continue
		var url: String = load("res://scripts/ui/menu/ProfilePage.gd")._small_png_avatar(e[2])
		e[0].add_child(_round(_os.avatar(e[1], url, self), e[3]))

func _on_card_input(ev: InputEvent, n: String):
	if ev is InputEventMouseButton and ev.button_index == BUTTON_LEFT and not ev.pressed:
		if not Rhythia.device("vr"):
			OS.shell_open(SITE + "/profile/" + n)

# each role's drawing is its badge's: asked from one of its people's profiles
# (the server draws the website's badges for the game: BadgeRow.gd)
func _load_icons():
	for def in _shown():
		var role := _role(def)
		var slot = _icon_slots.get(role)
		if slot == null or _lists[role].empty():
			continue
		var r := HTTPRequest.new()
		r.timeout = 15
		r.use_threads = OS.can_use_threads()
		add_child(r)
		if r.request(SITE + "/savia-public/api/player/" + String(_lists[role][0]).http_escape()) != OK:
			r.queue_free()
			continue
		var res = yield(r, "request_completed")
		r.queue_free()
		if res[0] != HTTPRequest.RESULT_SUCCESS or res[1] != 200:
			continue
		var parsed := JSON.parse(res[3].get_string_from_utf8())
		if parsed.error != OK or not (parsed.result is Dictionary) or not (parsed.result.get("badge_list") is Array):
			continue
		for b in parsed.result.badge_list:
			if not (b is Dictionary):
				continue
			# (a supporter's badge says which supporter they are: "Supporter #3")
			var bn := String(b.get("name", "")).to_lower()
			if (bn == role or bn.begins_with(role + " #")) and is_instance_valid(slot):
				_icons._icon(String(b.get("icon", "")), slot)
				break

# the website's heart, filled with its rainbow
class Heart extends Control:
	const RAINBOW := ["#a6ef7b", "#f6c98b", "#f58fb4", "#b98cf6", "#88b6fa"]

	func _ready():
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw():
		# the heart's outline from two round tops and a point, in a 24-unit box
		var pts := PoolVector2Array()
		var cols := PoolColorArray()
		var k := rect_size.x / 24.0
		var raw := []
		for i in range(0, 17):
			var a := PI + PI * float(i) / 16.0
			raw.append(Vector2(7.2 + cos(a) * 5.2, 9.2 + sin(a) * 4.9))
		for i in range(0, 17):
			var a := PI + PI * float(i) / 16.0
			raw.append(Vector2(16.8 + cos(a) * 5.2, 9.2 + sin(a) * 4.9))
		raw.append(Vector2(21.6, 11.4))
		raw.append(Vector2(12.0, 21.0))
		raw.append(Vector2(2.4, 11.4))
		for q in raw:
			pts.append(q * k)
			var at: float = clamp((q.x + q.y - 8.0) / 30.0, 0.0, 1.0) * 4.0
			cols.append(Color(RAINBOW[int(floor(at))]).linear_interpolate(Color(RAINBOW[int(min(floor(at) + 1, 4))]), at - floor(at)))
		draw_polygon(pts, cols, PoolVector2Array(), null, null, true)
