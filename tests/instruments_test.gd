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


func _rangefinder_readings() -> void:
	var tool: RangingTool = _main.ranging
	var player: Player = _main.player
	player.look_heading(0, -0.0001)
	_check(tool.measurement_snapshot().text.elevation == "+00.00", "tiny negative pitch normalizes to positive zero rather than a negative-zero reading")
	player.look_heading(359.97, -11.03)
	await _key(KEY_R)
	tool.drum = 1234.6 # A fractional wheel pull must round identically everywhere.
	await _frames()
	var held: Dictionary = tool.measurement_snapshot()
	_check(is_zero_approx(float(held.azimuth)) and is_equal_approx(float(held.range), 1235.0), "azimuth wraps through north and the displayed drum rounds to the nearest metre")
	_check(is_equal_approx(float(held.elevation), -11.03), "held elevation reads the current physical sight pitch with a positive-up sign")
	_check(held.text.azimuth == "000.0" and held.text.range == "1235" and held.text.elevation == "-11.03", "the canonical snapshot retains instrument precision and leading zeros")
	_assert_rangefinder_windows(tool, held)
	var observer := player.global_transform
	var gaze := player.camera.global_transform
	await _key(KEY_P)
	_check(tool.deployed and tool.optics_active, "P places the finished rangefinder and enters its eyepiece")
	_check(player.global_transform.is_equal_approx(observer) and player.camera.global_transform.is_equal_approx(gaze), "placing and viewing the instrument leaves the observer in place")
	var optical: Dictionary = tool.measurement_snapshot()
	_check(optical == held, "placing the rangefinder preserves the values visible in its carried windows")
	var expected_zoom := tan(deg_to_rad(player.camera.fov * .5)) / tan(deg_to_rad(tool.view_camera.fov * .5))
	_check(is_equal_approx(tool.optical_magnification(), expected_zoom), "eyepiece magnification comes from the current perspective cameras")
	var previous_fov := player.camera.fov
	player.camera.fov = 60.0
	_check(is_equal_approx(tool.optical_magnification(), tan(deg_to_rad(30.0)) / tan(deg_to_rad(tool.view_camera.fov * .5))), "magnification updates when the source camera changes")
	player.camera.fov = previous_fov
	await _optical_aim(Vector2(20, -400))
	var raised: Dictionary = tool.measurement_snapshot()
	_check(float(raised.azimuth) > 0.0 and float(raised.azimuth) < 1.0 and float(raised.elevation) > 0.0, "optical aiming wraps azimuth across north and moves elevation through zero")
	var physical_elevation := rad_to_deg(asin((-tool.body.global_basis.z.normalized()).y))
	_check(absf(float(raised.elevation) - physical_elevation) <= .0051, "signed elevation agrees with the actual authored instrument aim")
	_assert_rangefinder_windows(tool, raised)
	for dimensions: Vector2i in [Vector2i(1440,900), Vector2i(960,600)]:
		get_window().size = dimensions
		get_window().content_scale_size = dimensions
		await _frames()
		for field: String in ["azimuth", "range", "elevation"]:
			var key := "bearing" if field == "azimuth" else field
			Game.clear_note(key)
			var cell: Rect2 = RangingOverlay.readout_layout(Vector2(dimensions))[field]
			await _click(cell.get_center())
			_check(is_equal_approx(float(Game.notepad.get(key, -9999)), float(raised[field])), "%s optical reading records exactly the visible value at %dx%d" % [field,dimensions.x,dimensions.y])
		_check(str(Game.recorded_entries.back().text) == "ELE %s°" % str(raised.text.elevation), "elevation notes preserve the signed hundredth-degree reading")
	# Tuning the coincidence drum still requires the operator's own adjustment.
	var old_range := float(raised.range)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = get_viewport().get_visible_rect().size * .5
	Input.parse_input_event(wheel)
	await _frames()
	_check(is_equal_approx(float(tool.measurement_snapshot().range), old_range + 25.0), "the redesigned sight retains manual coarse coincidence ranging")
	var remembered: Dictionary = tool.measurement_snapshot()
	await _key(KEY_R)
	player.look_heading(126.4, -4.25)
	await _frames()
	_check(tool.deployed and not tool.optics_active and tool.measurement_snapshot() == remembered, "leaving the eyepiece retains the placed instrument readings while the observer looks elsewhere")
	_assert_rangefinder_windows(tool, remembered)
	var elevation_hit := tool.body.find_child("ElevationReadoutHit", true, false) as Node3D
	_check(elevation_hit != null, "the finished body has an authored elevation reading and click anchor")
	if elevation_hit != null:
		var eye := player.camera.global_transform
		player.camera.global_position = elevation_hit.global_position + elevation_hit.global_basis.z * .8
		player.camera.look_at(elevation_hit.global_position)
		var point := player.camera.unproject_position(elevation_hit.global_position)
		_check(str(tool.hit_test(player.camera, point).get("id", "")) == "ElevationReadout", "the actual exterior elevation glass can be selected without its neighbouring windows")
		Game.clear_note("elevation")
		await _click(point)
		_check(is_equal_approx(float(Game.notepad.get("elevation", -9999)), float(remembered.elevation)), "clicking the exterior elevation window records the same value as the eyepiece")
		player.camera.global_transform = eye
	await _key(KEY_R)
	_check(tool.optics_active, "R re-enters a nearby placed instrument without moving it")
	await _key(KEY_P)
	_check(not tool.deployed and not tool.optics_active and tool.equipped == "rangefinder", "P picks the instrument up into its carried state")
	await _frames()
	_check(is_equal_approx(float(tool.measurement_snapshot().elevation), -4.25), "picked-up readings return to the observer's current sight pitch")
	await _key(KEY_R)
	_check(tool.equipped == "" and not tool.optics_active, "R fully stows the carried rangefinder")


func _assert_rangefinder_windows(tool: RangingTool, reading: Dictionary) -> void:
	var labels: Dictionary = tool.get("_readouts")
	for key: String in ["range", "bearing", "pan", "body_elevation", "tripod_elevation"]:
		_check(labels.has(key), "the imported rangefinder binds its actual %s window" % key)
	if labels.has("range"): _check((labels.range as Label3D).text == "%s m" % str(reading.text.range), "body range window and eyepiece use the same set drum")
	if labels.has("bearing"): _check((labels.bearing as Label3D).text == "%s°" % str(reading.text.azimuth), "body azimuth window and eyepiece show the same global bearing")
	if labels.has("pan"): _check((labels.pan as Label3D).text == "%s°" % str(reading.text.azimuth), "tripod traverse window shows global azimuth rather than an unrelated relative offset")
	for key: String in ["body_elevation", "tripod_elevation"]:
		if labels.has(key): _check((labels[key] as Label3D).text == "%s°" % str(reading.text.elevation), key + " and eyepiece show the same signed elevation")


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
