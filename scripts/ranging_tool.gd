class_name RangingTool
extends Node3D
## Portable stereo optics. Every visible control is part of an authored prop.

const OPERATOR_REACH := 1.4
const TRIPOD_CLEARANCE := 0.4
const BODY_READOUT_SIZE := Vector2(0.145, 0.046)
const RANGEFINDER_FOV_DEFAULT := 4.0
const RANGEFINDER_FOV_MIN := 2.0
const RANGEFINDER_FOV_MAX := 12.0
const RANGEFINDER_ZOOM_STEP := 0.88

var player: Player
var equipped := ""
var deployed := false
var optics_active := false
var enabled := false
var yaw := 0.0
var pitch := -1.5
var drum := 1000.0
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


func setup(owner_player: Player) -> void:
	player = owner_player
	_held = Node3D.new()
	_held.position = Vector3(0, -0.17, -0.75)
	player.camera.add_child(_held)
	body = ImportedAssets.make("portable_rangefinder")
	_held.add_child(body)
	_set_layer(body, 2)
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
	view_camera.near = 0.25
	view_camera.far = 9000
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
	drum = 1000
	binocular_range = 1000
	rangefinder_fov = RANGEFINDER_FOV_DEFAULT
	yaw = 0
	pitch = -1.5
	_drag = ""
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
			status = "Walk closer to the placed rangefinder."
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
			status = "Place the rangefinder with P before using its eyepiece."
			return
		if not within_reach():
			status = "Walk closer to the placed rangefinder."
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
		status = "Use R to equip the rangefinder before placing it."
		return false
	lower_optics()
	var post := player.post
	var operator := post.world_to_post(player.global_position) if post != null else player.global_position
	var operator_floor := Tower.flat_floor_height(Vector2(operator.x, operator.z), operator.y)
	if is_nan(operator_floor):
		status = "Stand on a level floor before placing the tripod."
		return false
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
				status = "The tripod needs clear, level floor under every foot. Step away from the stairs or roof opening."
				return false
	at.y = operator_floor
	if is_equal_approx(operator_floor, Tower.FLOOR_Y):
		var furniture: Array[Rect2] = [
			Tower.TABLE_FOOTPRINT.grow(TRIPOD_CLEARANCE),
			Rect2(1.75, 1.6, 3.15, 2.15).grow(TRIPOD_CLEARANCE),
			Rect2(-5.2, 2.05, 1.1, 1.35).grow(TRIPOD_CLEARANCE),
			Rect2(-5.5, 2.75, 11.0, 1.25),
		]
		for footprint in furniture:
			if footprint.has_point(floor_point):
				status = "No clear floor in front. Step away from the furniture before placing the tripod."
				return false
	tripod.global_position = post.post_to_world(at) if post != null else at
	yaw = fposmod(-rad_to_deg(player.rotation.y), 360)
	pitch = clampf(rad_to_deg(player.camera.rotation.x), -35, 20)
	_pan.rotation.y = -deg_to_rad(yaw)
	_elevation.rotation.x = deg_to_rad(pitch)
	body.reparent(_elevation, false)
	body.transform = Transform3D.IDENTITY
	_set_layer(body, 8)
	deployed = true
	_update_readouts()
	tripod.show()
	_held.hide()
	Sound.click()
	toggle_optics()
	return true


func pick_up() -> bool:
	if not deployed: return false
	if not within_reach():
		status = "Approach the tripod to pick up the rangefinder."
		return false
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
		Game.note_range(float(measurement_snapshot().range))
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
## Range is the manually set coincidence drum, never a hidden true-distance fix.
func measurement_snapshot() -> Dictionary:
	var azimuth := bearing()
	var distance := snappedf(drum, 1.0)
	var actual_pitch := pitch if deployed or player == null else rad_to_deg(player.camera.rotation.x)
	var elevation := snappedf(actual_pitch, 0.01)
	if is_zero_approx(elevation): elevation = 0.0
	return {"azimuth": azimuth, "range": distance, "elevation": elevation,
		"text": {"azimuth": "%05.1f" % azimuth, "range": "%04d" % int(distance), "elevation": "%+06.2f" % elevation}}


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
	if _readouts.has("range"): (_readouts.range as Label3D).text = "%s m" % str(reading.text.range)
	if _readouts.has("bearing"): (_readouts.bearing as Label3D).text = "%s°" % str(reading.text.azimuth)
	if _readouts.has("elevation"): (_readouts.elevation as Label3D).text = "%s°" % str(reading.text.elevation)


func true_range() -> float:
	var origin := view_camera.global_position
	var direction := -view_camera.global_transform.basis.z
	if direction.y >= -0.0001: return INF
	var point := origin + direction * (origin.y / -direction.y)
	return Vector2(point.x, point.z).length()


func split_offset() -> float:
	var actual := true_range()
	var discrepancy := 250000.0 * (1.0 / drum - (0.0 if is_inf(actual) else 1.0 / actual))
	var projection := tan(deg_to_rad(RANGEFINDER_FOV_DEFAULT * .5)) / tan(deg_to_rad(rangefinder_fov * .5))
	return clampf(discrepancy * projection, -210, 210)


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
			elif event.shift_pressed: _adjust("RangeFineWheel", direction)
			elif event.ctrl_pressed: _adjust("RangeCoarseWheel", direction)
			else:
				rangefinder_fov = clampf(rangefinder_fov * pow(RANGEFINDER_ZOOM_STEP, direction), RANGEFINDER_FOV_MIN, RANGEFINDER_FOV_MAX)
				_update_camera()


func _process(_delta: float) -> void:
	if player == null: return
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
		view_camera.global_transform = body.global_transform
		view_camera.global_position += -body.global_transform.basis.z * 0.50
	else:
		view_camera.global_transform = player.camera.get_camera_transform()
		_sync_held_aim()
	view_camera.fov = Player.FOV_BINOCULARS if equipped == "binoculars" else rangefinder_fov


func hit_test(camera: Camera3D, pointer: Vector2, allow_outside: bool = false) -> Dictionary:
	if not enabled or optics_active: return {}
	if allow_outside and _drag != "": return _last_hit
	var best: Dictionary = {}
	var names := ["RangeCoarseWheel", "RangeFineWheel", "MeasureButton", "RangeReadout", "BearingReadout", "ElevationReadout", "Eyepiece", "CarryHandle"]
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
				var prompt: String = str({"Eyepiece": "Look through the eyepiece" if deployed or model == binocular_model else "Place the rangefinder with P before looking through", "MeasureButton": "Record the range reading", "RangeReadout": "Record the range reading", "BearingReadout": "Record the rangefinder compass bearing", "ElevationReadout": "Record the rangefinder elevation", "CarryHandle": "Pick up the rangefinder"}.get(id, id.replace("Wheel", " wheel").replace("Coarse", " coarse").replace("Fine", " fine")))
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
				"MeasureButton", "RangeReadout": note_range()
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
		"RangeCoarseWheel", "RangeFineWheel": drum = clampf(drum + amount * (1.0 if fine else 25.0), 100, 4000)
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
	Sound.click()


func _sync_tripod() -> void:
	_pan.rotation.y = -deg_to_rad(yaw)
	_elevation.rotation.x = deg_to_rad(pitch)
