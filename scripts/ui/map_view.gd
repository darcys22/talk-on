class_name MapView
extends StationView
## Live paper surface: two clicks draw a measured line between any two points.

const E_MIN := -1600.0
const E_MAX := 1600.0
const N_MIN := -150.0
const N_MAX := 2500.0
const PANEL := Vector2(1240, 900)
const MAP_AREA := Rect2(388, 148, 800, 604)
const MAP_BOUNDS := Rect2(E_MIN, N_MIN, E_MAX - E_MIN, N_MAX - N_MIN)
const CARD_RECT := Rect2(34, 348, 308, 348)

## Set before adding to the tree for a held geographic reference with no tools.
var reference_only := false
var lines: Array[Dictionary] = []
var selected_line := -1
var bearing := 0.0 # Compatibility for external scene tools.
var range_m := 1000.0
var plot_button: Button
var card_button: Button
var new_line_button: Button
var cancel_button: Button
var _drawing := false
var _force_new := false
var _start := Vector2.ZERO
var _hover := Vector2.ZERO
var _next_id := 1
var _message := "Click a start point, then an end point."


func _ready() -> void:
	super._ready()
	mouse_filter = Control.MOUSE_FILTER_IGNORE if reference_only else Control.MOUSE_FILTER_STOP
	Game.mission_started.connect(func(_index: int) -> void: clear_lines())


func _build() -> void:
	design_size = PANEL
	if reference_only:
		return
	plot_button = make_button("RECORD GRID", Rect2(390, 796, 240, 54), _commit, Color("66583b"))
	plot_button.name = "PlotButton"
	plot_button.add_theme_font_size_override("font_size", 24)
	plot_button.tooltip_text = "Write the selected line's bearing, distance and endpoint grid onto the handboard."
	card_button = make_button("PIN REFERENCE CARD", Rect2(34, 714, 308, 52), _move_card, Color("594d35"), true)
	card_button.name = "MapCardButton"
	card_button.add_theme_font_size_override("font_size", 22)
	new_line_button = make_button("NEW LINE", Rect2(646, 796, 220, 54), _begin_new_line, STEEL)
	new_line_button.name = "NewLineButton"
	new_line_button.add_theme_font_size_override("font_size", 24)
	cancel_button = make_button("CANCEL LINE", Rect2(882, 796, 220, 54), _cancel_line, STEEL)
	cancel_button.name = "CancelLineButton"
	cancel_button.add_theme_font_size_override("font_size", 24)
	make_text("Click a line to write it.\nRight-click a line to erase.", Rect2(34, 800, 308, 66), 17, INK)


func _layout() -> void:
	if frame == null:
		return
	var factor := minf(size.x / design_size.x, size.y / design_size.y)
	frame.size = design_size
	frame.scale = Vector2.ONE * factor
	frame.position = (size - design_size * factor) * 0.5
	queue_redraw()


func opened() -> void:
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if reference_only:
		return
	if event is InputEventMouse:
		var surface_event: InputEventMouse = event.duplicate()
		surface_event.position = get_global_transform_with_canvas() * event.position
		handle_mouse(surface_event)
		accept_event()


func handle_mouse(event: InputEvent) -> void:
	if reference_only:
		return
	if event is InputEventMouseMotion:
		_hover = _snap_point(_from_map(panel_point(event.position)))
	elif event is InputEventMouseButton and event.pressed:
		var point := panel_point(event.position)
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if _drawing or _force_new:
				_cancel_line()
			else:
				var hit := _hit_line(point)
				if hit >= 0:
					lines.remove_at(hit)
					if hit < selected_line:
						selected_line -= 1
					elif hit == selected_line:
						selected_line = lines.size() - 1
					_message = "Line erased. Recorded notes stay on the handboard."
					_paper_sound()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if CARD_RECT.has_point(point) and Game.card_mount == "map":
				_move_card()
			elif _chart_rect().grow(8).has_point(point):
				_chart_click(point)
	queue_redraw()


func _chart_click(point: Vector2) -> void:
	if reference_only:
		return
	var en := _snap_point(_from_map(point))
	if _drawing:
		if en.distance_to(_start) < 10.0:
			_message = "Choose an end point farther from the start."
			return
		lines.append({"id": _next_id, "start": _start, "end": en})
		_next_id += 1
		selected_line = lines.size() - 1
		_drawing = false
		_force_new = false
		_sync_measurement()
		_message = "Line drawn. Click it to write, or RECORD GRID."
		_paper_sound()
		return
	var hit := -1 if _force_new else _hit_line(point)
	if hit >= 0:
		selected_line = hit
		_record_selected()
	else:
		_start = en
		_hover = en
		_drawing = true
		_message = "Start marked. Click the end point. Right-click cancels."


