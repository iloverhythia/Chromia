extends Spatial
class_name NoteManager

signal ms_change
signal timer_update
signal hit
signal miss

export(Material) var note_solid_mat
export(Material) var note_transparent_mat
export(Material) var asq_mat

var approach_rate: float = Rhythia.get("approach_rate")
var hit_window: float = Rhythia.get("hitwindow_ms")
var speed_multi: float = Globals.speed_multi[Rhythia.mod_speed_level]
var ms: float = Rhythia.start_offset - (Rhythia.lead_in_ms * speed_multi)
var notes_loaded: bool = false
var hitsync_ensured: bool = false

var active: bool = false

var _live_send_timer: float = 0.0

var noteNodes: Array = []
var noteCache: Array = []
var noteQueue: Array = []
var colors: Array = Rhythia.selected_colorset.colors
var scoreEffect: Spatial = load("res://assets/notefx/score/score.tscn").instance()
# hit/miss particle effects (SS+): hidden template instances, duplicated per note (see _setup_note_effects)
var hitEffect: Spatial = null
# finished copies of the hit / miss effect, used again (assets/notefx/note_fx_base.gd)
var _hit_fx_pool: Array = []
var _miss_fx_pool: Array = []
var _score_fx_pool: Array = []
var _music_settle := 0.6 # (seconds the music sync leaves the music alone after it starts)
var _music_off_t := 0.0 # (how long it's been off)
func _fx_copy(tpl: Spatial, pool: Array) -> Spatial:
	while not pool.empty():
		var c = pool.pop_back()
		if is_instance_valid(c):
			if c.has_meta("warm"):
				# (made ahead and played once, tiny and far away: _fill_fx_pools)
				c.remove_meta("warm")
				c.scale = tpl.scale
			return c
	var d = tpl.duplicate()
	if "_pool" in d:
		d._pool = pool
	if "_live" in d:
		d._live = _fx_live
	return d

# Maps with thousands of notes a second: what a person can't tell apart is
# done a few times a frame instead of once per note. A hit or miss effect, a
# hit sound and a score popup each cost far more than the note itself, and at
# that rate they froze the game for seconds at a time (and thousands of live
# effects ran the engine out of memory slots: a crash). Normal maps, even
# very fast ones, never reach these numbers, so nothing changes for them.
const FX_PER_FRAME := 12 # hit / miss effects started in one frame
const FX_LIVE_MAX := 160 # effects playing at once
const HIT_SOUNDS_PER_FRAME := 6
const POPUPS_PER_FRAME := 6
# Notes still on their way are drawn up to this many at a time, nearest
# first; the ones behind them appear as those are hit or missed. (Each drawn
# note is placed every frame: thousands at once is what made dense maps lag.)
# The limit follows how long placing them takes: it grows while the pass is
# quick and shrinks when it's slow, never under MIN. With a fixed 512, visual
# maps (stacks of notes drawing shapes) had notes popping in partway down the
# lane, closer than the rest, once more than 512 were on their way.
const NOTES_AHEAD_MIN := 512
const NOTES_AHEAD_MAX := 16384
const NOTES_AHEAD_FAST_USEC := 3000 # a pass under this may draw more
const NOTES_AHEAD_SLOW_USEC := 6000 # a pass over this draws fewer
var _notes_ahead_cap: int = 2048
var _notes_ahead_hit: bool = false # (this pass left notes out)
var _fx_live := [0] # (shared with the effect copies: how many are playing)
var _frame_fx := 0
var _frame_hit_snd := 0
var _frame_popups := 0
var _frame_miss_snd := false
func _new_frame_budget():
	_frame_fx = 0
	_frame_hit_snd = 0
	_frame_popups = 0
	_frame_miss_snd = false

func _fx_ok() -> bool:
	if _frame_fx >= FX_PER_FRAME or _fx_live[0] >= FX_LIVE_MAX:
		return false
	_frame_fx += 1
	return true
var missEffect: Spatial = null
var hit_id: String = ""
var miss_id: String = ""
var chaos_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var earthquake_rng: RandomNumberGenerator = RandomNumberGenerator.new()

var matcache_hit: Dictionary = {}
var matcache_miss: Dictionary = {}

const base_position = Vector3(-1, 1, 0)

var prev_ms: float = -100000

var next_ms: float = 0

var last_cursor_position: Vector3 = Vector3(-1, 1, 0)


var fade_in_enabled: bool = true
var fade_in_start: float = 8
var fade_in_end: float = 6

var fade_out_enabled: bool = false
var fade_out_start: float = 3
var fade_out_end: float = 1

var fade_out_base: float = 1


var notes: Array = []
# The notes multimesh's slot count and drawn count, kept here: reading them back
# from the MultiMesh asks the renderer, which on PC (rendering on its own
# thread) waits for the frame being drawn. It was read for every note on screen
# every frame, so in VR (slower frames) and at high speeds (more notes on
# screen) the game spent most of each frame waiting.
var _mm_count: int = 0
var _mm_visible: int = 0
var current_note: int = 0
var note_transform_scale: Vector3

var grid_pushback: float = 0.1
var pushback_defaults: Dictionary = {
	"do_pushback": 4,
	"never": 0.1
}

func linstep(a: float, b: float, x: float):
	if a == b: return float(x >= a)
	return clamp(((x - a) / (b - a)), 0, 1)

# (the notes' / approach squares' / spawn effect's MultiMesh, kept: this runs for
# every note on screen every frame, and each lookup through its node adds up)
var _mm_notes: MultiMesh = null
var _mm_asq: MultiMesh = null
var _mm_spawn: MultiMesh = null
func _keep_multimeshes():
	_mm_notes = _n_notes.multimesh
	_mm_asq = _n_asq.multimesh
	_mm_spawn = _n_spawn.multimesh

func note_reposition(i: int):
	if _mm_notes == null:
		_keep_multimeshes()
	var nd: Array = notes[i]
	var real_position: Vector2 = nd[0]
	var notems: float = nd[1]
	var state: int = nd[2]
	var col: Color = nd[3]
	var chaos_offset: Vector2 = nd[4]
	# (co-op, Take turns: the others' notes aren't shown at all)
	var theirs: bool = _coop_split and i < _coop_mine.size() and _coop_mine[i] == 0
	var nt: Transform = nd[5]
	var slot: int = i - current_note

	var current_offset_ms: float = notems - _draw_ms # (where it's drawn: see _update_draw_clock)
	# (a Chromia map's SV: how far along the way the note is, not how long until it: _setup_sv)
	var current_dist: float = _f_approach_speed * ((nd[6] - _f_sv_now) if _sv != null else current_offset_ms) / 1000
	# (a note's own SV: it comes that much faster or slower: _nsv)
	var base_dist: float = current_dist
	if i < _nsv.size():
		current_dist *= _nsv[i]

	if (
		(_f_approach_sign == 1 and current_dist <= _f_spawn_dist and current_dist >= -grid_pushback) or
		(_f_approach_sign == -1 and current_dist >= -50 and current_dist <= 0.1) or
		_f_approach_sign == 0
	) and state == Globals.NSTATE_ACTIVE:







		nt.origin.z = -current_dist


		if _f_spawn_effect:
			var spawn_effect_t = 1 - clamp(4 * (_f_spawn_dist - current_dist) / _f_spawn_dist, 0, 1)
			_mm_spawn.set_instance_color(slot, Color(0, 0, 0, 0) if theirs else col)
			if spawn_effect_t != 0:
				var effect_transform = Transform.IDENTITY
				effect_transform.origin = nt.origin
				effect_transform.basis = effect_transform.basis.scaled(Vector3.ONE * _f_note_size)
				effect_transform.basis = effect_transform.basis.scaled(Vector3(1 * spawn_effect_t, 0.9 + (0.1 * spawn_effect_t), 1))
				effect_transform.basis = effect_transform.basis.rotated(Vector3(1, 0, 0), deg2rad(90))
				_mm_spawn.set_instance_transform(slot, effect_transform)
			else: _mm_spawn.set_instance_transform(slot, Transform.IDENTITY.scaled(Vector3.ZERO))

		if _f_any_offset_mod:
			var base_pos = real_position
			var base_z = nt.origin.z
			if _f_mod_360:
				base_pos = Vector2(real_position.x - 1, real_position.y + 1)
				base_z = -current_dist
			var offset = Vector2.ZERO
			if _f_mod_chaos:
				# real time until the hit (not song time), so speed mods don't change it
				var v = ease(max((current_offset_ms / speed_multi - 250) / 400, 0), 1.5)
				offset += chaos_offset * v
			if _f_mod_earthquake:
				var rcoord = Vector2(earthquake_rng.randf_range(-0.25, 0.25), earthquake_rng.randf_range(-0.25, 0.25))
				offset += rcoord * (current_dist * 0.1)
			nt.origin = Vector3(base_pos.x + offset.x, base_pos.y + offset.y, base_z)











		if _f_spin:
			nt.basis = _f_spin_basis * nt.basis

		var alpha: float = _f_opacity
		var fade_in: float = 1
		var fade_out: float = 1

		if fade_in_enabled or fade_out_enabled:
			if fade_in_enabled:
				fade_in = (pow(linstep(fade_in_start, fade_in_end, current_dist), 1.3)) * _f_opacity
			if fade_out_enabled:
				fade_out = ((1 - fade_out_base) + (pow(linstep(fade_out_end, fade_out_start, current_dist), 1.3) * fade_out_base)) * _f_opacity

			alpha = min(fade_in, fade_out)

		if _f_lut:
			var lx: float = clamp(alpha, 0.0, 1.0) * 64.0
			var li: int = int(lx)
			alpha = lerp(alpha_lut[li], alpha_lut[int(min(li + 1, 64))], lx - li)

		_mm_notes.set_instance_transform(slot, nt)
		if theirs:
			alpha = 0.0 # (co-op, Take turns: your partner's note, hidden)
		_mm_notes.set_instance_color(slot, Color(col.r, col.g, col.b, col.a * alpha))
		if asq:
			var sc = (linstep(0, _f_spawn_dist, current_dist) + 0.6) * 0.4

			var at = Transform()
			at = at.scaled(Vector3(sc, sc, sc))
			at.origin = nt.origin
			if not _f_va_follow:
				at.origin.z = 0

			_mm_asq.set_instance_transform(slot, at)
			if _f_ghost or theirs:
				_mm_asq.set_instance_color(slot, Color(1, 1, 1, 1 * alpha))
			else:
				_mm_asq.set_instance_color(slot, Color(1, 1, 1, pow(linstep(_f_spawn_dist, 0, current_dist), 1.7)))



		return true
	else:
		_mm_notes.set_instance_transform(slot, Transform(Basis(), Vector3(0, 0, 10)))
		_mm_notes.set_instance_color(slot, Color(0, 0, 0, 0))
		if asq:
			_mm_asq.set_instance_transform(slot, Transform(Basis(), Vector3(0, 0, 10)))
			_mm_asq.set_instance_color(slot, Color(0, 0, 0, 0))
		if _f_spawn_effect:
			_mm_spawn.set_instance_transform(slot, Transform(Basis(), Vector3(0, 0, 10)))
			_mm_spawn.set_instance_color(slot, Color(0, 0, 0, 0))
		# (notes with their own SV: one not shown yet doesn't end the pass while
		# a later, slower one could already be: the pass goes on until even the
		# slowest would be too far)
		if not _nsv.empty() and state == Globals.NSTATE_ACTIVE and _f_approach_sign == 1 and base_dist * _nsv_min <= _f_spawn_dist:
			return true
		return false

# Where note i is drawn at hit time, in this node's space (the 360 mod rotates
# the Notes node, so the stored grid position alone would be unrotated).
func _note_fx_pos(i: int) -> Vector3:
	var p: Vector2 = notes[i][0]
	if Rhythia.mod_360:
		return _n_notes.transform.xform(Vector3(p.x - 1, p.y + 1, 0))
	return Vector3(p.x, p.y, 0)

func note_check_collision(i: int):
	if Rhythia.replaying and Rhythia.replay.sv != 1:
		return Rhythia.replay.should_hit(i)

	var cursor_world_pos = _n_cursor.global_transform.origin
	if Grid != null and Grid.spectating and Grid.spectate_cursor != null:
		cursor_world_pos = Grid.spectate_cursor.global_transform.origin
	var local_cpos = _n_notes.to_local(cursor_world_pos)

	var hbs: float = Rhythia.note_hitbox_size / 2
	if hbs == 0.57: hbs = 0.56875
	if Rhythia.mod_hard_mode:
		hbs *= Rhythia.HARD_MODE_SCALE

	var target_pos: Vector2 = notes[i][0]

	if Rhythia.mod_360:
		target_pos.x -= 1
		target_pos.y += 1

	return (local_cpos.x <= target_pos.x + hbs and local_cpos.x >= target_pos.x - hbs) and \
		(local_cpos.y <= target_pos.y + hbs and local_cpos.y >= target_pos.y - hbs)

var asq = Rhythia.note_visual_approach

# Cached once (nodes) and once per frame (settings) instead of per note.
# Flashlight: the darkness lifts while the song is paused (so the pause screen
# can be read), and the notes are hidden instead (Flashlight.gd)
var _notes_hidden := false
var _asq_was_visible := true
func set_notes_hidden(h: bool):
	if h == _notes_hidden:
		return
	_notes_hidden = h
	if h:
		_asq_was_visible = _n_asq.visible
	_n_notes.visible = not h
	_n_spawn.visible = not h
	_n_asq.visible = (not h) and _asq_was_visible

