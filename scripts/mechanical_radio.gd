class_name MechanicalRadio
extends Node3D
## Binds the authored radio's moving parts. All controls are real glTF geometry;
## only the small instrument inscriptions are generated as Label3D text.

const RADIO_IDS := Radio.RADIO_IDS
const TYPE_IDS := Radio.TYPE_IDS
const CONTROL_DEFS := {
	"RadioSelectWheel": ["wheel", 0.11, "Select programmed radio R1–R5"],
	"TypeWheel": ["wheel", 0.13, "Turn receiver type"],
	"CoarseTuneWheel": ["wheel", 0.23, "Turn coarse frequency wheel"],
	"FineTuneWheel": ["wheel", 0.12, "Turn fine frequency wheel"],
	"GeneratorLever": ["lever", 0.085, "MAIN POWER — power the station and warm its valves"],
	"VolumeWheel": ["wheel", 0.075, "Receiver volume — turn above zero to hear pilots"],
	"ModeWheel": ["wheel", 0.075, "Turn modulation wheel"],
	"HeadingCoarseWheel": ["wheel", 0.145, "Attack heading — coarse 10 degree steps"],
	"HeadingFineWheel": ["wheel", 0.105, "Attack heading — fine 1 degree steps"],
	"Handset": ["button", 0.14, "TRANSMIT — send the entered grid and attack heading"],
	"TransmitButton": ["button", 0.115, "TRANSMIT — send the entered grid and attack heading"],
	"ConfirmButton": ["button", 0.10, "READBACK CORRECT — acknowledge matching instructions; weapons are not yet cleared"],
	"RepeatButton": ["button", 0.10, "SAY AGAIN — request another pilot readback"],
	"ClearLever": ["lever", 0.10, "CLEARED HOT — authorize weapons release during this run-in"],
	"AbortLever": ["lever", 0.10, "ABORT — stop the attack before weapons release"],
}
const OPTIONAL_CONTROLS := {
	"SquelchLever": ["lever", 0.055, "Squelch — suppress background hiss, or open to hear it"],
}

var model: Node3D
var controls: Dictionary = {}
var binding_errors: PackedStringArray = []
var readouts: Dictionary = {}

var _rest: Dictionary = {}
var _wheel_angles: Dictionary = {}
var _pose_angles: Dictionary = {}
var _pulse: Dictionary = {}
var _needle: Node3D
var _drag_control := ""
var _drag_remainder := 0.0
var _drag_distance := 0.0
var _lamp_materials: Dictionary = {}


func setup(authored_model: Node3D) -> void:
	model = authored_model
	controls.clear()
	binding_errors.clear()
	for id: String in CONTROL_DEFS:
		_bind_control(id, CONTROL_DEFS[id], true)
	for id: String in OPTIONAL_CONTROLS:
		_bind_control(id, OPTIONAL_CONTROLS[id], false)
	for index in 6:
		_bind_control("GridDigitWheel%d" % (index + 1), ["wheel", 0.09, "Target grid — turn digit %d" % (index + 1)], true)
	_bind_lamps()
	_bind_memory_notes()
	_needle = model.find_child("SignalNeedle", true, false) as Node3D
	if _needle != null:
		_rest["SignalNeedle"] = _needle.transform
	_add_readout("frequency", ["FrequencyReadoutAnchor", "CoarseTuneWheelReadout"], 64, 0.0010, 950)
	_add_readout("fine", ["FineTuneWheelReadout"], 30, 0.00085, 470)
	_add_readout("type", ["TypeWheelReadout"], 42, 0.00090, 560)
	_add_readout("radio", ["RadioSelectWheelReadout"], 42, 0.00090, 300)
	_add_readout("generator", ["GeneratorLeverReadout"], 30, 0.00080, 650)
	_add_readout("volume", ["VolumeWheelReadout"], 30, 0.00080, 450)
	_add_readout("mode", ["ModeWheelReadout"], 30, 0.00080, 450)
	_add_readout("heading", ["HeadingReadoutAnchor", "HeadingReadout", "HeadingCoarseWheelReadout"], 72, 0.0010, 500, Color("ead5a1"), false)
	_add_readout("heading_fine", ["HeadingFineWheelReadout"], 30, 0.00080, 480, Color("ead5a1"), false)
	_add_readout("squelch", ["SquelchLeverReadout"], 24, 0.00080, 450)
	for index in 6:
		_add_readout("digit%d" % index, ["GridDigitWheel%dReadout" % (index + 1)], 80, 0.0011, 100, Color("ead5a1"), false)
	var frequency_anchor := _find_first(["FrequencyReadoutAnchor", "CoarseTuneWheelReadout"])
	if frequency_anchor != null:
		controls["ReadFrequency"] = {"pivot": frequency_anchor, "hit": frequency_anchor,
			"owner": model, "kind": "reading", "radius": 0.1, "rect": Vector2(0.32, 0.055), "prompt": "Write tuned frequency on handboard"}
	_refresh_readouts()
	_update_poses(1.0)


