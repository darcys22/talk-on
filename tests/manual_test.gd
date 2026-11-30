extends Node
## The operator reads real book pages beside notes and can still key the radio.

var _failures: PackedStringArray = []
var _main: Node
var _voice: VoiceRadioController
var _device: VoiceFixtures.Device


func _ready() -> void:
	var muted := Sound.is_muted()
	var accumulated := Input.use_accumulated_input
	Sound.set_muted(true, false)
	Input.use_accumulated_input = false
	get_window().size = Vector2i(1440, 900)
	get_window().content_scale_size = Vector2i(1440, 900)
	Game.set_process(false)
	await _run()
	if _main != null: _main.queue_free()
	await get_tree().process_frame
	Sound.set_muted(muted, false)
	Input.use_accumulated_input = accumulated
	await Sound.shutdown()
	if _failures.is_empty():
		print("MANUAL TEST PASSED")
		get_tree().quit(0)
	else:
		for failure in _failures: printerr("FAILED: " + failure)
		print("MANUAL TEST FAILED (%d)" % _failures.size())
		get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition: _failures.append(message)


func _frames(count: int = 3) -> void:
	for frame in count:
		Game.paused = true
		if _main != null: _main.player.active = false
		await get_tree().process_frame


func _key(code: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	await _frames()


func _tap(code: int) -> void:
	await _key(code, true)
	await _key(code, false)


func _click(point: Vector2, button: int = MOUSE_BUTTON_LEFT) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.position = point
		event.global_position = point
		event.pressed = pressed
		Input.parse_input_event(event)
		await _frames()


func _run() -> void:
	var document: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(RadioManualView.BOOK_PATH))
	_check(document.pages.size() == 16 and document.source_references.size() >= 3, "handbook contains16 compact pages and primary-source references")
	var all_text := ""
	for page: Dictionary in document.pages:
		_check(str(page.body).split(" ").size() <= 80 and str(page.title) != "", "each authored page is a short readable lesson: " + str(page.title))
		all_text += str(page.body) + "\n"
	for phrase: String in ["READBACK CORRECT", "SAY AGAIN", "CORRECTION", "CLEARED HOT", "ABORT", "NINER"]:
		_check(all_text.contains(phrase), "handbook teaches the supported procedure phrase: " + phrase)
	for obsolete: String in ["PRESS CONFIRM", "TURN THE GRID DRUMS", "CLEARED TO ENGAGE", "OVER AND OUT"]:
		_check(not all_text.to_upper().contains(obsolete), "handbook does not teach an obsolete or unsupported command: " + obsolete)
	_check(document.scope_note.contains("abbreviated") and document.scope_note.contains("nine-line"), "source metadata distinguishes the fictional short drill from full CAS training")
	_voice = VoiceRadioController.new()
	_device = VoiceFixtures.Device.new()
	_voice.device = _device
	_voice.transport = VoiceFixtures.Http.new()
	_voice.recognition_factory = func() -> VoiceRecognition: return VoiceFixtures.Recognition.new()
	_voice.synthesis_factory = func() -> VoiceSynthesis: return VoiceFixtures.Synthesis.new()
	_main = load("res://scenes/main.tscn").instantiate()
	_main.voice_persistent = false
	_main.voice = _voice
	add_child(_main)
	await _frames(5)
	_voice.save_settings({"provider": "openai"}, "fixture-manual-key", "")
	_check(TestSession.start(0, _main), "manual test starts through the production assignment path")
	TestSession.program_air(Game.radio, "A", 0, "R1")
	ReviewPose.at_station(_main, "transmit")
	await _frames()
	await _test_book_and_notes()
	await _test_page_ink_and_turning()
	await _test_transmit_while_reading()
	await _test_world_occlusion()


