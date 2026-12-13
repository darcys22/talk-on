extends Node
## Reproducible landscape review from the real post and its optical cameras.

var _main: Node
var _output := "/tmp/talk-on-valley"
var _suffix := ""


func _ready() -> void:
	_capture.call_deferred()


func _capture() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output-dir="): _output = argument.trim_prefix("--output-dir=")
	if DirAccess.make_dir_recursive_absolute(_output) != OK:
		push_error("Unable to create valley capture directory.")
		get_tree().quit(1)
		return
	Game.campaign.configure_profile("", false)
	_main = load("res://scenes/main.tscn").instantiate()
	_main.voice_persistent = false
	get_tree().root.add_child(_main)
	await get_tree().process_frame
	var player: Player = _main.player
	var tool: RangingTool = _main.ranging
	for size: Vector2i in [Vector2i(1440, 900), Vector2i(960, 600)]:
		get_window().size = size
		get_window().content_scale_size = size
		_suffix = "_%dx%d.png" % [size.x, size.y]
		TestSession.start(0, _main)
		Sound.set_muted(true, false)
		player.global_position = Vector3(-2.3, Tower.FLOOR_Y, -2.3)
		player.look_heading(0, -4)
		await _save("window")
		_roof(0, -8)
		await _save("roof")
		_roof(-38, -7)
		await _save("market")
		_roof(150, -12)
		await _save("rear")
		for view: Array in [["barn", 16.8], ["church", -21.8], ["wood", 49.0], ["bridge", 0], ["town", -39.5]]:
			_roof(view[1], -1.75)
			_main._open_tool("binoculars")
			await _save(view[0] + "_binoculars")
			_main._open_tool("lower_binoculars")
		for view: Array in [["barn", 16.8, -1.45, 3.0], ["river", 26.5, -1.6, 4.0], ["bridge", 0, -1.4, 4.0],
				["crossroads", 1.2, -2.15, 6.0, 1], ["church", -21.8, -0.85, 3.0, 2]]:
			if view.size() == 5: TestSession.start(view[4], _main)
			_roof(view[1], view[2])
			_main._open_tool("rangefinder")
			if not tool.deploy():
				push_error(tool.status)
				get_tree().quit(1)
				return
			tool.toggle_optics()
			tool.yaw = view[1]
			tool.pitch = view[2]
			tool.rangefinder_fov = view[3]
			tool._sync_tripod()
			tool._process(0)
			await _save(view[0] + "_sight")
			tool.pick_up()
			tool.stow()
		for entry: Array in [["post14","quarry_supply"], ["post22","estuary_supply"], ["random","random"]]:
			if not _main.start_assignment(entry[0], entry[1], 8195):
				push_error("Could not start landscape review for " + entry[0])
				get_tree().quit(1)
				return
			_roof(0, -7)
			await _save(entry[0] + "_roof")
			_roof(0, -1.5)
			_main._open_tool("binoculars")
			await _save(entry[0] + "_binoculars")
		Game.leave_assignment()
	_main.queue_free()
	for frame in 6:
		await RenderingServer.frame_post_draw
	await Sound.shutdown()
	print("VALLEY REVIEW COMPLETE")
	get_tree().quit(0)


func _roof(bearing: float, elevation: float) -> void:
	_main.player.global_position = _main.tower.post_to_world(Vector3(-2.3, Tower.ROOF_Y, -2.5))
	_main.player.look_heading(Game.post_heading + bearing, elevation)


func _save(label: String) -> void:
	for frame in 8:
		Game.paused = true
		_main.player.active = false
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path := _output.path_join(label + _suffix)
	if get_viewport().get_texture().get_image().save_png(path) != OK:
		push_error("Cannot save " + path)
		get_tree().quit(1)
	print("VALLEY REVIEW ", path, " | draws ", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			" | primitives ", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
