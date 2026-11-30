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
	Sound.set_muted(_muted, false)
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
	Game.campaign.configure_profile("", false)
	_main = load("res://scenes/main.tscn").instantiate()
	_main.voice_persistent = false
	add_child(_main)
	await _frames(4)
	await _click_control(_main.views.title.find_child("MissionChoice1", true, false))
	if not _check(_main.mode == "walk" and Game.running, "clicking the First light mission starts the real mission directly"):
		return
	Sound.set_muted(true, false)
	_main.valley.set_process(false)
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "pointer remains visible during play")
	_check(get_viewport().get_camera_3d() == _main.player.camera, "room uses the single player camera")
	var initial_player: Transform3D = _main.player.global_transform
	var initial_camera: Transform3D = _main.player.camera.global_transform
	for removed_button: String in ["ToolPlotting", "ToolTransmit", "ToolTuning"]:
		_check(_main.hud.find_child(removed_button, true, false) == null, "HUD has no station teleport button: " + removed_button)
	for removed_shortcut: int in [KEY_T, KEY_U]:
		await _key(removed_shortcut)
	_check(_main.player.global_transform.is_equal_approx(initial_player) and _main.player.camera.global_transform.is_equal_approx(initial_camera), "T/U cannot teleport the player or station camera")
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
	ReviewPose.at_station(_main, "map") # Controlled operator pose, never a gameplay shortcut.
	await _frames()
	_check(_main.views.map.get_viewport() == _main.surfaces.map.viewport, "map controls render on the world surface")
	var map: MapView = _main.views.map
	_assert_map_operator_pose(map)
	await _surface_drag("map", map.point_for_en(Vector2.ZERO), map.point_for_en(Vector2(510, 1020)))
	_check(map.lines.size() == 1, "an actual held pencil drag draws a measured line")
	_check(not Game.notepad.has("grid"), "drawing alone does not write observations")
	await _surface_control("map", map.plot_button)
	_check(str(Game.notepad.get("grid", "")) == "251-152", "RECORD GRID writes the line endpoint onto the handboard")
	_check(Game.radio.drafts.is_empty(), "map observations never create spoken radio orders")
	_check(absf(float(Game.notepad.get("range", 0)) - Vector2(510, 1020).length()) < 1, "line distance is recorded in metres")
	_check(absf(float(Game.notepad.get("bearing", 0)) - 26.565) < 0.1, "line bearing is recorded from its two coordinates")
	var records_before: int = Game.recorded_entries.size()
	await _surface_click("map", map.point_for_en(Vector2(510, 1020)))
	_check(Game.recorded_entries.size() == records_before + 1, "clicking an existing endpoint writes a new observation")
	await _surface_control("map", map.tool_buttons.measure)
	await _surface_drag("map", map.point_for_en(Vector2(-600, 1500)), map.point_for_en(Vector2(900, 1700)))
	_check(map.lines.size() == 2, "multiple plotted lines remain on the paper")
	records_before = Game.recorded_entries.size()
	await _surface_click("map", map.point_for_en(Vector2(900, 1700)), MOUSE_BUTTON_RIGHT)
	_check(map.lines.size() == 1, "right-clicking a world-paper endpoint erases its line")
	_check(Game.recorded_entries.size() == records_before, "erasing geometry preserves already written observations")
	await _map_constructions(map)
	records_before = Game.recorded_entries.size()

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
	_main.player._process(1.0) # Advance the magnetic needle's settling clock deterministically.
	_check(is_equal_approx(_main.player.compass_reading(), 26.5), "the physical compass card settles on the sighted bearing")
	await _click_at(_main.player.camera.unproject_position(_main.player.compass_position()))
	_check(is_equal_approx(float(Game.notepad.get("bearing", 0)), _main.player.compass_reading()), "clicking the real compass face records its actual card reading")
	await _click_control(_main.hud.find_child("ToolCompass", true, false))
	_main.player.reset_post()
	var operator_pose: Transform3D = _main.player.global_transform
	var observer_eye: Transform3D = _main.player.camera.transform
	await _key(KEY_F)
	_check(_main.ranging.equipped == "", "obsolete F key does not equip a rangefinder")
	await _key(KEY_R)
	_check(_main.ranging.equipped == "rangefinder" and not _main.ranging.optics_active, "R equips the actual rangefinder in carry mode")
	var original_fov: float = _main.ranging.rangefinder_fov
	await _ranging_action("ZoomCoarseWheel", MOUSE_BUTTON_WHEEL_UP)
	await _ranging_action("ZoomFineWheel", MOUSE_BUTTON_WHEEL_UP)
	_check(_main.ranging.rangefinder_fov < original_fov, "separate physical zoom wheels adjust the instrument's optics")
	var recorded_range: float = float(Game.notepad.get("range", -1))
	await _ranging_action("RangeReadout")
	_check(is_equal_approx(float(Game.notepad.get("range", -1)), recorded_range), "an undeployed instrument cannot copy an invented range into notes")
	await _ranging_action("Eyepiece")
	_check(not _main.ranging.optics_active, "carried rangefinder eyepiece cannot be used before placement")
	await _key(KEY_V)
	_check(_main.ranging.equipped == "rangefinder" and not _main.ranging.optics_active, "V is reserved for binocular lowering and leaves held rangefinder unchanged")
	_check(_main.player.global_transform.is_equal_approx(operator_pose) and _main.player.camera.transform.is_equal_approx(observer_eye), "R equip and V never change the observer's physical pose or gaze")
	await _key(KEY_P)
	if not _check(_main.ranging.deployed and not _main.ranging.optics_active and get_viewport().get_camera_3d() == _main.player.camera, "P places the tripod while leaving the observer outside the sight"):
		return
	_check(_main.player.global_transform.is_equal_approx(operator_pose) and _main.player.camera.transform.is_equal_approx(observer_eye), "placement preserves the observer's body and gaze")
	await _key(KEY_R)
	_check(_main.ranging.optics_active and get_viewport().get_camera_3d() == _main.ranging.view_camera, "R enters the nearby placed eyepiece as a separate action")
	var original_rf_yaw: float = _main.ranging.yaw
	var optical_pointer := Vector2(get_viewport().get_visible_rect().size) * 0.5
	_move(optical_pointer)
	_button(optical_pointer, MOUSE_BUTTON_RIGHT, true)
	_move(optical_pointer + Vector2(40, 30), MOUSE_BUTTON_MASK_RIGHT)
	_button(optical_pointer + Vector2(40, 30), MOUSE_BUTTON_RIGHT, false)
	await _frames()
	_check(not is_equal_approx(_main.ranging.yaw, original_rf_yaw) and _main.ranging.pitch < 0, "right-drag aims the placed instrument horizontally and vertically")
	await _key(KEY_V)
	_check(_main.ranging.optics_active, "V never exits or remotely re-enters the rangefinder")
	_check(_main.player.global_transform.is_equal_approx(operator_pose) and _main.player.camera.transform.is_equal_approx(observer_eye), "placing and aiming the tripod leaves the observer's body and camera pose unchanged")
	await _key(KEY_R)
	_check(_main.ranging.deployed and not _main.ranging.optics_active, "R leaves the optical view while keeping the rangefinder on its tripod")
	_check(_main.player.global_transform.is_equal_approx(operator_pose) and _main.player.camera.transform.is_equal_approx(observer_eye), "leaving a differently aimed rangefinder never rotates or teleports the observer")
	await _rangefinder_reach()
	var initial_yaw: float = _main.ranging.yaw
	await _ranging_action("PanCoarseWheel", MOUSE_BUTTON_WHEEL_UP)
	await _ranging_action("PanFineWheel", MOUSE_BUTTON_WHEEL_UP)
	_check(absf(wrapf(_main.ranging.yaw - initial_yaw, -180, 180) - 5.1) < 0.01, "tripod has separate coarse and fine mechanical traverse")
	await _ranging_action("BearingReadout")
	_check(is_equal_approx(float(Game.notepad.get("bearing", -1)), _main.ranging.bearing()), "clicking the rangefinder compass window records the deployed instrument bearing")
	await _ranging_action("ElevationReadout")
	_check(is_equal_approx(float(Game.notepad.get("elevation", INF)), snappedf(_main.ranging.pitch, 0.01)), "clicking the exterior elevation window records the instrument angle through Main")
	var pan_marker: Node3D = _main.ranging.tripod.find_child("PanCoarseWheelHit", true, false)
	_main.player.focus_at(_main.player.position, pan_marker.global_position)
	await _click_control(_main.hud.find_child("ToolMap", true, false))
	var pan_point: Vector2 = _main.player.camera.unproject_position(pan_marker.global_position)
	_check(not reference.ray_projection(_main.player.camera, pan_point).is_empty(), "held map physically covers the tripod control ray")
	var protected_yaw: float = _main.ranging.yaw
	await _click_at(pan_point, MOUSE_BUTTON_WHEEL_UP)
	_check(is_equal_approx(_main.ranging.yaw, protected_yaw), "read-only held paper blocks tripod clicks through it")
	await _click_control(_main.hud.find_child("ToolMap", true, false))
	var pickup_pose: Transform3D = _main.player.global_transform
	var pickup_eye: Transform3D = _main.player.camera.transform
	await _ranging_action("Eyepiece")
	_check(_main.ranging.optics_active, "actual placed eyepiece re-enters the instrument view")
	await _key(KEY_P)
	_check(not _main.ranging.deployed and not _main.ranging.optics_active and _main.ranging.equipped == "rangefinder", "P picks up from optical view and returns to held carry mode")
	_check(_main.player.global_transform.is_equal_approx(pickup_pose) and _main.player.camera.transform.is_equal_approx(pickup_eye), "eyepiece entry and pickup preserve the observer's pre-instrument view")
	await _key(KEY_R)
	_check(_main.ranging.equipped == "", "R stows the picked-up rangefinder")
	_main.player.look_heading(137, -6)
	var binocular_aim: Transform3D = _main.player.camera.get_camera_transform()
	await _key(KEY_B)
	_check(_main.ranging.equipped == "binoculars" and _main.ranging.optics_active, "B looks directly through the separate binocular tool")
	_check(_main.ranging.view_camera.global_transform.is_equal_approx(binocular_aim), "binoculars point exactly along the current observer camera after using the tripod")
	await _key(KEY_B)
	_check(not _main.ranging.optics_active and get_viewport().get_camera_3d() == _main.player.camera, "lowering binoculars restores the room camera")
	await _key(KEY_B)
	await _key(KEY_V)
	_check(_main.ranging.equipped == "" and not _main.ranging.optics_active and not _main.ranging.binocular_model.is_visible_in_tree(), "B followed by V fully stows the binocular prop")
	await _clock_reading()

	# AIR frequency and the two dedicated card-table actions are world hotspots.
	await _printed_air_lines()
	await _world_hotspot("card_print")
	_check(Game.has_data_card() and Game.card_mount == "printer", "dedicated print control produces a paper reference")

	# The side panel programs memories; front controls operate A/B and the mic.
	ReviewPose.at_station(_main, "transmit")
	await _frames()
	var initial: float = Game.radio.presets.R1.frequency
	_check(not Game.card_inserted, "reference cards are optional at the radio")
	_check(not _main.surfaces.has("radio") and not _main.surfaces.has("scope"), "radio and optics are physical geometry")
	_check(Game.radio.drafts.is_empty(), "printed references never create a spoken target order")
	for removed: String in ["GridDigitWheel1", "HeadingCoarseWheel", "ConfirmButton", "RepeatButton", "ClearLever", "AbortLever"]:
		_check(not _main.mechanical_radio.controls.has(removed), "old target/action control is absent: " + removed)
	ReviewPose.at_station(_main, "tuning")
	await _frames()
	await _click_control(_main.hud.find_child("ToolMap", true, false))
	var covered_wheel: Vector2 = _main.player.camera.unproject_position(_main.mechanical_radio.control_position("CoarseTuneWheel"))
	_check(not reference.ray_projection(_main.player.camera, covered_wheel).is_empty(), "held map physically covers the side tuning wheel")
	await _click_at(covered_wheel, MOUSE_BUTTON_WHEEL_UP)
	_check(is_equal_approx(float(Game.radio.presets.R1.frequency), initial), "held reference paper blocks tuning the cabinet behind it")
	await _click_control(_main.hud.find_child("ToolMap", true, false))
	await _mechanical_action("CoarseTuneWheel", MOUSE_BUTTON_WHEEL_UP)
	_check(is_equal_approx(float(Game.radio.presets.R1.frequency), initial + 1), "modeled coarse wheel changes one MHz")
	await _mechanical_action("CoarseTuneWheel", MOUSE_BUTTON_WHEEL_DOWN)
	await _mechanical_action("TypeWheel", MOUSE_BUTTON_WHEEL_UP)
	_check(Game.radio.program_memory == "R1" and Game.radio.presets.R1.type == "UHF", "side type cog programs the selected memory")
	await _mechanical_action("FineTuneWheel", MOUSE_BUTTON_WHEEL_UP)
	await _mechanical_action("TypeWheel", MOUSE_BUTTON_WHEEL_DOWN)
	_check(Game.radio.presets.R1.type == "VHF" and is_equal_approx(float(Game.radio.presets.R1.frequency), initial), "changing type restores a valid programmed channel")
	await _tune_mechanical_radio(124.35)
	await _mechanical_drag("FineTuneWheel", Vector2(24, 0))
	_check(is_equal_approx(float(Game.radio.presets.R1.frequency), 124.400), "fine wheel responds to a captured two-detent drag")
	await _mechanical_action("FineTuneWheel", MOUSE_BUTTON_WHEEL_DOWN)
	await _mechanical_action("FineTuneWheel", MOUSE_BUTTON_WHEEL_DOWN)
	await _tune_mechanical_radio(float(Game.radio.air_nets[0].frequency))
	await _mechanical_action("GeneratorLever")
	Game.radio.tick(Radio.WARM_TIME + .1)
	await _mechanical_action("AssignAButton")
	_check(Game.radio.contact_flight("A") == "dive_bomber", "LOAD A monitors the manually tuned Anvil net")
	await _mechanical_action("RadioSelectWheel", MOUSE_BUTTON_WHEEL_UP)
	await _tune_mechanical_radio(float(Game.radio.air_nets[1].frequency))
	await _mechanical_action("AssignBButton")
	_check(Game.radio.contact_flight("B") == "fighter" and Game.radio.contact_flight("A") == "dive_bomber", "LOAD B monitors Magpie while A keeps Anvil")
	var memories: Dictionary = Game.radio.presets.duplicate(true)
	await _mechanical_action("RadioSelectWheel", MOUSE_BUTTON_WHEEL_DOWN)
	for memory: String in Radio.RADIO_IDS:
		_check(Game.radio.program_memory == memory and Game.radio.presets[memory] == memories[memory], "side selector retains the saved memory: " + memory)
		var lamps: Dictionary = _main.mechanical_radio.get("_lamp_materials")
		for id: String in Radio.RADIO_IDS:
			for material: BaseMaterial3D in lamps.get(id, []):
				_check(material.emission_enabled == (id == memory), "programming lamp identifies the memory being edited")
		await _mechanical_action("RadioSelectWheel", MOUSE_BUTTON_WHEEL_UP)
	_check(Game.radio.tx_slot == "A", "programming all five memories never changes transmit selection")
	await _mechanical_action("NoteR1")
	_check(Game.notepad.has("radio_memory_R1"), "clicking the side R1 label records its actual saved channel")
	ReviewPose.at_station(_main, "transmit")
	await _frames()
	var side_point: Vector2 = _main.player.camera.unproject_position(_main.mechanical_radio.control_position("FineTuneWheel"))
	_check(str(_main.mechanical_radio.hit_test(_main.player.camera, side_point).get("id", "")) != "FineTuneWheel", "front operator cannot click through to the right-hand tuning face")
	await _mechanical_action("TxSelectorLever")
	_check(Game.radio.tx_slot == "B" and Game.radio.program_memory == "R1", "front A/B selector changes TX independently of programming")
	await _mechanical_action("VolumeWheelA", MOUSE_BUTTON_WHEEL_DOWN)
	_check(is_equal_approx(float(Game.radio.receivers.A.volume), .70) and is_equal_approx(float(Game.radio.receivers.B.volume), .75), "A volume knob leaves B volume unchanged")
	await _mechanical_action("SquelchLeverB")
	_check(not bool(Game.radio.receivers.B.squelch) and bool(Game.radio.receivers.A.squelch), "front B squelch changes only its own receiver")
	var microphone_events := {"pressed": 0, "released": 0}
	_main.mechanical_radio.ptt_pressed.connect(func(): microphone_events.pressed += 1)
	_main.mechanical_radio.ptt_released.connect(func(): microphone_events.released += 1)
	var ptt: Vector2 = _main.player.camera.unproject_position(_main.mechanical_radio.control_position("TransmitButton"))
	_check(str(_main.interactable_at(ptt).get("id", "")) == "TransmitButton", "real central microphone button is reachable beside the notes")
	_move(ptt)
	_button(ptt, MOUSE_BUTTON_LEFT, true)
	_move(ptt + Vector2(220, -120), MOUSE_BUTTON_MASK_LEFT)
	_button(ptt + Vector2(220, -120), MOUSE_BUTTON_LEFT, false)
	await _frames()
	_check(microphone_events.pressed == 1 and microphone_events.released == 1 and not _main.mechanical_radio.is_dragging(), "PTT is held through mouse motion and released once outside its geometry")
	_check(Game.radio.active_conversations().is_empty(), "a mic click with no interpreted speech never invents a target order")
	for absent: String in ["contact", "status", "heading", "digit0", "reference"]:
		_check(not _main.mechanical_radio.readouts.has(absent), "cabinet has no pilot/status/manual-order display: " + absent)
	ReviewPose.at_station(_main, "map")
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


