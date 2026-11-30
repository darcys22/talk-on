class_name MechanicalRadio
extends Node3D
## The dual-watch cabinet is imported geometry. This controller owns only
## actuator input, moving-part poses, lamps and the small instrument inscriptions.

signal ptt_pressed
signal ptt_released
signal ptt_cancelled
signal error_occurred(message: String)

const RADIO_IDS := Radio.RADIO_IDS
const TYPE_IDS := Radio.TYPE_IDS
const CONTROL_DEFS := {
	"RadioSelectWheel": ["wheel", 0.11, "Program channel memory R1–R5"],
	"TypeWheel": ["wheel", 0.13, "Program radio type"],
	"CoarseTuneWheel": ["wheel", 0.23, "Program coarse frequency"],
	"FineTuneWheel": ["wheel", 0.12, "Program fine frequency"],
	"ModeWheel": ["wheel", 0.075, "Program modulation"],
	"GeneratorLever": ["lever", 0.095, "MAIN POWER — warm the station"],
	"AssignAButton": ["button", 0.075, "Load programmed memory into receiver A"],
	"AssignBButton": ["button", 0.075, "Load programmed memory into receiver B"],
	"TxSelectorLever": ["lever", 0.13, "Select A or B for transmission"],
	"VolumeWheelA": ["wheel", 0.10, "Receiver A volume"],
	"VolumeWheelB": ["wheel", 0.10, "Receiver B volume"],
	"SquelchLeverA": ["lever", 0.085, "Receiver A squelch — open or close the noise gate"],
	"SquelchLeverB": ["lever", 0.085, "Receiver B squelch — open or close the noise gate"],
	"Earpiece": ["ptt", 0.22, "Push to talk — hold while speaking", Vector2(.13, .20)],
	"TransmitterMicrophone": ["ptt", 0.22, "Push to talk — hold while speaking", Vector2(.16, .21)],
	"TransmitButton": ["ptt", 0.22, "Push to talk — hold while speaking", Vector2(.17, .125)],
}

var model: Node3D
var controls: Dictionary = {}
var binding_errors: PackedStringArray = []
var readouts: Dictionary = {}
var microphone_level := 0.0
var ptt_active := false

var _rest: Dictionary = {}
var _wheel_angles: Dictionary = {}
var _pose_angles: Dictionary = {}
var _pulse: Dictionary = {}
var _needles: Dictionary = {}
var _drag_control := ""
var _drag_remainder := 0.0
var _drag_distance := 0.0
var _lamp_materials: Dictionary = {}
var _load_pulse := {"A": 0.0, "B": 0.0}
var _load_memory := {"A": "", "B": ""}


func setup(authored_model: Node3D) -> void:
	model = authored_model
	controls.clear()
	binding_errors.clear()
	for id: String in CONTROL_DEFS:
		_bind_control(id, CONTROL_DEFS[id])
	_bind_lamps()
	_bind_memory_notes()
	for id: String in ["SignalNeedle", "MicrophoneNeedle"]:
		var needle := model.find_child(id, true, false) as Node3D
		if needle == null:
			binding_errors.append("Missing authored radio needle: " + id)
		else:
			_needles[id] = needle
			_rest[id] = needle.transform
	_add_readout("frequency", "FrequencyReadoutAnchor", 64, 0.0010, 950)
	_add_readout("fine", "FineTuneWheelReadout", 30, 0.00085, 470)
	_add_readout("type", "TypeWheelReadout", 42, 0.00090, 560)
	_add_readout("radio", "RadioSelectWheelReadout", 42, 0.00090, 300)
	_add_readout("generator", "GeneratorLeverReadout", 30, 0.00080, 650)
	_add_readout("mode", "ModeWheelReadout", 30, 0.00080, 450)
	_add_readout("tx", "TxSelectorReadout", 48, 0.00095, 550)
	for slot: String in ["A", "B"]:
		_add_readout("receiver" + slot, "Receiver%sReadout" % slot, 42, 0.0010, 800)
		_add_readout("frequency" + slot, "Receiver%sFrequencyReadout" % slot, 72, 0.0010, 950)
		_add_readout("volume" + slot, "VolumeWheel%sReadout" % slot, 28, 0.00085, 350)
		_add_readout("squelch" + slot, "SquelchLever%sReadout" % slot, 28, 0.00085, 350)
	_refresh_readouts()
	_update_poses(1.0)


