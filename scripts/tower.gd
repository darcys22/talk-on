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
const TABLE_FOOTPRINT := Rect2(-1.72, -1.30, 3.44, 2.30)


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
var radio_model: Node3D
var map_table_model: Node3D
var card_printer_model: Node3D
var card_output_anchor: Node3D
var _orders_label: Label3D
var _orders_anchor: Node3D
var _control_surfaces: Array[Dictionary] = []
var _log_label: Label3D
var _clock_hour_hand: Node3D
var _clock_minute_hand: Node3D
var _clock_second_hand: Node3D
var _air_labels: Array[Label3D] = []
var _air_header: Label3D
var _air_hint: Label3D
var _wind_needle: Node3D
var _speed_needle: Node3D
var _refresh := 0.0


func _ready() -> void:
	var room := _place("tower_room", Vector3(0, FLOOR_Y, 0))
	room.name = "AuthoredObservationRoom"
	_build_stations()
	for at in [Vector3(0, 2.93, 0.55), Vector3(-1.95, 3.01, 3.0), Vector3(1.95, 3.01, 3.0), Vector3(-2.5, 2.93, -1.6), Vector3(.40, 2.005, 2.27)]:
		var lamp := OmniLight3D.new()
		lamp.position = at + Vector3.UP * FLOOR_Y
		lamp.light_color = Color(1.0, 0.85, 0.65)
		lamp.light_energy = 0.55 if at.x == 0 else 0.65
		lamp.omni_range = 6.0
		add_child(lamp)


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
	map_table_model = _place("map_table", Vector3(0, FLOOR_Y, 0))
	var table := map_table_model
	var map_paper := table.find_child("MapPaperAnchor", true, false) as Node3D
	assert(map_paper != null, "The drafting table needs its authored plotting-paper anchor.")
	_control_surfaces.append({"id": "map", "anchor": map_paper, "size": Vector2(2.72, 2.72 * 900.0 / 1240.0)})
	radio_model = _place("radio", Vector3(3.40, FLOOR_Y, 2.80), PI)
	var orders := _place("wall_teleprinter", Vector3(-3.05, FLOOR_Y - 0.28, 3.68), PI)
	orders.scale = Vector3.ONE * 1.35
	_orders_anchor = orders.find_child("PaperTextAnchor", true, false) as Node3D
	_orders_label = _paper(_orders_anchor, 52, 0.00084, 1120)
	_left_ink(_orders_label)
	_air_header = _paper(_orders_anchor, 40, 0.00084, 1120)
	_left_ink(_air_header)
	_air_header.position.y = -0.57
	_air_header.text = "AIR NETS / AVAILABLE FLIGHTS"
	_air_hint = _paper(_orders_anchor, 36, 0.00084, 1120)
	_left_ink(_air_hint)
	_air_hint.position.y = -0.92
	_air_hint.text = "CLICK A PRINTED FREQUENCY TO RECORD IT"
	for index in 4:
		var air_label := _paper(_orders_anchor, 52, 0.00084, 1120)
		air_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		air_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		air_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		air_label.hide()
		_air_labels.append(air_label)
	card_printer_model = _place("card_printer", Vector3(-4.65, FLOOR_Y, 3.00), PI)
	var print_button := card_printer_model.find_child("PrintButtonAnchor", true, false) as Node3D
	card_output_anchor = card_printer_model.find_child("OutputTrayAnchor", true, false) as Node3D
	_add_station("card_print", print_button.global_position, 0.16, "PRINT DATA CARD")
	var log_printer := _place("wall_teleprinter", Vector3(0, FLOOR_Y - 0.98, 3.68), PI)
	log_printer.scale = Vector3.ONE * 1.35
	_log_label = _paper(log_printer.find_child("PaperTextAnchor", true, false), 48, 0.00084, 1120)
	_left_ink(_log_label)
	var board := _place("radio_procedure_board", Vector3(3.05, FLOOR_Y + 2.85, 1.50), PI)
	board.scale = Vector3.ONE * 1.25
	var instruction_anchor := board.find_child("InstructionTextAnchor", true, false) as Node3D
	var heading := _paper(instruction_anchor, 52, 0.0010, 1270)
	heading.text = "RADIO / OPERATOR'S DRILL"
	var instructions := _paper(instruction_anchor, 42, 0.0010, 1270)
	_left_ink(instructions)
	instructions.position.y = -0.09
	instructions.text = "1. ORDERS: CLICK CLOCK / AIR LINE TO NOTE\n2. STAIRS TO ROOF / B BINOCULARS / C COMPASS\n3. R CARRY RANGEFINDER; P PLACE + LOOK\n   R LEAVE / RETURN; P PICK UP\n4. LOWER RF; CLICK RANGE + BEARING READINGS\n5. TABLE: DRAG LINE / CIRCLE; CLAMPS TILT\n6. MAIN POWER / SIDE SELECT R1-R5 / TUNE\n7. CLICK R# TO NOTE ITS SAVED CHANNEL\n   PRINTER: FIELD / RADIOS; DRAG CARDS\n8. ENTER GRID + HEADING / KEY HANDSET\n   WALL LOG: MATCH READBACK / CONFIRM\n9. CLEARED HOT / ABORT BEFORE RELEASE"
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
	_refresh -= delta
	if _refresh > 0.0:
		return
	_refresh = 0.25
	if _wind_needle != null:
		_wind_needle.rotation.z = -deg_to_rad(Game.wind_from + sin(Time.get_ticks_msec() * 0.001) * 3.0)
	if _speed_needle != null:
		_speed_needle.rotation.z = deg_to_rad(115.0 - minf(Game.wind_speed, 20.0) * 11.5)
	_update_clock()
	_update_paper()


func _update_paper() -> void:
	var mission: Dictionary = Game.mission
	var lines: PackedStringArray = ["TOWER NINE / INCOMING ORDERS", "--------------------------"]
	if mission.is_empty():
		lines.append("AWAITING FIELD ORDERS")
	else:
		if Game.is_tutorial():
			lines.append("TRAINING %d/%d / NO TIME LIMIT" % [Game.tutorial_stage + 1, Game.tutorial_lesson_count()])
			lines.append(str(mission.get("lesson_title", "")).to_upper())
		else:
			lines.append(str(mission.get("title", "")).to_upper())
			lines.append("")
		for order: String in mission.get("orders", []):
			lines.append_array(_wrap_ink(order, 35))

	_orders_label.text = "\n".join(lines)
	_update_air_lines(mission)
	var log_lines: PackedStringArray = ["TOWER NINE / RADIO LOG", "--------------------------", ""]
	var printed_log: PackedStringArray = []
	for entry: Dictionary in Game.radio_log.slice(-5):
		printed_log.append_array(_wrap_ink(str(entry.who) + ": " + str(entry.text), 38))
	# Large type fills the physical continuous-paper sheet.
	log_lines.append_array(printed_log.slice(maxi(0, printed_log.size() - 16)))
	_log_label.text = "\n".join(log_lines)


func clock_seconds_since_midnight() -> float:
	return 31200.0 + Game.elapsed_time # 08:40:00; a time-of-day clock, never a countdown.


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
	_air_hint.visible = not mission.is_empty()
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
		label.position = Vector3(_orders_label.position.x + text_size.x * 0.5, -0.67 - index * 0.075, 0.002)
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
	var station := {"id": id, "pos": position, "radius": radius, "prompt": prompt}
	station.merge(metadata)
	stations.append(station)
