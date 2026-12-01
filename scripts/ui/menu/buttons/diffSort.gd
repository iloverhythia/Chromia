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

# December: one more difficulty, "Christmas" (the Christmas maps, LobbyManager.advent).
# Its button is made here from the Easy one, in red and green, and is only there
# while the Christmas maps are on.
var _xmas: Panel = null
func _christmas():
	var lm = get_node_or_null("/root/LobbyManager")
	var on: bool = lm != null and lm.advent_on()
	if _xmas == null:
		if not on:
			return
		_xmas = $EASY.duplicate()
		_xmas.name = "CHRISTMAS"
		_xmas.self_modulate = Color(0.89, 0.19, 0.25)
		var tex = _xmas.get_node_or_null("TextureRect")
		if tex != null:
			tex.self_modulate = Color(0.09, 0.64, 0.35)
		var lab = _xmas.get_node_or_null("Label")
		if lab != null:
			lab.text = "C"
		add_child(_xmas)
		move_child(_xmas, $NODIF.get_index())
		_xmas.get_node("Select").hint_tooltip = "Christmas: December's maps, a new one every day (the Christmas button has the calendar)"
		_xmas.get_node("Select").connect("pressed", self, "_tg_christmas")
	_xmas.visible = on
	setc(_xmas, bool(G.get("christmas_on")))

func _tg_christmas():
	G.get_node("Press").play()
	G.christmas_on = not G.christmas_on
	G.reload_to_current_page()
	upd()

func tg(d:int):
	G.get_node("Press").play()
	if G.difficulty_filter.has(d):
		G.difficulty_filter.remove(G.difficulty_filter.find(d))
	else: G.difficulty_filter.append(d)
	G.update_search_dfil(G.difficulty_filter)

func _ready():
	$NODIF/Select.connect("pressed",self,"tg",[Globals.DIFF_UNKNOWN])
	$EASY/Select.connect("pressed",self,"tg",[Globals.DIFF_EASY])
	$MEDIUM/Select.connect("pressed",self,"tg",[Globals.DIFF_MEDIUM])
	$HARD/Select.connect("pressed",self,"tg",[Globals.DIFF_HARD])
	$LOGIC/Select.connect("pressed",self,"tg",[Globals.DIFF_LOGIC])
	$AMOGUS/Select.connect("pressed",self,"tg",[Globals.DIFF_AMOGUS])
	G.connect("search_updated",self,"upd")
	var lm = get_node_or_null("/root/LobbyManager")
	if lm != null and lm.has_signal("advent_changed"):
		lm.connect("advent_changed", self, "upd")
	upd()