func _assert_map_operator_pose(map: MapView) -> void:
	_check(is_equal_approx(_main.player.position.y, Tower.FLOOR_Y) and is_equal_approx(_main.player.camera.position.y, Player.EYE_HEIGHT), "plotting fixture uses normal standing height with feet on the floor")
	_check(is_equal_approx(_main.player.camera.fov, Player.FOV_NORMAL), "plotting fixture uses the normal walking field of view")
	var paper: WorldSurface = _main.surfaces.map
	var controls: Array[Control] = [map.plot_button]
	_check(map.find_child("BearingInput", true, false) == null and map.find_child("RangeInput", true, false) == null, "plotting has no typed bearing or radius fields")
	_check(map._chart_rect().get_area() > map.design_size.x * map.design_size.y * .80, "the geographic grid fills the paper beside compact left tools")
	_check(is_equal_approx(paper.physical_size.aspect(), Vector2(paper.viewport.size).aspect()), "the wide paper and viewport preserve the printed map aspect")
	var east := map.point_for_en(Vector2(100,0)) - map.point_for_en(Vector2.ZERO)
	var north := map.point_for_en(Vector2(0,100)) - map.point_for_en(Vector2.ZERO)
	_check(absf(east.length() - north.length()) < .001, "equal east and north distances retain the same physical map scale")
	for button: Button in map.tool_buttons.values():
		controls.append(button)
	for control: Control in controls:
		for corner: Vector2 in [Vector2(2, 2), Vector2(control.size.x - 2, 2), control.size - Vector2(2, 2), Vector2(2, control.size.y - 2)]:
			var texture_point := control.get_global_transform_with_canvas() * corner
			var screen_point := paper.viewport_point_on_screen(_main.player.camera, texture_point)
			_check(get_viewport().get_visible_rect().grow(-4).has_point(screen_point), "entire plotting control fits the standing view: " + str(control.name))
			var hit: Dictionary = _main.surface_at(screen_point)
			_check(hit.get("surface") == paper, "plotting control is physically reachable without foreground obstruction: " + str(control.name))


