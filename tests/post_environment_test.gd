extends Node3D
## Physical room navigation and equipment agree with each post's global survey.

var _failures: PackedStringArray = []
var _main: Node


func _ready() -> void:
	var saved_campaign: Campaign = Game.campaign
	Game.campaign = Campaign.new("", false)
	Game.campaign.record_result("post09", "first_light", {"success": true, "reason": "Training complete", "lessons_completed": 3, "score": 100})
	_main = load("res://scenes/main.tscn").instantiate()
	_main.voice_persistent = false
	add_child(_main)
	await get_tree().process_frame
	var colors: Array[Color] = []
	for entry: Array in [["post09", "first_light"], ["post14", "quarry_supply"], ["post22", "estuary_supply"]]:
		if not await _launch(str(entry[0]), str(entry[1]), 3509): continue
		_check_post_geometry()
		_check_landscape()
		_check_navigation_and_tools()
		colors.append(_main.valley._terrain_color(Vector2(-5500, 0)))
	_check(colors.size() == 3 and colors[0] != colors[1] and colors[1] != colors[2], "the three posts render genuinely different ground palettes")
	await _check_seeded_rebuild()
	Game.campaign = saved_campaign
	await Sound.shutdown()
	if _failures.is_empty():
		print("POST ENVIRONMENT TEST PASSED")
		get_tree().quit(0)
	else:
		for failure: String in _failures: printerr("FAILED: " + failure)
		print("POST ENVIRONMENT TEST FAILED (%d)" % _failures.size())
		get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition: _failures.append(message)


func _launch(post_id: String, mission_id: String, seed: int) -> bool:
	var launched := Game.start_assignment(post_id, mission_id, seed)
	_check(launched, "assignment launches at " + post_id)
	if not launched: return false
	_main.set_mode("walk")
	Game.paused = true
	_main.player.active = false
	_main.tower._update_paper()
	await get_tree().process_frame
	await get_tree().process_frame
	return true


func _check_post_geometry() -> void:
	var tower: Tower = _main.tower
	var player: Player = _main.player
	var values: Array = Game.valley.map_bounds
	var native := Rect2(float(values[0]),float(values[1]),float(values[2]),float(values[3]))
	var map: MapView = _main.views.map
	var reference: MapView = _main.views.reference_map
	_check(map.chart_bounds.encloses(native), "the wide plotting chart includes the entire native mission sector")
	_check(reference.chart_bounds.is_equal_approx(native), "the handheld map keeps its native sector and aspect")
	_check(map._chart_rect().get_area() / (map.design_size.x * map.design_size.y) > .80, "the wide geographic grid fills at least eighty percent of paper at every post")
	_check(map.chart_bounds.position.x >= Game.grid_origin.x and map.chart_bounds.position.y >= Game.grid_origin.y and map.chart_bounds.end.x <= Game.grid_origin.x+9990 and map.chart_bounds.end.y <= Game.grid_origin.y+9990, "expanded chart context stays inside valid three-digit grids")
	var east := map.point_for_en(Vector2(100,0)) - map.point_for_en(Vector2.ZERO)
	var north := map.point_for_en(Vector2(0,100)) - map.point_for_en(Vector2.ZERO)
	_check(absf(east.length()-north.length()) < .001, "wide chart context keeps uniform east and north scale")
	var expected := Game.world_of(Strike.dir_from_bearing(Game.post_heading))
	_check((-tower.global_basis.z).dot(expected) > 0.99999, "the authored room physically faces the selected post's global bearing")
	_check(player.global_position.distance_to(tower.post_to_world(tower.spawn_local)) < 0.001, "assignment spawn rotates with its physical room")
	player._process(1.0) # Let the magnetic needle settle, as in normal use.
	_check(absf(wrapf(player.compass_reading() - Game.post_heading, -180, 180)) < 0.11, "the handheld compass continues to read global north after tower rotation")
	var print_anchor := tower.card_printer_model.find_child("PrintButtonAnchor", true, false) as Node3D
	for station: Dictionary in tower.stations:
		_check((station.pos as Vector3).distance_to(tower.post_to_world(station.local_pos)) < 0.001, "cached world hotspots follow their rotated post: " + str(station.id))
		if str(station.id) == "card_print":
			_check((station.pos as Vector3).distance_to(print_anchor.global_position) < 0.001, "the printer click target stays on its actual authored button")
	var scenery := _main.valley.get_node("PostScenery/Landmarks") as Node3D
	for landmark: Dictionary in Game.landmarks:
		var found := false
		for node: Node3D in scenery.get_children():
			if str(node.get_meta("landmark_name", "")) != str(landmark.name): continue
			found = node.global_position.distance_to(Game.world_of(Vector2(float(landmark.x), float(landmark.n)))) < 0.001
		_check(found, "authored landmark agrees with the global chart: " + str(landmark.name))
	var river_a: Array = Game.valley.river_from
	var river_b: Array = Game.valley.river_to
	var midpoint := (Vector2(float(river_a[0]), float(river_a[1])) + Vector2(float(river_b[0]), float(river_b[1]))) * 0.5
	var local_river := midpoint.rotated(deg_to_rad(float(Game.valley.terrain.heading_degrees)))
	_check(absf(local_river.y - float(_main.valley.get("_river_n"))) < 0.001, "continuous terrain water and printed survey share the same rotated river")


