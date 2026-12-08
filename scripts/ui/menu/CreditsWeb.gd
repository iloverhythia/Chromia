extends VBoxContainer

# The Credits page's people: a heading per role (its badge and name) and
# everyone in it, in the same look as the game's other pages (Stats, Online).
# The list is part of the game (assets/credits: credits.json, everyone's
# picture and each role's badge, made by docs/credits/update_credits.py), so
# the page is there the moment it is opened, with or without the internet.
# Once shown it asks the server quietly whether anyone was added since
# (/savia-public/api/tagged, the roles given in the website's admin panel);
# a newer list is kept in the user folder and replaces the one on the page.
# PatreonCredits.gd puts it on the page.

signal loaded(ok)

const SITE := "https://chromia.lol"
const BUILT_IN := "res://assets/credits/credits.json"
const SAVED := "user://credits_list.json"
const PICS := "res://assets/credits/avatars/%s.png"
const BADGES := "res://assets/credits/badges/%s.png"
const MAX_W := 1000.0

# the roles, highest first ("tags": a player with that tag is in the role too)
const ROLES := [
	{"title": "Developers", "badge": "Developer", "tags": ["developer", "dev", "lead developer", "lead dev", "website developer", "website dev", "web dev"]},
	{"title": "Admin", "badge": "Admin", "tags": ["admin", "administrator"]},
	{"title": "Moderators", "badge": "Moderator", "tags": ["moderator", "mod"]},
	{"title": "Ranked Team", "badge": "Ranked Team", "tags": ["ranked team", "rst", "ranked savvy team"]},
	{"title": "Supporters", "badge": "Supporter", "tags": []},
	{"title": "Contributors", "badge": "Contributor", "tags": ["contributor"]},
	{"title": "Lead Tester", "badge": "Lead Tester", "tags": ["lead tester"]},
	{"title": "Testers", "badge": "Tester", "tags": ["tester"]},
	{"title": "DJ", "badge": "DJ", "tags": ["dj", "dj role"]},
]
# each person once in the staff roles, highest first; developers left out of
# the tester and contributor lists; the DJ badge isn't listed
const STAFF := ["developer", "admin", "moderator"]
const DEV_FREE := ["contributor", "lead tester", "tester"]
const HIDDEN := ["dj"]

var _os = load("res://scripts/ui/menu/OnlineStyle.gd").new()
var _people := {} # player number -> {name, avatar_url}
var _lists := {} # role (its badge, lower case) -> [player numbers]
var _shown_key := "" # what the page shows now (to tell whether a newer list differs)
var _built := false
var _asked := false

func _ready():
	add_constant_override("separation", 22)
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	connect("visibility_changed", self, "_on_shown")
	if get_parent() is Control:
		get_parent().connect("resized", self, "_fit")
	_fit()
	call_deferred("_on_shown")

func _fit():
	var w: float = get_parent().rect_size.x if get_parent() is Control else MAX_W
	rect_min_size.x = clamp(w - 48.0, 640.0, MAX_W)

# built the first time the page is opened, from the list in the game (or the
# newer one kept from an earlier check); then the server is asked once
func _on_shown():
	if _built or not is_inside_tree():
		return
	var p = get_parent()
	if p == null or not p.is_visible_in_tree():
		return
	_built = true
	var data = _read_file(SAVED)
	if data == null or not _read(data):
		data = _read_file(BUILT_IN)
		if data == null or not _read(data):
			emit_signal("loaded", false)
			_check()
			return
	_shown_key = _key()
	_build()
	emit_signal("loaded", true)
	_check()

static func _read_file(path: String):
	var f := File.new()
	if f.open(path, File.READ) != OK:
		return null
	var parsed := JSON.parse(f.get_as_text())
	f.close()
	if parsed.error != OK or not (parsed.result is Dictionary):
		return null
	return parsed.result

# a quiet look at the server for a newer list (the page never waits for it)
func _check():
	if _asked:
		return
	_asked = true
	var r := HTTPRequest.new()
	r.timeout = 20
	r.use_threads = OS.can_use_threads()
	add_child(r)
	if r.request(SITE + "/savia-public/api/tagged") != OK:
		r.queue_free()
		return
	var res = yield(r, "request_completed")
	r.queue_free()
	if res[0] != HTTPRequest.RESULT_SUCCESS or res[1] != 200:
		return
	var parsed := JSON.parse(res[3].get_string_from_utf8())
	if parsed.error != OK or not (parsed.result is Dictionary) or not _read(parsed.result):
		return
	var f := File.new()
	if f.open(SAVED, File.WRITE) == OK:
		f.store_string(res[3].get_string_from_utf8())
		f.close()
	if _key() == _shown_key:
		return
	_shown_key = _key()
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_build()
	emit_signal("loaded", true)