func _begin_new_line() -> void:
	if reference_only:
		return
	_drawing = false
	_force_new = true
	_message = "New line: click its start, then its end."


func _cancel_line() -> void:
	_drawing = false
	_force_new = false
	_message = "Line cancelled. Click a start point to draw another."


func clear_lines() -> void:
	lines.clear()
	selected_line = -1
	_next_id = 1
	_cancel_line()


func _record_selected() -> void:
	if reference_only:
		return
	if selected_line < 0 or selected_line >= lines.size():
		return
	var line: Dictionary = lines[selected_line]
	Game.note_plot(line.start, line.end)
	_sync_measurement()
	_message = "Bearing, distance and grid written on the handboard."
	_paper_sound()


func _commit() -> void:
	_record_selected()


func _move_card() -> void:
	if reference_only:
		return
	if Game.card_mount == "map":
		Game.take_data_card()
	elif Game.card_carried:
		Game.attach_data_card("map")
	_paper_sound()


func _paper_sound() -> void:
	var sound := get_node_or_null("/root/Sound")
	if sound != null:
		sound.paper()


func _sync_measurement() -> void:
	if selected_line < 0 or selected_line >= lines.size():
		return
	var delta: Vector2 = lines[selected_line].end - lines[selected_line].start
	bearing = fposmod(rad_to_deg(atan2(delta.x, delta.y)), 360.0)
	range_m = delta.length()


func _plot() -> Vector2:
	if selected_line >= 0 and selected_line < lines.size():
		return lines[selected_line].end
	return Game.en_from_polar(bearing, range_m)


func _process(_delta: float) -> void:
	if not visible:
		return
	if reference_only:
		queue_redraw()
		return
	plot_button.disabled = selected_line < 0 or _drawing or _force_new
	cancel_button.visible = _drawing or _force_new
	card_button.disabled = Game.card_mount != "map" and not Game.card_carried
	card_button.text = "TAKE REFERENCE CARD" if Game.card_mount == "map" else "PIN CARRIED CARD HERE"
	queue_redraw()


func _map_scale() -> float:
	var area := _map_area()
	return minf(area.size.x / MAP_BOUNDS.size.x, area.size.y / MAP_BOUNDS.size.y)


func _map_area() -> Rect2:
	return Rect2(80, 132, 1080, 680) if reference_only else MAP_AREA


func _map_origin() -> Vector2:
	var area := _map_area()
	return area.position + (area.size - MAP_BOUNDS.size * _map_scale()) * 0.5


func _chart_rect() -> Rect2:
	return Rect2(_map_origin(), MAP_BOUNDS.size * _map_scale())


func _to_map(en: Vector2) -> Vector2:
	return _map_origin() + Vector2(en.x - E_MIN, N_MAX - en.y) * _map_scale()


func _from_map(point: Vector2) -> Vector2:
	var value := (point - _map_origin()) / _map_scale()
	return Vector2(clampf(value.x + E_MIN, E_MIN, E_MAX), clampf(N_MAX - value.y, N_MIN, N_MAX))


func _snap_point(en: Vector2) -> Vector2:
	if _to_map(en).distance_to(_to_map(Vector2.ZERO)) <= 14:
		return Vector2.ZERO
	for landmark: Dictionary in Game.landmarks:
		var at := Vector2(float(landmark.x), float(landmark.n))
		if _to_map(en).distance_to(_to_map(at)) <= 10:
			return at
	return en.snapped(Vector2(10, 10))


func point_for_en(en: Vector2) -> Vector2:
	return viewport_point(_to_map(en))


func _hit_line(point: Vector2) -> int:
	for index in range(lines.size() - 1, -1, -1):
		var a := _to_map(lines[index].start)
		var b := _to_map(lines[index].end)
		if point.distance_to(a) <= 13 or point.distance_to(b) <= 18:
			return index
		if point.distance_to(Geometry2D.get_closest_point_to_segment(point, a, b)) <= 8:
			return index
	return -1


