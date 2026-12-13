class_name RangingTool
extends Node3D
## Portable optics with live range returns from the visible scene geometry.

signal error_occurred(message: String)

const OPERATOR_REACH := 1.4
const TRIPOD_CLEARANCE := 0.4
const BODY_READOUT_SIZE := Vector2(0.145, 0.046)
const RANGEFINDER_FOV_DEFAULT := 4.0
const RANGEFINDER_FOV_MIN := 2.0
const RANGEFINDER_FOV_MAX := 12.0
const RANGEFINDER_ZOOM_STEP := 0.88
const RANGEFINDER_MAX_RANGE := 9000.0
const RANGE_SAMPLE_INTERVAL := 0.10
const LENS_NEAR := .025

var player: Player
var equipped := ""
var deployed := false
var optics_active := false
var enabled := false
var yaw := 0.0
var pitch := -1.5
var binocular_range := 1000.0
var rangefinder_fov := RANGEFINDER_FOV_DEFAULT
var status := "Carry the rangefinder, then place it on clear floor."
var view_camera: Camera3D
var body: Node3D
var tripod: Node3D
var binocular_model: Node3D
var _held: Node3D
var _binocular_rig: Node3D
var _pan: Node3D
var _elevation: Node3D
var _drag := ""
var _last_hit: Dictionary = {}
var _readouts: Dictionary = {}
var _opaque_meshes: Array[MeshInstance3D] = []
var _compass_card: Node3D
var _compass_needle: Node3D
var _optical_origin: Node3D
var _range_geometry: Array[GeometryInstance3D] = []
var _triangle_cache: Dictionary = {}
var _range_geometry_dirty := true
var _range_sample_age := RANGE_SAMPLE_INTERVAL
var _last_optical_pose := Transform3D.IDENTITY
var _range_return: Dictionary = {}


func setup(owner_player: Player) -> void:
	player = owner_player
	_held = Node3D.new()
	_held.position = Vector3(0, -0.17, -0.75)
	player.camera.add_child(_held)
	body = ImportedAssets.make("portable_rangefinder")
	_held.add_child(body)
	_set_layer(body, 2)
	_optical_origin = body.find_child("OpticalOrigin", true, false) as Node3D
	_binocular_rig = Node3D.new()
	_binocular_rig.position = Vector3(-0.05, -0.16, -0.58)
	player.camera.add_child(_binocular_rig)
	binocular_model = ImportedAssets.make("binoculars")
	_binocular_rig.add_child(binocular_model)
	_set_layer(binocular_model, 2)
	tripod = ImportedAssets.make("rangefinder_tripod")
	add_child(tripod)
	_set_layer(tripod, 8)
	_pan = tripod.find_child("PanPivot", true, false)
	_elevation = tripod.find_child("ElevationPivot", true, false)
	view_camera = Camera3D.new()
	view_camera.near = LENS_NEAR
	view_camera.far = RANGEFINDER_MAX_RANGE
	view_camera.cull_mask = 1
	add_child(view_camera)
	_make_readout(body, "RangeReadout", "range")
	_make_readout(body, "BearingReadout", "bearing")
	_make_readout(body, "ElevationReadout", "elevation")
	_compass_card = body.find_child("RangeCompassCard", true, false) as Node3D
	_compass_needle = body.find_child("RangeCompassNeedle", true, false) as Node3D
	_collect_meshes(body)
	_collect_meshes(tripod)
	_collect_meshes(binocular_model)
	get_tree().node_added.connect(_on_scene_geometry_changed)
	get_tree().node_removed.connect(_on_scene_geometry_changed)
	reset_equipment()


func _collect_meshes(node: Node) -> void:
	if node is MeshInstance3D: _opaque_meshes.append(node)
	for child in node.get_children(): _collect_meshes(child)