onready var _n_notes = $Notes
onready var _n_asq = $ASq
onready var _n_spawn = $SpawnEffect
onready var _n_cursor = $Cursor
onready var _n_label = $Label
onready var _n_music = $Music
onready var _lobby_manager = get_node_or_null("/root/LobbyManager")
var _f_spawn_dist: float = 40.0
var _f_spawn_effect: bool = false
var _f_opacity: float = 1.0
var _f_lut: bool = false
# A Chromia map's SV (scroll speed, ChromiaMap.gd): how fast the notes come
# changes over the song. Each note keeps where it is along the way (pos of its
# time, notes[i][6]) and is drawn (its pos - pos of now) away instead of (its
# time - now). The speed is never below 0, so the notes stay in order along
# the way and the pass over them still stops at the first one too far to see.
var _sv = null # SvCurve.gd, or null: none
var _f_sv_now: float = 0.0
# A note's own SV (ChromiaMap note_sv): notes[i] comes _nsv[i] times as fast
# (still hit at its time). Empty when the map has none; _nsv_min: the slowest
var _nsv := PoolRealArray()
var _nsv_min: float = 1.0
var _gh_nsv_min: float = 1.0

# the map's notes' own SVs: "ms|x|y" (hundredths) -> speed, {} for none
func _note_sv_map() -> Dictionary:
	var out := {}
	var CM = load("res://scripts/content/ChromiaMap.gd")
	if CM == null or Rhythia.selected_song == null:
		return out
	for p in CM.note_svs_of(CM.read_song(Rhythia.selected_song)):
		out[_nsv_key(float(p[0]), float(p[1]), float(p[2]))] = float(p[3])
	return out

static func _nsv_key(at: float, x: float, y: float) -> String:
	return "%d|%d|%d" % [int(round(at)), int(round(x * 100.0)), int(round(y * 100.0))]
func _setup_sv():
	_sv = null
	var CM = load("res://scripts/content/ChromiaMap.gd")
	if CM == null:
		return
	var pts: Array = CM.sv_of(CM.read_song(Rhythia.selected_song))
	if pts.empty():
		return
	var curve = load("res://scripts/content/SvCurve.gd").new(pts)
	for nd in notes:
		var p: float = curve.pos(float(nd[1]))
		if nd.size() > 6:
			nd[6] = p
		else:
			nd.append(p)
	for g in _ghosts:
		g[4] = curve.pos(float(g[1]))
	_sv = curve
	print("[sv] %d speed changes" % pts.size())
# The Rhythia look (game/RhythiaLook.gd) shows see-through notes as Rhythia
# does: 65 steps from the see-through wanted to the one to give the material
# (Chromia mixes in light, and an imported mesh is drawn front and back).
var alpha_lut := PoolRealArray()
var notes_two_layers := false
var _f_any_offset_mod: bool = false
var _f_spin: bool = false
var _f_spin_basis: Basis = Basis()
var _f_ghost: bool = false
var _f_approach_speed: float = 1.0
var _f_approach_sign: int = 1
var _f_note_size: float = 1.0
var _f_mod_360: bool = false
var _f_mod_chaos: bool = false
var _f_mod_earthquake: bool = false
var _f_va_follow: bool = false

func _cache_frame_settings():
	_f_spawn_dist = Rhythia.get("spawn_distance")
	_f_spawn_effect = Rhythia.note_spawn_effect
	_f_opacity = Rhythia.note_opacity
	_f_lut = alpha_lut.size() == 65
	_f_any_offset_mod = Rhythia.mod_360 or Rhythia.mod_chaos or Rhythia.mod_earthquake
	_f_ghost = Rhythia.mod_ghost
	_f_approach_speed = approach_rate / speed_multi
	_f_approach_sign = int(sign(_f_approach_speed))
	_f_note_size = Rhythia.note_size
	_f_mod_360 = Rhythia.mod_360
	_f_mod_chaos = Rhythia.mod_chaos
	_f_mod_earthquake = Rhythia.mod_earthquake
	_f_va_follow = Rhythia.visual_approach_follow
	# Strobe hides/shows all notes at once, so it's checked once per frame.
	# It runs on real time, so the speed mod doesn't make it flash faster.
	if Rhythia.mod_strobe:
		var show_notes: bool = not (OS.get_ticks_msec() % 500 > 250) and not _notes_hidden
		if _n_notes.visible != show_notes:
			_n_notes.visible = show_notes
	_f_spin = Rhythia.note_spin_x != 0 or Rhythia.note_spin_y != 0 or Rhythia.note_spin_z != 0
	if _f_spin:
		_f_spin_basis = Basis().rotated(Vector3(1, 0, 0), Rhythia.note_spin_x / 2000).rotated(Vector3(0, 1, 0), Rhythia.note_spin_y / 2000).rotated(Vector3(0, 0, 1), Rhythia.note_spin_z / 2000)
# 360's turn at a map time: plain, or 360 Shuffle's (Spin360.gd, seeded with the map's id)
var _spin360 = null
func _spin360_angle(t: float) -> float:
	if not Rhythia.mod_360_shuffle:
		return t * (Rhythia.mod_360_speed * 0.0006)
	var sid := String(Rhythia.selected_song.id) if Rhythia.selected_song != null else ""
	if _spin360 == null or _spin360.key != "%s|%s" % [sid, Rhythia.mod_360_speed]:
		_spin360 = load("res://scripts/game/Spin360.gd").new(sid, Rhythia.mod_360_speed)
	return _spin360.angle(t)

var last_reposition_ms: float = -10000
var out_of_notes: bool = false
func reposition_notes(force: bool = false, rerun_start: int = -1):
	if Rhythia.mod_360:
		_n_notes.translation = Vector3(1, -1, 0)
		_n_notes.rotation.z = _spin360_angle(ms)
	else:
		_n_notes.rotation.z = 0
		_n_notes.translation = Vector3.ZERO

	var rerun_required: bool = false
	if _n_label.text != "": _n_label.text = ""
	_cache_frame_settings()
	if force or abs(_draw_ms - ms) > 60.0:
		_draw_ms = ms # (placed afresh, or the song jumped: by the real clock)
		_fs_locked = false
	if _sv != null:
		_f_sv_now = _sv.pos(_draw_ms)
	if not _ghosts.empty():
		_draw_ghosts()

	if current_note == notes.size():

		_mm_visible = 0; _n_notes.multimesh.visible_instance_count = _mm_visible
		if asq: _n_asq.multimesh.visible_instance_count = 0
		if Rhythia.note_spawn_effect: _n_spawn.multimesh.visible_instance_count = 0
		out_of_notes = true
		return false

	var note_passed: bool = false
	var is_first: bool = true






	if last_reposition_ms > ms:

		print("rewind detected")
		for i in range(0, notes.size()):
			if notes[i][1] > ms:
				current_note = max(i - 1, 0)
				break

	last_reposition_ms = ms

	# Watching someone: their clock can jump ahead (joining late, after their
	# pause, catching up). The notes it jumped over go at once, quietly (their
	# hits and misses come from them). Gone through below, they grew the note
	# list ten at a time and redid the whole pass each time: a freeze on maps
	# with many notes.
	if Grid != null and Grid.spectating:
		var gone: float = ms - hit_window - 100
		while current_note < notes.size() and notes[current_note][1] < gone:
			if notes[current_note][2] == Globals.NSTATE_ACTIVE:
				notes[current_note][2] = Globals.NSTATE_MISS
			current_note += 1

	var ahead := 0
	var vis_notes := -1
	var vis_spawn := -1
	for i in range(max(current_note, rerun_start), notes.size()):
		var notems: float = notes[i][1]
		next_ms = notems
		if notems > ms and not force:
			ahead += 1
			if ahead > _notes_ahead_cap and Rhythia.render_fps <= 0:
				# (see NOTES_AHEAD_MIN: the rest wait their turn, like the
				# notes that are still too far away to see. Never while
				# rendering a video frame by frame: there time doesn't matter)
				_notes_ahead_hit = true
				_mm_visible = i - current_note; _n_notes.multimesh.visible_instance_count = _mm_visible
				if asq: _n_asq.multimesh.visible_instance_count = _mm_visible
				if Rhythia.note_spawn_effect: _n_spawn.multimesh.visible_instance_count = _mm_visible
				return note_passed
		if force:

			note_reposition(i)
		else:
			if note_reposition(i) == false:
				# (how many note slots are drawn: worked out here for every
				# note that isn't shown, as it always was, but told to the
				# renderer once, when the pass ends. Telling it for each such
				# note took about a tenth of a millisecond a time on a dense
				# map: with thousands of notes going by a frame, that alone
				# was the freeze.)
				vis_notes = i - current_note + 1
				vis_spawn = i - current_note
				if ms < notems:

					if notes[i][2] == Globals.NSTATE_ACTIVE:
						_mm_visible = vis_notes; _n_notes.multimesh.visible_instance_count = _mm_visible
						if asq: _n_asq.multimesh.visible_instance_count = vis_notes
						if Rhythia.note_spawn_effect: _n_spawn.multimesh.visible_instance_count = vis_spawn
						return note_passed

		if (i - current_note + 2) > _mm_count and _mm_count < notes.size(): # (already all the notes: no use growing)
			rerun_required = true
			# (doubled, not ten more: each change clears the list and the pass
			# starts over, so a dense map's first seconds redid it again and again)
			_mm_count = int(min(max(_mm_count * 2, i - current_note + 12), notes.size()))
			_n_notes.multimesh.instance_count = _mm_count
			if asq: _n_asq.multimesh.instance_count = _mm_count
			if Rhythia.note_spawn_effect: _n_spawn.multimesh.instance_count = _mm_count
			break

		if ms < notems and is_first:
			is_first = false


		elif ms >= notems and notes[i][2] == Globals.NSTATE_ACTIVE and _coop_split and i < _coop_mine.size() and _coop_mine[i] == 0:
			# co-op: your partner's note. Their message says how it went
			# (_on_coop_received); nothing from them well after it: missed.
			if ms > notems + hit_window + COOP_WAIT_MS:
				notes[i][2] = Globals.NSTATE_MISS
				get_parent().miss(notes[i][3])
				prev_ms = notems
		elif ms >= notems and notes[i][2] == Globals.NSTATE_ACTIVE:
			# (co-op, Any note: a hit only in its window as always, but a miss
			# waits a moment for your partner's hit to arrive)
			var result = (Rhythia.visual_mode or note_check_collision(i)) and (not _coop or ms <= notems + hit_window)
			var miss_at: float = notems + hit_window + (COOP_ANY_GRACE_MS if _coop and not _coop_split else 0.0)

			if not result and (ms > miss_at or pause_state == -1):
				var spectating_now = (Grid != null and Grid.spectating) or get_parent().ending
				if not Rhythia.replaying and Rhythia.record_replays and not spectating_now:
					Rhythia.replay.note_miss(i)
				notes[i][2] = Globals.NSTATE_MISS
				if Rhythia.play_miss_snd and not spectating_now:
					# (the one miss sound, started once a frame: started again
					# for every miss of the same frame it sounds no different)
					if Rhythia.sfx_2d:
						if not _frame_miss_snd: $Miss2D.play()
					else:
						$Miss.transform = notes[i][5]
						if not _frame_miss_snd: $Miss.play()
					_frame_miss_snd = true
				if missEffect != null and Rhythia.show_miss_effect and not spectating_now and _fx_ok():
					var np: Vector3 = _note_fx_pos(i)
					var pos: Vector3 = Vector3(np.x, np.y, 0.002)
					_fx_copy(missEffect, _miss_fx_pool).spawn(self, pos, notes[i][3], miss_id, true)

				if not spectating_now:
					emit_signal("miss", notes[i][3])
					if _tracker != null:
						_tracker.note_miss(i)
					if _coop_split:
						_coop_out_misses.append(i) # (your note: your partner's health bar is yours)
				prev_ms = notems
			elif result:


				var spectating_now = (Grid != null and Grid.spectating) or get_parent().ending
				if not Rhythia.replaying and Rhythia.record_replays and not spectating_now:
					Rhythia.replay.note_hit(i)
				notes[i][2] = Globals.NSTATE_HIT

				if Rhythia.play_hit_snd and not spectating_now and _frame_hit_snd < HIT_SOUNDS_PER_FRAME:
					_frame_hit_snd += 1
					SFXManager.play_hitsfx(notes[i][5])
				var pos: Vector3 = Vector3(
					_n_cursor.global_transform.origin.x,
					_n_cursor.global_transform.origin.y,
					0.002
				)
				if hitEffect != null and Rhythia.show_hit_effect and not Rhythia.visual_mode and not spectating_now and _fx_ok():
					var fx_pos: Vector3 = pos
					if not Rhythia.hit_effect_at_cursor:
						var note_origin: Vector3 = global_transform.xform(_note_fx_pos(i))
						fx_pos.x = note_origin.x
						fx_pos.y = note_origin.y
					_fx_copy(hitEffect, _hit_fx_pool).spawn(get_parent(), fx_pos, notes[i][3], hit_id, false)

				if not spectating_now:
					if _tracker != null:
						_tracker.note_hit(i)
					if _coop:
						_coop_out_hits.append(i)
					emit_signal("hit", notes[i][3])
					var score: int = get_parent().hit(notes[i][3])
					if Rhythia.sound_space_mode:
						var ssm = get_parent().get_node_or_null("HUD/SoundSpaceMode")
						if ssm != null:
							ssm.score_popup(global_transform.xform(_note_fx_pos(i)), score)
					if Rhythia.score_popup and _frame_popups < POPUPS_PER_FRAME:
						_frame_popups += 1
						_fx_copy(scoreEffect, _score_fx_pool).spawn(get_parent(), pos, notes[i][3], score)

				prev_ms = notems
		elif ms > (notems + hit_window) + 100 or (i == current_note and notes[i][2] != Globals.NSTATE_ACTIVE):
			# (the first note of the pass, once it's hit or missed: nothing
			# looks at it again, so the pass starts after it from now on. It
			# used to stay another tenth of a second, being hidden again each
			# frame: hundreds of notes a frame on a dense map.)
			current_note = i + 1

	_mm_visible = notes.size() - current_note; _n_notes.multimesh.visible_instance_count = _mm_visible
	if asq: _n_asq.multimesh.visible_instance_count = notes.size() - current_note
	if Rhythia.note_spawn_effect: _n_spawn.multimesh.visible_instance_count = notes.size() - current_note

	if rerun_required: reposition_notes()
	return note_passed

