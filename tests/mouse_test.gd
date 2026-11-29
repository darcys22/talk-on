extends Node
## Real player-camera rays -> physical surfaces -> native viewport controls.
## No station handler or button signal is invoked directly.

var _failures: PackedStringArray = []
var _main: Node
var _pointer := Vector2.ZERO
var _muted := false
var _accumulated := true


func _ready() -> void:
	_muted = Sound.is_muted()
	_accumulated = Input.use_accumulated_input
	Input.use_accumulated_input = false
	get_window().size = Vector2i(1440, 900)
	get_window().content_scale_size = Vector2i(1440, 900)
	await _run()
	Sound.set_muted(_muted)
	Input.use_accumulated_input = _accumulated
	await Sound.shutdown()
	if _failures.is_empty():
		print("MOUSE TEST PASSED")
		get_tree().quit(0)
	else:
		for failure in _failures:
			printerr("FAILED: " + failure)
		print("MOUSE TEST FAILED (%d)" % _failures.size())
		get_tree().quit(1)


func _check(condition: bool, description: String) -> bool:
	if not condition:
		_failures.append(description)
	return condition


func _frames(count: int = 3) -> void:
	for frame in count:
		Game.paused = true
		if _main != null:
			_main.player.active = false
		await get_tree().process_frame


