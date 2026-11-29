extends Node
## Review the live UI on actual equipment through the one player camera.
## godot --path . --rendering-method gl_compatibility \
##   res://tools/capture_world.tscn -- --output-dir=/tmp/talk-on-world

const SIZES: Array[Vector2i] = [Vector2i(1440, 900), Vector2i(960, 600)]

var _main: Node
var _output := "/tmp/talk-on-world"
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
		push_error("Cannot create world-review directory: " + _output)
		await _finish(1)
		return
	_main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child(_main)
	await get_tree().process_frame
	if not _main.has_method("focus_station"):
		push_error("World captures require main.focus_station and the live world surfaces.")
		await _finish(1)
		return
	for dimensions: Vector2i in SIZES:
		get_window().size = dimensions
		get_window().content_scale_size = dimensions
		_suffix = "_%dx%d" % [dimensions.x, dimensions.y]
		_main.start_mission(0)
		Sound.set_muted(true)
		_main.valley.set_process(false)
		_freeze()
		await _save("01_room")
		var map: MapView = _main.views.map
		_draw_line(map, Vector2.ZERO, Vector2(510, 1020))
		_draw_line(map, Vector2(-600, 1500), Vector2(900, 1700))
		map.selected_line = 0
		map._commit()
		Game.note_frequency(124.350, "VHF", "AM")
		Game.note_reading("wind_direction", 240.0, "Wind from", "deg")
		Game.note_reading("wind_speed", 4.5, "Wind speed", "m/s")
		Game.set_field_notes("Truck column east of the red barn.\nOwn troops hold the south end of bridge.\nCheck pilot grid before clearance.")
		Game.print_strike_card()
		Game.take_data_card()
		Game.attach_data_card("map")
		_main.focus_station("map")
		_freeze()
		await _save("02_map_lines_and_card")
		map._begin_new_line()
		_surface_click(map, map.point_for_en(Vector2.ZERO))
		var preview := InputEventMouseMotion.new()
		preview.position = map.point_for_en(Vector2(-400, 1800))
		map.handle_mouse(preview)
		await _save("03_map_line_preview")
		map._cancel_line()
		_main.focus_station("radio")
		_freeze()
		await _save("04_radio_manual_controls")
		Game.take_data_card()
		Game.attach_data_card("radio")
		Game.radio.select_set("VHF")
		Game.radio.set_frequency(124.350)
		Game.radio.toggle_generator()
		Game.radio.tick(Radio.WARM_TIME + 0.1)
		Game.cycle_heading(2)
		await _save("05_radio_tuned_reference")
		Game.radio.transmit_card()
		Game.radio.tick(Radio.SEND_TIME + 0.1)
		await _save("06_radio_readback")
		_main._open_tool("handboard")
		_freeze()
		await _save("07_handboard_recorded_notes")
		_main._open_tool("handboard")
		_main.player.look_heading(45, 0)
		_main._open_tool("compass")
		_freeze()
		await _save("08_compass_in_room")
		_main._open_tool("compass")
		_main.focus_station("scope")
		_freeze()
		await _save("09_rangefinder_in_room")
		_look_at_station("card_print")
		await _save("10_card_printing_table")
		_look_at_station("frequency_note")
		await _save("11_wall_orders")
		_main.player.focus_at(Vector3(-2.75, Tower.FLOOR_Y, -1.65), Vector3(-4.42, Tower.FLOOR_Y + 2.97, -1.6), 50)
		await _save("12_wind_dials")
	print("WORLD REVIEW COMPLETE")
	await _finish(0)


func _draw_line(map: MapView, start: Vector2, end: Vector2) -> void:
	map._begin_new_line()
	_surface_click(map, map.point_for_en(start))
	_surface_click(map, map.point_for_en(end))


func _surface_click(map: MapView, point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = point
	map.handle_mouse(event)


func _look_at_station(station_id: String) -> void:
	if station_id in ["card_print", "card_take"]:
		_main.player.focus_at(Vector3(-2.65, Tower.FLOOR_Y, 0.9), Vector3(-2.65, Tower.FLOOR_Y + 1.1, -0.35))
		_freeze()
		return
	for station: Dictionary in _main.tower.stations:
		if str(station.id) == station_id:
			_main.player.focus_at(Vector3(station.pos.x, Tower.FLOOR_Y, station.pos.z - 1.1), station.pos)
			_main.player.camera.make_current()
			_freeze()
			return
	push_warning("No world-review station found: " + station_id)


func _freeze() -> void:
	Game.paused = true
	_main.player.active = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _save(name: String) -> void:
	for frame in 24:
		_freeze()
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path := _output.path_join(name + _suffix + ".png")
	if get_tree().root.get_texture().get_image().save_png(path) != OK:
		push_error("Could not save world-review image: " + path)
		await _finish(1)
		return
	print("WORLD REVIEW: " + path)


func _finish(exit_code: int) -> void:
	Sound.set_muted(_muted)
	await Sound.shutdown()
	get_tree().quit(exit_code)
