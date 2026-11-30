extends Node
## Review authored equipment and moving mechanisms in the actual game.
## godot --path . --rendering-method gl_compatibility \
##   res://tools/capture_world.tscn -- --output-dir=/tmp/talk-on-mechanical

const SIZES: Array[Vector2i] = [Vector2i(1440, 900), Vector2i(960, 600)]

var _main: Node
var _output := "/tmp/talk-on-mechanical"
var _suffix := ""
var _muted := false
var _only: PackedStringArray = []
var _sun_shadows := true
var _normal_maps := true
var _cards_only := false


func _ready() -> void:
	_capture.call_deferred()


func _capture() -> void:
	_muted = Sound.is_muted()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output-dir="):
			_output = argument.trim_prefix("--output-dir=")
		elif argument.begins_with("--only="):
			_only = argument.trim_prefix("--only=").split(",", false)
		elif argument == "--sun-shadows=off":
			_sun_shadows = false
		elif argument == "--normal-maps=off":
			_normal_maps = false
		elif argument == "--cards-only":
			_cards_only = true
	if DirAccess.make_dir_recursive_absolute(_output) != OK:
		push_error("Cannot create mechanical-review directory: " + _output)
		await _finish(1)
		return
	_main = load("res://scenes/main.tscn").instantiate()
	_main.voice_persistent = false
	get_tree().root.add_child(_main)
	_main.set_process_unhandled_input(false)
	await get_tree().process_frame
	for light: DirectionalLight3D in _main.find_children("*", "DirectionalLight3D", true, false):
		light.shadow_enabled = _sun_shadows
	if not _normal_maps:
		for mesh: MeshInstance3D in _main.find_children("*", "MeshInstance3D", true, false):
			for surface in mesh.mesh.get_surface_count():
				var material := mesh.get_active_material(surface) as BaseMaterial3D
				if material != null: material.normal_enabled = false
	for dimensions: Vector2i in SIZES:
		get_window().size = dimensions
		get_window().content_scale_size = dimensions
		_suffix = "_%dx%d" % [dimensions.x, dimensions.y]
		_main.set_mode("title")
		await _save("00_startup_instructions")
		TestSession.start(0, _main)
		Sound.set_muted(true, false)
		_main.valley.set_process(false)
		if _cards_only:
			await _review_cards()
			continue
		await _save("01_room_equipment")
		_main.player.focus_at(Vector3(-4.3, Tower.FLOOR_Y, -3.2), Vector3(0, Tower.FLOOR_Y + 1.8, 2.8), 90)
		await _save("01b_widened_room_interior")
		var stair_base := _main.tower.find_child("StairBaseAnchor",true,false) as Node3D
		var stair_top := _main.tower.find_child("StairTopAnchor",true,false) as Node3D
		var ascent := stair_top.global_position - stair_base.global_position
		ascent.y = 0
		ascent = ascent.normalized()
		_main.player.focus_at(stair_base.global_position - ascent*.8,
			stair_base.global_position + ascent*.42 + Vector3.UP*1.45 + Vector3.UP.cross(ascent)*.77,62)
		await _save("01c_cleared_stair_rail")
		_prepare_map()
		ReviewPose.at_station(_main, "map")
		await _save("02_map_and_reference")
		_main._open_tool("handboard")
		await _save("02b_plotting_fix_and_handboard")
		await _save("02c_plotting_standing_operator")
		_main.workshop.set_tilt(15)
		await _save("02d_plotting_board_low_angle")
		_main.workshop.set_tilt(55)
		await _save("02e_plotting_board_high_angle")
		_main.workshop.set_tilt(38)
		_main._open_tool("handboard")
		_main._open_tool("map")
		await _save("03_handheld_reference_map")
		_main._open_tool("map")
		ReviewPose.at_station(_main, "tuning")
		await _save("04_receiver_cold_mechanisms")
		Game.radio.toggle_generator()
		Game.radio.tick(Radio.WARM_TIME + 0.1)
		Game.radio.select_memory("R1")
		Game.radio.set_type("VHF")
		Game.radio.set_frequency(float(Game.mission.frequency))
		Game.radio.assign_receiver("A", "R1")
		Game.radio.select_tx("A")
		Game.take_data_card()
		Game.attach_data_card("radio")
		await _save("05_receiver_tuned_mechanisms")
		_main.player.focus_at(Vector3(0.85, Tower.FLOOR_Y, 2.75), Vector3(1.75, Tower.FLOOR_Y + 1.45, 2.8), 64)
		await _save("06_receiver_handwheels_closeup")
		ReviewPose.at_station(_main, "transmit")
		await _save("07_integrated_radio_front")
		TestSession.instruct(Game.radio, "order", "251-152", 127)
		Game.radio.tick(Radio.SEND_TIME + 0.1)
		await _save("08_radio_front_no_pilot_display")
		_main._open_tool("handboard")
		await _save("09_handwritten_notes")
		_main._open_tool("handboard")
		_main.player.focus_at(Vector3(1.3, Tower.FLOOR_Y, -0.3), Vector3(3.4, Tower.FLOOR_Y + 1.45, 2.8), 72)
		await _save("10_integrated_radio_corner")
		TestSession.instruct(Game.radio, "abort")
		_main.player.reset_post()
		_main.player.look_heading(26.5, -1.6)
		_main._open_tool("compass")
		_main.player._process(1.0) # Let the real magnetic card settle before reviewing its sight.
		await _save("11_handheld_compass")
		_main.player.focus_fov = 50
		await _save("11b_compass_sight_alignment")
		_main._open_tool("compass")
		_main.player.leave_focus()
		_main._open_tool("watch")
		await _save("11c_worn_wristwatch")
		_main._open_tool("handboard")
		await _save("11d_watch_and_field_notes")
		_main._open_tool("handboard")
		_main._open_tool("watch")

		# Carry only; place to use; leave the actual tripod, then pick it up.
		_main.player.reset_post()
		_main._open_tool("rangefinder")
		await _save("12_rangefinder_carried")
		_main.player.look_heading(26.5, -1.6)
		_main._open_tool("deploy")
		_main._open_tool("rangefinder")
		if not _main.ranging.deployed or not _main.ranging.optics_active:
			push_error("Capture rangefinder placement failed: " + str(_main.ranging.status))
			await _finish(1)
			return
		await _save("13_rangefinder_eyepiece")
		_main._open_tool("rangefinder")
		await _save("14_rangefinder_deployed")
		var tripod: Node3D = _main.ranging.tripod
		var body: Node3D = _main.ranging.body
		var foot := tripod.global_position + Vector3(0.78, 0, 0.95)
		foot.y = Tower.FLOOR_Y
		_main.player.focus_at(foot, body.global_position + Vector3(0, -0.12, 0), 58)
		await _save("15_tripod_handwheels_closeup")
		_main._open_tool("rangefinder")
		await _save("16_deployed_observer_view")
		_main._open_tool("deploy")
		_main.player.focus_at(Vector3(3.3, Tower.FLOOR_Y, -0.8), Vector3(3.3, Tower.FLOOR_Y + 1.5, -4.1), 65)
		_main._open_tool("deploy")
		if not _main.ranging.deployed:
			push_error("Second capture rangefinder placement failed: " + str(_main.ranging.status))
			await _finish(1)
			return
		await _save("17_rangefinder_moved")
		var observer_eye := body.to_global(Vector3(0.225, 0.32, 1.05))
		var bearing_window := body.find_child("BearingReadout", true, false) as Node3D
		var magnetic_card := body.find_child("RangeCompassCard", true, false) as Node3D
		var bearing_target := bearing_window.global_position.lerp(magnetic_card.global_position, 0.5)
		_main.player.focus_at(observer_eye - Vector3.UP * Player.EYE_HEIGHT, bearing_target, 44)
		await _save("17b_rangefinder_compass_readout")
		_main._open_tool("deploy")
		_main._open_tool("rangefinder")
		_main.player.look_heading(26.5, -1.6)
		_main._open_tool("binoculars")
		await _save("18_binoculars_direct_view")
		_main._open_tool("lower_binoculars")
		await _save("19_binoculars_stowed_room")
		ReviewPose.at_station(_main,"printer")
		Game.print_reference_card()
		var field_serial := Game.active_card_serial
		await _save("20_card_printing_table")
		Game.take_data_card()
		Game.attach_data_card("handboard", Vector2(0.5, 0.76))
		_main._open_tool("handboard")
		await _save("20b_reference_card_on_clipboard")
		Game.note_radio_memory("R1")
		Game.radio.select_memory("R2")
		Game.radio.set_type("VHF")
		Game.radio.set_frequency(float(Game.mission.air_nets[1].frequency))
		Game.radio.assign_receiver("B", "R2")
		Game.note_radio_memory("R2")
		Game.radio.select_memory("R1")
		Game.reference_card_kind = "radio"
		Game.print_reference_card()
		Game.take_data_card()
		Game.attach_data_card("handboard", Vector2(0.5, 0.24))
		await _save("20e_field_and_radio_reference_cards")
		Game.reference_card_kind = "field"
		_main._open_tool("handboard")
		Game.take_data_card(field_serial)
		Game.attach_data_card("radio", Vector2(0.23, 0.215), field_serial)
		ReviewPose.at_station(_main, "transmit")
		_main._open_tool("handboard")
		await _save("20c_reference_card_on_radio")
		_main._open_tool("handboard")
		_main.player.focus_at(Vector3(0, Tower.FLOOR_Y, 1.8), Vector3(0, Tower.FLOOR_Y + 1.1, 3.7), 54)
		await _save("20d_wall_radio_log")
		_main.tower._update_paper()
		for station: Dictionary in _main.tower.stations:
			if str(station.id) == "radio_log_note":
				_main._use_station(station)
				break
		_main._open_tool("handboard")
		await _save("20f_radio_log_copied_to_notes")
		_main._open_tool("handboard")
		_look_at_station("frequency_note")
		await _save("21_wall_orders")
		_main.player.focus_at(Vector3(1.40, Tower.FLOOR_Y, -0.4), Vector3(0, Tower.FLOOR_Y + 2.88, 3.82), 18)
		await _save("23_analog_clock_closeup")
		_main.player.focus_at(Vector3(2.95, Tower.FLOOR_Y, -1.2), Vector3(-500, 0, -1500), 70)
		await _save("24_window_valley_overview")
		_main.player.focus_at(Vector3(3.05, Tower.FLOOR_Y, -0.4), Vector3(3.05, Tower.FLOOR_Y + 2.85, 1.50), 48)
		await _save("25_wall_procedure_instructions")
		await _review_strike_effects()
		await _review_roof()
		for lesson in 2:
			for unit: Dictionary in Game.targets: unit.alive = false
			Game.tick(0.1)
			Game.tick(8.1)
			_look_at_station("frequency_note")
			await _save("%02d_training_lesson_%d" % [26 + lesson, lesson + 2])
		for unit: Dictionary in Game.targets: unit.alive = false
		Game.tick(0.1)
		Game.tick(Game.END_DELAY + 0.1)
		await _save("28_training_complete")
		await _review_concurrent_aircraft()
	print("WORLD REVIEW COMPLETE")
	await _finish(0)


