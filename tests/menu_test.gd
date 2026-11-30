extends Node
## Actual atlas buttons deploy assignments and respect persisted progress policy.

var _main: Node
var _failures: PackedStringArray = []


func _ready() -> void:
	var muted := Sound.is_muted()
	var accumulated := Input.use_accumulated_input
	Sound.set_muted(true, false)
	Input.use_accumulated_input = false
	var display := Vector2i(960,600) if "--small" in OS.get_cmdline_user_args() else Vector2i(1440,900)
	get_window().size = display
	get_window().content_scale_size = display
	await _run()
	Input.use_accumulated_input = accumulated
	Sound.set_muted(muted, false)
	await Sound.shutdown()
	if _failures.is_empty():
		print("MENU TEST PASSED")
		get_tree().quit(0)
	else:
		for failure in _failures: printerr("FAILED: " + failure)
		get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition: _failures.append(message)


func _frames() -> void:
	for frame in 3:
		Game.paused = true
		if _main != null: _main.player.active = false
		await get_tree().process_frame


func _click(control: Control) -> void:
	var point := control.get_global_transform_with_canvas() * (control.size * 0.5)
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		Input.parse_input_event(event)
		await _frames()


func _key(code: int) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		await _frames()


func _run() -> void:
	Game.campaign.configure_profile("", false)
	_main = load("res://scenes/main.tscn").instantiate()
	_main.voice_persistent = false
	add_child(_main)
	await _frames()
	var home := _main.views.title as TitleView
	_check(home.visible and home.selected_post == "post09" and home.selected_mission == "first_light", "a new profile opens the country atlas at the tutorial post")
	_check(home.find_child("StartButton",true,false) == null, "the atlas has no redundant launch button")
	var before: Transform3D = _main.player.global_transform
	await _click(home.find_child("PostPin14", true, false))
	_check(home.selected_post == "post14" and not Game.campaign.can_launch(home.selected_post,home.selected_mission) and _main.mode == "title", "a locked tower can be previewed but cannot deploy before training")
	await _key(KEY_ENTER)
	_check(_main.mode == "title" and not Game.running and _main.player.global_transform.is_equal_approx(before), "locked keyboard deployment cannot bypass training or move the observer")
	await _click(home.find_child("PostPin09", true, false))
	await _click(home.find_child("MissionChoice1", true, false))
	_check(_main.mode == "walk" and Game.assignment.post_id == "post09" and Game.assignment.mission_id == "first_light", "clicking First Light directly starts the tutorial through the campaign")
	await _key(KEY_ESCAPE)
	await _click(_main.views.pause.find_child("LeavePostButton", true, false))
	_check(_main.mode == "title" and not Game.running and not Game.campaign.tutorial_complete(), "abandoning training returns to the atlas without unlocking posts")
	Game.campaign.record_result("post09", "first_light", {"success": true, "reason": "Training complete", "lessons_completed": 3, "score": 100, "grade": "OK"})
	home.opened()
	await _frames()
	await _click(home.find_child("PostPin14", true, false))
	_check(Game.campaign.can_launch(home.selected_post,home.selected_mission) and not home._random.disabled, "completed training unlocks the other posts and generated assignments")
	await _click(home.find_child("MissionChoice2", true, false))
	_check(not Game.campaign.can_launch(home.selected_post,home.selected_mission) and _main.mode == "title" and not Game.running, "locked mission rows show their details without launching")
	await _click(home.find_child("MissionChoice1", true, false))
	_check(_main.mode == "walk" and Game.assignment.post_id == "post14" and is_equal_approx(Game.post_heading, 118.0), "post selection launches its actual differently oriented environment")
	var request := Game.assignment.duplicate(true)
	var geography := Game.valley.duplicate(true)
	await _key(KEY_ESCAPE)
	await _key(KEY_R)
	_check(_main.mode == "walk" and Game.assignment == request and Game.valley == geography, "restart replays the selected assignment and exact seed rather than returning to tutorial")
	await _key(KEY_ESCAPE)
	await _click(_main.views.pause.find_child("LeavePostButton", true, false))
	await _click(home.find_child("RandomAssignmentButton", true, false))
	_check(home.selected_post == "random" and Game.campaign.can_launch(home.selected_post,home.selected_mission), "the atlas's generated-post section selects a playable field assignment")
	await _click(home.find_child("MissionChoice1", true, false))
	_check(_main.mode == "walk" and Game.assignment.post_id == "random" and int(Game.assignment.seed) >= 0 and not Game.is_tutorial(), "generated deployment starts a real seeded operational scenario")
	Game.leave_assignment()
	_main.set_mode("title")
	await _frames()
	await _click(home.find_child("OperatorGuideButton", true, false))
	_check(home._guide.visible, "the operator guide remains available from the home screen")
	await _key(KEY_ENTER)
	_check(not home._guide.visible and _main.mode == "title", "closing the guide cannot accidentally dispatch an assignment")