func _key() -> String:
	var parts := []
	for def in ROLES:
		var names := []
		for n in _lists.get(_role(def), []):
			names.append(n + ":" + String(_people.get(n, {}).get("name", "")))
		parts.append(PoolStringArray(names).join(","))
	return PoolStringArray(parts).join("|")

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

# who is in which role (tags, then the role badges, then the supporters)
func _read(data: Dictionary) -> bool:
	_lists = {}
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
	return not _shown().empty()

func _shown() -> Array:
	var out := []
	for def in ROLES:
		if not _role(def) in HIDDEN and _lists.get(_role(def), []).size() > 0:
			out.append(def)
	return out

# --- the page -------------------------------------------------------------------

func _build():
	var list := _shown()
	var everyone := {}
	for def in list:
		for n in _lists[_role(def)]:
			everyone[n] = true
	# the title and a line under it, like Stats ("Tracking since ...")
	var head := VBoxContainer.new()
	head.add_constant_override("separation", 2)
	add_child(head)
	head.add_child(_os.title("Credits"))
	var count := everyone.size()
	head.add_child(_os.label("Thanks to the %d %s who made Chromia possible." % [count, "person" if count == 1 else "people"], _os.f_regular, _os.DIM))
	for def in list:
		add_child(_section(def))
	var foot: Label = _os.label("Emoji graphics in the game's chat: Twemoji (github.com/jdecked/twemoji), licensed under CC-BY 4.0.", _os.f_small, _os.DIM)
	foot.autowrap = true
	add_child(foot)

func _section(def: Dictionary) -> Control:
	var role := _role(def)
	var people: Array = _lists[role]
	var v := VBoxContainer.new()
	v.add_constant_override("separation", 10)
	# the heading: the role's badge, its name in the menu's heading colour, how many
	var head := HBoxContainer.new()
	head.add_constant_override("separation", 8)
	v.add_child(head)
	var path := BADGES % role.replace(" ", "_")
	if ResourceLoader.exists(path):
		var icon := TextureRect.new()
		icon.texture = load(path)
		icon.expand = true
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.rect_min_size = Vector2(22, 22)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		head.add_child(icon)
	head.add_child(_os.heading(String(def.title)))
	var n_lbl: Label = _os.label(String(people.size()), _os.f_small, _os.DIM)
	n_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(n_lbl)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_constant_override("hseparation", 8)
	grid.add_constant_override("vseparation", 8)
	v.add_child(grid)
	for n in people:
		grid.add_child(_person(n))
	# (a short list still fills its row's width evenly)
	for _i in range((4 - people.size() % 4) % 4):
		var gap := Control.new()
		gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		grid.add_child(gap)
	return v

# a person: a card like the Stats tiles, their picture and name
func _person(n: String) -> Control:
	var who: Dictionary = _people.get(n, {})
	var name := String(who.get("name", "Player " + n))
	var card := PanelContainer.new()
	var normal: StyleBoxFlat = _os.flat(_os.CARD_BG, 4, Color(1, 1, 1, 0.04), 1, 10, 8)
	var hover: StyleBoxFlat = _os.flat(_os.CARD_HOVER, 4, Color(1, 1, 1, 0.08), 1, 10, 8)
	card.add_stylebox_override("panel", normal)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	if not Rhythia.device("vr"):
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card.hint_tooltip = "Open %s's profile on the website" % name
	card.connect("mouse_entered", card, "add_stylebox_override", ["panel", hover])
	card.connect("mouse_exited", card, "add_stylebox_override", ["panel", normal])
	card.connect("gui_input", self, "_on_card_input", [n])
	var h := HBoxContainer.new()
	h.add_constant_override("separation", 10)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(h)
	h.add_child(_picture(n, name))
	var l: Label = _os.fit_label(name, _os.f_bold, _os.TEXT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(l)
	return card

# their picture from the game (already round); someone added since the game
# was built gets theirs from the server, their initial until then
func _picture(n: String, name: String) -> Control:
	var px := 32.0
	var path := PICS % n
	var c: Control
	if ResourceLoader.exists(path):
		var t := TextureRect.new()
		t.texture = load(path)
		t.expand = true
		t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		c = t
	else:
		var url := String(_people.get(n, {}).get("avatar_url", ""))
		if url != "":
			url = load("res://scripts/ui/menu/ProfilePage.gd")._small_png_avatar(url)
		c = _os.avatar(name, url, self) if url != "" else _os.initial(name)
		var sb = c.get_stylebox("panel")
		if sb is StyleBoxFlat:
			sb.set_corner_radius_all(int(ceil(px / 2.0)))
	c.rect_min_size = Vector2(px, px)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

func _on_card_input(ev: InputEvent, n: String):
	if ev is InputEventMouseButton and ev.button_index == BUTTON_LEFT and not ev.pressed:
		if not Rhythia.device("vr"):
			OS.shell_open(SITE + "/profile/" + n)