func _rangefinder_reach() -> void:
	var near_position: Vector3 = _main.player.position
	var use := _main.hud.find_child("ToolRangefinder", true, false) as Button
	var pickup := _main.hud.find_child("ToolDeploy", true, false) as Button
	_check(not use.disabled and not pickup.disabled and use.text.contains("USE RF"), "near a placed rangefinder R enters and P picks up")
	_main.player.position = Vector3(-2.35, Tower.FLOOR_Y, 0.95)
	await _frames()
	_check(not _main.ranging.within_reach(), "observer fixture is beyond the placed rangefinder's reach")
	_check(use.disabled and pickup.is_visible_in_tree() and pickup.disabled, "walking away disables distant sight and tripod pickup")
	await _key(KEY_R)
	await _key(KEY_P)
	_check(not _main.ranging.optics_active and _main.ranging.deployed, "distant R and P cannot operate the placed instrument")
	_main.player.position = near_position
	await _frames()
	_check(not use.disabled and not pickup.disabled, "returning within reach restores the placed instrument actions")
	await _key(KEY_R)
	_check(_main.ranging.optics_active and _main.ranging.deployed, "R re-enters the nearby placed rangefinder")
	await _key(KEY_R)
	_check(not _main.ranging.optics_active and _main.ranging.deployed, "R leaves it placed again")


