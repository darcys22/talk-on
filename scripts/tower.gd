class_name Tower
extends Node3D
## Observation-post assembly from authored Blender/glTF equipment.
## Live paper, radio displays and instrument pivots remain ordinary Godot nodes.

const FLOOR_Y := 30.0
const HALF := 3.0
const WALL_H := 2.8
const SILL := 1.2
const LINTEL := 2.0
const THICK := 0.3

var stations: Array = []
var scope_camera: Camera3D
var _orders_label: Label3D
var _log_label: Label3D
var _clock_label: Label3D
var _wind_needle: Node3D
var _speed_needle: Node3D
var _signal_needle: Node3D
var _signal_lens: MeshInstance3D
var _lamp_material: StandardMaterial3D
var _printed_card: Node3D
var _clipped_card: Node3D
var _printed_card_label: Label3D
var _clipped_card_label: Label3D
var _radio_displays: Array[Label3D] = []
var _refresh := 0.0


func _ready() -> void:
	var room := _place("tower_room", Vector3(0, FLOOR_Y, 0))
	room.name = "AuthoredObservationRoom"
	_build_stations()
	for at in [Vector3(0, 2.36, 0.55), Vector3(-1.65, 2.35, 2.15), Vector3(1.68, 2.35, 2.10)]:
		var lamp := OmniLight3D.new()
		lamp.position = at + Vector3.UP * FLOOR_Y
		lamp.light_color = Color(1.0, 0.85, 0.65)
		lamp.light_energy = 0.55 if at.x == 0 else 0.65
		lamp.omni_range = 5.0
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
	_place("rangefinder", Vector3(0, FLOOR_Y, -2.45))
	_add_station("scope", Vector3(0, FLOOR_Y + 1.4, -2.5), 0.45, "Rangefinder")
	scope_camera = Camera3D.new()
	scope_camera.position = Vector3(0, FLOOR_Y + 1.6, -3.4)
	scope_camera.near = 0.5
	scope_camera.far = 9000.0
	scope_camera.fov = 4.0
	add_child(scope_camera)
	_place("map_table", Vector3(0, FLOOR_Y, -0.3))
	_add_station("map", Vector3(0, FLOOR_Y + 0.92, -0.3), 0.7, "Plotting table")
	var radio := _place("radio", Vector3(0, FLOOR_Y, 2.65), PI)
	_add_station("radio", Vector3(0, FLOOR_Y + 1.0, 2.4), 0.9, "Radio rack")
	_signal_needle = radio.find_child("SignalNeedle", true, false) as Node3D
	_signal_lens = radio.find_child("SignalLens", true, false) as MeshInstance3D
	if _signal_lens != null:
		_lamp_material = (_signal_lens.get_active_material(0) as StandardMaterial3D).duplicate()
		_lamp_material.emission_enabled = true
		_signal_lens.material_override = _lamp_material
	_clipped_card = radio.find_child("ClippedStrikeCard", true, false) as Node3D
	if _clipped_card != null:
		_clipped_card_label = _paper(_clipped_card.find_child("CardTextAnchor", true, false), 20, 0.00042, 700)
	for index in 5:
		var anchor := radio.find_child("RadioSet%dDisplay" % (index + 1), true, false) as Node3D
		if anchor != null:
			var display := _paper(anchor, 21, 0.00078, 500)
			display.modulate = Color(0.82, 0.63, 0.27)
			display.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			display.shaded = false
			_radio_displays.append(display)
	var orders := _place("wall_teleprinter", Vector3(-2.15, FLOOR_Y, 2.65), PI)
	_orders_label = _paper(orders.find_child("PaperTextAnchor", true, false), 48, 0.00080, 1160)
	_left_ink(_orders_label)
	_printed_card = orders.find_child("PrintedStrikeCard", true, false) as Node3D
	if _printed_card != null:
		_printed_card_label = _paper(_printed_card.find_child("CardTextAnchor", true, false), 20, 0.00040, 700)
		_printed_card_label.rotation_degrees.x = -90
	_add_station("card_printer", Vector3(-2.15, FLOOR_Y + 1.03, 2.20), 0.20, "Print / take AIR card")
	_add_station("card_printer", Vector3(-2.53, FLOOR_Y + 1.03, 2.26), 0.10, "Print / take AIR card")
	_add_station("frequency_note", Vector3(-2.00, FLOOR_Y + 1.90, 2.60), 0.36, "Copy printed AIR frequency")
	var log_printer := _place("wall_teleprinter", Vector3(2.02, FLOOR_Y - 0.51, 2.65), PI)
	_log_label = _paper(log_printer.find_child("PaperTextAnchor", true, false), 44, 0.00080, 1160)
	_left_ink(_log_label)
	var spare_card := log_printer.find_child("PrintedStrikeCard", true, false) as Node3D
	if spare_card != null:
		spare_card.hide()
	var board := _place("radio_procedure_board", Vector3(1.98, FLOOR_Y + 2.22, 2.86), PI)
	var instruction_anchor := board.find_child("InstructionTextAnchor", true, false) as Node3D
	var heading := _paper(instruction_anchor, 52, 0.0010, 1270)
	heading.text = "RADIO / OPERATOR'S DRILL"
	var instructions := _paper(instruction_anchor, 42, 0.0010, 1270)
	_left_ink(instructions)
	instructions.position.y = -0.09
	instructions.text = "1. NOTE COMPASS, RANGE + AIR FREQUENCY\n2. MOUSE-PLOT TARGET / PRINT + TAKE CARD\n3. CLIP CARD / CHOOSE SET + MODE\n4. GENERATOR + SET POWER / WARM VALVES\n5. DRAG WHEEL OR SCROLL TO TUNE\n   CLICK COARSE / FINE SWITCH\n6. DRAG BEARING DIAL / TURN FLIGHT SELECTOR\n7. KEY HANDSET / CHECK PILOT READBACK\n8. WAIT FOR RUN-IN / CLEAR OR ABORT"
	var clock := _place("mission_clock", Vector3(0, FLOOR_Y + 2.25, 2.88), PI)
	_clock_label = _paper(clock.find_child("ClockTextAnchor", true, false), 50, 0.00155, 500)
	_clock_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_clock_label.modulate = Color(0.91, 0.68, 0.30)
	_clock_label.shaded = false
	_place("smoke_projector", Vector3(2.6, FLOOR_Y + 1.3, -0.8))
	_add_station("launcher", Vector3(2.6, FLOOR_Y + 1.3, -0.8), 0.45, "Smoke projector")
	var wind := _place("wind_instruments", Vector3(-2.94, FLOOR_Y + 0.85, -0.8), PI * 0.5)
	_wind_needle = wind.find_child("DirectionNeedle", true, false) as Node3D
	_speed_needle = wind.find_child("SpeedNeedle", true, false) as Node3D


