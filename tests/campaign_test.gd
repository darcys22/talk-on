extends Node
## Campaign locks, isolated progress saves and reproducible playable content.

var _failures: PackedStringArray = []


func _ready() -> void:
	_test_progress()
	_test_content()
	_test_game_launch()
	_test_abandonment()
	await Sound.shutdown()
	if _failures.is_empty():
		print("CAMPAIGN TEST PASSED")
		get_tree().quit(0)
	else:
		for failure in _failures: printerr("FAILED: " + failure)
		print("CAMPAIGN TEST FAILED (%d)" % _failures.size())
		get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition: _failures.append(message)


func _tutorial_result() -> Dictionary:
	return {"success": true, "reason": "Training complete", "lessons_completed": 3, "score": 100, "grade": "OK"}


func _test_progress() -> void:
	var campaign := Campaign.new("", false)
	_check(campaign.catalog().size() == 3 and campaign.missions_for("post14").size() == 3 and campaign.missions_for("post22").size() == 3, "all three posts contain actual ordered assignments")
	_check(campaign.can_launch("post09", "first_light") and not campaign.can_launch("post09", "crossroads") and not campaign.can_launch("post14", "quarry_supply") and not campaign.can_launch("random", "random"), "fresh profiles require the tutorial before operational or random assignments")
	_check(campaign.launch("post22", "estuary_supply", 10).is_empty(), "locked assignment cannot be launched by bypassing menu state")
	_check(not campaign.record_result("post09", "first_light", {"success": false}) and not campaign.tutorial_complete(), "failed training does not unlock the country map")
	_check(not campaign.record_result("post09", "first_light", {"success": true, "reason": "Training complete", "lessons_completed": 1}), "partial training cannot satisfy the mandatory course")
	_check(campaign.record_result("post09", "first_light", _tutorial_result()) and campaign.tutorial_complete(), "completing the full training unlocks every post")
	_check(campaign.can_launch("post09", "crossroads") and campaign.can_launch("post14", "quarry_supply") and campaign.can_launch("post22", "estuary_supply") and campaign.can_launch("random", "random"), "tutorial completion unlocks the first assignment in each other sector and random dispatch")
	_check(not campaign.can_launch("post14", "ridge_armour") and not campaign.record_result("post14", "ridge_close", {"success": true}), "later assignments cannot be skipped or completed while locked")
	campaign.record_result("post14", "quarry_supply", {"success": false})
	_check(not campaign.can_launch("post14", "ridge_armour"), "a failed operational assignment does not advance its post")
	campaign.record_result("post14", "quarry_supply", {"success": true, "score": 80}, 42)
	_check(campaign.can_launch("post14", "ridge_armour") and not campaign.can_launch("post14", "ridge_close"), "success unlocks exactly the next assignment at that post")
	var path := "user://campaign-test-%d.cfg" % Time.get_ticks_usec()
	var saved := Campaign.new(path, true)
	saved.record_result("post09", "first_light", _tutorial_result(), 17)
	var reloaded := Campaign.new(path, true)
	_check(reloaded.tutorial_complete() and reloaded.can_launch("post22", "estuary_supply") and reloaded.profile_error == "", "unlock progress persists across service instances")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _test_content() -> void:
	var campaign := Campaign.new("", false)
	for post: Dictionary in campaign.catalog():
		for mission: Dictionary in campaign.missions_for(str(post.id)):
			var bundle := campaign.build_assignment(str(post.id), str(mission.id), 31415)
			_check(not bundle.is_empty() and not (bundle.mission.targets as Array).is_empty() and not (bundle.valley.landmarks as Array).is_empty(), "catalog assignment has real targets and authored landmark placements: " + str(mission.id))
			_validate_grid(bundle)
	var training := campaign.build_assignment("post09", "first_light", 31415)
	var training_again := campaign.build_assignment("post09", "first_light", 31415)
	_check((training.mission.tutorial_lessons as Array).size() == 3 and training == training_again, "the catalog resolves all three complete training lessons reproducibly")
	for lesson: Dictionary in training.mission.tutorial_lessons:
		_check(not (lesson.targets as Array).is_empty() and not (lesson.air_nets as Array).is_empty() and lesson.has("wind"), "every resolved tutorial lesson has playable targets, channels and weather")
	var a := campaign.build_assignment("random", "random", 67231)
	var b := campaign.build_assignment("random", "random", 67231)
	var c := campaign.build_assignment("random", "random", 67232)
	_check(a == b, "a supplied seed reproduces profile, channels, targets, landmarks, wind and formation heading")
	_check(a.mission.targets != c.mission.targets and a.valley.landmarks != c.valley.landmarks and a.mission.wind != c.mission.wind, "different seeds generate different playable assignments rather than just different titles")
	var headings: Dictionary = {}
	var outside_presets := false
	for seed in 20:
		var generated := campaign.build_assignment("random", "random", seed)
		var heading := int(generated.post.heading_degrees)
		headings[heading] = true
		outside_presets = outside_presets or heading not in [0, 118, 242]
		_check(str(generated.post.id) == "random" and heading >= 0 and heading <= 359, "random assignments are independent field posts with valid seeded headings")
		_validate_grid(generated)
	_check(headings.size() > 3 and outside_presets, "random post orientation ranges beyond the three fixed campaign headings")
	Game.grid_origin = Game.GRID_ORIGIN
	_check(Game.grid_of(Vector2(510, 1020)) == "251-152", "the original post keeps its established grid reference")


