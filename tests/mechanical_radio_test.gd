extends Node3D
## Real pointer rays hit the imported glTF actuators and change their poses.

var _failures: PackedStringArray = []
var _radio: MechanicalRadio
var _camera: Camera3D
var _camera_owner: Node3D
var _camera_normal := Vector3.ZERO
var _pointer := Vector2.ZERO
var _muted := false
var _accumulated := true


func _ready() -> void:
	_muted = Sound.is_muted()
	_accumulated = Input.use_accumulated_input
	Sound.set_muted(true, false)
	Input.use_accumulated_input = false
	get_window().size = Vector2i(1440, 900)
	get_window().content_scale_size = Vector2i(1440, 900)
	await _run()
	Sound.set_muted(_muted, false)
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
	TestSession.start(0)
	Game.paused = true
	var model := ImportedAssets.make("radio")
	model.position = Vector3(-1.5, 1, 4)
	model.rotation.y = PI
	model.scale = Vector3.ONE * 1.05
	add_child(model)
	_radio = MechanicalRadio.new()
	add_child(_radio)
	_radio.setup(model)
	if not _check(_radio.binding_errors.is_empty(), "all authored mechanical radio pivots bind: " + str(_radio.binding_errors)):
		return
	_check(ImportedAssets.first_mesh(model.find_child("CoarseTuneWheel", true, false)) != null, "coarse wheel contains imported mesh geometry")
	_check(ImportedAssets.first_mesh(model.find_child("FineTuneWheel", true, false)) != null, "fine wheel is a separate imported mesh")
	_check(_radio.controls.GridDigitWheel1.owner == model and _radio.controls.TransmitButton.owner == model, "grid, transmit and tuning controls belong to one authored cabinet")
	_check(not _radio.controls.has("SetPowerLever") and not _radio.controls.has("MarkLever"), "station exposes one power action and no unsupported mark switch")
	_check(_radio.get_child_count() == 0, "controller creates no runtime geometry or Control overlays")
	_camera = Camera3D.new()
	_camera.near = 0.05
	_camera.fov = 50
	add_child(_camera)
	_camera.make_current()
	await _frames()
	_test_panel_faces()
	var cancel_point := _point("FineTuneWheel")
	_move(cancel_point)
	_button(cancel_point, MOUSE_BUTTON_LEFT, true)
	_check(_radio.is_dragging(), "pressing a handwheel begins a captured drag")
	_radio.cancel_drag() # Same boundary used when the real game opens a menu.
	_button(cancel_point, MOUSE_BUTTON_LEFT, false)
	_check(not _radio.is_dragging() and is_equal_approx(Game.radio.freq, 124.0), "cancelling a held wheel prevents a later release from tuning it")
	var lever: Node3D = _radio.controls.GeneratorLever.pivot
	var off_pose := lever.transform
	Game.radio.toggle_set_power("R3")
	await _click("GeneratorLever")
	_check(Game.radio.generator_on and not lever.transform.is_equal_approx(off_pose), "single MAIN POWER lever moves and starts the station")
	_check(bool(Game.radio.sets.R3.power), "MAIN POWER also supplies receiver sets without a second switch")
	Game.radio.tick(Radio.WARM_TIME + 0.1)
	var coarse: Node3D = _radio.controls.CoarseTuneWheel.pivot
	var coarse_pose := coarse.transform
	await _wheel("CoarseTuneWheel", 1)
	_check(is_equal_approx(Game.radio.freq, 125.0), "coarse handwheel advances one MHz")
	_check(not coarse.transform.is_equal_approx(coarse_pose), "authored coarse wheel actually rotates")
	await _wheel("CoarseTuneWheel", -1)
	var fine: Node3D = _radio.controls.FineTuneWheel.pivot
	var fine_pose := fine.transform
	await _wheel("FineTuneWheel", 1)
	_check(is_equal_approx(Game.radio.freq, 124.025) and not fine.transform.is_equal_approx(fine_pose), "authored fine wheel tunes25kHz and rotates independently")
	await _tune_to(float(Game.radio.air_nets[0].frequency))
	_check(is_equal_approx(Game.radio.freq, float(Game.radio.air_nets[0].frequency)), "coarse and fine wheels reach the randomized AIR channel")
	_check(str((_radio.readouts.frequency as Label3D).text).contains("%.3f" % float(Game.radio.air_nets[0].frequency)), "frequency readout above the handwheel follows tuning")
	_check(Game.radio.contact_flight() == "dive_bomber", "manually tuned net contacts Anvil without a reference card")
	await _tune_to(124.35)
	await _held_pull_regression()
	await _tune_to(float(Game.radio.air_nets[0].frequency))
	await _wheel("RadioSelectWheel", 1)
	_check(Game.radio.active_radio == "R2" and Game.radio.active_type() == "VHF", "numbered memory wheel selects another independent VHF radio")
	var second: Dictionary = Game.mission.air_nets[1]
	await _tune_to(float(second.frequency))
	var second_frequency := Game.radio.freq
	_check(Game.radio.contact_flight() == "fighter", "R2 can hold Magpie while R1 holds Anvil")
	await _wheel("RadioSelectWheel", -1)
	_check(Game.radio.active_radio == "R1" and is_equal_approx(Game.radio.freq, float(Game.radio.air_nets[0].frequency)), "R1 restores its own Anvil channel without retuning")
	await _wheel("TypeWheel", 1)
	_check(Game.radio.active_type() == "UHF" and Game.radio.active_radio == "R1" and is_equal_approx(float(Game.radio.sets.R2.frequency), second_frequency), "type cog programs only the currently selected memory")
	await _wheel("TypeWheel", -1)
	await _tune_to(float(Game.radio.air_nets[0].frequency))
	Game.radio.toggle_set_power("R5")
	await _wheel("RadioSelectWheel", -1)
	_check(bool(Game.radio.sets.R5.power), "selecting a radio supplies its power automatically")
	await _wheel("ModeWheel", 1)
	await _wheel("FineTuneWheel", 1)
	_check(Game.radio.active_radio == "R5" and Game.radio.active_type() == "HF" and str(Game.radio.sets.R5.mode) == "LSB" and is_equal_approx(Game.radio.freq, 5.001), "mode and1kHz fine control work on the selected HF memory")
	await _wheel("RadioSelectWheel", 1)
	await _check_memory_lamps()
	await _wheel("VolumeWheel", -1)
	_check(is_equal_approx(Game.radio.volume, 0.70), "physical volume wheel changes receiver volume")
	await _wheel("VolumeWheel", 1)

	var target_digits := "251152"
	for index in 6:
		for increment in target_digits.substr(index, 1).to_int():
			await _wheel("GridDigitWheel%d" % (index + 1), 1)
	_check(str(Game.target_order.grid) == "251-152", "six physical digit wheels enter the manual target grid")
	var digit: Label3D = _radio.readouts.digit0
	var digit_top := digit.to_global(Vector3(0, digit.font_size * digit.pixel_size, 0))
	_check(_camera.unproject_position(digit_top).distance_to(_camera.unproject_position(digit.global_position)) >= 20, "grid numerals remain large at the operator viewing distance")
	for detent in 12:
		await _wheel("HeadingCoarseWheel", 1)
	for detent in 7:
		await _wheel("HeadingFineWheel", 1)
	_check(int(Game.target_order.heading) == 127, "separate heading handwheels select a precise127degree attack")
	_check(Game.printed_card.is_empty() and not Game.card_inserted, "there is no data card attached before transmission")
	await _click("TransmitButton")
	_check(Game.radio.current_conversation().phase == Radio.Phase.SENDING, "large cabinet TRANSMIT button sends without card gating")
	_check(str(Game.radio.current_conversation().pending.get("grid", "")) == "251-152" and int(Game.radio.current_conversation().pending.get("heading", -1)) == 127, "packet snapshots the manually entered grid and exact heading")
	_check(is_equal_approx(float(Game.radio.current_conversation().pending.get("frequency", 0)), float(Game.radio.air_nets[0].frequency)), "packet snapshots the selected AIR channel")
	await _wheel("HeadingFineWheel", 1)
	await _wheel("GridDigitWheel6", 1)
	_check(int(Game.target_order.heading) == 128 and str(Game.target_order.grid) == "251-153", "operator may prepare the next manual settings")
	_check(int(Game.radio.current_conversation().pending.heading) == 127 and str(Game.radio.current_conversation().pending.grid) == "251-152", "moving physical wheels never rewrites an active packet")
	Game.radio.tick(Radio.SEND_TIME + 0.1)
	await _frames()
	await _click("RepeatButton")
	_check(Game.radio.current_conversation().phase == Radio.Phase.SENDING, "actual repeat button requests a fresh readback")
	Game.radio.tick(Radio.SEND_TIME + 0.1)
	await _frames()
	await _click("ConfirmButton")
	_check(Game.radio.current_conversation().phase == Radio.Phase.INBOUND, "actual confirm button accepts the readback")
	await _click("ClearLever")
	_check(not Game.radio.current_conversation().cleared and Game.radio.current_conversation().phase == Radio.Phase.INBOUND, "acknowledging a readback does not clear early weapons release")
	Game.radio.tick(maxf(Game.radio.current_conversation().timer - Radio.RUN_IN_TIME + 0.1, 0.1))
	await _frames()
	await _click("ClearLever")
	_check(Game.radio.current_conversation().cleared, "physical clearance lever authorizes the run-in")
	await _click("AbortLever")
	_check(Game.radio.current_conversation().is_empty(), "physical abort lever cancels the aircraft")
	await _click("ReadFrequency")
	_check(is_equal_approx(float(Game.notepad.get("frequency", 0)), float(Game.radio.air_nets[0].frequency)), "clicking the instrument readout writes frequency on the handboard")
	_check(not _radio.controls.has("CardClip") and not _radio.readouts.has("reference"), "one portable-card renderer owns paper, without a duplicate embedded reference")
	for hidden_readout: String in ["contact", "status", "desk_contact", "desk_status", "desk_channel"]:
		_check(not _radio.readouts.has(hidden_readout), "radio cabinet has no conversation or countdown display: " + hidden_readout)
	_check(str(Game.radio_log.back().text).contains("Aborting"), "pilot response is recorded in the wall log")


