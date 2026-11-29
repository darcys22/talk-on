class_name MapView
extends StationView
## Paper plotting: construct a bearing ray and range circle, then mark their fix.
## The two-point measuring pencil remains available for free measurements.

const E_MIN := -1600.0
const E_MAX := 1600.0
const N_MIN := -150.0
const N_MAX := 2500.0
const PANEL := Vector2(1240, 900)
const MAP_AREA := Rect2(388, 148, 800, 604)
const MAP_BOUNDS := Rect2(E_MIN, N_MIN, E_MAX - E_MIN, N_MAX - N_MIN)
const CARD_RECT := Rect2(34, 644, 308, 118)
const BEARING_INK := Color("3c5b72")
const DISTANCE_INK := Color("9a4936")
const SNAP_PIXELS := 12.0

## Set before adding to the tree for a held geographic reference with no tools.
var reference_only := false
var lines: Array[Dictionary] = []
var bearing_rays: Array[Dictionary] = []
var distance_circles: Array[Dictionary] = []
var marked_points: Array[Dictionary] = []
var tool := "measure"
var tool_buttons: Dictionary = {}
var bearing_input: SpinBox
var range_input: SpinBox
var selected_line := -1
var selected_ray := -1
var selected_circle := -1
var selected_point := -1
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
	var captions := {"bearing": "1  BEARING LINE", "distance": "2  DISTANCE CIRCLE", "mark": "3  MARK POINT", "measure": "4  MEASURE LINE"}
	var group := ButtonGroup.new()
	for index in captions.size():
		var id: String = captions.keys()[index]
		var button := make_button(captions[id], Rect2(34, 148 + index * 58, 308, 48), func() -> void: select_tool(id), INK)
		button.name = id.capitalize() + "ToolButton"
		button.toggle_mode = true
		button.button_group = group
		button.add_theme_font_size_override("font_size", 24)
		button.button_pressed = id == tool
		tool_buttons[id] = button
	bearing_input = _number_field("BearingInput", Rect2(34, 418, 148, 52), 0.0, 359.999, 0.001, 0.0)
	range_input = _number_field("RangeInput", Rect2(194, 418, 148, 52), 1.0, 9999.0, 1.0, 1000.0)
	bearing_input.value_changed.connect(_bearing_changed)
	range_input.value_changed.connect(_range_changed)
	plot_button = make_button("RECORD GRID", Rect2(390, 796, 240, 54), _commit, Color("66583b"))
	plot_button.name = "PlotButton"
	plot_button.add_theme_font_size_override("font_size", 24)
	plot_button.tooltip_text = "Write the marked point or measured endpoint on the handboard. Radio digits stay manual."
	card_button = make_button("PIN REFERENCE CARD", Rect2(34, 778, 308, 46), _move_card, Color("594d35"), true)
	card_button.name = "MapCardButton"
	card_button.add_theme_font_size_override("font_size", 22)
	new_line_button = make_button("NEW LINE", Rect2(646, 796, 220, 54), _begin_new_line, STEEL)
	new_line_button.name = "NewLineButton"
	new_line_button.add_theme_font_size_override("font_size", 24)
	cancel_button = make_button("CANCEL LINE", Rect2(882, 796, 220, 54), _cancel_line, STEEL)
	cancel_button.name = "CancelLineButton"
	cancel_button.add_theme_font_size_override("font_size", 24)
	make_text("Right-click a pencil mark\nto erase it.", Rect2(34, 841, 308, 46), 17, INK)


func _number_field(node_name: String, rect: Rect2, minimum: float, maximum: float, increment: float, initial: float) -> SpinBox:
	var field := SpinBox.new()
	field.name = node_name
	field.position = rect.position
	field.size = rect.size
	field.min_value = minimum
	field.max_value = maximum
	field.step = increment
	field.value = initial
	field.select_all_on_focus = true
	var edit := field.get_line_edit()
	edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	edit.add_theme_font_override("font", mono_font())
	edit.add_theme_font_size_override("font_size", 27)
	edit.add_theme_color_override("font_color", INK)
	edit.add_theme_color_override("caret_color", RED)
	var box := StyleBoxFlat.new()
	box.bg_color = Color("e1d5b1")
	box.border_color = Color("8a7d5f")
	box.border_width_bottom = 2
	box.content_margin_left = 5
	box.content_margin_right = 5
	edit.add_theme_stylebox_override("normal", box)
	var focus := box.duplicate() as StyleBoxFlat
	focus.border_color = RED
	focus.set_border_width_all(2)
	edit.add_theme_stylebox_override("focus", focus)
	frame.add_child(field)
	return field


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
		var point := panel_point(event.position)
		_hover = _mark_position(point) if tool == "mark" else _snap_point(_from_map(point))
	elif event is InputEventMouseButton and event.pressed:
		var point := panel_point(event.position)
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if _drawing or _force_new:
				_cancel_line()
			elif _chart_rect().has_point(point):
				_erase_at(point)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if CARD_RECT.has_point(point) and Game.card_mount == "map":
				_move_card()
			elif _chart_rect().has_point(point):
				_chart_click(point)
	queue_redraw()


