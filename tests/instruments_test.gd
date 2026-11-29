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
