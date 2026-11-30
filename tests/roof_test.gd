extends Node3D
## Exercise the same continuous movement used by WASD, across both decks.

const STEP := 0.05
var _failures: PackedStringArray = []
var _main: Node
var _player: Player
var _ranging: RangingTool


func _ready() -> void:
	await _run()
	await Sound.shutdown()
	if _failures.is_empty():
		print("ROOF TEST PASSED")
		get_tree().quit(0)
	else:
		for failure in _failures:
			printerr("FAILED: " + failure)
		print("ROOF TEST FAILED (%d)" % _failures.size())
		get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _walk_to(target: Vector2, label: String, vertical_direction: int = 0) -> bool:
	var count := 0
	var smooth := true
	var camera_tracks := true
	var monotonic := true
	while Vector2(_player.position.x, _player.position.z).distance_to(target) > 0.0001 and count < 1600:
		var offset := target - Vector2(_player.position.x, _player.position.z)
		var step := offset.normalized() * minf(STEP, offset.length())
		var before := _player.position
		if not _player.walk_step(Vector3(step.x, 0, step.y)):
			_check(false, label + ": actual walking path was blocked at " + str(before))
			return false
		smooth = smooth and absf(_player.position.y - before.y) < 0.10
		camera_tracks = camera_tracks and is_equal_approx(_player.camera.global_position.y, _player.global_position.y + Player.EYE_HEIGHT)
		if vertical_direction > 0:
			monotonic = monotonic and _player.position.y >= before.y - 0.0001
		elif vertical_direction < 0:
			monotonic = monotonic and _player.position.y <= before.y + 0.0001
		count += 1
	_check(count < 1600 and count > 0, label + ": repeated runtime walking reaches the destination")
	_check(smooth and monotonic, label + ": height changes continuously in the intended direction")
	_check(camera_tracks, label + ": eye height tracks the body without a camera teleport")
	return count < 1600


func _check_authored_stairs() -> void:
	var room: Node3D = _main.tower.get_node_or_null("AuthoredObservationRoom")
	_check(room != null, "the observation room is the imported authored model")
	if room == null:
		return
	var stairs := room.find_child("ObservationRoofStairs", true, false) as Node3D
	_check(stairs != null and ImportedAssets.first_mesh(stairs) != null, "stairs contain authored imported mesh geometry")
	var expected := {
		"StairBaseAnchor": Vector3(Tower.stair_base().x, Tower.FLOOR_Y, Tower.stair_base().y),
		"StairTopAnchor": Vector3(Tower.stair_top().x, Tower.ROOF_Y, Tower.stair_top().y),
		"RoofDeckAnchor": Vector3(0, Tower.ROOF_Y, 0),
	}
	for anchor_name: String in expected:
		var anchor := room.find_child(anchor_name, true, false) as Node3D
		_check(anchor != null and anchor.global_position.distance_to(expected[anchor_name]) < 0.005, "imported " + anchor_name + " agrees with continuous walking geometry")
	if stairs != null:
		var stair_faces := _asset_faces(stairs)
		var bounds := _face_bounds(stair_faces)
		_check(bounds.position.y <= Tower.FLOOR_Y + Tower.MAX_WALK_STEP and bounds.end.y >= Tower.ROOF_Y - 0.005, "authored stair meshes span the actual lower floor and roof")
		var table: Node3D = _main.tower.map_table_model
		var table_bounds := _face_bounds(_asset_faces(table))
		var base_z := Tower.stair_base().y
		var approach := _face_bounds(stair_faces, 2, base_z - 0.25, base_z + 0.25)
		_check(bounds.position.x - table_bounds.end.x >= 2.5, "the wall-side table leaves a broad central aisle beside the stair rail")
		_check(Tower.PLAY_BOUNDS.end.x - approach.end.x >= 1.1 - 0.005, "stair rail hardware does not consume the eastern approach")
		var workshop: WorkshopControls = _main.workshop
		var default_tilt := workshop.tilt_degrees
		for tilt: float in [WorkshopControls.MIN_TILT, WorkshopControls.MAX_TILT]:
			workshop.set_tilt(tilt)
			var tilted_bounds := _face_bounds(_asset_faces(table))
			_check(bounds.position.x - tilted_bounds.end.x >= 2.5, "the central aisle stays clear at the %.0f-degree tilt stop" % tilt)
			# Check the actual room envelope, rather than the former smaller
			# deck's outline. Keep explicit margins throughout the hinge travel.
			var wall_gap := tilted_bounds.position.x - Tower.ROOF_BOUNDS.position.x
			var ceiling_gap := Tower.ROOF_UNDERSIDE_Y - tilted_bounds.end.y
			_check(wall_gap >= .15, "the tilted deck keeps 15cm west-wall clearance at %.0f degrees (%.1fcm)" % [tilt, wall_gap*100])
			_check(ceiling_gap >= .60, "the tilted deck keeps 60cm ceiling clearance at %.0f degrees (%.1fcm)" % [tilt, ceiling_gap*100])
		workshop.set_tilt(default_tilt)
	var base := room.find_child("StairBaseAnchor", true, false) as Node3D
	if base != null:
		_check(Tower.PLAY_BOUNDS.end.x - base.global_position.x >= 1.3 - 0.005, "the imported stair base leaves at least1.3m for the eastern foot approach")


