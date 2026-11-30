extends Node
## Real viewport pointer drags move the one authored card between room objects.

var _failures: PackedStringArray = []
var _main: Node
var _pointer := Vector2.ZERO
var _muted := false
var _accumulated := true


func _ready() -> void:
	_muted = Sound.is_muted()
	_accumulated = Input.use_accumulated_input
	Input.use_accumulated_input = false
	Sound.set_muted(true, false)
	var display := Vector2i(960,600) if "--small" in OS.get_cmdline_user_args() else Vector2i(1440,900)
	get_window().size = display
	get_window().content_scale_size = display
	await _run()
	Sound.set_muted(_muted, false)
	Input.use_accumulated_input = _accumulated
	await Sound.shutdown()
	if _failures.is_empty():
		print("CARD DRAG TEST PASSED")
		get_tree().quit(0)
	else:
		for failure in _failures:
			printerr("FAILED: " + failure)
		print("CARD DRAG TEST FAILED (%d)" % _failures.size())
		get_tree().quit(1)


func _check(condition: bool, description: String) -> bool:
	if not condition:
		_failures.append(description)
	return condition


func _frames(count: int = 3) -> void:
	for frame in count:
		Game.paused = true
		if _main != null:
			_main.player.active = false
		await get_tree().process_frame


func _run() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	_main.voice_persistent = false
	add_child(_main)
	await _frames()
	TestSession.start(0, _main)
	_main.valley.set_process(false)
	await _frames()
	Game.note_plot(Vector2.ZERO, Vector2(510, 1020))
	Game.set_field_notes("Keep this printed snapshot.")
	var spoken_drafts := Game.radio.drafts.duplicate(true)
	var original_frequency: float = float(Game.radio.presets[Game.radio.program_memory].frequency)
	var print_station: Dictionary = {}
	for station: Dictionary in _main.tower.stations:
		if str(station.id) == "card_print":
			print_station = station
			break
	if not _check(not print_station.is_empty(), "dedicated printer has its actual print control"):
		return
	ReviewPose.at_station(_main,"printer")
	await _frames()
	await _click(_main.player.camera.unproject_position(print_station.pos))
	if not _check(Game.has_data_card() and Game.card_mount == "printer", "clicking the physical print control produces the reference card"):
		return
	var snapshot: Dictionary = Game.printed_card.duplicate(true)
	var card: Node3D = _main.card_drag.card
	if not _check(card != null and ImportedAssets.first_mesh(card) != null, "reference card is an authored 3D asset"):
		return
	var size := _authored_card_size(card)
	_check(size.x >= 0.175 and size.y >= 0.12, "printer output has enlarged readable reference-card dimensions")
	_main._open_tool("handboard")
	await _frames()
	await _drag_card_to(_surface_point("handboard", Vector2(0.5, 0.78)))
	if not _check(Game.card_mount == "handboard", "actual pointer drag transfers printer card onto the clipboard"):
		return
	_check_paper_fit("handboard", card)
	_check(Game.card_offset("handboard").distance_to(Vector2(0.5, 0.78)) < 0.035, "clipboard remembers the drop's normalized position")
	await _drag_card_to(_surface_point("handboard", Vector2(0.5, 0.24)))
	_check(Game.card_mount == "handboard" and Game.card_offset("handboard").distance_to(Vector2(0.5, 0.24)) < 0.035, "dragging the mounted card repositions it on the clipboard")
	await _drag_card_to(_surface_point("handboard", Vector2(0.001, 0.001)), -1, Vector2(0.055, 0.03))
	_check_paper_fit("handboard", card)
	await _drag_card_to(_surface_point("handboard", Vector2(0.5, 0.24)))
	var notes: HandboardView = _main.views.handboard
	var first_entry: Control = notes.entry_control(int(Game.recorded_entries[0].id))
	var entry_point := first_entry.get_global_transform_with_canvas() * (first_entry.size * 0.5)
	_check(notes.reference_card_rect().has_point(entry_point), "reference card physically covers the recorded-row test point")
	var records := Game.recorded_entries.size()
	ReviewPose.at_station(_main, "map")
	await _frames()
	await _raise_board()
	await _drag_card_to(_surface_point("map", Vector2(0.35, 0.5)))
	if not _check(Game.card_mount == "map", "clipboard reference can be dragged onto the physical plotting map"):
		return
	var map_size := _authored_card_size(card)
	_check(map_size.x >= 0.75 and map_size.y >= 0.50, "chart-mounted figures have a larger physical print for the standing plotting view")
	_check_paper_fit("map", card)
	await _drag_card_to(_surface_point("map", Vector2(0.6, 0.6)))
	_check(Game.card_offset("map").distance_to(Vector2(0.6, 0.6)) < 0.035, "map reference can be repositioned by dragging its actual card")
	var saved_map := Game.card_offset("map")
	_main._open_tool("handboard")
	await _frames()
	await _drag_card_to(_surface_point("map", Vector2(0.999, 0.001)), -1, Vector2(-0.055, 0.03))
	_check_paper_fit("map", card)
	await _drag_card_to(_surface_point("map", saved_map))
	await _raise_board()
	await _drag_card_to(_surface_point("handboard", Vector2(0.5, 0.75)))
	_check(Game.card_mount == "handboard" and Game.card_offset("map").is_equal_approx(saved_map), "moving to clipboard preserves the map's previous card position")
	ReviewPose.at_station(_main, "transmit")
	await _frames()
	await _raise_board()
	await _drag_card_to(_radio_point(Vector2(0.72, 0.18)))
	if not _check(Game.card_mount == "radio", "clipboard reference can be dragged freely onto the actual radio face"):
		return
	_check(Game.card_offset("radio").distance_to(Vector2(0.72, 0.18)) < 0.035, "radio stores an arbitrary face position rather than forcing a socket")
	var radio_size := _authored_card_size(card)
	_check(radio_size.x >= 0.50 and radio_size.y >= 0.35, "radio reference is large enough to read beside the cabinet's controls")
	var outer_edge := card.to_global(Vector3(0.055, 0.03, 0.001))
	var edge_hit: Dictionary = _main.card_drag.hit_test(_main.player.camera, _main.player.camera.unproject_position(outer_edge))
	_check(int(edge_hit.get("serial", -1)) == Game.active_card_serial, "the enlarged radio card remains clickable beyond the old card's edges")
	await _drag_card_to(_radio_point(Vector2(0.62, 0.6)))
	_check(Game.card_mount == "radio" and Game.card_offset("radio").distance_to(Vector2(0.62, 0.6)) < 0.035, "radio reference can be repositioned across the instrument face")
	await _drag_card_to(_radio_point(Vector2(0.001, 0.001)), -1, Vector2(0.055, 0.03))
	var half_radio := radio_size / CardDrag.RADIO_RECT.size * 0.5
	_check(Game.card_mount == "radio" and Game.card_offset("radio").distance_to(half_radio) < 0.006, "dragging the enlarged edge keeps the whole card within the radio face")
	await _drag_card_to(_surface_point("handboard", Vector2(0.5, 0.75)))
	_check(Game.card_mount == "handboard", "radio reference can be dragged back to the clipboard")
	_check(_authored_card_size(card).distance_to(size) < 0.006, "returning to the clipboard restores the small card without changing its snapshot")
	Game.set_card_offset("handboard", Vector2.ONE)
	await _frames()
	_check_paper_fit("handboard", card)
	var before_invalid := Game.card_offset("handboard")
	await _drag_card_to(Vector2(30, 90))
	_check(Game.card_mount == "handboard" and Game.card_offset("handboard").is_equal_approx(before_invalid), "release away from an accepting surface restores the previous card position")
	_check(not Game.set_card_offset("handboard", Vector2(NAN, 0.5)) and Game.card_offset("handboard").is_equal_approx(before_invalid), "invalid placement coordinates cannot corrupt the physical card state")
	Game.set_field_notes("Amended after the card was printed.")
	await _frames()
	_check(Game.printed_card == snapshot and Game.printed_card_stale, "dragging or editing notes never changes the immutable printed snapshot")
	_check(Game.card_mount == "handboard", "a stale printed reference remains physically mounted")
	_check(Game.radio.drafts == spoken_drafts and is_equal_approx(float(Game.radio.presets[Game.radio.program_memory].frequency), original_frequency), "all card transfers preserve spoken instructions and tuning")
	_main._open_tool("binoculars")
	await _frames()
	_check(not _main.card_drag.card.is_visible_in_tree() and _main.card_drag.hit_test(_main.player.camera, _main.player.camera.unproject_position(_main.card_drag.card_position())).is_empty(), "hidden reference cards never intercept optical-view input")
	_main._open_tool("lower_binoculars")
	await _frames()
	_check(_main.card_drag.card.is_visible_in_tree(), "leaving binoculars restores the mounted physical card")
	await _raise_board()
	await _drag_card_to(_surface_point("handboard", Vector2(0.5, 0.24)))
	_check(notes.reference_card_rect().has_point(entry_point), "discard test targets a card covering a recorded note")
	var written_notes := Game.field_notes_text
	var look_from: Vector2 = _main.player.camera.unproject_position(_main.card_drag.card_position())
	var before_look: float = _main.player.rotation.y
	_move(look_from)
	_main.player.active = true
	_button(look_from, MOUSE_BUTTON_RIGHT, true)
	_move(look_from + Vector2(35, 0), MOUSE_BUTTON_MASK_RIGHT)
	_button(look_from + Vector2(35, 0), MOUSE_BUTTON_RIGHT, false)
	await _frames()
	_check(not is_equal_approx(_main.player.rotation.y, before_look), "right-drag over a reference card still looks around")
	_check(Game.has_data_card() and Game.card_mount == "handboard" and Game.recorded_entries.size() == records and Game.field_notes_text == written_notes, "looking by right-drag preserves the card and the notes underneath")
	var old_serial := int(snapshot.serial)
	await _click(_main.surfaces.handboard.viewport_point_on_screen(_main.player.camera, entry_point), MOUSE_BUTTON_RIGHT)
	_check(not Game.has_data_card() and _main.card_drag.cards.is_empty(), "right-click discards the physical reference card")
	_check(Game.recorded_entries.size() == records and Game.field_notes_text == written_notes, "discarding a card never erases the recorded row or writing below it")
	var empty_hit: Dictionary = _main.card_drag.hit_test(_main.player.camera, _main.player.camera.unproject_position(_main.card_drag.card_position()))
	_check(empty_hit.is_empty() and not _main.card_drag.is_dragging(), "discarded paper cannot be picked up or dragged")
	_check(Game.radio.drafts == spoken_drafts and is_equal_approx(float(Game.radio.presets[Game.radio.program_memory].frequency), original_frequency), "discarding paper preserves spoken instructions and tuning")
	_check(Game.print_reference_card() and int(Game.printed_card.serial) == old_serial + 1 and Game.card_mount == "printer", "discarding allows a fresh print without resetting its serial number")
	await _coexisting_cards()
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "card dragging preserves the visible pointer")


