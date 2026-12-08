extends Reference

# A map from the map list saved as another map file type (the song screen's
# gear menu > Export as...). The Map Editor's own writers do the work
# (SSQEFormats.gd), so a file made here is the same as one exported from the
# editor: .sspm (Sound Space), .chrm (Chromia, with its lyrics), .rhm
# (Rhythia), .phxm (Rewrite) and .qemz (Sound Space Quantum Editor).

const F = preload("res://scripts/editor/ssqe/SSQEFormats.gd")
const SSQEMap = preload("res://scripts/editor/ssqe/SSQEMap.gd")

# [extension, what the file picker calls it]
const FORMATS := [
	["sspm", "Sound Space map"],
	["chrm", "Chromia map"],
	["rhm", "Rhythia map"],
	["phxm", "Rewrite map"],
	["qemz", "Quantum Editor map"],
]

# the map's notes (and Chromia extras) as the editor holds them
static func ssqe_map(s):
	Rhythia.lock_song_notes(s)
	var src: Array = s.read_notes()
	Rhythia.unlock_song_notes(s)
	if src.empty():
		return "This map has no notes."
	var m = SSQEMap.new()
	for n in src:
		m.notes.add(SSQEMap.note(2.0 - float(n[0]), 2.0 - float(n[1]), int(round(float(n[2])))))
	m.notes.sort()
	m.sound_id = F.fix_id(Globals.s(s.id))
	m.props.songName = Globals.s(s.name)
	m.props.mappers = Globals.s(s.creator)
	m.props.difficulty = load("res://scripts/editor/EditorProject.gd")._diff_name(int(s.difficulty))
	var CM = load("res://scripts/content/ChromiaMap.gd")
	CM.add_to_map(m, CM.read_song(s))
	return m

static func cover_png(s) -> PoolByteArray:
	if not s.has_cover:
		return PoolByteArray()
	var tex = s.cover
	if not (tex is Texture):
		return PoolByteArray()
	var img: Image = tex.get_data()
	return img.save_png_to_buffer() if img != null else PoolByteArray()

# the song, as an mp3 or ogg when there is one (a FLAC song's converted copy)
static func audio(s) -> PoolByteArray:
	var buf = s.get_music_buffer()
	if not (buf is PoolByteArray):
		return PoolByteArray()
	return load("res://scripts/editor/EditorProject.gd").playable(buf)

# [file bytes, suggested file name], or an error to show
static func export_as(s, format: String):
	var m = ssqe_map(s)
	if m is String:
		return m
	var snd := audio(s)
	if snd.empty():
		return "This map's song couldn't be read."
	var cover := cover_png(s)
	var mappers := []
	for x in Globals.s(s.creator).replace(", ", "\n").replace(" & ", "\n").split("\n"):
		if x.strip_edges() != "":
			mappers.append(x.strip_edges())
	var by := PoolStringArray(mappers if not mappers.empty() else ["None"]).join("\n")
	var id := F.fix_id(Globals.s(s.id))
	var name := Globals.s(s.name)
	var meta := {"songId": id, "mapName": name, "mappers": by, "difficulty": m.props.difficulty, "customDifficulty": ""}
	match format:
		"sspm":
			return [F.write_sspm(m, meta, snd, cover), id + ".sspm"]
		"chrm":
			var CM = load("res://scripts/content/ChromiaMap.gd")
			return [F.write_sspm(m, meta, snd, cover, CM.to_text(CM.extras_from_map(m))), id + ".chrm"]
		"rhm":
			meta.duration = float(s.last_ms)
			var entries := [["map", F.write_rhm_map(m, meta)], ["audio", snd]]
			if not cover.empty():
				entries.append(["cover", cover])
			return [F.zip_files(entries), id + ".rhm"]
		"phxm":
			# ("Artist - Title": the part before the first " - " is the artist)
			var artist := ""
			var title := name
			var cut := name.find(" - ")
			if cut > 0:
				artist = name.substr(0, cut).strip_edges()
				title = name.substr(cut + 3).strip_edges()
			var pm := {
				"title": title if title != "" else "Untitled Song", "artist": artist, "mappers": by,
				"difficulty": m.props.difficulty, "customDifficulty": "", "rating": 0.0,
				"artistLink": "", "artistPlatform": "", "duration": float(s.last_ms),
			}
			return [F.write_phxm(m, pm, snd, cover), id + ".phxm"]
		"qemz":
			return [F.write_qemz(m, snd, cover), id + ".qemz"]
	return "Unknown map type: " + format