func _prepare_map() -> void:
	var map: MapView = _main.views.map
	_draw_line(map, Vector2(-600, 1500), Vector2(900, 1700))
	map.select_tool("bearing")
	_plot_drag(map, Vector2.ZERO, Vector2(510, 1020))
	map.select_tool("distance")
	_plot_drag(map, Vector2.ZERO, Vector2(1140, 0))
	map.select_tool("mark")
	_plot_click(map, Vector2(510, 1020))
	Game.note_frequency(float(Game.mission.frequency), "VHF", "AM")
	Game.note_reading("wind_direction", 240, "Wind from", "deg")
	Game.note_reading("wind_speed", 4.5, "Wind speed", "m/s")
	Game.set_field_notes("Truck column east of the red barn.\nOwn troops hold the south end of bridge.\nCheck pilot grid before clearance.")
	Game.print_reference_card()
	Game.take_data_card()
	Game.attach_data_card("map")


func _review_cards() -> void:
	_prepare_map()
	ReviewPose.at_station(_main, "map")
	await _save("card_01_map_field")
	Game.print_reference_card()
	var field_serial := Game.active_card_serial
	ReviewPose.at_station(_main, "printer")
	await _save("card_02_printer_output")
	Game.take_data_card(field_serial)
	Game.attach_data_card("handboard", Vector2(0.5, 0.76), field_serial)
	_main._open_tool("handboard")
	await _save("card_03_clipboard_field")
	for index in Radio.RADIO_IDS.size():
		var id: String = Radio.RADIO_IDS[index]
		if index < Game.radio.air_nets.size():
			var net: Dictionary = Game.radio.air_nets[index]
			Game.radio.set_type(str(net.set_id), id)
			Game.radio.set_mode(str(net.mode), id)
			Game.radio.set_frequency(float(net.frequency), id)
		Game.note_radio_memory(id)
	Game.reference_card_kind = "radio"
	Game.print_reference_card()
	var presets_serial := Game.active_card_serial
	Game.take_data_card(presets_serial)
	Game.attach_data_card("handboard", Vector2(0.5, 0.24), presets_serial)
	await _save("card_04_clipboard_five_memories")
	Game.take_data_card(field_serial)
	Game.attach_data_card("radio", Vector2(0.23, 0.215), field_serial)
	Game.take_data_card(presets_serial)
	Game.attach_data_card("radio", Vector2(0.74, 0.215), presets_serial)
	ReviewPose.at_station(_main, "transmit")
	_main.player.focus_fov = Player.FOV_NORMAL
	_main.player.camera.fov = Player.FOV_NORMAL
	await _save("card_05_radio_field_and_memories")
	Game.take_data_card(presets_serial)
	Game.attach_data_card("map", Vector2(0.60, 0.55), presets_serial)
	ReviewPose.at_station(_main, "map")
	await _save("card_06_map_five_memories")
	_main._open_tool("handboard")
	await _save("card_07_map_and_clipboard")
	var source: Vector2 = _main.player.camera.unproject_position(_main.card_drag.card_position(presets_serial))
	var paper: WorldSurface = _main.surfaces.handboard
	var target: Vector2 = paper.viewport_point_on_screen(_main.player.camera, Vector2(paper.viewport.size) * Vector2(0.5, 0.70))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.position = source
	press.global_position = source
	press.pressed = true
	_main._route_pointer(press)
	var motion := InputEventMouseMotion.new()
	motion.position = target
	motion.global_position = target
	motion.relative = target - source
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	_main._route_pointer(motion)
	await _save("card_08_drag_above_clipboard")
	var release := press.duplicate() as InputEventMouseButton
	release.position = target
	release.global_position = target
	release.pressed = false
	_main._route_pointer(release)
	await _save("card_09_five_memories_after_drop")


