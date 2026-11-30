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
	var display := Vector2i(960,600) if "--small" in OS.get_cmdline_user_args() else Vector2i(1440,900)
	get_window().size = display
	get_window().content_scale_size = display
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
	if not _check(_radio.binding_errors.is_empty(), "all finished authored radio pivots bind: " + str(_radio.binding_errors)): return
	for id: String in ["CoarseTuneWheel", "FineTuneWheel", "VolumeWheelA", "VolumeWheelB", "SquelchLeverA", "SquelchLeverB", "TxSelectorLever", "Earpiece", "TransmitterMicrophone"]:
		_check(ImportedAssets.first_mesh(model.find_child(id, true, false)) != null, id + " contains independent imported geometry")
	for obsolete: String in ["GridDigitWheel1", "HeadingCoarseWheel", "HeadingFineWheel", "ConfirmButton", "RepeatButton", "ClearLever", "AbortLever", "Radio1Lamp", "SetPowerLever", "ReadFrequency", "Handset"]:
		_check(not _radio.controls.has(obsolete) and model.find_child(obsolete, true, false) == null, "obsolete fire-control actuator is removed: " + obsolete)
	for binary: String in ["TxSelectorLever", "SquelchLeverA", "SquelchLeverB"]:
		_check(str(_radio.controls[binary].kind) == "lever", "binary radio selection is an actual lever: " + binary)
	for obsolete: String in ["TxSelectorWheel", "SquelchWheelA", "SquelchWheelB"]:
		_check(model.find_child(obsolete, true, false) == null, "binary-control knob is absent: " + obsolete)
	var manual := ImportedAssets.make("radio_manual")
	add_child(manual)
	for side: String in ["Left", "Right"]:
		var page := manual.find_child("Manual%sPage" % side, true, false) as Node3D
		var paper := manual.find_child("Manual%sPaper" % side, true, false) as MeshInstance3D
		_check(page != null and paper != null, "authored manual retains independent page anchor and paper: " + side)
		if page != null:
			_check(is_equal_approx(page.position.x, -.106 if side == "Left" else .106) and is_equal_approx(page.position.z, .014), "manual print anchor matches its finished page: " + side)
		if paper != null:
			_check(not (paper.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV] as PackedVector2Array).is_empty(), "manual paper has full editable print UVs: " + side)
	_check(manual.find_child("ManualGripAnchor", true, false) != null, "finished held manual retains its supporting-hand anchor")
	manual.queue_free()
	_check(_radio.get_child_count() == 0, "controller creates no runtime substitute geometry or Control overlays")
	_camera = Camera3D.new()
	_camera.near = 0.05
	_camera.fov = 50
	add_child(_camera)
	_camera.make_current()
	await _frames()
	await _test_load_feedback()
	_test_panel_faces()
	var cancel_point := _point("FineTuneWheel")
	_move(cancel_point)
	_button(cancel_point, MOUSE_BUTTON_LEFT, true)
	_check(_radio.is_dragging(), "pressing a handwheel begins a captured drag")
	_radio.cancel_drag()
	_button(cancel_point, MOUSE_BUTTON_LEFT, false)
	_check(not _radio.is_dragging() and is_equal_approx(float(Game.radio.presets.R1.frequency), 124.0), "cancelled wheel cannot tune on a later release")
	var power: Node3D = _radio.controls.GeneratorLever.pivot
	var power_pose := power.transform
	await _click("GeneratorLever")
	_check(Game.radio.generator_on and not power.transform.is_equal_approx(power_pose), "single MAIN POWER lever moves and starts the station")
	Game.radio.tick(Radio.WARM_TIME + 0.1)
	var coarse: Node3D = _radio.controls.CoarseTuneWheel.pivot
	var coarse_pose := coarse.transform
	await _wheel("CoarseTuneWheel", 1)
	_check(is_equal_approx(float(Game.radio.presets.R1.frequency), 125.0) and not coarse.transform.is_equal_approx(coarse_pose), "coarse wheel rotates and advances one MHz")
	await _wheel("CoarseTuneWheel", -1)
	var fine: Node3D = _radio.controls.FineTuneWheel.pivot
	var fine_pose := fine.transform
	await _wheel("FineTuneWheel", 1)
	_check(is_equal_approx(float(Game.radio.presets.R1.frequency), 124.025) and not fine.transform.is_equal_approx(fine_pose), "fine wheel rotates independently at25kHz")
	await _tune_to(float(Game.radio.air_nets[0].frequency))
	await _click("AssignAButton")
	_check(Game.radio.receivers.A.preset == "R1", "physical LOAD A assigns the programmed memory")
	_check(str((_radio.readouts.frequency as Label3D).text).contains("%.3f" % float(Game.radio.air_nets[0].frequency)), "program frequency window follows the tuned memory")
	var anvil := float(Game.radio.presets.R1.frequency)
	await _wheel("RadioSelectWheel", 1)
	await _tune_to(float(Game.radio.air_nets[1].frequency))
	await _click("AssignBButton")
	_check(Game.radio.receivers.B.preset == "R2" and is_equal_approx(float(Game.radio.presets.R1.frequency), anvil), "B loads a different aircraft without retuning A")
	var magpie := float(Game.radio.presets.R2.frequency)
	await _wheel("RadioSelectWheel", 1)
	_check(Game.radio.program_memory == "R3" and Game.radio.tx_slot == "A", "side programming selector never changes transmit selection")
	await _wheel("TypeWheel", -1)
	await _tune_to(124.35)
	await _held_pull_regression()
	_check(is_equal_approx(float(Game.radio.presets.R1.frequency), anvil) and is_equal_approx(float(Game.radio.presets.R2.frequency), magpie), "editing an unassigned memory leaves both monitored aircraft alone")
	_check(str((_radio.readouts.frequencyA as Label3D).text).contains("%.3f" % anvil) and str((_radio.readouts.frequencyB as Label3D).text).contains("%.3f" % magpie), "front windows show A/B assignments instead of the programming memory")
	await _click("TxSelectorLever")
	_check(Game.radio.tx_slot == "B" and Game.radio.program_memory == "R3", "front A/B selector changes TX independently")
	await _wheel("VolumeWheelA", -1)
	_check(is_equal_approx(float(Game.radio.receivers.A.volume), .70) and is_equal_approx(float(Game.radio.receivers.B.volume), .75), "front volume knobs independently control A and B")
	await _wheel("SquelchLeverB", -1)
	_check(bool(Game.radio.receivers.B.squelch), "scrolling cannot spin a binary squelch lever")
	await _click("SquelchLeverB")
	_check(not bool(Game.radio.receivers.B.squelch) and bool(Game.radio.receivers.A.squelch), "front squelch independently opens receiver B")
	await _click("SquelchLeverB")
	_check(bool(Game.radio.receivers.B.squelch), "toggling the physical squelch lever closes its noise gate")
	_radio.set_receive_activity("A", true)
	_radio.set_receive_activity("B", true)
	await _frames()
	for key: String in ["A", "B"]:
		for material: BaseMaterial3D in _radio.get("_lamp_materials")[key]:
			_check(material.emission_enabled, "both receiver lamps can illuminate together: " + key)
	_radio.ptt_active = true
	await _frames()
	for material: BaseMaterial3D in _radio.get("_lamp_materials")["TX"]:
		_check(not material.emission_enabled, "physical depression alone cannot falsely indicate live transmission")
	var context := Game.radio.begin_transmission("mechanical-tx-lamp")
	_check(not context.is_empty(), "tuned B channel accepts a real domain PTT context")
	await _frames()
	for material: BaseMaterial3D in _radio.get("_lamp_materials")["TX"]:
		_check(material.emission_enabled, "TX lamp follows an accepted held transmission")
	for material: BaseMaterial3D in _radio.get("_lamp_materials")["B"]:
		_check(not material.emission_enabled, "transmitting receiver's RX lamp is suppressed")
	for material: BaseMaterial3D in _radio.get("_lamp_materials")["A"]:
		_check(material.emission_enabled, "other receiver remains monitored during transmission")
	Game.radio.cancel_transmission(context)
	_radio.ptt_active = false
	await _click("NoteR1")
	_check(Game.notepad.has("radio_memory_R1"), "clicking the actual side R-label retains the reference-note workflow")
	await _test_push_to_talk()
	var needle := model.find_child("MicrophoneNeedle", true, false) as Node3D
	var resting := needle.transform
	_radio.microphone_level = .8
	await _frames()
	_check(not needle.transform.is_equal_approx(resting), "real microphone needle responds to capture level")
	for hidden: String in ["status", "contact", "heading", "digit0", "reference"]:
		_check(not _radio.readouts.has(hidden), "cabinet has no pilot text or obsolete manual-order readout: " + hidden)


