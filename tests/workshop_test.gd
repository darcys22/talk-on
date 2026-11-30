extends Node
## Real world pointer drags operate the articulated board and printer selector.

var _main: Node
var _failures: PackedStringArray = []
var _pointer := Vector2.ZERO


func _check(condition: bool, message: String) -> void:
	if not condition: _failures.append(message)


func _frames(count: int = 3) -> void:
	for frame in count:
		Game.paused = true
		if _main != null: _main.player.active = false
		await get_tree().process_frame


func _ready() -> void:
	var accumulated := Input.use_accumulated_input
	var muted := Sound.is_muted()
	Input.use_accumulated_input = false
	Sound.set_muted(true, false)
	var display := Vector2i(960,600) if "--small" in OS.get_cmdline_user_args() else Vector2i(1440,900)
	get_window().size = display
	get_window().content_scale_size = display
	await _run()
	Input.use_accumulated_input = accumulated
	Sound.set_muted(muted, false)
	await Sound.shutdown()
	if _failures.is_empty():
		print("WORKSHOP TEST PASSED")
		get_tree().quit(0)
	else:
		for message in _failures: printerr("FAILED: " + message)
		get_tree().quit(1)


func _run() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	_main.voice_persistent = false
	add_child(_main)
	await _frames()
	TestSession.start(0, _main)
	await _frames()
	var workshop: WorkshopControls = _main.workshop
	_check(workshop.binding_errors.is_empty(), "all authored hinge, clamp and printer mechanisms bind: " + str(workshop.binding_errors))
	if not workshop.binding_errors.is_empty(): return
	var map: MapView = _main.views.map
	var surface: WorldSurface = _main.surfaces.map
	var table: Node3D = _main.tower.map_table_model
	_check_grid_labels(map)
	_check(surface.physical_size.x >= 5.0 and surface.physical_size.y >= 2.15, "the expanded plotting paper is a larger physical work surface, not a camera zoom")
	for angle: float in [WorkshopControls.MIN_TILT, WorkshopControls.DEFAULT_TILT, WorkshopControls.MAX_TILT]:
		workshop.set_tilt(angle)
		var bounds := _world_bounds(table)
		var footprint := Rect2(Vector2(bounds.position.x,bounds.position.z),Vector2(bounds.size.x,bounds.size.z))
		_check(Tower.TABLE_FOOTPRINT.encloses(footprint), "tripod exclusion encloses the imported table at tilt %d" % angle)
		_check(bounds.position.x > -5.7 and bounds.position.z > -3.9 and bounds.end.y < Tower.ROOF_UNDERSIDE_Y - .4,
			"the larger authored table clears the room walls and ceiling at tilt %d" % angle)
		_check(bounds.end.z + .09 < Tower.CARD_PRINTER_FOOTPRINT.position.y and bounds.end.x < -2.8,
			"the enlarged table preserves printer clearance and the central aisle at tilt %d" % angle)
	workshop.set_tilt(WorkshopControls.DEFAULT_TILT)
	var base_pose := table.global_transform
	var paper_pose := surface.global_transform
	Game.note_plot(Vector2.ZERO, Vector2(510, 1020))
	var notes := Game.recorded_entries.duplicate(true)
	var spoken_drafts := Game.radio.drafts.duplicate(true)
	_check(Game.print_reference_card() and Game.take_data_card() and Game.attach_data_card("map", Vector2(0.3, 0.7)), "the plotting paper holds a physical printed reference before adjustment")
	await _frames()
	var reference: Node3D = _main.card_drag.card
	var reference_pose := reference.global_transform
	var reference_local := surface.to_local(reference.global_position)
	var snapshot := Game.printed_card.duplicate(true)
	_aim_control("TiltLeft", table.to_global(Vector3(-2.75,0,2.20)))
	await _frames()
	var observer: Transform3D = _main.player.transform
	var eye: Transform3D = _main.player.camera.transform
	var left_wheel: Node3D = workshop.controls.TiltLeft.pivot
	var left_pose := left_wheel.transform
	await _drag("TiltLeft", Vector2(0, -80))
	_check(absf(workshop.tilt_degrees - 50.0) < 0.05, "pulling the actual clamp upward raises the plotting deck")
	_check(not left_wheel.transform.is_equal_approx(left_pose), "the imported clamp wheel turns while the deck moves")
	_check(not surface.global_transform.is_equal_approx(paper_pose) and table.global_transform.is_equal_approx(base_pose), "paper follows the hinge while the table base remains upright")
	_check(not reference.global_transform.is_equal_approx(reference_pose) and surface.to_local(reference.global_position).distance_to(reference_local) < 0.001, "the pinned physical card moves with the tilted paper without sliding")
	_check(Game.printed_card == snapshot, "tilting the board never rewrites the printed reference")
	_check(_main.player.transform.is_equal_approx(observer) and _main.player.camera.transform.is_equal_approx(eye), "adjusting the board never moves the observer or camera")
	_check(Game.recorded_entries == notes and Game.radio.drafts == spoken_drafts, "changing board angle preserves observations and spoken instructions and tuning")
	await _drag("TiltLeft", Vector2(0, -200))
	_check(is_equal_approx(workshop.tilt_degrees, WorkshopControls.MAX_TILT), "the upper physical angle stop limits a large upward pull")
	_aim_control("TiltRight", table.to_global(Vector3(2.75,0,2.20)))
	await _frames()
	await _drag("TiltRight", Vector2(0, 400))
	_check(is_equal_approx(workshop.tilt_degrees, WorkshopControls.MIN_TILT), "the other actual clamp lowers the same deck to its lower stop")
	var point := _point("TiltRight")
	_button(point, true)
	await _frames()
	_move(Vector2(80, 870), MOUSE_BUTTON_MASK_LEFT)
	_button(Vector2(80, 870), false)
	await _frames()
	_check(not workshop.is_dragging() and _main._drag_mechanism == null and not _main.player.map_raised, "releasing over a toolbar ends the clamp drag without activating the toolbar")
	workshop.set_tilt(38.0)
	ReviewPose.at_station(_main,"printer")
	await _frames()
	var printer: Node3D = workshop.controls.CardKind.pivot
	var printer_pose := printer.transform
	await _click("CardKind")
	_check(Game.reference_card_kind == "radio" and not printer.transform.is_equal_approx(printer_pose), "the physical printer selector switches to radio-reference printing")
	await _click("CardKind")
	_check(Game.reference_card_kind == "field", "the same selector restores field-data printing")
	var bank_states: Dictionary = Game.radio.presets.duplicate(true)
	var active_radio: String = Game.radio.program_memory
	_aim_radio_note("NoteR2", Vector3(0.75, Tower.FLOOR_Y, 2.8))
	await _frames()
	await _radio_note("NoteR2")
	_check(Game.recorded_entries.back().kind == "radio_memory_R2", "clicking the R2 memory label on the programming face writes its saved-memory observation")
	_aim_radio_note("NoteR4", Vector3(0.75, Tower.FLOOR_Y, 2.8))
	await _frames()
	await _radio_note("NoteR4")
	_check(Game.recorded_entries.back().kind == "radio_memory_R4", "another side label records a specific preset")
	_check(Game.radio.program_memory == active_radio and Game.radio.presets == bank_states, "reading either preset label never selects, tunes or modifies a radio")
	TestSession.start(0, _main)
	await _frames()
	_check(is_equal_approx(workshop.tilt_degrees, WorkshopControls.DEFAULT_TILT), "a new mission restores the default drafting angle")