func _review_strike_effects() -> void:
	# A real target destruction creates the exact airborne/ground effects seen
	# in play. Advance their actual tweens to inspect the finished aftermath.
	_main.player.reset_post()
	var unit: Dictionary = Game.targets[0]
	_main.player.focus_at(Vector3(2.35, Tower.FLOOR_Y, -2.3), Game.world_of(unit.en, 1.0), 12)
	unit.alive = false
	Game.unit_destroyed.emit(unit)
	Game.impacts.emit([unit.en], 30.0)
	await _save("25b_strike_flash_and_smoke")
	for tween: Tween in get_tree().get_processed_tweens():
		tween.pause()
		tween.custom_step(Valley.SMOKE_LIFETIME + 1.0)
	await _save("25c_persistent_ground_scars_only")


func _walk_review_path(target: Vector2) -> bool:
	for step in 500:
		var offset := target - Vector2(_main.player.position.x, _main.player.position.z)
		if offset.length() < 0.001: return true
		var stride := offset.normalized() * minf(offset.length(), 0.05)
		if not _main.player.walk_step(Vector3(stride.x, 0, stride.y)):
			push_error("Review walking path blocked at " + str(_main.player.position))
			return false
	return false


func _look_from_current(target: Vector3, fov: float = Player.FOV_NORMAL) -> void:
	var direction: Vector3 = (target - _main.player.camera.global_position).normalized()
	_main.player.look_heading(rad_to_deg(atan2(direction.x, -direction.z)), rad_to_deg(asin(direction.y)))
	_main.player.focus_fov = fov
	_main.player.camera.fov = fov


