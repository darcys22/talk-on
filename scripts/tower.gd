class_name Tower
extends Node3D
## Observation-post assembly from authored Blender/glTF equipment.
## Live paper, radio displays and instrument pivots remain ordinary Godot nodes.

const FLOOR_Y := 30.0
const ROOF_Y := FLOOR_Y + 3.60
const PLAY_BOUNDS := Rect2(-5.15, -3.65, 10.30, 7.30)
const STAIRS_RECT := Rect2(-0.15, -3.80, 4.00, 1.20)
const ROOF_OPENING := Rect2(-0.10, -3.95, 2.25, 1.55)
const ROOF_BOUNDS := Rect2(-5.80, -4.30, 11.60, 8.60)
const ROOF_UNDERSIDE_Y := FLOOR_Y + 3.40
const MAX_WALK_STEP := 0.25
const TABLE_POSITION := Vector3(-4.10, FLOOR_Y, -0.70)
const TABLE_FOOTPRINT := Rect2(-5.68, -3.76, 2.70, 6.12)
const MAP_PAPER_SIZE := Vector2(5.20, 2.25)
const CARD_PRINTER_POSITION := Vector3(-4.65, FLOOR_Y, 3.00)
const CARD_PRINTER_FOOTPRINT := Rect2(-5.02, 2.42, 1.10, 1.16)


static func stair_base() -> Vector2:
	return Vector2(STAIRS_RECT.end.x, STAIRS_RECT.get_center().y)


static func stair_top() -> Vector2:
	return Vector2(STAIRS_RECT.position.x, STAIRS_RECT.get_center().y)


## Authored front stair treads rise west from the room to the roof landing. Choose
## only a nearby connected surface, so approaching a stair side or shaft never
## snaps the observer between floors. The smooth walking slope avoids head bob.
static func walk_height(at: Vector2, current_height: float) -> float:
	if not PLAY_BOUNDS.has_point(at): return NAN
	var lower := FLOOR_Y
	if STAIRS_RECT.has_point(at):
		var run := stair_top() - stair_base()
		var progress := (at - stair_base()).dot(run) / run.length_squared()
		lower += clampf(progress, 0.0, 1.0) * (ROOF_Y - FLOOR_Y)
	var nearest := lower
	if not ROOF_OPENING.has_point(at) and absf(ROOF_Y - current_height) < absf(lower - current_height):
		nearest = ROOF_Y
	return nearest if absf(nearest - current_height) <= MAX_WALK_STEP else NAN


## Flat working surfaces for tripod feet. Stairs and an open roof shaft cannot
## receive equipment; the operator's current level selects the physical deck.
static func flat_floor_height(at: Vector2, current_height: float) -> float:
	if not PLAY_BOUNDS.has_point(at): return NAN
	if absf(current_height - ROOF_Y) <= MAX_WALK_STEP:
		return NAN if ROOF_OPENING.has_point(at) else ROOF_Y
	if absf(current_height - FLOOR_Y) <= MAX_WALK_STEP:
		return NAN if STAIRS_RECT.has_point(at) else FLOOR_Y
	return NAN

var stations: Array = []
var heading_degrees := 0.0
var spawn_local := Vector3(2.35, FLOOR_Y, 0.95)
var radio_model: Node3D
var map_table_model: Node3D
var card_printer_model: Node3D
var card_output_anchor: Node3D
var _orders_label: Label3D
var _orders_anchor: Node3D
var _control_surfaces: Array[Dictionary] = []
var _log_label: Label3D
var _log_anchor: Node3D
var _log_rows: Array[Label3D] = []
var _log_signature := ""
var _clock_hour_hand: Node3D
var _clock_minute_hand: Node3D
var _clock_second_hand: Node3D
var _air_labels: Array[Label3D] = []
var _air_header: Label3D
var _wind_needle: Node3D
var _speed_needle: Node3D
var _windsock: Node3D
var _windsock_pitch: Node3D
var _windsock_cloth: Array[Node3D] = []
var _refresh := 0.0