func _aim_control(id: String, at: Vector3) -> void:
	var marker: Node3D = _main.workshop.controls[id].hit
	_main.player.focus_at(at, marker.global_position)


func _world_bounds(model: Node3D) -> AABB:
	var result := AABB()
	var first := true
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var bounds: AABB = mesh.global_transform * mesh.get_aabb()
		result = bounds if first else result.merge(bounds)
		first = false
	return result


func _check_grid_labels(map: MapView) -> void:
	var original := map.chart_bounds
	for extent: Vector2 in [original.size,Vector2(9990,4500),Vector2(9990,9990)]:
		map.chart_bounds = Rect2(Game.grid_origin,extent)
		var labels := map._plot_grid_labels()
		var east_count := 0
		var north_count := 0
		for index in labels.size():
			var label: Dictionary = labels[index]
			var ink: Rect2 = label.ink
			if str(label.axis) == "east":
				east_count += 1
				var grid_x := map._to_map(Vector2(float(label.coordinate),map.chart_bounds.position.y)).x
				_check(absf(ink.get_center().x-grid_x) < .001,"an easting label stays centred on its actual grid line in dense bounds")
			else:
				north_count += 1
				var grid_y := map._to_map(Vector2(map.chart_bounds.position.x,float(label.coordinate))).y
				_check(absf(float(label.at.y)+6-grid_y) < .001,"a northing label stays beside its actual grid line in dense bounds")
			for previous in index:
				_check(not ink.intersects(labels[previous].ink),"large grid labels never overlap each other or the axis corner")
		_check(east_count >= 3 and north_count >= 3,"both grid axes retain readable, correctly associated figures across wide and tall sectors")
	map.chart_bounds = original


func _aim_radio_note(id: String, at: Vector3) -> void:
	var marker: Node3D = _main.mechanical_radio.controls[id].hit
	_main.player.focus_at(at, marker.global_position)


func _point(id: String) -> Vector2:
	var marker: Node3D = _main.workshop.controls[id].hit
	var point: Vector2 = _main.player.camera.unproject_position(marker.global_position)
	_check(str(_main.interactable_at(point).get("id", "")) == id, "actual player ray reaches workshop control " + id)
	return point


func _drag(id: String, delta: Vector2) -> void:
	var from := _point(id)
	_move(from)
	_button(from, true)
	await _frames()
	_move(from + delta, MOUSE_BUTTON_MASK_LEFT)
	await _frames()
	_button(from + delta, false)
	await _frames()


func _click(id: String) -> void:
	var point := _point(id)
	_move(point)
	_button(point, true)
	_button(point, false)
	await _frames()


func _radio_note(id: String) -> void:
	var marker: Node3D = _main.mechanical_radio.controls[id].hit
	var point: Vector2 = _main.player.camera.unproject_position(marker.global_position)
	_check(str(_main.interactable_at(point).get("id", "")) == id, "actual player ray reaches preset label " + id)
	_move(point)
	_button(point, true)
	_button(point, false)
	await _frames()


func _move(point: Vector2, mask: int = 0) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	event.relative = point - _pointer
	event.button_mask = mask
	_pointer = point
	Input.parse_input_event(event)


func _button(point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(event)