func _test_panel_faces() -> void:
	var marker: Node3D = _radio.controls.FineTuneWheel.hit
	_camera.global_position = marker.global_position + _radio.model.global_basis.z.normalized() * 2.8
	_camera.look_at(marker.global_position)
	var point := _camera.unproject_position(marker.global_position)
	_check(str(_radio.hit_test(_camera, point).get("id", "")) != "FineTuneWheel", "front-facing pointer cannot operate the cabinet's side-facing tuning wheel")
	_camera_owner = null
	_point("RadioSelectWheel")
	_check(_radio.controls.RadioSelectWheel.hit.global_basis.z.normalized().dot(_radio.controls.FineTuneWheel.hit.global_basis.z.normalized()) > 0.99, "memory selector and tuning controls share the actual right-hand receiver face")
	_check(not _radio.controls.RadioSelectWheel.pivot.is_ancestor_of(_radio.model.find_child("Radio1Lamp", true, false)), "front indicators remain independent of the side selector")
	_camera_owner = null


func _tune_to(frequency: float) -> void:
	var coarse_step := 0.1 if Game.radio.active_type() == "HF" else 1.0
	var coarse := int((frequency - Game.radio.freq) / coarse_step)
	for tick in absi(coarse):
		await _wheel("CoarseTuneWheel", signi(coarse))
	var fine := roundi((frequency - Game.radio.freq) / float(Game.radio.sets[Game.radio.active_radio].step))
	for tick in absi(fine):
		await _wheel("FineTuneWheel", signi(fine))


