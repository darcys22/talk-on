extends Node
## The worn watch, wall clock and wind fabric share the actual game readings.

var _main: Node
var _failures: PackedStringArray = []


func _ready() -> void:
	var muted := Sound.is_muted()
	Sound.set_muted(true, false)
	get_window().size = Vector2i(1440, 900)
	get_window().content_scale_size = Vector2i(1440, 900)
	await _run()
	Sound.set_muted(muted, false)
	await Sound.shutdown()
	if _failures.is_empty():
		print("INSTRUMENTS TEST PASSED")
		get_tree().quit(0)
	else:
		for failure in _failures: printerr("FAILED: " + failure)
		get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition: _failures.append(message)


func _frames() -> void:
	for index in 3:
		Game.paused = true
		if _main != null: _main.player.active = false
		await get_tree().process_frame


func _key(code: int) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		await _frames()


func _run() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	_main.voice_persistent = false
	add_child(_main)
	await _frames()
	TestSession.start(0, _main)
	await _frames()
	var player: Player = _main.player
	var body := player.global_transform
	var eye := player.camera.global_transform
	await _key(KEY_Q)
	_check(player.watch_raised and player._watch_rig != null and player._watch_rig.is_visible_in_tree(), "Q raises the authored worn watch directly")
	_check(player.global_transform.is_equal_approx(body) and player.camera.global_transform.is_equal_approx(eye), "checking the watch keeps the observer's location and gaze")
	_check(player._watch_face != null and player._watch_hands.size() == 3 and player._watch_hands.all(func(hand: Node3D) -> bool: return hand != null), "the imported watch has a dial and three independent hands")
	if player._watch_face == null: return
	Game.elapsed_time = 3661.0
	await _frames()
	var seconds := Tower.clock_seconds_since_midnight()
	for index in 3:
		var period: float = [43200.0, 3600.0, 60.0][index]
		var expected := -TAU * fposmod(seconds, period) / period
		_check(is_equal_approx(player._watch_hands[index].rotation.z, expected), "watch hand %d shows the same time of day as the wall clock" % index)
	var pointer := player.camera.unproject_position(player._watch_face.global_position)
	var hit: Dictionary = _main._hovered_station(pointer)
	_check(str(hit.get("id", "")) == "clock_note" and hit.get("hit_anchor") == player._watch_face, "the worn dial is an actual reachable clock-reading target")
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = pointer
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		Input.parse_input_event(event)
		await _frames()
	_check(is_equal_approx(float(Game.notepad.get("time", -1)), seconds), "clicking the worn dial records its time snapshot on the handboard")
	await _key(KEY_Q)
	_check(not player.watch_raised and not player._watch_rig.is_visible_in_tree(), "Q puts the watch arm down without leaving a floating prop")
	await _key(KEY_Q)
	await _key(KEY_B)
	_check(not player.watch_raised and _main.ranging.optics_active, "raising binoculars clears the watch arm from the sight")
	await _key(KEY_Q)
	_check(player.watch_raised and not _main.ranging.optics_active, "Q leaves an optical view and raises the wrist without moving the body")
	var tower: Tower = _main.tower
	_check(tower._windsock != null and tower._windsock_pitch != null and tower._windsock_cloth.size() == 6, "the roof has an authored articulated cloth windsock above the wind instrument")
	if tower._windsock != null and tower._windsock_pitch != null:
		Game.wind_from = 90.0
		Game.wind_speed = 0.0
		tower._update_windsock()
		var hanging := tower._windsock_pitch.rotation.x
		Game.wind_speed = 12.0
		tower._update_windsock()
		_check(hanging > 1.2 and tower._windsock_pitch.rotation.x < 0.1, "calm fabric hangs while strong wind extends it")
		_check(tower._windsock.global_basis.z.normalized().dot(Vector3.LEFT) > 0.99, "wind from the east blows the sock west, away from its source")
		_check(tower._windsock.global_position.y > Tower.ROOF_Y + 2.5, "the windsock sits above the roof wind-velocity instrument")
	TestSession.start(0, _main)
	await _frames()
	_check(not player.watch_raised and not player._watch_rig.is_visible_in_tree(), "restarting collects the worn tool pose")
	await _rangefinder_readings()
	await _rangefinder_zoom()