func _ready() -> void:
	var room := _place("tower_room", Vector3(0, FLOOR_Y, 0))
	room.name = "AuthoredObservationRoom"
	_windsock = room.find_child("WindsockPivot", true, false) as Node3D
	_windsock_pitch = room.find_child("WindsockPitch", true, false) as Node3D
	for index in range(1, 7):
		var cloth := room.find_child("WindsockCloth%d" % index, true, false) as Node3D
		if cloth != null: _windsock_cloth.append(cloth)
	_build_stations()
	Game.log_line.connect(func(_who: String, _text: String) -> void: _update_radio_log())
	Game.mission_started.connect(func(_assignment: Dictionary) -> void: _update_paper())
	Game.objectives_changed.connect(_update_paper)
	Game.orders_changed.connect(_update_paper)
	for at in [Vector3(0, 2.93, 0.55), Vector3(-1.95, 3.01, 3.0), Vector3(1.95, 3.01, 3.0), Vector3(-2.5, 2.93, -1.6), Vector3(.40, 2.005, 2.27)]:
		var lamp := OmniLight3D.new()
		lamp.position = at + Vector3.UP * FLOOR_Y
		lamp.light_color = Color(1.0, 0.85, 0.65)
		lamp.light_energy = 0.55 if at.x == 0 else 0.65
		lamp.omni_range = 6.0
		add_child(lamp)
	configure_post(Game.current_post)


func configure_post(profile: Dictionary) -> void:
	heading_degrees = fposmod(float(profile.get("heading_degrees", 0.0)), 360.0)
	rotation.y = -deg_to_rad(heading_degrees)
	var spawn: Array = profile.get("spawn_local", [2.35, 0.0, 0.95])
	spawn_local = Vector3(float(spawn[0]), FLOOR_Y + float(spawn[1]), float(spawn[2]))
	refresh_station_positions()
	_update_windsock()
	if _log_label != null: _log_label.text = _post_callsign() + " / RADIO LOG\n--------------------------"
	if _orders_label != null: _update_paper()


func _post_callsign() -> String:
	return "TOWER " + str(Game.current_post.get("number", "09"))


func post_to_world(at: Vector3) -> Vector3:
	return to_global(at)


func world_to_post(at: Vector3) -> Vector3:
	return to_local(at)


func refresh_station_positions() -> void:
	for station: Dictionary in stations:
		station.pos = post_to_world(station.local_pos)


func _place(model: String, at: Vector3, yaw: float = 0.0) -> Node3D:
	var node := ImportedAssets.make(model)
	node.position = at
	node.rotation.y = yaw
	add_child(node)
	return node


func _paper(anchor: Node3D, font_size: int, pixel_size: float, width: float = 650.0) -> Label3D:
	var label := Label3D.new()
	label.font = StationView.mono_font()
	label.font_size = font_size
	label.pixel_size = pixel_size
	label.modulate = Color(0.055, 0.061, 0.047)
	label.outline_size = 0
	label.shaded = true
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.width = width
	anchor.add_child(label)
	return label


func _left_ink(label: Label3D) -> void:
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.position.x = -label.width * label.pixel_size * 0.5