func _check_memory_lamps() -> void:
	var states: Dictionary = Game.radio.sets.duplicate(true)
	var materials: Dictionary = _radio.get("_lamp_materials")
	_check(materials.size() == 5, "five authored memory indicator lenses bind")
	for radio_id: String in Radio.RADIO_IDS:
		_check(Game.radio.active_radio == radio_id and Game.radio.sets[radio_id] == states[radio_id], "real memory wheel retains the programmed controls for " + radio_id)
		_check(str((_radio.readouts.radio as Label3D).text) == radio_id, "selected memory readout follows " + radio_id)
		for lamp_id: String in Radio.RADIO_IDS:
			_check(materials.has(lamp_id) and (materials.get(lamp_id, []) as Array).size() >= 2, "front and side indicator lenses both bind: " + lamp_id)
			for material: BaseMaterial3D in materials.get(lamp_id, []):
				_check(material.emission_enabled == (lamp_id == radio_id), "only selected radio's numbered lamp is illuminated")
		await _wheel("RadioSelectWheel", 1)
	_check(Game.radio.active_radio == "R1" and Game.radio.sets == states, "cycling all five memories does not alter their state")


func _unhandled_input(event: InputEvent) -> void:
	if _radio != null and _camera != null and event is InputEventMouse:
		var hit := _radio.hit_test(_camera, event.position, _radio.is_dragging())
		_radio.handle_pointer(event, hit)


