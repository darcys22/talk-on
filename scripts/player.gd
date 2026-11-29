class_name Player
extends Node3D
## First-person body. The room is small and has no physics: the player is
## simply kept inside the walls.

signal walked

const SPEED := 2.5
const EYE_HEIGHT := 1.6
const FOV_NORMAL := 70.0
const FOV_BINOCULARS := 12.0
const LOOK_SENSITIVITY := 0.0025

var camera: Camera3D
var post: Tower
var active := false
var optics_active := false
var tool_mode := "title"
var compass_raised := false
var handboard_raised := false
var map_raised := false
var watch_raised := false
var manual_raised := false
var text_entry_active := false
var focus_fov := FOV_NORMAL
var handboard_surface_anchor: Node3D
var reference_map_surface_anchor: Node3D
var reference_map_paper: MeshInstance3D
var manual_left_anchor: Node3D
var manual_right_anchor: Node3D
var manual_left_paper: MeshInstance3D
var manual_right_paper: MeshInstance3D

var _pitch := 0.0
var _shake := 0.0
var _compass_rig: Node3D
var _compass_needle: Node3D
var _compass_card: Node3D
var _compass_readout_anchor: Node3D
var _compass_sight_anchor: Node3D
var _compass_readout: Label3D
var _handboard_rig: Node3D
var _map_rig: Node3D
var _watch_rig: Node3D
var _watch_face: Node3D
var _manual_rig: Node3D
var _watch_hands: Array[Node3D] = []


func _ready() -> void:
	_compass_rig = _load_tool("res://assets/models/compass.glb", Vector3(0, -0.14, -0.45), Vector3.ZERO)
	if _compass_rig != null:
		_compass_needle = _compass_rig.find_child("CompassNeedle", true, false) as Node3D
		_compass_card = _compass_rig.find_child("CompassCard", true, false) as Node3D
		_compass_readout_anchor = _compass_rig.find_child("CompassBearingReadout", true, false) as Node3D
		_compass_sight_anchor = _compass_rig.find_child("CompassSight", true, false) as Node3D
		assert(_compass_readout_anchor != null and _compass_sight_anchor != null, "The authored sighting compass needs its optical readout and sight.")
		_compass_readout = Label3D.new()
		_compass_readout.name = "MagnifiedCompassCardReading"
		_compass_readout.font = StationView.display_font()
		_compass_readout.font_size = 60
		_compass_readout.pixel_size = 0.0004
		_compass_readout.modulate = Color("f0e5b9")
		_compass_readout.outline_size = 0
		_compass_readout.layers = 2
		_compass_readout_anchor.add_child(_compass_readout)
	_handboard_rig = _load_tool("res://assets/models/handboard.glb", Vector3(0.29, -0.10, -0.74), Vector3(62, 0, 0))
	handboard_surface_anchor = Node3D.new()
	handboard_surface_anchor.name = "WritablePaper"
	handboard_surface_anchor.position = Vector3(0, 0.0105, 0.008)
	handboard_surface_anchor.rotation_degrees.x = -90
	_handboard_rig.add_child(handboard_surface_anchor)
	_map_rig = _load_tool("res://assets/models/reference_map.glb", Vector3(-0.13, 0.015, -0.62), Vector3(62, 0, 0))
	if _map_rig != null:
		reference_map_surface_anchor = _map_rig.find_child("ReferenceMapAnchor", true, false) as Node3D
		reference_map_paper = _map_rig.find_child("ReferenceMapPaper", true, false) as MeshInstance3D
	_manual_rig = _load_tool("res://assets/models/radio_manual.glb", Vector3(-0.12, -0.02, -0.36), Vector3.ZERO)
	if _manual_rig != null:
		manual_left_anchor = _manual_rig.find_child("ManualLeftPage", true, false) as Node3D
		manual_right_anchor = _manual_rig.find_child("ManualRightPage", true, false) as Node3D
		manual_left_paper = _manual_rig.find_child("ManualLeftPaper", true, false) as MeshInstance3D
		manual_right_paper = _manual_rig.find_child("ManualRightPaper", true, false) as MeshInstance3D
	_watch_rig = _load_tool("res://assets/models/wristwatch.glb", Vector3(-0.10, -0.055, -0.25), Vector3.ZERO)
	if _watch_rig != null:
		_watch_face = _watch_rig.find_child("WatchFaceAnchor", true, false) as Node3D
		for hand: String in ["WatchHourHand", "WatchMinuteHand", "WatchSecondHand"]:
			_watch_hands.append(_watch_rig.find_child(hand, true, false) as Node3D)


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


