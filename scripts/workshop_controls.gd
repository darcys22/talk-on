class_name WorkshopControls
extends Node3D
## Physical drafting-table clamps and the card printer's two-position selector.

const MIN_TILT := 15.0
const MAX_TILT := 55.0
const DEFAULT_TILT := 38.0
const REACH := 4.0

var controls: Dictionary = {}
var binding_errors: PackedStringArray = []
var tilt_degrees := DEFAULT_TILT
var deck: Node3D
var _readout: Label3D
var _rest: Dictionary = {}
var _drag := ""
var _remainder := 0.0
var _wheel_turn := 0.0
var _drag_distance := 0.0


func setup(table: Node3D, printer: Node3D) -> void:
	deck = table.find_child("DeckPivot", true, false) as Node3D
	if deck == null: binding_errors.append("Missing authored drafting-table hinge: DeckPivot")
	_bind("TiltLeft", table, "SideClampWheelL", 0.11, "tilt", "Drag up to raise the plotting board; down to lower")
	_bind("TiltRight", table, "SideClampWheelR", 0.11, "tilt", "Drag up to raise the plotting board; down to lower")
	_bind("CardKind", printer, "CardKindWheel", 0.08, "selector", "Select FIELD data or a RADIOS reference card")
	var anchor := printer.find_child("CardKindReadout", true, false) as Node3D
	if anchor == null:
		binding_errors.append("Missing authored printer mode readout: CardKindReadout")
	else:
		_readout = Label3D.new()
		_readout.font = StationView.display_font()
		_readout.font_size = 38
		_readout.pixel_size = 0.0007
		_readout.modulate = Color("ead5a1")
		_readout.outline_size = 0
		anchor.add_child(_readout)
	Game.mission_started.connect(func(_assignment: Dictionary) -> void:
		cancel_drag()
		set_tilt(DEFAULT_TILT)
	)
	_update_poses()


func _bind(id: String, owner: Node3D, name: String, radius: float, kind: String, prompt: String) -> void:
	var pivot := owner.find_child(name, true, false) as Node3D
	var marker := owner.find_child(name + "Hit", true, false) as Node3D
	if pivot == null or marker == null:
		binding_errors.append("Missing authored workshop control: " + name)
		return
	controls[id] = {"pivot": pivot, "hit": marker, "radius": radius, "kind": kind, "prompt": prompt}
	_rest[id] = pivot.transform


func set_tilt(value: float) -> void:
	if not is_finite(value): return
	tilt_degrees = clampf(value, MIN_TILT, MAX_TILT)
	_update_poses()


func hit_test(camera: Camera3D, pointer: Vector2, allow_outside: bool = false) -> Dictionary:
	var origin := camera.project_ray_origin(pointer)
	var direction := camera.project_ray_normal(pointer)
	var best: Dictionary = {}
	for id: String in controls:
		if allow_outside and _drag != "" and id != _drag: continue
		var control: Dictionary = controls[id]
		var marker: Node3D = control.hit
		if not marker.is_visible_in_tree(): continue
		var offset := marker.global_position - origin
		var depth := offset.dot(direction)
		if depth <= 0 or offset.length() > REACH: continue
		if control.kind == "selector" and direction.dot(marker.global_basis.z.normalized()) >= 0: continue
		var radius := float(control.radius)
		if offset.length_squared() - depth * depth > radius * radius and not (allow_outside and id == _drag): continue
		if best.is_empty() or depth < float(best.distance):
			best = {"id": id, "distance": depth, "position": marker.global_position, "prompt": control.prompt}
	return best


func handle_pointer(event: InputEventMouse, hit: Dictionary) -> void:
	if event is InputEventMouseButton:
		var id := str(hit.get("id", ""))
		if event.button_index == MOUSE_BUTTON_LEFT:
			if not event.pressed:
				if _drag != "" and controls[_drag].kind == "selector" and _drag_distance < 3:
					_select_card_kind(1)
				cancel_drag()
			elif controls.has(id):
				_drag = id
				_remainder = 0
				_drag_distance = 0
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and controls.has(id):
			var direction := 1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1
			if controls[id].kind == "tilt":
				set_tilt(tilt_degrees + direction * (0.25 if event.shift_pressed else 1.0))
			else:
				_select_card_kind(direction)
	elif event is InputEventMouseMotion and _drag != "":
		_drag_distance += event.relative.length()
		if controls[_drag].kind == "tilt":
			_wheel_turn += -event.relative.y * 0.025
			set_tilt(tilt_degrees - event.relative.y * (0.03 if event.shift_pressed else 0.15))
		else:
			_remainder += (event.relative.x - event.relative.y) / 28.0
			var detents := int(_remainder)
			if detents != 0:
				_select_card_kind(detents)
				_remainder -= detents


func _select_card_kind(detents: int) -> void:
	if absi(detents) % 2 == 1:
		Game.reference_card_kind = "radio" if Game.reference_card_kind == "field" else "field"
		Sound.click()
	_update_poses()


func _process(_delta: float) -> void:
	_update_poses()


func _update_poses() -> void:
	if deck != null: deck.rotation.x = deg_to_rad(tilt_degrees)
	for id: String in controls:
		var pivot: Node3D = controls[id].pivot
		pivot.transform = _rest[id]
		pivot.rotate_object_local(Vector3.RIGHT if controls[id].kind == "tilt" else Vector3.BACK,
			_wheel_turn if controls[id].kind == "tilt" else (PI * 0.35 if Game.reference_card_kind == "radio" else -PI * 0.35))
	if _readout != null: _readout.text = "RADIOS" if Game.reference_card_kind == "radio" else "FIELD"


func is_dragging() -> bool:
	return _drag != ""


func cancel_drag() -> void:
	_drag = ""
	_remainder = 0