func _map_constructions(map: MapView) -> void:
	var original_lines := map.lines.size()
	var drafts := Game.radio.drafts.duplicate(true)
	var heading := rad_to_deg(atan2(510, 1020))
	await _surface_control("map", map.tool_buttons.bearing)
	await _surface_drag("map", map.point_for_en(Vector2.ZERO), map.point_for_en(Vector2(510, 1020)))
	if not _check(map.bearing_rays.size() == 1, "dragging from tower toward the chart target draws a bearing ray"):
		return
	_check(map.bearing_rays[0].origin == Vector2.ZERO and absf(float(map.bearing_rays[0].bearing) - heading) < 0.001, "bearing ray derives its heading from the actual mouse stroke")
	await _surface_drag("map", map.point_for_en(Game.en_from_polar(heading, 1600)), map.point_for_en(Game.en_from_polar(30, 1000)))
	_check(map.bearing_rays.size() == 1 and absf(float(map.bearing_rays[0].bearing) - 30) < 0.001, "pulling an existing bearing line turns it without creating a second ray")
	await _surface_drag("map", map.point_for_en(Game.en_from_polar(30, 1600)), map.point_for_en(Vector2(510, 1020)))
	var shift := map.point_for_en(Vector2(100, 100)) - map.point_for_en(Vector2.ZERO)
	var grip := map.origin_grip_for(map.bearing_rays[0])
	await _surface_drag("map", grip, grip + shift)
	_check((map.bearing_rays[0].origin as Vector2).distance_to(Vector2(100, 100)) < 0.1, "dragging a bearing's square grip moves its origin")
	grip = map.origin_grip_for(map.bearing_rays[0])
	await _surface_drag("map", grip, grip - shift)
	await _surface_control("map", map.tool_buttons.distance)
	await _surface_drag("map", map.point_for_en(Vector2.ZERO), map.point_for_en(Vector2(1140, 0)))
	if not _check(map.distance_circles.size() == 1, "dragging centre to edge draws a range circle directly on the chart"):
		return
	_check(absf(float(map.distance_circles[0].radius) - 1140) < 0.1, "circle radius comes from the mouse distance in chart metres")
	await _surface_drag("map", map.point_for_en(Vector2(1140, 0)), map.point_for_en(Vector2(1300, 0)))
	_check(map.distance_circles.size() == 1 and absf(float(map.distance_circles[0].radius) - 1300) < 0.1, "pulling an existing circle's rim resizes it")
	grip = map.origin_grip_for(map.distance_circles[0])
	await _surface_drag("map", grip, grip + shift)
	_check((map.distance_circles[0].origin as Vector2).distance_to(Vector2(100, 100)) < 0.1, "dragging a circle's square grip moves its centre")
	grip = map.origin_grip_for(map.distance_circles[0])
	await _surface_drag("map", grip, grip - shift)
	await _surface_drag("map", map.point_for_en(Vector2(1300, 0)), map.point_for_en(Vector2(1140, 0)))
	var fixes := map.intersection_points()
	if not _check(fixes.size() == 1, "forward bearing ray has one in-chart crossing with the dragged circle"):
		return
	var crossing: Vector2 = fixes[0].point
	_check(crossing.distance_to(Vector2(510, 1020)) < 1, "drawn bearing and 1140 m radius locate the expected intersection")
	var clipped := map._clip_chart_segment(map._to_map(Vector2(-2400, 1000)), map._to_map(Vector2(2400, 1000)))
	var chart := map._chart_rect().grow(0.01)
	_check(clipped.size() == 2 and chart.has_point(clipped[0]) and chart.has_point(clipped[1]), "bearing strokes stop at the printed chart border")
	var clipped_circle := map._clip_chart_segment(map._to_map(Vector2(1140, 0)), map._to_map(Vector2(0, -1140)))
	_check(clipped_circle.size() == 2 and chart.has_point(clipped_circle[0]) and chart.has_point(clipped_circle[1]), "circle strokes crossing the lower border stay on the chart")
	await _surface_control("map", map.tool_buttons.mark)
	await _surface_click("map", map.point_for_en(crossing) + Vector2(7, -4))
	if not _check(map.marked_points.size() == 1, "point pencil marks a clicked line/circle crossing"):
		return
	_check(bool(map.marked_points[0].snapped) and (map.marked_points[0].point as Vector2).distance_to(crossing) < 0.01, "point snaps a near click to the exact drawn intersection")
	_check(str(Game.notepad.get("grid", "")) == "251-152" and absf(float(Game.notepad.get("range", 0)) - 1140) < 0.1, "marking the crossing records its grid and measured range on the handboard")
	_check(Game.radio.drafts == drafts, "drawing and recording a fix never creates or changes a spoken radio draft")
	var records := Game.recorded_entries.size()
	await _surface_click("map", map.point_for_en(crossing), MOUSE_BUTTON_RIGHT)
	_check(map.marked_points.is_empty(), "right-click erases the marked crossing independently")
	await _surface_click("map", map.point_for_en(Vector2(-1140, 0)), MOUSE_BUTTON_RIGHT)
	_check(map.distance_circles.is_empty(), "right-click on the circle erases the range construction")
	await _surface_click("map", map.point_for_en(Game.en_from_polar(heading, 1800)), MOUSE_BUTTON_RIGHT)
	_check(map.bearing_rays.is_empty() and map.lines.size() == original_lines, "right-click erases the ray without deleting measured lines")
	_check(Game.recorded_entries.size() == records and str(Game.notepad.get("grid", "")) == "251-152", "erasing drawn constructions preserves the written fix")
	await _surface_control("map", map.tool_buttons.measure)


