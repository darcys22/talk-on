extends Node
## Training progression, preserved equipment and operational mission boundaries.

var _failures: PackedStringArray = []
var _log_start := 0


func _check(condition: bool, message: String) -> void:
	if not condition: _failures.append(message)


func _paper_contains(main: Node, text: String) -> bool:
	return str(main.tower._orders_label.text).replace("\n", " ").to_upper().contains(text.to_upper())


func _check_lesson_orders(main: Node, stage: int) -> void:
	var lesson: Dictionary = Game.mission.tutorial_lessons[stage]
	_check(Game.mission.orders == lesson.orders, "lesson %d keeps its own tactical brief without accumulated teaching" % (stage + 1))
	_check(Game.mission.get("guidance", "") == lesson.guidance and _paper_contains(main, str(lesson.guidance)), "lesson %d teaching is printed on incoming orders" % (stage + 1))
	_check(not Game.radio_log.any(func(row: Dictionary) -> bool: return int(row.id) > _log_start and str(row.who) in ["INSTRUCTOR", "TELEPRINTER"]), "lesson %d teaching and handoffs never enter the radio log" % (stage + 1))


func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.voice_persistent = false
	add_child(main)
	await get_tree().process_frame
	_log_start = int(Game.radio_log.back().id) if not Game.radio_log.is_empty() else 0
	TestSession.start(0, main)
	Game.paused = true
	main.player.active = false
	var initial_time := Game.time_left
	Game.tick(7200.0)
	_check(Game.is_tutorial() and Game.running and Game.tutorial_stage == 0, "two hours of practice cannot time out or skip a lesson")
	_check(is_equal_approx(Game.time_left, initial_time) and is_equal_approx(Game.elapsed_time, 7200), "untimed training still advances the actual wall clock")
	_check(Game.tutorial_lesson_count() == 3 and main.tower._orders_label.text.contains("TRAINING 1/3"), "training begins with three guided lessons printed on the incoming orders")
	_check_lesson_orders(main, 0)
	_check(main.hud.error_message == "", "routine tutorial guidance never becomes a screen banner")
	Game.add_exposure(200, true)
	_check(Game.transmissions == 1 and is_zero_approx(Game.exposure) and Game.running, "practice transmissions cannot trigger mortar punishment")
	var sorties := Game.flights_left.duplicate()
	for flight: String in sorties: Game.consume_flight(flight)
	_check(Game.flights_left == sorties, "practice flights can be called again after a miss or abort")
	Game.radio.toggle_generator()
	Game.radio.tick(Radio.WARM_TIME + 0.1)
	var saved_frequency := float(Game.mission.frequency)
	Game.radio.set_frequency(saved_frequency)
	TestSession.program_air(Game.radio)
	_check(bool(TestSession.instruct(Game.radio, "status").accepted), "a real spoken status request creates operator and pilot traffic")
	var conversation_rows: Array = Game.radio_log.duplicate(true)
	_check(conversation_rows.size() >= 2 and str(conversation_rows[-2].who) == "YOU" and str(conversation_rows[-1].who) != "YOU", "genuine operator and pilot lines stay on the conversation log")
	Game.note_plot(Vector2.ZERO, Vector2(510, 1020))
	Game.set_field_notes("Keep this observation between lessons.")
	var note_count := Game.recorded_entries.size()
	var player_pose: Transform3D = main.player.global_transform
	var old_aircraft: Dictionary = Game.aircraft.dive_bomber.duplicate(true)
	Game.aircraft.dive_bomber.cep = 0.0
	Game.aircraft.dive_bomber.radius = 80.0
	for stage in 3:
		var centre := Vector2.ZERO
		for unit: Dictionary in Game.targets: centre += unit.en
		centre /= Game.targets.size()
		Game.resolve_strike("dive_bomber", centre, 90)
		_check(Game.targets_alive() == 0, "a real strike resolves training targets in lesson %d" % (stage + 1))
		_check(not bool(TestSession.instruct(Game.radio, "order", "251-152", 90).accepted), "a fresh call cannot block the handoff after a training target is destroyed")
		var rendered_units: Dictionary = (main.valley.get("_unit_nodes") as Dictionary).duplicate()
		Game.tick(0.1)
		_check(main.valley.get("_unit_nodes") == rendered_units, "printing a handoff notice preserves the existing battlefield and wreck nodes")
		if stage < 2:
			_check(_paper_contains(main, "TARGETS DESTROYED. NEXT LESSON PREPARING."), "lesson %d handoff preparation is printed before targets change" % (stage + 1))
			Game.tick(4.0)
			_check(Game.tutorial_stage == stage, "the player has time to watch the strike before new orders")
			Game.tick(4.1)
			await get_tree().process_frame
			Game.paused = true
			main.player.active = false
			_check(Game.tutorial_stage == stage + 1 and Game.running and main.mode == "walk", "new targets appear in the room without a debrief or restart")
			_check(Game.targets_alive() > 0 and main.valley.get("_unit_nodes").size() == Game.targets.size() + Game.friendlies.size(), "the valley renders each new training target group")
			_check(main.player.global_transform.is_equal_approx(player_pose), "lesson transitions never move the observer")
			_check(Game.recorded_entries.size() == note_count and Game.field_notes_text.contains("between lessons"), "the handboard remains intact across lessons")
			_check(Game.radio.generator_on and Game.radio.warm >= 1 and is_equal_approx(float(Game.radio.presets.R1.frequency), saved_frequency), "new orders retain power, warmth and manual tuning")
			_check(main.tower._orders_label.text.contains("TRAINING %d/3" % (stage+2)), "lesson %d is printed on the incoming orders: %s" % [stage+2,main.tower._orders_label.text])
			_check_lesson_orders(main, stage + 1)
			_check(_paper_contains(main, "NEW TARGETS / AIR NETS UPDATED.") and not _paper_contains(main, "NEXT LESSON PREPARING"), "the fresh lesson replaces its previous handoff notice")
			for row: Dictionary in conversation_rows:
				_check(Game.radio_log.any(func(current: Dictionary) -> bool: return int(current.id) == int(row.id) and str(current.text) == str(row.text)), "lesson handoffs preserve earlier genuine conversation ink")
			_check(main.hud.error_message == "", "lesson progression stays off the centre-screen HUD")
		else:
			_check(_paper_contains(main, "ALL THREE LESSONS COMPLETE. REPORT FOLLOWS."), "the final completion message is printed on incoming orders before debrief")
			Game.tick(Game.END_DELAY + 0.1)
	_check(not Game.running and main.mode == "debrief", "the tutorial completes after all three target groups")
	_check(Game.campaign.tutorial_complete(), "printing tutorial handoffs still awards completion only after all three lessons")
	Game.aircraft.dive_bomber = old_aircraft
	TestSession.start(1)
	Game.paused = true
	var combat_time := Game.time_left
	Game.tick(10)
	_check(not Game.is_tutorial() and is_equal_approx(Game.time_left, combat_time - 10), "operational assignments retain their mission clock")
	var combat_flights := Game.flights_left.size()
	Game.consume_flight(str(Game.flights_left[0]))
	_check(Game.flights_left.size() == combat_flights - 1, "operational sorties remain finite")
	Game.tick(Game.time_left + 1)
	Game.tick(1.1)
	_check(not Game.running, "operational missions can still time out")
	await Sound.shutdown()
	if _failures.is_empty():
		print("TUTORIAL TEST PASSED")
		get_tree().quit(0)
	else:
		for failure: String in _failures: printerr("FAILED: " + failure)
		get_tree().quit(1)
