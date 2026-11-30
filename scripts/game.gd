extends Node
## Global game state, autoloaded as "Game": assignments, observations,
## units on the ground, exposure and scoring. Scenes only listen to its signals.
##
## Coordinates: "EN" is a Vector2 of metres east (x) and north (y) of the tower.
## In the 3D world north is -Z, so EN (e, n) sits at Vector3(e, 0, -n).

signal log_line(who: String, text: String)
signal radio_traffic(message: Dictionary)
signal mission_started(assignment: Dictionary)
signal post_changed(post_id: String)
signal objectives_changed
signal orders_changed
signal mission_ended(result: Dictionary)
signal session_stopped
signal notepad_changed
signal data_card_changed
signal unit_destroyed(unit: Dictionary)
signal impacts(points: Array, radius: float)
signal aircraft_run_started(call_id: String, flight: String, aim: Vector2, heading: float, duration: float)
signal aircraft_run_cancelled(call_id: String)
signal tower_shaken(strength: float)

const GRID_ORIGIN := Vector2(-2000.0, -500.0)
const EXPOSURE_PER_TRANSMISSION := 12.0
const EXPOSURE_SHORT := 4.0
const END_DELAY := 5.0
const TOWER_LOST := "Tower knocked out"
const CARD_MOUNTS := ["printer", "map", "radio", "handboard"]
const MAX_REFERENCE_CARDS := 16
const PILOT_INK_DELAY_MS := 400
const PILOT_INK_LIFETIME_MS := 30000
const MAX_PENDING_PILOT_INK := 32
const MAX_SEEN_PILOT_INK := 256
const DEFAULT_CARD_OFFSETS := {
	"printer": Vector2(0.5, 0.5), "map": Vector2(0.82, 0.75),
	"radio": Vector2(0.5, 0.5), "handboard": Vector2(0.5, 0.82),
}

var aircraft: Dictionary = {}
var valley: Dictionary = {}
var landmarks: Array = []
var campaign: Campaign
var current_post: Dictionary = {}
var post_heading := 0.0
var assignment: Dictionary = {}
var grid_origin := GRID_ORIGIN

var rng := RandomNumberGenerator.new()
var radio: Radio
var radio_log: Array = []

var mission: Dictionary = {}
var running := false
var paused := false
var time_left := 0.0
var elapsed_time := 0.0
var tutorial_stage := 0
var exposure := 0.0
var transmissions := 0
var wind_from := 0.0
var wind_speed := 0.0
var flights_left: Array = []
var targets: Array = []
var friendlies: Array = []
var notepad: Dictionary = {}
var recorded_entries: Array[Dictionary] = []
var field_notes_text := ""
## Each serial owns one immutable printed snapshot and a movable placement.
var reference_cards: Dictionary = {}
var active_card_serial := -1
var reference_card_kind := "field"
## Active-card views keep the last printed/picked reference convenient to inspect.
var printed_card: Dictionary:
	get: return get_data_card().get("snapshot", {})
var card_mount: String:
	get: return str(get_data_card().get("mount", ""))
var card_offsets: Dictionary:
	get: return get_data_card().get("offsets", {})
var printed_card_stale: bool:
	get: return bool(get_data_card().get("stale", false))
var card_carried: bool:
	get: return not printed_card.is_empty() and card_mount == ""
var card_inserted: bool:
	get: return not printed_card.is_empty() and card_mount == "radio"
var card_status := "Record a bearing, range and grid to print a reference data card."
var last_impacts: Array = []

var _print_serial := 0
var _card_order := 0
var _next_note_id := 0
var _next_radio_log_id := 0
var _pending_pilot_ink: Dictionary = {}
var _seen_pilot_ink: Dictionary = {}

var _end_timer := -1.0
var _end_reason := ""
var _lesson_delay := -1.0


func _ready() -> void:
	rng.randomize()
	var a: Variant = _load_json("res://data/aircraft.json")
	if a is Dictionary:
		aircraft = a
	campaign = Campaign.new()
	current_post = campaign.default_post()
	valley = campaign.default_valley()
	landmarks = valley.get("landmarks", [])
	radio = Radio.new(self)
	radio.traffic.connect(_on_radio_traffic)
	radio.changed.connect(_prune_pilot_ink)
	_reset_reference_cards()