func occlusion_distance(camera: Camera3D, pointer: Vector2) -> float:
	if not enabled or optics_active: return INF
	var origin := camera.project_ray_origin(pointer)
	var ray := camera.project_ray_normal(pointer)
	var nearest := INF
	for part in _opaque_meshes:
		if not part.is_visible_in_tree(): continue
		var inverse := part.global_transform.affine_inverse()
		var intersection: Variant = part.get_aabb().intersects_ray(inverse * origin, inverse.basis * ray)
		if intersection is Vector3:
			nearest = minf(nearest, origin.distance_to(part.global_transform * intersection))
	return nearest


func _set_layer(node: Node, layer: int) -> void:
	if node is VisualInstance3D: node.layers = layer
	for child in node.get_children(): _set_layer(child, layer)


func _make_readout(model: Node3D, anchor_name: String, id: String) -> void:
	var anchor := model.find_child(anchor_name, true, false) as Node3D
	if anchor == null: return
	var label := Label3D.new()
	label.font = StationView.mono_font()
	label.font_size = 40
	label.pixel_size = 0.0007
	label.outline_size = 0
	label.modulate = Color("c74328")
	label.layers = 8 if model == tripod else 2
	anchor.add_child(label)
	_readouts[id] = label


func reset_equipment() -> void:
	if deployed:
		lower_optics()
		body.reparent(_held, false)
		body.transform = Transform3D.IDENTITY
		_set_layer(body, 2)
		deployed = false
	equipped = ""
	optics_active = false
	binocular_range = 1000
	rangefinder_fov = RANGEFINDER_FOV_DEFAULT
	yaw = 0
	pitch = -1.5
	_drag = ""
	_range_return.clear()
	_range_sample_age = RANGE_SAMPLE_INTERVAL
	tripod.hide()
	_held.hide()
	_binocular_rig.hide()


func toggle_binoculars() -> void:
	if equipped == "binoculars":
		lower_optics()
		equipped = ""
	else:
		if optics_active: lower_optics()
		equipped = "binoculars"
		toggle_optics()
	Sound.paper()


func stow() -> void:
	lower_optics()
	equipped = ""
	_drag = ""


func toggle_rangefinder() -> void:
	if deployed:
		if optics_active and equipped == "rangefinder":
			lower_optics()
			status = "Rangefinder left on its tripod. R looks through; P picks it up."
		elif within_reach():
			if optics_active: lower_optics()
			equipped = "rangefinder"
			toggle_optics()
		else:
			_fail("Walk closer to the placed rangefinder.")
	else:
		if optics_active: lower_optics()
		equipped = "" if equipped == "rangefinder" else "rangefinder"
		status = "Rangefinder held. P places it on its tripod." if equipped == "rangefinder" else "Rangefinder stowed."
	Sound.paper()


func within_reach() -> bool:
	return deployed and absf(player.global_position.y - tripod.global_position.y) <= Tower.MAX_WALK_STEP and Vector2(player.global_position.x - tripod.global_position.x, player.global_position.z - tripod.global_position.z).length() <= OPERATOR_REACH


func lower_binoculars() -> void:
	if equipped == "binoculars":
		lower_optics()


func toggle_optics() -> void:
	if optics_active:
		lower_optics()
		return
	if equipped != "binoculars":
		if not deployed:
			_fail("Place the rangefinder with P before using its eyepiece.")
			return
		if not within_reach():
			_fail("Walk closer to the placed rangefinder.")
			return
		equipped = "rangefinder"
	optics_active = true
	player.optics_active = true
	_update_camera()
	view_camera.make_current()
	if equipped == "rangefinder": status = "Rangefinder sight. R leaves it in place; P picks it up."
	Sound.click()


func lower_optics() -> void:
	if equipped == "binoculars":
		equipped = ""
		_binocular_rig.hide()
	optics_active = false
	player.optics_active = false
	player.camera.make_current()
	_update_readouts()


