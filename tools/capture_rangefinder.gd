extends Node
## Review the actual authored rangefinder and its live sight, without providers.

const SIZES: Array[Vector2i] = [Vector2i(1440,900),Vector2i(960,600)]
const CASES := [
	{"id":"level","bearing":26.5,"pitch":-1.6},
	{"id":"depression","bearing":6.0,"pitch":-11.03},
	{"id":"elevation","bearing":359.9,"pitch":19.99},
]

var _main: Node
var _output := "/tmp/talk-on-rangefinder"
var _zoom_only := false


func _ready() -> void:
	_capture.call_deferred()


func _capture() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output-dir="): _output = argument.trim_prefix("--output-dir=")
		elif argument == "--zoom-only": _zoom_only = true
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
	if _zoom_only:
		var zoom_only_ok := await _capture_zoom()
		if zoom_only_ok: await _capture_stairs()
		await _finish(0 if zoom_only_ok else 1)
		return
	var player: Player = _main.player
	var tool: RangingTool = _main.ranging
	player.global_position = _main.tower.post_to_world(Vector3(-2.3,Tower.ROOF_Y,-2.5))
	player.look_heading(26.5,-1.6)
	_main._open_tool("rangefinder")
	if not tool.deploy():
		push_error("Rangefinder review placement failed: " + tool.status)
		await _finish(1)
		return
	tool.lower_optics()
	var review := Camera3D.new()
	review.near = .04
	review.far = 9000
	review.cull_mask = 9
	add_child(review)
	for size: Vector2i in SIZES:
		get_window().size = size
		get_window().content_scale_size = size
		var suffix := "_%dx%d.png" % [size.x,size.y]
		for sample: Dictionary in CASES:
			player.focus_fov = Player.FOV_NORMAL
			player.camera.fov = Player.FOV_NORMAL
			tool.yaw = float(sample.bearing)
			tool.pitch = float(sample.pitch)
			tool._sync_tripod()
			tool._process(0)
			var body: Node3D = tool.body
			review.fov = Player.FOV_NORMAL
			review.global_position = body.to_global(Vector3(.28,.43,1.0))
			review.look_at(body.to_global(Vector3(0,.025,.05)))
			review.make_current()
			await _save("01_exterior_" + str(sample.id) + suffix)
			review.fov = 44
			review.global_position = body.to_global(Vector3(.10,.35,.90))
			review.look_at(body.to_global(Vector3(0,.155,.264)))
			await _save("02_readout_bank_" + str(sample.id) + suffix)
			for key: String in ["BearingReadout","RangeReadout","ElevationReadout"]:
				var anchor := body.find_child(key,true,false)
				var values := anchor.find_children("*","Label3D",true,false) if anchor != null else []
				print("RANGEFINDER BODY ",sample.id," ",key,": ",str(values[0].text) if not values.is_empty() else "MISSING")
			print("RANGEFINDER SNAPSHOT ",sample.id,": ",tool.measurement_snapshot())
			tool.toggle_optics()
			await _save("03_sight_" + str(sample.id) + suffix)
			tool.lower_optics()
			if str(sample.id) == "depression":
				if not bool(tool.measurement_snapshot().has_return):
					push_error("The depression review must aim at visible ground before recording it")
					await _finish(1)
					return
				review.make_current()
				for key: String in ["BearingReadout","RangeReadout","ElevationReadout"]:
					var anchor := body.find_child(key + "Hit",true,false) as Node3D
					if anchor == null:
						push_error("Missing rangefinder hit anchor: " + key)
						await _finish(1)
						return
					var event := InputEventMouseButton.new()
					event.position = review.unproject_position(anchor.global_position)
					event.button_index = MOUSE_BUTTON_LEFT
					event.pressed = true
					var hit := tool.hit_test(review,event.position)
					if str(hit.get("id","")) != key:
						push_error("Rangefinder review hit missed " + key + ": " + str(hit))
						await _finish(1)
						return
					tool.handle_pointer(event,hit)
					event.pressed = false
					tool.handle_pointer(event,hit)
				_main._open_tool("handboard")
				var eye := review.global_position
				player.focus_at(eye - Vector3.UP * Player.EYE_HEIGHT,body.to_global(Vector3(0,.155,.264)),44)
				player.global_position.y = Tower.ROOF_Y
				player.camera.position.y = eye.y - Tower.ROOF_Y
				player.camera.make_current()
				await _save("04_noted_readings" + suffix)
				_main._open_tool("handboard")
	var zoom_ok := await _capture_zoom()
	if zoom_ok: await _capture_stairs()
	await _finish(0 if zoom_ok else 1)


