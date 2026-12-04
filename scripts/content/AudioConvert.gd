extends Node
# Songs the engine can't decode: .m4a (AAC), FLAC, raw AAC and Opus. Godot 3
# plays only Ogg Vorbis, MP3 and WAV, and has no decoder for these, so a map
# whose song is one of them came up as "broken audio".
#
# Such a song is sent once to the Chromia server, which sends it back as Ogg
# Vorbis (savia_web src/videoconvert.js convertAudio, ?to=ogg: still in time
# with the notes), and the result is kept in user://caches/audio_convert under
# the song's own fingerprint. From then on the map plays from that file, with
# no connection needed:
#   AudioLoader.load_buffer finds it by itself, every time the song is loaded;
#   the loading screen (songload.gd) and the menu's Play Music start the
#   conversion the first time; Add Song converts a picked .m4a before the map
#   is made, so the new map holds the Ogg and needs none of this.
#
#   AudioConvert.needed(bytes)   the song is one of these and isn't kept yet
#   AudioConvert.start(bytes)    -> a node; "finished"(ok, error or the .ogg's path)

signal finished(ok, text)

const URL := "https://chromia.lol/savia-convert-audio?to=ogg"
# The server keeps the Ogg it made for a song, under the song's SHA-1: it is
# asked for there first, and the song is only sent up when the server hasn't
# got it (a 404). Sending the song is most of the wait, so only the first
# player of a song has it.
const HAVE_URL := "https://chromia.lol/savia-convert-audio/ogg/"
const DIR := "user://caches/audio_convert"
const MAX_BYTES := 40 * 1024 * 1024
# (every kind() name: the server, src/videoconvert.js audioKind, takes the same list)
const FORMATS := ["m4a", "flac", "aac", "opus", "ogg_other", "webm", "aiff", "caf", "wma", "ape",
	"wavpack", "tta", "musepack", "amr", "au", "dsf", "dff", "ac3", "dts", "w64", "rf64", "avi",
	"flv", "mpeg", "mpegts", "mov", "wav"]

# what the bytes are, if it's one of ours ("" otherwise). By content, never by
# name. Every song format ffmpeg reads that the engine can't play, and video
# files (their sound). with_wav: WAV too (the engine plays it, but the map
# editor keeps only .mp3 / .ogg songs).
static func kind(b: PoolByteArray, with_wav: bool = false) -> String:
	if b.size() < 200:
		return ""
	var h4: String = b.subarray(0, 3).get_string_from_ascii()
	var at4: String = b.subarray(4, 7).get_string_from_ascii()
	var at8: String = b.subarray(8, 11).get_string_from_ascii()
	if at4 == "ftyp": # m4a, mp4, 3gp, mov
		return "m4a"
	if at4 in ["moov", "mdat", "wide", "free", "skip"]: # (an old QuickTime .mov)
		return "mov"
	if h4 == "fLaC":
		return "flac"
	# raw AAC (ADTS): the same 12 set bits an MP3 frame starts with, but its
	# "layer" bits are 00, which an MP3 never has
	if b[0] == 0xff and (b[1] & 0xf6) == 0xf0:
		return "aac"
	if h4 == "OggS":
		# Opus ("OpusHead" in the first page); Vorbis plays; anything else in
		# an Ogg (Speex, FLAC, Theora video) is converted
		var first: String = b.subarray(28, 35).get_string_from_ascii()
		if first == "OpusHead":
			return "opus"
		if b.subarray(29, 34).get_string_from_ascii() == "vorbis":
			return ""
		return "ogg_other"
	if b[0] == 0x1a and b[1] == 0x45 and b[2] == 0xdf and b[3] == 0xa3: # Matroska: .mka, .mkv, .webm
		return "webm"
	if h4 == "FORM" and (at8 == "AIFF" or at8 == "AIFC"):
		return "aiff"
	if h4 == "FRM8":
		return "dff"
	if h4 == "caff":
		return "caf"
	if b[0] == 0x30 and b[1] == 0x26 and b[2] == 0xb2 and b[3] == 0x75: # ASF: .wma, .wmv
		return "wma"
	if h4 == "MAC ":
		return "ape"
	if h4 == "wvpk":
		return "wavpack"
	if h4 == "TTA1":
		return "tta"
	if h4 == "MPCK" or b.subarray(0, 2).get_string_from_ascii() == "MP+":
		return "musepack"
	if b.subarray(0, 4).get_string_from_ascii() == "#!AMR":
		return "amr"
	if h4 == ".snd":
		return "au"
	if h4 == "DSD ":
		return "dsf"
	if b[0] == 0x0b and b[1] == 0x77:
		return "ac3"
	if b[0] == 0x7f and b[1] == 0xfe and b[2] == 0x80 and b[3] == 0x01:
		return "dts"
	if h4 == "riff" and b[4] == 0x2e and b[5] == 0x91: # Sony Wave64
		return "w64"
	if h4 == "RF64":
		return "rf64"
	if h4 == "RIFF" and at8 == "AVI ":
		return "avi"
	if h4 == "RIFF" and at8 == "WAVE":
		return "wav" if with_wav else ""
	if b.subarray(0, 2).get_string_from_ascii() == "FLV":
		return "flv"
	if b[0] == 0 and b[1] == 0 and b[2] == 1 and b[3] == 0xba:
		return "mpeg"
	if b[0] == 0x47 and b.size() > 376 and b[188] == 0x47 and b[376] == 0x47:
		return "mpegts"
	return ""