func deploy() -> bool:
	if deployed: return pick_up()
	if equipped != "rangefinder":
		return _fail("Use R to equip the rangefinder before placing it.")
	lower_optics()
	var post := player.post
	var operator := post.world_to_post(player.global_position) if post != null else player.global_position
	var operator_floor := Tower.flat_floor_height(Vector2(operator.x, operator.z), operator.y)
	if is_nan(operator_floor):
		return _fail("Stand on a level floor before placing the tripod.")
	var forward := -player.global_transform.basis.z
	var at := player.global_position + forward * 0.9
	at = post.world_to_post(at) if post != null else at
	var placement_bounds := Tower.PLAY_BOUNDS.grow(-TRIPOD_CLEARANCE - 0.05)
	at.x = clampf(at.x, placement_bounds.position.x, placement_bounds.end.x)
	at.z = clampf(at.z, placement_bounds.position.y, placement_bounds.end.y)
	var floor_point := Vector2(at.x, at.z)
	# All three feet need the operator's current deck. Sampling the footprint
	# also keeps legs away from the stair opening and the guarded roof edge.
	for east in [-TRIPOD_CLEARANCE, 0.0, TRIPOD_CLEARANCE]:
		for north in [-TRIPOD_CLEARANCE, 0.0, TRIPOD_CLEARANCE]:
			var support := Tower.flat_floor_height(floor_point + Vector2(east, north), operator_floor)
			if is_nan(support) or not is_equal_approx(support, operator_floor):
				return _fail("The tripod needs clear, level floor under every foot. Step away from the stairs or roof opening.")
	at.y = operator_floor
	if is_equal_approx(operator_floor, Tower.FLOOR_Y):
		var furniture: Array[Rect2] = [
			Tower.TABLE_FOOTPRINT.grow(TRIPOD_CLEARANCE),
			Rect2(1.75, 1.6, 3.15, 2.15).grow(TRIPOD_CLEARANCE),
			Tower.CARD_PRINTER_FOOTPRINT.grow(TRIPOD_CLEARANCE),
			Rect2(-5.5, 2.75, 11.0, 1.25),
		]
		for footprint in furniture:
			if footprint.has_point(floor_point):
				return _fail("No clear floor in front. Step away from the furniture before placing the tripod.")
	tripod.global_position = post.post_to_world(at) if post != null else at
	yaw = fposmod(-rad_to_deg(player.rotation.y), 360)
	pitch = clampf(rad_to_deg(player.camera.rotation.x), -35, 20)
	_pan.rotation.y = -deg_to_rad(yaw)
	_elevation.rotation.x = deg_to_rad(pitch)
	body.reparent(_elevation, false)
	body.transform = Transform3D.IDENTITY
	_set_layer(body, 8)
	deployed = true
	_update_camera()
	_update_readouts()
	tripod.show()
	_held.hide()
	Sound.click()
	status = "Rangefinder placed. Click its eyepiece or press R to look through; P picks it up."
	return true


func pick_up() -> bool:
	if not deployed: return false
	if not within_reach():
		return _fail("Approach the tripod to pick up the rangefinder.")
	lower_optics()
	body.reparent(_held, false)
	body.transform = Transform3D.IDENTITY
	_set_layer(body, 2)
	deployed = false
	equipped = "rangefinder"
	_sync_held_aim()
	_update_readouts()
	tripod.hide()
	_held.show()
	status = "Rangefinder picked up. P places it again; R stows it."
	Sound.paper()
	return true


func note_range() -> void:
	if equipped == "binoculars":
		Game.note_reading("estimated_range", binocular_range, "Binocular estimate", "m")
	else:
		_refresh_live_range(true)
		var reading := measurement_snapshot()
		if not bool(reading.has_return):
			_fail("No range return. Place the instrument and aim at a visible surface before recording.")
			return
		Game.note_range(float(reading.range))
	Sound.paper()


func bearing() -> float:
	var aim := yaw if deployed or player == null else fposmod(-rad_to_deg(player.rotation.y), 360.0)
	return fposmod(snappedf(aim, 0.1), 360.0)


func note_bearing() -> void:
	Game.note_bearing(float(measurement_snapshot().azimuth))
	Sound.paper()