func _draw() -> void:
	if frame == null:
		return
	begin_panel(false)
	paper(Rect2(Vector2.ZERO, PANEL))
	if reference_only:
		legend("RIVER SECTOR", Vector2(80, 65), 40, INK)
		legend("100 METRE GRID", Vector2(80, 104), 26, INK)
		_draw_map_grid()
		_draw_landmarks()
		return
	legend("RIVER SECTOR / FIELD PLOTTING MAP", Vector2(34, 53), 36, INK)
	legend("CLICK START, CLICK END  /  SELECT A LINE TO WRITE ITS READING", Vector2(36, 90), 22, INK)
	draw_line(Vector2(34, 108), Vector2(1200, 108), INK, 2)
	_draw_map_grid()
	_draw_landmarks()
	_draw_lines()
	_draw_selected()
	_draw_card()
	legend("EACH SMALL SQUARE = 100 METRES", Vector2(390, 132), 18, INK)
	legend(_message, Vector2(390, 884), 18, RED, 808)


func _draw_map_grid() -> void:
	var chart := _chart_rect()
	var grid_font := 32 if reference_only else 24
	draw_rect(chart, Color(0.95, 0.92, 0.78, 0.22))
	draw_rect(chart, INK, false, 1.5)
	for e in range(-1500, 1501, 100):
		var major := e % 500 == 0
		draw_line(_to_map(Vector2(e, N_MIN)), _to_map(Vector2(e, N_MAX)), Color(0.23, 0.25, 0.18, 0.42 if major else 0.15), 1.8 if major else 0.9)
		if major:
			centered("%03d" % int((e - Game.GRID_ORIGIN.x) / 10), _to_map(Vector2(e, N_MIN)) + Vector2(-34 if reference_only else -25, 37 if reference_only else 29), 68 if reference_only else 50, grid_font, INK)
	for n in range(0, 2501, 100):
		var major := n % 500 == 0
		draw_line(_to_map(Vector2(E_MIN, n)), _to_map(Vector2(E_MAX, n)), Color(0.23, 0.25, 0.18, 0.42 if major else 0.15), 1.8 if major else 0.9)
		if major:
			legend("%03d" % int((n - Game.GRID_ORIGIN.y) / 10), _to_map(Vector2(E_MIN, n)) + Vector2(7, -6), grid_font, INK)
	for index in 5:
		var contour := PackedVector2Array()
		for point in 26:
			contour.append(_to_map(Vector2(-1500 + point * 120, 2130 + index * 52 + sin(point * 0.58 + index * 0.7) * 72)))
		draw_polyline(contour, Color(0.34, 0.33, 0.22, 0.25), 1, true)
	var river_n := float(Game.valley.get("river_n", 1200))
	draw_line(_to_map(Vector2(E_MIN, river_n)), _to_map(Vector2(E_MAX, river_n)), Color("6d8e94"), 8)
	draw_line(_to_map(Vector2(E_MIN, river_n)), _to_map(Vector2(E_MAX, river_n)), Color("a0b2ae"), 3)
	for road: Dictionary in Game.valley.get("roads", []):
		draw_line(_to_map(Vector2(float(road.from[0]), float(road.from[1]))), _to_map(Vector2(float(road.to[0]), float(road.to[1]))), Color("96794e"), 5)


func _draw_landmarks() -> void:
	var landmark_font := 30 if reference_only else 22
	for landmark: Dictionary in Game.landmarks:
		var point := _to_map(Vector2(float(landmark.x), float(landmark.n)))
		draw_rect(Rect2(point - Vector2(4, 4), Vector2(8, 8)), INK)
		legend(str(landmark.name), point + Vector2(9, -7), landmark_font, INK)
	var tower := _to_map(Vector2.ZERO)
	draw_circle(tower, 7, RED)
	legend("TOWER 09", tower + Vector2(12, 32 if reference_only else 25), 32 if reference_only else 24, RED)
	var north := Vector2(1120, 94) if reference_only else Vector2(1151, 137)
	legend("N", north - Vector2(41, 0), 32 if reference_only else 24, INK)
	draw_line(north + Vector2(0, 4), north - Vector2(0, 18), INK, 2)
	draw_colored_polygon(PackedVector2Array([north - Vector2(0, 25), north + Vector2(-6, -13), north + Vector2(6, -13)]), INK)