# Frame Smoothing (Settings > Experimental; on from the start on phones and
# standalone headsets). The song clock moves on by the time measured between
# two frames being worked out, and that differs from frame to frame even when
# the screen shows every frame exactly one refresh apart. Notes placed by it
# move in uneven steps: a judder, plainest on fast notes, on a phone or in a
# headset. With this on, notes are drawn by a clock of their own (_draw_ms)
# that moves on by a whole number of the device's frames each time (one, or
# two or three when frames were late), and is pulled gently towards the real
# clock so it never drifts from it. Hits, misses, the cursor and the music all
# go by the real clock, as ever: nothing about how the game plays changes.
#
# The length of a frame comes from the device (the headset's refresh rate, the
# screen's: SteadyRate.current_hz), so it holds through uneven frame times and
# late frames, which is when it matters. (It used to work the rate out from the
# frame times themselves and gave up when they were uneven or some were late.)
# Without a rate from the device, that's still how it finds one. When frames
# come faster than the screen shows them (no vsync), or the song jumps (pause,
# skip, seek), notes are drawn by the real clock.
const SteadyRate = preload("res://scripts/game/SteadyRate.gd")
const FS_RATES := [60.0, 72.0, 80.0, 90.0, 120.0, 144.0, 165.0, 240.0, 30.0, 36.0, 40.0, 45.0]
var _draw_ms: float = 0.0
var _fs_dt: float = 0.0 # the time between frames, smoothed
var _fs_wobble: float = 0.0 # how much frame times differ from that, smoothed
var _fs_prev_ms: float = 0.0
var _fs_locked: bool = false
var _fs_frame: int = -1
var _frame_delta: float = 0.0
var _fs_period: float = 0.0 # the device's frame time (0: it doesn't say)
var _fs_period_at: int = -100000
# for the song's report (SteadyRate.song_done): frames, frames in step, and how
# uneven the real clock's steps were / the drawn ones are (ms of song, summed)
var _fs_late: float = 0.0 # share of frames that came late, lately
var _fs_noise: float = 0.0 # how far frames are from whole steps, lately (in frames)
var _fs_rough: bool = false
var _fs_count: int = 0
var _fs_in_step: int = 0
var _fs_rough_real: float = 0.0
var _fs_rough_drawn: float = 0.0

func _fs_frame_period() -> float:
	var now: int = OS.get_ticks_msec()
	if now - _fs_period_at >= 1000:
		_fs_period_at = now
		var hz: float = SteadyRate.current_hz()
		_fs_period = 1.0 / hz if hz >= 20.0 else 0.0
	return _fs_period

func _update_draw_clock(delta: float):
	var true_step: float = ms - _fs_prev_ms
	_fs_prev_ms = ms
	if not bool(Rhythia.get("frame_smoothing")) or Rhythia.render_fps > 0 or delta <= 0.0:
		_draw_ms = ms
		_fs_locked = false
		return
	if delta < 0.1:
		if _fs_dt <= 0.0:
			_fs_dt = delta
		else:
			_fs_wobble += (abs(delta - _fs_dt) - _fs_wobble) * 0.05
			_fs_dt += (delta - _fs_dt) * 0.05
	var step_s: float = _fs_frame_period()
	if step_s > 0.0:
		# frames must really be paced by it: one, or a few, of its frames each
		# (far more frames than the screen shows: nothing to be in step with)
		var per: float = _fs_dt / step_s
		if per < 0.85 or per > 4.2:
			step_s = 0.0
	elif _fs_wobble < 0.22 * _fs_dt:
		# the device doesn't say: a rate screens have, if frames come steadily at one
		for r in FS_RATES:
			if abs(_fs_dt * r - 1.0) < 0.05:
				step_s = 1.0 / r
				break
	if step_s <= 0.0 or true_step <= 0.0 or delta >= 0.1:
		_draw_ms = ms # (nothing to be in step with, a jump in the song, or a long stall)
		_fs_locked = false
		return
	var one: float = step_s * true_step / delta # one frame of song
	if not _fs_locked:
		_fs_locked = true
		_draw_ms = ms
		return
	# how many frames the real clock is ahead by: that many are moved on, whole
	# (one as a rule; two when a frame came late). Counted from where the two
	# clocks stand, not from this frame's time alone, so a frame worked out a
	# little early or late doesn't change the count.
	var lead: float = (ms - _draw_ms) / one
	_fs_count += 1
	if lead > 4.6 or lead < -0.6:
		_draw_ms = ms
		return
	# (two only when it's plainly two: a frame worked out late isn't a frame missed)
	var n: float = max(1.0, floor(lead + 0.3))
	# Many frames late, or frames worked out at very uneven moments: the real
	# clock does as well or better there (a frame that starts late is also
	# shown late), and what helps is a rate the device holds (SteadyRate).
	_fs_late += ((1.0 if n >= 2.0 else 0.0) - _fs_late) * 0.02
	_fs_noise += (abs(lead - n) - _fs_noise) * 0.02
	if _fs_late > 0.15 or _fs_noise > 0.12:
		_fs_rough = true
	elif _fs_late < 0.08 and _fs_noise < 0.09:
		_fs_rough = false
	if _fs_rough:
		_draw_ms = ms
		return
	_draw_ms += n * one
	var pull: float = (ms - _draw_ms) * 0.04 # (kept together)
	_draw_ms += pull
	_fs_in_step += 1
	_fs_rough_real += abs(true_step - n * one)
	_fs_rough_drawn += abs(pull)

# reposition_notes, timed, to set how many notes on their way it may draw
func _reposition_timed() -> bool:
	# (once a frame; by the frames worked out, not the frames drawn: with the
	# window minimized nothing is drawn and the draw clock stood still)
	var fr: int = Engine.get_idle_frames()
	if fr != _fs_frame:
		_fs_frame = fr
		_update_draw_clock(_frame_delta)
	_notes_ahead_hit = false
	var t0: int = OS.get_ticks_usec()
	var res: bool = reposition_notes()
	var took: int = OS.get_ticks_usec() - t0
	if took > NOTES_AHEAD_SLOW_USEC and _notes_ahead_cap > NOTES_AHEAD_MIN:
		_notes_ahead_cap = int(max(NOTES_AHEAD_MIN, _notes_ahead_cap * 0.8))
	elif _notes_ahead_hit and took < NOTES_AHEAD_FAST_USEC and _notes_ahead_cap < NOTES_AHEAD_MAX:
		_notes_ahead_cap = int(min(NOTES_AHEAD_MAX, _notes_ahead_cap * 1.25 + 16))
	return res

var color_index: int = 0
var note_count: int = 0

# --- ghost notes (a Chromia map's, ChromiaMap.ghosts_of) ----------------------------
# Notes that look like the map's own (the note mesh and material, the
# colorset, approach, fade, see-through, spin, SV, 360, Mirror and Harder Rock)
# but are never judged: no hit, no miss, no sound, no damage, no score, and
# they aren't in `notes` (whose indexes replays, co-op and spectating use) nor
# in the note count. Drawn on a layer of their own under the Notes (and ASq)
# nodes, so whatever hides, turns or strobes the notes does the same to them.
# Each goes at its time, as a hit note does.
var _ghosts := [] # [Vector2 pos, ms, Color, Transform, sv pos], in time order
var _gh_first := 0 # (the first one not gone yet)
var _gh_mmi: MultiMeshInstance = null
var _gh_asq: MultiMeshInstance = null

# the map's ghost notes, [[ms, x, y], ...] in time order ([] for none)
func _ghost_list() -> Array:
	var CM = load("res://scripts/content/ChromiaMap.gd")
	if CM == null or Rhythia.selected_song == null:
		return []
	return CM.ghosts_of(CM.read_song(Rhythia.selected_song))

func _setup_ghosts(list: Array, note_array: Array, colors: Array, basis: Basis, hr: bool, hr_spread: float, mirror_x: bool, mirror_y: bool):
	_ghosts = []
	_gh_first = 0
	_gh_nsv_min = 1.0
	if list.empty():
		return
	var ncolors: int = max(1, colors.size())
	var k := 0 # (real notes up to the ghost's time: it's note k + j in the colors' order)
	for j in range(list.size()):
		var g: Array = list[j]
		var at: float = float(g[0])
		while k < note_array.size() and float(note_array[k][2]) <= at:
			k += 1
		if at < Rhythia.start_offset:
			continue
		var pos := Vector2(float(g[1]), -float(g[2]))
		if hr: pos = ((pos - Vector2(1, -1)) * hr_spread) + Vector2(1, -1)
		if mirror_x: pos.x = 2 - pos.x
		if mirror_y: pos.y = (-pos.y) - 2
		if Rhythia.mod_flip_right or Rhythia.mod_flip_left:
			var rp: Vector2 = Rhythia.flip_note_xy(pos.x, -pos.y)
			pos = Vector2(rp.x, -rp.y)
		var c: Color = colors[(k + j) % ncolors] if not colors.empty() else Color(1, 1, 1)
		var gsp: float = float(g[3]) if g.size() > 3 else 1.0
		_gh_nsv_min = min(_gh_nsv_min, gsp)
		_ghosts.append([pos, at, c, Transform(basis, Vector3(pos.x, pos.y, 4)), 0.0, gsp])
	print("[ghost] %d ghost notes" % _ghosts.size())

func _ghost_layer(over: MultiMeshInstance, n: int) -> MultiMeshInstance:
	var src: MultiMesh = over.multimesh
	var mmi := MultiMeshInstance.new()
	mmi.name = "Ghosts"
	var mm := MultiMesh.new()
	mm.transform_format = src.transform_format
	mm.color_format = src.color_format
	mm.custom_data_format = src.custom_data_format
	mm.mesh = src.mesh
	mm.instance_count = n
	mm.visible_instance_count = 0
	mmi.multimesh = mm
	mmi.material_override = over.material_override
	mmi.cast_shadow = over.cast_shadow
	mmi.layers = over.layers
	over.add_child(mmi)
	return mmi

# the same mesh and look as the notes' (a skin can change them during the song)
static func _ghost_sync(mmi: MultiMeshInstance, over: MultiMeshInstance):
	if mmi.multimesh.mesh != over.multimesh.mesh:
		mmi.multimesh.mesh = over.multimesh.mesh
	if mmi.material_override != over.material_override:
		mmi.material_override = over.material_override

func _draw_ghosts():
	if _mm_notes == null:
		_keep_multimeshes()
	if _gh_mmi == null:
		_gh_mmi = _ghost_layer(_n_notes, int(min(_ghosts.size(), 64)))
	_ghost_sync(_gh_mmi, _n_notes)
	if asq and _gh_asq == null:
		_gh_asq = _ghost_layer(_n_asq, _gh_mmi.multimesh.instance_count)
	if _gh_asq != null:
		_ghost_sync(_gh_asq, _n_asq)
	# (the song went back: from the start again)
	if _gh_first > 0 and _gh_first <= _ghosts.size() and float(_ghosts[_gh_first - 1][1]) > _draw_ms:
		_gh_first = 0
	while _gh_first < _ghosts.size() and float(_ghosts[_gh_first][1]) <= _draw_ms:
		_gh_first += 1
	var mm: MultiMesh = _gh_mmi.multimesh
	var n := 0
	for i in range(_gh_first, _ghosts.size()):
		var g: Array = _ghosts[i]
		var gbase: float = _f_approach_speed * ((float(g[4]) - _f_sv_now) if _sv != null else (float(g[1]) - _draw_ms)) / 1000
		var dist: float = gbase * float(g[5]) # (its own SV)
		if _f_approach_sign == 1 and dist > _f_spawn_dist:
			if gbase * _gh_nsv_min > _f_spawn_dist:
				break # (in time order: the rest are further still)
			continue
		if _f_approach_sign == -1 and (dist < -50 or dist > 0.1):
			continue
		if n >= mm.instance_count:
			if mm.instance_count >= _ghosts.size() or mm.instance_count >= 16384:
				break
			# (more at once than there are slots: twice as many, filled again next pass)
			var more: int = int(min(mm.instance_count * 2, _ghosts.size()))
			mm.instance_count = more
			if _gh_asq != null:
				_gh_asq.multimesh.instance_count = more
			mm.visible_instance_count = 0
			return
		var pos: Vector2 = g[0]
		var nt: Transform = g[3]
		nt.origin.z = -dist
		if _f_mod_360:
			nt.origin = Vector3(pos.x - 1, pos.y + 1, -dist)
		if _f_spin:
			nt.basis = _f_spin_basis * nt.basis
		var alpha: float = _f_opacity
		if fade_in_enabled or fade_out_enabled:
			var fi: float = 1.0
			var fo: float = 1.0
			if fade_in_enabled:
				fi = (pow(linstep(fade_in_start, fade_in_end, dist), 1.3)) * _f_opacity
			if fade_out_enabled:
				fo = ((1 - fade_out_base) + (pow(linstep(fade_out_end, fade_out_start, dist), 1.3) * fade_out_base)) * _f_opacity
			alpha = min(fi, fo)
		if _f_lut:
			var lx: float = clamp(alpha, 0.0, 1.0) * 64.0
			var li: int = int(lx)
			alpha = lerp(alpha_lut[li], alpha_lut[int(min(li + 1, 64))], lx - li)
		var col: Color = g[2]
		mm.set_instance_transform(n, nt)
		mm.set_instance_color(n, Color(col.r, col.g, col.b, col.a * alpha))
		if _gh_asq != null:
			var sc = (linstep(0, _f_spawn_dist, dist) + 0.6) * 0.4
			var at := Transform().scaled(Vector3(sc, sc, sc))
			at.origin = nt.origin
			if not _f_va_follow:
				at.origin.z = 0
			_gh_asq.multimesh.set_instance_transform(n, at)
			if _f_ghost:
				_gh_asq.multimesh.set_instance_color(n, Color(1, 1, 1, alpha))
			else:
				_gh_asq.multimesh.set_instance_color(n, Color(1, 1, 1, pow(linstep(_f_spawn_dist, 0, dist), 1.7)))
		n += 1
	mm.visible_instance_count = n
	if _gh_asq != null:
		_gh_asq.multimesh.visible_instance_count = n