func note_elevation() -> void:
	Game.note_reading("elevation", float(measurement_snapshot().elevation), "Elevation", "deg")
	Sound.paper()


## One snapshot feeds the glass, exterior windows and recorded observations.
## Ground range is measured from the objective to the nearest visible surface.
func measurement_snapshot() -> Dictionary:
	var azimuth := bearing()
	_refresh_live_range()
	var has_return := not _range_return.is_empty()
	var distance: Variant = snappedf(float(_range_return.range), 1.0) if has_return else null
	var actual_pitch := pitch if deployed or player == null else rad_to_deg(player.camera.rotation.x)
	var elevation := snappedf(actual_pitch, 0.01)
	if is_zero_approx(elevation): elevation = 0.0
	return {"azimuth": azimuth, "range": distance, "elevation": elevation,
		"has_return": has_return, "slant_range": _range_return.get("slant_range"),
		"hit_position": _range_return.get("position"),
		"text": {"azimuth": "%05.1f" % azimuth, "range": "%04d" % int(distance) if has_return else "----", "elevation": "%+06.2f" % elevation}}


func optical_magnification() -> float:
	var source_fov := player.camera.fov if player != null else Player.FOV_NORMAL
	return tan(deg_to_rad(source_fov * .5)) / tan(deg_to_rad(view_camera.fov * .5))


func _sync_held_aim() -> void:
	if deployed or player == null:
		return
	yaw = fposmod(-rad_to_deg(player.rotation.y), 360.0)
	pitch = rad_to_deg(player.camera.rotation.x)


func _update_readouts() -> void:
	var aim := yaw if deployed or player == null else fposmod(-rad_to_deg(player.rotation.y), 360.0)
	# Counter-rotate the magnetic card: its local -Z north stays aligned with
	# world north while the rangefinder and its fixed index traverse beneath it.
	if _compass_card != null: _compass_card.rotation.y = deg_to_rad(aim)
	if _compass_needle != null: _compass_needle.rotation.y = deg_to_rad(aim)
	var reading := measurement_snapshot()
	if _readouts.has("range"): (_readouts.range as Label3D).text = "%s m" % str(reading.text.range) if bool(reading.has_return) else "----"
	if _readouts.has("bearing"): (_readouts.bearing as Label3D).text = "%s°" % str(reading.text.azimuth)
	if _readouts.has("elevation"): (_readouts.elevation as Label3D).text = "%s°" % str(reading.text.elevation)


func aim_mouse(event: InputEventMouseMotion) -> void:
	var fine := 0.007 if event.shift_pressed else 0.035
	if deployed and equipped == "rangefinder":
		yaw = fposmod(yaw + event.relative.x * fine, 360)
		pitch = clampf(pitch - event.relative.y * fine, -35, 20)
		_sync_tripod()
	else:
		player.look_heading(fposmod(-rad_to_deg(player.rotation.y) + event.relative.x * fine, 360), clampf(rad_to_deg(player.camera.rotation.x) - event.relative.y * fine, -60, 60))
	_update_camera()


func optical_input(event: InputEventMouse) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			var field := ""
			if equipped == "rangefinder":
				field = RangingOverlay.reading_at(event.position, get_viewport().get_visible_rect().size)
			match field:
				"azimuth": note_bearing()
				"elevation": note_elevation()
				_: note_range()
		elif event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var direction := 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
			if equipped == "binoculars": binocular_range = clampf(binocular_range + direction * 50, 100, 4000)
			else:
				rangefinder_fov = clampf(rangefinder_fov * pow(RANGEFINDER_ZOOM_STEP, direction), RANGEFINDER_FOV_MIN, RANGEFINDER_FOV_MAX)
				_update_camera()


func _process(_delta: float) -> void:
	if player == null: return
	_range_sample_age += _delta
	_sync_held_aim()
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT): _drag = ""
	if not enabled and optics_active: lower_optics()
	if optics_active and equipped == "rangefinder" and not within_reach(): lower_optics()
	_held.visible = enabled and equipped == "rangefinder" and not deployed and not optics_active
	_binocular_rig.visible = enabled and equipped == "binoculars" and not optics_active
	if deployed: body.visible = true
	player.optics_active = enabled and optics_active
	if optics_active:
		_update_camera()
		view_camera.make_current()
	_update_readouts()


