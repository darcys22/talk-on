extends Node
## Real viewport pointer regression: no signals or station handlers are invoked
## directly. Run: godot --headless --path . res://tests/mouse_test.tscn

var _failures: PackedStringArray = []
var _main: Node
var _pointer := Vector2.ZERO
var _original_muted := false
var _original_accumulated := true


func _ready() -> void:
	_original_muted = Sound.is_muted()
	_original_accumulated = Input.use_accumulated_input
	Input.use_accumulated_input = false
	get_window().size = Vector2i(1440, 900)
	get_window().content_scale_size = Vector2i(1440, 900)
	await _run()
	Sound.set_muted(_original_muted)
	Input.use_accumulated_input = _original_accumulated
	await Sound.shutdown()
	if _failures.is_empty():
		print("MOUSE TEST PASSED")
		get_tree().quit(0)
	else:
		for failure in _failures:
			printerr("FAILED: " + failure)
		print("MOUSE TEST FAILED (%d)" % _failures.size())
		get_tree().quit(1)


func _check(condition: bool, description: String) -> bool:
	if not condition:
		_failures.append(description)
	return condition


func _frames(count: int = 2) -> void:
	for frame in count:
		# Only the radio's explicit manual ticks advance this test's clock.
		Game.paused = true
		if _main != null:
			_main.player.active = false
		await get_tree().process_frame


