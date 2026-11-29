class_name MechanicalRadio
extends Node3D
## Binds the authored radio's moving parts. All controls are real glTF geometry;
## only the small instrument inscriptions are generated as Label3D text.

const SET_IDS := ["VHF", "UHF", "FM1", "FM2", "HF"]
const DESK_CONTROLS := ["HeadingCoarseWheel", "HeadingFineWheel", "Handset", "TransmitButton", "ConfirmButton", "RepeatButton", "ClearLever", "AbortLever", "CardClip"]
const CONTROL_DEFS := {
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
	"CardClip": ["button", 0.055, "Pin or take optional reference card"],
}
const OPTIONAL_CONTROLS := {
	"SquelchLever": ["lever", 0.055, "Squelch — suppress background hiss, or open to hear it"],
}

var model: Node3D
var transmission_model: Node3D
var models: Array[Node3D] = []
var controls: Dictionary = {}
var binding_errors: PackedStringArray = []
var readouts: Dictionary = {}

var _rest: Dictionary = {}
var _wheel_angles: Dictionary = {}
var _pose_angles: Dictionary = {}
var _pulse: Dictionary = {}
var _needle: Node3D
var _reference_card: Node3D
var _drag_control := ""
var _drag_remainder := 0.0
var _drag_distance := 0.0
var _drag_angular := false
var _drag_center := Vector2.ZERO
var _last_angle := 0.0


func setup(authored_model: Node3D, authored_transmission_desk: Node3D = null) -> void:
	model = authored_model
	transmission_model = authored_transmission_desk
	models.assign([model])
	if transmission_model != null:
		models.append(transmission_model)
	controls.clear()
	binding_errors.clear()
	for id: String in CONTROL_DEFS:
		_bind_control(id, CONTROL_DEFS[id], id != "TransmitButton" or transmission_model != null)
	for id: String in OPTIONAL_CONTROLS:
		_bind_control(id, OPTIONAL_CONTROLS[id], false)
	for index in 6:
		_bind_control("GridDigitWheel%d" % (index + 1), ["wheel", 0.09 if transmission_model != null else 0.042, "Target grid — turn digit %d" % (index + 1)], true)
	_needle = model.find_child("SignalNeedle", true, false) as Node3D
	if _needle != null:
		_rest["SignalNeedle"] = _needle.transform
	_reference_card = _desk_root().find_child("ClippedStrikeCard", true, false) as Node3D
	_add_readout("frequency", ["FrequencyReadoutAnchor", "CoarseTuneWheelReadout"], 64, 0.0010, 950)
	_add_readout("fine", ["FineTuneWheelReadout"], 30, 0.00085, 470)
	_add_readout("type", ["TypeWheelReadout"], 42, 0.00090, 560)
	_add_readout("generator", ["GeneratorLeverReadout"], 30, 0.00080, 650)
	_add_readout("volume", ["VolumeWheelReadout"], 30, 0.00080, 450)
	_add_readout("mode", ["ModeWheelReadout"], 30, 0.00080, 450)
	_add_readout("heading", ["HeadingReadoutAnchor", "HeadingReadout", "HeadingCoarseWheelReadout"], 72 if transmission_model != null else 44, 0.0010 if transmission_model != null else 0.00090, 500, Color("ead5a1"), false, _desk_root())
	_add_readout("heading_fine", ["HeadingFineWheelReadout"], 30, 0.00080, 480, Color("ead5a1"), false, _desk_root())
	_add_readout("contact", ["ContactReadoutAnchor", "HandsetReadout"], 35, 0.00080, 1050, Color("ead5a1"), false, model)
	_add_readout("status", ["StatusReadoutAnchor"], 27, 0.00080, 1200, Color("ead5a1"), false, model)
	_add_readout("desk_contact", ["TransmissionReadoutAnchor"], 56, 0.0010, 940, Color("ead5a1"), false, _desk_root())
	_add_readout("desk_status", ["TransmissionStatusReadoutAnchor"], 32, 0.0009, 1040, Color("ead5a1"), false, _desk_root())
	_add_readout("desk_channel", ["TransmissionChannelReadoutAnchor"], 44, 0.0010, 1000, Color("ead5a1"), false, _desk_root())
	_add_readout("card_clip", ["CardClipReadout"], 26, 0.00080, 600, Color("ead5a1"), false, _desk_root())
	_add_readout("reference", ["ReferenceCardTextAnchor"], 27, 0.00065, 450, Color("252a22"), true, _desk_root())
	_add_readout("squelch", ["SquelchLeverReadout"], 24, 0.00080, 450)
	for index in 6:
		_add_readout("digit%d" % index, ["GridDigitWheel%dReadout" % (index + 1)], 80 if transmission_model != null else 48, 0.0011 if transmission_model != null else 0.00095, 100, Color("ead5a1"), false, _desk_root())
	var frequency_anchor := _find_first(["FrequencyReadoutAnchor", "CoarseTuneWheelReadout"])
	if frequency_anchor != null:
		controls["ReadFrequency"] = {"pivot": frequency_anchor, "hit": frequency_anchor,
			"owner": model, "kind": "reading", "radius": 0.1, "rect": Vector2(0.32, 0.055), "prompt": "Write tuned frequency on handboard"}
	_refresh_readouts()
	_update_poses(1.0)