func _build_stations() -> void:
	map_table_model = _place("map_table", TABLE_POSITION, PI * .5)
	var table := map_table_model
	var map_paper := table.find_child("MapPaperAnchor", true, false) as Node3D
	assert(map_paper != null, "The drafting table needs its authored plotting-paper anchor.")
	_control_surfaces.append({"id": "map", "anchor": map_paper, "size": MAP_PAPER_SIZE})
	radio_model = _place("radio", Vector3(3.40, FLOOR_Y, 2.80), PI)
	var orders := _place("wall_teleprinter", Vector3(-3.05, FLOOR_Y - 0.28, 3.68), PI)
	orders.scale = Vector3.ONE * 1.35
	_orders_anchor = orders.find_child("PaperTextAnchor", true, false) as Node3D
	_orders_label = _paper(_orders_anchor, 52, 0.00084, 1120)
	_left_ink(_orders_label)
	_air_header = _paper(_orders_anchor, 40, 0.00084, 1120)
	_left_ink(_air_header)
	_air_header.position.y = -0.57
	_air_header.text = "AIR NETS / CLICK FREQUENCY TO NOTE"
	for index in 4:
		var air_label := _paper(_orders_anchor, 52, 0.00084, 1120)
		air_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		air_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		air_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		air_label.hide()
		_air_labels.append(air_label)
	card_printer_model = _place("card_printer", CARD_PRINTER_POSITION, PI * .5)
	var print_button := card_printer_model.find_child("PrintButtonAnchor", true, false) as Node3D
	card_output_anchor = card_printer_model.find_child("OutputTrayAnchor", true, false) as Node3D
	_add_station("card_print", print_button.global_position, 0.16, "PRINT DATA CARD")
	var log_printer := _place("wall_teleprinter", Vector3(0, FLOOR_Y - 0.98, 3.68), PI)
	log_printer.scale = Vector3.ONE * 1.35
	_log_anchor = log_printer.find_child("PaperTextAnchor", true, false) as Node3D
	_log_label = _paper(_log_anchor, 48, 0.00084, 1120)
	_left_ink(_log_label)
	_log_label.text = _post_callsign() + " / RADIO LOG\n--------------------------"
	for index in 16:
		var row := _paper(_log_anchor, 48, 0.00084, 1120)
		row.name = "RadioLogInk%02d" % index
		row.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.autowrap_mode = TextServer.AUTOWRAP_OFF
		row.hide()
		_log_rows.append(row)
	var board := _place("radio_procedure_board", Vector3(3.05, FLOOR_Y + 2.85, 1.50), PI)
	board.scale = Vector3.ONE * 1.25
	var instruction_anchor := board.find_child("InstructionTextAnchor", true, false) as Node3D
	var heading := _paper(instruction_anchor, 52, 0.0010, 1180)
	heading.name = "RadioDrillHeading"
	heading.text = "RADIO DRILL"
	var instructions := _paper(instruction_anchor, 42, 0.0010, 1180)
	instructions.name = "RadioDrillInstructions"
	_left_ink(instructions)
	instructions.position.y = -0.10
	instructions.text = "1  MAIN POWER ON — wait for READY\n2  SIDE: select R1–R5, type and frequency\n3  LOAD A or B — green confirms this memory\n4  FRONT: choose transmit A/B [X]\n5  Hold PUSH TO TALK [E]; release to send\n6  Say callsign, grid and attack heading\n7  Check readback: 'READBACK CORRECT'\n8  'CORRECTION…' or 'SAY AGAIN' if needed\n9  On approach: 'CLEARED HOT' / 'ABORT'"
	var clock := _place("mission_clock", Vector3(0, FLOOR_Y + 2.88, 3.82), PI)
	_clock_hour_hand = clock.find_child("HourHand", true, false) as Node3D
	_clock_minute_hand = clock.find_child("MinuteHand", true, false) as Node3D
	_clock_second_hand = clock.find_child("SecondHand", true, false) as Node3D
	var clock_face := Node3D.new()
	clock_face.name = "ClockFaceReading"
	clock_face.position.z = 0.04
	clock.add_child(clock_face)
	_add_station("clock_note", clock_face.global_position, 0.28, "Write clock time on handboard",
		{"hit_anchor": clock_face, "hit_rect": Rect2(-0.28, -0.28, 0.56, 0.56), "hit_circle": 0.28})
	_update_clock()
	var wind := _place("wind_instruments", Vector3(-5.20, ROOF_Y + 1.85, -1.6), PI * 0.5)
	wind.scale = Vector3.ONE * 1.6
	_wind_needle = wind.find_child("DirectionNeedle", true, false) as Node3D
	_speed_needle = wind.find_child("SpeedNeedle", true, false) as Node3D
	_add_station("wind_direction", _wind_needle.global_position, 0.30, "Write wind direction on handboard")
	_add_station("wind_speed", _speed_needle.global_position, 0.30, "Write wind speed on handboard")


func get_control_surfaces() -> Array[Dictionary]:
	return _control_surfaces


func _process(delta: float) -> void:
	_update_windsock()
	_refresh -= delta
	if _refresh > 0.0:
		return
	_refresh = 0.25
	if _wind_needle != null:
		_wind_needle.rotation.z = -deg_to_rad(Game.wind_from + sin(Time.get_ticks_msec() * 0.001) * 3.0)
	if _speed_needle != null:
		_speed_needle.rotation.z = deg_to_rad(115.0 - minf(Game.wind_speed, 20.0) * 11.5)
	_update_clock()