func sort_note_nodes(a, b):
	return a.notems < b.notems

func sort_note_queue(a, b):
	if a[2] == b[2]:
		return String(a) < String(b)
	return a[2] < b[2]

# in_order: the list is already in sort_note_queue's order (a .sspm map as
# its file was read: Song.read_markers sorts by the same rule)
func spawn_notes(note_array: Array, in_order: bool = false):
	# (in time order, and by sort_note_queue's rule among notes at the same
	# time, exactly as sort_custom left them: Song.sort_timed gets there without
	# calling a script function millions of times on a big map)
	if not in_order:
		Song.sort_timed(note_array, 2, self, "sort_note_queue", -1, true)

	var nscale = 0.45 * Rhythia.note_size * (Rhythia.note_hitbox_size / 1.14)
	if Rhythia.mod_hard_mode:
		nscale *= Rhythia.HARD_MODE_SCALE
	note_transform_scale = Vector3(nscale, nscale, nscale)

	next_ms = note_array[0][2]
	for data in note_array:
		if data[2] >= Rhythia.start_offset:
			next_ms = data[2]
			break
	var colorset: Array = Rhythia.selected_colorset.colors
	# Everything that is the same for every note is worked out once, here,
	# instead of once per note (a map with a million notes spent most of its
	# loading in this loop). Each note comes out exactly as before.
	var ncolors: int = colorset.size()
	var colors := []
	for c in colorset:
		colors.append(Rhythia.note_color(c))
	var start_offset: float = Rhythia.start_offset
	var hr: bool = Rhythia.hr_on()
	var hr_spread: float = Rhythia.hr_spread() if hr else 1.0
	var mirror_x: bool = Rhythia.mod_mirror_x
	var mirror_y: bool = Rhythia.mod_mirror_y
	# (the Chaos mod's own offset per note; without Chaos nothing reads it, so
	# its two random numbers a note aren't drawn)
	var chaos: bool = Rhythia.mod_chaos
	var no_chaos := Vector2.ZERO
	var basis: Basis = Transform().scaled(note_transform_scale).basis
	var rot: bool = Rhythia.mod_flip_right or Rhythia.mod_flip_left
	var plain: bool = not hr and not mirror_x and not mirror_y and not chaos and not rot
	# (a Chromia map's ghost notes take their turn in the colorset like any
	# note: the colors go round the real and ghost notes together, in time
	# order (a real note first at the same time), so nothing gives them away)
	var gl: Array = _ghost_list()
	var gi := 0
	var ngh: int = gl.size()
	var nsv_map: Dictionary = _note_sv_map()
	var has_nsv: bool = not nsv_map.empty()
	_nsv = PoolRealArray()
	_nsv_min = 1.0
	for i in range(note_array.size()):
		var data: Array = note_array[i]
		while gi < ngh and float(gl[gi][0]) < float(data[2]):
			gi += 1
		if data[2] < start_offset:
			continue
		if has_nsv:
			var sp: float = float(nsv_map.get(_nsv_key(float(data[2]), float(data[0]), float(data[1])), 1.0))
			_nsv.append(sp)
			_nsv_min = min(_nsv_min, sp)
		var x: float = data[0]
		var y: float = -data[1]
		if plain:
			notes.append([Vector2(x, y), data[2], Globals.NSTATE_ACTIVE, colors[(i + gi) % ncolors], no_chaos, Transform(basis, Vector3(x, y, 4))])
			continue
		var pos := Vector2(x, y)
		var chaos_offset := no_chaos
		if chaos:
			chaos_offset = Vector2(
				chaos_rng.randf_range(-1, 1),
				chaos_rng.randf_range(-1, 1)
			).normalized() * 2
		if hr: pos = ((pos - Vector2(1, -1)) * hr_spread) + Vector2(1, -1) # (Harder Rock: wider)
		if mirror_x: pos.x = 2 - pos.x
		if mirror_y: pos.y = (-pos.y) - 2
		if rot:
			var rp: Vector2 = Rhythia.flip_note_xy(pos.x, -pos.y)
			pos = Vector2(rp.x, -rp.y)
		notes.append([pos, data[2], Globals.NSTATE_ACTIVE, colors[(i + gi) % ncolors], chaos_offset, Transform(basis, Vector3(pos.x, pos.y, 4))])

	_setup_ghosts(gl, note_array, colors, basis, hr, hr_spread, mirror_x, mirror_y)
	_setup_sv()
	var last_ms = note_array[-1][2]
	var inst_count = max(35, ceil(10000 * (float(notes.size()) / float(last_ms))))
	_mm_count = int(inst_count)
	_n_notes.multimesh.instance_count = _mm_count
	if asq:
		_n_asq.multimesh.instance_count = inst_count
	if Rhythia.note_spawn_effect:
		# same slots as the notes (it was left at 0: ~180 errors at every song start)
		_n_spawn.multimesh.instance_count = inst_count

	# The play tracker (Settings Generator) watches every note about to come,
	# each frame. On a map this big or this dense that alone lags, and there
	# is nothing to learn from it: it sits this song out.
	if _tracker != null and is_instance_valid(_tracker) and (notes.size() > 40000 or float(notes.size()) / max(float(last_ms) / 1000.0, 1.0) > 60.0):
		_tracker.set_process(false)
		_tracker = null

	# the parts of the song you could skip (level XP leaves them out, skipped or
	# not: Savia.record_play_stats). The same rule as the skip button: a gap of
	# over 5 s before a note can be skipped up to 1 s + 1 s x speed before it.
	var gaps := []
	var gap_from: float = -100000.0
	for n in note_array:
		var at: float = float(n[2])
		if at - gap_from > 5000:
			var gap_to: float = at - 1000.0 - 1000.0 * speed_multi
			if gap_to > max(gap_from, 0.0):
				gaps.append([max(gap_from, 0.0), gap_to])
		gap_from = at
	Rhythia.song_skippable = gaps
	Rhythia.song_note_total = notes.size()

	notes_loaded = true
	_coop_setup()
	_coop_replay_setup()
	call_deferred("reposition_notes", true)

# --- co-op (a co-op lobby: LobbyManager.coop_on) ------------------------------------
# Up to 100 players, one play: hits and misses go to everyone (LobbyManager.send_coop),
# so the score and combo are shared. Each player has a slot (LobbyManager.coop_slot:
# the players' peer ids in order, 0 first). How the notes are shared:
#   any:       any cursor can hit any note (a miss waits COOP_ANY_GRACE_MS
#              for someone else's hit)
#   alternate: the notes go round the players: note i is slot i % players'
#   sides:     like any, with each cursor kept to its part of the grid. Two
#              players: a half each (the middle column is for both). Three or
#              more: a column each (slot % 3), shared by the players it falls to
# In alternate the others' notes are see-through and theirs to judge.
# The others' cursors are drawn too, a moment behind (their positions come
# with the song time they were at: drawn at yours, less _coop_lag: more in a
# big lobby, whose cursors come less often: LobbyManager.coop_gap_ms).
const COOP_ANY_GRACE_MS := 220.0
const COOP_WAIT_MS := 1500.0
const COOP_CURSOR_LAG_MS := 120.0
const COOP_VIDEO_YOU := Color(1.0, 0.44, 0.72) # (a co-op video: your notes)
const COOP_VIDEO_THEM := Color(0.45, 0.85, 1.0) # (and the others', the color of the first one's cursor)
const COOP_VIDEO_CURSORS := 8 # (a co-op video keeps the paths of this many others at most)
var _coop_track := {}
var _coop_rcurs := [] # (a co-op video: [{pts, node}], the others' whole paths)
var _coop := false
var _coop_split := false
var _coop_mode := "any"
var _coop_slot := 0
var _coop_n := 2
var _coop_lag := COOP_CURSOR_LAG_MS
var _coop_mine := PoolByteArray() # 1: your note (alternate)
var _coop_out_hits := []
var _coop_out_misses := []
var _coop_send_t := 0.0
var _coop_others := {} # peer id -> {pts: [ms, x, y, ...], node: Spatial, track: the video's copy of the path or null}

func _coop_setup():
	var lm = _lobby_manager if is_instance_valid(_lobby_manager) else null
	if lm == null or not lm.has_method("coop_on") or not lm.coop_on() or Rhythia.replaying or (Grid != null and Grid.spectating):
		return
	_coop = true
	_coop_mode = lm.coop_mode()
	_coop_split = _coop_mode == "alternate" # (Left / right: like Any note, with each cursor kept to its part)
	_coop_slot = lm.coop_slot()
	_coop_n = int(max(2, lm.coop_count()))
	_coop_lag = COOP_CURSOR_LAG_MS + float(lm.coop_gap_ms())
	if _coop_mode == "sides":
		if _coop_n <= 2:
			Rhythia.set_meta("coop_half", -1 if _coop_slot == 0 else 1) # (your half of the grid: Cursor._coop_wall)
		else:
			Rhythia.set_meta("coop_column", _coop_slot % 3) # (your column)
	_coop_mine = PoolByteArray()
	_coop_mine.resize(notes.size())
	for i in range(notes.size()):
		_coop_mine[i] = 1 if _coop_owner(i) == _coop_slot else 0
	if not lm.is_connected("coop_received", self, "_on_coop_received"):
		lm.connect("coop_received", self, "_on_coop_received")
	if not lm.is_connected("coop_partner_pts", self, "_on_coop_pts"):
		lm.connect("coop_partner_pts", self, "_on_coop_pts")
	_coop_others = {}
	# the co-op track, for Save video (VideoExport sends it with the replay):
	# the first other player's cursor (and up to COOP_VIDEO_CURSORS - 1 more
	# in "others") and the notes the others hit
	_coop_track = {"v": 1, "partner": lm.coop_partner_name(), "slot": _coop_slot, "mode": _coop_mode, "replay_id": "", "pts": [], "theirs": [], "others": []}
	Rhythia.set_meta("coop_track", _coop_track)
	Rhythia.trail("co-op: %s, %d players, you're player %d, %d of %d notes yours" % [_coop_mode, _coop_n, _coop_slot + 1, _coop_count_mine(), notes.size()])

func _coop_count_mine() -> int:
	var n := 0
	for v in _coop_mine:
		n += int(v)
	return n

func _coop_owner(i: int) -> int:
	if _coop_mode == "alternate":
		return i % _coop_n
	return _coop_slot # (any, sides: everyone's)

func _on_coop_received(_peer: int, hits: Array, misses: Array):
	if not _coop or not active:
		return
	for v in hits:
		var i := int(v)
		if i < 0 or i >= notes.size() or notes[i][2] != Globals.NSTATE_ACTIVE:
			continue
		notes[i][2] = Globals.NSTATE_HIT
		# (in your replay too: played back, their notes are hit as they were)
		if Rhythia.record_replays and Rhythia.replay != null and not Rhythia.replaying:
			Rhythia.replay.note_hit(i)
		if not _coop_track.empty():
			_coop_track.theirs.append(i)
		if Rhythia.play_hit_snd and _frame_hit_snd < HIT_SOUNDS_PER_FRAME:
			_frame_hit_snd += 1
			SFXManager.play_hitsfx(notes[i][5])
		emit_signal("hit", notes[i][3])
		get_parent().hit(notes[i][3])
	if not _coop_split:
		return # (any: everyone judges every note, a miss is a miss for all)
	for v in misses:
		var i := int(v)
		if i < 0 or i >= notes.size() or notes[i][2] != Globals.NSTATE_ACTIVE:
			continue
		notes[i][2] = Globals.NSTATE_MISS
		if Rhythia.record_replays and Rhythia.replay != null and not Rhythia.replaying:
			Rhythia.replay.note_miss(i)
		get_parent().miss(notes[i][3])

