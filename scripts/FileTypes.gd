extends Reference
# Windows: .chrm files (Chromia maps, ChromiaMap.gd) shown with their own
# icon in File Explorer, and opened in Chromia by a double click.
#
# Settings' top row (next to Open User Folder) has the button. Windows keeps
# which icon and program a kind of file has in the registry; the game runs
# no hidden programs to change it (antivirus took reg.exe / PowerShell from a
# game as a threat). Instead it writes the icon (chrm.ico, made from
# CHRM_ICON) and a .reg file in the user folder (filetypes/) and opens the
# .reg: Windows asks you whether to add it, and it goes only to your own
# account (HKEY_CURRENT_USER, no administrator needed).
#
# A .chrm opened that way starts Chromia with the file's path; the menu loads
# it like a dropped map (open_from_command_line, from RunMapButton).

const CHRM_ICON := "res://assets/images/branding/chrm_file.png"
const DIR := "user://filetypes"
const PROG_ID := "Chromia.Map"
const ICON_SIZES := [256, 64, 48, 32, 24, 16]

static func available() -> bool:
	return OS.get_name() == "Windows" and ResourceLoader.exists(CHRM_ICON)

# -> "" when the .reg was opened (Windows asks next), else what went wrong
static func register_chrm() -> String:
	if OS.get_name() != "Windows":
		return "Only on Windows."
	var tex = load(CHRM_ICON)
	if tex == null:
		return "The .chrm icon is missing from this build."
	var img: Image = tex.get_data()
	if img == null or img.is_empty():
		return "The .chrm icon couldn't be read."
	var dir := Directory.new()
	dir.make_dir_recursive(Globals.p(DIR))
	var ico_path: String = ProjectSettings.globalize_path(Globals.p(DIR + "/chrm.ico"))
	var f := File.new()
	if f.open(ico_path, File.WRITE) != OK:
		return "Couldn't save the icon."
	f.store_buffer(ico_of(img))
	f.close()
	var exe: String = OS.get_executable_path()
	var reg_path: String = ProjectSettings.globalize_path(Globals.p(DIR + "/chromia_files.reg"))
	if f.open(reg_path, File.WRITE) != OK:
		return "Couldn't save the .reg file."
	f.store_buffer(_utf16le(reg_text(exe, ico_path)))
	f.close()
	if OS.shell_open(reg_path) != OK:
		return "Windows didn't open the .reg file. It is in your user folder (filetypes): open it to add the icon."
	return ""

# what goes in the registry: .chrm is a Chromia map, with this icon, opened by this Chromia
static func reg_text(exe: String, ico: String) -> String:
	var e := exe.replace("/", "\\").replace("\\", "\\\\").replace("\"", "\\\"")
	var i := ico.replace("/", "\\").replace("\\", "\\\\").replace("\"", "\\\"")
	var lines := [
		"Windows Registry Editor Version 5.00", "",
		"[HKEY_CURRENT_USER\\Software\\Classes\\.chrm]",
		"@=\"%s\"" % PROG_ID,
		"\"Content Type\"=\"application/x-chromia-map\"", "",
		"[HKEY_CURRENT_USER\\Software\\Classes\\.chrm\\OpenWithProgids]",
		"\"%s\"=\"\"" % PROG_ID, "",
		"[HKEY_CURRENT_USER\\Software\\Classes\\%s]" % PROG_ID,
		"@=\"Chromia map\"", "",
		"[HKEY_CURRENT_USER\\Software\\Classes\\%s\\DefaultIcon]" % PROG_ID,
		"@=\"%s\"" % i, "",
		"[HKEY_CURRENT_USER\\Software\\Classes\\%s\\shell\\open\\command]" % PROG_ID,
		"@=\"\\\"%s\\\" \\\"%%1\\\"\"" % e, "",
	]
	return PoolStringArray(lines).join("\r\n")

# a .reg is read as UTF-16 (little end first, with its mark): paths with any letters
static func _utf16le(s: String) -> PoolByteArray:
	var b := PoolByteArray([0xFF, 0xFE])
	for i in range(s.length()):
		var c := s.ord_at(i)
		if c >= 0x10000:
			c -= 0x10000
			var hi := 0xD800 + (c >> 10)
			var lo := 0xDC00 + (c & 0x3FF)
			b.append_array(PoolByteArray([hi & 0xFF, hi >> 8, lo & 0xFF, lo >> 8]))
		else:
			b.append_array(PoolByteArray([c & 0xFF, (c >> 8) & 0xFF]))
	return b

# an .ico with the picture at each size, each kept as a PNG (Windows Vista on)
static func ico_of(src: Image) -> PoolByteArray:
	var pngs := []
	for size in ICON_SIZES:
		var im: Image = src.duplicate()
		if im.is_compressed():
			im.decompress()
		im.convert(Image.FORMAT_RGBA8)
		im.resize(size, size, Image.INTERPOLATE_LANCZOS)
		pngs.append(im.save_png_to_buffer())
	var w := StreamPeerBuffer.new()
	w.big_endian = false
	w.put_u16(0)
	w.put_u16(1)
	w.put_u16(pngs.size())
	var offset := 6 + 16 * pngs.size()
	for k in range(pngs.size()):
		var size: int = ICON_SIZES[k]
		w.put_u8(0 if size >= 256 else size)
		w.put_u8(0 if size >= 256 else size)
		w.put_u8(0)
		w.put_u8(0)
		w.put_u16(1)
		w.put_u16(32)
		w.put_u32(pngs[k].size())
		w.put_u32(offset)
		offset += pngs[k].size()
	for p in pngs:
		w.put_data(p)
	return w.data_array

# A map Chromia was started with (a .chrm or .sspm double-clicked, or given on
# the command line without --map): its path, once a launch, else "".
static func file_from_command_line() -> String:
	if Engine.has_meta("cmdline_file_done"):
		return ""
	Engine.set_meta("cmdline_file_done", true)
	for a in OS.get_cmdline_args():
		var p := String(a)
		if p.begins_with("--"):
			continue
		var ext := p.get_extension().to_lower()
		if (ext == "chrm" or ext == "sspm") and File.new().file_exists(p):
			return p
	return ""