func _point(id: String) -> Vector2:
	var owner: Node3D = _radio.controls[id].owner
	var marker: Node3D = _radio.controls[id].hit
	var normal := marker.global_basis.z.normalized()
	if owner != _camera_owner or not normal.is_equal_approx(_camera_normal):
		_camera_owner = owner
		_camera_normal = normal
		_camera.global_position = marker.global_position + normal * 2.8 + Vector3.UP * 0.35
		_camera.look_at(marker.global_position)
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


func _held_pull_regression() -> void:
	var baseline := Game.radio.freq
	await _drag("FineTuneWheel", Vector2(0, -24))
	var centre_change := Game.radio.freq - baseline
	_check(is_equal_approx(centre_change, 0.05), "pulling upward from a wheel centre advances two fine detents")
	await _wheel("FineTuneWheel", -1)
	await _wheel("FineTuneWheel", -1)
	await _drag("FineTuneWheel", Vector2(0, -24), Vector2(0.7, 0))
	_check(is_equal_approx(Game.radio.freq - baseline, centre_change), "the same upward pull on the wheel rim has the same amount and direction")
	await _wheel("FineTuneWheel", -1)
	await _wheel("FineTuneWheel", -1)
	var start := _point("FineTuneWheel")
	var over_type := _point("TypeWheel")
	_move(start)
	_button(start, MOUSE_BUTTON_LEFT, true)
	_move(over_type, MOUSE_BUTTON_MASK_LEFT)
	var detents := int(((over_type - start).x - (over_type - start).y) / 12.0)
	_check(_radio.is_dragging(), "held wheel stays captured after the pointer leaves its mesh")
	_button(over_type, MOUSE_BUTTON_LEFT, false)
	await _frames()
	_check(Game.radio.active_type() == "VHF" and Game.radio.active_radio == "R1", "pulling across another control never retargets the held wheel")
	_check(is_equal_approx(Game.radio.freq, baseline + detents * 0.025), "captured pull continues tuning the original wheel outside its geometry")
	var restore_detents := int(round((baseline - Game.radio.freq) / 0.025))
	for detent in absi(restore_detents):
		await _wheel("FineTuneWheel", signi(restore_detents))
	_check(not _radio.is_dragging() and is_equal_approx(Game.radio.freq, baseline), "release ends the held pull and fine wheel can restore its channel")


func _drag(id: String, movement: Vector2, grab_fraction: Vector2 = Vector2.ZERO) -> void:
	var point := _point(id)
	var hit := _radio.hit_test(_camera, point)
	point += grab_fraction * float(hit.get("screen_radius", 0))
	_check(str(_radio.hit_test(_camera, point).get("id", "")) == id, "chosen wheel grab point targets its physical actuator")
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
