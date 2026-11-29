extends Node3D
## Real pointer rays hit the imported glTF actuators and change their poses.

var _failures: PackedStringArray = []
var _radio: MechanicalRadio
var _camera: Camera3D
var _pointer := Vector2.ZERO
var _muted := false
var _accumulated := true


func _ready() -> void:
	_muted = Sound.is_muted()
	_accumulated = Input.use_accumulated_input
	Sound.set_muted(true)
	Input.use_accumulated_input = false
	get_window().size = Vector2i(1440, 900)
	get_window().content_scale_size = Vector2i(1440, 900)
	await _run()
	Sound.set_muted(_muted)
	Input.use_accumulated_input = _accumulated
	await Sound.shutdown()
	if _failures.is_empty():
		print("MECHANICAL RADIO TEST PASSED")
		get_tree().quit(0)
	else:
		for failure in _failures:
			printerr("FAILED: " + failure)
		print("MECHANICAL RADIO TEST FAILED (%d)" % _failures.size())
		get_tree().quit(1)


func _check(condition: bool, description: String) -> bool:
	if not condition:
		_failures.append(description)
	return condition


func _frames(count: int = 5) -> void:
	for frame in count:
		Game.paused = true
		await get_tree().process_frame


func _run() -> void:
	Game.start_mission(0)
	Game.paused = true
	var model := ImportedAssets.make("radio")
	model.position = Vector3(2, 1, 4)
	model.rotation.y = PI
	model.scale = Vector3.ONE * 1.4
	add_child(model)
	_radio = MechanicalRadio.new()
	add_child(_radio)
	_radio.setup(model)
	if not _check(_radio.binding_errors.is_empty(), "all authored mechanical radio pivots bind: " + str(_radio.binding_errors)):
		return
	_check(ImportedAssets.first_mesh(model.find_child("CoarseTuneWheel", true, false)) != null, "coarse wheel contains imported mesh geometry")
	_check(ImportedAssets.first_mesh(model.find_child("FineTuneWheel", true, false)) != null, "fine wheel is a separate imported mesh")
	_check(_radio.get_child_count() == 0, "controller creates no runtime geometry or Control overlays")
	_camera = Camera3D.new()
	_camera.position = model.global_transform * Vector3(0, 1.14, 4.5)
	_camera.near = 0.05
	_camera.fov = 50
	add_child(_camera)
	_camera.look_at(model.global_transform * Vector3(0, 1.07, 0.5))
	_camera.make_current()
	await _frames()
	var cancel_point := _point("FineTuneWheel")
	_move(cancel_point)
	_button(cancel_point, MOUSE_BUTTON_LEFT, true)
	_check(_radio.is_dragging(), "pressing a handwheel begins a captured drag")
	_radio.cancel_drag() # Same boundary used when the real game opens a menu.
	_button(cancel_point, MOUSE_BUTTON_LEFT, false)
	_check(not _radio.is_dragging() and is_equal_approx(Game.radio.freq, 124.0), "cancelling a held wheel prevents a later release from tuning it")
	var lever: Node3D = _radio.controls.GeneratorLever.pivot
	var off_pose := lever.transform
	await _click("GeneratorLever")
	_check(Game.radio.generator_on and not lever.transform.is_equal_approx(off_pose), "physical generator lever moves and starts power")
	Game.radio.tick(Radio.WARM_TIME + 0.1)
	var coarse: Node3D = _radio.controls.CoarseTuneWheel.pivot
	var coarse_pose := coarse.transform
	await _wheel("CoarseTuneWheel", 1)
	_check(is_equal_approx(Game.radio.freq, 125.0), "coarse handwheel advances one MHz")
	_check(not coarse.transform.is_equal_approx(coarse_pose), "authored coarse wheel actually rotates")
	await _wheel("CoarseTuneWheel", -1)
	var fine: Node3D = _radio.controls.FineTuneWheel.pivot
	var fine_pose := fine.transform
	for channel in 14:
		await _wheel("FineTuneWheel", 1)
	_check(is_equal_approx(Game.radio.freq, 124.350), "separate fine wheel reaches the exact25kHz AIR channel")
	_check(not fine.transform.is_equal_approx(fine_pose), "authored fine wheel rotates independently")
	_check(str((_radio.readouts.frequency as Label3D).text).contains("124.350"), "frequency readout above the handwheel follows tuning")
	_check(Game.radio.contact_flight() == "dive_bomber", "manually tuned net contacts Anvil without a reference card")
	await _drag("FineTuneWheel", Vector2(24, 0))
	_check(is_equal_approx(Game.radio.freq, 124.400), "center drag turns two fine detents")
	await _wheel("FineTuneWheel", -1)
	await _wheel("FineTuneWheel", -1)
	await _wheel("TypeWheel", 1)
	_check(Game.radio.active_set == "UHF", "physical type cog selects UHF")
	await _wheel("TypeWheel", -1)
	_check(Game.radio.active_set == "VHF" and is_equal_approx(Game.radio.freq, 124.350), "type selector preserves each receiver's tuning")
	await _wheel("TypeWheel", -1)
	await _wheel("ModeWheel", 1)
	await _wheel("FineTuneWheel", 1)
	_check(Game.radio.active_set == "HF" and str(Game.radio.sets.HF.mode) == "LSB" and is_equal_approx(Game.radio.freq, 5.001), "mode and1kHz fine control work on HF")
	await _wheel("TypeWheel", 1)
	await _wheel("VolumeWheel", -1)
	_check(is_equal_approx(Game.radio.volume, 0.70), "physical volume wheel changes receiver volume")
	await _wheel("VolumeWheel", 1)

	var target_digits := "251152"
	for index in 6:
		for increment in target_digits.substr(index, 1).to_int():
			await _wheel("GridDigitWheel%d" % (index + 1), 1)
	_check(str(Game.card.grid) == "251-152", "six physical digit wheels enter the manual target grid")
	for detent in 12:
		await _wheel("HeadingCoarseWheel", 1)
	for detent in 7:
		await _wheel("HeadingFineWheel", 1)
	_check(int(Game.card.heading) == 127, "separate heading handwheels select a precise127degree attack")
	_check(Game.printed_card.is_empty() and not Game.card_inserted, "there is no data card attached before transmission")
	await _click("Handset")
	_check(Game.radio.phase == Radio.Phase.SENDING, "real handset click transmits with no card gating")
	_check(str(Game.radio.pending.get("grid", "")) == "251-152" and int(Game.radio.pending.get("heading", -1)) == 127, "packet snapshots the manually entered grid and exact heading")
	_check(is_equal_approx(float(Game.radio.pending.get("frequency", 0)), 124.350), "packet snapshots the selected AIR channel")
	await _wheel("HeadingFineWheel", 1)
	await _wheel("GridDigitWheel6", 1)
	_check(int(Game.card.heading) == 128 and str(Game.card.grid) == "251-153", "operator may prepare the next manual settings")
	_check(int(Game.radio.pending.heading) == 127 and str(Game.radio.pending.grid) == "251-152", "moving physical wheels never rewrites an active packet")
	Game.radio.tick(Radio.SEND_TIME + 0.1)
	await _frames()
	await _click("RepeatButton")
	_check(Game.radio.phase == Radio.Phase.SENDING, "actual repeat button requests a fresh readback")
	Game.radio.tick(Radio.SEND_TIME + 0.1)
	await _frames()
	await _click("ConfirmButton")
	_check(Game.radio.phase == Radio.Phase.INBOUND, "actual confirm button accepts the readback")
	Game.radio.tick(maxf(Game.radio.timer - Radio.RUN_IN_TIME + 0.1, 0.1))
	await _frames()
	await _click("ClearLever")
	_check(Game.radio.cleared, "physical clearance lever authorizes the run-in")
	await _click("AbortLever")
	_check(Game.radio.phase == Radio.Phase.IDLE, "physical abort lever cancels the aircraft")
	await _click("ReadFrequency")
	_check(is_equal_approx(float(Game.notepad.get("frequency", 0)), 124.350), "clicking the instrument readout writes frequency on the handboard")
	Game.note_plot(Vector2.ZERO, Vector2(510, 1020))
	Game.print_strike_card()
	Game.take_data_card()
	Game.set_card_grid("123-456")
	await _click("CardClip")
	_check(Game.card_mount == "radio" and str(Game.card.grid) == "123-456" and is_equal_approx(Game.radio.freq, 124.350), "optional physical card clip preserves manual grid and tuning")
	var card := model.find_child("ClippedStrikeCard", true, false) as Node3D
	_check(card != null and card.visible, "attached reference is an actual visible glTF card")
	await _click("CardClip")
	_check(Game.card_carried, "physical clip returns the reference card to hand")