func _process(delta: float) -> void:
	_flush_pilot_ink()
	if running and not paused:
		tick(delta)


func _load_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		push_error("Missing data file: " + path)
		return null
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data == null:
		push_error("Could not parse data file: " + path)
	return data


# --- Coordinates -----------------------------------------------------------

static func grid_of(en: Vector2) -> String:
	var e := int(round((en.x - Game.grid_origin.x) / 10.0))
	var n := int(round((en.y - Game.grid_origin.y) / 10.0))
	return "%03d-%03d" % [clampi(e, 0, 999), clampi(n, 0, 999)]


static func en_of_grid(grid: String) -> Vector2:
	var parts := grid.split("-")
	if parts.size() != 2:
		return Vector2.ZERO
	return Vector2(
		parts[0].to_int() * 10.0 + Game.grid_origin.x,
		parts[1].to_int() * 10.0 + Game.grid_origin.y)


static func is_valid_grid(grid: String) -> bool:
	var parts := grid.split("-")
	if parts.size() != 2:
		return false
	for part in parts:
		if part.length() != 3 or not part.is_valid_int() or part != str(part.to_int()).pad_zeros(3):
			return false
	return true


static func en_from_polar(bearing_deg: float, range_m: float) -> Vector2:
	return Strike.dir_from_bearing(bearing_deg) * range_m


static func world_of(en: Vector2, y: float = 0.0) -> Vector3:
	return Vector3(en.x, y, -en.y)


# --- Mission flow ----------------------------------------------------------

func say(who: String, text: String) -> void:
	_append_log_line(who, text)


func _append_log_line(who: String, text: String, traffic: Dictionary = {}) -> void:
	_next_radio_log_id += 1
	var row := {"id": _next_radio_log_id, "who": who, "text": text}
	if not traffic.is_empty(): row.traffic = traffic.duplicate(true)
	radio_log.append(row)
	if radio_log.size() > 60:
		radio_log.pop_front()
	log_line.emit(who, text)


func _on_radio_traffic(message: Dictionary) -> void:
	# The operator's final words print immediately. Pilot ink waits for actual
	# audible playback; provider generation alone is never evidence of hearing.
	if str(message.get("kind", "")) == "pilot":
		if (message.get("receivers", []) as Array).is_empty() or not radio.is_message_current(message): return
		var id := str(message.get("id", ""))
		if id == "" or _seen_pilot_ink.has(id): return
		_prune_pilot_ink()
		if _pending_pilot_ink.size() >= MAX_PENDING_PILOT_INK:
			_pending_pilot_ink.erase(_pending_pilot_ink.keys()[0])
		_seen_pilot_ink[id] = true
		if _seen_pilot_ink.size() > MAX_SEEN_PILOT_INK:
			_seen_pilot_ink.erase(_seen_pilot_ink.keys()[0])
		_pending_pilot_ink[id] = {"message": message.duplicate(true), "print_at": -1,
			"expires_at": Time.get_ticks_msec() + PILOT_INK_LIFETIME_MS}
	else:
		_print_radio_message(message)
	radio_traffic.emit(message)


func _print_radio_message(message: Dictionary) -> void:
	_append_log_line(str(message.get("speaker", "RADIO")), str(message.get("text", "")), message)


func _prune_pilot_ink() -> void:
	var now := Time.get_ticks_msec()
	for id: String in _pending_pilot_ink.keys():
		var pending: Dictionary = _pending_pilot_ink[id]
		if now >= int(pending.expires_at) or not radio.is_message_current(pending.message):
			_pending_pilot_ink.erase(id)


func _pilot_ink_audible(message: Dictionary) -> bool:
	return not radio.monitoring_slots(message.get("channel", {})).is_empty()