func _asset_faces(root: Node3D) -> PackedVector3Array:
	var result := PackedVector3Array()
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mesh.owner == null:
			continue # The live paper viewport is not part of the authored frame.
		for vertex: Vector3 in mesh.mesh.get_faces():
			result.append(mesh.to_global(vertex))
	_check(not result.is_empty(), "clearance measurement uses authored meshes from " + str(root.name))
	return result


func _face_bounds(faces: PackedVector3Array, axis: int = -1, lower: float = 0, upper: float = 0) -> AABB:
	var result := AABB()
	var first := true
	for i in range(0, faces.size(), 3):
		var polygon := PackedVector3Array([faces[i], faces[i + 1], faces[i + 2]])
		if axis >= 0:
			polygon = _clip_axis(_clip_axis(polygon, axis, lower, true), axis, upper, false)
		for vertex: Vector3 in polygon:
			result = AABB(vertex, Vector3.ZERO) if first else result.expand(vertex)
			first = false
	_check(not first, "the clearance corridor intersects authored geometry")
	return result


func _clip_axis(polygon: PackedVector3Array, axis: int, limit: float, keep_greater: bool) -> PackedVector3Array:
	var result := PackedVector3Array()
	if polygon.is_empty():
		return result
	var previous := polygon[polygon.size() - 1]
	var previous_inside := previous[axis] >= limit if keep_greater else previous[axis] <= limit
	for current: Vector3 in polygon:
		var inside := current[axis] >= limit if keep_greater else current[axis] <= limit
		if inside != previous_inside:
			result.append(previous.lerp(current, (limit - previous[axis]) / (current[axis] - previous[axis])))
		if inside:
			result.append(current)
		previous = current
		previous_inside = inside
	return result


func _side_direction(ascent: Vector2) -> Vector2:
	var side := Vector2(-ascent.y, ascent.x)
	var half_width := absf(side.x) * Tower.STAIRS_RECT.size.x * 0.5 + absf(side.y) * Tower.STAIRS_RECT.size.y * 0.5
	if not Tower.PLAY_BOUNDS.has_point(Tower.STAIRS_RECT.get_center() + side * (half_width + 0.1)):
		side = -side
	return side


func _edge_projection(rect: Rect2, direction: Vector2) -> float:
	return rect.get_center().dot(direction) + (absf(direction.x) * rect.size.x + absf(direction.y) * rect.size.y) * 0.5


func _pointer_to(target: Vector3) -> Vector2:
	var direction := target - _player.camera.global_position
	_player.look_heading(rad_to_deg(atan2(direction.x, -direction.z)), rad_to_deg(asin(direction.normalized().y)))
	return _player.camera.unproject_position(target)