func _test_panel_faces() -> void:
	var marker: Node3D = _radio.controls.FineTuneWheel.hit
	_camera.global_position = marker.global_position + _radio.model.global_basis.z.normalized() * 2.8
	_camera.look_at(marker.global_position)
	_check(str(_radio.hit_test(_camera, _camera.unproject_position(marker.global_position)).get("id", "")) != "FineTuneWheel", "front-facing ray cannot operate perpendicular side tuning")
	_point("RadioSelectWheel")
	_check(_radio.controls.RadioSelectWheel.hit.global_basis.z.normalized().dot(marker.global_basis.z.normalized()) > .99, "memory programming and tuning occupy the real side face")
	_check(absf(_radio.controls.VolumeWheelA.hit.global_basis.z.normalized().dot(marker.global_basis.z.normalized())) < .01, "volume has physically moved to the front")
	_camera_owner = null


func _tune_to(frequency: float) -> void:
	var definition: Dictionary = Game.radio.presets[Game.radio.program_memory]
	var coarse_step := .1 if definition.type == "HF" else 1.0
	var coarse := int((frequency - float(definition.frequency)) / coarse_step)
	for tick in absi(coarse): await _wheel("CoarseTuneWheel", signi(coarse))
	var fine := roundi((frequency - float(definition.frequency)) / float(definition.step))
	for tick in absi(fine): await _wheel("FineTuneWheel", signi(fine))