## Main calls this only for the first audible playback, never synthesis success.
func radio_speech_started(message_id: String) -> void:
	_prune_pilot_ink()
	if not _pending_pilot_ink.has(message_id): return
	var pending: Dictionary = _pending_pilot_ink[message_id]
	if int(pending.print_at) < 0 and _pilot_ink_audible(pending.message):
		pending.print_at = Time.get_ticks_msec() + PILOT_INK_DELAY_MS


## Speech unavailable: retain the canonical reply on paper, without faking audio.
func radio_speech_failed(message_id: String) -> void:
	_prune_pilot_ink()
	if not _pending_pilot_ink.has(message_id): return
	var message: Dictionary = _pending_pilot_ink[message_id].message
	_pending_pilot_ink.erase(message_id)
	if _pilot_ink_audible(message): _print_radio_message(message)


func radio_speech_cancelled(message_id: String) -> void:
	_pending_pilot_ink.erase(message_id)


func _flush_pilot_ink() -> void:
	_prune_pilot_ink()
	var now := Time.get_ticks_msec()
	for id: String in _pending_pilot_ink.keys():
		var pending: Dictionary = _pending_pilot_ink[id]
		if int(pending.print_at) < 0 or now < int(pending.print_at): continue
		_pending_pilot_ink.erase(id)
		if _pilot_ink_audible(pending.message): _print_radio_message(pending.message)


func start_assignment(post_id: String, mission_id: String, seed: int = -1) -> bool:
	var bundle := campaign.launch(post_id, mission_id, seed)
	if bundle.is_empty(): return false
	if running: leave_assignment()
	assignment = {"post_id": post_id, "mission_id": mission_id, "seed": int(bundle.seed)}
	_install_post(bundle.post, bundle.valley)
	mission = (bundle.mission as Dictionary).duplicate(true)
	rng.seed = int(bundle.seed)
	_begin_mission()
	return true


func leave_assignment() -> void:
	running = false
	paused = true
	_pending_pilot_ink.clear()
	session_stopped.emit()


func _install_post(profile: Dictionary, definition: Dictionary) -> void:
	var changed := str(current_post.get("id", "")) != str(profile.id) or valley != definition
	current_post = profile.duplicate(true)
	post_heading = float(profile.get("heading_degrees", 0.0))
	valley = definition.duplicate(true)
	landmarks = valley.get("landmarks", [])
	var origin: Array = valley.get("grid_origin", [GRID_ORIGIN.x, GRID_ORIGIN.y])
	grid_origin = Vector2(float(origin[0]), float(origin[1]))
	if changed: post_changed.emit(str(profile.id))


func _begin_mission() -> void:
	_pending_pilot_ink.clear()
	_seen_pilot_ink.clear()
	time_left = float(mission.get("time_limit", 480.0))
	elapsed_time = 0.0
	tutorial_stage = 0
	_lesson_delay = -1.0
	exposure = 0.0
	transmissions = 0
	var wind: Dictionary = mission.get("wind", {})
	wind_from = float(wind.get("from", 0.0))
	wind_speed = float(wind.get("speed", 0.0))
	flights_left = (mission.get("flights", []) as Array).duplicate()
	targets = _make_units(mission.get("targets", []), false)
	friendlies = _make_units(mission.get("friendlies", []), true)
	last_impacts = []
	notepad = {}
	recorded_entries.clear()
	_next_note_id = 0
	field_notes_text = ""
	_reset_reference_cards()
	radio.reset(mission.get("air_nets", []),
		float(mission.get("ground_frequency", 47.3)),
		float(mission.get("tuning_tolerance", 0.0125)))
	_end_timer = -1.0
	_end_reason = ""
	mission["orders_notice"] = ""
	if is_tutorial(): mission["guidance"] = str(mission.tutorial_lessons[0].guidance)
	running = true
	paused = false
	mission_started.emit(assignment.duplicate(true))
	notepad_changed.emit()


