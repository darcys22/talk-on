class_name Player
extends Node3D
## First-person body. The room is small and has no physics: the player is
## simply kept inside the walls.

const SPEED := 2.5
const BOUND := 2.4
const EYE_HEIGHT := 1.6
const FOV_NORMAL := 70.0
const FOV_BINOCULARS := 12.0
const LOOK_SENSITIVITY := 0.0025

var camera: Camera3D
var active := false
var binoculars := false
var tool_mode := "title"

var _pitch := 0.0
var _shake := 0.0
var _compass_rig: Node3D
var _compass_needle: Node3D
var _compass_card: Node3D
var _handboard_rig: Node3D
var _handboard_text: Label3D


func _ready() -> void:
	_compass_rig = _load_tool("res://assets/models/compass.glb", Vector3(0, -0.01, -0.38), Vector3(62, 0, 0))
	if _compass_rig != null:
		_compass_needle = _compass_rig.find_child("CompassNeedle", true, false) as Node3D
		_compass_card = _compass_rig.find_child("CompassCard", true, false) as Node3D
	_handboard_rig = _load_tool("res://assets/models/handboard.glb", Vector3(-0.34, -0.32, -0.59), Vector3(58, 0, -8))
	if _handboard_rig != null:
		var anchor := _handboard_rig.find_child("NoteTextAnchor", true, false) as Node3D
		_handboard_text = Label3D.new()
		_handboard_text.font_size = 28
		_handboard_text.pixel_size = 0.0003
		_handboard_text.outline_size = 0
		_handboard_text.modulate = Color("253331")
		_handboard_text.rotation_degrees.x = -90
		(anchor if anchor != null else _handboard_rig).add_child(_handboard_text)
		if anchor == null:
			_handboard_text.position = Vector3(0, 0.02, 0)
	Game.notepad_changed.connect(_refresh_handboard)
	Game.card_changed.connect(_refresh_handboard)
	_refresh_handboard()


func _load_tool(path: String, at: Vector3, angles: Vector3) -> Node3D:
	if not ResourceLoader.exists(path):
		return null
	var model: Node3D = (load(path) as PackedScene).instantiate()
	var rig := Node3D.new()
	rig.name = path.get_file().get_basename().capitalize() + "InHand"
	rig.position = at
	rig.rotation_degrees = angles
	camera.add_child(rig)
	rig.add_child(model)
	_set_tool_layer(model)
	var light := OmniLight3D.new()
	light.position = Vector3(0, 0.18, 0.08)
	light.light_color = Color(1, 0.87, 0.65)
	light.light_energy = 0.45
	light.omni_range = 0.8
	light.light_cull_mask = 2
	rig.add_child(light)
	return rig


func _set_tool_layer(node: Node) -> void:
	if node is VisualInstance3D:
		node.layers = 2
	if node is GeometryInstance3D:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in node.get_children():
		_set_tool_layer(child)


func _refresh_handboard() -> void:
	if _handboard_text == null:
		return
	var notes: Dictionary = Game.notepad
	var lines: PackedStringArray = ["TOWER NINE / FIELD NOTES", "-----------------------"]
	lines.append("BRG  %05.1f" % float(notes.bearing) if notes.has("bearing") else "BRG  --")
	lines.append("RNG  %d m" % int(notes.range) if notes.has("range") else "RNG  --")
	lines.append("AIR  %s" % str(notes.get("radio_set", "--")))
	lines.append("FREQ %.3f" % float(notes.frequency) if notes.has("frequency") else "FREQ --")
	lines.append("GRID %s" % str(Game.card.get("grid", "--")))
	lines.append("")
	lines.append(Game.field_notes_text.left(150))
	_handboard_text.text = "\n".join(lines)


func look_heading(bearing_deg: float, pitch_deg: float = 0.0) -> void:
	rotation.y = -deg_to_rad(bearing_deg)
	_pitch = clampf(deg_to_rad(pitch_deg), -1.3, 1.3)
	camera.rotation.x = _pitch


func _init() -> void:
	camera = Camera3D.new()
	camera.position = Vector3(0.0, EYE_HEIGHT, 0.0)
	camera.near = 0.05
	camera.far = 9000.0
	camera.fov = FOV_NORMAL
	add_child(camera)
	position = Vector3(0.0, Tower.FLOOR_Y, 1.5)


func handle_mouse(event: InputEvent) -> void:
	if not active or not (event is InputEventMouseMotion):
		return
	var motion := event as InputEventMouseMotion
	var sens := LOOK_SENSITIVITY * (camera.fov / FOV_NORMAL)
	rotation.y -= motion.relative.x * sens
	_pitch = clampf(_pitch - motion.relative.y * sens, -1.3, 1.3)
	camera.rotation.x = _pitch


func shake(strength: float) -> void:
	_shake = maxf(_shake, strength)


func _process(delta: float) -> void:
	if _compass_rig != null:
		_compass_rig.visible = tool_mode == "compass"
		if _compass_needle != null:
			_compass_needle.rotation.y = lerp_angle(_compass_needle.rotation.y, -rotation.y, minf(delta * 7, 1))
		if _compass_card != null:
			_compass_card.rotation.y = _compass_needle.rotation.y if _compass_needle != null else -rotation.y
	if _handboard_rig != null:
		_handboard_rig.visible = tool_mode == "walk" and not binoculars
	if _shake > 0.001:
		camera.h_offset = randf_range(-1.0, 1.0) * _shake * 0.05
		camera.v_offset = randf_range(-1.0, 1.0) * _shake * 0.05
		_shake = lerpf(_shake, 0.0, minf(delta * 3.0, 1.0))
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0

	binoculars = active and (
		Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
		or Input.is_physical_key_pressed(KEY_B))
	var target_fov := FOV_BINOCULARS if binoculars else FOV_NORMAL
	camera.fov = lerpf(camera.fov, target_fov, minf(delta * 12.0, 1.0))

	if not active:
		return
	var move := Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		move.z -= 1.0
	if Input.is_physical_key_pressed(KEY_S):
		move.z += 1.0
	if Input.is_physical_key_pressed(KEY_A):
		move.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D):
		move.x += 1.0
	if move != Vector3.ZERO:
		var step := (global_transform.basis * move.normalized()) * SPEED * delta
		position.x = clampf(position.x + step.x, -BOUND, BOUND)
		position.z = clampf(position.z + step.z, -BOUND, BOUND)