func _review_roof() -> void:
	_main.ranging.stow()
	_main.player.reset_post()
	var ascent := (Tower.stair_top() - Tower.stair_base()).normalized()
	var approach := Tower.stair_base() - ascent * 0.8
	var landing := Tower.stair_top() + ascent * 0.3
	var roof_turn := ascent * landing.dot(ascent)
	for point: Vector2 in [approach, landing]:
		if not _walk_review_path(point):
			await _finish(1)
	var middle := Tower.STAIRS_RECT.get_center()
	_look_from_current(Vector3(middle.x, (Tower.FLOOR_Y + Tower.ROOF_Y) * 0.5, middle.y), 78)
	await _save("29_stairs_and_roof_landing")
	for point: Vector2 in [roof_turn, Vector2.ZERO]:
		if not _walk_review_path(point):
			await _finish(1)
	_main.player.look_heading(26.5, -2)
	_main.player.focus_fov = Player.FOV_NORMAL
	await _save("30_rooftop_clear_view")
	_main._open_tool("rangefinder")
	_main._open_tool("deploy")
	if not _main.ranging.deployed:
		push_error("Rooftop capture could not place the rangefinder: " + str(_main.ranging.status))
		await _finish(1)
	await _save("31_rooftop_rangefinder_sight")
	_main._open_tool("rangefinder")
	if not _walk_review_path(Vector2(-1.2, 1.0)):
		await _finish(1)
	_look_from_current(_main.ranging.body.global_position, 65)
	await _save("32_rooftop_tripod")
	for point: Vector2 in [Vector2(-3.65, -1.2), Vector2(-3.65, -1.65)]:
		if not _walk_review_path(point):
			await _finish(1)
	_look_from_current(Vector3(-5.20, Tower.ROOF_Y + 1.85, -1.6), 55)
	await _save("22_wind_instruments")
	if not _walk_review_path(Vector2(-2.5, 0.75)):
		await _finish(1)
	_look_from_current(Vector3(-4.8, Tower.FLOOR_Y + 6.4, -1.6), 55)
	await _save("22b_roof_windsock")
	var wind_speed: float = Game.wind_speed
	Game.wind_speed = 0.0
	await _save("22c_calm_windsock_clearance")
	Game.wind_speed = wind_speed