func _update_paper() -> void:
	var mission: Dictionary = Game.mission
	var lines: PackedStringArray = [_post_callsign() + " / INCOMING ORDERS"]
	if mission.is_empty():
		lines.append("AWAITING FIELD ORDERS")
	else:
		if Game.is_tutorial():
			lines.append("TRAINING %d/%d / NO TIME LIMIT" % [Game.tutorial_stage + 1, Game.tutorial_lesson_count()])
			lines.append(str(mission.get("lesson_title", "")).to_upper())
		else:
			lines.append(str(mission.get("title", "")).to_upper())
			lines.append("")
		# Once a teaching target is gone, its old tactical brief gives way to
		# the handoff notice. New lessons replace this paper, never the radio ink.
		if not Game.is_tutorial() or Game.targets_alive() > 0:
			for order: String in mission.get("orders", []):
				lines.append_array(_wrap_ink(order, 35))
		var guidance := str(mission.get("guidance", ""))
		if guidance != "": lines.append_array(_wrap_ink(guidance, 35))
		var notice := str(mission.get("orders_notice", ""))
		if notice != "": lines.append_array(_wrap_ink(notice, 35))

	_orders_label.text = "\n".join(lines)
	var ink_height := lines.size() * _orders_label.font.get_height(_orders_label.font_size) * _orders_label.pixel_size
	_air_header.position.y = -maxf(0.57, ink_height + 0.035)
	_update_air_lines(mission)
	_update_radio_log()


func _update_radio_log() -> void:
	if _log_label == null: return
	var printed: Array[Dictionary] = []
	for entry: Dictionary in Game.radio_log.slice(-5):
		var part := 0
		for paragraph: String in (str(entry.who) + ": " + str(entry.text)).replace("\r", "").split("\n"):
			for text: String in _wrap_log_ink(paragraph):
				printed.append({"displayed_text": text, "source_id": int(entry.get("id", -1)), "part": part})
				part += 1
	var visible_rows := printed.slice(maxi(0, printed.size() - _log_rows.size()))
	var signature := str(visible_rows)
	if signature == _log_signature: return
	_log_signature = signature
	stations = stations.filter(func(station: Dictionary) -> bool: return str(station.id) != "radio_log_note")
	for row in _log_rows: row.hide()
	var line_height := maxf(_log_label.font.get_height(_log_label.font_size) * _log_label.pixel_size, 0.048)
	for index in visible_rows.size():
		var line: Dictionary = visible_rows[index]
		var row := _log_rows[index]
		row.text = str(line.displayed_text)
		var width := row.font.get_string_size(row.text, HORIZONTAL_ALIGNMENT_LEFT, -1, row.font_size).x * row.pixel_size
		row.position = Vector3(_log_label.position.x + width * 0.5, -(3.0 + index) * line_height, 0.002)
		row.show()
		var metadata := line.duplicate(true)
		metadata.hit_anchor = row
		metadata.hit_rect = Rect2(-width * 0.5, -line_height * 0.5, width, line_height).grow(0.002)
		_add_station("radio_log_note", row.global_position, 0.02, "Copy this printed radio line to field notes", metadata)
	_fit_log_hits.call_deferred()


func _wrap_log_ink(paragraph: String) -> PackedStringArray:
	var wrapped: PackedStringArray = []
	for line: String in _wrap_ink(paragraph, 38):
		while line.length() > 38:
			wrapped.append(line.left(38))
			line = line.substr(38)
		if line != "": wrapped.append(line)
	return wrapped


func _fit_log_hits() -> void:
	for station: Dictionary in stations:
		if str(station.id) != "radio_log_note": continue
		var row := station.hit_anchor as Label3D
		var bounds := row.get_aabb()
		if bounds.size.x > 0.0 and bounds.size.y > 0.0:
			station.hit_rect = Rect2(Vector2(bounds.position.x, bounds.position.y), Vector2(bounds.size.x, bounds.size.y)).grow(0.002)
			station.pos = row.to_global(bounds.get_center())
			station.local_pos = world_to_post(station.pos)


static func clock_seconds_since_midnight() -> float:
	return 31200.0 + Game.elapsed_time # 08:40:00; a time-of-day clock, never a countdown.