func _rangefinder_readings() -> void:
	var tool: RangingTool = _main.ranging
	var player: Player = _main.player
	player.look_heading(359.97, -0.0001)
	await _key(KEY_R)
	var held := tool.measurement_snapshot()
	_check(held.text.azimuth == "000.0" and held.text.elevation == "+00.00", "bearing wraps through north and tiny negative elevation normalizes to positive zero")
	_check(not held.has_return and held.range == null and held.text.range == "----", "carried optics show no fabricated range before placement")
	var notes_before := Game.recorded_entries.duplicate(true)
	tool.note_range()
	_check(Game.recorded_entries == notes_before, "an undeployed reading cannot overwrite observations")
	player.global_position = _main.tower.post_to_world(Vector3(3.3, Tower.ROOF_Y, 0))
	player.look_heading(90, -1.6)
	var observer := player.global_transform
	var gaze := player.camera.global_transform
	await _key(KEY_P)
	_check(tool.deployed and not tool.optics_active and get_viewport().get_camera_3d() == player.camera, "P places the rangefinder without entering its eyepiece")
	_check(player.global_transform.is_equal_approx(observer) and player.camera.global_transform.is_equal_approx(gaze), "placement preserves observer position and gaze")
	var optical_origin := tool.body.find_child("OpticalOrigin", true, false) as Node3D
	_check(optical_origin != null, "the authored objective-front optical origin exists")
	if optical_origin == null: return
	await _key(KEY_R)
	_check(tool.optics_active and tool.view_camera.global_transform.is_equal_approx(optical_origin.global_transform), "R deliberately enters the exact authored objective viewpoint")

	# This is a real authored vehicle in a known visible test location, not a
	# mission-coordinate shortcut or a substitute collision primitive.
	var truck := ImportedAssets.make("truck")
	truck.name = "VisibleRangeTestTruck"
	_main.add_child(truck)
	truck.global_position = Vector3(500, 0, 0)
	_aim_at(tool, truck.global_position + Vector3(0, 1.5, 0))
	var reading := tool.measurement_snapshot()
	var actual_origin := optical_origin.global_position
	var expected_ground := Vector2(truck.global_position.x - actual_origin.x, truck.global_position.z - actual_origin.z).length()
	_check(reading.has_return and absf(float(reading.range) - expected_ground) < 5.0, "the live ray measures the visible authored vehicle surface rather than the ground behind it")
	_check(reading.has_return and float(reading.slant_range) > float(reading.range), "the display converts the visible surface hit to horizontal metres from the instrument for plotting")
	_assert_rangefinder_windows(tool, reading)
	for dimensions: Vector2i in [Vector2i(1440,900), Vector2i(960,600)]:
		get_window().size = dimensions
		get_window().content_scale_size = dimensions
		await _frames()
		for field: String in ["azimuth", "range", "elevation"]:
			var key := "bearing" if field == "azimuth" else field
			Game.clear_note(key)
			var cell: Rect2 = RangingOverlay.readout_layout(Vector2(dimensions))[field]
			await _click(cell.get_center())
			_check(is_equal_approx(float(Game.notepad.get(key, -9999)), float(reading[field])), "%s notes copy the live displayed reading at %dx%d" % [field,dimensions.x,dimensions.y])
		_check(str(Game.recorded_entries.back().text) == "ELE %s°" % str(reading.text.elevation), "elevation notes preserve signed hundredth-degree precision")

	truck.hide()
	tool._process(.11)
	var behind := tool.measurement_snapshot()
	_check(behind.has_return and float(behind.range) > float(reading.range) + 10.0, "hiding a vehicle exposes the rendered ground behind it without a stale target return")
	truck.show()
	tool._process(.11)
	_check(tool.measurement_snapshot() == reading, "restoring visible geometry restores its actual range")

	# A real fabric recognition panel at the objective tests near clipping and
	# a transparent surface in front of the same far vehicle.
	var panel := ImportedAssets.make("recognition_panel")
	_main.add_child(panel)
	var direction := -optical_origin.global_basis.z.normalized()
	panel.global_transform = Transform3D(Basis.looking_at(direction, Vector3.UP) * Basis(Vector3.RIGHT, PI * .5), optical_origin.global_position + direction * .17)
	panel.global_position += panel.global_basis.x * .3 + panel.global_basis.z * .2
	tool._process(.11)
	var close := tool.measurement_snapshot()
	_check(close.has_return and float(close.slant_range) < .25, "a real near-objective obstruction is measured instead of being skipped by a forward camera offset")
	_check(close.has_return and tool.view_camera.near < float(close.slant_range), "the optical camera keeps the nearby fabric visible")
	var clear_glass := StandardMaterial3D.new()
	clear_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	clear_glass.albedo_color = Color(1,1,1,.1)
	for mesh: MeshInstance3D in panel.find_children("*", "MeshInstance3D", true, false): mesh.material_override = clear_glass
	tool._process(.11)
	_check(tool.measurement_snapshot() == reading, "a transparent visible surface does not obscure the opaque return behind it")
	panel.free()
	truck.free()

	var forest := ValleyAssets.instances("woodland_oak", [Transform3D.IDENTITY])
	_main.add_child(forest)
	_check(forest != null, "the range fixture uses the game's real authored MultiMesh grove")
	if forest != null:
		forest.multimesh.visible_instance_count = 1
		var authored: Array = forest.multimesh.get_meta("instance_transforms")
		var local_centre: Vector3 = (authored[0] as Transform3D) * forest.multimesh.mesh.get_aabb().get_center()
		forest.global_position = Vector3(500,10,50) - local_centre
		var tree_point := forest.global_transform * local_centre
		_aim_at(tool, tree_point)
		var tree_reading := tool.measurement_snapshot()
		_check(tree_reading.has_return and absf(float(tree_reading.range) - Vector2(tree_point.x - optical_origin.global_position.x, tree_point.z - optical_origin.global_position.z).length()) < 20.0, "visible MultiMesh tree instances participate in the live surface query")
		forest.multimesh.visible_instance_count = 0
		tool._process(.11)
		var no_tree := tool.measurement_snapshot()
		_check(no_tree.has_return and float(no_tree.range) > float(tree_reading.range) + 20.0, "MultiMesh visible-instance count hides its range surfaces too")
	forest.free()

	# A flat patch tests the actual StaticBatch terrain and a pose change that
	# is recorded in the same frame, before the normal ten-Hz refresh.
	var ground_point := Vector3(400,0,-80)
	_aim_at(tool, ground_point)
	var ground := tool.measurement_snapshot()
	_check(ground.has_return and absf((ground.hit_position as Vector3).y) < .01, "the static-batched terrain is an actual mesh return")
	_check(ground.has_return and absf(float(ground.range) - Vector2(ground_point.x - optical_origin.global_position.x, ground_point.z - optical_origin.global_position.z).length()) < 1.0, "ground range starts at the current lens rather than the world's origin")
	tool.pitch = 19.99
	tool._sync_tripod()
	tool.note_range()
	var sky := tool.measurement_snapshot()
	_check(not sky.has_return and sky.range == null and sky.text.range == "----", "sky returns clear dashes instead of retaining the previous number")
	_check(is_equal_approx(float(Game.notepad.range), float(reading.range)), "a no-return click in the same frame cannot overwrite the last valid range note")
	tool._process(0)
	_assert_rangefinder_windows(tool, sky)
	_check(sky.text.elevation == "+19.99", "elevation remains live while range has no return")

	_aim_at(tool, ground_point)
	tool.note_range()
	var current := tool.measurement_snapshot()
	_check(is_equal_approx(float(Game.notepad.range), float(current.range)), "a same-frame aim and record uses the same fresh surface as the displayed snapshot")
	await _key(KEY_R)
	player.look_heading(126.4, -4.25)
	await _frames()
	_check(not tool.optics_active and tool.measurement_snapshot() == current, "the rear windows keep the placed instrument aim while the observer looks elsewhere")
	await _key(KEY_R)
	_check(tool.optics_active, "R re-enters a nearby placed instrument")
	await _key(KEY_P)
	_check(not tool.deployed and not tool.optics_active and tool.equipped == "rangefinder" and not tool.measurement_snapshot().has_return, "P picks up the instrument and ends its live range return")
	await _key(KEY_R)
	_check(tool.equipped == "" and not tool.optics_active, "R fully stows the carried instrument")