# another player of the round: their cursor (made the first time they move)
func _coop_other(peer: int) -> Dictionary:
	if _coop_others.has(peer):
		return _coop_others[peer]
	var lm = _lobby_manager if is_instance_valid(_lobby_manager) else null
	var pname: String = lm.coop_peer_name(peer) if lm != null else "Player"
	var k: int = _coop_others.size()
	var o := {"pts": [], "node": _make_coop_cursor(pname, _coop_color(k)), "track": null}
	# (the video: the first one's path is the track's own, then a few more)
	if not _coop_track.empty():
		if k == 0:
			_coop_track.partner = pname
			o.track = _coop_track.pts
		elif k < COOP_VIDEO_CURSORS:
			var tp := []
			_coop_track.others.append({"name": pname, "pts": tp})
			o.track = tp
	_coop_others[peer] = o
	return o

func _on_coop_pts(peer: int, pts: Array):
	if not _coop:
		return
	var o: Dictionary = _coop_other(peer)
	var cp: Array = o.pts
	for k in range(0, pts.size() - 2, 3):
		var t := float(pts[k])
		var n: int = cp.size()
		if n >= 3 and t <= float(cp[n - 3]):
			if t < float(cp[n - 3]) - 2000.0:
				cp.clear() # (their song went back: a restart)
			else:
				continue
		cp.append(t)
		cp.append(float(pts[k + 1]))
		cp.append(float(pts[k + 2]))
	while cp.size() > 600:
		for _j in range(3):
			cp.pop_front()
	# (the whole path for the video, a point every 15 ms at most)
	if typeof(o.track) == TYPE_ARRAY:
		var tp: Array = o.track
		if String(_coop_track.replay_id) == "" and Rhythia.replay != null:
			_coop_track.replay_id = String(Rhythia.replay.id)
		for k in range(0, pts.size() - 2, 3):
			var t := float(pts[k])
			var tn: int = tp.size()
			if tn >= 3 and t < float(tp[tn - 3]) + 15.0:
				continue
			tp.append(stepify(t, 0.1))
			tp.append(stepify(float(pts[k + 1]), 0.001))
			tp.append(stepify(float(pts[k + 2]), 0.001))

func _coop_frame(delta: float):
	# what you hit and missed, to the others (a few times a second is plenty)
	_coop_send_t += delta
	if _coop_send_t >= 0.03 and (not _coop_out_hits.empty() or not _coop_out_misses.empty()):
		_coop_send_t = 0.0
		var lm = _lobby_manager if is_instance_valid(_lobby_manager) else null
		if lm != null:
			while not _coop_out_hits.empty() or not _coop_out_misses.empty():
				var h: Array = _coop_out_hits.slice(0, min(63, _coop_out_hits.size() - 1)) if not _coop_out_hits.empty() else []
				var m: Array = _coop_out_misses.slice(0, min(63, _coop_out_misses.size() - 1)) if not _coop_out_misses.empty() else []
				for _j in range(h.size()):
					_coop_out_hits.pop_front()
				for _j in range(m.size()):
					_coop_out_misses.pop_front()
				lm.send_coop(h, m)
		else:
			_coop_out_hits.clear()
			_coop_out_misses.clear()
	# their cursors, where they were a moment ago in the song
	var show: bool = _coop_cursor_alpha() > 0.001 # (0%: hidden, Settings > Cursor)
	for o in _coop_others.values():
		_coop_place(o.node, o.pts, ms - _coop_lag, show)

# a cursor at its path's point for song time t (between two points: part way)
func _coop_place(node, cp: Array, t: float, show: bool):
	if node == null or not is_instance_valid(node):
		return
	var n: int = cp.size()
	if n < 3:
		node.visible = false
		return
	var x: float = float(cp[n - 2])
	var y: float = float(cp[n - 1])
	if t < float(cp[n - 3]):
		for k in range(n - 6, -1, -3):
			var t0 := float(cp[k])
			if t0 <= t:
				var t1 := float(cp[k + 3])
				var f: float = clamp((t - t0) / max(t1 - t0, 0.001), 0.0, 1.0)
				x = lerp(float(cp[k + 1]), float(cp[k + 4]), f)
				y = lerp(float(cp[k + 2]), float(cp[k + 5]), f)
				break
	node.visible = show
	node.transform.origin = Vector3(x, y, _n_cursor.transform.origin.z)

func _coop_hide_cursors():
	for o in _coop_others.values():
		if o.node != null and is_instance_valid(o.node):
			o.node.visible = false

# the others' cursor colors: the first one blue (as with two players), then
# hues spread round the wheel
func _coop_color(k: int) -> Color:
	if k <= 0:
		return COOP_VIDEO_THEM
	return Color.from_hsv(fmod(0.53 + k * 0.618034, 1.0), 0.55, 1.0)

# Save video of a co-op play (the Game view: WebReplay puts the track in
# "replay_coop"): your notes in one color and the others' in another, and the
# others' cursors moving as they did. (Their hits are in the replay itself.)
func _coop_replay_setup():
	if not Rhythia.replaying or not Rhythia.has_meta("replay_coop"):
		return
	var d = Rhythia.get_meta("replay_coop")
	if not (d is Dictionary) or not (d.get("pts", null) is Array):
		return
	var theirs := {}
	for v in d.get("theirs", []):
		theirs[int(v)] = true
	for i in range(notes.size()):
		notes[i][3] = COOP_VIDEO_THEM if theirs.has(i) else COOP_VIDEO_YOU
	_coop_rcurs = [{"pts": d.pts, "node": _make_coop_cursor(Globals.s(d.get("partner", "Partner")), _coop_color(0))}]
	var others = d.get("others", [])
	if others is Array:
		for o in others:
			if o is Dictionary and o.get("pts", null) is Array and _coop_rcurs.size() < COOP_VIDEO_CURSORS:
				_coop_rcurs.append({"pts": o.pts, "node": _make_coop_cursor(Globals.s(o.get("name", "Player")), _coop_color(_coop_rcurs.size()))})

func _coop_replay_frame():
	for rc in _coop_rcurs:
		_coop_replay_place(rc.node, rc.pts)

func _coop_replay_place(node, rp: Array):
	if node == null or not is_instance_valid(node) or rp.size() < 6:
		return
	var n: int = rp.size() / 3
	# the last point at or before now (halving the list each step)
	var lo := 0
	var hi := n - 1
	if ms <= float(rp[0]):
		hi = 0
	while lo < hi:
		var mid: int = (lo + hi + 1) / 2
		if float(rp[mid * 3]) <= ms:
			lo = mid
		else:
			hi = mid - 1
	var k: int = lo * 3
	var x: float = float(rp[k + 1])
	var y: float = float(rp[k + 2])
	if lo + 1 < n:
		var t0: float = float(rp[k])
		var t1: float = float(rp[k + 3])
		var f: float = clamp((ms - t0) / max(t1 - t0, 0.001), 0.0, 1.0)
		x = lerp(x, float(rp[k + 4]), f)
		y = lerp(y, float(rp[k + 5]), f)
	node.visible = true
	node.transform.origin = Vector3(x, y, _n_cursor.transform.origin.z)

# Settings > Cursor > Co-op Partner Cursor (yours only: 0 hides them)
func _coop_cursor_alpha() -> float:
	return clamp(float(Rhythia.partner_cursor_opacity), 0.0, 1.0)

# another player's cursor: your cursor's shape, tinted, with their name over it
func _make_coop_cursor(partner_name: String, tint: Color) -> Spatial:
	var cur := Spatial.new()
	cur.name = "CoopCursor"
	var src = _n_cursor.get_node_or_null("Mesh")
	if src is MeshInstance and src.mesh != null:
		var m := MeshInstance.new()
		m.mesh = src.mesh
		m.transform = src.transform
		var mat = src.material_override
		if mat == null:
			mat = src.get_surface_material(0)
		if mat == null and src.mesh.get_surface_count() > 0:
			mat = src.mesh.surface_get_material(0)
		if mat is SpatialMaterial:
			mat = mat.duplicate()
			mat.flags_transparent = true
			mat.albedo_color = Color(tint.r, tint.g, tint.b, _coop_cursor_alpha())
		if mat != null:
			m.material_override = mat
		cur.add_child(m)
	var label := Label3D.new()
	label.text = partner_name
	label.pixel_size = 0.012 # (the default font, 16 px: about a fifth of a grid square)
	label.billboard = SpatialMaterial.BILLBOARD_ENABLED
	label.modulate = Color(lerp(tint.r, 1.0, 0.3), lerp(tint.g, 1.0, 0.3), lerp(tint.b, 1.0, 0.3), min(0.9, _coop_cursor_alpha() + 0.1))
	label.outline_modulate = Color(0, 0, 0, 0.8)
	label.transform.origin = Vector3(0, 0.35, 0.01)
	label.no_depth_test = true
	cur.add_child(label)
	cur.visible = false
	add_child(cur)
	return cur

func _on_networked_skip(target_ms: float):
	# (the host's skip is for those still playing. Watching someone, the time
	# comes from them (HUD.gd): moved here too, the notes between where you
	# see them and the skip were counted as gone and never showed, the music
	# jumped, and a skip went in your own replay after you'd failed.)
	if not active or (Grid != null and Grid.spectating):
		return
	prev_ms = ms
	if Rhythia.record_replays:
		Rhythia.replay.store_sig(rms, Globals.RS_SKIP)
	ms = target_ms
	_count_skipped(prev_ms, ms)
	emit_signal("ms_change", ms)
	do_note_queue()
	if (ms + Rhythia.music_offset) >= Rhythia.start_offset:
		_n_music.play((ms + Rhythia.music_offset) / 1000)
		music_started = true

var _tracker = null # PlayTracker: how you play, for the Settings Generator

# Time played (Savia.gd's lifetime stats) leaves out the empty parts you skip:
# the song's time each skip jumps over (from the start you picked on) is added up here
func _count_skipped(from_ms: float, to_ms: float):
	var start := float(Rhythia.start_offset)
	Rhythia.song_skipped_ms += max(0.0, max(to_ms, start) - max(from_ms, start))

