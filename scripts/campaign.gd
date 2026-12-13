class_name Campaign
extends RefCounted
## Assignment catalog, deterministic content and a small local progress profile.
## Pass an empty path and persist=false for isolated tests.

const DEFAULT_POST := "post09"
const DEFAULT_SAVE_PATH := "user://campaign.cfg"
const RANDOM_POST := "random"
const RANDOM_MISSION := "random"

var last_error := ""
var profile_error := ""
var _posts: Array[Dictionary] = []
var _templates: Dictionary = {}
var _base_valley: Dictionary = {}
var _completed: Dictionary = {}
var _records: Dictionary = {}
var _tutorial_assignment := "post09/first_light"
var _save_path := DEFAULT_SAVE_PATH
var _persist := true


func _init(save_path: String = DEFAULT_SAVE_PATH, persist: bool = true) -> void:
	var definition: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/campaign.json"))
	for post: Dictionary in definition.get("posts", []): _posts.append(post)
	_tutorial_assignment = str(definition.get("tutorial_assignment", _tutorial_assignment))
	var missions: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/missions.json"))
	for mission: Dictionary in missions: _templates[str(mission.id)] = mission
	_base_valley = JSON.parse_string(FileAccess.get_file_as_string("res://data/valley.json"))
	configure_profile(save_path, persist)


func configure_profile(save_path: String = "", persist: bool = false) -> void:
	_save_path = save_path
	_persist = persist and save_path != ""
	_completed.clear()
	_records.clear()
	profile_error = ""
	if not _persist: return
	var config := ConfigFile.new()
	var error := config.load(_save_path)
	if error == ERR_FILE_NOT_FOUND: return
	if error != OK:
		profile_error = "Could not read campaign progress (%s)." % error_string(error)
		return
	var saved: Variant = config.get_value("progress", "completed", [])
	if saved is Array or saved is PackedStringArray:
		for id in saved:
			if _known_assignment(str(id)): _completed[str(id)] = true
	var records: Variant = config.get_value("progress", "records", {})
	if records is Dictionary: _records = records.duplicate(true)


func catalog() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for source in _posts:
		var post := source.duplicate(true)
		post.unlocked = str(post.id) == DEFAULT_POST or tutorial_complete()
		post.completed_count = completion_count(str(post.id))
		result.append(post)
	return result


