extends Control

# the hand-written lists the website's roles replace (kept, and shown again,
# when the server can't be reached)
const OLD_LISTS = ["DevTeam", "Label", "ContribTitle", "C5", "C3", "C1", "C2", "C6", "PatronTitle", "T3", "T2", "T1"]

# the website's credits (CreditsWeb.gd): the roles and everyone in them, under
# the logo and the memorial
func _add_web_credits():
	var web = load("res://scripts/ui/menu/CreditsWeb.gd").new()
	web.name = "Web"
	$S/L.add_child(web)
	var after = $S/L.get_node_or_null("InLovingMemory")
	$S/L.move_child(web, after.get_index() + 1 if after != null else 1)
	web.connect("loaded", self, "_on_web_credits")

func _on_web_credits(ok: bool):
	if not ok:
		return
	for n in OLD_LISTS:
		var c = $S/L.get_node_or_null(n)
		if c != null:
			c.visible = false

func _ready():
	_add_web_credits()
	var file:File = File.new()
	
	var p3:Array = []
	var p2:Array = []
	var p1:Array = []
	
	
	if file.open("res://patreon3.txt",File.READ) == OK: # will be FILE_NOT_FOUND if it doesn't exist
		p3 = file.get_as_text().split("\n",false)
		file.close()
	
	if file.open("res://patreon2.txt",File.READ) == OK:
		p2 = file.get_as_text().split("\n",false)
		file.close()
	
	if file.open("res://patreon1.txt",File.READ) == OK:
		p1 = file.get_as_text().split("\n",false)
		file.close()
	
	if p3.size() + p2.size() + p1.size() != 0:
		for n in p3:
			var label:Label = $S/L/T3/Label.duplicate()
			$S/L/T3.call_deferred("add_child",label)
			label.text = n
			label.visible = true
			
		for n in p2:
			var label:Label = $S/L/T2/Label.duplicate()
			$S/L/T2.call_deferred("add_child",label)
			label.text = n
			label.visible = true
			
		for n in p1:
			var label:Label = $S/L/T1/Label.duplicate()
			$S/L/T1.call_deferred("add_child",label)
			label.text = n
			label.visible = true
	
	elif has_node("../../CreditsBtn"): get_node("../../CreditsBtn").visible = false