func _bind_lamps() -> void:
	_lamp_materials.clear()
	for index in RADIO_IDS.size():
		var materials: Array[BaseMaterial3D] = []
		for prefix: String in ["", "Side"]:
			var name := "%sRadio%dLamp" % [prefix, index + 1]
			var lamp := model.find_child(name, true, false) as Node3D
			if lamp == null:
				binding_errors.append("Missing authored radio indicator: " + name)
				continue
			var meshes: Array[Node] = lamp.find_children("*", "MeshInstance3D", true, false)
			if lamp is MeshInstance3D: meshes.push_front(lamp)
			for mesh: MeshInstance3D in meshes:
				for surface in mesh.mesh.get_surface_count():
					var source := mesh.get_active_material(surface) as BaseMaterial3D
					if source == null: continue
					var material := source.duplicate() as BaseMaterial3D
					mesh.set_surface_override_material(surface, material)
					materials.append(material)
		_lamp_materials[RADIO_IDS[index]] = materials


func _bind_memory_notes() -> void:
	for index in RADIO_IDS.size():
		for prefix: String in ["", "Side"]:
			var marker_name := "%sRadio%dNoteHit" % [prefix, index + 1]
			var marker := model.find_child(marker_name, true, false) as Node3D
			if marker == null:
				binding_errors.append("Missing authored preset label: " + marker_name)
				continue
			controls[prefix + "Note" + RADIO_IDS[index]] = {"pivot": marker, "hit": marker,
				"owner": model, "kind": "preset", "radio_id": RADIO_IDS[index],
				"radius": 0.065, "rect": Vector2(0.065, 0.075),
				"prompt": "Write %s saved channel on handboard" % RADIO_IDS[index]}


func _bind_control(id: String, definition: Array, required: bool) -> void:
	var owner := model
	var pivot := owner.find_child(id, true, false) as Node3D
	if pivot == null:
		if required:
			binding_errors.append("Missing authored radio pivot: " + id)
		return
	var marker := owner.find_child(id + "Hit", true, false) as Node3D
	if marker == null:
		marker = pivot
	controls[id] = {"pivot": pivot, "hit": marker, "owner": owner, "kind": definition[0],
		"radius": float(definition[1]), "prompt": str(definition[2])}
	_rest[id] = pivot.transform
	_wheel_angles[id] = 0.0
	_pose_angles[id] = 0.0


func _find_first(names: Array) -> Node3D:
	for node_name: String in names:
		var node := model.find_child(node_name, true, false) as Node3D
		if node != null:
			return node
	return null


func _add_readout(key: String, names: Array, font_size: int, pixel_size: float,
		width: float, color: Color = Color("ead5a1"), shaded: bool = false) -> void:
	var anchor := _find_first(names)
	if anchor == null:
		return
	var label := Label3D.new()
	label.name = "Live" + key.capitalize().replace(" ", "")
	label.font = StationView.display_font()
	label.font_size = font_size
	label.pixel_size = pixel_size
	label.width = width
	label.outline_size = 0
	label.modulate = color
	label.shaded = shaded
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	anchor.add_child(label)
	readouts[key] = label