func _unhandled_input(event: InputEvent) -> void:
	if _radio != null and _camera != null and event is InputEventMouse:
		var hit := _radio.hit_test(_camera, event.position, _radio.is_dragging())
		_radio.handle_pointer(event, hit)


func _point(id: String) -> Vector2:
	var point := _camera.unproject_position(_radio.control_position(id))
	_check(str(_radio.hit_test(_camera, point).get("id", "")) == id, "real camera ray finds " + id)
	return point


func _click(id: String) -> void:
	var point := _point(id)
	_move(point)
	_button(point, MOUSE_BUTTON_LEFT, true)
	_button(point, MOUSE_BUTTON_LEFT, false)
	await _frames()


func _wheel(id: String, direction: int) -> void:
	var point := _point(id)
	_move(point)
	var index := MOUSE_BUTTON_WHEEL_UP if direction > 0 else MOUSE_BUTTON_WHEEL_DOWN
	_button(point, index, true)
	_button(point, index, false)
	await _frames()


func _drag(id: String, movement: Vector2) -> void:
	var point := _point(id)
	_move(point)
	_button(point, MOUSE_BUTTON_LEFT, true)
	_move(point + movement, MOUSE_BUTTON_MASK_LEFT)
	_button(point + movement, MOUSE_BUTTON_LEFT, false)
	await _frames()


func _move(point: Vector2, mask: int = 0) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	event.relative = point - _pointer
	event.button_mask = mask
	_pointer = point
	Input.parse_input_event(event)


func _button(point: Vector2, index: int, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = index
	event.pressed = pressed
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed and index == MOUSE_BUTTON_LEFT else 0
	Input.parse_input_event(event)