func _update_camera() -> void:
	if deployed and equipped == "rangefinder":
		if _optical_origin == null: return
		view_camera.global_transform = _optical_origin.global_transform
	else:
		view_camera.global_transform = player.camera.get_camera_transform()
		_sync_held_aim()
	view_camera.fov = Player.FOV_BINOCULARS if equipped == "binoculars" else rangefinder_fov
	if optics_active and RenderingServer.get_current_rendering_method() == "gl_compatibility":
		view_camera.near = _optical_clip_distance()


## WebGL depth precision can lose a window or a roof trim at a kilometre.
## Discard only a demonstrably empty volume. If even a corner could contain
## a nearby surface, keep the original close clip. The ray always starts at
## the lens, including while the sight is stowed or the view changes.
func _optical_clip_distance() -> float:
	if _range_geometry_dirty: _refresh_range_geometry()
	var depth := 2.5
	var h := depth * tan(deg_to_rad(view_camera.fov * .5))
	var w := h * view_camera.get_viewport().get_visible_rect().size.aspect()
	var bounds := view_camera.global_transform * AABB(Vector3(-w, -h, -depth), Vector3(2 * w, 2 * h, depth))
	for part in _range_geometry:
		if not is_instance_valid(part): continue
		if not part.is_visible_in_tree() or part.layers & view_camera.cull_mask == 0: continue
		if absf(part.global_basis.determinant()) < .000001: continue
		var local := part.global_transform.affine_inverse() * bounds
		if local.intersects(part.get_aabb()): return LENS_NEAR
	return depth


func hit_test(camera: Camera3D, pointer: Vector2, allow_outside: bool = false) -> Dictionary:
	if not enabled or optics_active: return {}
	if allow_outside and _drag != "": return _last_hit
	var best: Dictionary = {}
	var names := ["ZoomCoarseWheel", "ZoomFineWheel", "RecordRangeButton", "RangeReadout", "BearingReadout", "ElevationReadout", "Eyepiece", "CarryHandle"]
	var roots: Array[Node3D] = []
	if deployed or equipped == "rangefinder": roots.append(body)
	if deployed:
		names.append_array(["PanCoarseWheel", "PanFineWheel", "ElevationCoarseWheel", "ElevationFineWheel"])
		roots.append(tripod)
	if equipped == "binoculars": roots.append(binocular_model)
	for model in roots:
		for id: String in names:
			var marker := model.find_child(id + "Hit", true, false) as Node3D
			if marker == null and id in ["RangeReadout", "BearingReadout", "ElevationReadout"]:
				marker = model.find_child(id, true, false) as Node3D
			if marker == null: continue
			var radius := 0.08 if "Coarse" in id else 0.045
			if id == "Eyepiece": radius = 0.11 if model == binocular_model else 0.085
			var origin := camera.project_ray_origin(pointer)
			var ray := camera.project_ray_normal(pointer)
			if id != "CarryHandle" and ray.dot(marker.global_transform.basis.z) >= 0: continue
			var distance := 0.0
			var score := 0.0
			if id in ["RangeReadout", "BearingReadout", "ElevationReadout"]:
				var dimensions := BODY_READOUT_SIZE
				var half := dimensions * 0.5
				var inverse := marker.global_transform.affine_inverse()
				var local_origin := inverse * origin
				var local_ray := inverse.basis * ray
				if local_ray.z >= -0.00001: continue
				var depth := -local_origin.z / local_ray.z
				var point := local_origin + local_ray * depth
				if depth <= 0.0 or not Rect2(-half, dimensions).has_point(Vector2(point.x, point.y)): continue
				distance = origin.distance_to(marker.global_transform * point)
				score = Vector2(point.x / half.x, point.y / half.y).length_squared()
			else:
				var offset := origin - marker.global_position
				var b := ray.dot(offset)
				var discriminant := b * b - (offset.length_squared() - radius * radius)
				if discriminant < 0: continue
				distance = -b - sqrt(discriminant)
				var perpendicular := maxf(offset.length_squared() - b * b, 0.0)
				score = perpendicular / (radius * radius)
			var preferred := best.is_empty() or distance < float(best.distance) - 0.15
			if not best.is_empty() and absf(distance - float(best.distance)) <= 0.15:
				preferred = score < float(best.score)
			if distance > 0 and distance < 3.2 and preferred:
				var prompt: String = str({"Eyepiece": "Look through the eyepiece" if deployed or model == binocular_model else "Place the rangefinder with P before looking through", "RecordRangeButton": "Record the live range reading", "RangeReadout": "Record the live range reading", "BearingReadout": "Record the rangefinder compass bearing", "ElevationReadout": "Record the rangefinder elevation", "CarryHandle": "Pick up the rangefinder"}.get(id, id.replace("Wheel", " wheel").replace("Coarse", " coarse").replace("Fine", " fine")))
				best = {"id": id, "position": pointer, "distance": distance, "score": score, "model": model, "screen_center": camera.unproject_position(marker.global_position), "prompt": prompt}
	return best