func _rangefinder_zoom() -> void:
	TestSession.start(0, _main)
	await _frames()
	var tool: RangingTool = _main.ranging
	var player: Player = _main.player
	player.global_position = _main.tower.post_to_world(Vector3(3.3, Tower.ROOF_Y, 0))
	player.look_heading(90, -1.6)
	await _key(KEY_R)
	await _key(KEY_P)
	_check(tool.deployed and not tool.optics_active, "fresh deployment leaves the observer outside the optic")
	await _key(KEY_R)
	_aim_at(tool, Vector3(500,0,0))
	_check(tool.optics_active and is_equal_approx(tool.view_camera.fov, 4.0), "a fresh sight starts at four degrees")
	var observer := player.global_transform
	var gaze := player.camera.global_transform
	var reading := tool.measurement_snapshot()
	var notes := Game.recorded_entries.duplicate(true)
	await _wheel(MOUSE_BUTTON_WHEEL_UP)
	_check(tool.view_camera.fov < 4.0 and tool.measurement_snapshot() == reading, "normal wheel zooms without changing the actual range or aim")
	await _wheel(MOUSE_BUTTON_WHEEL_DOWN)
	_check(is_equal_approx(tool.view_camera.fov, 4.0), "one outward notch reverses an inward notch")
	await _wheel(MOUSE_BUTTON_WHEEL_UP, false, false, 20)
	_check(is_equal_approx(tool.view_camera.fov, 2.0), "inward zoom stops at two degrees")
	await _wheel(MOUSE_BUTTON_WHEEL_DOWN, false, false, 40)
	_check(is_equal_approx(tool.view_camera.fov, 12.0), "outward zoom stops at twelve degrees")
	_check(tool.measurement_snapshot() == reading and Game.recorded_entries == notes, "zoom never fabricates range values or records observations")
	_check(player.global_transform.is_equal_approx(observer) and player.camera.global_transform.is_equal_approx(gaze), "zoom never moves or rotates the observer")
	await _wheel(MOUSE_BUTTON_WHEEL_UP, true)
	await _wheel(MOUSE_BUTTON_WHEEL_UP, false, true)
	_check(tool.measurement_snapshot() == reading and tool.view_camera.fov < 12.0, "old range modifiers now leave live distance alone and still zoom")
	var retained_fov := tool.view_camera.fov
	await _key(KEY_R)
	await _key(KEY_R)
	_check(tool.optics_active and is_equal_approx(tool.view_camera.fov, retained_fov), "leaving and returning preserves the zoom")
	await _key(KEY_P)
	await _key(KEY_P)
	_check(tool.deployed and not tool.optics_active and is_equal_approx(tool.rangefinder_fov, retained_fov), "pickup and replacement preserve zoom without auto-entry")
	await _key(KEY_R)
	var placed := tool.measurement_snapshot()
	await _key(KEY_B)
	var estimate := tool.binocular_range
	await _wheel(MOUSE_BUTTON_WHEEL_UP)
	_check(tool.equipped == "binoculars" and is_equal_approx(tool.view_camera.fov, Player.FOV_BINOCULARS) and is_equal_approx(tool.binocular_range, estimate + 50.0), "binocular estimation keeps its separate fixed-optics behavior")
	_check(tool.measurement_snapshot() == placed, "binocular camera use does not redirect the placed rangefinder's live ray")
	await _key(KEY_B)
	await _key(KEY_R)
	_check(tool.optics_active and is_equal_approx(tool.view_camera.fov, retained_fov), "using binoculars leaves the retained rangefinder zoom alone")
	TestSession.start(0, _main)
	await _frames()
	await _key(KEY_R)
	await _key(KEY_P)
	_check(not tool.optics_active and is_equal_approx(tool.rangefinder_fov, 4.0), "a new assignment resets zoom and still requires deliberate eyepiece entry")


