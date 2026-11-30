extends Node
## Headless end-to-end check, run by CI:
##   godot --headless --path . res://tests/smoke_test.tscn
## Loads the real room and world surfaces, then flies one full strike with
## an optional reference on the map and no card on the radio.

var _failures: PackedStringArray = []


func _ready() -> void:
	await _run()
	await Sound.shutdown()
	if _failures.is_empty():
		print("SMOKE TEST PASSED")
		get_tree().quit(0)
	else:
		for f in _failures:
			printerr("FAILED: " + f)
		print("SMOKE TEST FAILED (%d)" % _failures.size())
		get_tree().quit(1)


func _check(condition: bool, what: String) -> void:
	if not condition:
		_failures.append(what)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _run() -> void:
	_test_static_batch()
	# --- Data and coordinate maths ---
	_check(TestSession.MISSION_IDS.size() >= 3, "three missions load")
	_check(Game.aircraft.has("dive_bomber"), "aircraft data loads")
	_check(Game.landmarks.size() >= 5, "landmarks load")
	var en := Vector2(510.0, 1020.0)
	_check(Game.en_of_grid(Game.grid_of(en)).distance_to(en) < 0.01, "grid round trip")
	_check(Game.grid_of(Vector2.ZERO) == "200-050", "tower grid is 200-050")
	_check(Game.en_from_polar(90.0, 100.0).distance_to(Vector2(100.0, 0.0)) < 0.01, "bearing 090 is east")
	_check(Game.world_of(Vector2(0.0, 100.0)).z < 0.0, "north is -Z")
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in 20:
		_check(Radio.garble("251-152", rng) != "251-152", "garble changes the grid")

	# --- The real scene ---
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.voice_persistent = false
	add_child(main)
	await _frames(3)
	_check(main.mode == "title", "starts on the title card")
	TestSession.start(0, main)
	await _frames(2)
	_check(Game.running, "mission is running")
	_check(Game.targets.size() == 4, "mission one has four targets")
	_check(main.mode == "walk" and main.player.active and not Game.paused, "mission begins in the freely controlled room")
	for station: String in ["map", "handboard", "reference_map"]:
		_check(main.surfaces.has(station), "world surface exists: " + station)
		var surface: WorldSurface = main.surfaces[station]
		_check(surface.view == main.views[station] and surface.view.get_parent() == surface.viewport and surface.view.in_world, "controls are attached to the object's viewport: " + station)
	_check(not main.surfaces.has("scope") and not main.surfaces.has("radio"), "optics and radio are physical mechanisms rather than monitor panels")
	_check(main.mechanical_radio.binding_errors.is_empty(), "receiver cabinet and transmission desk bind their authored wheels, switches and handset")
	for station: String in ["map", "transmit", "tuning"]:
		ReviewPose.at_station(main, station)
		await _frames(3)
		_check(main.mode == "walk" and main.player.active, "test fixture poses at physical equipment without opening a station screen: " + station)
	_check(get_viewport().get_camera_3d() == main.player.camera, "the room camera remains current while using physical stations")
	main.set_mode("pause")
	_check(Game.paused and main.mode == "pause", "pause stops the mission clock")
	main.set_mode("walk")
	_check(main.player.camera.get_node_or_null("CompassInHand") != null, "authored compass is loaded in the player's hand")
	_check(main.player.camera.get_node_or_null("HandboardInHand") != null, "authored handboard is loaded in the player's hand")
	_check(Sound.session_started and Sound.streams.size() >= 10, "starting the game enables the soundscape")
	var was_muted: bool = Sound.is_muted()
	var sound_config_before := FileAccess.get_file_as_bytes(Sound.CONFIG_PATH) if FileAccess.file_exists(Sound.CONFIG_PATH) else PackedByteArray()
	var sound_config_existed := FileAccess.file_exists(Sound.CONFIG_PATH)
	Sound.set_muted(not was_muted, false)
	_check(Sound.is_muted() != was_muted, "sound can be muted")
	Sound.set_muted(was_muted, false)
	_check(FileAccess.file_exists(Sound.CONFIG_PATH) == sound_config_existed and (not sound_config_existed or FileAccess.get_file_as_bytes(Sound.CONFIG_PATH) == sound_config_before), "temporary test muting never changes the saved sound preference")
	(Sound.players.wind as AudioStreamPlayer).stop()
	Sound.start_session()
	_check((Sound.players.wind as AudioStreamPlayer).playing, "enabling sound repairs a stopped ambient loop during an existing session")
	for bus_name: String in [Sound.AMBIENCE_BUS, Sound.EFFECTS_BUS]:
		_check(AudioServer.get_bus_send(AudioServer.get_bus_index(bus_name)) == "Master", "sound buses route to the output: " + bus_name)
	var observer_pose: Transform3D = main.player.transform
	var camera_pose: Transform3D = main.player.camera.transform
	for removed_shortcut in [KEY_T, KEY_R, KEY_U]:
		_key_press(main, removed_shortcut)
	_check(main.player.transform.is_equal_approx(observer_pose) and main.player.camera.transform.is_equal_approx(camera_pose), "T/R/U do not teleport the observer or camera to stations")
	var reference: MapView = main.views.reference_map
	_key_press(main, KEY_M)
	await _frames(2)
	_check(main.player.map_raised and main.mode == "walk", "M raises a held map without entering a station mode")
	_check(main.player.transform.is_equal_approx(observer_pose) and main.player.camera.transform.is_equal_approx(camera_pose), "raising the reference map preserves player position and camera sightline")
	_check(reference.reference_only and reference.plot_button == null and not main.surfaces.reference_map.accepts_pointer, "held map has no plotting tools or interactive surface hit target")
	_map_drag(reference, Vector2.ZERO, Vector2(510, 1020))
	reference._commit()
	_check(reference.lines.is_empty() and main.views.map.lines.is_empty() and Game.notepad.is_empty() and Game.recorded_entries.is_empty(), "held reference paper cannot create map lines or record measurements")
	_key_press(main, KEY_M)
	_check(not main.player.map_raised and main.player.transform.is_equal_approx(observer_pose), "M lowers the reference map without moving the observer")
	var handboard: HandboardView = main.views.handboard
	_check(handboard._entries.get_child_count() == 0 and handboard._notes.text == "" and handboard._notes.placeholder_text == "", "new handboard starts as blank paper with no instruction or status boilerplate")
	var printed_text := PackedStringArray()
	for label: Label in handboard.frame.find_children("*", "Label", true, false):
		if not label.text.strip_edges().is_empty():
			printed_text.append(label.text)
	_check(printed_text == PackedStringArray(["FIELD NOTES"]), "an unused handboard has only one simple heading")
	_test_room_clock(main.tower)
	main._use_station({"id": "clock_note"})
	_check(Game.notepad.has("time") and str(Game.recorded_entries.back().text).contains(Game.format_time_of_day(float(Game.notepad.time))), "clicking the wall clock records its exact HH:MM:SS reading")

	# --- Portable optics and map ---
	var ranging: RangingTool = main.ranging
	main.player.reset_post()
	main.player.look_heading(26.5, -1.6)
	ranging.toggle_rangefinder()
	ranging.rangefinder_fov = 4.0
	_check(ranging.equipped == "rangefinder" and not ranging.deployed, "the authored rangefinder can be carried")
	_ranging_pull(ranging, "ZoomFineWheel", Vector2(0, 0), Vector2(0, -12))
	var centre_pull := ranging.rangefinder_fov
	ranging.rangefinder_fov = 4.0
	_ranging_pull(ranging, "ZoomFineWheel", Vector2(35, 35), Vector2(0, -12))
	_check(centre_pull < 4.0 and is_equal_approx(ranging.rangefinder_fov, centre_pull), "authored zoom wheel uses the same held-pull adjustment at centre and rim")
	ranging.rangefinder_fov = 4.0
	ranging.toggle_optics()
	await _frames(2)
	_check(not ranging.optics_active and get_viewport().get_camera_3d() == main.player.camera, "held rangefinder cannot enter optical use before placement")
	Game.note_range(314.0)
	ranging.note_range()
	_check(not Game.notepad.has("bearing"), "a range note does not silently add a compass observation")
	_check(is_equal_approx(float(Game.notepad.range), 314.0), "a carried instrument with no return cannot overwrite its prior range note")
	ranging.lower_optics()
	ranging._process(0.0)
	var range_hit := ranging.body.find_child("RangeReadout", true, false) as Node3D
	if range_hit != null:
		var hit := ranging.hit_test(main.player.camera, main.player.camera.unproject_position(range_hit.global_position))
		_check(str(hit.get("id", "")) == "RangeReadout", "lowered range window has a matching physical click target")
		_ranging_click(ranging, hit)
	_check(is_equal_approx(float(Game.notepad.get("range", -1)), 314.0) and not Game.notepad.has("bearing"), "clicking a no-return range window leaves recorded observations alone")
	var range_readouts: Dictionary = ranging.get("_readouts")
	var bearing_label: Label3D = range_readouts.get("bearing")
	_check(ranging.get("_compass_card") != null and ranging.get("_compass_needle") != null and bearing_label != null, "rangefinder binds its authored magnetic card, needle and physical bearing window")
	if bearing_label != null:
		_check(is_equal_approx(ranging.bearing(), 26.5) and bearing_label.text == "026.5°", "lowered rangefinder shows its aim bearing to one decimal place")
	var bearing_hit := ranging.body.find_child("BearingReadoutHit", true, false) as Node3D
	if bearing_hit != null:
		var hit := ranging.hit_test(main.player.camera, main.player.camera.unproject_position(bearing_hit.global_position))
		_check(str(hit.get("id", "")) == "BearingReadout", "visible bearing window has a matching physical click target")
		_ranging_click(ranging, hit)
	_check(is_equal_approx(float(Game.notepad.get("bearing", -1)), 26.5), "clicking the rangefinder bearing window records a separate compass observation")
	var rf_observer_pose: Transform3D = main.player.global_transform
	var rf_observer_eye: Transform3D = main.player.camera.transform
	_check(ranging.deploy() and ranging.deployed and ranging.tripod.is_ancestor_of(ranging.body), "carried rangefinder deploys onto its authored tripod")
	_check(not ranging.optics_active and get_viewport().get_camera_3d() == main.player.camera, "placing the tripod leaves the observer outside its optical view")
	ranging.toggle_rangefinder()
	_check(ranging.optics_active and get_viewport().get_camera_3d() == ranging.view_camera and ranging.measurement_snapshot().has_return, "R deliberately enters the placed instrument and sees a live scene return")
	var measured_range := float(ranging.measurement_snapshot().range)
	ranging.note_range()
	_check(is_equal_approx(float(Game.notepad.range), measured_range), "a placed instrument records exactly its current displayed ground distance")
	ranging.toggle_rangefinder()
	_check(ranging.deployed and not ranging.optics_active, "R leaves the sight while keeping the instrument placed")
	_check(main.player.global_transform.is_equal_approx(rf_observer_pose) and main.player.camera.transform.is_equal_approx(rf_observer_eye), "placing and leaving the rangefinder preserves the observer's body and camera pose")
	main.player.position = ranging.tripod.global_position + Vector3(0, 0, 1.8)
	var distant_pose: Transform3D = main.player.global_transform
	ranging.toggle_optics()
	_check(not ranging.optics_active, "rangefinder cannot be used remotely through the optic API")
	ranging.toggle_rangefinder()
	_check(not ranging.optics_active, "R cannot remotely enter a tripod beyond arm's reach")
	_ranging_click(ranging, {"id": "Eyepiece"})
	_check(not ranging.optics_active and main.player.global_transform.is_equal_approx(distant_pose), "actual eyepiece action cannot enter remotely or move the observer")
	main.player.global_transform = rf_observer_pose
	ranging._adjust("PanCoarseWheel", 2.0)
	ranging._adjust("PanFineWheel", 3.0)
	var deployed_bearing := ranging.bearing()
	_check(is_equal_approx(deployed_bearing, 36.8), "coarse and fine tripod wheels update the rangefinder bearing")
	main.player.position += Vector3(0.2, 0, 0.15)
	main.player.look_heading(140.0, -3.0)
	var observer_binocular_aim: Transform3D = main.player.camera.get_camera_transform()
	ranging._process(0.0)
	_check(is_equal_approx(ranging.bearing(), deployed_bearing), "deployed rangefinder keeps its bearing when the observer moves and looks elsewhere")
	_key_press(main, KEY_B)
	await _frames(2)
	_check(ranging.deployed and is_equal_approx(ranging.bearing(), deployed_bearing), "using binoculars does not overwrite a deployed rangefinder's aim")
	_check(ranging.view_camera.global_transform.is_equal_approx(observer_binocular_aim), "binocular axes and viewpoint exactly match the observer's current camera, independently of tripod aim")
	_key_press(main, KEY_B)
	var magnetic_card: Node3D = ranging.get("_compass_card")
	var magnetic_needle: Node3D = ranging.get("_compass_needle")
	if magnetic_card != null and magnetic_needle != null:
		_check(is_equal_approx(magnetic_card.rotation.y, deg_to_rad(deployed_bearing)) and is_equal_approx(magnetic_needle.rotation.y, magnetic_card.rotation.y), "rangefinder magnetic card and needle counter-rotate its retained aim")
	var before_pickup: Transform3D = main.player.global_transform
	var eye_before_pickup: Transform3D = main.player.camera.transform
	ranging.toggle_rangefinder()
	_check(ranging.optics_active and ranging.deployed, "R returns to the nearby placed rangefinder")
	_check(ranging.deploy() and not ranging.deployed and not ranging.optics_active and ranging.equipped == "rangefinder", "P picks up directly from optical view and returns to carry mode")
	_check(main.player.global_transform.is_equal_approx(before_pickup) and main.player.camera.transform.is_equal_approx(eye_before_pickup), "using and picking up a differently aimed tripod never changes the observer's pose or gaze")
	ranging.toggle_rangefinder()
	_check(ranging.equipped == "", "R stows a picked-up instrument")
	_test_rangefinder_placement(ranging, main.player)
	_key_press(main, KEY_B)
	await _frames(2)
	ranging.binocular_range = 850.0
	_check(ranging.equipped == "binoculars" and ranging.optics_active and is_equal_approx(ranging.view_camera.fov, 12.0), "B looks directly through the binoculars")
	ranging.note_range()
	_check(is_equal_approx(float(Game.notepad.estimated_range), 850.0) and is_equal_approx(float(Game.notepad.range), measured_range), "binocular estimate is recorded separately from the measured range")
	_key_press(main, KEY_B)
	_check(ranging.equipped == "" and not ranging.optics_active and get_viewport().get_camera_3d() == main.player.camera, "B again stows binoculars and restores the freely controlled room camera")
	_key_press(main, KEY_B)
	_key_press(main, KEY_V)
	await _frames(2)
	_check(ranging.equipped == "" and not ranging.optics_active and not (ranging.get("_binocular_rig") as Node3D).visible and get_viewport().get_camera_3d() == main.player.camera, "V fully stows binoculars without leaving the carried model raised")
	# The handheld compass measures the observer's sightline independently.
	main.player.look_heading(26.7, -1.6)
	main._open_tool("compass")
	_check(main.mode == "walk" and main.player.compass_raised, "C presents the handheld sighting compass within the room")
	main.player._process(1.0)
	var compass_card: Node3D = main.player.get("_compass_card")
	var compass_needle: Node3D = main.player.get("_compass_needle")
	_check(compass_card != null and compass_needle != null, "compass has an independent numbered card and magnetic needle")
	if compass_card != null and compass_needle != null:
		_check(is_equal_approx(compass_card.rotation.y, deg_to_rad(26.7)) and is_equal_approx(compass_card.rotation.y, compass_needle.rotation.y), "magnetic card follows north so its fixed index reads the sighted bearing")
	_check(is_equal_approx(main.player.compass_reading(), 26.7), "handheld sighting compass reports one-decimal precision")
	main._use_station({"id": "compass_note"})
	_check(is_equal_approx(float(Game.notepad.bearing), 26.7), "sighting compass reading can be copied to the handboard without coarser rounding")
	main._open_tool("compass")
	_check(main.mode == "walk" and not main.player.compass_raised, "lowering the compass preserves room control")
	main._open_tool("handboard")
	_check(main.mode == "walk" and main.player.handboard_raised, "the writable handboard raises without a modal")
	main._open_tool("handboard")
	main._use_station({"id": "frequency_note"})
	_check(is_equal_approx(float(Game.notepad.frequency), float(Game.mission.frequency)), "printed orders supply the AIR frequency")
	var map: MapView = main.views.map
	ReviewPose.at_station(main, "map") # Test fixture only; players walk to this table.
	await _frames(2)
	_check(not main.player.map_raised, "working at the physical plotting table keeps the held reference map stowed")
	var plotted := Vector2(510, 1020)
	map.select_tool("measure")
	_map_drag(map, Vector2.ZERO, plotted)
	_check(map.lines.size() == 1 and (map.lines[0].end as Vector2).distance_to(plotted) < 0.1, "dragging draws a measured line from the tower to the target")
	map.plot_button.pressed.emit()
	_check(str(Game.notepad.grid) == Game.grid_of(plotted) and Game.radio.drafts.is_empty(), "map records the endpoint grid on the handboard without creating a spoken radio order")
	_check(is_equal_approx(float(Game.notepad.range), plotted.length()), "map records the measured line's distance")

	# --- One full strike ---
	Game.rng.seed = 1
	Game.paused = true  # drive time by hand from here on
	var centre := Vector2.ZERO
	for unit: Dictionary in Game.targets:
		centre += unit.en
	centre /= Game.targets.size()
	Game.note_plot(Vector2.ZERO, centre)
	main._use_station({"id": "card_print"})
	_check((Game.has_data_card() and not Game.printed_card_stale) and Game.card_mount == "printer", "card table produces a physical reference snapshot")
	main.tower._process(0.3)
	main.card_drag._process(0.3)
	var tray_card: Node3D = main.card_drag.card
	_check(tray_card != null and tray_card.visible, "printed data card is visible in the output tray")
	Game.take_data_card()
	_check(Game.card_carried, "collecting the output takes the physical card")
	Game.attach_data_card("map") # Actual transfers are covered by the card-drag suite.
	_check(Game.card_mount == "map" and not Game.card_carried, "the optional reference can be pinned beside the plotting chart")
	ReviewPose.at_station(main, "transmit")
	_check(not Game.card_inserted and Game.card_mount == "map", "no physical reference card is attached to the radio")
	var mechanism: MechanicalRadio = main.mechanical_radio
	_check(not mechanism.controls.has("HeadingCoarseWheel") and not mechanism.controls.has("GridDigitWheel1"), "spoken radio has no obsolete manual target controls")
	var radio: Radio = Game.radio
	_check(radio.begin_transmission("cold-smoke").is_empty(), "cold radio refuses microphone transmission")
	_mechanism_click(mechanism, "GeneratorLever")
	Game.tick(Radio.WARM_TIME + 0.5)
	_check(radio.is_ready(), "valves warm up")
	radio.set_frequency(108.0)
	_check(radio.begin_transmission("untuned-smoke").is_empty(), "untuned receive-only frequency cannot start a flight call")
	radio.select_memory("R1")
	radio.set_type(str(radio.air_nets[0].set_id))
	radio.set_mode(str(radio.air_nets[0].mode))
	radio.set_frequency(124.0)
	mechanism._step("CoarseTuneWheel", 1)
	_check(is_equal_approx(float(radio.presets.R1.frequency), 125.0), "coarse physical frequency wheel changes whole megahertz")
	mechanism._step("CoarseTuneWheel", -1)
	radio.set_frequency(float(radio.air_nets[0].frequency))
	_mechanism_click(mechanism, "AssignAButton")
	_check(radio.contact_flight("A") == "dive_bomber", "tuning and assigning the AIR channel contacts Anvil")
	var instruction := TestSession.instruct(radio, "order", Game.grid_of(centre), 90, "A")
	_check(bool(instruction.accepted) and radio.current_conversation("A").phase == Radio.Phase.SENDING and not Game.card_inserted, "released speech instruction transmits without card gating")
	_check(str(radio.current_conversation("A").pending.flight) == "dive_bomber", "captured channel is the aircraft actually called")
	_check(Game.transmissions == 1, "transmission is counted")
	Game.tick(Radio.SEND_TIME + 0.1)
	_check(radio.current_conversation("A").phase == Radio.Phase.READBACK, "pilot reads back")
	# Correct a garbled readback explicitly; SAY AGAIN repeats its existing figures.
	var attempts := 0
	while str(radio.current_conversation("A").pending.heard_grid) != Game.grid_of(centre) and attempts < 10:
		TestSession.instruct(radio, "correction", Game.grid_of(centre), 90, "A")
		Game.tick(Radio.SEND_TIME + 0.1)
		attempts += 1
	_check(str(radio.current_conversation("A").pending.heard_grid) == Game.grid_of(centre), "an explicit spoken correction obtains the intended readback")
	TestSession.instruct(radio, "confirm", null, null, "A")
	_check(radio.current_conversation("A").phase == Radio.Phase.INBOUND, "spoken readback confirmation dispatches the flight")
	_check(Game.flights_left.has("dive_bomber"), "the training flight stays available for another practice sortie")
	var guard := 0
	while radio.current_conversation().phase != Radio.Phase.RUN_IN and guard < 400:
		Game.tick(0.5)
		guard += 1
	_check(radio.current_conversation().phase == Radio.Phase.RUN_IN, "flight runs in")
	TestSession.instruct(radio, "clear", null, null, "A")
	guard = 0
	while not radio.current_conversation().is_empty() and guard < 400:
		Game.tick(0.5)
		guard += 1
	_check(radio.current_conversation().is_empty(), "strike completes")
	_check(Game.last_impacts.size() == 1, "one bomb lands")
	_check(Game.targets_alive() < 4, "the bomb destroys at least one truck")
	_check(Game.friendlies_alive() == 2, "no friendly losses")
	await _frames(3)

	# --- Operational exposure and mission end ---
	TestSession.start(1, main)
	Game.paused = true
	Game.add_exposure(200.0, false)
	guard = 0
	while Game.running and guard < 100:
		Game.tick(0.5)
		guard += 1
	_check(not Game.running, "mission ends when the tower is found")
	await _frames(3)
	_check(main.mode == "debrief", "debrief opens")

	# --- Every mission starts cleanly ---
	TestSession.start(0, main)
	main.player.position = Vector3(-2.55, Tower.FLOOR_Y, .1)
	main.player.look_heading(0, -1.5)
	ranging.toggle_rangefinder()
	_check(ranging.deploy(), "rangefinder can be deployed away from the initial post")
	for i in TestSession.MISSION_IDS.size():
		TestSession.start(i, main)
		await _frames(3)
		_check(Game.running and not Game.targets.is_empty(), "mission %d starts" % (i + 1))
		_check(Game.notepad.is_empty() and Game.recorded_entries.is_empty() and Game.card_mount == "", "mission %d clears notes and physical reference state" % (i + 1))
		_check(not ranging.deployed and ranging.equipped == "" and not ranging.optics_active, "mission %d stows portable equipment" % (i + 1))
		_check(not Game.mission.air_nets.is_empty(), "mission %d lists aircraft channels" % (i + 1))
	main.queue_free()
	await _frames(2)


