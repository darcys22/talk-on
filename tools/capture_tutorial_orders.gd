extends Node
## Actual incoming paper and radio log through all three teaching handoffs.

var _output := "/tmp/talk-on-tutorial-orders"
var _main: Node
var _metrics: Array[Dictionary] = []
var _failures: PackedStringArray = []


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
	_main.set_process_unhandled_input(false)
	_main.player.set_process_unhandled_input(false)
	_main.player.set_process_input(false)
	Game.set_process(false)
	Sound.set_muted(true, false)
	for dimensions: Vector2i in [Vector2i(1440,900), Vector2i(960,600)]:
		get_window().size = dimensions
		get_window().content_scale_size = dimensions
		TestSession.start(0, _main)
		Game.paused = true
		_main.player.active = false
		_main.valley.set_process(false)
		Game.aircraft.dive_bomber.cep = 0.0
		Game.aircraft.dive_bomber.radius = 80.0
		TestSession.program_air(Game.radio)
		TestSession.instruct(Game.radio, "status")
		for stage in 3:
			await _paper_view("lesson_%d" % (stage + 1), dimensions)
			var centre := Vector2.ZERO
			for unit: Dictionary in Game.targets: centre += unit.en
			centre /= Game.targets.size()
			Game.resolve_strike("dive_bomber", centre, 90)
			Game.tick(0.1)
			await _paper_view("handoff_%d" % (stage + 1), dimensions)
			if stage < 2: Game.tick(8.1)
		_main.player.focus_at(_main.tower.post_to_world(Vector3(0,Tower.FLOOR_Y,1.80)),
			_main.tower._log_anchor.global_position + Vector3.DOWN * .60, Player.FOV_NORMAL)
		await _save("radio_log_%dx%d.png" % [dimensions.x, dimensions.y])
	var report := FileAccess.open(_output.path_join("paper-review.json"), FileAccess.WRITE)
	report.store_string(JSON.stringify(_metrics, "  "))
	report.close()
	_main.queue_free()
	for frame in 3: await get_tree().process_frame
	for failure in _failures: printerr(failure)
	print("TUTORIAL ORDERS CAPTURE PASSED" if _failures.is_empty() else "TUTORIAL ORDERS CAPTURE FAILED")
	await Sound.shutdown()
	get_tree().quit(0 if _failures.is_empty() else 1)


func _paper_view(name: String, dimensions: Vector2i) -> void:
	_main.ranging.stow()
	_main.player.focus_at(_main.tower.post_to_world(Vector3(-2.50,Tower.FLOOR_Y,1.65)),
		_main.tower._orders_anchor.to_global(Vector3(0,-.50,0)), Player.FOV_NORMAL)
	await _save("%s_%dx%d.png" % [name, dimensions.x, dimensions.y])
	var labels: Array[Label3D] = [_main.tower._orders_label, _main.tower._air_header]
	labels.append_array(_main.tower._air_labels)
	for label in labels:
		if not label.visible: continue
		var bounds := label.transform * label.get_aabb()
		var line_height := label.font.get_height(label.font_size) * label.pixel_size
		var a: Vector2 = _main.player.camera.unproject_position(label.global_position)
		var b: Vector2 = _main.player.camera.unproject_position(label.to_global(Vector3(0,line_height,0)))
		_metrics.append({"view":name, "size":str(dimensions), "text":label.text,
			"ink_bottom":bounds.position.y, "ink_top":bounds.end.y, "projected_line_px":a.distance_to(b)})
		if bounds.position.y < -.99 or bounds.end.y > .05:
			_failures.append("Ink extends beyond incoming paper in %s / %s: %s" % [name, dimensions, label.text])


func _save(name: String) -> void:
	for frame in 12:
		_main.ranging.stow()
		Game.paused = true
		_main.player.active = false
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_output.path_join(name))
	print("ORDERS REVIEW: " + _output.path_join(name))