func hit_test(camera: Camera3D, pointer: Vector2, allow_outside: bool = false) -> Dictionary:
	if model == null:
		return {}
	var origin := camera.project_ray_origin(pointer)
	var direction := camera.project_ray_normal(pointer).normalized()
	var best: Dictionary = {}
	for id: String in controls:
		if allow_outside and _drag_control != "" and id != _drag_control:
			continue
		var control: Dictionary = controls[id]
		var owner: Node3D = control.owner
		if not owner.is_visible_in_tree():
			continue
		var scale := owner.global_basis.get_scale().abs()
		var maximum_scale := maxf(scale.x, maxf(scale.y, scale.z))
		var marker: Node3D = control.hit
		if direction.dot(marker.global_basis.z.normalized()) >= -0.001:
			continue
		var center := marker.global_position
		var to_center := center - origin
		var depth := to_center.dot(direction)
		if depth <= 0:
			continue
		var radius := float(control.radius) * maximum_scale
		var hit := to_center.length_squared() - depth * depth <= radius * radius
		if control.has("rect"):
			var local_origin := marker.global_transform.affine_inverse() * origin
			var local_direction := marker.global_transform.basis.inverse() * direction
			if absf(local_direction.z) > 0.0001:
				var plane_point := local_origin + local_direction * (-local_origin.z / local_direction.z)
				var half: Vector2 = control.rect
				hit = absf(plane_point.x) <= half.x and absf(plane_point.y) <= half.y
		if not hit and not (allow_outside and id == _drag_control):
			continue
		if best.is_empty() or depth < float(best.distance):
			var screen_center := camera.unproject_position(center)
			var screen_edge := camera.unproject_position(center + camera.global_basis.x.normalized() * radius)
			var hint := str(control.prompt)
			if str(control.kind) == "wheel":
				hint += " — hold left mouse and pull; scroll to trim"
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
				_drag_control = ""
				return
			var id := str(hit.get("id", ""))
			if not controls.has(id):
				return
			var kind := str(controls[id].kind)
			if kind == "preset":
				Game.note_radio_memory(str(controls[id].radio_id))
				_sound("paper")
				return
			if kind == "reading":
				Game.note_frequency(Game.radio.freq, Game.radio.active_type(), str(_definition().mode))
				_sound("paper")
				return
			_drag_control = id
			_drag_distance = 0
			_drag_remainder = 0
			if kind != "wheel":
				_activate(id)
				_pulse[id] = 0.16
				_update_poses(1.0)
		elif button.pressed and button.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var id := str(hit.get("id", ""))
			if controls.has(id) and str(controls[id].kind) == "wheel":
				_step(id, 1 if button.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
	elif event is InputEventMouseMotion and _drag_control != "":
		var motion := event as InputEventMouseMotion
		_drag_distance += motion.relative.length()
		if str(controls[_drag_control].kind) != "wheel":
			return
		# One held-pull motion works everywhere on the wheel, including its rim.
		# Keep the original actuator captured until release, with a visible cursor.
		var pixels := 22.0 if _drag_control.begins_with("GridDigit") else (28.0 if _drag_control in ["TypeWheel", "RadioSelectWheel"] else 12.0)
		_drag_remainder += (motion.relative.x - motion.relative.y) / pixels
		var detents := int(_drag_remainder)
		if detents != 0:
			_step(_drag_control, detents)
			_drag_remainder -= detents
	_refresh_readouts()


func is_dragging() -> bool:
	return _drag_control != ""


func cancel_drag() -> void:
	_drag_control = ""
	_drag_remainder = 0
	_drag_distance = 0


func control_position(id: String) -> Vector3:
	return (controls[id].hit as Node3D).global_position if controls.has(id) else Vector3.ZERO


func _definition() -> Dictionary:
	return Game.radio.sets[Game.radio.active_radio]


func _ensure_receiver_powered(id: String) -> void:
	if not bool(Game.radio.sets[id].power):
		Game.radio.toggle_set_power(id)


func _step(id: String, detents: int) -> void:
	if detents == 0:
		return
	var radio: Radio = Game.radio
	match id:
		"RadioSelectWheel":
			radio.select_radio(RADIO_IDS[posmod(RADIO_IDS.find(radio.active_radio) + detents, RADIO_IDS.size())])
			_ensure_receiver_powered(radio.active_radio)
		"TypeWheel":
			radio.set_type(TYPE_IDS[posmod(TYPE_IDS.find(radio.active_type()) + detents, TYPE_IDS.size())])
		"CoarseTuneWheel":
			radio.tune(detents * (0.1 if radio.active_type() == "HF" else 1.0))
		"FineTuneWheel":
			radio.tune(detents * float(_definition().step))
		"VolumeWheel":
			radio.set_volume(radio.volume + detents * 0.05)
		"ModeWheel":
			var modes: Array = _definition().modes
			radio.set_mode(str(modes[posmod(modes.find(str(_definition().mode)) + detents, modes.size())]))
		"HeadingCoarseWheel":
			Game.set_attack_heading(float(Game.target_order.heading) + detents * 10.0)
		"HeadingFineWheel":
			Game.set_attack_heading(float(Game.target_order.heading) + detents)
		_:
			if id.begins_with("GridDigitWheel"):
				var index := id.trim_prefix("GridDigitWheel").to_int() - 1
				var digits := _grid_digits()
				var digit := posmod(digits.substr(index, 1).to_int() + detents, 10)
				digits = digits.left(index) + str(digit) + digits.substr(index + 1)
				Game.set_target_grid(digits.left(3) + "-" + digits.substr(3))
	_wheel_angles[id] = float(_wheel_angles.get(id, 0)) - detents * TAU / 30.0
	_sound("click")
	_refresh_readouts()


func _activate(id: String) -> void:
	match id:
		"GeneratorLever":
			if not Game.radio.generator_on:
				for id_to_power: String in RADIO_IDS:
					_ensure_receiver_powered(id_to_power)
			Game.radio.toggle_generator()
		"SquelchLever": Game.radio.toggle_squelch()
		"Handset", "TransmitButton": Game.radio.transmit_target()
		"ConfirmButton": Game.radio.confirm_readback()
		"RepeatButton": Game.radio.say_again()
		"ClearLever": Game.radio.clear_hot()
		"AbortLever": Game.radio.abort()
	_sound("click")
	_refresh_readouts()


func _grid_digits() -> String:
	var digits := str(Game.target_order.get("grid", "")).replace("-", "")
	return digits if digits.length() == 6 and digits.is_valid_int() else "000000"


func _sound(method: String) -> void:
	var sound := get_node_or_null("/root/Sound")
	if sound != null and sound.has_method(method):
		sound.call(method)


func _process(delta: float) -> void:
	if model == null:
		return
	for id: String in _pulse:
		_pulse[id] = maxf(float(_pulse[id]) - delta, 0)
	_refresh_readouts()
	_update_poses(delta)


func _update_poses(delta: float) -> void:
	var definition := _definition()
	var digits := _grid_digits()
	var call := Game.radio.current_conversation()
	var sending := int(call.get("phase", Radio.Phase.IDLE)) == Radio.Phase.SENDING
	for id: String in controls:
		if not _rest.has(id): continue
		var pivot: Node3D = controls[id].pivot
		var target := float(_wheel_angles.get(id, 0))
		var axis := Vector3.BACK
		var pressed := float(_pulse.get(id, 0)) > 0
		match id:
			"RadioSelectWheel": target = -RADIO_IDS.find(Game.radio.active_radio) * TAU / 5.0
			"TypeWheel": target = -TYPE_IDS.find(Game.radio.active_type()) * TAU / 4.0
			"ModeWheel": target = -(_definition().modes as Array).find(str(definition.mode)) * TAU / float((_definition().modes as Array).size())
			"VolumeWheel": target = lerpf(2.3, -2.3, Game.radio.volume)
			"GeneratorLever": target = -0.65 if Game.radio.generator_on else 0.65
			"SquelchLever": target = -0.5 if bool(definition.squelch) else 0.5
			"ClearLever": target = -0.65 if bool(call.get("cleared", false)) else (0.65 if pressed else 0)
			"AbortLever": target = -0.65 if pressed else 0
		if id.begins_with("GridDigitWheel"):
			target = -digits.substr(id.trim_prefix("GridDigitWheel").to_int() - 1, 1).to_int() * TAU / 10.0
		if str(controls[id].kind) == "lever": axis = Vector3.RIGHT
		_pose_angles[id] = lerp_angle(float(_pose_angles.get(id, 0)), target, minf(delta * 22, 1))
		pivot.transform = _rest[id]
		pivot.rotate_object_local(axis, float(_pose_angles[id]))
		if str(controls[id].kind) == "button" and (pressed or (id in ["Handset", "TransmitButton"] and sending)):
			pivot.translate_object_local(Vector3(0, 0, -0.014))
	if _needle != null:
		_needle.transform = _rest["SignalNeedle"]
		_needle.rotate_object_local(Vector3.BACK, deg_to_rad(110 - Game.radio.signal_strength() * 220))


func _text(key: String, value: String) -> void:
	if readouts.has(key):
		(readouts[key] as Label3D).text = value


func _refresh_readouts() -> void:
	var radio: Radio = Game.radio
	var definition := _definition()
	_text("frequency", "%07.3f MHz" % radio.freq)
	_text("fine", "FINE %.0f kHz" % (float(definition.step) * 1000))
	_text("type", "%s / %s" % [radio.active_type(), definition.mode])
	_text("radio", radio.active_radio)
	for radio_id: String in _lamp_materials:
		var lit := radio.generator_on and radio.active_radio == radio_id
		for material: BaseMaterial3D in _lamp_materials[radio_id]:
			material.emission_enabled = lit
			material.emission = Color("68a968")
			material.emission_energy_multiplier = 1.5 if lit else 0.0
	_text("generator", "MAIN POWER OFF" if not radio.generator_on else ("STATION READY" if radio.is_ready() else "WARMING %02d%%" % int(radio.warm * 100)))
	_text("volume", "VOL %d%%" % int(round(radio.volume * 100)))
	_text("mode", str(definition.mode))
	_text("heading", "%03d°" % int(Game.target_order.heading))
	_text("heading_fine", "FINE 1°")
	_text("squelch", "SQUELCH ON" if definition.squelch else "SQUELCH OPEN")
	var digits := _grid_digits()
	for index in 6:
		_text("digit%d" % index, digits.substr(index, 1) if Game.is_valid_grid(str(Game.target_order.get("grid", ""))) else "-")