func _check_roof_occlusion() -> void:
	var point := _pointer_to(_main.mechanical_radio.control_position("TransmitButton"))
	var raw: Dictionary = _main.mechanical_radio.hit_test(_player.camera, point)
	_check(not raw.is_empty(), "the downstairs radio is aligned behind the opaque roof deck in this regression")
	var routed: Dictionary = _main.mechanism_at(point)
	_check(routed.is_empty(), "the roof deck blocks actual pointer actions on downstairs equipment")
	var paper: WorldSurface = _main.surfaces.map
	var paper_point := paper.to_global(Vector3(paper.physical_size.x * 0.4, paper.physical_size.y * 0.4, 0))
	point = _pointer_to(paper_point)
	_check(not paper.ray_projection(_player.camera, point).is_empty(), "the plotting paper is aligned below the opaque roof in this regression")
	var surface: Dictionary = _main.surface_at(point)
	_check(surface.get("surface") != paper, "roof traversal cannot edit plotting paper through the deck")
	var drop: Dictionary = _main.card_drag._drop_target(_player.camera, point)
	_check(str(drop.get("mount", "")) not in ["map", "radio"], "a dragged reference cannot be placed on equipment through the opaque roof")
	var opening := Tower.ROOF_OPENING.get_center()
	point = _pointer_to(Vector3(opening.x, Tower.ROOF_Y, opening.y))
	_check(is_inf(float(_main._deck_distance(point))), "a legitimate ray through the actual stair opening is not blocked as solid roof")
	# Move along the real roof so both downstairs wall controls are within the
	# usual reach limit; an out-of-range miss would not prove occlusion.
	if not _walk_to(Vector2(Tower.PLAY_BOUNDS.position.x * 0.4, 0), "walking above the downstairs wall controls"):
		return
	for station_id: String in ["clock_note", "card_print"]:
		var station: Dictionary = {}
		for candidate: Dictionary in _main.tower.stations:
			if str(candidate.id) == station_id:
				station = candidate
				break
		_check(not station.is_empty(), "downstairs wall hotspot exists: " + station_id)
		if station.is_empty():
			continue
		var target: Vector3 = station.pos
		point = _pointer_to(target)
		_check(_player.camera.global_position.distance_to(target) < 6.5 and is_finite(float(_main._deck_distance(point))), "roof lies in front of the otherwise reachable " + station_id)
		_check(_main._hovered_station(point).is_empty(), "roof blocks the downstairs world hotspot: " + station_id)
	_walk_to(Vector2.ZERO, "returning from the roof occlusion checks")