func missions_for(post_id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var post := _post(post_id)
	for source: Dictionary in post.get("missions", []):
		var mission := source.duplicate(true)
		mission.tutorial = bool(source.get("tutorial", false))
		mission.unlocked = can_launch(post_id, str(mission.id))
		mission.completed = completed(post_id, str(mission.id))
		result.append(mission)
	return result


func completed(post_id: String, mission_id: String) -> bool:
	return bool(_completed.get(_assignment_id(post_id, mission_id), false))


func completion_count(post_id: String) -> int:
	var count := 0
	for mission: Dictionary in _post(post_id).get("missions", []):
		if completed(post_id, str(mission.id)): count += 1
	return count


func tutorial_complete() -> bool:
	return bool(_completed.get(_tutorial_assignment, false))


func can_launch(post_id: String, mission_id: String) -> bool:
	if post_id == RANDOM_POST: return mission_id == RANDOM_MISSION and tutorial_complete()
	var post := _post(post_id)
	var missions: Array = post.get("missions", [])
	for index in missions.size():
		if str(missions[index].id) != mission_id: continue
		if _assignment_id(post_id, mission_id) == _tutorial_assignment: return true
		if not tutorial_complete(): return false
		return index == 0 or completed(post_id, str(missions[index - 1].id))
	return false


func launch(post_id: String, mission_id: String, seed: int = -1) -> Dictionary:
	if not can_launch(post_id, mission_id):
		last_error = "Complete First light training first." if not tutorial_complete() else "Complete the preceding assignment at this post first."
		return {}
	last_error = ""
	return build_assignment(post_id, mission_id, seed)


func build_assignment(post_id: String, mission_id: String, seed: int = -1) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	if seed < 0:
		rng.randomize()
		seed = int(rng.randi())
	rng.seed = seed
	var random_assignment := post_id == RANDOM_POST and mission_id == RANDOM_MISSION
	var post := (_posts[rng.randi_range(0, _posts.size() - 1)] if random_assignment else _post(post_id)).duplicate(true)
	if post.is_empty(): return {}
	var descriptor: Dictionary = {}
	if random_assignment:
		descriptor = post.missions[rng.randi_range(0, post.missions.size() - 1)].duplicate(true)
		descriptor.tutorial = false
		post.biome_id = str(post.id)
		post.id = RANDOM_POST
		post.heading_degrees = float(rng.randi_range(0, 359))
		post.number = "F-%03d" % posmod(seed, 1000)
		post.title = "FIELD POST " + str(post.number)
		post.name = "Expedition control"
		post.sector = "Generated " + str(post.sector)
		post.summary = "Seed %d / independent field orientation." % seed
	else:
		for candidate: Dictionary in post.missions:
			if str(candidate.id) == mission_id: descriptor = candidate.duplicate(true)
	if descriptor.is_empty() or not _templates.has(str(descriptor.template)): return {}
	var mission: Dictionary = _templates[str(descriptor.template)].duplicate(true)
	mission.id = mission_id if not random_assignment else "random_%d" % seed
	mission.title = str(descriptor.title) if not random_assignment else "Field assignment / %d" % seed
	mission.tutorial = bool(descriptor.get("tutorial", false)) and not random_assignment
	if not bool(mission.tutorial):
		mission.erase("tutorial_followups")
		mission.erase("lesson_title")
	mission.time_limit = float(descriptor.get("time_limit", mission.get("time_limit", 600)))
	mission.wind.speed = float(descriptor.get("wind_speed", mission.wind.speed))
	var valley := _base_valley.duplicate(true)
	if random_assignment: _randomize_layout(mission, valley, rng, int(descriptor.get("difficulty", 1)))
	valley.clearings = _landscape_clearings(post, mission, random_assignment)
	_transform_assignment(post, mission, valley)
	mission.air_nets = Radio.randomized_air_nets(mission.get("air_nets", []), rng)
	if not mission.air_nets.is_empty():
		mission.frequency = mission.air_nets[0].frequency
		mission.radio_set = mission.air_nets[0].set_id
		mission.radio_mode = mission.air_nets[0].mode
	if not bool(mission.tutorial): mission.orders = _orders(mission, valley)
	if bool(mission.tutorial):
		mission.tutorial_lessons = _training_lessons(post_id, mission, seed)
		mission.erase("tutorial_followups")
	valley.map_bounds = _map_bounds(post, mission, valley, random_assignment)
	valley.grid_origin = [-2000.0, -500.0] if str(post.id) == DEFAULT_POST and not random_assignment else [floor(float(valley.map_bounds[0]) / 1000.0) * 1000.0, floor(float(valley.map_bounds[1]) / 1000.0) * 1000.0]
	return {"post": post, "mission": mission, "valley": valley, "seed": seed,
		"post_id": post_id, "mission_id": mission_id, "assignment_id": _assignment_id(post_id, mission_id)}


func _training_lessons(post_id: String, first: Dictionary, seed: int) -> Array[Dictionary]:
	var lessons: Array[Dictionary] = []
	var initial := first.duplicate(true)
	initial.erase("tutorial_followups")
	lessons.append(initial)
	var followups: Array = first.get("tutorial_followups", [])
	for index in followups.size():
		var source: Dictionary = followups[index]
		var bundle := build_assignment(post_id, str(source.mission), seed + (index + 1) * 104729)
		var lesson: Dictionary = bundle.mission
		lesson.tutorial = true
		lesson.lesson_title = str(source.title)
		lesson.guidance = str(source.guidance)
		lesson.orders = (source.orders as Array).duplicate()
		lessons.append(lesson)
	return lessons


func default_post() -> Dictionary:
	return _post(DEFAULT_POST).duplicate(true)


func default_valley() -> Dictionary:
	return _base_valley.duplicate(true)


func record_result(post_id: String, mission_id: String, result: Dictionary, seed: int = -1) -> bool:
	if post_id == RANDOM_POST or not _known_assignment(_assignment_id(post_id, mission_id)) or not bool(result.get("success", false)):
		return false
	if not can_launch(post_id, mission_id): return false
	if _assignment_id(post_id, mission_id) == _tutorial_assignment:
		var lessons := 1 + (_templates.first_light.get("tutorial_followups", []) as Array).size()
		if str(result.get("reason", "")) != "Training complete" or int(result.get("lessons_completed", 0)) < lessons: return false
	var id := _assignment_id(post_id, mission_id)
	_completed[id] = true
	if not _records.has(id) or int(result.get("score", 0)) >= int(_records[id].get("score", 0)):
		_records[id] = {"score": int(result.get("score", 0)), "grade": str(result.get("grade", "")), "seed": seed}
	_save_progress()
	return true


func _save_progress() -> void:
	if not _persist: return
	var config := ConfigFile.new()
	config.set_value("progress", "version", 1)
	config.set_value("progress", "completed", _completed.keys())
	config.set_value("progress", "records", _records)
	var error := config.save(_save_path)
	profile_error = "" if error == OK else "Could not save campaign progress (%s)." % error_string(error)


func _known_assignment(id: String) -> bool:
	for post in _posts:
		for mission: Dictionary in post.missions:
			if _assignment_id(str(post.id), str(mission.id)) == id: return true
	return false


func _assignment_id(post_id: String, mission_id: String) -> String:
	return post_id + "/" + mission_id


func _post(post_id: String) -> Dictionary:
	for post in _posts:
		if str(post.id) == post_id: return post
	return {}


func _point(point: Vector2, post: Dictionary) -> Vector2:
	var heading := deg_to_rad(float(post.heading_degrees))
	var shifted := point * float(post.get("scale", 1.0)) + Vector2(float(post.offset[0]), float(post.offset[1]))
	return Vector2(shifted.x * cos(heading) + shifted.y * sin(heading), -shifted.x * sin(heading) + shifted.y * cos(heading))


## Reserve whole meadows, including later assignments, so a fixed post has
## one layout regardless of which mission the player visits first.
func _landscape_clearings(post: Dictionary, mission: Dictionary, generated: bool) -> Array[Vector3]:
	var clearings: Array[Vector3] = []
	var layouts: Array = [mission] if generated else []
	if not generated:
		for entry: Dictionary in post.missions:
			layouts.append(_templates[entry.template])
	for layout: Dictionary in layouts:
		for group: Array in [layout.targets, layout.friendlies]:
			if group.is_empty(): continue
			var centre := _centre(group)
			var radius := 0.0
			for item: Dictionary in group:
				radius = maxf(radius, centre.distance_to(Vector2(item.x, item.n)))
			var en := _point(centre, post)
			clearings.append(Vector3(en.x, en.y, radius * float(post.scale)))
	return clearings


func _transform_assignment(post: Dictionary, mission: Dictionary, valley: Dictionary) -> void:
	for collection: Array in [mission.targets, mission.friendlies, valley.landmarks]:
		for item: Dictionary in collection:
			var at := _point(Vector2(float(item.x), float(item.n)), post)
			item.x = at.x
			item.n = at.y
	for landmark: Dictionary in valley.landmarks:
		landmark.name = str((post.get("landmark_names", {}) as Dictionary).get(str(landmark.type), landmark.name))
	for road: Dictionary in valley.roads:
		var a := _point(Vector2(float(road.from[0]), float(road.from[1])), post)
		var b := _point(Vector2(float(road.to[0]), float(road.to[1])), post)
		road.from = [a.x, a.y]
		road.to = [b.x, b.y]
	var river_n := float(valley.get("river_n", 1200))
	var river_a := _point(Vector2(-3200, river_n), post)
	var river_b := _point(Vector2(3200, river_n), post)
	valley.river_from = [river_a.x, river_a.y]
	valley.river_to = [river_b.x, river_b.y]
	valley.terrain = (post.terrain as Dictionary).duplicate(true)
	valley.terrain.heading_degrees = float(post.heading_degrees)
	mission.wind.from = fposmod(float(mission.wind.from) + float(post.heading_degrees), 360.0)
	if mission.has("formation_heading"):
		mission.formation_heading = fposmod(float(mission.formation_heading) + float(post.heading_degrees), 360.0)


func _randomize_layout(mission: Dictionary, valley: Dictionary, rng: RandomNumberGenerator, difficulty: int) -> void:
	var bearing := deg_to_rad(rng.randf_range(-38, 38))
	var distance := rng.randf_range(800, 1750)
	var centre := Vector2(sin(bearing), cos(bearing)) * distance
	var heading := rng.randf_range(0, 360)
	var along := Vector2(sin(deg_to_rad(heading)), cos(deg_to_rad(heading)))
	var across := Vector2(along.y, -along.x)
	var count := 3 if difficulty == 2 else (5 if difficulty == 3 else 4)
	var type := "tank" if difficulty == 2 else ("infantry" if difficulty == 3 else "truck")
	mission.targets = []
	mission.friendlies = []
	for index in count:
		var point := centre + along * (index - (count - 1) * 0.5) * rng.randf_range(24, 32) + across * rng.randf_range(-5, 5)
		mission.targets.append({"type": type, "x": point.x, "n": point.y})
	var separation := 105.0 if difficulty == 3 else (250.0 if difficulty == 2 else 360.0)
	for index in 3:
		var point := centre + across * separation + along * (index - 1) * 22.0
		mission.friendlies.append({"type": "infantry", "x": point.x, "n": point.y})
	for landmark: Dictionary in valley.landmarks:
		landmark.x = float(landmark.x) + rng.randf_range(-230, 230)
		landmark.n = maxf(200, float(landmark.n) + rng.randf_range(-180, 180))
	var anchor_type := "crossroads" if difficulty == 2 else ("church" if difficulty == 3 else "barn")
	for landmark: Dictionary in valley.landmarks:
		if str(landmark.type) == anchor_type:
			landmark.x = centre.x - 180
			landmark.n = centre.y - 80
	valley.river_n = rng.randf_range(850, 1450)
	var crossroads := Vector2.ZERO
	for landmark: Dictionary in valley.landmarks:
		if str(landmark.type) == "crossroads": crossroads = Vector2(float(landmark.x), float(landmark.n))
	valley.roads = [{"from": [crossroads.x, 150.0], "to": [crossroads.x, 2600.0]},
		{"from": [-2200.0, crossroads.y], "to": [2200.0, crossroads.y]}]
	for landmark: Dictionary in valley.landmarks:
		if str(landmark.type) == "bridge":
			landmark.x = crossroads.x
			landmark.n = float(valley.river_n)
	mission.wind = {"from": rng.randf_range(0, 360), "speed": rng.randf_range(2, 5 + difficulty * 3)}
	mission.formation_heading = heading
	mission.time_limit = 720 - difficulty * 60


func _orders(mission: Dictionary, valley: Dictionary) -> Array[String]:
	var target := _centre(mission.targets)
	var friendly := _centre(mission.friendlies)
	var target_type := str(mission.targets[0].type)
	var landmark_type := "crossroads" if target_type == "tank" else ("church" if target_type == "infantry" else "barn")
	var anchor: Dictionary = valley.landmarks[0]
	for landmark: Dictionary in valley.landmarks:
		if str(landmark.type) == landmark_type: anchor = landmark
	var offset := target - Vector2(float(anchor.x), float(anchor.n))
	var own := friendly - target
	return ["ENEMY %s %d M %s OF %s." % ["TANKS" if target_type == "tank" else ("INFANTRY" if target_type == "infantry" else "TRUCKS"), int(round(offset.length() / 10.0)) * 10, _direction(offset), str(anchor.name).to_upper()],
		"OWN TROOPS %d M %s OF THE TARGET." % [int(round(own.length() / 10.0)) * 10, _direction(own)],
		"WIND IS FRESH; CHECK THE ROOF INSTRUMENTS." if float(mission.wind.speed) >= 7 else "IDENTIFY THE GROUP BEFORE CALLING THE STRIKE.",
		"DANGER CLOSE. KEEP YOUR ATTACK CLEAR OF OWN TROOPS." if own.length() < 150 else "DESTROY THE ENEMY GROUP. CHECK THE PILOT READBACK."]


func _centre(units: Array) -> Vector2:
	var centre := Vector2.ZERO
	for unit: Dictionary in units: centre += Vector2(float(unit.x), float(unit.n))
	return centre / maxf(units.size(), 1)


func _direction(offset: Vector2) -> String:
	var labels := ["NORTH", "NORTH-EAST", "EAST", "SOUTH-EAST", "SOUTH", "SOUTH-WEST", "WEST", "NORTH-WEST"]
	return labels[posmod(int(round(rad_to_deg(atan2(offset.x, offset.y)) / 45.0)), 8)]


func _map_bounds(post: Dictionary, mission: Dictionary, valley: Dictionary, randomized: bool) -> Array[float]:
	if str(post.id) == DEFAULT_POST and not randomized: return [-2000.0, -300.0, 4000.0, 2800.0]
	var low := Vector2.ZERO
	var high := Vector2.ZERO
	for collection: Array in [valley.landmarks, mission.targets, mission.friendlies]:
		for item: Dictionary in collection:
			var point := Vector2(float(item.x), float(item.n))
			low = low.min(point)
			high = high.max(point)
	low -= Vector2.ONE * 350
	high += Vector2.ONE * 350
	var centre := (low + high) * 0.5
	var size := high - low
	if size.x < size.y * 1.6:
		size.x = size.y * 1.6
	else:
		size.y = size.x / 1.6
	low = centre - size * 0.5
	high = centre + size * 0.5
	low = Vector2(floorf(low.x / 100.0) * 100.0, floorf(low.y / 100.0) * 100.0)
	high = Vector2(ceilf(high.x / 100.0) * 100.0, ceilf(high.y / 100.0) * 100.0)
	return [low.x, low.y, high.x - low.x, high.y - low.y]