func compass_position() -> Vector3:
	return _compass_readout_anchor.global_position


func compass_reading() -> float:
	var bearing := rad_to_deg(_compass_needle.rotation.y) if _compass_needle != null else -rad_to_deg(rotation.y)
	return fposmod(snappedf(fposmod(bearing, 360.0), 0.1), 360.0)


func compass_targets() -> Array[Dictionary]:
	if not compass_raised: return []
	return [
		{"id": "compass_note", "pos": _compass_readout_anchor.global_position, "radius": 0.07,
			"prompt": "Write sighted bearing on handboard", "hit_anchor": _compass_readout_anchor,
			"hit_rect": Rect2(-0.065, -0.025, 0.13, 0.05)},
		{"id": "compass_note", "pos": _compass_sight_anchor.global_position, "radius": 0.06,
			"prompt": "Write sighted bearing on handboard", "hit_anchor": _compass_sight_anchor,
			"hit_rect": Rect2(-0.055, -0.065, 0.11, 0.13)},
		{"id": "compass_note", "pos": _compass_rig.global_position, "radius": 0.105,
			"prompt": "Write sighted bearing on handboard"},
	]


func watch_targets() -> Array[Dictionary]:
	if not watch_raised or _watch_face == null: return []
	return [{"id": "clock_note", "pos": _watch_face.global_position, "radius": 0.027,
		"prompt": "Write watch time on handboard", "hit_anchor": _watch_face,
		"hit_rect": Rect2(-0.024, -0.024, 0.048, 0.048), "hit_circle": 0.024}]


func watch_occlusion_distance(pointer: Vector2) -> float:
	if not watch_raised or _watch_face == null: return INF
	var inverse := _watch_rig.global_transform.affine_inverse()
	var origin := inverse * camera.project_ray_origin(pointer)
	var direction := inverse.basis * camera.project_ray_normal(pointer)
	if absf(direction.z) < 0.00001: return INF
	var distance := -origin.z / direction.z
	var at := origin + direction * distance
	# The wrist and coat cuff are held in front of the world's controls.
	return distance if distance > 0 and Rect2(-0.045, -0.23, 0.09, 0.40).has_point(Vector2(at.x, at.y)) else INF


func manual_occlusion_distance(pointer: Vector2) -> float:
	if not manual_raised or _manual_rig == null or not _manual_rig.is_visible_in_tree(): return INF
	var inverse := _manual_rig.global_transform.affine_inverse()
	var origin := inverse * camera.project_ray_origin(pointer)
	var direction := inverse.basis * camera.project_ray_normal(pointer)
	if absf(direction.z) < 0.00001: return INF
	var distance := (0.014 - origin.z) / direction.z
	var at := origin + direction * distance
	return distance if distance > 0 and Rect2(-0.22, -0.28, 0.44, 0.45).has_point(Vector2(at.x, at.y)) else INF


func reset_post() -> void:
	global_position = post.post_to_world(post.spawn_local) if post != null else Vector3(2.35, Tower.FLOOR_Y, 0.95)
	camera.position.y = EYE_HEIGHT
	look_heading(post.heading_degrees if post != null else 0.0, 0)
	compass_raised = false
	handboard_raised = false
	map_raised = false
	watch_raised = false
	manual_raised = false
	focus_fov = FOV_NORMAL
	camera.fov = FOV_NORMAL