func _bind_lamps() -> void:
	_lamp_materials.clear()
	var names := {"A": "ARxLamp", "B": "BRxLamp", "TX": "TxLamp", "SIGNAL": "SignalLens", "LOADA": "AssignALamp", "LOADB": "AssignBLamp"}
	for index in RADIO_IDS.size():
		names[RADIO_IDS[index]] = "SideRadio%dLamp" % (index + 1)
	for key: String in names:
		var lamp := model.find_child(str(names[key]), true, false) as Node3D
		if lamp == null:
			binding_errors.append("Missing authored radio indicator: " + str(names[key]))
			continue
		var materials: Array[BaseMaterial3D] = []
		var meshes: Array[Node] = lamp.find_children("*", "MeshInstance3D", true, false)
		if lamp is MeshInstance3D: meshes.push_front(lamp)
		for mesh: MeshInstance3D in meshes:
			for surface in mesh.mesh.get_surface_count():
				var source := mesh.get_active_material(surface) as BaseMaterial3D
				if source == null: continue
				var material := source.duplicate() as BaseMaterial3D
				mesh.set_surface_override_material(surface, material)
				materials.append(material)
		_lamp_materials[key] = materials


func _bind_memory_notes() -> void:
	for index in RADIO_IDS.size():
		var name := "SideRadio%dNoteHit" % (index + 1)
		var marker := model.find_child(name, true, false) as Node3D
		if marker == null:
			binding_errors.append("Missing authored preset label: " + name)
			continue
		controls["Note" + RADIO_IDS[index]] = {"pivot": marker, "hit": marker,
			"owner": model, "kind": "preset", "radio_id": RADIO_IDS[index],
			"radius": 0.065, "rect": Vector2(0.065, 0.075),
			"prompt": "Write %s saved channel on handboard" % RADIO_IDS[index]}


func _bind_control(id: String, definition: Array) -> void:
	var pivot := model.find_child(id, true, false) as Node3D
	var marker := model.find_child(id + "Hit", true, false) as Node3D
	if pivot == null or marker == null:
		binding_errors.append("Missing authored radio actuator/anchor: " + id)
		return
	controls[id] = {"pivot": pivot, "hit": marker, "owner": model,
		"kind": definition[0], "radius": float(definition[1]), "prompt": str(definition[2])}
	if definition.size() > 3: controls[id].rect = definition[3]
	_rest[id] = pivot.transform
	_wheel_angles[id] = 0.0
	_pose_angles[id] = 0.0


func _add_readout(key: String, anchor_name: String, font_size: int, pixel_size: float, width: float) -> void:
	var anchor := model.find_child(anchor_name, true, false) as Node3D
	if anchor == null:
		binding_errors.append("Missing authored radio readout: " + anchor_name)
		return
	var label := Label3D.new()
	label.name = "Live" + key.capitalize()
	label.font = StationView.display_font()
	label.font_size = font_size
	label.pixel_size = pixel_size
	label.width = width
	label.outline_size = 0
	label.modulate = Color("ead5a1")
	label.shaded = false
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	anchor.add_child(label)
	readouts[key] = label


func hit_test(camera: Camera3D, pointer: Vector2, allow_outside: bool = false) -> Dictionary:
	if model == null: return {}
	var origin := camera.project_ray_origin(pointer)
	var direction := camera.project_ray_normal(pointer).normalized()
	var best: Dictionary = {}
	for id: String in controls:
		if allow_outside and _drag_control != "" and id != _drag_control: continue
		var control: Dictionary = controls[id]
		var owner: Node3D = control.owner
		if not owner.is_visible_in_tree(): continue
		var scale := owner.global_basis.get_scale().abs()
		var maximum_scale := maxf(scale.x, maxf(scale.y, scale.z))
		var marker: Node3D = control.hit
		if direction.dot(marker.global_basis.z.normalized()) >= -0.001: continue
		var center := marker.global_position
		var to_center := center - origin
		var depth := to_center.dot(direction)
		if depth <= 0: continue
		var radius := float(control.radius) * maximum_scale
		var hit := to_center.length_squared() - depth * depth <= radius * radius
		if control.has("rect"):
			var local_origin := marker.global_transform.affine_inverse() * origin
			var local_direction := marker.global_transform.basis.inverse() * direction
			if absf(local_direction.z) > 0.0001:
				var plane_point := local_origin + local_direction * (-local_origin.z / local_direction.z)
				var half: Vector2 = control.rect
				hit = absf(plane_point.x) <= half.x and absf(plane_point.y) <= half.y
		if not hit and not (allow_outside and id == _drag_control): continue
		if best.is_empty() or depth < float(best.distance):
			var screen_center := camera.unproject_position(center)
			var screen_edge := camera.unproject_position(center + camera.global_basis.x.normalized() * radius)
			var hint := str(control.prompt)
			if str(control.kind) == "wheel": hint += " — hold left mouse and pull; scroll to trim"
			best = {"id": id, "position": center, "distance": depth, "prompt": hint,
				"screen_position": screen_center, "screen_radius": maxf(screen_edge.distance_to(screen_center), 8)}
	return best