func _check_landscape() -> void:
	var landscape: Node3D = _main.valley.get_node("PostScenery/Landscape")
	var forest := 0
	var streets := 0
	var endpoints: Array[Vector3] = []
	var missions: Array = [Game.mission]
	if Game.assignment.post_id != Campaign.RANDOM_POST:
		missions.clear()
		for entry in Game.campaign.missions_for(Game.assignment.post_id):
			missions.append(Game.campaign.build_assignment(Game.assignment.post_id, entry.id, 3509).mission)
	for mission: Dictionary in missions:
		for item: Dictionary in mission.targets + mission.friendlies:
			endpoints.append(Game.world_of(Vector2(item.x, item.n), 1.0))
	# Test actual mesh silhouettes. A post can be looking diagonally across
	# the world, and later lessons have to work without resampling the scenery.
	var origin := Vector3.UP * (Tower.FLOOR_Y + Player.EYE_HEIGHT)
	var triangles := {}
	for batch: MultiMeshInstance3D in landscape.find_children("*", "MultiMeshInstance3D", true, false):
		var multi := batch.multimesh
		var mesh := multi.mesh
		if batch.name.begins_with("woodland_"):
			forest += multi.instance_count
			var foliage := mesh.surface_get_material(0) as BaseMaterial3D
			_check(foliage.vertex_color_use_as_albedo, "the renderer uses the leaf and bark pigments")
		if batch.name.begins_with("town_"): streets += multi.instance_count
		for point in endpoints:
			var box := batch.global_transform * multi.custom_aabb
			if box.intersects_segment(origin, point) == null: continue
			for local: Transform3D in multi.get_meta("instance_transforms"):
				var inverse := (batch.global_transform * local).affine_inverse()
				var a := inverse * origin
				var b := inverse * point
				if mesh.get_aabb().intersects_segment(a, b) == null: continue
				if not triangles.has(mesh): triangles[mesh] = mesh.generate_triangle_mesh()
				var hit: Dictionary = triangles[mesh].intersect_segment(a, b)
				_check(hit.is_empty(), "scenery obscures the field at %s behind %s" % [point, batch.name])
	_check(forest > 0 and streets > 0, "both tree cover and street frontages survive the rotated layout")


func _landscape_signature() -> int:
	var content := []
	var root: Node3D = _main.valley.get_node("PostScenery/Landscape")
	for batch: MultiMeshInstance3D in root.find_children("*", "MultiMeshInstance3D", true, false):
		content.append([batch.name, batch.global_transform, batch.multimesh.get_meta("instance_transforms")])
	return hash(content)


func _walk_local_to(target: Vector2, label: String) -> bool:
	var tower: Tower = _main.tower
	var player: Player = _main.player
	var steps := 0
	while steps < 1400:
		var here := tower.world_to_post(player.global_position)
		var offset := target - Vector2(here.x, here.z)
		if offset.length() <= 0.0002: return true
		var step := offset.normalized() * minf(offset.length(), 0.05)
		var before := player.global_position
		if not player.walk_step(tower.global_basis * Vector3(step.x, 0, step.y)):
			_check(false, label + " blocked at post-local " + str(here))
			return false
		_check(absf(player.global_position.y - before.y) < 0.10, label + " changes height continuously")
		_check(absf(player.camera.global_position.y - player.global_position.y - Player.EYE_HEIGHT) < 0.001, label + " keeps eye height on the actual deck")
		steps += 1
	_check(false, label + " did not reach its destination")
	return false