func _run() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	add_child(_main)
	await _frames(4)
	await _click_control(_main.views.title.find_child("StartButton", true, false))
	if not _check(_main.mode == "walk" and Game.running, "native title button starts the real mission"):
		return
	Sound.set_muted(true)
	_main.valley.set_process(false)
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "pointer remains visible during play")
	_check(get_viewport().get_camera_3d() == _main.player.camera, "room uses the single player camera")
	var before_map: Transform3D = _main.player.global_transform
	var before_map_camera: Transform3D = _main.player.camera.global_transform
	await _click_control(_main.hud.find_child("ToolMap", true, false))
	_check(_main.player.map_raised and _main.mode == "walk", "M raises a handheld reference map in the room")
	_check(_main.player.global_transform.is_equal_approx(before_map) and _main.player.camera.global_transform.is_equal_approx(before_map_camera), "raising the map never moves the player or camera")
	var reference: WorldSurface = _main.surfaces.reference_map
	_check(not reference.accepts_pointer and _main.views.reference_map.reference_only, "held reference map is read-only")
	await _surface_click("reference_map", Vector2(reference.viewport.size) * 0.5)
	_check(Game.recorded_entries.is_empty() and (_main.views.map as MapView).lines.is_empty(), "clicking held paper cannot draw or record a measurement")
	await _click_control(_main.hud.find_child("ToolMap", true, false))
	await _click_control(_main.hud.find_child("ToolPlotting", true, false))
	_check(_main.views.map.get_viewport() == _main.surfaces.map.viewport, "map controls render on the world surface")
	var map: MapView = _main.views.map
	await _surface_click("map", map.point_for_en(Vector2.ZERO))
	await _surface_click("map", map.point_for_en(Vector2(510, 1020)))
	_check(map.lines.size() == 1, "two actual world-paper clicks draw a measured line")
	_check(not Game.notepad.has("grid"), "drawing alone does not write observations")
	await _surface_control("map", map.plot_button)
	_check(str(Game.notepad.get("grid", "")) == "251-152", "RECORD GRID writes the line endpoint onto the handboard")
	_check(str(Game.card.grid).is_empty(), "map observations never fill the six manual radio digits")
	_check(absf(float(Game.notepad.get("range", 0)) - Vector2(510, 1020).length()) < 1, "line distance is recorded in metres")
	_check(absf(float(Game.notepad.get("bearing", 0)) - 26.565) < 0.1, "line bearing is recorded from its two coordinates")
	var records_before: int = Game.recorded_entries.size()
	await _surface_click("map", map.point_for_en(Vector2(510, 1020)))
	_check(Game.recorded_entries.size() == records_before + 1, "clicking an existing endpoint writes a new observation")
	await _surface_control("map", map.new_line_button)
	await _surface_click("map", map.point_for_en(Vector2(-600, 1500)))
	await _surface_click("map", map.point_for_en(Vector2(900, 1700)))
	_check(map.lines.size() == 2, "multiple plotted lines remain on the paper")
	records_before = Game.recorded_entries.size()
	await _surface_click("map", map.point_for_en(Vector2(900, 1700)), MOUSE_BUTTON_RIGHT)
	_check(map.lines.size() == 1, "right-clicking a world-paper endpoint erases its line")
	_check(Game.recorded_entries.size() == records_before, "erasing geometry preserves already written observations")

	# Raise the real held board; erase a row and type text through its viewport.
	await _click_control(_main.hud.find_child("ToolHandboard", true, false))
	_check(_main.player.handboard_raised, "HUD raises the physical handboard")
	var handboard: HandboardView = _main.views.handboard
	var first_id := int(Game.recorded_entries[0].id)
	await _surface_control("handboard", handboard.entry_control(first_id), MOUSE_BUTTON_RIGHT)
	_check(Game.recorded_entries.size() == records_before - 1, "right-click erases one recorded row through the physical paper")
	var notes: TextEdit = handboard.find_child("FreehandNotes", true, false)
	await _surface_control("handboard", notes)
	await _type_text("Map correction.")
	_check(Game.field_notes_text == "Map correction.", "world TextEdit receives actual keyboard text including shortcut letters")
	_check(_main.player.handboard_raised and not _main.player.compass_raised, "typing M/C does not trigger tool shortcuts")
	await _click_control(_main.hud.find_child("ToolHandboard", true, false))
	_check(not _main.player.handboard_raised, "HUD notes toggle lowers the real board")

	# The actual compass face must win over any farther map surface behind it.
	_main.player.look_heading(26.5, -1.6)
	await _click_control(_main.hud.find_child("ToolCompass", true, false))
	_check(_main.player.compass_raised, "HUD raises the physical compass")
	await _click_at(_main.player.camera.unproject_position(_main.player.compass_position()))
	_check(is_equal_approx(float(Game.notepad.get("bearing", 0)), 26.5), "clicking the real compass face records its bearing")
	await _click_control(_main.hud.find_child("ToolCompass", true, false))
	_main.player.reset_post()
	await _key(KEY_F)
	_check(_main.ranging.equipped == "rangefinder", "rangefinder can be carried as an actual prop")
	await _ranging_action("RangeCoarseWheel", MOUSE_BUTTON_WHEEL_UP)
	await _ranging_action("RangeFineWheel", MOUSE_BUTTON_WHEEL_UP)
	_check(is_equal_approx(_main.ranging.drum, 1026), "separate physical range wheels provide25m and1m adjustments")
	await _ranging_action("MeasureButton")
	_check(is_equal_approx(float(Game.notepad.get("range", 0)), 1026), "real instrument measure button records its range")
	await _ranging_action("Eyepiece")
	_check(_main.ranging.optics_active, "actual eyepiece enters the carried optic")
	await _key(KEY_V)
	_check(not _main.ranging.optics_active, "view shortcut lowers the optic")
	await _key(KEY_P)
	if not _check(_main.ranging.deployed, "portable rangefinder can be placed on clear floor"):
		return
	var initial_yaw: float = _main.ranging.yaw
	await _ranging_action("PanCoarseWheel", MOUSE_BUTTON_WHEEL_UP)
	await _ranging_action("PanFineWheel", MOUSE_BUTTON_WHEEL_UP)
	_check(absf(wrapf(_main.ranging.yaw - initial_yaw, -180, 180) - 5.1) < 0.01, "tripod has separate coarse and fine mechanical traverse")
	var pan_marker: Node3D = _main.ranging.tripod.find_child("PanCoarseWheelHit", true, false)
	_main.player.focus_at(_main.player.position, pan_marker.global_position)
	await _click_control(_main.hud.find_child("ToolMap", true, false))
	var pan_point: Vector2 = _main.player.camera.unproject_position(pan_marker.global_position)
	_check(not reference.ray_projection(_main.player.camera, pan_point).is_empty(), "held map physically covers the tripod control ray")
	var protected_yaw: float = _main.ranging.yaw
	await _click_at(pan_point, MOUSE_BUTTON_WHEEL_UP)
	_check(is_equal_approx(_main.ranging.yaw, protected_yaw), "read-only held paper blocks tripod clicks through it")
	await _click_control(_main.hud.find_child("ToolMap", true, false))
	await _ranging_action("CarryHandle")
	_check(not _main.ranging.deployed and _main.ranging.equipped == "rangefinder", "real carry handle picks up the tripod instrument")
	await _key(KEY_F)
	await _key(KEY_B)
	_check(_main.ranging.equipped == "binoculars" and _main.ranging.optics_active, "B looks directly through the separate binocular tool")
	await _key(KEY_B)
	_check(not _main.ranging.optics_active and get_viewport().get_camera_3d() == _main.player.camera, "lowering binoculars restores the room camera")

	# AIR frequency and the two dedicated card-table actions are world hotspots.
	await _printed_air_lines()
	await _world_hotspot("card_print")
	_check(Game.has_reference_card() and Game.card_mount == "printer", "dedicated print control produces a paper reference")
	await _world_hotspot("card_take")
	_check(Game.card_carried, "separate card-table pickup hotspot takes the paper")
	_main.focus_station("map")
	await _frames()
	await _surface_control("map", map.card_button)
	_check(Game.card_mount == "map", "optional carried card can be pinned beside the map")
	await _surface_control("map", map.card_button)
	_check(Game.card_carried, "pinned map card can be taken again")

	# Card-free radio operation uses only the imported mechanical controls.
	_main.focus_station("radio")
	await _frames()
	var initial: float = Game.radio.freq
	_check(not Game.card_inserted, "no reference card is attached to the radio")
	_check(not _main.surfaces.has("radio") and not _main.surfaces.has("scope"), "radio and optics use physical geometry instead of flat control surfaces")
	_check(str(Game.card.grid).is_empty(), "carrying and pinning reference paper never fills radio digits")
	var target_digits := "251152"
	for digit in 6:
		for detent in target_digits.substr(digit, 1).to_int():
			await _mechanical_action("GridDigitWheel%d" % (digit + 1), MOUSE_BUTTON_WHEEL_UP)
	_check(str(Game.card.grid) == "251-152", "all six target digits are entered manually on modeled wheels")
	await _mechanical_action("GridDigitWheel6", MOUSE_BUTTON_WHEEL_UP)
	_check(str(Game.card.grid) == "251-153", "actual grid digit wheel changes one manual coordinate digit")
	await _mechanical_action("GridDigitWheel6", MOUSE_BUTTON_WHEEL_DOWN)
	_check(str(Game.card.grid) == "251-152", "grid thumbwheel can restore the intended target")
	_check(is_equal_approx(Game.radio.freq, initial), "grid wheels and carrying paper never tune the radio")
	_main.focus_station("tuning")
	await _frames()
	await _click_control(_main.hud.find_child("ToolMap", true, false))
	var covered_wheel: Vector2 = _main.player.camera.unproject_position(_main.mechanical_radio.control_position("CoarseTuneWheel"))
	_check(not reference.ray_projection(_main.player.camera, covered_wheel).is_empty(), "held map physically covers a receiver wheel")
	await _click_at(covered_wheel, MOUSE_BUTTON_WHEEL_UP)
	_check(is_equal_approx(Game.radio.freq, initial), "held reference paper cannot tune the radio behind it")
	await _click_control(_main.hud.find_child("ToolMap", true, false))
	await _mechanical_action("CoarseTuneWheel", MOUSE_BUTTON_WHEEL_UP)
	_check(is_equal_approx(Game.radio.freq, initial + 1), "large modeled coarse wheel changes one MHz")
	await _mechanical_action("CoarseTuneWheel", MOUSE_BUTTON_WHEEL_DOWN)
	await _mechanical_action("TypeWheel", MOUSE_BUTTON_WHEEL_UP)
	_check(Game.radio.active_set == "UHF", "actual type cog selects the next receiver")
	await _mechanical_action("FineTuneWheel", MOUSE_BUTTON_WHEEL_UP)
	var saved_uhf: float = Game.radio.freq
	await _mechanical_action("TypeWheel", MOUSE_BUTTON_WHEEL_DOWN)
	_check(is_equal_approx(Game.radio.freq, initial), "switching sets preserves their independent tuning")
	await _mechanical_action("TypeWheel", MOUSE_BUTTON_WHEEL_UP)
	_check(is_equal_approx(Game.radio.freq, saved_uhf), "UHF restores the player's chosen frequency")
	await _mechanical_action("TypeWheel", MOUSE_BUTTON_WHEEL_DOWN)
	for channel in 14:
		await _mechanical_action("FineTuneWheel", MOUSE_BUTTON_WHEEL_UP)
	_check(is_equal_approx(Game.radio.freq, 124.350), "separate modeled fine wheel reaches the exact AIR channel")
	await _mechanical_drag("FineTuneWheel", Vector2(24, 0))
	_check(is_equal_approx(Game.radio.freq, 124.400), "actual fine wheel can be dragged through two detents")
	await _mechanical_action("FineTuneWheel", MOUSE_BUTTON_WHEEL_DOWN)
	await _mechanical_action("FineTuneWheel", MOUSE_BUTTON_WHEEL_DOWN)
	await _mechanical_action("GeneratorLever")
	Game.radio.tick(Radio.WARM_TIME + 0.1)
	_check(str(Game.card.flight) == "dive_bomber", "tuning the printed net contacts its aircraft")
	_main.focus_station("transmit")
	await _frames()
	await _mechanical_action("TransmitButton")
	_check(Game.radio.phase == Radio.Phase.SENDING, "physical handset transmits without an attached data card")
	Game.radio.tick(Radio.SEND_TIME + 0.1)
	await _frames()
	await _mechanical_action("RepeatButton")
	_check(Game.radio.phase == Radio.Phase.SENDING, "SAY AGAIN remains clickable beside the lowered handboard")
	Game.radio.tick(Radio.SEND_TIME + 0.1)
	await _frames()
	await _mechanical_action("ConfirmButton")
	_check(Game.radio.phase == Radio.Phase.INBOUND, "physical readback control confirms the call")
	await _mechanical_action("ClearLever")
	_check(not Game.radio.cleared, "readback acknowledgement is separate from attack clearance")
	Game.radio.tick(maxf(Game.radio.timer - Radio.RUN_IN_TIME + 0.1, 0.1))
	await _frames()
	await _mechanical_action("ClearLever")
	_check(Game.radio.cleared, "physical clearance control clears the run-in")
	await _mechanical_action("AbortLever")
	_check(Game.radio.phase == Radio.Phase.IDLE, "physical abort control remains usable")
	_main.focus_station("map")
	await _frames()
	var saved_count := map.lines.size()
	var saved_rotation: float = _main.player.rotation.y
	var drag_from: Vector2 = _main.surfaces.map.viewport_point_on_screen(_main.player.camera, map.point_for_en(Vector2(510, 1020)))
	_move(drag_from)
	_main.player.active = true
	_button(drag_from, MOUSE_BUTTON_RIGHT, true)
	_move(drag_from + Vector2(40, 0), MOUSE_BUTTON_MASK_RIGHT)
	_button(drag_from + Vector2(40, 0), MOUSE_BUTTON_RIGHT, false)
	await _frames()
	_check(not is_equal_approx(_main.player.rotation.y, saved_rotation), "right-drag turns the player while keeping the pointer visible")
	_check(map.lines.size() == saved_count, "right-drag over a plotted line does not erase it as a click")
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and _main.mode == "walk", "all interaction finishes in the room with visible pointer")