func _review_concurrent_aircraft() -> void:
	TestSession.start(0, _main)
	Sound.set_muted(true, false)
	_main.valley.set_process(false)
	var ascent := (Tower.stair_top() - Tower.stair_base()).normalized()
	var landing := Tower.stair_top() + ascent * 0.3
	for point: Vector2 in [Tower.stair_base() - ascent * 0.8, landing, ascent * landing.dot(ascent), Vector2.ZERO]:
		if not _walk_review_path(point):
			await _finish(1)
	# The exact production signal drives two independent imported plane models.
	Game.aircraft_run_started.emit("review-anvil", "dive_bomber", Vector2(0, 1100), 0.0, 4.0)
	Game.aircraft_run_started.emit("review-magpie", "fighter", Vector2(350, 1000), 90.0, 4.0)
	_look_from_current(Game.world_of(Vector2(100, 950), 140), 38)
	await _save("33_two_aircraft_in_the_valley")
	Game.aircraft_run_cancelled.emit("review-anvil")
	Game.aircraft_run_cancelled.emit("review-magpie")


func _draw_line(map: MapView, start: Vector2, end: Vector2) -> void:
	map.select_tool("measure")
	_plot_drag(map, start, end)


func _plot_drag(map: MapView, start: Vector2, end: Vector2) -> void:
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


func _plot_click(map: MapView, point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = map.point_for_en(point)
	event.pressed = true
	map.handle_mouse(event)
	event.pressed = false
	map.handle_mouse(event)


func _look_at_station(id: String) -> void:
	for station: Dictionary in _main.tower.stations:
		if str(station.id) == id:
			_main.player.focus_at(Vector3(station.pos.x, Tower.FLOOR_Y, station.pos.z - 1.1), station.pos)
			return


func _save(name: String) -> void:
	if not _only.is_empty() and name not in _only:
		return
	for frame in 24:
		Game.paused = true
		_main.player.active = false
		if _cards_only: _main.ranging.stow()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path := _output.path_join(name + _suffix + ".png")
	if get_tree().root.get_texture().get_image().save_png(path) != OK:
		push_error("Could not save mechanical-review image: " + path)
		await _finish(1)
		return
	print("WORLD REVIEW: " + path)


func _finish(exit_code: int) -> void:
	Sound.set_muted(_muted, false)
	await Sound.shutdown()
	get_tree().quit(exit_code)