func _validate_grid(bundle: Dictionary) -> void:
	var origin: Array = bundle.valley.grid_origin
	Game.grid_origin = Vector2(float(origin[0]), float(origin[1]))
	var bounds: Array = bundle.valley.map_bounds
	var rect := Rect2(float(bounds[0]), float(bounds[1]), float(bounds[2]), float(bounds[3]))
	_check(rect.has_point(Vector2.ZERO) and rect.size.x < 9000 and rect.size.y < 9000, "assignment chart includes the post and fits three-digit grid axes")
	if str(bundle.post.id) != Campaign.DEFAULT_POST:
		_check(absf(rect.size.x / rect.size.y - 1.6) <= 0.12, "rotated and generated charts fill the landscape plotting sheet")
		for boundary: float in [rect.position.x, rect.position.y, rect.end.x, rect.end.y]:
			_check(is_zero_approx(fposmod(boundary, 100.0)), "nondefault chart boundaries align to whole hundred-metre grid lines")
	for collection: Array in [bundle.mission.targets, bundle.mission.friendlies, bundle.valley.landmarks]:
		for item: Dictionary in collection:
			var point := Vector2(float(item.x), float(item.n))
			var grid := Game.grid_of(point)
			_check(point.is_finite() and rect.has_point(point) and Game.is_valid_grid(grid) and Game.en_of_grid(grid).distance_to(point) <= 7.08, "rotated or seeded target can be plotted and entered without grid clipping")


func _test_game_launch() -> void:
	Game.campaign.configure_profile("", false)
	_check(not Game.start_assignment("post14", "quarry_supply", 15), "Game enforces the campaign lock before installing another post")
	_check(Game.start_assignment("post09", "first_light", 15), "Game launches the mandatory training assignment")
	Game.paused = true
	Game.tutorial_stage = Game.tutorial_lesson_count() - 1
	for target: Dictionary in Game.targets: target.alive = false
	Game.set("_end_reason", "Training complete")
	Game._finish()
	_check(Game.campaign.tutorial_complete(), "the actual mission completion hook records successful campaign training")
	_check(Game.start_assignment("post14", "quarry_supply", 15) and str(Game.current_post.id) == "post14" and is_equal_approx(Game.post_heading, 118), "unlocked launch installs the selected actual post profile")
	var targets := Game.targets.duplicate(true)
	var channels := Game.radio.air_nets.duplicate(true)
	_check(Game.start_assignment("post14", "quarry_supply", 15) and Game.targets == targets and Game.radio.air_nets == channels, "restarting an assignment with its seed preserves targets and actual AIR channels")
	Game.start_assignment("post09", "first_light", 15)
	Game.paused = true
	_check(str(Game.assignment.post_id) == "post09" and str(Game.current_post.id) == "post09" and Game.grid_origin == Game.GRID_ORIGIN, "replaying training uses the same assignment path and restores the original post grid")


func _test_abandonment() -> void:
	Game.campaign.configure_profile("", false)
	Game.start_assignment("post09", "first_light", 87)
	Game.paused = true
	var assignment := Game.assignment.duplicate(true)
	Game.leave_assignment()
	_check(not Game.running and Game.paused and Game.assignment == assignment and not Game.campaign.tutorial_complete(), "leaving retains assignment identity for retry but never completes or saves training progress")