func _world_hotspot(station_id: String) -> void:
	for station: Dictionary in _main.tower.stations:
		if str(station.id) == station_id:
			var foot := Vector3(-2.65, Tower.FLOOR_Y, 0.9) if station_id.begins_with("card_") else Vector3(station.pos.x, Tower.FLOOR_Y, station.pos.z - 1.1)
			_main.player.focus_at(foot, station.pos)
			await _frames()
			await _click_at(_main.player.camera.unproject_position(station.pos))
			return
	_failures.append("world hotspot missing: " + station_id)


func _printed_air_lines() -> void:
	var lines: Array = _main.tower.stations.filter(func(station: Dictionary) -> bool: return str(station.id) == "frequency_note")
	_check(lines.size() >= 2, "orders present separate visible AIR net lines")
	for station: Dictionary in lines:
		var label := station.get("hit_anchor") as Label3D
		if not _check(label != null, "AIR hit anchor is the actual printed line label"):
			continue
		var bounds := label.get_aabb()
		_check(bounds.size.x > 0 and bounds.size.y > 0, "printed AIR text has visible glyph bounds")
		var center := label.to_global(bounds.get_center())
		_main.player.focus_at(Vector3(center.x, Tower.FLOOR_Y, center.z - 1.1), center)
		await _frames()
		await _click_at(_main.player.camera.unproject_position(center))
		_check(is_equal_approx(float(Game.notepad.get("frequency", 0)), float(station.frequency)), "clicking the visible AIR line records its own frequency")
		_check(str(Game.notepad.get("radio_set", "")) == str(station.set_id), "clicking the visible AIR line records its own receiver")