func _check_navigation_and_tools() -> void:
	var tower: Tower = _main.tower
	var player: Player = _main.player
	var ranging: RangingTool = _main.ranging
	var approach := Tower.stair_base() + Vector2(0.8, 0)
	var landing := Tower.stair_top() - Vector2(0.3, 0)
	player.global_position = tower.post_to_world(Vector3(approach.x, Tower.FLOOR_Y, approach.y))
	if not _walk_local_to(landing, "rotated stair ascent"): return
	if not _walk_local_to(Vector2(landing.x, 0), "rotated roof landing"): return
	if not _walk_local_to(Vector2.ZERO, "rotated roof traverse"): return
	_check(absf(player.global_position.y - Tower.ROOF_Y) < 0.001, "rotated stairs reach the authored upper deck")
	player.look_heading(tower.heading_degrees)
	ranging.toggle_rangefinder()
	var observer := player.global_transform
	_check(ranging.deploy() and not ranging.optics_active, "a rotated post accepts a tripod on its actual roof without auto-entry")
	ranging.toggle_optics()
	_check(ranging.optics_active, "the rotated roof eyepiece is entered deliberately")
	var tripod_local := tower.world_to_post(ranging.tripod.global_position)
	_check(absf(tripod_local.y - Tower.ROOF_Y) < 0.001 and absf(tripod_local.x) < 0.01 and absf(tripod_local.z + 0.9) < 0.01, "tripod placement transforms post-local support back into world space")
	_check(player.global_transform.is_equal_approx(observer) and absf(wrapf(ranging.bearing() - tower.heading_degrees, -180, 180)) < 0.11, "RF optical entry preserves the observer and its compass stays global")
	ranging.pick_up()
	# Isolate the roof/radio ray from the carried instrument's foreground controls.
	ranging.toggle_rangefinder()
	var target: Vector3 = _main.mechanical_radio.control_position("TransmitButton")
	var direction := target - player.camera.global_position
	player.look_heading(rad_to_deg(atan2(direction.x, -direction.z)), rad_to_deg(asin(direction.normalized().y)))
	var pointer := player.camera.unproject_position(target)
	_check(is_finite(float(_main._deck_distance(pointer))) and (_main.mechanism_at(pointer) as Dictionary).is_empty(), "rotated roof geometry blocks downstairs equipment clicks")
	var opening := Tower.ROOF_OPENING.get_center()
	target = tower.post_to_world(Vector3(opening.x, Tower.ROOF_Y, opening.y))
	direction = target - player.camera.global_position
	player.look_heading(rad_to_deg(atan2(direction.x, -direction.z)), rad_to_deg(asin(direction.normalized().y)))
	_check(is_inf(float(_main._deck_distance(player.camera.unproject_position(target)))), "the rotated stair opening remains a genuine gap in roof occlusion")
	if not _walk_local_to(Vector2(landing.x, 0), "returning across rotated roof"): return
	if not _walk_local_to(landing, "returning to rotated stair head"): return
	if not _walk_local_to(approach, "rotated stair descent"): return
	ranging.toggle_rangefinder()
	var centre := Tower.TABLE_FOOTPRINT.get_center()
	player.global_position = tower.post_to_world(Vector3(centre.x, Tower.FLOOR_Y, centre.y + 0.9))
	player.look_heading(tower.heading_degrees)
	_check(not ranging.deploy(), "rotated furniture footprints still reject tripod placement through the plotting table")
	player.global_position = tower.post_to_world(Vector3(-2.55, Tower.FLOOR_Y, 0.1))
	player.look_heading(tower.heading_degrees)
	_check(ranging.deploy(), "the rotated central working aisle remains a usable clear equipment position")
	ranging.pick_up()


func _check_seeded_rebuild() -> void:
	if not await _launch("random", "random", 8195): return
	var signature := hash([Game.valley, Game.landmarks])
	var revision: int = _main.valley.environment_revision
	var layout := _landscape_signature()
	_check_landscape()
	if not await _launch("random", "random", 8196): return
	_check_landscape()
	_check(layout != _landscape_signature(), "generated posts have distinct woodland and town layouts")
	_check(hash([Game.valley, Game.landmarks]) != signature and _main.valley.environment_revision > revision, "a new random seed rebuilds geography even when the menu selection remains Random")
	if not await _launch("random", "random", 8195): return
	_check(layout == _landscape_signature(), "returning to a seed reproduces every rendered instance")
	_check(hash([Game.valley, Game.landmarks]) == signature, "restarting the same assignment seed reproduces the exact world survey")
	_check_post_geometry()