func _draw_lines() -> void:
	for index in lines.size():
		var line: Dictionary = lines[index]
		_draw_measurement(line.start, line.end, index == selected_line, int(line.id))
	if _drawing:
		_draw_measurement(_start, _hover, true, 0)


func _draw_measurement(start: Vector2, end: Vector2, selected: bool, line_id: int) -> void:
	var a := _to_map(start)
	var b := _to_map(end)
	var color := RED if selected else Color("494f48")
	draw_line(a + Vector2(2, 3), b + Vector2(2, 3), Color(0, 0, 0, 0.18), 5)
	draw_line(a, b, color, 3.5 if selected else 2)
	draw_circle(a, 5, color)
	draw_circle(b, 8 if selected else 6, color)
	draw_circle(b, 3, PAPER)
	var difference := end - start
	var degrees := fposmod(rad_to_deg(atan2(difference.x, difference.y)), 360.0)
	var text := "%05.1f° / %d m" % [degrees, int(round(difference.length()))]
	var dimensions := mono_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 26)
	var label_at := (a + b) * 0.5 + Vector2(12, -12)
	label_at.x = clampf(label_at.x, _chart_rect().position.x + 4, _chart_rect().end.x - dimensions.x - 7)
	label_at.y = clampf(label_at.y, _chart_rect().position.y + 25, _chart_rect().end.y - 7)
	draw_rect(Rect2(label_at + Vector2(-4, -30), dimensions + Vector2(8, 8)), Color(0.87, 0.82, 0.65, 0.93))
	legend(text, label_at, 26, color)
	if line_id > 0:
		legend(str(line_id), b + Vector2(11, 17), 18, color)


func _draw_selected() -> void:
	legend("SELECTED MEASUREMENT", Vector2(34, 145), 18, INK)
	if selected_line < 0 or selected_line >= lines.size():
		legend("No line selected", Vector2(34, 190), 24, RED)
		legend("Draw between any two", Vector2(34, 232), 18, INK)
		legend("points on the chart.", Vector2(34, 260), 18, INK)
		return
	_sync_measurement()
	legend("LINE %02d" % int(lines[selected_line].id), Vector2(34, 181), 22, INK)
	legend("%05.1f°" % bearing, Vector2(34, 228), 34, RED)
	legend("%d METRES" % int(round(range_m)), Vector2(34, 269), 28, RED)
	legend("GRID " + Game.grid_of(_plot()), Vector2(34, 310), 23, INK)


func _draw_card() -> void:
	if Game.card_mount != "map" or Game.printed_card.is_empty():
		draw_rect(CARD_RECT, Color(0.25, 0.23, 0.16, 0.12))
		draw_rect(CARD_RECT, Color(0.35, 0.31, 0.21, 0.35), false, 1)
		legend("REFERENCE CARD", CARD_RECT.position + Vector2(17, 38), 23, INK)
		legend("Pin a carried data card", CARD_RECT.position + Vector2(17, 94), 18, INK)
		legend("here while you plot.", CARD_RECT.position + Vector2(17, 123), 18, INK)
		legend("Cards are optional.", CARD_RECT.position + Vector2(17, 227), 18, INK)
		legend("Your handboard stays", CARD_RECT.position + Vector2(17, 266), 18, INK)
		legend("beside the map.", CARD_RECT.position + Vector2(17, 295), 18, INK)
		return
	paper(CARD_RECT)
	draw_rect(Rect2(CARD_RECT.position + Vector2(103, -9), Vector2(98, 23)), STEEL)
	var card: Dictionary = Game.printed_card
	legend("FIELD DATA / %03d" % int(card.get("serial", 0)), CARD_RECT.position + Vector2(18, 43), 22, INK)
	legend("BEARING  %05.1f°" % float(card.get("bearing", 0)), CARD_RECT.position + Vector2(18, 100), 22, INK)
	legend("RANGE    %d m" % int(card.get("range", 0)), CARD_RECT.position + Vector2(18, 143), 22, INK)
	legend("GRID " + str(card.get("grid", "--")), CARD_RECT.position + Vector2(18, 192), 25, RED)
	legend("AIR %.3f" % float(card.get("frequency", 0)), CARD_RECT.position + Vector2(18, 239), 24, INK)
	legend("%s / %s" % [card.get("set_id", ""), card.get("mode", "")], CARD_RECT.position + Vector2(18, 276), 20, INK)
	legend("CLICK CARD TO TAKE", CARD_RECT.position + Vector2(18, 324), 18, RED)