func _process(delta: float) -> void:
	_refresh -= delta
	if _refresh > 0.0:
		return
	_refresh = 0.25
	if _wind_needle != null:
		_wind_needle.rotation.z = -deg_to_rad(Game.wind_from + sin(Time.get_ticks_msec() * 0.001) * 3.0)
	if _speed_needle != null:
		_speed_needle.rotation.z = deg_to_rad(115.0 - minf(Game.wind_speed, 20.0) * 11.5)
	var strength: float = Game.radio.signal_strength()
	if _signal_needle != null:
		_signal_needle.rotation.z = deg_to_rad(110.0 - strength * 220.0)
	if _lamp_material != null:
		var color := Color(0.08, 0.055, 0.025)
		if Game.radio.generator_on:
			color = Color(0.85, 0.25, 0.055).lerp(Color(0.22, 0.73, 0.20), strength)
		_lamp_material.albedo_color = color
		_lamp_material.emission = color
	var seconds := int(ceil(Game.time_left))
	_clock_label.text = "%02d:%02d" % [seconds / 60, seconds % 60]
	_update_paper()
	var set_ids := ["VHF", "UHF", "FM1", "FM2", "HF"]
	for index in _radio_displays.size():
		var set_state: Dictionary = Game.radio.sets[set_ids[index]]
		_radio_displays[index].text = "%07.3f  %s" % [float(set_state.frequency), str(set_state.mode)] if Game.radio.generator_on and bool(set_state.power) else "-- OFF --"


