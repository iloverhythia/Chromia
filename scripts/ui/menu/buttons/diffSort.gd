extends VBoxContainer

onready var G = get_parent().get_node("MapRegistry/S/VBoxContainer")

func setc(n:Control,v:bool):
	if v: n.modulate = Color(1,1,1,1)
	else: n.modulate = Color(0.5,0.5,0.5,1)

func upd(_1=0,_2=0,_3=0):
	setc($NODIF,G.difficulty_filter.has(Globals.DIFF_UNKNOWN))
	setc($EASY,G.difficulty_filter.has(Globals.DIFF_EASY))
	setc($MEDIUM,G.difficulty_filter.has(Globals.DIFF_MEDIUM))
	setc($HARD,G.difficulty_filter.has(Globals.DIFF_HARD))
	setc($LOGIC,G.difficulty_filter.has(Globals.DIFF_LOGIC))
	setc($AMOGUS,G.difficulty_filter.has(Globals.DIFF_AMOGUS))
	_christmas()

# December: one more difficulty, "Christmas" (the Christmas maps, LobbyManager.advent),
# under the others. Its button is made here from the Easy one, in red and green, and is
# only there while the Christmas maps are on. Pressed, the list shows the 25 Christmas maps
# and nothing else (the days still to come as locked rows); pressed again, all maps.
var _xmas: Panel = null
func _christmas():
	var lm = get_node_or_null("/root/LobbyManager")
	var on: bool = lm != null and lm.advent_shown()
	if _xmas == null:
		if not on:
			return
		_xmas = $EASY.duplicate(DUPLICATE_SCRIPTS | DUPLICATE_GROUPS) # (not Easy's own press with it)
		_xmas.name = "CHRISTMAS"
		_xmas.self_modulate = Color(0.89, 0.19, 0.25)
		var tex = _xmas.get_node_or_null("TextureRect")
		if tex != null:
			tex.self_modulate = Color(0.05, 0.3, 0.17)
		var lab = _xmas.get_node_or_null("Label")
		if lab != null:
			# a little Christmas tree where the other buttons have a letter (drawn: the
			# menu's font has no picture of one)
			lab.text = ""
			lab.connect("draw", self, "_draw_tree", [lab])
			lab.update()
		add_child(_xmas)
		move_child(_xmas, $AMOGUS.get_index() + 1)
		_xmas.get_node("Select").hint_tooltip = "Christmas: December's 25 maps, a new one opens every day. Press to see only them."
		_xmas.get_node("Select").connect("pressed", self, "_tg_christmas")
	_xmas.visible = on
	var only: bool = on and bool(G.get("christmas_view"))
	setc(_xmas, only)
	if only:
		for n in [$NODIF, $EASY, $MEDIUM, $HARD, $LOGIC, $AMOGUS]:
			setc(n, false)

func _draw_tree(on: Control):
	var s: float = min(on.rect_size.x, on.rect_size.y)
	var c: Vector2 = on.rect_size * 0.5 + Vector2(0.5, 1.5)
	var green := Color(0.16, 0.8, 0.42)
	on.draw_rect(Rect2(c + Vector2(-0.06, 0.26) * s, Vector2(0.12, 0.12) * s), Color(0.5, 0.3, 0.16))
	for i in 3:
		var top: float = -0.36 + 0.17 * i
		var half: float = 0.15 + 0.07 * i
		on.draw_colored_polygon(PoolVector2Array([c + Vector2(0, top) * s, c + Vector2(half, top + 0.27) * s, c + Vector2(-half, top + 0.27) * s]), green.darkened(0.12 * i))
	on.draw_circle(c + Vector2(0, -0.37) * s, 0.055 * s, Color(1.0, 0.85, 0.3))
	on.draw_circle(c + Vector2(-0.08, -0.03) * s, 0.035 * s, Color(1.0, 0.3, 0.3))
	on.draw_circle(c + Vector2(0.1, 0.12) * s, 0.035 * s, Color(1.0, 0.85, 0.3))
	on.draw_circle(c + Vector2(-0.12, 0.2) * s, 0.035 * s, Color(0.45, 0.7, 1.0))

func tg(d:int):
	G.get_node("Press").play()
	if G.get("christmas_view"):
		# (back from the Christmas maps to all maps: the button pressed keeps its state)
		G.christmas_view = false
		G.reload_to_current_page()
		upd()
		return
	if G.difficulty_filter.has(d):
		G.difficulty_filter.remove(G.difficulty_filter.find(d))
	else: G.difficulty_filter.append(d)
	G.update_search_dfil(G.difficulty_filter)
	Rhythia.save_settings() # (kept after a restart)

func _tg_christmas():
	G.get_node("Press").play()
	G.christmas_view = not G.christmas_view
	G.cur_map = 0
	G.reload_to_current_page()
	upd()

func _ready():
	$NODIF/Select.connect("pressed",self,"tg",[Globals.DIFF_UNKNOWN])
	$EASY/Select.connect("pressed",self,"tg",[Globals.DIFF_EASY])
	$MEDIUM/Select.connect("pressed",self,"tg",[Globals.DIFF_MEDIUM])
	$HARD/Select.connect("pressed",self,"tg",[Globals.DIFF_HARD])
	$LOGIC/Select.connect("pressed",self,"tg",[Globals.DIFF_LOGIC])
	$AMOGUS/Select.connect("pressed",self,"tg",[Globals.DIFF_AMOGUS])
	# what each letter is, when you rest on it
	var tips := {"NODIF": "Maps with no difficulty set", "EASY": "Easy maps", "MEDIUM": "Medium maps", "HARD": "Hard maps", "LOGIC": "Logic? maps", "AMOGUS": "Tasukete (助) maps: the hardest"}
	for n in tips:
		var sel = get_node_or_null(n + "/Select")
		if sel is Button and sel.hint_tooltip == "":
			sel.hint_tooltip = tips[n] + ". Press to show or hide them in the list."
	G.connect("search_updated",self,"upd")
	var lm = get_node_or_null("/root/LobbyManager")
	if lm != null and lm.has_signal("advent_changed"):
		lm.connect("advent_changed", self, "upd")
	upd()