func tick(delta: float) -> void:
	if not running:
		return
	elapsed_time += delta
	if not is_tutorial(): time_left = maxf(time_left - delta, 0.0)
	radio.tick(delta)
	if _end_timer >= 0.0:
		_end_timer -= delta
		if _end_timer <= 0.0:
			_finish()
		return
	if targets_alive() == 0 and not radio.has_active_calls():
		if is_tutorial() and tutorial_stage < tutorial_lesson_count() - 1:
			if _lesson_delay < 0.0:
				_lesson_delay = 8.0
				_set_orders_notice("TARGETS DESTROYED. NEXT LESSON PREPARING.")
			else:
				_lesson_delay -= delta
				if _lesson_delay <= 0.0: _advance_tutorial()
		else:
			if is_tutorial(): _set_orders_notice("ALL THREE LESSONS COMPLETE. REPORT FOLLOWS.")
			_schedule_end("Training complete" if is_tutorial() else "All targets destroyed", END_DELAY)
	elif not is_tutorial() and time_left <= 0.0:
		_schedule_end("Out of time", 1.0)
	elif not is_tutorial() and flights_left.is_empty() and not radio.has_active_calls():
		_schedule_end("No flights left", END_DELAY)


func is_tutorial() -> bool:
	return bool(mission.get("tutorial", false))


func tutorial_lesson_count() -> int:
	return (mission.get("tutorial_lessons", []) as Array).size() if is_tutorial() else 0


func _set_orders_notice(text: String) -> void:
	mission["orders_notice"] = text
	orders_changed.emit()


func _advance_tutorial() -> void:
	var lessons: Array = mission.tutorial_lessons
	var lesson: Dictionary = lessons[tutorial_stage + 1]
	tutorial_stage += 1
	_lesson_delay = -1.0
	for key: String in ["targets", "friendlies", "flights", "air_nets", "frequency", "radio_set", "radio_mode", "ground_frequency", "wind", "orders", "lesson_title", "guidance"]:
		mission[key] = lesson[key].duplicate(true) if lesson[key] is Array or lesson[key] is Dictionary else lesson[key]
	wind_from = float(mission.wind.from)
	wind_speed = float(mission.wind.speed)
	flights_left = (mission.flights as Array).duplicate()
	targets = _make_units(mission.targets, false)
	friendlies = _make_units(mission.friendlies, true)
	last_impacts.clear()
	radio.configure_contacts(mission.air_nets, float(mission.ground_frequency), float(mission.get("tuning_tolerance", 0.0125)))
	_invalidate_printed_card()
	_set_orders_notice("NEW TARGETS / AIR NETS UPDATED.")
	objectives_changed.emit()


func targets_alive() -> int:
	return _count_alive(targets)


func friendlies_alive() -> int:
	return _count_alive(friendlies)


func _count_alive(units: Array) -> int:
	var count := 0
	for unit in units:
		if unit.alive:
			count += 1
	return count


func _make_units(defs: Array, friendly: bool) -> Array:
	var out: Array = []
	for i in defs.size():
		var d: Dictionary = defs[i]
		out.append({
			"id": ("f" if friendly else "t") + str(i),
			"type": str(d.get("type", "infantry")),
			"en": Vector2(float(d.get("x", 0.0)), float(d.get("n", 0.0))),
			"alive": true,
			"friendly": friendly,
		})
	return out


func _schedule_end(reason: String, delay: float) -> void:
	_end_reason = reason
	_end_timer = delay