func _coexisting_cards() -> void:
	var field_serial := Game.active_card_serial
	var field_snapshot := Game.printed_card.duplicate(true)
	ReviewPose.at_station(_main,"printer")
	await _frames()
	await _raise_board()
	await _drag_card_to(_surface_point("handboard", Vector2(0.5, 0.23)), field_serial)
	var net: Dictionary = Game.radio.air_nets[1]
	Game.radio.select_memory("R2")
	Game.radio.set_type(str(net.set_id))
	Game.radio.set_mode(str(net.mode))
	Game.radio.set_frequency(float(net.frequency))
	Game.radio.select_memory("R1")
	Game.note_radio_memory("R2")
	Game.reference_card_kind = "radio"
	_check(Game.print_reference_card(), "a radio-only reference prints alongside the mounted field card")
	var radio_serial := Game.active_card_serial
	var radio_snapshot := Game.printed_card.duplicate(true)
	await _frames()
	_check(_main.card_drag.cards.size() == 2 and Game.get_data_card(field_serial).snapshot == field_snapshot, "both printed snapshots have their own authored 3D card")
	var printed: Node3D = _main.card_drag.cards[radio_serial]
	var tray: Node3D = _main.tower.card_output_anchor
	_check(tray.to_local(printed.global_position).distance_to(Vector3(0, 0.006, 0)) < 0.0001, "a card on the clipboard never raises the new printer output stack")
	await _drag_card_to(_surface_point("handboard", Vector2(0.5, 0.75)), radio_serial)
	_check(str(Game.get_data_card(field_serial).mount) == "handboard" and str(Game.get_data_card(radio_serial).mount) == "handboard", "field and radio cards coexist at separate clipboard positions")
	ReviewPose.at_station(_main, "transmit")
	await _frames()
	await _raise_board()
	await _drag_card_to(_radio_point(Vector2(0.25, 0.25)), field_serial)
	var board: WorldSurface = _main.surfaces.handboard
	var board_card: Node3D = _main.card_drag.cards[radio_serial]
	_check(is_equal_approx(board.to_local(board_card.global_position).z, CardDrag.FACE_GAP), "a card on the radio never lifts the lone clipboard card away from its paper")
	await _drag_card_to(_radio_point(Vector2(0.65, 0.55)), radio_serial)
	_check(str(Game.get_data_card(field_serial).mount) == "radio" and str(Game.get_data_card(radio_serial).mount) == "radio", "each coexisting card can be moved independently onto the radio")
	await _click(_main.player.camera.unproject_position(_main.card_drag.card_position(field_serial)), MOUSE_BUTTON_RIGHT)
	_check(not Game.has_data_card(field_serial) and Game.has_data_card(radio_serial) and _main.card_drag.cards.size() == 1, "right-click deletes the indicated older card rather than the most recently active card")
	_check(Game.get_data_card(radio_serial).snapshot == radio_snapshot, "moving or deleting the field card never rewrites the radio reference")
	await _drag_card_to(_surface_point("handboard", Vector2(0.5, 0.65)), radio_serial)
	_check(str(Game.get_data_card(radio_serial).mount) == "handboard", "the surviving radio reference remains draggable after individual deletion")
	ReviewPose.at_station(_main,"map")
	await _frames()
	await _raise_board()
	await _drag_card_to(_surface_point("map",Vector2(.55,.55)),radio_serial)
	_check(str(Game.get_data_card(radio_serial).mount) == "map", "a reference drops freely onto the geographic grid")
	var map: MapView = _main.views.map
	var count := map.lines.size()
	await _click(_main.player.camera.unproject_position(_main.card_drag.card_position(radio_serial)),MOUSE_BUTTON_LEFT)
	_check(map.lines.size() == count and not map.is_dragging(), "the mounted card intercepts pencil input on the grid below it")
	_main.workshop.set_tilt(55)
	ReviewPose.at_station(_main,"map")
	await _frames()
	await _click(_main.player.camera.unproject_position(_main.card_drag.card_position(radio_serial)),MOUSE_BUTTON_RIGHT)
	_check(not Game.has_data_card(radio_serial) and map.lines.size() == count, "right-click erases the indicated card on a tilted chart without erasing or drawing on its grid")