func _mechanical_action(id: String, button: int = MOUSE_BUTTON_LEFT) -> void:
	var mechanism: MechanicalRadio = _main.mechanical_radio
	var point: Vector2 = _main.player.camera.unproject_position(mechanism.control_position(id))
	_check(get_viewport().get_visible_rect().has_point(point), "radio control is on screen at its operator position: " + id)
	_check(str(mechanism.hit_test(_main.player.camera, point).get("id", "")) == id, "real radio actuator can be targeted: " + id)
	await _click_at(point, button)


func _mechanical_drag(id: String, movement: Vector2) -> void:
	var point: Vector2 = _main.player.camera.unproject_position(_main.mechanical_radio.control_position(id))
	_move(point)
	_button(point, MOUSE_BUTTON_LEFT, true)
	_move(point + movement, MOUSE_BUTTON_MASK_LEFT)
	_button(point + movement, MOUSE_BUTTON_LEFT, false)
	await _frames()


func _ranging_action(id: String, button: int = MOUSE_BUTTON_LEFT) -> void:
	var root: Node3D = _main.ranging.tripod if id.begins_with("Pan") or id.begins_with("Elevation") else _main.ranging.body
	var marker := root.find_child(id + "Hit", true, false) as Node3D
	if not _check(marker != null, "authored ranging control exists: " + id):
		return
	var point: Vector2 = _main.player.camera.unproject_position(marker.global_position)
	var actual: Dictionary = _main.ranging.hit_test(_main.player.camera, point)
	_check(str(actual.get("id", "")) == id, "real optical actuator can be targeted: %s (hit %s)" % [id, actual.get("id", "nothing")])
	await _click_at(point, button)


