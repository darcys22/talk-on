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
var scope_camera: Camera3D
var _orders_label: Label3D
var _orders_anchor: Node3D
var _control_surfaces: Array[Dictionary] = []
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
	for at in [Vector3(0, 2.93, 0.55), Vector3(-1.95, 3.01, 3.0), Vector3(1.95, 3.01, 3.0), Vector3(-2.5, 2.93, -1.6)]:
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
	# Keep the rear eyecup behind the physical control glass at Z=-3.10.
	_place("rangefinder", Vector3(0, FLOOR_Y, -3.63))
	_place("scope_console", Vector3(0, FLOOR_Y, -3.22))
	_add_station("scope", Vector3(0, FLOOR_Y + 1.47, -3.10), 0.85, "Optical rangefinder")
	_control_surface("scope", Vector3(0, FLOOR_Y + 1.47, -3.10), Vector2(1.55, 0.871875))
	scope_camera = Camera3D.new()
	scope_camera.position = Vector3(0, FLOOR_Y + 1.6, -4.35)
	scope_camera.near = 0.5
	scope_camera.far = 9000.0
	scope_camera.fov = 4.0
	add_child(scope_camera)
	var table := _place("map_table", Vector3(0, FLOOR_Y, -0.8))
	table.scale = Vector3(1.6, 1.0, 2.1)
	_add_station("map", Vector3(0, FLOOR_Y + 1.005, -0.8), 1.2, "Plotting table")
	_control_surface("map", Vector3(0, FLOOR_Y + 1.005, -0.8), Vector2(2.24, 2.24 * 900.0 / 1240.0), Vector3(-PI * 0.5, 0, 0))
	var radio := _place("radio", Vector3(0, FLOOR_Y, 3.60), PI)
	radio.scale = Vector3.ONE * 1.4
	_add_station("radio", Vector3(0, FLOOR_Y + 1.19, 2.81), 1.3, "Radio rack")
	_control_surface("radio", Vector3(0, FLOOR_Y + 1.19, 2.81), Vector2(2.6, 2.6 * 680.0 / 1120.0), Vector3(0, PI, 0))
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
	var orders := _place("wall_teleprinter", Vector3(-3.05, FLOOR_Y - 0.28, 3.68), PI)
	orders.scale = Vector3.ONE * 1.35
	_orders_anchor = orders.find_child("PaperTextAnchor", true, false) as Node3D
	_orders_label = _paper(_orders_anchor, 52, 0.00084, 1120)
	_left_ink(_orders_label)
	_add_station("frequency_note", Vector3(-3.0, FLOOR_Y + 2.0, 3.61), 0.48, "Copy printed AIR frequency")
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
	instructions.text = "1. RECORD READINGS / WRITE NOTES AS NEEDED\n2. MAP: CLICK TWO POINTS TO MEASURE\n3. OPTIONAL: PRINT, TAKE AND PIN A DATA CARD\n4. RADIO: TYPE COG / MODE / POWER LEVER\n5. DRAG BIG COG OR SCROLL TO TUNE\n   CLICK COARSE / FINE SWITCH\n6. THE TUNED AIR NET SELECTS THE AIRCRAFT\n7. ENTER GRID / KEY HANDSET / CHECK READBACK\n8. WAIT FOR RUN-IN / CLEAR OR ABORT"
	var clock := _place("mission_clock", Vector3(0, FLOOR_Y + 2.88, 3.82), PI)
	_clock_label = _paper(clock.find_child("ClockTextAnchor", true, false), 50, 0.00155, 500)
	_clock_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_clock_label.modulate = Color(0.91, 0.68, 0.30)
	_clock_label.shaded = false
	_place("smoke_projector", Vector3(4.1, FLOOR_Y + 1.45, -1.2))
	_add_station("launcher", Vector3(4.1, FLOOR_Y + 1.45, -1.2), 0.45, "Smoke projector")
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
			lines.append_array(_wrap_ink(order, 35))
		lines.append("")
		lines.append("AIR NETS / AVAILABLE FLIGHTS")
		var air_nets: Array = mission.get("air_nets", [])
		if air_nets.is_empty():
			air_nets = [{"flight": "", "frequency": float(mission.get("frequency", 0)), "set_id": str(mission.get("radio_set", "VHF")), "mode": str(mission.get("radio_mode", "AM"))}]
		stations = stations.filter(func(station: Dictionary) -> bool: return str(station.id) != "frequency_note")
		var line_height := _orders_label.font.get_height(_orders_label.font_size) * _orders_label.pixel_size
		for net: Dictionary in air_nets:
			var flight := str(net.get("flight", ""))
			var callsign := str((Game.aircraft.get(flight, {}) as Dictionary).get("callsign", "AIR")).to_upper()
			var available := Game.flights_left.count(flight)
			var frequency := float(net.get("frequency", 0))
			var set_id := str(net.get("set_id", "VHF"))
			var radio_mode := str(net.get("mode", "AM"))
			var air_text := "%s / %s / %.3f %s [%d]" % [callsign, set_id, frequency, radio_mode, available]
			var air_line := lines.size()
			lines.append(air_text)
			var air_width := _orders_label.font.get_string_size(air_text, HORIZONTAL_ALIGNMENT_LEFT, -1, _orders_label.font_size).x * _orders_label.pixel_size
			var air_local_x := _orders_label.position.x + air_width * 0.5
			var at := _orders_anchor.to_global(Vector3(air_local_x, -(air_line + 0.5) * line_height, 0)) - Vector3(0, 0, 0.015)
			var line_rect := Rect2(Vector2(_orders_label.position.x, -(air_line + 1) * line_height), Vector2(air_width, line_height))
			_add_station("frequency_note", at, 0.48, "Write %s AIR frequency" % callsign, {"frequency": frequency, "set_id": set_id, "radio_mode": radio_mode, "flight": flight, "hit_anchor": _orders_anchor, "hit_rect": line_rect})
		lines.append("CLICK ANY AIR LINE TO RECORD ITS NET")
		lines.append("YELLOW GROUND PANELS = OWN TROOPS")

	_orders_label.text = "\n".join(lines)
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
	if _clipped_card != null:
		_clipped_card.visible = Game.card_inserted and not printed.is_empty()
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
			camera.position = Vector3(0, FLOOR_Y + 1.70, 0.70)
			camera.look_at(Vector3(0, FLOOR_Y + 1.005, -0.8))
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