func _finish() -> void:
	leave_assignment()
	var total := targets.size()
	var destroyed := total - targets_alive()
	var lost := friendlies.size() - friendlies_alive()
	var score := 100.0 * destroyed / maxf(total, 1.0)
	score -= 40.0 * lost
	score -= 5.0 * maxf(transmissions - 4.0, 0.0)
	if _end_reason == TOWER_LOST:
		score -= 50.0
	var grade := "F"
	if score >= 95.0:
		grade = "A"
	elif score >= 75.0:
		grade = "B"
	elif score >= 50.0:
		grade = "C"
	elif score >= 25.0:
		grade = "D"
	if is_tutorial():
		score = 100.0
		grade = "OK"
	var result := {
		"reason": _end_reason,
		"destroyed": destroyed,
		"total": total,
		"friendly_losses": lost,
		"friendlies": friendlies.size(),
		"transmissions": transmissions,
		"score": int(round(score)),
		"grade": grade,
		"success": is_tutorial() or (destroyed * 2 >= total and lost == 0 and _end_reason != TOWER_LOST),
		"tutorial": is_tutorial(),
		"lessons_completed": tutorial_stage + 1 if is_tutorial() else 0,
		"last_mission": true,
	}
	if not assignment.is_empty():
		result.assignment = assignment.duplicate(true)
		result.post_id = str(current_post.id)
		result.assignment_seed = int(assignment.seed)
		campaign.record_result(str(assignment.post_id), str(assignment.mission_id), result, int(assignment.seed))
		var available := campaign.missions_for(str(assignment.post_id))
		result.last_mission = str(assignment.post_id) == Campaign.RANDOM_POST or (not available.is_empty() and str(available.back().id) == str(assignment.mission_id))
	mission_ended.emit(result)


# --- Target order and field notes -----------------------------------------------

func _reset_reference_cards() -> void:
	reference_cards.clear()
	_card_order = 0
	active_card_serial = -1
	reference_card_kind = "field"
	card_status = "Record a bearing, range and grid to print a reference data card."
	data_card_changed.emit()


func note_bearing(value: float) -> void:
	if is_nan(value) or is_inf(value):
		return
	var normalized := fposmod(value, 360.0)
	if notepad.has("bearing") and is_equal_approx(float(notepad.bearing), normalized):
		return
	_record_note("bearing", {"bearing": normalized})


func note_range(value: float) -> void:
	if is_nan(value) or is_inf(value):
		return
	var distance := maxf(value, 0.0)
	if notepad.has("range") and is_equal_approx(float(notepad.range), distance):
		return
	_record_note("range", {"range": distance})


func note_frequency(value: float, set_id: String, mode: String = "") -> void:
	set_id = set_id.strip_edges().to_upper()
	if is_nan(value) or is_inf(value) or not Radio.TYPE_DEFINITIONS.has(set_id):
		return
	var selected_mode := str(Radio.TYPE_DEFINITIONS[set_id].mode) if mode == "" else mode.to_upper()
	if selected_mode not in Radio.TYPE_DEFINITIONS[set_id].modes:
		return
	if notepad.get("frequency", -1.0) == value and notepad.get("radio_set", "") == set_id and notepad.get("mode", "") == selected_mode:
		return
	_record_note("frequency", {"frequency": value, "radio_set": set_id, "set_id": set_id, "mode": selected_mode})


func note_radio_memory(radio_id: String) -> bool:
	var description := radio.memory_description(radio_id)
	if description.is_empty():
		return false
	var key := "radio_memory_" + radio_id
	if notepad.get(key, {}) == description:
		return true
	_record_note(key, {key: description})
	return true


func recorded_radio_memories() -> Array[Dictionary]:
	var memories: Array[Dictionary] = []
	for id: String in Radio.RADIO_IDS:
		var key := "radio_memory_" + id
		if notepad.has(key): memories.append((notepad[key] as Dictionary).duplicate(true))
	return memories


## Preserve the clicked printed row verbatim; never interpret it as controls.
func note_radio_log_line(text: String, source_id: int = -1, part: int = 0) -> bool:
	if text.strip_edges() == "" or text.contains("\n") or text.contains("\r"):
		return false
	_record_note("radio_log", {"radio_log": text, "radio_log_source": source_id, "radio_log_part": part})
	return true


func note_plot(start_en: Vector2, end_en: Vector2) -> bool:
	if not start_en.is_finite() or not end_en.is_finite() or start_en.distance_to(end_en) < 0.01:
		return false
	var offset := end_en - start_en
	var plotted_grid := grid_of(end_en)
	_record_note("plot", {"bearing": fposmod(rad_to_deg(atan2(offset.x, offset.y)), 360.0),
		"range": offset.length(), "grid": plotted_grid, "plot_start": start_en, "plot_end": end_en})
	return true