func _test_book_and_notes() -> void:
	var body: Transform3D = _main.player.global_transform
	var eye: Transform3D = _main.player.camera.global_transform
	await _tap(KEY_N)
	await _tap(KEY_TAB)
	_check(_main.player.manual_raised and _main.player.handboard_raised, "N manual and Tab notes remain raised together")
	_check(_main.player._manual_rig != null and _main.player._manual_rig.is_visible_in_tree(), "the held manual is the finished imported model")
	_check(_main.player.manual_left_paper != null and _main.player.manual_right_paper != null, "both readable page surfaces use authored paper meshes")
	_check(_main.player.global_transform.is_equal_approx(body) and _main.player.camera.global_transform.is_equal_approx(eye), "opening reading tools never teleports or turns the observer")
	_check(_main.views.manual_left.page_index == 0 and _main.views.manual_right.page_index == 1, "opening presents the first facing lesson spread")
	var left_centre := (_main.surfaces.manual_left as WorldSurface).viewport_point_on_screen(_main.player.camera, Vector2(320, 420))
	var right_centre := (_main.surfaces.manual_right as WorldSurface).viewport_point_on_screen(_main.player.camera, Vector2(320, 420))
	var notes_centre := (_main.surfaces.handboard as WorldSurface).viewport_point_on_screen(_main.player.camera, Vector2(450, 600))
	_check(get_viewport().get_visible_rect().has_point(left_centre) and get_viewport().get_visible_rect().has_point(right_centre) and get_viewport().get_visible_rect().has_point(notes_centre), "both facing pages and the raised notes fit in the standing view")
	await _tap(KEY_N)
	_check(not _main.player.manual_raised and _main.player.handboard_raised, "stowing the manual leaves the notes raised")
	await _tap(KEY_N)


func _turn_page(surface_id: String) -> void:
	var page := _main.views[surface_id] as RadioManualView
	var button: Button = page._turn
	var uv := button.get_global_transform_with_canvas() * (button.size * .5)
	var point := (_main.surfaces[surface_id] as WorldSurface).viewport_point_on_screen(_main.player.camera, uv)
	var hit: Dictionary = _main.surface_at(point)
	_check(hit.get("surface") == _main.surfaces[surface_id], "native pointer reaches the manual page turn control: " + surface_id)
	await _click(point)


func _test_page_ink_and_turning() -> void:
	var left := _main.views.manual_left as RadioManualView
	var right := _main.views.manual_right as RadioManualView
	var largest_ink := 0
	_check(left._turn.disabled, "the first spread cannot turn back before pageone")
	for spread in 8:
		_check(left.page_index == spread * 2 and right.page_index == spread * 2 + 1, "page buttons advance the actual facing spread in order")
		await _frames()
		for page: RadioManualView in [left, right]:
			largest_ink = maxi(largest_ink, page._body.get_content_height())
			_check(page._body.get_content_height() <= page._body.size.y, "large readable type fits without a hidden scroll area: " + page._title.text)
			_check(page._title.get_minimum_size().y <= page._title.size.y, "page heading fits its authored ink area: " + page._title.text)
		if spread < 7: await _turn_page("manual_right")
	print("MANUAL INK pages=16 max_height=%d body_height=%d" % [largest_ink, int(left._body.size.y)])
	_check(right._turn.disabled, "the final spread does not turn beyond the last lesson")
	await _turn_page("manual_left")
	_check(left.page_index == 12 and right.page_index == 13, "native back button turns to the preceding two pages")
	for step in 6:
		if left.page_index <= 0: break
		await _turn_page("manual_left")
	_check(left.page_index == 0 and right.page_index == 1, "native back turns return to the first facing spread")


func _test_transmit_while_reading() -> void:
	await _key(KEY_E, true)
	_check(_voice.recording and _main.player.manual_raised and _main.player.handboard_raised, "PTT starts while both the manual and notes remain readable")
	_device.pcm_chunk.emit(VoiceFixtures.tone())
	await _key(KEY_E, false)
	await _frames(6)
	var call := Game.radio.current_conversation("A")
	_check(not call.is_empty() and call.pending.grid == "083-267", "a spoken example reaches the real radio while the book remains open")
	_check(_main.player.manual_raised and _main.player.handboard_raised and not _voice.recording, "release finishes the transmission without dismissing either reading tool")


func _test_world_occlusion() -> void:
	ReviewPose.at_station(_main, "tuning")
	_main.player.manual_raised = false
	await _frames()
	var point: Vector2 = _main.player.camera.unproject_position(_main.mechanical_radio.control_position("CoarseTuneWheel"))
	_check(str(_main.mechanism_at(point).get("id", "")) == "CoarseTuneWheel", "the actual side tuning wheel is reachable before the book covers it")
	await _tap(KEY_N)
	_check(is_finite(_main.player.manual_occlusion_distance(point)), "the finished held book lies in front of the tuning wheel")
	var before := float(Game.radio.presets[Game.radio.program_memory].frequency)
	await _click(point, MOUSE_BUTTON_WHEEL_UP)
	_check(is_equal_approx(float(Game.radio.presets[Game.radio.program_memory].frequency), before), "scrolling over book paper cannot operate hidden machinery behind it")
	await _tap(KEY_N)
	_check(not _main.player.manual_raised, "N puts the authored book away again")