func _update_paper() -> void:
	var mission: Dictionary = Game.mission
	var lines: PackedStringArray = ["TOWER NINE / INCOMING ORDERS", "--------------------------"]
	if mission.is_empty():
		lines.append("AWAITING FIELD ORDERS")
	else:
		lines.append(str(mission.get("title", "")).to_upper())
		lines.append("")
		for order: String in mission.get("orders", []):
			lines.append_array(_wrap_ink(order, 40))
		lines.append("")
		var air_line := lines.size()
		var air_text := "AIR %.3f / %s / %s" % [float(mission.get("frequency", 0)), str(mission.get("radio_set", "VHF")), str(mission.get("radio_mode", "AM"))]
		lines.append(air_text)
		var line_height := _orders_label.font.get_height(_orders_label.font_size) * _orders_label.pixel_size
		var air_width := _orders_label.font.get_string_size(air_text, HORIZONTAL_ALIGNMENT_LEFT, -1, _orders_label.font_size).x * _orders_label.pixel_size
		var air_center_x := -2.15 + _orders_label.width * _orders_label.pixel_size * 0.5 - air_width * 0.5
		for station: Dictionary in stations:
			if station.id == "frequency_note":
				station.pos = Vector3(air_center_x, FLOOR_Y + 2.26 - (air_line + 0.5) * line_height, 2.60)
		lines.append("CLICK AIR LINE TO COPY TO HANDBOARD")
		lines.append("YELLOW GROUND PANELS = OWN TROOPS")
		var flights: PackedStringArray = []
		for id: String in Game.flights_left:
			flights.append(str((Game.aircraft.get(id, {}) as Dictionary).get("callsign", id)).to_upper())
		lines.append("FLIGHTS: " + ", ".join(flights))
	_orders_label.text = "\n".join(lines)
	var log_lines: PackedStringArray = ["TOWER NINE / RADIO LOG", "--------------------------", ""]
	var printed_log: PackedStringArray = []
	for entry: Dictionary in Game.radio_log.slice(-5):
		printed_log.append_array(_wrap_ink(str(entry.who) + ": " + str(entry.text), 42))
	# Large type fills the physical continuous-paper sheet.
	log_lines.append_array(printed_log.slice(maxi(0, printed_log.size() - 16)))
	_log_label.text = "\n".join(log_lines)
	var printed: Dictionary = Game.printed_card
	if _printed_card != null:
		_printed_card.visible = not printed.is_empty() and not Game.card_carried and not Game.card_inserted
	if _clipped_card != null:
		_clipped_card.visible = Game.card_inserted and not printed.is_empty()
	var card_text := "AIR CARD / NOT PREPARED"
	if not printed.is_empty():
		card_text = "AIR %03d / %s\nGRID %s\n%07.3f %s %s" % [int(printed.get("serial", 0)), str(printed.get("mission_id", "")), str(printed.get("grid", "")), float(printed.get("frequency", 0)), str(printed.get("radio_set", "")), str(printed.get("mode", "AM"))]
	if _printed_card_label != null:
		_printed_card_label.text = card_text
	if _clipped_card_label != null:
		_clipped_card_label.text = card_text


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
			camera.position = Vector3(0, FLOOR_Y + 1.68, 0.65)
			camera.look_at(Vector3(0, FLOOR_Y + 0.95, -0.3))
		"radio":
			camera.position = Vector3(0, FLOOR_Y + 1.18, 1.20)
			camera.look_at(Vector3(0, FLOOR_Y + 0.85, 2.65))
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


func _add_station(id: String, position: Vector3, radius: float, prompt: String) -> void:
	stations.append({"id": id, "pos": position, "radius": radius, "prompt": prompt})