func handle_pointer(event: InputEventMouse, hit: Dictionary) -> void:
	var id := str(hit.get("id", _drag))
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if not event.pressed:
				_drag = ""
				return
			match id:
				"Eyepiece": toggle_optics()
				"CarryHandle":
					if deployed: pick_up()
				"RecordRangeButton", "RangeReadout": note_range()
				"BearingReadout": note_bearing()
				"ElevationReadout": note_elevation()
				_:
					_drag = id
					_last_hit = hit
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_adjust(id, 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0)
	elif event is InputEventMouseMotion and _drag != "":
		_adjust(_drag, (event.relative.x - event.relative.y) / 12.0)


func is_dragging() -> bool:
	return _drag != ""


func cancel_drag() -> void:
	_drag = ""
	_last_hit.clear()


func _adjust(id: String, amount: float) -> void:
	var fine := "Fine" in id
	match id:
		"ZoomCoarseWheel", "ZoomFineWheel": rangefinder_fov = clampf(rangefinder_fov * pow(0.98 if fine else RANGEFINDER_ZOOM_STEP, amount), RANGEFINDER_FOV_MIN, RANGEFINDER_FOV_MAX)
		"PanCoarseWheel", "PanFineWheel": yaw = fposmod(yaw + amount * (0.1 if fine else 5.0), 360)
		"ElevationCoarseWheel", "ElevationFineWheel": pitch = clampf(pitch + amount * (0.1 if fine else 3.0), -35, 20)
	var pivot := body.find_child(id, true, false) as Node3D
	if pivot == null: pivot = tripod.find_child(id, true, false) as Node3D
	if pivot != null: pivot.rotation.z += amount * 0.25
	if deployed:
		_sync_tripod()
	elif id.begins_with("Pan") or id.begins_with("Elevation"):
		player.look_heading(yaw, pitch)
	_update_readouts()
	if optics_active: _update_camera()
	Sound.click()


func _sync_tripod() -> void:
	_pan.rotation.y = -deg_to_rad(yaw)
	_elevation.rotation.x = deg_to_rad(pitch)


func _on_scene_geometry_changed(node: Node) -> void:
	if node is MeshInstance3D or node is MultiMeshInstance3D:
		_range_geometry_dirty = true


func _refresh_range_geometry() -> void:
	_range_geometry.clear()
	_collect_range_geometry(get_parent())
	var live_meshes := {}
	for part in _range_geometry:
		var mesh: Mesh = part.mesh if part is MeshInstance3D else part.multimesh.mesh
		live_meshes[mesh] = true
	for mesh: Mesh in _triangle_cache.keys():
		if not live_meshes.has(mesh): _triangle_cache.erase(mesh)
	_range_geometry_dirty = false
	_range_sample_age = RANGE_SAMPLE_INTERVAL