func _clock_reading() -> void:
	var station: Dictionary = {}
	for candidate: Dictionary in _main.tower.stations:
		if str(candidate.id) == "clock_note":
			station = candidate
			break
	if not _check(not station.is_empty(), "actual wall clock has a reading hotspot"):
		return
	var face := station.get("hit_anchor") as Node3D
	if not _check(face != null and face.get_parent().find_child("HourHand", true, false) != null, "clock reading anchor belongs to the authored clock with moving hands"):
		return
	Game.tick(12.0)
	_main.player.focus_at(Vector3(1.4, Tower.FLOOR_Y, -0.4), station.pos, 45.0)
	await _frames()
	var records_before: int = Game.recorded_entries.size()
	# This corner lies inside the square broad phase but outside the round dial.
	var outside := face.to_global(Vector3(0.22, 0.22, 0))
	var outside_point: Vector2 = _main.player.camera.unproject_position(outside)
	_check(get_viewport().get_visible_rect().has_point(outside_point), "clock bezel test point is visible from the clear aisle")
	await _click_at(outside_point)
	_check(Game.recorded_entries.size() == records_before and not Game.notepad.has("time"), "clicking outside the circular clock face does not record time")
	var expected := int(floor(_main.tower.clock_seconds_since_midnight()))
	var point: Vector2 = _main.player.camera.unproject_position(station.pos)
	_check(get_viewport().get_visible_rect().has_point(point), "actual clock face is visible and reachable from the aisle")
	await _click_at(point)
	if not _check(Game.recorded_entries.size() == records_before + 1, "clicking the actual clock face writes one handboard reading"):
		return
	var entry: Dictionary = Game.recorded_entries[-1]
	var expected_text := "TIME " + Game.format_time_of_day(expected)
	_check(typeof(Game.notepad.get("time")) in [TYPE_INT, TYPE_FLOAT] and int(Game.notepad.get("time", -1)) == expected, "clock note stores a numeric seconds-since-midnight snapshot")
	_check(str(entry.text) == expected_text and expected_text.begins_with("TIME 08:40:"), "clock observation is written as a readable TIME 08:40:xx entry")
	Game.tick(7.0)
	await _frames()
	_check(int(floor(_main.tower.clock_seconds_since_midnight())) == expected + 7, "mission time advances independently of the recorded clock reading")
	_check(int(Game.notepad.get("time", -1)) == expected and str(entry.text) == expected_text, "later clock movement never changes an already written time")
	await _click_control(_main.hud.find_child("ToolHandboard", true, false))
	var handboard: HandboardView = _main.views.handboard
	await _surface_control("handboard", handboard.entry_control(int(entry.id)), MOUSE_BUTTON_RIGHT)
	_check(not Game.notepad.has("time") and Game.recorded_entries.size() == records_before, "right-clicking the written time removes only that clock observation")
	await _click_control(_main.hud.find_child("ToolHandboard", true, false))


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


