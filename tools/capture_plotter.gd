extends Node
## Actual room, operator reach and authored table at its physical angle stops.

var _main: Node
var _output := "/tmp/talk-on-wall-plotter"
var _metrics: Array[Dictionary] = []


func _ready() -> void:
	_capture.call_deferred()


func _capture() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output-dir="): _output = argument.trim_prefix("--output-dir=")
	DirAccess.make_dir_recursive_absolute(_output)
	_main = load("res://scenes/main.tscn").instantiate()
	_main.voice_persistent = false
	get_tree().root.add_child(_main)
	await get_tree().process_frame
	TestSession.start(0,_main)
	Sound.set_muted(true,false)
	Game.paused = true
	_main.player.active = false
	_main.valley.set_process(false)
	var map: MapView = _main.views.map
	_plot_line(map,Vector2.ZERO,Vector2(510,1020))
	Game.note_plot(Vector2.ZERO,Vector2(510,1020))
	Game.note_bearing(26.5)
	Game.note_range(1140)
	Game.print_reference_card()
	Game.take_data_card()
	Game.attach_data_card("map",Vector2(.18,.40))
	for size: Vector2i in [Vector2i(1440,900),Vector2i(960,600)]:
		get_window().size = size
		get_window().content_scale_size = size
		var suffix := "_%dx%d.png" % [size.x,size.y]
		_main.workshop.set_tilt(38)
		_main.player.focus_at(_main.tower.post_to_world(Vector3(2.10,Tower.FLOOR_Y,.30)),
			_main.tower.map_table_model.to_global(Vector3(0,1,0)),Player.FOV_NORMAL)
		await _save("01_room_and_central_aisle" + suffix)
		for angle: float in [15,38,55]:
			_main.workshop.set_tilt(angle)
			ReviewPose.at_station(_main,"map")
			await _save("02_standing_plot_%02d" % int(angle) + suffix)
			_record_metrics(size,angle)
			_main._open_tool("handboard")
			await _save("03_plot_and_handboard_%02d" % int(angle) + suffix)
			_main._open_tool("handboard")
			for side: String in ["L","R"]:
				var local_x := -2.90 if side == "L" else 2.90
				var marker := _main.tower.map_table_model.find_child("SideClampWheel" + side + "Hit",true,false) as Node3D
				_main.player.focus_at(_main.tower.map_table_model.to_global(Vector3(local_x,0,2.2)),marker.global_position,Player.FOV_NORMAL)
				await _save("04_clamp_" + side + "_%02d" % int(angle) + suffix)
	var report := FileAccess.open(_output.path_join("plotter-review.json"),FileAccess.WRITE)
	report.store_string(JSON.stringify(_metrics,"  "))
	_main.queue_free()
	for frame in 3: await get_tree().process_frame
	print("PLOTTER CAPTURE PASSED")
	await Sound.shutdown()
	get_tree().quit(0)


func _record_metrics(size: Vector2i, angle: float) -> void:
	var surface: WorldSurface = _main.surfaces.map
	var camera: Camera3D = _main.player.camera
	var at := MapView.PLOT_AREA.get_center()
	var baseline := surface.viewport_point_on_screen(camera,at)
	var cap := surface.viewport_point_on_screen(camera,at-Vector2(0,MapView.PLOT_GRID_FONT))
	var bounds := AABB()
	var first := true
	for mesh: MeshInstance3D in _main.tower.map_table_model.find_children("*","MeshInstance3D",true,false):
		for surface_index in mesh.mesh.get_surface_count():
			var vertices: PackedVector3Array = mesh.mesh.surface_get_arrays(surface_index)[Mesh.ARRAY_VERTEX]
			for vertex: Vector3 in vertices:
				var world := mesh.to_global(vertex)
				bounds = AABB(world,Vector3.ZERO) if first else bounds.expand(world)
				first = false
	_metrics.append({"size":str(size),"tilt":angle,"paper_metres":str(surface.physical_size),
		"viewport":str(surface.viewport.size),"normal_fov":camera.fov,
		"observer_local":str(_main.tower.world_to_post(_main.player.global_position)),
		"grid_font_screen_px":baseline.distance_to(cap),"table_bounds":str(bounds)})


func _plot_line(map: MapView,a: Vector2,b: Vector2) -> void:
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = map.point_for_en(a)
	map.handle_mouse(down)
	var motion := InputEventMouseMotion.new()
	motion.position = map.point_for_en(b)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	map.handle_mouse(motion)
	down.position = motion.position
	down.pressed = false
	map.handle_mouse(down)


func _save(filename: String) -> void:
	for frame in 12:
		Game.paused = true
		_main.player.active = false
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_output.path_join(filename))
	print("PLOTTER REVIEW: " + _output.path_join(filename))
