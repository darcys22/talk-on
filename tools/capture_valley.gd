extends Node
## Reproducible landscape review from the real post and its optical cameras.

var _main: Node
var _output := "/tmp/talk-on-valley"
var _suffix := ""


func _ready() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var vehicles_only := OS.get_cmdline_user_args().has("--vehicles-only")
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
		for mission in [0, 1]:
			if not await _vehicle_views(mission):
				get_tree().quit(1)
				return
		if vehicles_only:
			Game.leave_assignment()
			continue
		TestSession.start(0, _main)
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
			if not _open_sight(view[1], view[2], view[3]):
				get_tree().quit(1)
				return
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


func _open_sight(bearing: float, elevation: float, fov: float) -> bool:
	_roof(bearing, elevation)
	_main._open_tool("rangefinder")
	var tool: RangingTool = _main.ranging
	if not tool.deploy():
		push_error(tool.status)
		return false
	tool.toggle_optics()
	tool.rangefinder_fov = fov
	tool._process(0)
	return true


func _vehicle_views(mission: int) -> bool:
	if not TestSession.start(mission, _main): return false
	Sound.set_muted(true, false)
	if not _open_sight(0, -2, RangingTool.RANGEFINDER_FOV_MIN): return false
	var tool: RangingTool = _main.ranging
	var lens := tool.body.find_child("OpticalOrigin", true, false) as Node3D
	for index in Game.targets.size():
		var item: Dictionary = Game.targets[index]
		var model: Node3D = _main.valley._unit_nodes[item.id]
		var focus := model.global_position + Vector3.UP * 1.55
		# The lens travels slightly around the tripod as the head turns.
		for iteration in 3:
			var offset := focus - lens.global_position
			tool.yaw = fposmod(rad_to_deg(atan2(offset.x, -offset.z)), 360)
			tool.pitch = rad_to_deg(atan2(offset.y, Vector2(offset.x, offset.z).length()))
			tool._sync_tripod()
		await _save("%s_%d_sight" % [item.type, index + 1])
	tool.pick_up()
	tool.stow()

	# Separate art close-ups use the same placed model. Only this review
	# camera moves, leaving the player and gameplay projection untouched.
	var first: Dictionary = Game.targets.front()
	var subject: Node3D = _main.valley._unit_nodes[first.id]
	var centre := Vector3(0, 1.8, -.7) if first.type == "tank" else Vector3(0, 1.55, 0)
	var camera := Camera3D.new()
	camera.fov = 35 if first.type == "tank" else 33
	camera.far = tool.view_camera.far
	camera.cull_mask = 1
	add_child(camera)
	camera.make_current()
	_main.hud.hide()
	for view in [["front", Vector3(-7.7, 2.5, -8)], ["side", Vector3(-11.0, 1.3, 0)], ["rear", Vector3(7.7, 2.2, 8)]]:
		camera.global_position = subject.to_global(centre + view[1])
		camera.look_at(subject.to_global(centre))
		await _save("%s_%s_detail" % [first.type, view[0]])
	first.alive = false
	Game.unit_destroyed.emit(first)
	camera.global_position = subject.to_global(centre + Vector3(-7.7, 1.8, -8))
	camera.look_at(subject.to_global(centre))
	await _save("%s_wreck_detail" % first.type)
	_main.player.camera.make_current()
	_main.hud.show()
	camera.queue_free()
	return true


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