static func key_of(b: PoolByteArray) -> String:
	var c := HashingContext.new()
	c.start(HashingContext.HASH_SHA256)
	c.update(b)
	return c.finish().hex_encode()

static func path_of(b: PoolByteArray) -> String:
	return Globals.p("%s/%s.ogg" % [DIR, key_of(b)])

# the converted song, if it has been made: an AudioStreamOGGVorbis, or null
static func cached(b: PoolByteArray) -> AudioStream:
	var f := File.new()
	var p := path_of(b)
	if not f.file_exists(p) or f.open(p, File.READ) != OK:
		return null
	var data: PoolByteArray = f.get_buffer(f.get_len())
	f.close()
	if data.size() < 64 or data.subarray(0, 3).get_string_from_ascii() != "OggS":
		return null
	var s := AudioStreamOGGVorbis.new()
	s.data = data
	return s

static func needed(b, with_wav: bool = false) -> bool:
	return b is PoolByteArray and kind(b, with_wav) != "" and not File.new().file_exists(path_of(b))

# One conversion at a time per song: asking again while it runs gives the same node.
static func start(b: PoolByteArray) -> Node:
	var root: Node = Engine.get_main_loop().root
	var key := key_of(b)
	var name_ := "AudioConvert_" + key.left(16)
	if root.has_node(name_):
		return root.get_node(name_)
	var c = load("res://scripts/content/AudioConvert.gd").new()
	c.name = name_
	c._key = key
	root.add_child(c)
	c.call_deferred("_begin", b)
	return c

var _key := ""
var done := false
var ok := false
var text := ""

var _bytes := PoolByteArray()

func _begin(b: PoolByteArray):
	if kind(b, true) == "":
		return _done(false, "that isn't a song this needs to convert")
	if b.size() > MAX_BYTES:
		return _done(false, "the song is too big to convert (40 MB at most)")
	# has the server made this one already?
	_bytes = b
	var c := HashingContext.new()
	c.start(HashingContext.HASH_SHA1)
	c.update(b)
	var ask := HTTPRequest.new()
	ask.use_threads = OS.can_use_threads()
	ask.timeout = 20
	add_child(ask)
	ask.connect("request_completed", self, "_on_have", [ask])
	if ask.request(HAVE_URL + c.finish().hex_encode()) != OK:
		ask.queue_free()
		_send()

func _on_have(result: int, code: int, _headers, body: PoolByteArray, ask: HTTPRequest):
	ask.queue_free()
	if result == HTTPRequest.RESULT_SUCCESS and code == 200 and body.size() >= 64 and body.subarray(0, 3).get_string_from_ascii() == "OggS":
		_bytes = PoolByteArray()
		return _on_answer(result, code, _headers, body)
	_send() # (not made yet, or a server from before this: the song goes up)

func _send():
	var b := _bytes
	_bytes = PoolByteArray()
	var http := HTTPRequest.new()
	http.use_threads = OS.can_use_threads() # (megabytes each way: off the game's main thread)
	http.timeout = 180
	add_child(http)
	http.connect("request_completed", self, "_on_answer")
	if http.request_raw(URL, ["Content-Type: application/octet-stream"], true, HTTPClient.METHOD_POST, b) != OK:
		_done(false, "couldn't reach the Chromia server")

func _on_answer(result: int, code: int, _headers, body: PoolByteArray):
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return _done(false, "couldn't reach the Chromia server%s" % (" (%d)" % code if code else ""))
	if body.size() < 64 or body.subarray(0, 3).get_string_from_ascii() != "OggS":
		var why := "the server couldn't convert it"
		var j = JSON.parse(body.get_string_from_utf8())
		if j.error == OK and j.result is Dictionary and String(j.result.get("error", "")) != "":
			why = Globals.s(j.result.get("error"))
		return _done(false, why)
	var d := Directory.new()
	if not d.dir_exists(Globals.p(DIR)):
		d.make_dir_recursive(Globals.p(DIR))
	var p: String = Globals.p("%s/%s.ogg" % [DIR, _key])
	# (written under another name first: a half-written file is never taken for the song)
	var f := File.new()
	if f.open(p + ".part", File.WRITE) != OK:
		return _done(false, "couldn't save the converted song")
	f.store_buffer(body)
	f.close()
	d.remove(p)
	if d.rename(p + ".part", p) != OK:
		return _done(false, "couldn't save the converted song")
	_done(true, p)

func _done(is_ok: bool, t: String):
	done = true
	ok = is_ok
	text = t
	emit_signal("finished", is_ok, t)
	queue_free()