func _ready():
	Rhythia.song_skipped_ms = 0.0
	Rhythia.song_skippable = []
	Rhythia.song_note_total = 0
	Rhythia.start_log("note spawner")
	load("res://scripts/game/PlayTracker.gd").attach(self)
	_tracker = get_node_or_null("PlayTracker")
	# a Chromia map's lyrics (ChromiaMap.gd); checked first, so that nothing
	# wrong with it can stop the rest of the song from being set up
	var lyr = load("res://scripts/game/Lyrics.gd")
	if lyr != null and lyr.can_instance():
		lyr.attach(self)
	# and its arrows on the screen (Arrows.gd)
	var arw = load("res://scripts/game/Arrows.gd")
	if arw != null and arw.can_instance():
		arw.attach(self)
	# auto deafen in Discord while you play (AutoDeafen.gd: it checks your filters)
	var adf = load("res://scripts/game/AutoDeafen.gd")
	if adf != null and adf.can_instance():
		adf.watch(self)
	load("res://scripts/ui/TouchIndicator.gd").for_replay() # shows the recorded fingers (also on computers)
	var lobby_manager = get_node_or_null("/root/LobbyManager")
	if lobby_manager != null:
		lobby_manager.connect("skip_triggered", self, "_on_networked_skip")
	if Rhythia.do_note_pushback:
		grid_pushback = pushback_defaults.do_pushback
	else:
		grid_pushback = pushback_defaults.never

	# (co-op: the host's hit window for everyone, LobbyManager.coop_hitwindow.
	# Each player's own let one with a wider window, or one scaled with speed,
	# hit notes the others couldn't)
	var hw_base: float = Rhythia.get("hitwindow_ms")
	var hw_speed: bool = Rhythia.speed_hitwindow
	if lobby_manager != null and lobby_manager.has_method("coop_hitwindow") and lobby_manager.coop_on() and not Rhythia.replaying and not (Grid != null and Grid.spectating):
		var hw: Array = lobby_manager.coop_hitwindow()
		hw_base = float(hw[0])
		hw_speed = bool(hw[1])
	hit_window = hw_base * (speed_multi if hw_speed else 1.0)

	if Rhythia.mod_harderrock:
		hit_window = hit_window * 0.7
	elif Rhythia.mod_hardrock:
		hit_window = hit_window * 0.8

	$Note.speed_multi = speed_multi
	_n_music.pitch_scale = speed_multi * replay_view_speed
	# (the material is shared between songs: without a border picture the
	# default goes back, not whichever was on last, e.g. before spectating)
	var border_mat = $Outer.get("material/0")
	if not border_mat.has_meta("default_tex"):
		border_mat.set_meta("default_tex", border_mat.albedo_texture)
	var border_tex = Rhythia.get_selected_border_texture()
	border_mat.albedo_texture = border_tex if border_tex != null else border_mat.get_meta("default_tex")
	border_mat.albedo_color = Rhythia.border_color

	if AudioServer.get_bus_effect_count(AudioServer.get_bus_index("Music")) > 0:
		AudioServer.remove_bus_effect(AudioServer.get_bus_index("Music"), 0)
	if Rhythia.retain_song_pitch and not speed_multi == 1.0:
		var shift = AudioEffectPitchShift.new()
		shift.pitch_scale = 1.0 / speed_multi
		AudioServer.add_bus_effect(AudioServer.get_bus_index("Music"), shift)
	$Miss.stream = Rhythia.miss_snd

	$Miss2D.stream = Rhythia.miss_snd

	SFXManager.setup()


	if not Rhythia.replaying and Rhythia.record_replays:
		Rhythia.replay = Replay.new()
		Rhythia.replay.start_recording(Rhythia.selected_song)
		Rhythia.note_replay_started()
		load("res://scripts/game/TouchRecorder.gd").attach(self) # fingers, for the touch indicator in replays

	chaos_rng.seed = hash(Rhythia.selected_song.id)
	earthquake_rng.seed = hash(Rhythia.selected_song.id)


	if Rhythia.mod_ghost:
		fade_out_enabled = true
		fade_out_start = ((18.0 / 50) * approach_rate)
		fade_out_end = ((6.0 / 50.0) * approach_rate)

	elif Rhythia.half_ghost:
		# (from Half Ghost Start, 240 ms before the note by default: it was
		# always 12/50 of a second; faded fully at a quarter of it, as before)
		var hg_s: float = clamp(float(Rhythia.half_ghost_ms), 20.0, 2000.0) / 1000.0
		fade_out_enabled = true
		fade_out_start = hg_s * approach_rate
		fade_out_end = hg_s * 0.25 * approach_rate
		fade_out_base = clamp(Rhythia.half_ghost_strength, 0.1, 1.0)

	if Rhythia.mod_nearsighted:
		fade_in_enabled = true
		fade_in_start = ((30.0 / 50.0) * approach_rate)
		fade_in_end = ((5.0 / 50.0) * approach_rate)
	else:
		fade_in_enabled = Rhythia.get("fade_length") != 0
		if Rhythia.get("fade_length") != 0:
			fade_in_start = Rhythia.get("spawn_distance")
			fade_in_end = Rhythia.get("spawn_distance") * (1.0 - Rhythia.get("fade_length"))


	_n_notes.multimesh = MultiMesh.new()
	_n_notes.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_n_notes.multimesh.color_format = MultiMesh.COLOR_FLOAT
	_mm_count = 1
	_n_notes.multimesh.instance_count = 1
	if asq:
		_n_asq.multimesh = MultiMesh.new()
		_n_asq.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		_n_asq.multimesh.color_format = MultiMesh.COLOR_8BIT
		_n_asq.multimesh.mesh = QuadMesh.new()
		_n_asq.multimesh.mesh.size = Vector2(3.35, 3.35)
		_n_asq.multimesh.mesh.surface_set_material(0, asq_mat)
		_n_asq.multimesh.instance_count = 1
	else:
		_n_asq.visible = false


	var note_mesh = Rhythia.selected_mesh
	Rhythia.start_log("note mesh: %s" % note_mesh.path)
	var mesh: Mesh
	if "user://" in note_mesh.path or not note_mesh.path.begins_with("res://"):
		var m = ObjParse.load_obj(note_mesh.path)
		if m != null:
			mesh = _double_sided(m) # imported meshes may face away from the camera
			notes_two_layers = true
		else:
			mesh = load("res://assets/blocks/rounded.obj")
	else:
		mesh = load(note_mesh.path)
	if mesh == null or mesh.get_surface_count() == 0:
		mesh = load("res://assets/blocks/rounded.obj")


	var img = Globals.imageLoader.load_if_exists("user://note")
	if img:
		note_solid_mat.set_shader_param("image", img)
		note_transparent_mat.set_shader_param("image", img)
		note_solid_mat.set_shader_param("use_image", true)
		note_transparent_mat.set_shader_param("use_image", true)

	mesh.surface_set_material(0, note_solid_mat)
	if mesh.get_surface_count() > 1:
		mesh.surface_set_material(1, note_transparent_mat)
	if mesh.get_surface_count() > 2:
		mesh.surface_set_material(2, note_solid_mat)

	_n_notes.multimesh.mesh = mesh

	Rhythia.start_log("note effects (hit %s, miss %s)" % [Rhythia.show_hit_effect, Rhythia.show_miss_effect])
	_setup_note_effects()
	Rhythia.start_log("notes ready")


	yield(get_tree(), "idle_frame")
	Rhythia.trail("song start: warming note effects")
	_warm_note_effects()
	_n_notes.multimesh.set_instance_color(0, Color(0, 0, 0, 0))
	_n_notes.multimesh.set_instance_transform(0, Transform())
	if asq:
		_n_asq.multimesh.set_instance_color(0, Color(0, 0, 0, 0))
		_n_asq.multimesh.set_instance_transform(0, Transform())
	if Rhythia.note_spawn_effect:
		_n_spawn.multimesh.set_instance_transform(0, Transform(Basis(), Vector3(0, 0, 10)))
		_n_spawn.multimesh.set_instance_color(0, Color(0, 0, 0, 0))
	$Note.visible = true
	$Note.transform.origin = Vector3(0, 0, -400)
	yield(get_tree(), "idle_frame")
	$Note.visible = false












var music_started: bool = false
const cursor_offset = Vector3(1, -1, 0)
onready var cam: Camera = get_node("../..").get_node("Camera")
var hlpower = (0.1 * Rhythia.get("parallax"))
var _no_delay: bool = Rhythia.no_delay_active()
# Android phones: touches come in on another thread and wait in a list. The
# engine used to empty it once a frame, AFTER drawing, so a touch that arrived
# while a frame waited for the screen was first used a whole frame later
# (project.godot now has it emptied before each frame's scripts instead:
# input_devices/buffering/agile_event_flushing). The ones that arrive while
# this frame's scripts run are taken in here and in Cursor._process, just
# before the cursor is placed and drawn.
var _late_touch: bool = OS.has_feature("Android") and Rhythia.device("mobile") and not Rhythia.vr and not Rhythia.replaying
onready var Grid = get_node("../HUD")

func do_half_lock():
	var cursorpos
	if Grid.spectating and Grid.spectate_cursor != null:
		cursorpos = Grid.spectate_cursor.transform.origin
		if Rhythia.follow_drift_cursor:
			cursorpos += Grid.spectate_drift # (their buffer cursor, with their settings on)
	else:
		cursorpos = _n_cursor.transform.origin
		if Rhythia.follow_drift_cursor:
			cursorpos += $Cursor/Mesh2.transform.origin
	var centeroff = cursorpos - cursor_offset
	var hlm = 0.25
	var uim = Rhythia.get("ui_parallax") * 0.1
	var grm = Rhythia.get("grid_parallax") * 0.1
	cam.transform.origin = Vector3(
		centeroff.x * hlpower * hlm, centeroff.y * hlpower * hlm, 3.75
	)
	Grid.transform.origin = Vector3(
		-centeroff.x * hlm * uim, -centeroff.y * hlm * uim, Grid.transform.origin.z
	)
	transform.origin = Vector3(
		-(centeroff.x * hlm * grm) - 1, -(centeroff.y * hlm * grm) + 1, 0
	)

var sh: Vector2 = Vector2(-0.5, -0.5)
var edgec: float = 0
func do_spin():
	var centeroff
	if Grid.spectating and Grid.spectate_cursor != null:
		centeroff = Grid.spectate_cursor.transform.origin - cursor_offset
	else:
		centeroff = get_node("../..").get_node("SpinPos").global_transform.origin + cursor_offset
		var cx = centeroff.x
		var cy = -centeroff.y
		cx = clamp(cx, (0 + sh.x + edgec), (3 + sh.x - edgec))
		cy = clamp(cy, (0 + sh.y + edgec), (3 + sh.y - edgec))
		centeroff.x = cx - cursor_offset.x
		centeroff.y = -cy - cursor_offset.y

	var hlm = 0.25
	var uim = Rhythia.get("ui_parallax") * 0.1
	var grm = Rhythia.get("grid_parallax") * 0.1
	Grid.transform.origin = Vector3(
		-centeroff.x * hlm * uim, -centeroff.y * hlm * uim, Grid.transform.origin.z
	)
	transform.origin = Vector3(
		-(centeroff.x * hlm * grm) - 1, -(centeroff.y * hlm * grm) + 1, 0
	)

# VR: the cursor goes where the pointer beam meets the grid's plane, worked out
# from the controller's pose this frame (not last frame's physics ray), and
# moved like a PC cursor (move_cursor_abs: same edge limits, drift cursor,
# replay position). The grid stays still: the PC parallax settings move the
# grid and notes with the cursor for a flat camera, which in VR only made the
# notes slide away from where you point.
# Hitboxes like on PC (Settings > VR, on by default): your hand is closer to
# the grid than your eyes (about 30-40 cm), so a hitbox takes a bigger turn of
# the wrist to cross than it looks like it should, and feels bigger than on
# PC. The cursor's offset from the point straight in front of the controller
# is scaled by eye distance / hand distance: turning the controller by an
# angle then moves the cursor as far as that angle looks from your eyes.
# Moving the hand sideways still moves the cursor 1:1.
# Settings > VR > Aim sensitivity scales how far the cursor goes from the
# grid's centre for how far you point from it (1 = exactly where you point).
# The beam is bent to end on the cursor when either changes where it goes.
func do_vr_cursor():
	transform.origin = Vector3(-1, 1, 0)
	Grid.transform.origin = Vector3(0, 0, Grid.transform.origin.z)
	if Rhythia.replaying:
		return # the replay moves the cursor
	var ray: RayCast = Rhythia.vr_player.primary_ray
	var from: Vector3 = ray.global_transform.origin
	var dir: Vector3 = ray.global_transform.basis.xform(ray.cast_to).normalized()
	# the grid's plane (z = 0 here, facing you)
	var plane_n: Vector3 = global_transform.basis.z.normalized()
	var plane_p: Vector3 = global_transform.origin
	var denom: float = dir.dot(plane_n)
	if abs(denom) < 0.0001:
		return
	var t: float = (plane_p - from).dot(plane_n) / denom
	if t < 0.0:
		return # pointing away from the grid
	var hit: Vector3 = from + dir * t
	var local: Vector3 = to_local(hit)
	var eyes_k := _vr_eye_scale(from, plane_p, plane_n)
	if eyes_k != 1.0:
		var foot: Vector3 = to_local(from - plane_n * (from - plane_p).dot(plane_n))
		local = foot + (local - foot) * eyes_k
	var sens: float = Rhythia.vr_sensitivity
	if abs(sens - 1.0) > 0.001:
		var centre := Vector3(1, -1, 0)
		local = centre + (local - centre) * sens
	_n_cursor.move_cursor_abs(Vector2(local.x, -local.y))
	if ray.has_method("set_target"):
		# the beam bends onto the cursor with an aim sensitivity, or when it's
		# locked to the grid (Settings > VR > Pointer): then it never points
		# past the grid's edges, it stops where the cursor stops
		# (locked: a thin second beam still shows where you really point)
		var bend: bool = abs(sens - 1.0) > 0.001 or eyes_k != 1.0 or Rhythia.vr_lock_beam
		ray.set_target(to_global(_n_cursor.transform.origin) if bend else null, Rhythia.vr_lock_beam)

# eye distance / hand distance to the grid's plane (1 when off or odd)
func _vr_eye_scale(hand: Vector3, plane_p: Vector3, plane_n: Vector3) -> float:
	if not Rhythia.vr_aim_from_eyes or Rhythia.vr_player == null:
		return 1.0
	var head = Rhythia.vr_player.get("head")
	if not (head is Spatial):
		return 1.0
	var hand_d: float = (hand - plane_p).dot(plane_n)
	var eye_d: float = (head.global_transform.origin - plane_p).dot(plane_n)
	if hand_d < 0.3 or eye_d <= hand_d:
		return 1.0 # (hand level with or in front of your eyes: nothing to correct)
	return clamp(eye_d / hand_d, 1.0, 1.6)

func comma_sep(number):
	var string = str(number)
	var mod = string.length() % 3
	var res = ""

	for i in range(0, string.length()):
		if i != 0 and i % 3 == mod:
			res += ","
		res += string[i]

	return res

var spawn_ms_dist: float = ((max(Rhythia.get("spawn_distance") / Rhythia.get("approach_rate"), 0.6) * 1000) + 500)

func do_note_queue():
	pass











var rec_t: float = 0
var rms: float = 0
var rec_interval: float = 12
var pause_state: float = 0
# how long unpausing takes (hold pause; the song goes back this much and plays
# up to where you paused): 0.75 s, or 0.25 s with Blox Saber (replays the same:
# the mod is in the replay)
func _unpause_s() -> float:
	return 0.25 if Rhythia.mod_blox_saber else 0.75
var pause_cooldown: float = 0
var pause_ms: float = 0
var replay_unpause: bool = false
var can_skip: bool = ((next_ms - prev_ms) > 5000) and (next_ms >= max(ms + (3000 * speed_multi), 1100 * speed_multi))
var ms_offset: float = 0

var replay_sig: Array = []
var last_usec = OS.get_ticks_usec()

var viewer_paused: bool = false
var replay_view_speed: float = 1.0

func set_replay_view_speed(v: float):
	replay_view_speed = v
	if Rhythia.replaying:
		_n_music.pitch_scale = speed_multi * replay_view_speed

func set_viewer_paused(p: bool):
	viewer_paused = p
	if not Rhythia.replaying: return
	if p:
		_n_music.stop()
	elif (ms + Rhythia.music_offset) >= Rhythia.start_offset:
		_n_music.play((ms + Rhythia.music_offset) / 1000.0)
		music_started = true

func _first_note_index_after(target_ms: float) -> int:
	# (the notes are in time order: halved down to the spot instead of walked
	# from the first note, which took a moment on a map with a million of them)
	var lo := 0
	var hi: int = notes.size()
	while lo < hi:
		var mid: int = (lo + hi) / 2
		if notes[mid][1] > target_ms:
			hi = mid
		else:
			lo = mid + 1
	return lo