func _test_push_to_talk() -> void:
	var events := {"down": 0, "up": 0, "cancel": 0}
	_radio.ptt_pressed.connect(func(): events.down += 1)
	_radio.ptt_released.connect(func(): events.up += 1)
	_radio.ptt_cancelled.connect(func(): events.cancel += 1)
	var point := _point("TransmitButton")
	var pivot: Node3D = _radio.controls.TransmitButton.pivot
	var rest := pivot.transform
	_move(point)
	_button(point, MOUSE_BUTTON_LEFT, true)
	await _frames()
	_check(_radio.ptt_active and _radio.is_dragging() and events.down == 1, "PTT press captures and signals one recording start")
	_check(not pivot.transform.is_equal_approx(rest), "held push-to-talk visibly depresses its authored button")
	var outside := point + Vector2(250, -180)
	_move(outside, MOUSE_BUTTON_MASK_LEFT)
	_button(outside, MOUSE_BUTTON_LEFT, false)
	await _frames()
	_check(not _radio.ptt_active and not _radio.is_dragging() and events.up == 1, "releasing outside the button completes the same recording once")
	point = _point("Earpiece")
	_move(point)
	_button(point, MOUSE_BUTTON_LEFT, true)
	_radio.cancel_drag()
	_button(point, MOUSE_BUTTON_LEFT, false)
	_check(events.down == 2 and events.cancel == 1 and events.up == 1, "cancelled earpiece capture never commits partial audio on a later mouse-up")
	for id: String in ["Earpiece", "TransmitterMicrophone", "TransmitButton"]:
		var reach := .15 if id == "TransmitButton" else .09
		for offset: Vector2 in [Vector2(-reach,0),Vector2(reach,0),Vector2(0,-.08),Vector2(0,.08)]:
			_point(id)
			var marker: Node3D = _radio.controls[id].hit
			point = _camera.unproject_position(marker.to_global(Vector3(offset.x,offset.y,0)))
			var hit := _radio.hit_test(_camera, point)
			_check(str(hit.get("id", "")) == id, "visible %s rim/body can be held off-centre at %s" % [id,offset])
			var before := int(events.down)
			_button(point, MOUSE_BUTTON_LEFT, true)
			await _frames()
			_button(point+Vector2(260,-140), MOUSE_BUTTON_LEFT, false)
			await _frames()
			_check(events.down == before+1 and events.up == events.down-events.cancel and not _radio.is_dragging(), "every visible %s region preserves one held push-to-talk through an outside release" % id)
	var grip := _radio.model.find_child("EarpieceGripHit", true, false) as Node3D
	_check(grip != null, "the authored earpiece retains a reachable turned grip")
	if grip != null:
		_point("Earpiece")
		point = _camera.unproject_position(grip.global_position)
		_check(str(_radio.hit_test(_camera,point).get("id","")) == "Earpiece", "the upper grip works as well as the bell lip")
	_check(Game.radio.active_conversations().is_empty(), "holding a microphone actuator never invents a target order")