func _authored_card_size(card: Node3D) -> Vector2:
	var bounds := AABB()
	var meshes: Array[Node] = card.find_children("*", "MeshInstance3D", true, false)
	for node: Node in meshes:
		var mesh := node as MeshInstance3D
		var local := ImportedAssets.relative_transform(mesh, card) * mesh.get_aabb()
		bounds = bounds.merge(local)
	var scaled := bounds.size * card.global_basis.get_scale().abs()
	var sides := [scaled.x, scaled.y, scaled.z]
	sides.sort()
	return Vector2(sides[2], sides[1])


func _check_paper_fit(id: String, model: Node3D) -> void:
	var surface: WorldSurface = _main.surfaces[id]
	_check(str(Game.get_data_card().mount) == id, "card is mounted on the intended paper before checking edge fit: " + id)
	var size := _authored_card_size(model)
	var centre := surface.to_local(model.global_position)
	var remaining := (surface.physical_size - size) * 0.5
	_check(remaining.x > 0 and remaining.y > 0 and absf(centre.x) <= remaining.x + 0.003 and absf(centre.y) <= remaining.y + 0.003, "the whole enlarged card fits its receiving paper: " + id)
	var guard: Rect2 = _main.views[id].reference_card_rect()
	var guarded_size := guard.size / Vector2(surface.viewport.size) * surface.physical_size
	_check(guarded_size.distance_to(size) < 0.006, "paper input guard matches the actual imported card dimensions: " + id)