func _resolve_seek_state(target_rms: float) -> Dictionary:
	var speed = speed_multi
	var sim_ms: float = Rhythia.start_offset - (Rhythia.lead_in_ms * speed)
	var sim_rms: float = 0.0
	var paused: bool = false
	var pause_anchor_ms: float = sim_ms
	for t in Rhythia.replay.get_all_triggers():
		var t_rms: float = t[0]
		if t_rms > target_rms:
			break
		if not paused:
			sim_ms += (t_rms - sim_rms) * speed
		sim_rms = t_rms
		match t[1]:
			Globals.RS_PAUSE:
				paused = true
				pause_anchor_ms = sim_ms
			Globals.RS_FINISH_UNPAUSE, Globals.RS_CANCEL_UNPAUSE:
				paused = false
			Globals.RS_SKIP:
				var idx = _first_note_index_after(sim_ms)
				var next_note_ms: float = notes[idx][1] if idx < notes.size() else sim_ms
				sim_ms = next_note_ms - 1000 - (1000 * speed)
	if not paused:
		sim_ms += (target_rms - sim_rms) * speed
	return {"ms": sim_ms, "rms": target_rms, "paused": paused, "pause_ms": pause_anchor_ms}

func seek_to_rms(target_rms: float):
	if not Rhythia.replaying or Rhythia.replay.autoplayer or Rhythia.replay.sv == 1: return
	target_rms = clamp(target_rms, 0, Rhythia.replay.end_ms)
	var state = _resolve_seek_state(target_rms)
	ms = state.ms
	rms = state.rms
	pause_state = -1 if state.paused else 0
	pause_ms = state.pause_ms
	replay_unpause = false
	viewer_paused = true

	current_note = notes.size()
	var found_cutoff: bool = false
	for i in range(notes.size()):
		if notes[i][1] <= ms:
			notes[i][2] = Globals.NSTATE_HIT if Rhythia.replay.should_hit(i) else Globals.NSTATE_MISS
		else:
			notes[i][2] = Globals.NSTATE_ACTIVE
			if not found_cutoff:
				current_note = i
				found_cutoff = true

	Rhythia.replay.reset_signal_cursor_to(rms)
	get_parent()._recompute_score_state(notes, current_note)

	emit_signal("ms_change", ms)
	emit_signal("timer_update", ms, false)
	_n_music.stop()
	music_started = false

	last_reposition_ms = -10000
	reposition_notes(true)

func _set_rec_interval(delta: float):
	var newpos = _n_cursor.transform.origin
	var diff = last_cursor_position.distance_to(newpos) / delta

	var min_interval = 30
	var max_interval = 144
	match Rhythia.record_limit:
		1:
			min_interval = 60
			max_interval = 240
	if Engine.target_fps != 0:
		max_interval = min(max_interval, Engine.target_fps)
		min_interval = min(min_interval, max_interval)
	var target_interval = min_interval + ((diff / 12) * (max_interval - min_interval))
	var new_interval = rec_interval
	if rec_interval != target_interval:
		match Rhythia.record_mode:
			0:
				new_interval = target_interval
			1:
				if target_interval > rec_interval: new_interval += (target_interval - rec_interval) * (delta / 0.2)
				else: new_interval += (target_interval - rec_interval) * (delta / 2)
			2:
				if target_interval > rec_interval: new_interval += (target_interval - rec_interval) * (delta / 2)
				else: new_interval = target_interval
	rec_interval = clamp(new_interval, min_interval, max_interval)

	last_cursor_position = newpos

const AUTO_SKIP_AFTER := 0.6 # seconds
var _auto_skip_t := 0.0

func _process(delta: float):
	if not notes_loaded: return

	# Experimental No Delay: mouse movement that came in while this frame was
	# being started is taken in now, before the camera and hits use the cursor
	if _no_delay or _late_touch:
		Input.flush_buffered_events()
	var u = OS.get_ticks_usec()
	delta = float(u - last_usec) / 1000000.0
	last_usec = u
	# making a video (Save video, RenderCapture.gd): exactly one video frame of song time
	# (a frame that wasn't drawn, e.g. the window minimized, isn't in the video: the song waits)
	if Rhythia.render_fps > 0:
		delta = 1.0 / float(Rhythia.render_fps) if Rhythia.render_step_ok else 0.0
	_frame_delta = delta

	if Rhythia.vr:
		do_vr_cursor()
		_n_cursor.trail_after_move() # (the trail from where the cursor is now, not from last frame's place)
	elif Grid != null and ((Grid.spectating and Grid.vr_view_on()) or Grid.replay_vr_on()):
		# watching someone in VR with their settings: their head is the camera,
		# and the grid stays still as it does in VR
		transform.origin = Vector3(-1, 1, 0)
		Grid.transform.origin = Vector3(0, 0, Grid.transform.origin.z)
		Grid.apply_vr_view(cam)
		if Grid.replay_vr_on():
			Grid.zoom_vr_view(cam)
	elif Rhythia.spin_now(): do_spin()
	else: do_half_lock()
	_set_rec_interval(delta)

	var lobby_manager = _lobby_manager if is_instance_valid(_lobby_manager) else null
	if lobby_manager != null and lobby_manager.broadcasting() and active and not (Grid != null and Grid.spectating):
		# every frame's cursor position goes in the next update (spectators
		# get them all, a few at a time: LobbyManager.live_sample)
		lobby_manager.live_sample(ms, _n_cursor.transform.origin.x, _n_cursor.transform.origin.y)
		_live_send_timer += delta
		if _live_send_timer >= lobby_manager.LIVE_STATE_SEND_INTERVAL:
			_live_send_timer = fmod(_live_send_timer, lobby_manager.LIVE_STATE_SEND_INTERVAL) # even spacing
			var cursor_pos = _n_cursor.transform.origin
			var energy_pct = (get_parent().energy / get_parent().max_energy) if get_parent().max_energy > 0 else 0.0
			var lvl_progress_pct = get_parent().lvl_progress / 10.0
			var drift := Vector2.ZERO
			var m2 = _n_cursor.get_node_or_null("Mesh2")
			if Rhythia.enable_drift_cursor and m2 != null and m2.visible:
				drift = Vector2(m2.transform.origin.x, m2.transform.origin.y)
			lobby_manager.send_live_state(cursor_pos.x, cursor_pos.y, get_parent().combo, get_parent().combo_level, energy_pct, lvl_progress_pct, ms, _vr_pose_for_spectators() if Rhythia.vr else null, pause_state != 0, drift)

	if not _coop_rcurs.empty() and notes_loaded:
		_coop_replay_frame()
	if _coop and active and notes_loaded and not (Grid != null and Grid.spectating):
		_coop_frame(delta)
	elif _coop:
		# (you failed and now watch someone: your cursor shows theirs, so the
		# others' cursors, which stopped following them, go)
		_coop_hide_cursors()
	if active and notes_loaded:
		can_skip = ((next_ms - prev_ms) > 5000) and (next_ms >= max(ms + (3000 * speed_multi), 1100 * speed_multi)) and (_mm_visible <= 1)

		_n_cursor.can_switch_move_modes = (ms < Rhythia.music_offset)

		if Rhythia.replaying and not Rhythia.replay.autoplayer and Rhythia.replay.sv != 1 and Rhythia.render_fps == 0 and Input.is_action_just_pressed("pause"):
			set_viewer_paused(not viewer_paused)

		if not Rhythia.replaying:
			# Auto Skip (Settings > Gameplay): the skip happens by itself once
			# the break has been skippable for AUTO_SKIP_AFTER (so the last
			# note's hit is seen, not cut off). Playing alone only.
			var auto_skip := false
			if Rhythia.auto_skip and can_skip and pause_state == 0 and not (lobby_manager != null and (lobby_manager.lobby_active or lobby_manager.watch_mode)):
				_auto_skip_t += delta
				auto_skip = _auto_skip_t >= AUTO_SKIP_AFTER
			else:
				_auto_skip_t = 0.0
			if Input.is_action_just_released("pause"):
				if pause_state > 0:
					pause_state = -1
					ms = pause_ms
					if Rhythia.record_replays:
						Rhythia.replay.store_sig(rms, Globals.RS_CANCEL_UNPAUSE)
					emit_signal("ms_change", ms)
					_n_music.stop()
			elif Input.is_action_just_pressed("pause") or auto_skip:
				if pause_state == 0 and can_skip:
					_auto_skip_t = 0.0
					var in_lobby = lobby_manager != null and lobby_manager.lobby_active
					if in_lobby and not lobby_manager.is_host:
						pass
					elif in_lobby and lobby_manager.is_host:
						var target_ms = next_ms - 1000 - (1000 * speed_multi)
						lobby_manager.trigger_skip(target_ms)
					else:
						prev_ms = ms
						if Rhythia.record_replays:
							Rhythia.replay.store_sig(rms, Globals.RS_SKIP)
						ms = next_ms - 1000 - (1000 * speed_multi)
						_count_skipped(prev_ms, ms)
						emit_signal("ms_change", ms)
						do_note_queue()
						# the music goes there too, as with a lobby skip (left to the
						# music sync, it played on from before the skip for a moment,
						# and for good with Disable Desync on)
						if (ms + Rhythia.music_offset) >= Rhythia.start_offset:
							_n_music.play((ms + Rhythia.music_offset) / 1000)
							music_started = true
				else:
					var in_lobby = lobby_manager != null and lobby_manager.lobby_active
					if in_lobby:
						pass
					elif pause_state == 0 and ((ms > (1000 * speed_multi) or (Rhythia.mod_blox_saber and ms > 0)) and ms < get_parent().last_ms) and (pause_cooldown == 0 or Rhythia.mod_blox_saber) and not Rhythia.disable_pausing:
						print("PAUSED AT MS %.0f" % ms)
						if Rhythia.record_replays:
							Rhythia.replay.store_pause(rms)
						Rhythia.song_end_pause_count += 1
						pause_state = -1
						emit_signal("ms_change", ms)
						pause_ms = ms
						_n_music.stop()
						get_parent().combo_level = 1
						get_parent().lvl_progress = 0
						get_parent().update_hud()
					elif pause_state != 0:
						if Rhythia.record_replays:
							Rhythia.replay.store_sig(rms, Globals.RS_START_UNPAUSE)
						pause_state = 1
						ms = pause_ms - (pause_state * (_unpause_s() * 1000 * speed_multi))
						emit_signal("ms_change", ms)
						_n_music.volume_db = Rhythia.music_volume_db - 30 # (fades back in to your music volume)
						# with the audio offset, like every other play() here (it was left out,
						# so after unpausing the music was off by music_offset)
						_n_music.play(max(ms + Rhythia.music_offset, 0) / 1000)
			if Input.is_action_pressed("pause") and pause_state > 0:
				var prev_state = pause_state
				pause_state = max(pause_state - (delta / _unpause_s()), 0)
				_n_music.volume_db = min(_n_music.volume_db + (delta * 30 * 0.75 / _unpause_s()), Rhythia.music_volume_db)
				if pause_state == 0:

					if (prev_state != pause_state) and Rhythia.record_replays:
						Rhythia.replay.store_sig(rms, Globals.RS_FINISH_UNPAUSE)
					_n_music.volume_db = Rhythia.music_volume_db # (was 0: louder than your Music Volume after every unpause)
					pause_state = 0
					pause_cooldown = 1
			elif pause_state == 0:
				pause_cooldown = max(pause_cooldown - delta, 0)
		elif Rhythia.replay.sv != 1 and not viewer_paused:
			var should_pause: bool = false
			var should_giveup: bool = false
			var should_skip: bool = false
			var just_started_unpause: bool = false
			var just_cancelled_unpause: bool = false
			var should_end_unpause: bool = false
			# A signal is acted on the first frame after its time: rms has run
			# past it by up to a frame (much more on a slow browser), while the
			# song time it sets is fixed. Without making up for that, the
			# cursor (which follows rms) was ahead of the notes for the rest
			# of the replay after a skip or a pause.
			var skip_lag := 0.0
			var pause_lag := 0.0
			var unpause_lag := 0.0
			if replay_sig.size() != 0:
				print(replay_sig)
			for s in replay_sig:
				var lag: float = max(0.0, rms - float(s[0]))
				if s[1] == Globals.RS_PAUSE:
					should_pause = true
					pause_lag = lag
				elif s[1] == Globals.RS_GIVEUP: should_giveup = true
				elif s[1] == Globals.RS_SKIP:
					should_skip = true
					skip_lag = lag
				elif s[1] == Globals.RS_START_UNPAUSE:
					just_started_unpause = true
					replay_unpause = true
					unpause_lag = lag
				elif s[1] == Globals.RS_CANCEL_UNPAUSE:
					just_cancelled_unpause = true
					replay_unpause = false
				elif s[1] == Globals.RS_FINISH_UNPAUSE:
					should_end_unpause = true

			if should_skip:
				var prev_ms = ms
				if Rhythia.record_replays:
					Rhythia.replay.store_sig(rms, Globals.RS_SKIP)
				ms = next_ms - 1000 - (1000 * speed_multi) + skip_lag * speed_multi
				emit_signal("ms_change", ms)
				do_note_queue()
				if (ms + Rhythia.music_offset) >= Rhythia.start_offset:
					_n_music.play((ms + Rhythia.music_offset) / 1000)
					if not music_started:
						Rhythia.trail("music started")
					music_started = true
			if just_cancelled_unpause:
				pause_state = -1
				ms = pause_ms
				Rhythia.replay.store_sig(rms, Globals.RS_CANCEL_UNPAUSE)
				emit_signal("ms_change", ms)
				_n_music.stop()
			elif should_pause:
				print("PAUSED AT MS %.0f" % ms)
				if Rhythia.record_replays:
					Rhythia.replay.store_sig(rms, Globals.RS_PAUSE)
				Rhythia.song_end_pause_count += 1
				pause_state = -1

				ms -= pause_lag * speed_multi # (where the song was when they paused)
				emit_signal("ms_change", ms)
				pause_ms = ms
				_n_music.stop()
				get_parent().combo_level = 1
				get_parent().lvl_progress = 0
				get_parent().update_hud()
			elif just_started_unpause:


				pause_state = 1
				ms = pause_ms - (pause_state * (_unpause_s() * 1000 * speed_multi)) + unpause_lag * speed_multi
				emit_signal("ms_change", ms)
				_n_music.volume_db = Rhythia.music_volume_db - 30 # (fades back in to your music volume)
				_n_music.play((ms + Rhythia.music_offset) / 1000)
			if replay_unpause and pause_state >= 0:
				pause_state = max(pause_state - (delta / _unpause_s()), 0)
				_n_music.volume_db = min(_n_music.volume_db + (delta * 30 * 0.75 / _unpause_s()), Rhythia.music_volume_db)
				if should_end_unpause:

					_n_music.volume_db = Rhythia.music_volume_db
					pause_state = 0
					replay_unpause = false # (done: it kept raising the music past your volume)
			if should_giveup: get_parent().end(Globals.END_GIVEUP)

		if not viewer_paused:
			var view_mult: float = replay_view_speed if Rhythia.replaying else 1.0
			rms += delta * 1000 * view_mult
			rec_t += delta
			var unpause_input: bool = Input.is_action_pressed("pause") and not Rhythia.replaying
			if pause_state == 0 or (pause_state > 0 and (unpause_input or replay_unpause)):
				ms += delta * 1000 * speed_multi * view_mult
				emit_signal("ms_change", ms)
				do_note_queue()
				if (ms + Rhythia.music_offset) >= Rhythia.start_offset and not music_started:
					_n_music.play((ms + Rhythia.music_offset) / 1000)
					if not music_started:
						Rhythia.trail("music started")
					music_started = true

			if Rhythia.replaying:
				replay_sig = Rhythia.replay.get_signals(rms)

			emit_signal("timer_update", ms, can_skip)

			# music sync: put right only when it has really drifted. The playback
			# position only moves when the sound is mixed (in bursts on a busy
			# Quest at the start of a song), so one late reading restarted the
			# song (an audible hitch) over and over in the first seconds. Now:
			# not just after it started, and only when it's off for a while.
			if _music_settle > 0.0:
				_music_settle -= delta
			if _n_music.playing and not Rhythia.disable_desync and _music_settle <= 0.0:
				var playback_pos: float = _n_music.get_playback_position() * 1000.0
				var limit: float = (150.0 if Rhythia.vr else 100.0) * max(speed_multi * view_mult, 1.0)
				if abs(playback_pos - (ms + Rhythia.music_offset)) > limit:
					_music_off_t += delta
				else:
					_music_off_t = 0.0
				if _music_off_t >= 0.12:
					_music_off_t = 0.0
					_music_settle = 0.5
					Rhythia.trail("music re-synced (%d ms off)" % int(playback_pos - (ms + Rhythia.music_offset)))
					if Rhythia.desync_alerts:
						Globals.notify(
							Globals.NOTIFY_WARN,
							"Audio was desynced by %.2f ms, correcting." % [playback_pos - (ms + Rhythia.music_offset)],
							"Music Sync Correction"
						)
					_n_music.play((ms + Rhythia.music_offset) / 1000.0)

		_new_frame_budget()
		var rn_res: bool = _reposition_timed()
		if not Rhythia.replaying and Rhythia.record_replays:
			var should_write_pos: bool = rn_res
			var ri = 1 / round(max(32, rec_interval))
			if pause_state == -1: ri /= 3
			if rn_res or rec_t >= ri:
				rec_t = 0
				should_write_pos = true
				Rhythia.replay.store_cursor_pos(rms, _n_cursor.rpos.x, _n_cursor.rpos.y)
			# VR: head and hands too (about 33 a second): watched on a computer or
			# the website, the replay shows the hands, the beam and what the
			# headset saw. Always, connected or not. (It used to wait for the
			# server to say it takes them: a play made offline, or while the
			# connection was down, had none, and played back like a flat one.
			# Every server takes them now.)
			if Rhythia.vr and Rhythia.replay.wants_vr_sample(rms):
				var pose = _vr_pose_for_spectators()
				if pose is Array:
					Rhythia.replay.store_vr(rms, pose)

		if Rhythia.rainbow_grid:
			$Outer.get("material/0").albedo_color = Color.from_hsv(Rhythia.rainbow_t * 0.1, 0.65, 1)
	elif Grid != null and Grid.spectating and notes_loaded:
		_spectate_music()
		emit_signal("timer_update", ms, false)
		_new_frame_budget()
		_reposition_timed()