func _collect_range_geometry(node: Node) -> void:
	if node is MeshInstance3D and node.mesh != null:
		_range_geometry.append(node)
	elif node is MultiMeshInstance3D and node.multimesh != null and node.multimesh.mesh != null:
		_range_geometry.append(node)
	for child in node.get_children(): _collect_range_geometry(child)


func _refresh_live_range(force: bool = false) -> void:
	if not deployed or _optical_origin == null:
		_range_return.clear()
		return
	var pose := _optical_origin.global_transform
	if not force and not _range_geometry_dirty and _range_sample_age < RANGE_SAMPLE_INTERVAL and pose.is_equal_approx(_last_optical_pose):
		return
	if _range_geometry_dirty: _refresh_range_geometry()
	_range_return.clear()
	_last_optical_pose = pose
	_range_sample_age = 0.0
	var origin := pose.origin
	var direction := -pose.basis.z.normalized()
	var begin := origin + direction * LENS_NEAR
	var end := origin + direction * RANGEFINDER_MAX_RANGE
	var closest := RANGEFINDER_MAX_RANGE
	for candidate in _range_geometry:
		if not is_instance_valid(candidate): continue
		var part := candidate as GeometryInstance3D
		if not part.is_visible_in_tree() or part.layers & view_camera.cull_mask == 0: continue
		var mesh: Mesh = part.mesh if part is MeshInstance3D else part.multimesh.mesh
		if not _range_surface_is_opaque(part, mesh): continue
		var transforms: Array[Transform3D] = []
		if part is MultiMeshInstance3D:
			var multi: MultiMesh = part.multimesh
			var inverse := part.global_transform.affine_inverse()
			var bounds: AABB = multi.get_meta("instance_aabb") if multi.has_meta("instance_aabb") else multi.get_aabb()
			if bounds.intersects_segment(inverse * begin, inverse * end) == null: continue
			var count: int = multi.instance_count if multi.visible_instance_count < 0 else mini(multi.instance_count, multi.visible_instance_count)
			var authored: Array = multi.get_meta("instance_transforms", [])
			for index in count:
				var instance: Transform3D = authored[index] if index < authored.size() else multi.get_instance_transform(index)
				transforms.append(part.global_transform * instance)
		else:
			transforms.append(part.global_transform)
		for transform: Transform3D in transforms:
			if absf(transform.basis.determinant()) < 0.000001: continue
			var inverse := transform.affine_inverse()
			var local_begin := inverse * begin
			var local_end := inverse * end
			if mesh.get_aabb().intersects_segment(local_begin, local_end) == null: continue
			if not _triangle_cache.has(mesh): _triangle_cache[mesh] = mesh.generate_triangle_mesh()
			var triangles: TriangleMesh = _triangle_cache[mesh]
			if triangles == null: continue
			# A normalized ray preserves centimetre-scale near hits even when the
			# instrument's full range spans kilometres. Clip the result in world space.
			var hit := triangles.intersect_ray(local_begin, (local_end - local_begin).normalized())
			if hit.is_empty(): continue
			var point: Vector3 = transform * (hit.position as Vector3)
			var distance := origin.distance_to(point)
			if distance >= closest: continue
			closest = distance
			_range_return = {"position": point, "slant_range": distance,
				"range": Vector2(point.x - origin.x, point.z - origin.z).length()}


func _range_surface_is_opaque(part: GeometryInstance3D, mesh: Mesh) -> bool:
	for surface in mesh.get_surface_count():
		var material: Material = part.get_active_material(surface) if part is MeshInstance3D else part.material_override
		if material == null: material = mesh.surface_get_material(surface)
		if material is BaseMaterial3D and material.transparency in [BaseMaterial3D.TRANSPARENCY_ALPHA, BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS]:
			return false
	return true


func _fail(message: String) -> bool:
	status = message
	error_occurred.emit(message)
	return false
