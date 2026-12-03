extends Button

func _pressed():
	if not OS.has_feature("Android"):
		OS.shell_open(ProjectSettings.globalize_path(Globals.p("user://")))

func _add_move_button():
	load("res://scripts/StorageMoveUI.gd").add_next_to(self)
	# Windows: .chrm files with Chromia's icon, opened by Chromia (FileTypes.gd)
	var FT = load("res://scripts/FileTypes.gd")
	if FT != null and FT.available() and get_parent() != null:
		var b := Button.new()
		b.name = "ChrmFiles"
		b.theme = theme
		b.text = "Use Chromia for .chrm files"
		b.hint_tooltip = "Gives .chrm maps Chromia's icon in File Explorer and opens them in Chromia when you double-click one.\nWindows asks before it adds this (only for your account)."
		b.rect_min_size = Vector2(230, 0)
		b.connect("pressed", self, "_on_chrm_files")
		get_parent().add_child(b)
		get_parent().move_child(b, get_index() + 1)

func _on_chrm_files():
	var err: String = load("res://scripts/FileTypes.gd").register_chrm()
	if err != "":
		Globals.notify(Globals.NOTIFY_WARN, err, ".chrm files")
	else:
		Globals.notify(Globals.NOTIFY_INFO, "Press Yes in the Windows box that opens. The icon shows once File Explorer refreshes (or after signing out and in).", ".chrm files", 10)

func _ready():
	# (computers: Move maps & replays next to it, StorageMoveUI.gd)
	call_deferred("_add_move_button")
	if OS.has_feature("Android"):
		disabled = true
		text = "User folder location: " + Globals.p("user://")