func _chart_click(point: Vector2) -> void:
	if reference_only:
		return
	var en := _snap_point(_from_map(point))
	if tool == "bearing":
		var ray_hit := _hit_ray(point, true)
		_clear_selection()
		if ray_hit >= 0:
			selected_ray = ray_hit
			bearing_input.set_value_no_signal(float(bearing_rays[ray_hit].bearing))
		else:
			bearing_rays.append({"id": _next_id, "origin": en, "bearing": bearing_input.value})
			_next_id += 1
			selected_ray = bearing_rays.size() - 1
		_message = "Bearing line drawn. Choose DISTANCE CIRCLE and click its origin."
		_paper_sound()
		return
	if tool == "distance":
		var circle_hit := _hit_circle(point)
		_clear_selection()
		if circle_hit >= 0:
			selected_circle = circle_hit
			range_input.set_value_no_signal(float(distance_circles[circle_hit].radius))
		else:
			distance_circles.append({"id": _next_id, "origin": en, "radius": range_input.value})
			_next_id += 1
			selected_circle = distance_circles.size() - 1
		_message = "Distance circle drawn. Choose MARK POINT and click the crossing."
		_paper_sound()
		return
	if tool == "mark":
		var old_point := _hit_point(point)
		_clear_selection()
		if old_point >= 0:
			selected_point = old_point
		else:
			var fix := _intersection_near(point)
			var position: Vector2 = fix.get("point", en)
			var origin: Vector2 = fix.get("origin", Vector2.ZERO)
			if position.distance_to(origin) < 1.0:
				_message = "Place the point away from its origin."
				return
			marked_points.append({"id": _next_id, "origin": origin, "point": position, "snapped": not fix.is_empty()})
			_next_id += 1
			selected_point = marked_points.size() - 1
		_record_point()
		return
	if _drawing:
		if en.distance_to(_start) < 10.0:
			_message = "Choose an end point farther from the start."
			return
		lines.append({"id": _next_id, "start": _start, "end": en})
		_next_id += 1
		selected_line = lines.size() - 1
		selected_point = -1
		selected_circle = -1
		selected_ray = -1
		_drawing = false
		_force_new = false
		_sync_measurement()
		_message = "Line drawn. Click it to write, or RECORD GRID."
		_paper_sound()
		return
	var hit := -1 if _force_new else _hit_line(point)
	if hit >= 0:
		_clear_selection()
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
	select_tool("measure")
	_drawing = false
	_force_new = true
	_message = "New line: click its start, then its end."


func _cancel_line() -> void:
	_drawing = false
	_force_new = false
	_message = _tool_instruction()


func select_tool(next_tool: String) -> void:
	if reference_only or next_tool not in ["bearing", "distance", "mark", "measure"]:
		return
	tool = next_tool
	_drawing = false
	_force_new = false
	_clear_selection()
	if tool_buttons.has(tool):
		(tool_buttons[tool] as Button).set_pressed_no_signal(true)
	_message = _tool_instruction()
	queue_redraw()


func _tool_instruction() -> String:
	match tool:
		"bearing": return "Enter a bearing, then click its origin. Click a line to adjust it."
		"distance": return "Enter a distance, then click its centre. Click a circle to adjust it."
		"mark": return "Click the line/circle crossing. The pencil snaps to the intersection."
	return "Click a start point, then an end point. Click a line to write it."


func _clear_selection() -> void:
	selected_line = -1
	selected_ray = -1
	selected_circle = -1
	selected_point = -1


func _bearing_changed(value: float) -> void:
	if selected_ray >= 0 and selected_ray < bearing_rays.size():
		bearing_rays[selected_ray].bearing = value
		_message = "Bearing line adjusted. Mark its new intersection when ready."
	queue_redraw()


func _range_changed(value: float) -> void:
	if selected_circle >= 0 and selected_circle < distance_circles.size():
		distance_circles[selected_circle].radius = value
		_message = "Distance circle adjusted. Mark its new intersection when ready."
	queue_redraw()