func _aim_at(tool: RangingTool, point: Vector3) -> void:
	var origin := tool.body.find_child("OpticalOrigin", true, false) as Node3D
	if origin == null: return
	for iteration in 3:
		var delta := point - origin.global_position
		tool.yaw = fposmod(rad_to_deg(atan2(delta.x, -delta.z)), 360.0)
		tool.pitch = rad_to_deg(atan2(delta.y, Vector2(delta.x, delta.z).length()))
		tool._sync_tripod()
	tool._process(.11)


func _wheel(button: int, control: bool = false, shift: bool = false, notches: int = 1) -> void:
	for notch in notches:
		for pressed: bool in [true,false]:
			var event := InputEventMouseButton.new()
			event.position = get_viewport().get_visible_rect().size * .5
			event.button_index = button
			event.pressed = pressed
			event.ctrl_pressed = control
			event.shift_pressed = shift
			Input.parse_input_event(event)
		await _frames()


func _assert_rangefinder_windows(tool: RangingTool, reading: Dictionary) -> void:
	var labels: Dictionary = tool.get("_readouts")
	_check(labels.size() == 3, "only the three top rangefinder windows carry numeric readouts")
	for obsolete: String in ["PanCoarseWheelReadout", "ElevationCoarseWheelReadout"]:
		_check(tool.tripod.find_child(obsolete, true, false) == null, "duplicate lower numeric panel is removed: " + obsolete)
	for key: String in ["range", "bearing", "elevation"]:
		_check(labels.has(key), "the imported rangefinder binds its actual %s window" % key)
	if labels.has("range"): _check((labels.range as Label3D).text == ("%s m" % str(reading.text.range) if reading.has_return else "----"), "body window and eyepiece use the same live range or no-return state")
	if labels.has("bearing"): _check((labels.bearing as Label3D).text == "%s°" % str(reading.text.azimuth), "body azimuth window and eyepiece show the same global bearing")
	if labels.has("elevation"): _check((labels.elevation as Label3D).text == "%s°" % str(reading.text.elevation), "top elevation window and eyepiece show the same signed elevation")


func _optical_aim(relative: Vector2) -> void:
	var point := Vector2(get_viewport().get_visible_rect().size) * .5
	for pressed: bool in [true,false]:
		var button := InputEventMouseButton.new()
		button.position = point
		button.button_index = MOUSE_BUTTON_RIGHT
		button.pressed = pressed
		Input.parse_input_event(button)
		if pressed:
			var motion := InputEventMouseMotion.new()
			motion.position = point + relative
			motion.relative = relative
			motion.button_mask = MOUSE_BUTTON_MASK_RIGHT
			Input.parse_input_event(motion)
		await _frames()


func _click(point: Vector2) -> void:
	for pressed: bool in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		Input.parse_input_event(event)
		await _frames()