func _capture_zoom() -> bool:
	for scene: String in ["bright_roof","dark_downstairs"]:
		for size: Vector2i in SIZES:
			get_window().size = size
			get_window().content_scale_size = size
			TestSession.start(0,_main)
			Game.paused = true
			_main.player.active = false
			_main.valley.set_process(false)
			var player: Player = _main.player
			var tool: RangingTool = _main.ranging
			if scene == "bright_roof":
				player.global_position = _main.tower.post_to_world(Vector3(-2.3,Tower.ROOF_Y,-2.5))
				player.look_heading(26.5,-1.6)
			_main._open_tool("rangefinder")
			if not tool.deploy():
				push_error("Zoom review placement failed in " + scene + ": " + tool.status)
				return false
			tool.toggle_optics()
			tool._process(0)
			var sample := tool.measurement_snapshot()
			var aim := tool.view_camera.global_transform
			var suffix := "_%dx%d.png" % [size.x,size.y]
			await _zoom_save("05_zoom_" + scene + "_default4" + suffix,tool)
			_wheel(tool,MOUSE_BUTTON_WHEEL_DOWN,20)
			await _zoom_save("06_zoom_" + scene + "_wide12" + suffix,tool)
			if not is_equal_approx(tool.view_camera.fov,12.0):
				push_error("Normal wheel did not zoom out to the 12 degree limit")
				return false
			_wheel(tool,MOUSE_BUTTON_WHEEL_UP,30)
			await _zoom_save("07_zoom_" + scene + "_tight2" + suffix,tool)
			if not is_equal_approx(tool.view_camera.fov,2.0):
				push_error("Normal wheel did not zoom in to the 2 degree limit")
				return false
			if tool.measurement_snapshot() != sample or not tool.view_camera.global_transform.is_equal_approx(aim):
				push_error("Optical zoom changed the observed aim or live measurements")
				return false
	return true


func _capture_stairs() -> void:
	TestSession.start(0,_main)
	Game.paused = true
	_main.player.active = false
	var tower: Tower = _main.tower
	var player: Player = _main.player
	var base := tower.find_child("StairBaseAnchor",true,false) as Node3D
	var top := tower.find_child("StairTopAnchor",true,false) as Node3D
	var ascent := top.global_position - base.global_position
	ascent.y = 0
	ascent = ascent.normalized()
	var inward := Vector3.UP.cross(ascent)
	for size: Vector2i in SIZES:
		get_window().size = size
		get_window().content_scale_size = size
		var suffix := "_%dx%d.png" % [size.x,size.y]
		player.focus_at(base.global_position - ascent*.95 + inward*.6,
			base.global_position + ascent*2.25 + Vector3.UP*2.4,Player.FOV_NORMAL)
		player.camera.make_current()
		await _save("08_cleared_stair_approach" + suffix)
		player.focus_at(base.global_position - ascent*.8,
			base.global_position + ascent*.42 + Vector3.UP*1.45 + inward*.77,62)
		await _save("09_cleared_stair_rail" + suffix)


func _wheel(tool: RangingTool, button: MouseButton, count: int) -> void:
	for index in count:
		var event := InputEventMouseButton.new()
		event.position = Vector2(get_window().size) * .5
		event.button_index = button
		event.pressed = true
		tool.optical_input(event)


func _zoom_save(filename: String, tool: RangingTool) -> void:
	await _save(filename)
	print("RANGEFINDER ZOOM ",filename,": FOV ",tool.view_camera.fov,
		" / magnification ",tool.optical_magnification()," / ",tool.measurement_snapshot())


func _save(filename: String) -> void:
	for index in 12:
		Game.paused = true
		_main.player.active = false
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_output.path_join(filename))
	print("RANGEFINDER REVIEW: " + _output.path_join(filename))


func _finish(code: int) -> void:
	if code == 0: print("RANGEFINDER CAPTURE PASSED")
	await Sound.shutdown()
	get_tree().quit(code)