func note_reading(key: String, value: float, label: String = "", unit: String = "") -> void:
	key = key.strip_edges()
	if key == "" or is_nan(value) or is_inf(value):
		return
	if key == "bearing":
		note_bearing(value)
		return
	if key == "range":
		note_range(value)
		return
	if key in ["frequency", "radio_set", "set_id", "mode", "grid", "plot_start", "plot_end"] or key.begins_with("radio_memory_") or key.begins_with("radio_log"):
		return
	if key == "wind_direction":
		value = fposmod(value, 360.0)
	if key == "time":
		value = floor(fposmod(value, 86400.0))
	if notepad.has(key) and is_equal_approx(float(notepad[key]), value):
		return
	_record_note(key, {key: value}, label, unit)


func _record_note(kind: String, values: Dictionary, label: String = "", unit: String = "") -> void:
	_next_note_id += 1
	var entry := {"id": _next_note_id, "kind": kind, "key": kind,
		"value": values.get(kind, values.duplicate(true)), "values": values.duplicate(true), "label": label, "unit": unit}
	entry["text"] = _entry_text(values, label, unit, kind)
	recorded_entries.append(entry)
	for key: String in values:
		notepad[key] = values[key]
	_invalidate_printed_card()
	notepad_changed.emit()


func _entry_text(values: Dictionary, label: String = "", unit: String = "", key: String = "") -> String:
	var parts: PackedStringArray = []
	if values.has("radio_log"):
		return str(values.radio_log)
	if key.begins_with("radio_memory_") and values.has(key):
		var memory: Dictionary = values[key]
		var identity := str(memory.radio_id)
		if str(memory.get("callsign", "")) != "": identity += " / " + str(memory.callsign).to_upper()
		return "%s / %s %.3f %s" % [identity, str(memory.type), float(memory.frequency), str(memory.mode)]
	if values.has("time"):
		parts.append("TIME " + format_time_of_day(float(values.time)))
	if values.has("bearing"):
		parts.append("BRG %05.1f°" % float(values.bearing))
	if values.has("range"):
		parts.append("RNG %d m" % int(round(float(values.range))))
	if values.has("elevation"):
		parts.append("ELE %+06.2f°" % float(values.elevation))
	if values.has("grid"):
		parts.append("GRID " + str(values.grid))
	if values.has("frequency"):
		parts.append("%.3f MHz / %s / %s" % [float(values.frequency), str(values.get("radio_set", "")), str(values.get("mode", ""))])
	if parts.is_empty() and values.has(key):
		parts.append("%s %.1f%s" % [label if label != "" else key.replace("_", " ").capitalize(), float(values[key]), " " + unit if unit != "" else ""])
	return "   /   ".join(parts)


static func format_time_of_day(seconds: float) -> String:
	var whole_seconds := int(floor(fposmod(seconds, 86400.0)))
	return "%02d:%02d:%02d" % [whole_seconds / 3600, (whole_seconds / 60) % 60, whole_seconds % 60]


func remove_recorded_entry(entry_id: int) -> bool:
	for index in recorded_entries.size():
		if int(recorded_entries[index].id) == entry_id:
			recorded_entries.remove_at(index)
			_rebuild_notepad()
			return true
	return false


func clear_note(key: String) -> void:
	var keys: Array[String] = [key]
	if key in ["frequency", "radio_set", "set_id", "mode"]:
		keys = ["frequency", "radio_set", "set_id", "mode"]
	if key in ["radio_log", "radio_log_source", "radio_log_part"]:
		keys = ["radio_log", "radio_log_source", "radio_log_part"]
	var changed := false
	for index in range(recorded_entries.size() - 1, -1, -1):
		var values: Dictionary = recorded_entries[index].values
		for field in keys:
			if values.has(field):
				values.erase(field)
				changed = true
		var measurements := values.keys().filter(func(field: Variant) -> bool: return str(field) not in ["plot_start", "plot_end", "radio_set", "set_id", "mode"])
		if measurements.is_empty():
			recorded_entries.remove_at(index)
		else:
			recorded_entries[index].text = _entry_text(values, str(recorded_entries[index].get("label", "")), str(recorded_entries[index].get("unit", "")), str(recorded_entries[index].kind))
			recorded_entries[index].value = values.get(str(recorded_entries[index].kind), values.duplicate(true))
	if changed:
		_rebuild_notepad()


