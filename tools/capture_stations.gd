extends Node
## Capture actual station views, live paper and handheld equipment at two sizes.
## godot --path . --rendering-method gl_compatibility \
##   res://tools/capture_stations.tscn -- --output-dir=/tmp/talk-on-stations

const SIZES: Array[Vector2i] = [Vector2i(1440, 900), Vector2i(960, 600)]

var _main: Node
var _output_dir := "/tmp/talk-on-stations"
var _suffix := ""
var _original_muted := false


func _ready() -> void:
	_capture.call_deferred()


func _capture() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output-dir="):
			_output_dir = argument.trim_prefix("--output-dir=")
	if DirAccess.make_dir_recursive_absolute(_output_dir) != OK:
		push_error("Cannot create station-review directory: " + _output_dir)
		await _finish(1)
		return
	_main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child(_main)
	await get_tree().process_frame
	_original_muted = Sound.is_muted()
	Sound.set_muted(true)
	for dimensions: Vector2i in SIZES:
		get_window().size = dimensions
		get_window().content_scale_size = dimensions
		_suffix = "_%dx%d" % [dimensions.x, dimensions.y]
		_main.set_mode("title")
		await _save("01_title")
		_main.start_mission(0)
		Sound.set_muted(true)
		_main.valley.set_process(false)
		_show("radio")
		await _save("02_radio_cold")
		Game.note_bearing(26.5)
		Game.note_range(1140.0)
		Game.note_frequency(124.350, "VHF", "AM")
		Game.set_field_notes("Barn roof east of river.\nColumn moving north along the road.\nOwn troops: yellow panels south of bridge.\nVerify pilot grid before clearance.")
		var map: MapView = _main.views.map
		map.bearing = 26.5
		map.range_m = 1140.0
		Game.set_card_grid(Game.grid_of(map._plot()))
		_show("map")
		await _save("03_plotting_table")
		_show("handboard")
		await _save("04_handboard_notes")
		var scope: ScopeView = _main.views.scope
		scope.yaw = 26.5
		scope.pitch = -1.6
		scope.drum = 1140.0
		_show("scope")
		await _save("05_rangefinder")
		_main.player.look_heading(scope.bearing(), scope.pitch)
		_show("compass")
		await _save("06_handheld_compass")
		Game.cycle_flight()
		Game.cycle_heading(3)
		if not Game.print_strike_card():
			push_error("Capture strike-card preparation failed: " + Game.card_status)
			Sound.set_muted(_original_muted)
			await _finish(1)
			return
		_walk_camera(Vector3(-2.05, Tower.FLOOR_Y, 1.60), Vector3(-2.15, Tower.FLOOR_Y + 1.78, 2.64))
		await _save("07_wall_orders_and_card")
		Game.take_printed_card()
		_show("radio")
		await _save("08_radio_card_in_hand")
		Game.insert_strike_card()
		Game.radio.select_set("VHF")
		Game.radio.set_frequency(124.350)
		Game.radio.toggle_generator()
		Game.radio.tick(Radio.WARM_TIME + 0.5)
		if not Game.radio.transmit_card():
			push_error("Capture transmission failed: " + Game.radio.status)
			Sound.set_muted(_original_muted)
			await _finish(1)
			return
		Game.radio.tick(Radio.SEND_TIME + 0.1)
		await _save("09_radio_readback")
		Game.radio.confirm_readback()
		Game.radio.tick(maxf(Game.radio.timer - Radio.RUN_IN_TIME + 0.1, 0.1))
		await _save("10_radio_run_in")
		_walk_camera(Vector3(2.00, Tower.FLOOR_Y, 1.45), Vector3(2.02, Tower.FLOOR_Y + 1.56, 2.64))
		await _save("11_wall_radio_log")
		_walk_camera(Vector3(1.90, Tower.FLOOR_Y, 0.80), Vector3(2.02, Tower.FLOOR_Y + 1.93, 2.70))
		await _save("12_wall_radio_procedure")
	print("STATION REVIEW COMPLETE")
	Sound.set_muted(_original_muted)
	await _finish(0)


func _show(view_name: String) -> void:
	_main.set_mode(view_name)
	Game.paused = true
	_main.player.active = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _walk_camera(at: Vector3, target: Vector3) -> void:
	_show("walk")
	_main.player.position = at
	_main.player.rotation = Vector3.ZERO
	_main.player.camera.look_at(target)
	_main.player.camera.make_current()


func _save(view_name: String) -> void:
	# Settle layout, live paper, tool visibility and damped instrument needles.
	for frame in 24:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path := _output_dir.path_join(view_name + _suffix + ".png")
	if get_tree().root.get_texture().get_image().save_png(path) != OK:
		push_error("Could not save station-review image: " + path)
		Sound.set_muted(_original_muted)
		await _finish(1)
		return
	print("STATION REVIEW: " + path)


func _finish(exit_code: int) -> void:
	if Sound.has_method("shutdown"):
		await Sound.call("shutdown")
	get_tree().quit(exit_code)
