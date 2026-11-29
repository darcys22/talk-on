class_name Tower
extends Node3D
## Observation-post assembly from authored Blender/glTF equipment.
## Live paper, radio displays and instrument pivots remain ordinary Godot nodes.

const FLOOR_Y := 30.0
const HALF := 4.5
const HALF_DEPTH := 4.0
const WALL_H := 3.4
const SILL := 0.9
const LINTEL := 2.65
const THICK := 0.3

var stations: Array = []
var radio_model: Node3D
var transmission_model: Node3D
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
var _printed_card: Node3D
var _printed_card_label: Label3D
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
	var table := _place("map_table", Vector3(0, FLOOR_Y, -0.8))
	var map_paper := table.find_child("MapPaperAnchor", true, false) as Node3D
	assert(map_paper != null, "The drafting table needs its authored plotting-paper anchor.")
	_add_station("map", map_paper.global_position, 1.2, "Plotting table")
	_control_surfaces.append({"id": "map", "anchor": map_paper, "size": Vector2(2.24, 2.24 * 900.0 / 1240.0)})
	radio_model = _place("radio", Vector3(-1.30, FLOOR_Y, 3.60), PI)
	radio_model.scale = Vector3.ONE * 1.05
	transmission_model = _place("transmission_desk", Vector3(1.05, FLOOR_Y, 2.30), PI)
	_add_station("radio", Vector3(-1.30, FLOOR_Y + 1.25, 3.10), 1.0, "Receiver tuning")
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
	var card_table := _place("card_printer", Vector3(-2.65, FLOOR_Y, -0.65))
	_printed_card = card_table.find_child("PrintedStrikeCard", true, false) as Node3D
	if _printed_card != null:
		_printed_card.hide()
		_printed_card_label = _paper(_printed_card.find_child("CardTextAnchor", true, false), 22, 0.0004, 760)
		_printed_card_label.rotation_degrees.x = -90
	var print_button := card_table.find_child("PrintButtonAnchor", true, false) as Node3D
	var output_tray := card_table.find_child("OutputTrayAnchor", true, false) as Node3D
	_add_station("card_print", print_button.global_position, 0.16, "PRINT DATA CARD")
	_add_station("card_take", output_tray.global_position, 0.23, "COLLECT CARD")
	var log_printer := _place("wall_teleprinter", Vector3(3.05, FLOOR_Y - 0.98, 3.68), PI)
	log_printer.scale = Vector3.ONE * 1.35
	_log_label = _paper(log_printer.find_child("PaperTextAnchor", true, false), 48, 0.00084, 1120)
	_left_ink(_log_label)
	var board := _place("radio_procedure_board", Vector3(3.05, FLOOR_Y + 2.90, 3.91), PI)
	board.scale = Vector3.ONE * 1.25
	var instruction_anchor := board.find_child("InstructionTextAnchor", true, false) as Node3D
	var heading := _paper(instruction_anchor, 52, 0.0010, 1270)
	heading.text = "RADIO / OPERATOR'S DRILL"
	var instructions := _paper(instruction_anchor, 42, 0.0010, 1270)
	_left_ink(instructions)
	instructions.position.y = -0.09
	instructions.text = "1. ORDERS: CLICK CLOCK / AIR LINE TO NOTE\n2. B BINOCULARS / C SIGHTING COMPASS\n3. F RANGEFINDER / V LOOK / LOWER\n   P PLACE / PICK UP\n4. LOWER RF; CLICK RANGE + BEARING READINGS\n5. TABLE: DRAW BEARING + RANGE; MARK GRID\n6. MAIN POWER / TYPE / HOLD LEFT + PULL WHEELS\n7. DESK: ENTER GRID / TRANSMIT / CHECK READBACK\n   MATCH: READBACK CORRECT / WRONG: REPEAT\n8. RUN-IN: CLEARED HOT / ABORT BEFORE RELEASE"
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
	var wind := _place("wind_instruments", Vector3(-4.42, FLOOR_Y + 2.97, -1.6), PI * 0.5)
	wind.scale = Vector3.ONE * 1.6
	_wind_needle = wind.find_child("DirectionNeedle", true, false) as Node3D
	_speed_needle = wind.find_child("SpeedNeedle", true, false) as Node3D
	_add_station("wind_direction", _wind_needle.global_position, 0.30, "Write wind direction on handboard")
	_add_station("wind_speed", _speed_needle.global_position, 0.30, "Write wind speed on handboard")