func _rebuild_notepad() -> void:
	notepad = {}
	for entry in recorded_entries:
		for key: String in entry.values:
			notepad[key] = entry.values[key]
	_invalidate_printed_card()
	notepad_changed.emit()


func set_field_notes(text: String) -> void:
	text = text.left(2000)
	if field_notes_text == text:
		return
	field_notes_text = text
	_invalidate_printed_card()
	notepad_changed.emit()


func print_card_problem() -> String:
	if not running:
		return "Start a mission before preparing a data card."
	if reference_cards.size() >= MAX_REFERENCE_CARDS:
		return "The post has 16 reference cards. Right-click an older card to discard it before printing another."
	if reference_card_kind == "radio":
		return "Click a numbered radio memory to write it on the handboard." if recorded_radio_memories().is_empty() else ""
	if reference_card_kind != "field":
		return "Choose FIELD or RADIOS on the card printer."
	if not notepad.has("bearing"):
		return "Write the compass bearing on the handboard."
	if not notepad.has("range") or float(notepad.range) <= 0.0:
		return "Record a positive range from the rangefinder."
	if not is_valid_grid(str(notepad.get("grid", ""))):
		return "Plot the recorded bearing and range on the map, then pencil the grid."
	return ""


func print_reference_card() -> bool:
	var problem := print_card_problem()
	if problem != "":
		card_status = problem
		return false
	_print_serial += 1
	var snapshot := {"serial": _print_serial, "kind": reference_card_kind,
		"mission_id": str(mission.get("id", assignment.get("mission_id", "")))}
	if reference_card_kind == "radio":
		snapshot.memories = recorded_radio_memories()
	else:
		var reference_grid := str(notepad.get("grid", ""))
		snapshot.merge({
			"grid": reference_grid, "bearing": float(notepad.bearing),
			"range": float(notepad.range), "frequency": float(notepad.get("frequency", 0.0)),
			"radio_set": str(notepad.get("radio_set", "")), "set_id": str(notepad.get("radio_set", "")),
			"mode": str(notepad.get("mode", "")),
			"plot_start": notepad.get("plot_start", Vector2.ZERO),
			"plot_end": notepad.get("plot_end", en_of_grid(reference_grid)),
			"entries": recorded_entries.duplicate(true), "readings": notepad.duplicate(true),
			"notes": field_notes_text,
		})
	_card_order += 1
	reference_cards[_print_serial] = {"snapshot": snapshot, "mount": "printer",
		"offsets": DEFAULT_CARD_OFFSETS.duplicate(), "stale": false, "order": _card_order}
	active_card_serial = _print_serial
	card_status = "%s card %03d printed. Drag it from the card table." % ["Radio" if reference_card_kind == "radio" else "Field", _print_serial]
	data_card_changed.emit()
	return true


func get_data_card(serial: int = -1) -> Dictionary:
	return reference_cards.get(active_card_serial if serial < 0 else serial, {})


func data_card_serials() -> Array[int]:
	var serials: Array[int] = []
	for serial: int in reference_cards: serials.append(serial)
	serials.sort()
	return serials


func has_data_card(serial: int = -1) -> bool:
	return not get_data_card(serial).is_empty()


func discard_data_card(serial: int = -1) -> bool:
	serial = active_card_serial if serial < 0 else serial
	if not has_data_card(serial):
		return false
	reference_cards.erase(serial)
	if active_card_serial == serial:
		var remaining := data_card_serials()
		active_card_serial = remaining.back() if not remaining.is_empty() else -1
	card_status = "Reference card discarded. You can print another at the card table."
	data_card_changed.emit()
	return true