func _run() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	_main.voice_persistent = false
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	TestSession.start(0, _main)
	Game.paused = true
	_player = _main.player
	_ranging = _main.ranging
	_check_authored_stairs()
	_player.active = false # The test supplies the same walk_step calls as WASD.
	var stairs := Tower.STAIRS_RECT
	var ascent := (Tower.stair_top() - Tower.stair_base()).normalized()
	var side := _side_direction(ascent)
	var half_width := absf(side.x) * stairs.size.x * 0.5 + absf(side.y) * stairs.size.y * 0.5
	var foot := Tower.stair_base() - ascent * 0.8
	var landing := Tower.stair_top() + ascent * 0.3
	var roof_centre := Vector2.ZERO

	# Start beside the middle of the stairs: a side approach must not snap the
	# observer1.8m up to a disconnected tread, or up through the roof opening.
	var side_entry := stairs.get_center() + side * (half_width + 0.1)
	_player.position = Vector3(side_entry.x, Tower.FLOOR_Y, side_entry.y)
	var beside := _player.transform
	_check(not _player.walk_step(Vector3(-side.x * 0.2, 0, -side.y * 0.2)) and _player.transform.is_equal_approx(beside), "walking into the middle of the stair side cannot teleport to its height")
	_check(is_nan(Tower.walk_height(stairs.get_center(), Tower.FLOOR_Y)), "the middle stair height is disconnected from the room floor")
	_check(is_equal_approx(Tower.walk_height(roof_centre, Tower.FLOOR_Y), Tower.FLOOR_Y), "standing downstairs does not select the roof above it")

	# This is the only initial placement. Every ascent, roof traverse and
	# descent below uses actual continuous movement through the staircase.
	_player.position = Vector3(foot.x, Tower.FLOOR_Y, foot.y)
	_player.leave_focus()
	if not _walk_to(landing, "climbing from the front foot approach to the roof landing", 1):
		return
	_check(is_equal_approx(_player.position.y, Tower.ROOF_Y), "the real stair path reaches the roof deck")
	var roof_turn := ascent * landing.dot(ascent)
	if not _walk_to(roof_turn, "walking clear of the roof opening"):
		return
	if not _walk_to(roof_centre, "walking onto the open roof"):
		return
	_check(is_equal_approx(_player.position.y, Tower.ROOF_Y), "walking across the upper deck keeps roof height")
	_check(is_equal_approx(Tower.flat_floor_height(roof_centre, Tower.ROOF_Y), Tower.ROOF_Y), "roof equipment receives the upper flat working surface")
	_check_roof_occlusion()

	# Entering the open shaft sideways from the roof must be rejected. Choose
	# the small opening margin outside the stair footprint, using both bounds.
	var opening_edge := _edge_projection(Tower.ROOF_OPENING, side)
	var stair_edge := _edge_projection(stairs, side)
	var shaft := ascent * Tower.ROOF_OPENING.get_center().dot(ascent) + side * (opening_edge + stair_edge) * 0.5
	_check(is_nan(Tower.walk_height(shaft, Tower.ROOF_Y)) and is_nan(Tower.flat_floor_height(shaft, Tower.ROOF_Y)), "an uncovered roof opening is neither a walkable deck nor a tripod surface")
	var clear_corner := side * (opening_edge + 0.1)
	var shaft_edge := ascent * Tower.ROOF_OPENING.get_center().dot(ascent) + clear_corner
	if not _walk_to(clear_corner, "approaching the shaft from the clear roof"):
		return
	if not _walk_to(shaft_edge, "approaching the guarded opening edge"):
		return
	var edge := _player.transform
	_check(not _player.walk_step(Vector3(shaft.x - shaft_edge.x, 0, shaft.y - shaft_edge.y)) and _player.transform.is_equal_approx(edge), "the player cannot step off the roof into the stair shaft")
	if not _walk_to(clear_corner, "walking away from the opening"):
		return
	if not _walk_to(roof_centre, "returning to the roof working area"):
		return

	_player.look_heading(0, -1.5)
	_ranging.toggle_rangefinder()
	var observer := _player.transform
	var observer_camera := _player.camera.transform
	_check(_ranging.deploy() and _ranging.deployed and not _ranging.optics_active, "the rangefinder places on the roof without auto-entering")
	_ranging.toggle_optics()
	_check(_ranging.optics_active, "the roof instrument enters only after deliberate eyepiece use")
	_check(is_equal_approx(_ranging.tripod.global_position.y, Tower.ROOF_Y) and _ranging.view_camera.global_position.y > Tower.ROOF_Y + 1.0, "roof deployment keeps the tripod and optical origin upstairs")
	_check(_player.transform.is_equal_approx(observer) and _player.camera.transform.is_equal_approx(observer_camera), "roof placement and optical entry never move the observer")
	_check(_ranging.pick_up() and not _ranging.deployed, "the roof rangefinder can be picked up within reach")

	if not _walk_to(roof_turn, "returning beside the roof landing"):
		return
	if not _walk_to(landing, "approaching the stair head"):
		return
	var middle := stairs.get_center()
	if not _walk_to(middle, "descending to the middle of the stairs", -1):
		return
	_check(_player.position.y > Tower.FLOOR_Y and _player.position.y < Tower.ROOF_Y and is_nan(Tower.flat_floor_height(middle, _player.position.y)), "the ramp has an intermediate walking height but no flat equipment surface")
	var on_stairs := _player.transform
	_check(not _ranging.deploy() and not _ranging.deployed and _player.transform.is_equal_approx(on_stairs), "tripod placement on stairs is refused without dropping it to the ground floor")
	if not _walk_to(foot, "descending continuously back into the room", -1):
		return
	_check(is_equal_approx(_player.position.y, Tower.FLOOR_Y) and is_equal_approx(_player.camera.global_position.y, Tower.FLOOR_Y + Player.EYE_HEIGHT), "descent restores normal room and camera height")

	# A real mission restart must also collect a deployed upstairs instrument.
	if not _walk_to(landing, "climbing again for the restart check", 1):
		return
	if not _walk_to(roof_turn, "crossing the landing before restart"):
		return
	if not _walk_to(roof_centre, "reaching the roof before restart"):
		return
	_check(_ranging.deploy(), "a roof instrument is deployed before the mission reset")
	TestSession.start(0, _main)
	Game.paused = true
	_check(is_equal_approx(_player.position.y, Tower.FLOOR_Y) and is_equal_approx(_player.camera.global_position.y, Tower.FLOOR_Y + Player.EYE_HEIGHT), "mission reset returns the observer to the downstairs post")
	_check(not _ranging.deployed and _ranging.equipped == "" and not _ranging.optics_active and not _ranging.tripod.visible, "mission reset stows the upstairs instrument and tripod")