func _run() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	add_child(_main)
	await _frames(4)
	_check(_main.mode == "title", "real main starts at the title")
	await _click_control(_main.views.title.find_child("StartButton", true, false))
	if not _check(_main.mode == "walk" and Game.running, "actual title button receives pointer click and starts mission"):
		return
	Sound.set_muted(true)
	_main.valley.set_process(false)
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "walking starts with a visible pointer")

	# World equipment must receive unhandled clicks through the full-screen HUD.
	await _click_world_station("map", Vector3(0, Tower.FLOOR_Y, 1.5))
	_check(_main.mode == "map", "world plotting table click passes through HUD into main")
	var map: MapView = _main.views.map
	var target := Vector2(510, 1020)
	await _click_at(map.point_for_en(target))
	_check(map._plot().distance_to(target) < 6.0, "chart surface receives real pointer input and moves the pin")
	_check(str(Game.card.grid).is_empty(), "moving pin alone does not commit its grid")
	await _click_control(map.plot_button)
	_check(str(Game.card.grid) == Game.grid_of(map._plot()), "actual pencil button commits the plotted grid")
	await _click_text(map, "STEP AWAY")
	_check(_main.mode == "walk", "actual station leave button returns to room")

	await _click_world_station("scope", Vector3(0, Tower.FLOOR_Y, -0.5))
	_check(_main.mode == "scope", "world rangefinder receives pointer click")
	var scope: ScopeView = _main.views.scope
	scope.yaw = 26.5
	scope.pitch = -1.6
	scope.drum = 1140.0
	await _click_control(scope.note_button)
	_check(is_equal_approx(float(Game.notepad.get("range", 0)), 1140.0), "actual range note button writes a reading")
	_check(not Game.notepad.has("bearing"), "scope never records the compass bearing itself")
	await _click_text(scope, "COMPASS")
	_check(_main.mode == "compass", "scope compass button opens the handheld instrument")
	await _click_text(_main.views.compass, "WRITE BEARING ON HANDBOARD")
	_check(is_equal_approx(float(Game.notepad.get("bearing", 0)), 26.5), "actual compass write button copies its bearing")
	await _click_text(_main.views.compass, "LOWER COMPASS")
	_check(_main.mode == "scope", "lowering the compass restores the rangefinder")
	await _click_text(scope, "HAND BOARD")
	_check(_main.mode == "handboard", "scope handboard button opens the worksheet")
	var notes: TextEdit = _find_text_edit(_main.views.handboard)
	await _click_control(notes)
	await _type_text("Check grid.")
	_check(Game.field_notes_text == "Check grid.", "worksheet accepts actual clicked keyboard text input")
	await _click_text(_main.views.handboard, "LOWER HANDBOARD")
	_check(_main.mode == "scope", "lowering the worksheet restores the rangefinder")
	await _click_text(scope, "STEP AWAY")
	await _click_text(_main.hud, "HANDBOARD")
	_check(_main.mode == "handboard", "walk HUD handboard tool receives its pointer click")
	await _click_text(_main.views.handboard, "LOWER HANDBOARD")
	_check(_main.mode == "walk", "HUD-opened worksheet returns to walking")

	# Read, print, take and attach the real physical AIR card using world clicks.
	await _click_world_station("frequency_note", Vector3(-2.05, Tower.FLOOR_Y, 1.65))
	_check(is_equal_approx(float(Game.notepad.get("frequency", 0)), float(Game.mission.frequency)), "clicking printed AIR line copies frequency")
	await _click_world_station("card_printer", Vector3(-2.05, Tower.FLOOR_Y, 1.2))
	_check(Game.has_current_printed_card() and not Game.card_carried, "world printer click produces the prepared paper card")
	await _click_world_station("card_printer", Vector3(-2.05, Tower.FLOOR_Y, 1.2))
	_check(Game.card_carried, "second world printer click takes its card")
	var initial_frequency: float = Game.radio.freq
	await _click_world_station("radio", Vector3(0, Tower.FLOOR_Y, 1.2))
	_check(_main.mode == "radio", "world radio click passes through HUD and opens the panel")
	_check(is_equal_approx(Game.radio.freq, initial_frequency), "opening radio does not tune it")
	var radio_view: RadioView = _main.views.radio
	await _click_control(radio_view.clip_button)
	_check(Game.card_inserted and not Game.card_carried, "actual radio clip button accepts the carried card")
	_check(is_equal_approx(Game.radio.freq, initial_frequency), "clipping paper does not automatically tune the radio")

	# Each tuning event passes through the GUI to main's station event routing.
	await _click_text(radio_view, "UHF")
	_check(Game.radio.active_set == "UHF", "actual set tab changes the active independent receiver")
	var before: float = Game.radio.freq
	await _wheel_at(radio_view.viewport_point(RadioView.TUNE_CENTRE), 1)
	_check(is_equal_approx(Game.radio.freq, before + 0.125), "coarse mouse wheel moves five UHF channels")
	await _click_control(radio_view.fine_button)
	before = Game.radio.freq
	await _wheel_at(radio_view.viewport_point(RadioView.TUNE_CENTRE), 1)
	_check(is_equal_approx(Game.radio.freq, before + 0.025), "clickable fine switch makes mouse wheel move one channel")
	before = Game.radio.freq
	var knob: Vector2 = radio_view.viewport_point(RadioView.TUNE_CENTRE)
	await _drag_pointer(knob, knob + Vector2(50, 0) * radio_view.frame.scale.x)
	_check(Game.radio.freq > before and Game.radio.freq <= before + 0.275, "real left-drag on tuning wheel changes frequency in fine channels")
	var saved_uhf: float = Game.radio.freq
	await _click_text(radio_view, "VHF")
	_check(Game.radio.active_set == "VHF" and is_equal_approx(Game.radio.freq, initial_frequency), "VHF selection preserves its own manually tuned frequency")
	await _click_text(radio_view, "UHF")
	_check(is_equal_approx(Game.radio.freq, saved_uhf), "UHF selection restores its independent tuning")
	await _click_text(radio_view, "VHF")
	for channel in 14:
		await _wheel_at(radio_view.viewport_point(RadioView.TUNE_CENTRE), 1)
	_check(is_equal_approx(Game.radio.freq, 124.350), "player can reach printed AIR frequency with mouse controls alone")
	await _click_control(radio_view.generator_button)
	_check(Game.radio.generator_on, "actual generator switch starts the set")
	Game.radio.tick(Radio.WARM_TIME + 0.1)
	await _click_control(radio_view.flight_button)
	_check(not str(Game.card.flight).is_empty(), "actual flight selector chooses an available aircraft")
	var heading_from := radio_view.viewport_point(RadioView.HEADING_CENTRE + Vector2(0, -50))
	var heading_to := radio_view.viewport_point(RadioView.HEADING_CENTRE + Vector2(50, 0))
	await _drag_pointer(heading_from, heading_to)
	_check(int(Game.card.heading) == 90, "actual heading dial drag selects an easterly run-in")
	await _click_control(radio_view.transmit_button)
	_check(Game.radio.phase == Radio.Phase.SENDING, "actual handset button transmits the prepared card")
	Game.radio.tick(Radio.SEND_TIME + 0.1)
	await _frames()
	_check(Game.radio.phase == Radio.Phase.READBACK, "manual test clock reaches pilot readback")
	Game.note_range(1150.0)
	await _frames()
	_check(not Game.card_inserted, "editing next-call notes invalidates the old paper attachment")
	_check(radio_view.confirm_button.is_visible_in_tree() and radio_view.repeat_button.is_visible_in_tree(), "pending readback keeps mouse controls after draft paper is invalidated")
	await _click_control(radio_view.confirm_button)
	_check(Game.radio.phase == Radio.Phase.INBOUND, "actual correct button accepts the readback")
	Game.radio.tick(maxf(Game.radio.timer - Radio.RUN_IN_TIME + 0.1, 0.1))
	await _frames()
	await _click_control(radio_view.clear_button)
	_check(Game.radio.cleared, "actual clearance lever button clears the run-in")
	await _click_control(radio_view.abort_button)
	_check(Game.radio.phase == Radio.Phase.IDLE, "actual abort button cancels the sortie")