func clear_lines() -> void:
	lines.clear()
	bearing_rays.clear()
	distance_circles.clear()
	marked_points.clear()
	_clear_selection()
	_next_id = 1
	if not reference_only:
		select_tool("measure")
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
	if selected_point >= 0:
		_record_point()
	else:
		_record_selected()


func _record_point() -> void:
	if reference_only or selected_point < 0 or selected_point >= marked_points.size():
		return
	var mark: Dictionary = marked_points[selected_point]
	Game.note_plot(mark.origin, mark.point)
	bearing = fposmod(rad_to_deg(atan2(mark.point.x - mark.origin.x, mark.point.y - mark.origin.y)), 360.0)
	range_m = mark.origin.distance_to(mark.point)
	_message = "GRID %s written on the handboard. Radio grid remains manual." % Game.grid_of(mark.point)
	_paper_sound()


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
	if selected_point >= 0 and selected_point < marked_points.size():
		return marked_points[selected_point].point
	if selected_line >= 0 and selected_line < lines.size():
		return lines[selected_line].end
	return Game.en_from_polar(bearing, range_m)


func _process(_delta: float) -> void:
	if not visible:
		return
	if reference_only:
		queue_redraw()
		return
	plot_button.disabled = (selected_line < 0 and selected_point < 0) or _drawing or _force_new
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


func _hit_ray(point: Vector2, exclude_origin: bool = false) -> int:
	for index in range(bearing_rays.size() - 1, -1, -1):
		var ray: Dictionary = bearing_rays[index]
		var a := _to_map(ray.origin)
		if exclude_origin and point.distance_to(a) < 18:
			continue
		var b := _to_map(_ray_end(ray))
		if point.distance_to(Geometry2D.get_closest_point_to_segment(point, a, b)) <= 8:
			return index
	return -1


func _hit_circle(point: Vector2) -> int:
	for index in range(distance_circles.size() - 1, -1, -1):
		var circle: Dictionary = distance_circles[index]
		var distance := point.distance_to(_to_map(circle.origin))
		if absf(distance - float(circle.radius) * _map_scale()) <= 8:
			return index
	return -1


func _hit_point(point: Vector2) -> int:
	for index in range(marked_points.size() - 1, -1, -1):
		if point.distance_to(_to_map(marked_points[index].point)) <= 14:
			return index
	return -1


func _erase_at(point: Vector2) -> void:
	var hit := _hit_point(point)
	if hit >= 0:
		marked_points.remove_at(hit)
	else:
		hit = _hit_circle(point)
		if hit >= 0:
			distance_circles.remove_at(hit)
		else:
			hit = _hit_ray(point)
			if hit >= 0:
				bearing_rays.remove_at(hit)
			else:
				hit = _hit_line(point)
				if hit < 0:
					return
				lines.remove_at(hit)
	_clear_selection()
	_message = "Pencil mark erased. Recorded readings stay on the handboard."
	_paper_sound()


func _ray_end(ray: Dictionary) -> Vector2:
	var origin: Vector2 = ray.origin
	var direction := Game.en_from_polar(float(ray.bearing), 1.0)
	var distance := INF
	if absf(direction.x) > 0.00001:
		distance = minf(distance, ((E_MAX if direction.x > 0 else E_MIN) - origin.x) / direction.x)
	if absf(direction.y) > 0.00001:
		distance = minf(distance, ((N_MAX if direction.y > 0 else N_MIN) - origin.y) / direction.y)
	return origin + direction * maxf(distance, 0.0)


func intersection_points() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for ray: Dictionary in bearing_rays:
		var direction := Game.en_from_polar(float(ray.bearing), 1.0)
		for circle: Dictionary in distance_circles:
			var offset: Vector2 = ray.origin - circle.origin
			var along := offset.dot(direction)
			var discriminant := along * along - offset.length_squared() + float(circle.radius) * float(circle.radius)
			if discriminant < -0.001:
				continue
			var root := sqrt(maxf(discriminant, 0.0))
			for distance: float in [-along - root, -along + root]:
				if distance < 0:
					continue
				var point: Vector2 = ray.origin + direction * distance
				if point.x < E_MIN or point.x > E_MAX or point.y < N_MIN or point.y > N_MAX:
					continue
				var duplicate := false
				for previous: Dictionary in result:
					if point.distance_squared_to(previous.point) < 0.01:
						duplicate = true
				if not duplicate:
					result.append({"point": point, "origin": ray.origin, "ray_id": ray.id, "circle_id": circle.id})
	return result