func _control_surface(id: String, at: Vector3, size: Vector2, angles: Vector3 = Vector3.ZERO) -> void:
	var anchor := Node3D.new()
	anchor.name = id.capitalize() + "ControlSurface"
	anchor.position = at
	anchor.rotation = angles
	add_child(anchor)
	_control_surfaces.append({"id": id, "anchor": anchor, "size": size})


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
	var printed: Dictionary = Game.printed_card
	if _printed_card != null:
		_printed_card.visible = not printed.is_empty() and Game.card_mount == "printer"
	var card_text := "DATA CARD / NOT PRINTED"
	if not printed.is_empty():
		var snapshot: PackedStringArray = ["DATA CARD %03d" % int(printed.get("serial", 0)),
			"GRID %s" % str(printed.get("grid", "--")),
			"BRG %05.1f / RNG %d m" % [float(printed.get("bearing", 0)), int(printed.get("range", 0))],
			"%07.3f %s %s" % [float(printed.get("frequency", 0)), str(printed.get("radio_set", "")), str(printed.get("mode", ""))]]
		for entry: Dictionary in printed.get("entries", []).slice(-4):
			if str(entry.get("kind", "")) not in ["bearing", "range", "plot", "frequency"]:
				snapshot.append_array(_wrap_ink(str(entry.get("text", "")), 48))
		var notes := str(printed.get("notes", "")).strip_edges()
		if not notes.is_empty():
			snapshot.append_array(_wrap_ink(notes, 48).slice(0, 3))
		card_text = "\n".join(snapshot)
	if _printed_card_label != null:
		_printed_card_label.text = card_text


func clock_seconds_since_midnight() -> float:
	var elapsed := maxf(float(Game.mission.get("time_limit", Game.time_left)) - Game.time_left, 0.0)
	return 31200.0 + elapsed # 08:40:00; a time-of-day clock, never a countdown.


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


func station_camera_transform(id: String) -> Transform3D:
	var camera := Camera3D.new()
	add_child(camera)
	match id:
		"map":
			camera.position = Vector3(0, FLOOR_Y + Player.EYE_HEIGHT, 1.40)
			camera.look_at((_control_surfaces[0].anchor as Node3D).global_position)
		"radio":
			camera.position = Vector3(0, FLOOR_Y + 1.60, 1.10)
			camera.look_at(Vector3(0, FLOOR_Y + 1.19, 3.60))
		_:
			camera.position = Vector3(0, FLOOR_Y + 1.6, 1.5)
			camera.look_at(Vector3(0, FLOOR_Y + 1.4, -2.5))
	var result := camera.global_transform
	camera.free()
	return result


func station_in_view(cam: Camera3D) -> Dictionary:
	var origin := cam.global_position
	var forward := -cam.global_transform.basis.z
	var best := {}
	var best_angle := 999.0
	for station: Dictionary in stations:
		var to: Vector3 = (station.pos as Vector3) - origin
		var distance := to.length()
		if distance > 3.2 or distance < 0.01:
			continue
		var angle := forward.angle_to(to)
		var allowed := atan2(float(station.radius), distance) + 0.12
		if angle < allowed and angle < best_angle:
			best = station
			best_angle = angle
	return best


func _add_station(id: String, position: Vector3, radius: float, prompt: String, metadata: Dictionary = {}) -> void:
	var station := {"id": id, "pos": position, "radius": radius, "prompt": prompt}
	station.merge(metadata)
	stations.append(station)