func _tune_mechanical_radio(frequency: float) -> void:
	var definition: Dictionary = Game.radio.presets[Game.radio.program_memory]
	var coarse := int(frequency - float(definition.frequency))
	for tick in absi(coarse):
		await _mechanical_action("CoarseTuneWheel", MOUSE_BUTTON_WHEEL_UP if coarse > 0 else MOUSE_BUTTON_WHEEL_DOWN)
	var fine := roundi((frequency - float(definition.frequency)) / float(definition.step))
	for tick in absi(fine):
		await _mechanical_action("FineTuneWheel", MOUSE_BUTTON_WHEEL_UP if fine > 0 else MOUSE_BUTTON_WHEEL_DOWN)
	_check(is_equal_approx(float(definition.frequency), frequency), "actual coarse and fine controls reach the requested channel")


func _mechanical_action(id: String, button: int = MOUSE_BUTTON_LEFT) -> void:
	var mechanism: MechanicalRadio = _main.mechanical_radio
	var point: Vector2 = _main.player.camera.unproject_position(mechanism.control_position(id))
	_check(get_viewport().get_visible_rect().has_point(point), "radio control is on screen at its operator position: " + id)
	_check(str(mechanism.hit_test(_main.player.camera, point).get("id", "")) == id, "real radio actuator can be targeted: " + id)
	var routed: Dictionary = _main.interactable_at(point)
	_check(str(routed.get("id", "")) == id, "radio control is unobstructed through the real world routing: " + id)
	await _click_at(point, button)