func _intersection_near(point: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := SNAP_PIXELS
	for candidate: Dictionary in intersection_points():
		var distance := point.distance_to(_to_map(candidate.point))
		if distance <= best_distance:
			best_distance = distance
			best = candidate
	return best


func _mark_position(point: Vector2) -> Vector2:
	var fix := _intersection_near(point)
	return fix.point if not fix.is_empty() else _snap_point(_from_map(point))


## Liang-Barsky clipping keeps every construction stroke on the printed chart.
func _clip_chart_segment(a: Vector2, b: Vector2) -> PackedVector2Array:
	var chart := _chart_rect().grow(-1.5)
	var direction := b - a
	var enter := 0.0
	var leave := 1.0
	var p := [-direction.x, direction.x, -direction.y, direction.y]
	var q := [a.x - chart.position.x, chart.end.x - a.x, a.y - chart.position.y, chart.end.y - a.y]
	for edge in 4:
		if absf(float(p[edge])) < 0.00001:
			if float(q[edge]) < 0:
				return PackedVector2Array()
			continue
		var parameter := float(q[edge]) / float(p[edge])
		if float(p[edge]) < 0:
			enter = maxf(enter, parameter)
		else:
			leave = minf(leave, parameter)
		if enter > leave:
			return PackedVector2Array()
	return PackedVector2Array([a + direction * enter, a + direction * leave])


func _chart_stroke(a: Vector2, b: Vector2, color: Color, width: float = 2.0) -> void:
	var clipped := _clip_chart_segment(a, b)
	if clipped.size() == 2:
		draw_line(clipped[0], clipped[1], color, width, true)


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
	legend("BEARING LINE + DISTANCE CIRCLE / MARK THEIR CROSSING", Vector2(36, 90), 22, INK)
	draw_line(Vector2(34, 108), Vector2(1200, 108), INK, 2)
	_draw_map_grid()
	_draw_landmarks()
	_draw_constructions()
	_draw_lines()
	_draw_marks()
	_draw_selected()
	_draw_card()
	legend("EACH SMALL SQUARE = 100 METRES", Vector2(390, 132), 18, INK)
	legend(_message, Vector2(390, 884), 17, RED, 808)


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


func _draw_constructions() -> void:
	for index in distance_circles.size():
		var circle: Dictionary = distance_circles[index]
		var centre := _to_map(circle.origin)
		var radius := float(circle.radius) * _map_scale()
		var color := DISTANCE_INK if index == selected_circle else DISTANCE_INK.lightened(0.1)
		for step in 180:
			var first := TAU * step / 180.0
			var second := TAU * (step + 1) / 180.0
			_chart_stroke(centre + Vector2(cos(first), sin(first)) * radius, centre + Vector2(cos(second), sin(second)) * radius, color, 3 if index == selected_circle else 2)
		_chart_stroke(centre - Vector2(6, 0), centre + Vector2(6, 0), color)
		_chart_stroke(centre - Vector2(0, 6), centre + Vector2(0, 6), color)
		_construction_label("%d m" % int(round(circle.radius)), centre + Vector2(-radius * 0.72, -radius * 0.70), color)
	for index in bearing_rays.size():
		var ray: Dictionary = bearing_rays[index]
		var start := _to_map(ray.origin)
		var end := _to_map(_ray_end(ray))
		var color := BEARING_INK if index == selected_ray else BEARING_INK.lightened(0.12)
		_chart_stroke(start, end, color, 3 if index == selected_ray else 2)
		var backward := (start - end).normalized()
		_chart_stroke(end, end + backward.rotated(0.45) * 16, color)
		_chart_stroke(end, end + backward.rotated(-0.45) * 16, color)
		_chart_stroke(start - Vector2(5, 0), start + Vector2(5, 0), color)
		_chart_stroke(start - Vector2(0, 5), start + Vector2(0, 5), color)
		_construction_label("%07.3f°" % float(ray.bearing), start.lerp(end, 0.86) + Vector2(12, -12), color)
	if tool == "mark":
		for fix: Dictionary in intersection_points():
			var at := _to_map(fix.point)
			var bright := at.distance_to(_to_map(_hover)) <= 2
			draw_arc(at, 13 if bright else 8, 0, TAU, 32, RED if bright else INK, 2, true)
			if bright:
				_construction_label("SNAP / " + Game.grid_of(fix.point), at + Vector2(18, 38), INK, 20)


func _draw_marks() -> void:
	for index in marked_points.size():
		var mark: Dictionary = marked_points[index]
		var at := _to_map(mark.point)
		var color := RED if index == selected_point else INK
		for direction: Vector2 in [Vector2(1, 0), Vector2(0, 1)]:
			_chart_stroke(at - direction * 10, at + direction * 10, color, 2.5)
		draw_arc(at, 6, 0, TAU, 24, color, 2, true)
		_construction_label(Game.grid_of(mark.point), at + Vector2(14, 29), color, 22)


func _construction_label(value: String, at: Vector2, color: Color, font_size: int = 24) -> void:
	var dimensions := mono_font().get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var chart := _chart_rect().grow(-5)
	at.x = clampf(at.x, chart.position.x + 4, chart.end.x - dimensions.x - 4)
	at.y = clampf(at.y, chart.position.y + font_size + 4, chart.end.y - 6)
	draw_rect(Rect2(at + Vector2(-4, -font_size), Vector2(dimensions.x + 8, font_size + 7)), Color(0.87, 0.82, 0.65, 0.94))
	legend(value, at, font_size, color)


func _draw_measurement(start: Vector2, end: Vector2, selected: bool, line_id: int) -> void:
	var a := _to_map(start)
	var b := _to_map(end)
	var color := RED if selected else Color("494f48")
	_chart_stroke(a + Vector2(2, 3), b + Vector2(2, 3), Color(0, 0, 0, 0.18), 3)
	_chart_stroke(a, b, color, 3 if selected else 2)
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
	legend("PENCIL TOOLS", Vector2(34, 132), 19, INK)
	legend("BEARING / °", Vector2(34, 404), 18, BEARING_INK)
	legend("DISTANCE / m", Vector2(194, 404), 18, DISTANCE_INK)
	legend("Enter your handboard readings", Vector2(34, 500), 17, INK)
	draw_line(Vector2(34, 520), Vector2(342, 520), Color(INK, 0.35), 1)
	var heading := "NO MARK SELECTED"
	var reading := "Choose a pencil tool"
	var grid := "Click an origin on the chart"
	if selected_point >= 0 and selected_point < marked_points.size():
		var mark: Dictionary = marked_points[selected_point]
		heading = "MARKED INTERSECTION" if mark.snapped else "MARKED POINT"
		reading = "%05.1f° / %d m" % [bearing, int(round(range_m))]
		grid = "GRID " + Game.grid_of(mark.point)
	elif selected_line >= 0 and selected_line < lines.size():
		_sync_measurement()
		heading = "MEASURED LINE %02d" % int(lines[selected_line].id)
		reading = "%05.1f° / %d m" % [bearing, int(round(range_m))]
		grid = "GRID " + Game.grid_of(_plot())
	elif selected_ray >= 0 and selected_ray < bearing_rays.size():
		heading = "BEARING LINE"
		reading = "%07.3f°" % float(bearing_rays[selected_ray].bearing)
		grid = "Origin " + Game.grid_of(bearing_rays[selected_ray].origin)
	elif selected_circle >= 0 and selected_circle < distance_circles.size():
		heading = "DISTANCE CIRCLE"
		reading = "%d METRES" % int(round(distance_circles[selected_circle].radius))
		grid = "Centre " + Game.grid_of(distance_circles[selected_circle].origin)
	legend(heading, Vector2(34, 552), 18, INK)
	legend(reading, Vector2(34, 588), 23, RED)
	legend(grid, Vector2(34, 624), 21, INK)


func _draw_card() -> void:
	if Game.card_mount != "map" or Game.printed_card.is_empty():
		draw_rect(CARD_RECT, Color(0.25, 0.23, 0.16, 0.12))
		draw_rect(CARD_RECT, Color(0.35, 0.31, 0.21, 0.35), false, 1)
		legend("REFERENCE CARD", CARD_RECT.position + Vector2(14, 32), 22, INK)
		legend("Pin a carried card here", CARD_RECT.position + Vector2(14, 70), 18, INK)
		legend("to keep its figures in view.", CARD_RECT.position + Vector2(14, 98), 17, INK)
		return
	paper(CARD_RECT)
	draw_rect(Rect2(CARD_RECT.position + Vector2(103, -9), Vector2(98, 23)), STEEL)
	var card: Dictionary = Game.printed_card
	legend("%05.1f°  /  %d m" % [float(card.get("bearing", 0)), int(card.get("range", 0))], CARD_RECT.position + Vector2(14, 33), 21, INK)
	legend("GRID " + str(card.get("grid", "--")), CARD_RECT.position + Vector2(14, 66), 24, RED)
	legend("%.3f %s %s" % [float(card.get("frequency", 0)), card.get("set_id", ""), card.get("mode", "")], CARD_RECT.position + Vector2(14, 99), 19, INK)