func focus_at(at: Vector3, target: Vector3, fov: float = FOV_NORMAL) -> void:
	position = at
	position.y = Tower.FLOOR_Y
	camera.position.y = EYE_HEIGHT + at.y - Tower.FLOOR_Y
	var direction := target - camera.global_position
	look_heading(rad_to_deg(atan2(direction.x, -direction.z)), rad_to_deg(asin(direction.normalized().y)))
	focus_fov = fov
	camera.fov = fov


func leave_focus() -> void:
	camera.position.y = EYE_HEIGHT
	focus_fov = FOV_NORMAL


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
	position = Vector3(2.35, Tower.FLOOR_Y, 0.95)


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
	if _watch_rig != null:
		_watch_rig.visible = tool_mode == "walk" and watch_raised and not optics_active
		var seconds := Tower.clock_seconds_since_midnight()
		for index in _watch_hands.size():
			var hand := _watch_hands[index]
			if hand != null:
				var period: float = [43200.0, 3600.0, 60.0][index]
				hand.rotation.z = -TAU * fposmod(seconds, period) / period
	if _compass_rig != null:
		_compass_rig.visible = tool_mode == "walk" and compass_raised and not optics_active
		if _compass_needle != null:
			_compass_needle.rotation.y = lerp_angle(_compass_needle.rotation.y, -rotation.y, minf(delta * 7, 1))
		if _compass_card != null:
			_compass_card.rotation.y = _compass_needle.rotation.y if _compass_needle != null else -rotation.y
		if _compass_readout != null:
			_compass_readout.text = "%05.1f°" % compass_reading()
	if _handboard_rig != null:
		_handboard_rig.visible = tool_mode == "walk" and not optics_active
		_handboard_rig.position = Vector3(0.27, -0.01, -0.45) if handboard_raised else Vector3(0.54, -0.26, -0.72)
	if _map_rig != null:
		_map_rig.visible = tool_mode == "walk" and map_raised and not optics_active
	if _manual_rig != null:
		_manual_rig.visible = tool_mode == "walk" and manual_raised and not optics_active
	if _shake > 0.001:
		camera.h_offset = randf_range(-1.0, 1.0) * _shake * 0.05
		camera.v_offset = randf_range(-1.0, 1.0) * _shake * 0.05
		_shake = lerpf(_shake, 0.0, minf(delta * 3.0, 1.0))
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0

	var target_fov := focus_fov
	camera.fov = lerpf(camera.fov, target_fov, minf(delta * 12.0, 1.0))

	if not active or text_entry_active:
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
		walk_step(step)


func walk_step(step: Vector3) -> bool:
	var moved := _walk_to(global_position + Vector3(step.x, 0, step.z))
	# Slide along a rail or shaft edge when a diagonal step meets it.
	var axes := post.global_basis if post != null else Basis.IDENTITY
	var local_step := axes.inverse() * step
	if not moved and not is_zero_approx(local_step.x) and not is_zero_approx(local_step.z):
		moved = _walk_to(global_position + axes * Vector3(local_step.x, 0, 0))
		moved = _walk_to(global_position + axes * Vector3(0, 0, local_step.z)) or moved
	if moved:
		leave_focus()
		walked.emit()
	return moved


func _walk_to(destination: Vector3) -> bool:
	var at := post.world_to_post(destination) if post != null else destination
	var here := post.world_to_post(global_position) if post != null else global_position
	at.x = clampf(at.x, Tower.PLAY_BOUNDS.position.x, Tower.PLAY_BOUNDS.end.x)
	at.z = clampf(at.z, Tower.PLAY_BOUNDS.position.y, Tower.PLAY_BOUNDS.end.y)
	var height := Tower.walk_height(Vector2(at.x, at.z), here.y)
	if not is_finite(height): return false
	at.y = height
	var world := post.post_to_world(at) if post != null else at
	if world.is_equal_approx(global_position): return false
	global_position = world
	return true