func _surface_control(id: String, control: Control, button: int = MOUSE_BUTTON_LEFT) -> void:
	if not _check(control != null and control.is_visible_in_tree(), "surface control exists on " + id):
		return
	await _surface_click(id, control.get_global_transform_with_canvas() * (control.size * 0.5), button)


func _surface_click(id: String, point: Vector2, button: int = MOUSE_BUTTON_LEFT) -> void:
	await _click_at(_main.surfaces[id].viewport_point_on_screen(_main.player.camera, point), button)


func _surface_wheel(id: String, point: Vector2, direction: int = 1) -> void:
	await _click_at(_main.surfaces[id].viewport_point_on_screen(_main.player.camera, point), MOUSE_BUTTON_WHEEL_UP if direction > 0 else MOUSE_BUTTON_WHEEL_DOWN)


func _surface_drag(id: String, from: Vector2, to: Vector2) -> void:
	var surface: WorldSurface = _main.surfaces[id]
	var first := surface.viewport_point_on_screen(_main.player.camera, from)
	var last := surface.viewport_point_on_screen(_main.player.camera, to)
	_move(first)
	_button(first, MOUSE_BUTTON_LEFT, true)
	_move(last, MOUSE_BUTTON_MASK_LEFT)
	_button(last, MOUSE_BUTTON_LEFT, false)
	await _frames()


func _click_control(control: Control) -> void:
	if _check(control != null, "HUD/menu control exists"):
		await _click_at(control.get_global_transform_with_canvas() * (control.size * 0.5))


func _click_at(point: Vector2, button: int = MOUSE_BUTTON_LEFT) -> void:
	_move(point)
	_button(point, button, true)
	_button(point, button, false)
	await _frames()


func _move(point: Vector2, mask: int = 0) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	event.relative = point - _pointer
	event.button_mask = mask
	_pointer = point
	Input.parse_input_event(event)


func _button(point: Vector2, index: int, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = index
	event.pressed = pressed
	event.button_mask = (MOUSE_BUTTON_MASK_LEFT if index == MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_RIGHT if index == MOUSE_BUTTON_RIGHT else 0) if pressed else 0
	Input.parse_input_event(event)


func _type_text(value: String) -> void:
	for character in value:
		var event := InputEventKey.new()
		event.unicode = character.unicode_at(0)
		event.keycode = character.to_upper().unicode_at(0)
		event.physical_keycode = event.keycode
		event.pressed = true
		Input.parse_input_event(event)
		event = event.duplicate()
		event.pressed = false
		Input.parse_input_event(event)
	await _frames()


func _key(code: int, command: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.ctrl_pressed = command and OS.get_name() != "macOS"
	event.meta_pressed = command and OS.get_name() == "macOS"
	event.pressed = true
	Input.parse_input_event(event)
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	await _frames()