func _mechanical_drag(id: String, movement: Vector2) -> void:
	var point: Vector2 = _main.player.camera.unproject_position(_main.mechanical_radio.control_position(id))
	var routed: Dictionary = _main.interactable_at(point)
	_check(str(routed.get("id", "")) == id, "a held radio wheel is unobstructed before dragging")
	_move(point)
	_button(point, MOUSE_BUTTON_LEFT, true)
	_check(_main.get("_drag_mechanism") == _main.mechanical_radio and _main.mechanical_radio.is_dragging(), "Main captures the actual radio wheel for the entire held pull")
	_move(point + movement, MOUSE_BUTTON_MASK_LEFT)
	_button(point + movement, MOUSE_BUTTON_LEFT, false)
	await _frames()


func _ranging_action(id: String, button: int = MOUSE_BUTTON_LEFT) -> void:
	var tripod_control := id.begins_with("Pan") or (id.begins_with("Elevation") and id.ends_with("Wheel"))
	var root: Node3D = _main.ranging.tripod if tripod_control else _main.ranging.body
	var marker := root.find_child(id + "Hit", true, false) as Node3D
	if marker == null and id in ["RangeReadout", "BearingReadout", "ElevationReadout"]:
		marker = root.find_child(id, true, false) as Node3D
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


func _surface_drag(id: String, from: Vector2, to: Vector2) -> void:
	var surface: WorldSurface = _main.surfaces[id]
	var first := surface.viewport_point_on_screen(_main.player.camera, from)
	var last := surface.viewport_point_on_screen(_main.player.camera, to)
	_move(first)
	_button(first, MOUSE_BUTTON_LEFT, true)
	await _frames(1)
	_check((_main.views.map as MapView).is_dragging(), "physical paper captures the pressed pencil for a continuous drag")
	_move(first.lerp(last, 0.5), MOUSE_BUTTON_MASK_LEFT)
	await _frames(1)
	_check((_main.views.map as MapView).is_dragging(), "pencil preview updates while the left button remains held")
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