func handle_pointer(event: InputEvent, hit: Dictionary) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_LEFT:
			if not button.pressed:
				if _drag_control != "" and str(controls[_drag_control].kind) == "wheel" and _drag_distance < 3:
					_step(_drag_control, 1)
				if _drag_control != "" and str(controls[_drag_control].kind) == "ptt":
					ptt_active = false
					ptt_released.emit()
				_drag_control = ""
				return
			var id := str(hit.get("id", ""))
			if not controls.has(id): return
			var kind := str(controls[id].kind)
			if kind == "preset":
				Game.note_radio_memory(str(controls[id].radio_id))
				_sound("paper")
				return
			_drag_control = id
			_drag_distance = 0
			_drag_remainder = 0
			if kind == "ptt":
				ptt_active = true
				ptt_pressed.emit()
			elif kind != "wheel":
				_activate(id)
				_pulse[id] = 0.16
				_update_poses(1.0)
		elif button.pressed and button.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var id := str(hit.get("id", ""))
			if controls.has(id) and str(controls[id].kind) == "wheel":
				_step(id, 1 if button.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
	elif event is InputEventMouseMotion and _drag_control != "":
		_drag_distance += event.relative.length()
		if str(controls[_drag_control].kind) != "wheel": return
		var pixels := 28.0 if _drag_control in ["TypeWheel", "RadioSelectWheel"] else 12.0
		_drag_remainder += (event.relative.x - event.relative.y) / pixels
		var detents := int(_drag_remainder)
		if detents != 0:
			_step(_drag_control, detents)
			_drag_remainder -= detents
	_refresh_readouts()


func is_dragging() -> bool:
	return _drag_control != ""


func cancel_drag() -> void:
	if _drag_control != "" and str(controls[_drag_control].kind) == "ptt":
		ptt_active = false
		ptt_cancelled.emit()
	_drag_control = ""
	_drag_remainder = 0
	_drag_distance = 0


func control_position(id: String) -> Vector3:
	return (controls[id].hit as Node3D).global_position if controls.has(id) else Vector3.ZERO


func set_receive_activity(slot: String, active: bool) -> void:
	Game.radio.set_receiver_rx(slot, active)


func _definition() -> Dictionary:
	return Game.radio.presets[Game.radio.program_memory]


func _step(id: String, detents: int) -> void:
	if detents == 0: return
	var radio: Radio = Game.radio
	var definition := _definition()
	match id:
		"RadioSelectWheel": radio.select_memory(RADIO_IDS[posmod(RADIO_IDS.find(radio.program_memory) + detents, RADIO_IDS.size())])
		"TypeWheel": radio.set_type(TYPE_IDS[posmod(TYPE_IDS.find(str(definition.type)) + detents, TYPE_IDS.size())])
		"CoarseTuneWheel": radio.tune(detents * (0.1 if str(definition.type) == "HF" else 1.0))
		"FineTuneWheel": radio.tune(detents * float(definition.step))
		"ModeWheel":
			var modes: Array = definition.modes
			radio.set_mode(str(modes[posmod(modes.find(str(definition.mode)) + detents, modes.size())]))
		_:
			var slot := id.right(1)
			if id.begins_with("VolumeWheel"):
				radio.set_volume(float(radio.receivers[slot].volume) + detents * 0.05, slot)
	_wheel_angles[id] = float(_wheel_angles.get(id, 0)) - detents * TAU / 30.0
	_sound("click")
	_refresh_readouts()


func _activate(id: String) -> void:
	match id:
		"GeneratorLever": Game.radio.toggle_generator()
		"TxSelectorLever": Game.radio.switch_tx()
		"SquelchLeverA", "SquelchLeverB": Game.radio.toggle_squelch(id.right(1))
		"AssignAButton", "AssignBButton":
			var slot := id.substr(6, 1)
			if Game.radio.assign_receiver(slot, Game.radio.program_memory):
				_load_pulse[slot] = .65
				_load_memory[slot] = Game.radio.program_memory
			else:
				error_occurred.emit("Release push to talk before reloading receiver %s." % slot)
	_sound("click")
	_refresh_readouts()


func _sound(method: String) -> void:
	var sound := get_node_or_null("/root/Sound")
	if sound != null and sound.has_method(method): sound.call(method)


func _process(delta: float) -> void:
	if model == null: return
	for id: String in _pulse: _pulse[id] = maxf(float(_pulse[id]) - delta, 0)
	for slot: String in _load_pulse: _load_pulse[slot] = maxf(float(_load_pulse[slot]) - delta, 0)
	_refresh_readouts()
	_update_poses(delta)


func _update_poses(delta: float) -> void:
	var radio: Radio = Game.radio
	var definition := _definition()
	for id: String in controls:
		if not _rest.has(id): continue
		var pivot: Node3D = controls[id].pivot
		var target := float(_wheel_angles.get(id, 0))
		var axis := Vector3.BACK
		var pressed := float(_pulse.get(id, 0)) > 0
		match id:
			"RadioSelectWheel": target = -RADIO_IDS.find(radio.program_memory) * TAU / 5.0
			"TypeWheel": target = -TYPE_IDS.find(str(definition.type)) * TAU / 4.0
			"ModeWheel": target = -(definition.modes as Array).find(str(definition.mode)) * TAU / float((definition.modes as Array).size())
			"TxSelectorLever": target = -0.65 if radio.tx_slot == "A" else 0.65
			"GeneratorLever": target = -0.55 if radio.generator_on else 0.55
			_:
				var slot := id.right(1)
				if id.begins_with("VolumeWheel"): target = lerpf(2.3, -2.3, float(radio.receivers[slot].volume))
				elif id.begins_with("SquelchLever"): target = -0.55 if bool(radio.receivers[slot].squelch) else 0.55
		if str(controls[id].kind) == "lever": axis = Vector3.RIGHT
		_pose_angles[id] = lerp_angle(float(_pose_angles.get(id, 0)), target, minf(delta * 22, 1))
		pivot.transform = _rest[id]
		pivot.rotate_object_local(axis, float(_pose_angles[id]))
		if (str(controls[id].kind) == "button" and pressed) or (id == "TransmitButton" and ptt_active):
			pivot.translate_object_local(Vector3(0, 0, -0.014))
		elif id == "Earpiece" and ptt_active and _drag_control == id:
			pivot.translate_object_local(Vector3(0, 0.04, 0))
	for id: String in _needles:
		var value := clampf(microphone_level, 0, 1) if id == "MicrophoneNeedle" else radio.signal_strength_for_preset(radio.program_memory)
		var needle: Node3D = _needles[id]
		needle.transform = _rest[id]
		needle.rotate_object_local(Vector3.BACK, deg_to_rad(110 - value * 220))


func _text(key: String, value: String) -> void:
	if readouts.has(key): (readouts[key] as Label3D).text = value


func _light(key: String, lit: bool, color: Color, strength: float = 1.5) -> void:
	for material: BaseMaterial3D in _lamp_materials.get(key, []):
		material.emission_enabled = lit
		material.emission = color
		material.emission_energy_multiplier = strength if lit else 0.0
		material.albedo_color = color if lit else color.darkened(0.72)


func is_programmed_memory_loaded(slot: String) -> bool:
	return Game.radio.receivers.has(slot) and str(Game.radio.receivers[slot].preset) == Game.radio.program_memory


func _refresh_readouts() -> void:
	var radio: Radio = Game.radio
	var definition := _definition()
	_text("frequency", "%07.3f MHz" % float(definition.frequency))
	_text("fine", "%.0f kHz" % (float(definition.step) * 1000))
	_text("type", "%s / %s" % [definition.type, definition.mode])
	_text("radio", radio.program_memory)
	_text("generator", "POWER OFF" if not radio.generator_on else ("READY" if radio.is_ready() else "WARM %02d%%" % int(radio.warm * 100)))
	_text("mode", str(definition.mode))
	_text("tx", "TX " + radio.tx_slot)
	for id: String in RADIO_IDS:
		_light(id, radio.generator_on and radio.program_memory == id, Color("68a968"))
	for slot: String in ["A", "B"]:
		var receiver: Dictionary = radio.receivers[slot]
		var preset: Dictionary = radio.presets[str(receiver.preset)]
		_text("receiver" + slot, "%s / %s / %s" % [slot, receiver.preset, preset.type])
		_text("frequency" + slot, "%07.3f" % float(preset.frequency))
		_text("volume" + slot, "%d%%" % roundi(float(receiver.volume) * 100))
		_text("squelch" + slot, "CLOSED" if bool(receiver.squelch) else "OPEN")
		_light(slot, radio.generator_on and bool(receiver.rx) and radio.transmitting_slot() != slot, Color("68a968"))
		var pulse := float(_load_pulse[slot]) / .65 if str(_load_memory[slot]) == radio.program_memory else 0.0
		_light("LOAD" + slot, is_programmed_memory_loaded(slot), Color("68a968").lerp(Color("42be55"), pulse), lerpf(1.1, 2.8, pulse))
	_light("TX", radio.generator_on and radio.is_transmitting(), Color("da643b"))
	_light("SIGNAL", radio.generator_on and radio.signal_strength_for_preset(radio.program_memory) >= Radio.MIN_SIGNAL, Color("68a968"))
