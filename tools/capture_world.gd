extends Node
## Review authored equipment and moving mechanisms in the actual game.
## godot --path . --rendering-method gl_compatibility \
##   res://tools/capture_world.tscn -- --output-dir=/tmp/talk-on-mechanical

const SIZES: Array[Vector2i] = [Vector2i(1440, 900), Vector2i(960, 600)]

var _main: Node
var _output := "/tmp/talk-on-mechanical"
var _suffix := ""
var _muted := false


func _ready() -> void:
	_capture.call_deferred()


func _capture() -> void:
	_muted = Sound.is_muted()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output-dir="):
			_output = argument.trim_prefix("--output-dir=")
	if DirAccess.make_dir_recursive_absolute(_output) != OK:
		push_error("Cannot create mechanical-review directory: " + _output)
		await _finish(1)
		return
	_main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child(_main)
	await get_tree().process_frame
	for dimensions: Vector2i in SIZES:
		get_window().size = dimensions
		get_window().content_scale_size = dimensions
		_suffix = "_%dx%d" % [dimensions.x, dimensions.y]
		_main.set_mode("title")
		await _save("00_startup_instructions")
		_main.start_mission(0)
		Sound.set_muted(true, false)
		_main.valley.set_process(false)
		await _save("01_room_equipment")
		_prepare_map()
		ReviewPose.at_station(_main, "map")
		await _save("02_map_and_reference")
		_main._open_tool("handboard")
		await _save("02b_plotting_fix_and_handboard")
		await _save("02c_plotting_standing_operator")
		_main._open_tool("handboard")
		_main._open_tool("map")
		await _save("03_handheld_reference_map")
		_main._open_tool("map")
		ReviewPose.at_station(_main, "tuning")
		await _save("04_receiver_cold_mechanisms")
		Game.radio.toggle_generator()
		Game.radio.tick(Radio.WARM_TIME + 0.1)
		Game.radio.select_set("VHF")
		Game.radio.set_frequency(124.350)
		Game.set_card_grid("251-152") # Fixture for the six manually operated drums.
		Game.set_attack_heading(127)
		Game.take_data_card()
		Game.attach_data_card("radio")
		await _save("05_receiver_tuned_mechanisms")
		_main.player.focus_at(Vector3(-1.30, Tower.FLOOR_Y, 2.0), Vector3(-1.30, Tower.FLOOR_Y + 1.60, 3.0), 54)
		await _save("06_receiver_handwheels_closeup")
		ReviewPose.at_station(_main, "transmit")
		await _save("07_transmission_desk_ready")
		Game.radio.transmit_card()
		Game.radio.tick(Radio.SEND_TIME + 0.1)
		await _save("08_transmission_pilot_readback")
		_main._open_tool("handboard")
		await _save("09_handwritten_notes")
		_main._open_tool("handboard")
		_main.player.focus_at(Vector3(2.8, Tower.FLOOR_Y, -0.1), Vector3(-0.2, Tower.FLOOR_Y + 1.40, 2.8), 74)
		await _save("10_transmission_station_hero")
		Game.radio.abort()
		_main.player.reset_post()
		_main.player.look_heading(26.5, -1.6)
		_main._open_tool("compass")
		_main.player._process(1.0) # Let the real magnetic card settle before reviewing its sight.
		await _save("11_handheld_compass")
		_main.player.focus_fov = 50
		await _save("11b_compass_sight_alignment")
		_main._open_tool("compass")
		_main.player.leave_focus()

		# Carry, look through, deploy, rotate and move the same authored optics.
		_main.player.reset_post()
		_main._open_tool("rangefinder")
		await _save("12_rangefinder_carried")
		_main.player.look_heading(26.5, -1.6)
		_main._open_tool("optics")
		await _save("13_rangefinder_eyepiece")
		_main._open_tool("optics")
		_main.player.reset_post()
		_main.player.look_heading(26.5, -1.6)
		_main._open_tool("deploy")
		if not _main.ranging.deployed:
			push_error("First capture rangefinder deployment failed: " + str(_main.ranging.status))
			await _finish(1)
			return
		await _save("14_rangefinder_deployed")
		var tripod: Node3D = _main.ranging.tripod
		var body: Node3D = _main.ranging.body
		var foot := tripod.global_position + Vector3(0.78, 0, 0.95)
		foot.y = Tower.FLOOR_Y
		_main.player.focus_at(foot, body.global_position + Vector3(0, -0.12, 0), 58)
		await _save("15_tripod_handwheels_closeup")
		_main._open_tool("optics")
		await _save("16_deployed_observer_view")
		_main._open_tool("optics")
		_main._open_tool("deploy")
		_main.player.focus_at(Vector3(2, Tower.FLOOR_Y, -0.8), Vector3(2, Tower.FLOOR_Y + 1.5, -4.1), 65)
		_main._open_tool("deploy")
		if not _main.ranging.deployed:
			push_error("Second capture rangefinder deployment failed: " + str(_main.ranging.status))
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
		await _save("18_binocular_observer_view")
		_main._open_tool("optics")
		await _save("19_binoculars_stowed")
		_main.player.focus_at(Vector3(-2.65, Tower.FLOOR_Y, 0.9), Vector3(-2.65, Tower.FLOOR_Y + 1.1, -0.35))
		await _save("20_card_printing_table")
		_look_at_station("frequency_note")
		await _save("21_wall_orders")
		_main.player.focus_at(Vector3(-2.75, Tower.FLOOR_Y, -1.65), Vector3(-4.42, Tower.FLOOR_Y + 2.97, -1.6), 50)
		await _save("22_wind_instruments")
		_main.player.focus_at(Vector3(1.40, Tower.FLOOR_Y, -0.4), Vector3(0, Tower.FLOOR_Y + 2.88, 3.82), 18)
		await _save("23_analog_clock_closeup")
		_main.player.focus_at(Vector3(2.95, Tower.FLOOR_Y, -1.2), Vector3(-500, 0, -1500), 70)
		await _save("24_window_valley_overview")
		_main.player.focus_at(Vector3(3.05, Tower.FLOOR_Y, 0.5), Vector3(3.05, Tower.FLOOR_Y + 2.90, 3.82), 34)
		await _save("25_wall_procedure_instructions")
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
	Game.note_frequency(124.350, "VHF", "AM")
	Game.note_reading("wind_direction", 240, "Wind from", "deg")
	Game.note_reading("wind_speed", 4.5, "Wind speed", "m/s")
	Game.set_field_notes("Truck column east of the red barn.\nOwn troops hold the south end of bridge.\nCheck pilot grid before clearance.")
	Game.print_strike_card()
	Game.take_data_card()
	Game.attach_data_card("map")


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
	for frame in 24:
		Game.paused = true
		_main.player.active = false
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