func _surface_point(id: String, uv: Vector2) -> Vector2:
	var surface: WorldSurface = _main.surfaces[id]
	return surface.viewport_point_on_screen(_main.player.camera, uv * Vector2(surface.viewport.size))


func _raise_board() -> void:
	if not _main.player.handboard_raised:
		var event := InputEventKey.new()
		event.physical_keycode = KEY_TAB
		event.keycode = KEY_TAB
		event.pressed = true
		Input.parse_input_event(event)
		var release := event.duplicate() as InputEventKey
		release.pressed = false
		Input.parse_input_event(release)
		await _frames()
	_check(_main.player.handboard_raised, "Tab raises the physical clipboard for reachable card transfer")


func _radio_point(uv: Vector2) -> Vector2:
	var model: Node3D = _main.tower.radio_model
	var mount := model.find_child("ReferenceCardMount", true, false) as Node3D
	var front := model.global_transform.affine_inverse() * mount.global_position
	var rect := CardDrag.RADIO_RECT
	var position := Vector3(rect.position.x + uv.x * rect.size.x, rect.end.y - uv.y * rect.size.y, front.z)
	return _main.player.camera.unproject_position(model.to_global(position))


func _drag_card_to(target: Vector2, serial: int = -1, grab: Vector2 = Vector2.ZERO) -> void:
	serial = Game.active_card_serial if serial < 0 else serial
	var source: Node3D = _main.card_drag.cards[serial]
	var from: Vector2 = _main.player.camera.unproject_position(source.to_global(Vector3(grab.x, grab.y, 0.001)))
	_check(get_viewport().get_visible_rect().has_point(from) and get_viewport().get_visible_rect().has_point(target), "card and drop target are both visible to the operator: %s %s → %s" % [str(Game.get_data_card(serial).mount), str(from), str(target)])
	var original: Vector3 = _main.card_drag.card_position(serial)
	_move(from)
	_button(from, MOUSE_BUTTON_LEFT, true)
	await _frames()
	_check(Game.card_carried, "pressing the actual card picks it up for a captured drag")
	_move(from.lerp(target, 0.5), MOUSE_BUTTON_MASK_LEFT)
	await _frames()
	var model := _main.card_drag.cards.get(serial) as Node3D
	_check(model != null and model.is_visible_in_tree() and _main.card_drag.card_position(serial).distance_to(original) > 0.01, "authored card follows the held pointer instead of a flat proxy")
	if model != null:
		var held_point: Vector2 = _main.player.camera.unproject_position(model.to_global(Vector3(grab.x, grab.y, 0.001)))
		_check(held_point.distance_to(from.lerp(target, 0.5)) < 4.0, "the grabbed point remains under the pointer while the enlarged card moves")
		var held_depth: float = -_main.player.camera.to_local(model.global_position).z
		var board: WorldSurface = _main.surfaces.handboard
		var nearest_paper := INF
		for corner: Vector2 in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]:
			var edge := board.to_global(Vector3(corner.x * board.physical_size.x * 0.5, corner.y * board.physical_size.y * 0.5, 0))
			nearest_paper = minf(nearest_paper, -_main.player.camera.to_local(edge).z)
		_check(held_depth + 0.005 < nearest_paper, "a dragged map or radio reference stays in front of the clipboard's nearest paper edge")
	_move(target, MOUSE_BUTTON_MASK_LEFT)
	await _frames()
	_button(target, MOUSE_BUTTON_LEFT, false)
	await _frames()


func _click(point: Vector2, button: int = MOUSE_BUTTON_LEFT) -> void:
	_move(point)
	_button(point, button, true)
	_button(point, button, false)
	await _frames()


func _move(point: Vector2, mask: int = 0) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	event.relative = point - _pointer
	event.button_mask = mask
	_pointer = point
	Input.parse_input_event(event)


func _button(point: Vector2, index: int, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = index
	event.pressed = pressed
	event.button_mask = (MOUSE_BUTTON_MASK_LEFT if index == MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_RIGHT) if pressed else 0
	Input.parse_input_event(event)
