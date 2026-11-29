extends Node
## Real printed-line clicks and scrolling through the whole physical notes page.

var _main: Node
var _failures: PackedStringArray = []
var _pointer := Vector2.ZERO
var _muted := false
var _accumulated := true


func _ready() -> void:
	_muted = Sound.is_muted()
	_accumulated = Input.use_accumulated_input
	Sound.set_muted(true, false)
	Input.use_accumulated_input = false
	get_window().size = Vector2i(1440, 900)
	get_window().content_scale_size = Vector2i(1440, 900)
	await _run()
	Sound.set_muted(_muted, false)
	Input.use_accumulated_input = _accumulated
	await Sound.shutdown()
	if _failures.is_empty():
		print("LOG NOTES TEST PASSED")
		get_tree().quit(0)
	else:
		for failure in _failures: printerr("FAILED: " + failure)
		print("LOG NOTES TEST FAILED (%d)" % _failures.size())
		get_tree().quit(1)


func _check(condition: bool, message: String) -> bool:
	if not condition: _failures.append(message)
	return condition


func _frames(count: int = 4) -> void:
	for frame in count:
		Game.paused = true
		if _main != null: _main.player.active = false
		await get_tree().process_frame


func _run() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	add_child(_main)
	await _frames()
	TestSession.start(0, _main)
	_main.valley.set_process(false)
	await _frames()
	Game.set_target_grid("321-654")
	Game.set_attack_heading(270)
	var radio_settings: Dictionary = Game.radio.sets.duplicate(true)
	var active_radio := Game.radio.active_radio
	_main.player.focus_at(Vector3(0, Tower.FLOOR_Y, 1.3), Vector3(0, Tower.FLOOR_Y + 1.7, 3.55), 65)
	Game.say("ANVIL", "HEADING 126.\nREADBACK GRID 251-152. Holding until the observer confirms this complete readback.")
	await _frames()
	var target := _log_target("HEADING 126")
	if not _check(not target.is_empty(), "live printed log exposes the exact heading row as a world click target"): return
	var label := target.hit_anchor as Label3D
	var bounds := label.get_aabb()
	_check(label.text == str(target.displayed_text) and not label.text.contains("\n"), "each wrapped printed row is independently rendered and carries exactly its visible text")
	await _click(_main.player.camera.unproject_position(label.to_global(bounds.get_center())))
	if not _check(not Game.recorded_entries.is_empty(), "clicking printed ink creates a field-note entry"): return
	var recorded: Dictionary = Game.recorded_entries.back().duplicate(true)
	_check(str(recorded.text) == str(target.displayed_text) and int(recorded.values.radio_log_source) == int(target.source_id), "native pointer click copies the exact displayed row and its stable source ID")
	_check(int(Game.target_order.heading) == 270 and str(Game.target_order.grid) == "321-654" and Game.radio.sets == radio_settings and Game.radio.active_radio == active_radio, "copying a readback never changes heading, grid, selected radio or tuning")
	var outside := label.to_global(Vector3(bounds.end.x + 0.025, bounds.get_center().y, 0))
	_check(str(_main._hovered_station(_main.player.camera.unproject_position(outside)).get("id", "")) != "radio_log_note", "blank paper outside printed glyph bounds is not a log-line hotspot")
	Game.say("HORNET", "A different line printed after the copied readback. HEADING 240.")
	await _frames()
	_check(Game.recorded_entries[0] == recorded, "new radio traffic cannot rewrite a copied line")
	var continuation := _log_target("HEADING 240")
	if _check(not continuation.is_empty(), "updated wrapped rows replace old text and hit metadata together"):
		await _click(_main.player.camera.unproject_position(continuation.pos))
		_check(str(Game.recorded_entries.back().text) == str(continuation.displayed_text), "clicking a continuation copies that visible row rather than the first row or whole message")
	_check(not Game.note_radio_log_line("two\nrows") and not Game.note_radio_log_line("   "), "the copied-row API rejects multiline and empty input")
	await _test_notes_page()
	await _test_writing_with_card()