# VR: where your head and hands are (next to the game, so a spectator can put
# them in their own scene): which hand points (0 right, 1 left), then head,
# left hand, right hand, each as position x y z + rotation x y z w.
func _vr_pose_for_spectators():
	var p = Rhythia.vr_player
	if p == null or not is_instance_valid(p) or p.head == null or p.left_hand == null or p.right_hand == null:
		return null
	var ref: Transform = get_parent().global_transform.affine_inverse()
	var out := [1.0 if Rhythia.vr_left_handed else 0.0]
	for n in [p.head, p.left_hand, p.right_hand]:
		var t: Transform = ref * n.global_transform
		var q := Quat(t.basis.orthonormalized())
		for v in [t.origin.x, t.origin.y, t.origin.z, q.x, q.y, q.z, q.w]:
			out.append(stepify(v, 0.0001))
	return out

# Spectating: ms comes from the watched player (HUD.gd), the music keeps up.
# It plays at the song's own speed and pitch, as it always did; when the
# playback clock (a few percent off while its delay settles, HUD.gd) has
# drifted from it by more than ~120 ms, it's put back in place.
func _spectate_music():
	if Grid != null and Grid.get("spec_paused"):
		if music_started:
			_n_music.stop()
			music_started = false # (starts again where they are when they go on)
		return
	# (always the song's own speed: following the playback clock's few percent
	# changed its pitch, and a pitch shift to undo that made it sound flat)
	var want_pitch: float = max(speed_multi * replay_view_speed, 0.05)
	if abs(_n_music.pitch_scale - want_pitch) > 0.002:
		_n_music.pitch_scale = want_pitch
	var at: float = ms + Rhythia.music_offset
	if at >= Rhythia.start_offset:
		if not music_started:
			_n_music.play(at / 1000.0)
			music_started = true
		elif _n_music.playing and abs(_n_music.get_playback_position() * 1000.0 - at) > 120.0 * max(speed_multi, 1.0):
			_n_music.play(at / 1000.0)
	elif music_started:
		_n_music.stop()
		music_started = false


# Adds a back-facing copy of every triangle, so an imported .obj shows up even
# when its faces were exported pointing the other way.
func _double_sided(src: Mesh) -> Mesh:
	if not (src is ArrayMesh):
		return src
	var out := ArrayMesh.new()
	for i in range(src.get_surface_count()):
		var arr: Array = src.surface_get_arrays(i)
		var verts = arr[Mesh.ARRAY_VERTEX]
		if verts == null or verts.size() == 0 or arr[Mesh.ARRAY_INDEX] != null:
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			out.surface_set_material(out.get_surface_count() - 1, src.surface_get_material(i))
			continue
		var n: int = verts.size() - verts.size() % 3
		var nv := PoolVector3Array(verts)
		var has_n: bool = arr[Mesh.ARRAY_NORMAL] != null and arr[Mesh.ARRAY_NORMAL].size() == verts.size()
		var has_uv: bool = arr[Mesh.ARRAY_TEX_UV] != null and arr[Mesh.ARRAY_TEX_UV].size() == verts.size()
		var nn := PoolVector3Array(arr[Mesh.ARRAY_NORMAL]) if has_n else PoolVector3Array()
		var nuv := PoolVector2Array(arr[Mesh.ARRAY_TEX_UV]) if has_uv else PoolVector2Array()
		for t in range(0, n, 3):
			for k in [0, 2, 1]:
				nv.append(verts[t + k])
				if has_n: nn.append(-arr[Mesh.ARRAY_NORMAL][t + k])
				if has_uv: nuv.append(arr[Mesh.ARRAY_TEX_UV][t + k])
		var out_arr := []
		out_arr.resize(Mesh.ARRAY_MAX)
		out_arr[Mesh.ARRAY_VERTEX] = nv
		if has_n: out_arr[Mesh.ARRAY_NORMAL] = nn
		if has_uv: out_arr[Mesh.ARRAY_TEX_UV] = nuv
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out_arr)
		out.surface_set_material(out.get_surface_count() - 1, src.surface_get_material(i))
	return out

func _load_note_effect(effect, miss: bool) -> Spatial:
	if effect == null or not (effect is NoteEffect) or effect.path == "": return null
	var scene = load(effect.path)
	if not (scene is PackedScene): return null
	var inst = scene.instance()
	if not (inst is Spatial) or not inst.has_method("spawn"):
		if inst: inst.free()
		return null
	if inst.has_method("setup"): inst.setup(effect.id, miss)
	inst.visible = false
	add_child(inst) # hidden template; freed with the NoteManager
	return inst

func _setup_note_effects():
	if Rhythia.show_hit_effect and not Rhythia.visual_mode:
		hitEffect = _load_note_effect(Rhythia.selected_hit_effect, false)
		if hitEffect: hit_id = Rhythia.selected_hit_effect.id
	if Rhythia.show_miss_effect:
		missEffect = _load_note_effect(Rhythia.selected_miss_effect, true)
		if missEffect: miss_id = Rhythia.selected_miss_effect.id

func _warm_note_effects():
	# spawn one copy where the camera draws it (far, behind the grid) so its
	# shaders / particles are made before the first note. (It was 400 away:
	# past the VR camera's 100, so in VR it was never drawn and the first hits
	# stalled while the headset made them.)
	var at := Vector3(0, 0, -60)
	if hitEffect != null and is_instance_valid(hitEffect):
		hitEffect.duplicate().spawn(get_parent(), at, Color(1, 1, 1), hit_id, false)
	if missEffect != null and is_instance_valid(missEffect):
		missEffect.duplicate().spawn(self, at, Color(1, 1, 1), miss_id, true)
	# copies made now, so the first hits don't copy the effect (VR most)
	call_deferred("_fill_fx_pools")

# Copies of the hit / miss effect (and the score popup) made at the start of
# the song, each played once where nobody sees it: tiny, far behind the grid.
# A copy costs most the first time it is used: it joins the scene and its
# particles are set up and handed to the graphics card. That used to happen in
# the middle of the song, whenever more effects were playing at once than ever
# before in it (two or three notes hit in one frame): one long frame each time,
# a small stutter, which a headset shows most. (Eight copies were made ahead,
# but not put in the scene, so even those cost their first use.)
# Three a frame while the song counts in; each goes to its pool when it has
# played, so the pools are full of ready copies by the first notes.
const FX_PREFILL_HIT := 24
const FX_PREFILL_MISS := 10
const FX_PREFILL_POPUP := 12
func _fill_fx_pools():
	var at := Vector3(0, 0, -60)
	var jobs := [[hitEffect, _hit_fx_pool, get_parent(), hit_id, false, FX_PREFILL_HIT], [missEffect, _miss_fx_pool, self, miss_id, true, FX_PREFILL_MISS]]
	if Rhythia.score_popup:
		jobs.append([scoreEffect, _score_fx_pool, get_parent(), 0, false, FX_PREFILL_POPUP])
	var made := 0
	for job in jobs:
		var pool: Array = job[1]
		for _i in range(int(job[5])):
			var tpl = job[0]
			if not is_inside_tree() or tpl == null or not is_instance_valid(tpl) or not is_instance_valid(job[2]):
				return
			var d = tpl.duplicate()
			if "_pool" in d:
				d._pool = pool
			if "_live" in d:
				d._live = _fx_live
			d.set_meta("warm", true)
			d.scale = Vector3(0.02, 0.02, 0.02)
			if tpl == scoreEffect:
				d.spawn(job[2], at, Color(1, 1, 1, 0), 0)
			else:
				d.spawn(job[2], at, Color(1, 1, 1), job[3], job[4])
			made += 1
			if made % 3 == 0:
				yield(get_tree(), "idle_frame")

func _exit_tree():
	SteadyRate.song_notes(_fs_count, _fs_in_step, _fs_rough_real, _fs_rough_drawn)
	# (copies made ahead for the pools that never went into the song: they have
	# no parent, so nothing else frees them. A copy that played and went back
	# to its pool still has its parent in the song, which frees it. Asking
	# "not in the tree" here was true for those too, since the song is leaving
	# the tree at this very moment: they were freed while their parent was busy
	# taking its children out, the parent kept pointing at them, and the game
	# crashed going back to the menu after a song with hits in it.)
	for pool in [_hit_fx_pool, _miss_fx_pool]:
		for c in pool:
			if is_instance_valid(c) and c.get_parent() == null:
				c.free()
		pool.clear()
	scoreEffect.queue_free()
	for n in noteCache:
		n.queue_free()