func take_data_card(serial: int = -1) -> bool:
	serial = active_card_serial if serial < 0 else serial
	var physical := get_data_card(serial)
	if physical.is_empty() or str(physical.mount) == "":
		card_status = "Print a data card at the card table, then take it."
		return false
	active_card_serial = serial
	physical.mount = ""
	card_status = "Carrying data card %03d. Place it on the map, clipboard or radio." % serial
	data_card_changed.emit()
	return true


func attach_data_card(mount: String, offset: Vector2 = Vector2(-1, -1), serial: int = -1) -> bool:
	serial = active_card_serial if serial < 0 else serial
	var physical := get_data_card(serial)
	if mount not in CARD_MOUNTS or physical.is_empty() or str(physical.mount) != "":
		card_status = "Take a printed data card before attaching it."
		return false
	if offset != Vector2(-1, -1) and not offset.is_finite():
		return false
	if offset != Vector2(-1, -1):
		physical.offsets[mount] = offset.clamp(Vector2.ZERO, Vector2.ONE)
	physical.mount = mount
	_card_order += 1
	physical.order = _card_order
	active_card_serial = serial
	card_status = "Data card %03d placed on the %s as a reference." % [serial, "clipboard" if mount == "handboard" else mount]
	data_card_changed.emit()
	return true


func card_offset(mount: String = "", serial: int = -1) -> Vector2:
	var physical := get_data_card(serial)
	return (physical.get("offsets", {}) as Dictionary).get(str(physical.get("mount", "")) if mount == "" else mount, Vector2(0.5, 0.5))


func set_card_offset(mount: String, offset: Vector2, serial: int = -1) -> bool:
	var physical := get_data_card(serial)
	if physical.is_empty() or mount not in CARD_MOUNTS or str(physical.mount) != mount or not offset.is_finite():
		return false
	var position := offset.clamp(Vector2.ZERO, Vector2.ONE)
	if card_offset(mount, serial).is_equal_approx(position):
		return true
	physical.offsets[mount] = position
	data_card_changed.emit()
	return true


func _invalidate_printed_card() -> void:
	var changed := false
	for physical: Dictionary in reference_cards.values():
		if not bool(physical.stale):
			physical.stale = true
			changed = true
	if changed:
		card_status = "Notes changed. Physical cards retain their printed readings."
		data_card_changed.emit()


func consume_flight(flight_id: String) -> void:
	if not is_tutorial(): flights_left.erase(flight_id)


# --- Exposure and strikes ----------------------------------------------

func add_exposure(amount: float, counts_as_transmission: bool) -> void:
	if counts_as_transmission:
		transmissions += 1
	if is_tutorial(): return
	var before := exposure
	exposure = minf(exposure + amount, 100.0)
	for mark: float in [50.0, 75.0]:
		if before < mark and exposure >= mark:
			say("TOWER", "Mortar rounds landing close. They are finding you.")
			tower_shaken.emit(0.6)
			radio.detune(rng.randf_range(-2.5, 2.5))
	if exposure >= 100.0 and _end_reason != TOWER_LOST:
		say("TOWER", "Direct hit on the tower.")
		tower_shaken.emit(1.5)
		_schedule_end(TOWER_LOST, 2.5)


func resolve_strike(flight_id: String, aim: Vector2, heading: float) -> Dictionary:
	var ac: Dictionary = aircraft.get(flight_id, {})
	var points := Strike.impact_points(ac, aim, heading, wind_from, wind_speed, rng)
	var radius := float(ac.get("radius", 30.0))
	var kills: Array = ac.get("kills", [])
	var hit_enemy := 0
	var hit_friendly := 0
	for unit: Dictionary in targets + friendlies:
		if not unit.alive:
			continue
		for p in points:
			if (unit.en as Vector2).distance_to(p) > radius:
				continue
			if unit.friendly or kills.has(unit.type):
				unit.alive = false
				unit_destroyed.emit(unit)
				if unit.friendly:
					hit_friendly += 1
				else:
					hit_enemy += 1
			break
	last_impacts = points
	impacts.emit(points, radius)
	if hit_friendly > 0:
		say("GROUND", "Check fire! Check fire! You are hitting our own men!")
	return {"enemy": hit_enemy, "friendly": hit_friendly}
