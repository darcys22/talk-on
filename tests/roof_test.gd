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
		"StairBaseAnchor": Vector3(Tower.STAIRS_RECT.get_center().x, Tower.FLOOR_Y, Tower.STAIRS_RECT.end.y),
		"StairTopAnchor": Vector3(Tower.STAIRS_RECT.get_center().x, Tower.ROOF_Y, Tower.STAIRS_RECT.position.y),
		"RoofDeckAnchor": Vector3(0, Tower.ROOF_Y, 0),
	}
	for anchor_name: String in expected:
		var anchor := room.find_child(anchor_name, true, false) as Node3D
		_check(anchor != null and anchor.global_position.distance_to(expected[anchor_name]) < 0.005, "imported " + anchor_name + " agrees with continuous walking geometry")
	if stairs != null:
		var low := INF
		var high := -INF
		for mesh: MeshInstance3D in stairs.find_children("*", "MeshInstance3D", true, false):
			var bounds := mesh.global_transform * mesh.get_aabb()
			low = minf(low, bounds.position.y)
			high = maxf(high, bounds.end.y)
		_check(low <= Tower.FLOOR_Y + Tower.MAX_WALK_STEP and high >= Tower.ROOF_Y - 0.005, "authored stair meshes span the actual lower floor and roof")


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
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	_main.start_mission(0)
	Game.paused = true
	_player = _main.player
	_ranging = _main.ranging
	_check_authored_stairs()
	_player.active = false # The test supplies the same walk_step calls as WASD.
	var stairs := Tower.STAIRS_RECT
	var centre_x := stairs.get_center().x
	var foot := Vector2(centre_x, stairs.end.y + 0.10)
	var landing := Vector2(centre_x, stairs.position.y - 0.30)
	var roof_centre := Vector2.ZERO

	# Start beside the middle of the stairs: a side approach must not snap the
	# observer1.8m up to a disconnected tread, or up through the roof opening.
	_player.position = Vector3(stairs.position.x - 0.10, Tower.FLOOR_Y, stairs.get_center().y)
	var beside := _player.transform
	_check(not _player.walk_step(Vector3(0.20, 0, 0)) and _player.transform.is_equal_approx(beside), "walking into the middle of the stair side cannot teleport to its height")
	_check(is_nan(Tower.walk_height(stairs.get_center(), Tower.FLOOR_Y)), "the middle stair height is disconnected from the room floor")
	_check(is_equal_approx(Tower.walk_height(roof_centre, Tower.FLOOR_Y), Tower.FLOOR_Y), "standing downstairs does not select the roof above it")

	# This is the only initial placement. Every ascent, roof traverse and
	# descent below uses actual continuous movement through the staircase.
	_player.position = Vector3(foot.x, Tower.FLOOR_Y, foot.y)
	_player.leave_focus()
	if not _walk_to(landing, "climbing from the room to the north roof landing", 1):
		return
	_check(is_equal_approx(_player.position.y, Tower.ROOF_Y), "the real stair path reaches the roof deck")
	var north_roof := Vector2(0, landing.y)
	if not _walk_to(north_roof, "crossing the roof landing"):
		return
	if not _walk_to(roof_centre, "walking onto the open roof"):
		return
	_check(is_equal_approx(_player.position.y, Tower.ROOF_Y), "walking across the upper deck keeps roof height")
	_check(is_equal_approx(Tower.flat_floor_height(roof_centre, Tower.ROOF_Y), Tower.ROOF_Y), "roof equipment receives the upper flat working surface")
	_check_roof_occlusion()

	# Entering the open shaft sideways from the roof must be rejected. Choose
	# the small opening margin outside the stair footprint, using both bounds.
	var shaft_x := (Tower.ROOF_OPENING.position.x + stairs.position.x) * 0.5
	var shaft_z := Tower.ROOF_OPENING.get_center().y
	_check(is_nan(Tower.walk_height(Vector2(shaft_x, shaft_z), Tower.ROOF_Y)) and is_nan(Tower.flat_floor_height(Vector2(shaft_x, shaft_z), Tower.ROOF_Y)), "an uncovered roof opening is neither a walkable deck nor a tripod surface")
	var shaft_edge := Vector2(Tower.ROOF_OPENING.position.x - 0.10, shaft_z)
	if not _walk_to(Vector2(shaft_edge.x, 0), "approaching the shaft from the clear roof"):
		return
	if not _walk_to(shaft_edge, "approaching the guarded opening edge"):
		return
	var edge := _player.transform
	_check(not _player.walk_step(Vector3(shaft_x - shaft_edge.x, 0, 0)) and _player.transform.is_equal_approx(edge), "the player cannot step off the roof into the stair shaft")
	if not _walk_to(Vector2(0, shaft_z), "walking away from the opening"):
		return
	if not _walk_to(roof_centre, "returning to the roof working area"):
		return

	_player.look_heading(0, -1.5)
	_ranging.toggle_rangefinder()
	var observer := _player.transform
	var observer_camera := _player.camera.transform
	_check(_ranging.deploy() and _ranging.deployed, "the rangefinder can be placed on the roof")
	_check(is_equal_approx(_ranging.tripod.global_position.y, Tower.ROOF_Y) and _ranging.view_camera.global_position.y > Tower.ROOF_Y + 1.0, "roof deployment keeps the tripod and optical origin upstairs")
	_check(_player.transform.is_equal_approx(observer) and _player.camera.transform.is_equal_approx(observer_camera), "roof placement and optical entry never move the observer")
	_check(_ranging.pick_up() and not _ranging.deployed, "the roof rangefinder can be picked up within reach")

	if not _walk_to(north_roof, "returning to the north roof landing"):
		return
	if not _walk_to(landing, "approaching the stair head"):
		return
	var middle := Vector2(centre_x, stairs.get_center().y)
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
	if not _walk_to(north_roof, "crossing the landing before restart"):
		return
	if not _walk_to(roof_centre, "reaching the roof before restart"):
		return
	_check(_ranging.deploy(), "a roof instrument is deployed before the mission reset")
	_main.start_mission(0)
	Game.paused = true
	_check(is_equal_approx(_player.position.y, Tower.FLOOR_Y) and is_equal_approx(_player.camera.global_position.y, Tower.FLOOR_Y + Player.EYE_HEIGHT), "mission reset returns the observer to the downstairs post")
	_check(not _ranging.deployed and _ranging.equipped == "" and not _ranging.optics_active and not _ranging.tripod.visible, "mission reset stows the upstairs instrument and tripod")