func _test_load_feedback() -> void:
	var radio: Radio = Game.radio
	var tx := radio.tx_slot
	radio.assign_receiver("A","R1")
	radio.assign_receiver("B","R5")
	radio.select_memory("R1")
	await _frames()
	_check(_radio.is_programmed_memory_loaded("A") and not _radio.is_programmed_memory_loaded("B"), "assignment queries compare exact stored memory identities")
	_check(not _radio.is_programmed_memory_loaded("Z"), "an invalid receiver has no assignment indicator")
	_assert_load_lamps(false,false,"power-off assignment lenses stay neutral dark")
	radio.toggle_generator()
	await _frames()
	_assert_load_lamps(true,false,"assignment does not depend on receiver warm-up")
	var air: Dictionary = radio.air_nets[0]
	for memory: String in ["R1","R2"]:
		radio.set_type(str(air.set_id),memory)
		radio.set_mode(str(air.mode),memory)
		radio.set_frequency(float(air.frequency),memory)
	radio.select_memory("R2")
	radio.tick(Radio.WARM_TIME+.1)
	await _frames()
	_check(radio.signal_strength_for_preset("R2") >= Radio.MIN_SIGNAL,"the unassigned program memory has a real available RF signal")
	_assert_load_lamps(false,false,"an identical frequency and strong signal cannot impersonate the loaded R1 memory")
	_radio.set_receive_activity("B",true)
	await _click("AssignBButton")
	_check(not bool(radio.receivers.B.rx),"loading a different memory clears the old receiver activity")
	_assert_load_lamps(false,true,"LOAD B lights only the receiver actually assigned to R2")
	_radio.set_receive_activity("B",true)
	await _click("AssignBButton")
	_check(bool(radio.receivers.B.rx),"reloading an identical memory preserves current reception")
	_assert_load_lamps(false,true,"repeated LOAD presses never add a success flash")
	_radio._process(.8)
	_assert_load_lamps(false,true,"steady assignment brightness does not decay after a press")
	radio.select_memory("R3")
	await _frames()
	_assert_load_lamps(false,false,"selecting another program memory immediately removes both assignment lights")
	radio.select_memory("R2")
	radio.tune(1.0)
	await _frames()
	_assert_load_lamps(false,true,"retuning a stored preset keeps its exact memory assignment")
	radio.set_type("HF","R2")
	await _frames()
	_check(radio.signal_strength_for_preset("R2") < Radio.MIN_SIGNAL,"the assigned HF preset has no matching VHF aircraft signal")
	_assert_load_lamps(false,true,"loss of RF signal cannot remove a real stored memory assignment")
	radio.set_type(str(air.set_id),"R2")
	radio.set_mode(str(air.mode),"R2")
	radio.set_frequency(float(air.frequency),"R2")
	radio.select_memory("R1")
	await _frames()
	_assert_load_lamps(true,false,"same-frequency receiver aliases stay distinct when returning to R1")
	_check(radio.tx_slot == tx,"assignment queries and lamps never change the transmit receiver")
	TestSession.start(0)
	await _frames()


func _assert_load_lamps(a: bool,b: bool,description: String) -> void:
	var lamps: Dictionary = _radio.get("_lamp_materials")
	for slot: String in ["A","B"]:
		var lit := a if slot == "A" else b
		var materials: Array = lamps.get("LOAD"+slot,[])
		_check(not materials.is_empty(),"receiver "+slot+" has an authored assignment lens")
		for material: BaseMaterial3D in materials:
			_check(material.emission_enabled == lit,description+": "+slot)
			if lit:
				_check(is_equal_approx(material.emission_energy_multiplier,1.1),"LOAD "+slot+" uses one steady assignment level")
			else:
				_check(is_zero_approx(material.emission_energy_multiplier) and is_equal_approx(material.albedo_color.r,material.albedo_color.g) and is_equal_approx(material.albedo_color.g,material.albedo_color.b),"unassigned LOAD "+slot+" has neutral unlit glass rather than a green success tint")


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
	var definition: Dictionary = Game.radio.presets[Game.radio.program_memory]
	var baseline := float(definition.frequency)
	await _drag("FineTuneWheel", Vector2(0, -24))
	var centre_change := float(definition.frequency) - baseline
	_check(is_equal_approx(centre_change, 0.05), "pulling upward from a wheel centre advances two fine detents")
	await _wheel("FineTuneWheel", -1)
	await _wheel("FineTuneWheel", -1)
	await _drag("FineTuneWheel", Vector2(0, -24), Vector2(0.7, 0))
	_check(is_equal_approx(float(definition.frequency) - baseline, centre_change), "the same upward pull on the wheel rim has the same amount and direction")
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
	_check(definition.type == "VHF" and Game.radio.program_memory == "R3", "pulling across another control never retargets the held wheel")
	_check(is_equal_approx(float(definition.frequency), baseline + detents * 0.025), "captured pull continues tuning the original wheel outside its geometry")
	var restore_detents := int(round((baseline - float(definition.frequency)) / 0.025))
	for detent in absi(restore_detents):
		await _wheel("FineTuneWheel", signi(restore_detents))
	_check(not _radio.is_dragging() and is_equal_approx(float(definition.frequency), baseline), "release ends the held pull and fine wheel can restore its channel")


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