func _click_world_station(station_id: String, player_at: Vector3) -> void:
	if _main.mode != "walk":
		_failures.append("world click attempted outside walk: " + station_id)
		return
	var station: Dictionary = {}
	for candidate: Dictionary in _main.tower.stations:
		if str(candidate.id) == station_id:
			station = candidate
			break
	if not _check(not station.is_empty(), "world station exists: " + station_id):
		return
	_main.player.position = player_at
	_main.player.rotation = Vector3.ZERO
	_main.player.camera.look_at(station.pos)
	_main.player.camera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _frames()
	await _click_at(_main.player.camera.unproject_position(station.pos))


func _click_text(parent: Node, value: String) -> void:
	var button := _find_button(parent, value)
	if _check(button != null, "visible button exists: " + value):
		await _click_control(button)


func _find_button(parent: Node, value: String) -> Button:
	if parent is Button and parent.text == value and parent.is_visible_in_tree():
		return parent
	for child in parent.get_children():
		var found := _find_button(child, value)
		if found != null:
			return found
	return null


func _find_text_edit(parent: Node) -> TextEdit:
	if parent is TextEdit:
		return parent
	for child in parent.get_children():
		var found := _find_text_edit(child)
		if found != null:
			return found
	return null


func _click_control(control: Control) -> void:
	if not _check(control != null and control.is_visible_in_tree(), "pointer target is a visible control"):
		return
	await _click_at(control.get_global_transform_with_canvas() * (control.size * 0.5))


func _click_at(position: Vector2) -> void:
	_move_pointer(position)
	_button_event(position, MOUSE_BUTTON_LEFT, true)
	_button_event(position, MOUSE_BUTTON_LEFT, false)
	await _frames()


func _wheel_at(position: Vector2, direction: int) -> void:
	_move_pointer(position)
	var wheel := MOUSE_BUTTON_WHEEL_UP if direction > 0 else MOUSE_BUTTON_WHEEL_DOWN
	_button_event(position, wheel, true)
	_button_event(position, wheel, false)
	await _frames()


func _drag_pointer(from: Vector2, to: Vector2) -> void:
	_move_pointer(from)
	_button_event(from, MOUSE_BUTTON_LEFT, true)
	_move_pointer(to, MOUSE_BUTTON_MASK_LEFT)
	_button_event(to, MOUSE_BUTTON_LEFT, false)
	await _frames()


func _move_pointer(position: Vector2, mask: int = 0) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = position
	motion.global_position = position
	motion.relative = position - _pointer
	motion.button_mask = mask
	_pointer = position
	Input.parse_input_event(motion)


func _button_event(position: Vector2, index: int, pressed: bool) -> void:
	var button := InputEventMouseButton.new()
	button.position = position
	button.global_position = position
	button.button_index = index
	button.pressed = pressed
	button.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed and index == MOUSE_BUTTON_LEFT else 0
	Input.parse_input_event(button)


func _type_text(value: String) -> void:
	for character in value:
		var key := InputEventKey.new()
		key.unicode = character.unicode_at(0)
		key.pressed = true
		Input.parse_input_event(key)
		key = key.duplicate()
		key.pressed = false
		Input.parse_input_event(key)
	await _frames()