func _map_drag(map: MapView, start: Vector2, end: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = map.point_for_en(start)
	map.handle_mouse(press)
	var motion := InputEventMouseMotion.new()
	motion.position = map.point_for_en(end)
	motion.relative = motion.position - press.position
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	map.handle_mouse(motion)
	press.position = motion.position
	press.pressed = false
	map.handle_mouse(press)


func _mechanism_click(mechanism: MechanicalRadio, id: String) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	mechanism.handle_pointer(press, {"id": id})
	press.pressed = false
	mechanism.handle_pointer(press, {"id": id})


func _key_press(main: Node, key: int) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	main._unhandled_input(event)
	event.pressed = false
	main._unhandled_input(event)


func _test_rangefinder_placement(ranging: RangingTool, player: Player) -> void:
	ranging.toggle_rangefinder()
	for blocked: Dictionary in [
		{"at": Vector2(Tower.TABLE_FOOTPRINT.end.x - .10,Tower.TABLE_FOOTPRINT.get_center().y), "heading": 270.0, "name": "drafting table"},
		{"at": Vector2(3.2, 2.4), "heading": 180.0, "name": "power cabinet"},
		{"at": Tower.CARD_PRINTER_FOOTPRINT.get_center(), "heading": 270.0, "name": "card printer"},
		{"at": Vector2(0, 3.1), "heading": 180.0, "name": "back-wall equipment"},
		{"at": Tower.STAIRS_RECT.get_center(), "heading": 0.0, "name": "stair ramp"},
	]:
		var forward := Game.world_of(Strike.dir_from_bearing(float(blocked.heading)))
		var at := Vector3(blocked.at.x, Tower.FLOOR_Y, blocked.at.y)
		player.position = at - forward * 0.9
		player.look_heading(float(blocked.heading), -1.5)
		_check(not ranging.deploy() and not ranging.deployed and not ranging.optics_active, "tripod placement refuses the physical " + str(blocked.name))
	player.position = Vector3(4.6, Tower.FLOOR_Y, 0.1)
	player.look_heading(0, -1.5)
	_check(ranging.deploy() and not ranging.optics_active, "tripod places in the widened east aisle without forcing optical entry")
	_check(absf(ranging.tripod.global_position.x - 4.6) < 0.01, "outer-aisle placement is not clamped to the former narrow room")
	_check(ranging.pick_up(), "outer-aisle tripod can be picked up from the observer view")
	player.position = Vector3(Tower.STAIRS_RECT.get_center().x, Tower.FLOOR_Y, Tower.STAIRS_RECT.end.y + 0.2 + 0.9)
	player.look_heading(0, -1.5)
	_check(not ranging.deploy(), "tripod feet cannot overhang the stair ramp even when its centre is beside it")
	player.position = Vector3(Tower.ROOF_OPENING.get_center().x, Tower.ROOF_Y, Tower.ROOF_OPENING.end.y + 0.2 + 0.9)
	_check(not ranging.deploy(), "tripod feet cannot overhang the open roof shaft")
	# Downstairs furniture must not block the flat deck directly above it.
	player.position = Vector3(0, Tower.ROOF_Y, 0.9)
	var roof_pose := player.global_transform
	var roof_eye := player.camera.transform
	_check(ranging.deploy() and not ranging.optics_active, "tripod can be placed on the roof without entering its eyepiece")
	_check(is_equal_approx(ranging.tripod.global_position.y, Tower.ROOF_Y), "the roof tripod remains on the upper floor")
	ranging.lower_optics()
	player.position.y = Tower.FLOOR_Y
	_check(not ranging.within_reach(), "an instrument on another floor is outside reach even at the same horizontal position")
	ranging.toggle_rangefinder()
	_check(not ranging.optics_active and not ranging.pick_up() and ranging.deployed, "neither R nor pickup can operate a tripod through the floor")
	player.global_transform = roof_pose
	_check(ranging.pick_up(), "returning to the upper deck restores access to its tripod")
	_check(player.global_transform.is_equal_approx(roof_pose) and player.camera.transform.is_equal_approx(roof_eye), "roof deployment and pickup preserve the observer's body and camera pose")
	ranging.toggle_rangefinder()
	player.reset_post()


func _ranging_click(ranging: RangingTool, hit: Dictionary) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	ranging.handle_pointer(event, hit)
	event.pressed = false
	ranging.handle_pointer(event, hit)


func _ranging_pull(ranging: RangingTool, id: String, at: Vector2, relative: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = at
	ranging.handle_pointer(press, {"id": id})
	var motion := InputEventMouseMotion.new()
	motion.position = at + relative
	motion.relative = relative
	ranging.handle_pointer(motion, {"id": id})
	press.pressed = false
	ranging.handle_pointer(press, {"id": id})


func _test_room_clock(tower: Tower) -> void:
	var has_launcher := false
	for station: Dictionary in tower.stations:
		if str(station.id) == "launcher":
			has_launcher = true
	_check(not has_launcher and tower.find_child("SmokeProjector", true, false) == null, "the room contains no smoke projector or launcher interaction")
	var hour: Node3D = tower.get("_clock_hour_hand")
	var minute: Node3D = tower.get("_clock_minute_hand")
	var second: Node3D = tower.get("_clock_second_hand")
	_check(hour != null and minute != null and second != null, "analog wall clock binds all three authored hands")
	if hour == null or minute == null or second == null:
		return
	_check(hour.name == "HourHand" and minute.name == "MinuteHand" and second.name == "SecondHand", "clock hands come from the authored model pivots")
	var was_paused := Game.paused
	Game.paused = true
	tower._update_clock()
	var clock_start := tower.clock_seconds_since_midnight()
	var time_left := Game.time_left
	var second_angle := second.rotation.z
	Game.tick(10.0)
	tower._update_clock()
	_check(is_equal_approx(Game.time_left, time_left) and is_equal_approx(tower.clock_seconds_since_midnight(), clock_start + 10.0), "the wall clock advances while training remains untimed")
	_check(is_equal_approx(angle_difference(second_angle, second.rotation.z), -TAU / 6.0), "ten simulated seconds move the second hand clockwise by sixty degrees")
	var minute_angle := minute.rotation.z
	Game.tick(60.0)
	tower._update_clock()
	_check(is_equal_approx(Game.time_left, time_left) and is_equal_approx(angle_difference(minute_angle, minute.rotation.z), -TAU / 60.0), "another minute moves the minute hand by six degrees without imposing a training deadline")
	Game.paused = was_paused


func _test_static_batch() -> void:
	# Batching must keep local placement, live materials and animated pivots.
	var asset := Node3D.new()
	asset.position = Vector3(100, 20, 10)
	var pivot := Node3D.new()
	pivot.position = Vector3(2, 0, -3)
	pivot.rotation.y = PI * 0.5
	asset.add_child(pivot)
	var material := StandardMaterial3D.new()
	var bounds := AABB()
	for i in 2:
		var part := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(2, 1, 3)
		part.mesh = box
		part.position = Vector3(i * 4, 1, 0)
		part.material_override = material
		pivot.add_child(part)
		var part_bounds: AABB = (pivot.transform * part.transform) * box.get_aabb()
		bounds = part_bounds if i == 0 else bounds.merge(part_bounds)
	var moving := Node3D.new()
	asset.add_child(moving)
	var needle := MeshInstance3D.new()
	needle.mesh = BoxMesh.new()
	moving.add_child(needle)
	StaticBatch.merge(asset, [moving])
	var batch: Node = asset.get_node("StaticGeometry")
	_check(batch.get_child_count() == 1, "static parts sharing a material batch together")
	var mesh: MeshInstance3D = batch.get_child(0)
	_check(mesh.mesh.get_aabb().is_equal_approx(bounds), "batched geometry preserves nested local transforms")
	material.albedo_color = Color.RED
	_check(mesh.material_override == material, "batch keeps live material references")
	moving.rotation.z = 0.5
	_check(is_instance_valid(needle) and needle.get_parent() == moving, "moving needle stays independent of static geometry")
	asset.free()