func _log_target(fragment: String) -> Dictionary:
	for target: Dictionary in _main.tower.stations:
		if str(target.id) == "radio_log_note" and str(target.displayed_text).contains(fragment): return target
	return {}


func _test_notes_page() -> void:
	Game.set_field_notes("Keep this free writing.")
	for index in 40:
		Game.note_radio_log_line("RECEIVED %02d / HEADING 126." % index, 1000 + index, 0)
	_main._open_tool("handboard")
	await _frames(6)
	var handboard: HandboardView = _main.views.handboard
	var scroll := handboard.find_child("FieldNotesPageScroll", true, false) as ScrollContainer
	if not _check(scroll != null, "the physical notes use one flowing page scroll area"): return
	_check(scroll.size.y >= 970 and scroll.position.y == HandboardView.CONTENT_TOP, "recorded lines can use the whole writable page rather than a half-page pane")
	var point := _paper_point(Vector2(450, 600))
	for index in 80: _wheel(point, MOUSE_BUTTON_WHEEL_UP)
	await _frames()
	_check(scroll.scroll_vertical <= 1, "actual wheel input reaches the beginning of the notes")
	for index in 100: _wheel(point, MOUSE_BUTTON_WHEEL_DOWN)
	await _frames()
	var last: Dictionary = Game.recorded_entries.back().duplicate(true)
	var row := handboard.entry_control(int(last.id))
	_check(scroll.scroll_vertical > 0 and row.get_global_rect().intersects(scroll.get_global_rect()), "actual wheel input reveals later recorded lines on the full sheet")
	var count := Game.recorded_entries.size()
	await _click(_main.surfaces.handboard.viewport_point_on_screen(_main.player.camera, row.get_global_rect().get_center()), MOUSE_BUTTON_RIGHT)
	_check(Game.recorded_entries.size() == count - 1 and Game.field_notes_text == "Keep this free writing.", "right-click erases only the visible recorded row after scrolling")
	var before := scroll.get_v_scroll_bar().max_value
	var writing: PackedStringArray = []
	for index in 35: writing.append("Free writing line %02d." % index)
	Game.set_field_notes("\n".join(writing))
	await _frames(6)
	_check(scroll.get_v_scroll_bar().max_value > before + 600, "long free writing continues through the same page scroll instead of a second trapped editor")


func _test_writing_with_card() -> void:
	TestSession.start(0, _main)
	Game.paused = true
	Game.note_plot(Vector2.ZERO, Vector2(510, 1020))
	Game.print_reference_card()
	Game.take_data_card()
	Game.attach_data_card("handboard", Vector2(0.5, 0.23))
	_main._open_tool("handboard")
	await _frames(6)
	var editor := (_main.views.handboard as HandboardView).find_child("FreehandNotes", true, false) as TextEdit
	await _click(_paper_point(Vector2(450, 960)))
	await _frames()
	_check(editor.has_focus(), "a reference card elsewhere on the clipboard does not continually steal free-writing focus")
	var press := InputEventKey.new()
	press.keycode = KEY_A
	press.unicode = 65
	press.pressed = true
	Input.parse_input_event(press)
	var release := press.duplicate() as InputEventKey
	release.pressed = false
	Input.parse_input_event(release)
	await _frames()
	_check(Game.field_notes_text.contains("A"), "keyboard input still writes through the world viewport when a reference card is mounted")


func _paper_point(point: Vector2) -> Vector2:
	return (_main.surfaces.handboard as WorldSurface).viewport_point_on_screen(_main.player.camera, point)


func _click(point: Vector2, index: int = MOUSE_BUTTON_LEFT) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	motion.relative = point - _pointer
	_pointer = point
	Input.parse_input_event(motion)
	_button(point, index, true)
	_button(point, index, false)
	await _frames()


func _wheel(point: Vector2, index: int) -> void:
	_button(point, index, true)
	_button(point, index, false)


func _button(point: Vector2, index: int, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = index
	event.pressed = pressed
	Input.parse_input_event(event)