func _bind_control(id: String, definition: Array, required: bool) -> void:
	var owner := _desk_root() if id in DESK_CONTROLS or id.begins_with("GridDigitWheel") else model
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


func _desk_root() -> Node3D:
	return transmission_model if transmission_model != null else model


func _find_first(names: Array, owner: Node3D = null) -> Node3D:
	for node_name: String in names:
		for root: Node3D in ([owner] if owner != null else models):
			var node := root.find_child(node_name, true, false) as Node3D
			if node != null:
				return node
	return null


func _add_readout(key: String, names: Array, font_size: int, pixel_size: float,
		width: float, color: Color = Color("ead5a1"), shaded: bool = false, owner: Node3D = null) -> void:
	var anchor := _find_first(names, owner)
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
	if key == "reference":
		label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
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
		if not owner.is_visible_in_tree() or direction.dot(owner.global_basis.z.normalized()) >= -0.001:
			continue
		var scale := owner.global_basis.get_scale().abs()
		var maximum_scale := maxf(scale.x, maxf(scale.y, scale.z))
		var marker: Node3D = control.hit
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
			best = {"id": id, "position": center, "distance": depth, "prompt": control.prompt,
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
			if kind == "reading":
				Game.note_frequency(Game.radio.freq, Game.radio.active_set, str(_definition().mode))
				_sound("paper")
				return
			_drag_control = id
			_drag_distance = 0
			_drag_remainder = 0
			_drag_center = hit.get("screen_position", button.position)
			_drag_angular = button.position.distance_to(_drag_center) > float(hit.get("screen_radius", 30)) * 0.38
			_last_angle = (button.position - _drag_center).angle()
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
		if _drag_angular:
			var angle := (motion.position - _drag_center).angle()
			_drag_remainder += wrapf(angle - _last_angle, -PI, PI) / _angular_detent_size(_drag_control)
			_last_angle = angle
		else:
			var pixels := 22.0 if _drag_control.begins_with("GridDigit") else (28.0 if _drag_control == "TypeWheel" else 12.0)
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
	_drag_angular = false
	_drag_center = Vector2.ZERO
	_last_angle = 0


func control_position(id: String) -> Vector3:
	return (controls[id].hit as Node3D).global_position if controls.has(id) else Vector3.ZERO


func _definition() -> Dictionary:
	return Game.radio.sets[Game.radio.active_set]


func _angular_detent_size(id: String) -> float:
	if id == "TypeWheel": return TAU / 5.0
	if id == "ModeWheel": return TAU / float((_definition().modes as Array).size())
	if id.begins_with("GridDigitWheel"): return TAU / 10.0
	if id == "VolumeWheel": return 4.6 * 0.05
	return TAU / 30.0


func _ensure_receiver_powered(id: String) -> void:
	if not bool(Game.radio.sets[id].power):
		Game.radio.toggle_set_power(id)


func _step(id: String, detents: int) -> void:
	if detents == 0:
		return
	var radio: Radio = Game.radio
	match id:
		"TypeWheel":
			radio.select_set(SET_IDS[posmod(SET_IDS.find(radio.active_set) + detents, SET_IDS.size())])
			_ensure_receiver_powered(radio.active_set)
		"CoarseTuneWheel":
			radio.tune(detents * (0.1 if radio.active_set == "HF" else 1.0))
		"FineTuneWheel":
			radio.tune(detents * float(_definition().step))
		"VolumeWheel":
			radio.set_volume(radio.volume + detents * 0.05)
		"ModeWheel":
			var modes: Array = _definition().modes
			radio.set_mode(str(modes[posmod(modes.find(str(_definition().mode)) + detents, modes.size())]))
		"HeadingCoarseWheel":
			Game.set_attack_heading(float(Game.card.heading) + detents * 10.0)
		"HeadingFineWheel":
			Game.set_attack_heading(float(Game.card.heading) + detents)
		_:
			if id.begins_with("GridDigitWheel"):
				var index := id.trim_prefix("GridDigitWheel").to_int() - 1
				var digits := _grid_digits()
				var digit := posmod(digits.substr(index, 1).to_int() + detents, 10)
				digits = digits.left(index) + str(digit) + digits.substr(index + 1)
				Game.set_card_grid(digits.left(3) + "-" + digits.substr(3))
	_wheel_angles[id] = float(_wheel_angles.get(id, 0)) - detents * TAU / 30.0
	_sound("click")
	_refresh_readouts()


func _activate(id: String) -> void:
	match id:
		"GeneratorLever":
			if not Game.radio.generator_on:
				for id_to_power: String in SET_IDS:
					_ensure_receiver_powered(id_to_power)
			Game.radio.toggle_generator()
		"SquelchLever": Game.radio.toggle_squelch()
		"Handset", "TransmitButton": Game.radio.transmit_card()
		"ConfirmButton": Game.radio.confirm_readback()
		"RepeatButton": Game.radio.say_again()
		"ClearLever": Game.radio.clear_hot()
		"AbortLever": Game.radio.abort()
		"CardClip":
			if Game.card_mount == "radio": Game.take_data_card()
			else: Game.attach_data_card("radio")
	_sound("paper" if id == "CardClip" else "click")
	_refresh_readouts()


func _grid_digits() -> String:
	var digits := str(Game.card.get("grid", "")).replace("-", "")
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
	for id: String in controls:
		if not _rest.has(id): continue
		var pivot: Node3D = controls[id].pivot
		var target := float(_wheel_angles.get(id, 0))
		var axis := Vector3.BACK
		var pressed := float(_pulse.get(id, 0)) > 0
		match id:
			"TypeWheel": target = -SET_IDS.find(Game.radio.active_set) * TAU / 5.0
			"ModeWheel": target = -(_definition().modes as Array).find(str(definition.mode)) * TAU / float((_definition().modes as Array).size())
			"VolumeWheel": target = lerpf(2.3, -2.3, Game.radio.volume)
			"GeneratorLever": target = -0.65 if Game.radio.generator_on else 0.65
			"SquelchLever": target = -0.5 if bool(definition.squelch) else 0.5
			"ClearLever": target = -0.65 if Game.radio.cleared else (0.65 if pressed else 0)
			"AbortLever": target = -0.65 if pressed else 0
		if id.begins_with("GridDigitWheel"):
			target = -digits.substr(id.trim_prefix("GridDigitWheel").to_int() - 1, 1).to_int() * TAU / 10.0
		if str(controls[id].kind) == "lever": axis = Vector3.RIGHT
		_pose_angles[id] = lerp_angle(float(_pose_angles.get(id, 0)), target, minf(delta * 22, 1))
		pivot.transform = _rest[id]
		pivot.rotate_object_local(axis, float(_pose_angles[id]))
		if str(controls[id].kind) == "button" and (pressed or (id in ["Handset", "TransmitButton"] and Game.radio.phase == Radio.Phase.SENDING)):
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
	_text("type", "%s / %s" % [radio.active_set, definition.mode])
	_text("generator", "MAIN POWER OFF" if not radio.generator_on else ("STATION READY" if radio.is_ready() else "WARMING %02d%%" % int(radio.warm * 100)))
	_text("volume", "VOL %d%%" % int(round(radio.volume * 100)))
	_text("mode", str(definition.mode))
	_text("heading", "%03d°" % int(Game.card.heading))
	_text("heading_fine", "FINE 1°")
	_text("squelch", "SQUELCH ON" if definition.squelch else "SQUELCH OPEN")
	var digits := _grid_digits()
	for index in 6:
		_text("digit%d" % index, digits.substr(index, 1) if Game.is_valid_grid(str(Game.card.get("grid", ""))) else "-")
	var contact := radio.contact_data()
	var message := "NO AIR CONTACT"
	if not radio.generator_on: message = "MAIN POWER OFF"
	elif not radio.is_ready(): message = "VALVES WARMING"
	elif radio.volume <= 0.01: message = "RECEIVER VOLUME MUTED"
	if not contact.is_empty():
		message = str(contact.callsign).to_upper() + " / " + str(contact.name).to_upper()
	match radio.phase:
		Radio.Phase.SENDING: message = "CALLING " + radio.callsign()
		Radio.Phase.READBACK:
			message = "%s / READBACK\nGRID %s / HDG %03d\n%s" % [radio.callsign(), radio.pending.get("heard_grid", ""), int(radio.pending.heading), "RED SMOKE" if radio.pending.mark else "NO MARK"]
		Radio.Phase.INBOUND: message = "%s INBOUND / %d SEC" % [radio.callsign(), int(ceil(radio.timer))]
		Radio.Phase.RUN_IN: message = "%s / RUNNING IN %d\n%s" % [radio.callsign(), int(ceil(radio.timer)), "CLEARED HOT" if radio.cleared else "REQUEST CLEARANCE"]
	_text("contact", message)
	_text("desk_contact", message)
	_text("status", radio.status)
	_text("desk_status", radio.status)
	_text("desk_channel", "%s %.3f / %s" % [radio.active_set, radio.freq, definition.mode])
	_text("card_clip", "TAKE REFERENCE" if Game.card_mount == "radio" else "OPTIONAL CARD CLIP")
	if _reference_card != null:
		_reference_card.visible = Game.card_mount == "radio" and not Game.printed_card.is_empty()
	if Game.card_mount == "radio" and not Game.printed_card.is_empty():
		var reference: Dictionary = Game.printed_card
		_text("reference", "FIELD REF %03d\nBRG %05.1f° / RNG %dm\nGRID %s\n%.3f %s %s" % [int(reference.get("serial", 0)), float(reference.get("bearing", 0)), int(reference.get("range", 0)), reference.get("grid", ""), float(reference.get("frequency", 0)), reference.get("radio_set", ""), reference.get("mode", "")])