func _update_windsock() -> void:
	if _windsock == null or _windsock_pitch == null: return
	var strength := clampf(Game.wind_speed / 12.0, 0.0, 1.0)
	var time := Time.get_ticks_msec() * 0.001
	_windsock.rotation.y = -deg_to_rad(Game.wind_from - heading_degrees) + sin(time * 0.7) * strength * 0.025
	_windsock_pitch.rotation.x = lerpf(1.30, 0.04, strength)
	for index in _windsock_cloth.size():
		var cloth := _windsock_cloth[index]
		cloth.rotation.x = sin(time * 2.8 - index * 0.65) * strength * 0.025
		cloth.rotation.y = sin(time * 2.1 - index * 0.8) * strength * 0.018


func _update_clock() -> void:
	var seconds := clock_seconds_since_midnight()
	if _clock_hour_hand != null:
		_clock_hour_hand.rotation.z = -TAU * fposmod(seconds / 3600.0, 12.0) / 12.0
	if _clock_minute_hand != null:
		_clock_minute_hand.rotation.z = -TAU * fposmod(seconds / 60.0, 60.0) / 60.0
	if _clock_second_hand != null:
		_clock_second_hand.rotation.z = -TAU * fposmod(seconds, 60.0) / 60.0


func _update_air_lines(mission: Dictionary) -> void:
	stations = stations.filter(func(station: Dictionary) -> bool: return str(station.id) != "frequency_note")
	for label in _air_labels:
		label.hide()
	_air_header.visible = not mission.is_empty()
	if mission.is_empty():
		return
	var air_nets: Array = mission.get("air_nets", [])
	if air_nets.is_empty():
		air_nets = [{"flight": "", "frequency": float(mission.get("frequency", 0)), "set_id": str(mission.get("radio_set", "VHF")), "mode": str(mission.get("radio_mode", "AM"))}]
	for index in mini(air_nets.size(), _air_labels.size()):
		var net: Dictionary = air_nets[index]
		var flight := str(net.get("flight", ""))
		var callsign := str((Game.aircraft.get(flight, {}) as Dictionary).get("callsign", "AIR")).to_upper()
		var frequency := float(net.get("frequency", 0))
		var set_id := str(net.get("set_id", "VHF"))
		var radio_mode := str(net.get("mode", "AM"))
		var label := _air_labels[index]
		label.text = "%s / %s / %.3f %s [%d]" % [callsign, set_id, frequency, radio_mode, Game.flights_left.count(flight)]
		var text_size := label.font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size) * label.pixel_size
		var height := label.font.get_height(label.font_size) * label.pixel_size
		label.position = Vector3(_orders_label.position.x + text_size.x * 0.5, _air_header.position.y - 0.075 - index * 0.075, 0.002)
		label.show()
		var rectangle := Rect2(Vector2(-text_size.x * 0.5, -height * 0.5), Vector2(text_size.x, height)).grow(0.006)
		_add_station("frequency_note", label.global_position, 0.48, "Write %s AIR frequency" % callsign,
			{"frequency": frequency, "set_id": set_id, "radio_mode": radio_mode, "flight": flight, "hit_anchor": label, "hit_rect": rectangle})
	# Label3D shapes its glyph geometry through the message queue. Read that
	# exact local geometry after text changes; no multiline row estimate is used.
	_fit_air_hits.call_deferred()


func _fit_air_hits() -> void:
	for station: Dictionary in stations:
		if str(station.id) != "frequency_note":
			continue
		var label := station.hit_anchor as Label3D
		var bounds := label.get_aabb()
		if bounds.size.x > 0.0 and bounds.size.y > 0.0:
			station.hit_rect = Rect2(Vector2(bounds.position.x, bounds.position.y), Vector2(bounds.size.x, bounds.size.y)).grow(0.006)
			station.pos = label.to_global(bounds.get_center())
			station.local_pos = world_to_post(station.pos)


func _wrap_ink(text: String, columns: int) -> PackedStringArray:
	var lines: PackedStringArray = []
	var current := ""
	for word: String in text.split(" ", false):
		if not current.is_empty() and current.length() + word.length() + 1 > columns:
			lines.append(current)
			current = ""
		current += (" " if not current.is_empty() else "") + word
	if not current.is_empty():
		lines.append(current)
	return lines


func _add_station(id: String, position: Vector3, radius: float, prompt: String, metadata: Dictionary = {}) -> void:
	var station := {"id": id, "pos": position, "local_pos": world_to_post(position), "radius": radius, "prompt": prompt}
	station.merge(metadata)
	stations.append(station)
