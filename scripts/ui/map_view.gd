class_name MapView
extends StationView
## A pencil on real map paper. Press and drag to construct, reshape or move.

const E_MIN := -2000.0
const E_MAX := 2000.0
const N_MIN := -300.0
const N_MAX := 2500.0
const PANEL := Vector2(1240, 900)
const PLOT_PANEL := Vector2(1872, 810)
const PLOT_AREA := Rect2(164, 20, 1688, 770)
const MAP_BOUNDS := Rect2(E_MIN, N_MIN, E_MAX - E_MIN, N_MAX - N_MIN)
const PLOT_GRID_FONT := 44
const PLOT_LABEL_FONT := 44
const PLOT_LANDMARK_FONT := 36
const PLOT_TOOL_FONT := 30
const BEARING_INK := Color("3c5b72")
const DISTANCE_INK := Color("9a4936")
const SNAP_PIXELS := 12.0
const ORIGIN_GRIP := Vector2(-15, 15)

var chart_bounds := MAP_BOUNDS
var _east_min: float:
	get: return chart_bounds.position.x
var _east_max: float:
	get: return chart_bounds.end.x
var _north_min: float:
	get: return chart_bounds.position.y
var _north_max: float:
	get: return chart_bounds.end.y

var reference_only := false
var lines: Array[Dictionary] = []
var bearing_rays: Array[Dictionary] = []
var distance_circles: Array[Dictionary] = []
var marked_points: Array[Dictionary] = []
var tool := "measure"
var tool_buttons: Dictionary = {}
var plot_button: Button
var _card_guards: Dictionary = {}
var selected_line := -1
var selected_ray := -1
var selected_circle := -1
var selected_point := -1
var _next_id := 1
var _hover := Vector2.ZERO
var _drag_kind := ""
var _drag_index := -1
var _drag_created := false
var _drag_moved := false
var _press_point := Vector2.ZERO
var _press_en := Vector2.ZERO
var _drag_snapshot: Dictionary = {}


func _ready() -> void:
	super._ready()
	mouse_filter = Control.MOUSE_FILTER_IGNORE if reference_only else Control.MOUSE_FILTER_STOP
	_load_chart_bounds()
	Game.mission_started.connect(func(_assignment: Dictionary) -> void:
		_load_chart_bounds()
		clear_plot()
	)
	if not reference_only:
		Game.data_card_changed.connect(_refresh_card_guard)
		_refresh_card_guard()


func _load_chart_bounds() -> void:
	chart_bounds = MAP_BOUNDS
	var values: Array = Game.valley.get("map_bounds", [])
	if values.size() == 4:
		var proposed := Rect2(float(values[0]), float(values[1]), float(values[2]), float(values[3]))
		if proposed.position.is_finite() and proposed.size.is_finite() and proposed.size.x > 0 and proposed.size.y > 0:
			chart_bounds = proposed
	if not reference_only:
		chart_bounds = _plotting_bounds(chart_bounds)
	queue_redraw()


func _plotting_bounds(sector: Rect2) -> Rect2:
	# Add geographic context to the wide sheet; one scale still measures both
	# EN axes. Keep every native point and every displayed three-digit grid valid.
	var aspect := PLOT_AREA.size.aspect()
	var extent := Vector2(maxf(sector.size.x,sector.size.y*aspect),maxf(sector.size.y,sector.size.x/aspect))
	extent = extent.min(Vector2.ONE * 9990.0)
	var low := (sector.get_center() - extent*.5).clamp(Game.grid_origin,Game.grid_origin + Vector2.ONE*9990.0 - extent)
	return Rect2(low,extent)


func _build() -> void:
	design_size = PANEL if reference_only else PLOT_PANEL
	if reference_only:
		return
	var group := ButtonGroup.new()
	var captions := {"bearing": "BEARING", "distance": "CIRCLE", "mark": "POINT", "measure": "MEASURE"}
	for index in captions.size():
		var id: String = captions.keys()[index]
		var button := _edge_button(captions[id], Rect2(14,24 + index * 72,136,60), func() -> void: select_tool(id))
		button.name = id.capitalize() + "Pencil"
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = id == tool
		tool_buttons[id] = button
	plot_button = _edge_button("WRITE\nGRID", Rect2(14,338,136,94), _commit)
	plot_button.name = "WriteGrid"

func _edge_button(caption: String, rect: Rect2, action: Callable) -> Button:
	var button := make_button(caption, rect, action)
	button.add_theme_font_override("font", display_font())
	button.add_theme_font_size_override("font_size", PLOT_TOOL_FONT)
	for state: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(INK, 0.16 if state == "pressed" else (0.08 if state == "hover" else 0.025))
		style.border_color = RED if state in ["pressed", "hover", "focus"] else Color(INK, 0.4)
		style.border_width_bottom = 2 if state == "pressed" else 1
		button.add_theme_stylebox_override(state, style)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, INK)
	button.add_theme_color_override("font_disabled_color", Color(INK, 0.35))
	return button


func _layout() -> void:
	if frame == null: return
	var factor := minf(size.x / design_size.x, size.y / design_size.y)
	frame.size = design_size
	frame.scale = Vector2.ONE * factor
	frame.position = (size - design_size * factor) * 0.5
	queue_redraw()


func opened() -> void:
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if reference_only: return
	if event is InputEventMouse:
		var surface_event: InputEventMouse = event.duplicate()
		surface_event.position = get_global_transform_with_canvas() * event.position
		handle_mouse(surface_event)
		accept_event()


func handle_mouse(event: InputEvent) -> void:
	if reference_only: return
	if event is InputEventMouseMotion:
		var point := panel_point(event.position)
		_hover = _mark_position(point) if tool == "mark" else _from_map(point)
		if is_dragging():
			if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
				_update_drag(point)
			else:
				cancel_drag()
	elif event is InputEventMouseButton:
		var point := panel_point(event.position)
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if is_dragging(): cancel_drag()
			elif _chart_rect().has_point(point): _erase_at(point)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if not event.pressed:
				if is_dragging(): _finish_drag()
			elif _chart_rect().has_point(point):
				_start_drag(point)
	queue_redraw()


func _start_drag(point: Vector2) -> void:
	_press_point = point
	_press_en = _from_map(point)
	_drag_moved = false
	_drag_created = false
	_clear_selection()
	var origin := _snap_point(_press_en)
	match tool:
		"bearing":
			var grip := _hit_origin_grip(point, bearing_rays)
			var hit := _hit_ray(point, true)
			if grip >= 0:
				selected_ray = grip
				_begin_drag("ray_move", grip, bearing_rays[grip])
			elif hit >= 0:
				selected_ray = hit
				_begin_drag("ray_turn", hit, bearing_rays[hit])
			else:
				bearing_rays.append({"id": _next_id, "origin": origin, "bearing": 0.0})
				selected_ray = bearing_rays.size() - 1
				_begin_drag("ray_turn", selected_ray, bearing_rays[selected_ray], true)
		"distance":
			var grip := _hit_origin_grip(point, distance_circles)
			var hit := _hit_circle(point)
			if grip >= 0:
				selected_circle = grip
				_begin_drag("circle_move", grip, distance_circles[grip])
			elif hit >= 0:
				selected_circle = hit
				_begin_drag("circle_size", hit, distance_circles[hit])
			else:
				distance_circles.append({"id": _next_id, "origin": origin, "radius": 0.0})
				selected_circle = distance_circles.size() - 1
				_begin_drag("circle_size", selected_circle, distance_circles[selected_circle], true)
		"mark":
			selected_point = _hit_point(point)
			if selected_point < 0:
				var fix := _intersection_near(point)
				marked_points.append({"id": _next_id, "origin": fix.get("origin", Vector2.ZERO), "point": fix.get("point", origin), "snapped": not fix.is_empty()})
				selected_point = marked_points.size() - 1
				_begin_drag("point_move", selected_point, marked_points[selected_point], true)
			else:
				_begin_drag("point_move", selected_point, marked_points[selected_point])
		_:
			var hit := _hit_line(point)
			if hit >= 0:
				selected_line = hit
				var line: Dictionary = lines[hit]
				var kind := "line_move"
				if point.distance_to(_to_map(line.start)) <= 13: kind = "line_start"
				elif point.distance_to(_to_map(line.end)) <= 18: kind = "line_end"
				_begin_drag(kind, hit, line)
			else:
				lines.append({"id": _next_id, "start": origin, "end": origin})
				selected_line = lines.size() - 1
				_begin_drag("line_end", selected_line, lines[selected_line], true)


func _begin_drag(kind: String, index: int, snapshot: Dictionary, created: bool = false) -> void:
	_drag_kind = kind
	_drag_index = index
	_drag_snapshot = snapshot.duplicate(true)
	_drag_created = created
	if created: _next_id += 1


func _update_drag(point: Vector2) -> void:
	_drag_moved = _drag_moved or point.distance_to(_press_point) >= 3.0
	if not _drag_moved: return
	var cursor := _from_map(point)
	var shift := cursor - _press_en
	match _drag_kind:
		"ray_turn":
			var ray: Dictionary = bearing_rays[_drag_index]
			var delta: Vector2 = cursor - ray.origin
			if delta.length() >= 1: ray.bearing = fposmod(rad_to_deg(atan2(delta.x, delta.y)), 360.0)
		"ray_move":
			bearing_rays[_drag_index].origin = _clamp_en(_snap_point(_drag_snapshot.origin + shift))
		"circle_size":
			var circle: Dictionary = distance_circles[_drag_index]
			circle.radius = maxf(cursor.distance_to(circle.origin), 1.0)
		"circle_move":
			distance_circles[_drag_index].origin = _clamp_en(_snap_point(_drag_snapshot.origin + shift))
		"point_move":
			var fix := _intersection_near(point)
			var mark: Dictionary = marked_points[_drag_index]
			mark.point = fix.get("point", _snap_point(cursor))
			mark.origin = fix.get("origin", _drag_snapshot.origin)
			mark.snapped = not fix.is_empty()
		"line_start": lines[_drag_index].start = _snap_point(cursor)
		"line_end": lines[_drag_index].end = _snap_point(cursor)
		"line_move":
			var low: Vector2 = _drag_snapshot.start.min(_drag_snapshot.end)
			var high: Vector2 = _drag_snapshot.start.max(_drag_snapshot.end)
			shift.x = clampf(shift.x, _east_min - low.x, _east_max - high.x)
			shift.y = clampf(shift.y, _north_min - low.y, _north_max - high.y)
			lines[_drag_index].start = _drag_snapshot.start + shift
			lines[_drag_index].end = _drag_snapshot.end + shift
	queue_redraw()


func _clamp_en(point: Vector2) -> Vector2:
	return Vector2(clampf(point.x, _east_min, _east_max), clampf(point.y, _north_min, _north_max))


func _finish_drag() -> void:
	var too_short := not _drag_moved
	if _drag_kind.begins_with("line"):
		too_short = (lines[_drag_index].start as Vector2).distance_to(lines[_drag_index].end) < 10
	elif _drag_kind == "circle_size":
		too_short = float(distance_circles[_drag_index].radius) < 10
	if _drag_created and too_short and _drag_kind != "point_move":
		cancel_drag()
		return
	var kind := _drag_kind
	_drag_kind = ""
	_drag_index = -1
	_drag_snapshot.clear()
	if kind == "point_move":
		_record_point()
	elif kind.begins_with("line") and not _drag_moved:
		_record_selected()
	else:
		_paper_sound()


func is_dragging() -> bool:
	return _drag_kind != ""


func cancel_drag() -> void:
	if not is_dragging(): return
	var marks: Array[Dictionary] = _drag_array()
	if _drag_created: marks.remove_at(_drag_index)
	else: marks[_drag_index] = _drag_snapshot.duplicate(true)
	_drag_kind = ""
	_drag_index = -1
	_drag_snapshot.clear()
	_clear_selection()
	queue_redraw()


func _drag_array() -> Array[Dictionary]:
	if _drag_kind.begins_with("ray"): return bearing_rays
	if _drag_kind.begins_with("circle"): return distance_circles
	if _drag_kind.begins_with("point"): return marked_points
	return lines


func select_tool(next_tool: String) -> void:
	if reference_only or next_tool not in ["bearing", "distance", "mark", "measure"]: return
	cancel_drag()
	tool = next_tool
	_clear_selection()
	(tool_buttons[tool] as Button).set_pressed_no_signal(true)
	queue_redraw()


func _clear_selection() -> void:
	selected_line = -1
	selected_ray = -1
	selected_circle = -1
	selected_point = -1


func clear_plot() -> void:
	cancel_drag()
	lines.clear()
	bearing_rays.clear()
	distance_circles.clear()
	marked_points.clear()
	_clear_selection()
	_next_id = 1
	if not reference_only: select_tool("measure")


func _record_selected() -> void:
	if selected_line < 0 or selected_line >= lines.size(): return
	var line: Dictionary = lines[selected_line]
	Game.note_plot(line.start, line.end)
	_paper_sound()


func _record_point() -> void:
	if selected_point < 0 or selected_point >= marked_points.size(): return
	var mark: Dictionary = marked_points[selected_point]
	if not Game.note_plot(mark.origin, mark.point):
		return
	_paper_sound()


func _commit() -> void:
	if reference_only: return
	if selected_point >= 0: _record_point()
	else: _record_selected()


func _card_design_rect(serial: int = -1) -> Rect2:
	var surface := get_viewport().get_parent() as WorldSurface
	var physical := surface.physical_size if surface != null else Tower.MAP_PAPER_SIZE
	var dimensions := CardDrag.mounted_size("map") / physical * design_size
	return Rect2(Game.card_offset("map", serial) * design_size - dimensions * 0.5, dimensions)


func reference_card_rect(serial: int = -1) -> Rect2:
	var physical := Game.get_data_card(serial)
	if physical.is_empty() or str(physical.mount) != "map": return Rect2()
	var rect := _card_design_rect(serial)
	var start := viewport_point(rect.position)
	return Rect2(start, viewport_point(rect.end) - start)


func _refresh_card_guard() -> void:
	if frame == null: return
	var mounted: Array[int] = []
	for serial: int in Game.data_card_serials():
		if str(Game.get_data_card(serial).mount) == "map": mounted.append(serial)
	for serial: int in _card_guards.keys():
		if serial not in mounted:
			(_card_guards[serial] as Control).hide()
			(_card_guards[serial] as Control).queue_free()
			_card_guards.erase(serial)
	for serial in mounted:
		if not _card_guards.has(serial):
			var created_guard := Control.new()
			created_guard.name = "PhysicalReferenceCardGuard%03d" % serial
			created_guard.mouse_filter = Control.MOUSE_FILTER_STOP
			created_guard.mouse_default_cursor_shape = Control.CURSOR_MOVE
			created_guard.tooltip_text = "Drag the reference card to move it; right-click to discard it."
			created_guard.gui_input.connect(func(_event: InputEvent) -> void: created_guard.accept_event())
			frame.add_child(created_guard)
			_card_guards[serial] = created_guard
		var rect := _card_design_rect(serial)
		var guard := _card_guards[serial] as Control
		guard.position = rect.position
		guard.size = rect.size


func _paper_sound() -> void:
	var sound := get_node_or_null("/root/Sound")
	if sound != null: sound.paper()


func _process(_delta: float) -> void:
	if not visible: return
	if not reference_only:
		plot_button.disabled = (selected_line < 0 and selected_point < 0) or is_dragging()
		_refresh_card_guard()
	queue_redraw()


func origin_grip_for(ray_or_circle: Dictionary) -> Vector2:
	return viewport_point(_origin_grip_point(ray_or_circle.origin))


func _origin_grip_point(origin: Vector2) -> Vector2:
	var chart := _chart_rect().grow(-8)
	return (_to_map(origin) + ORIGIN_GRIP).clamp(chart.position, chart.end)


func _hit_origin_grip(point: Vector2, marks: Array[Dictionary]) -> int:
	for index in range(marks.size() - 1, -1, -1):
		if point.distance_to(_origin_grip_point(marks[index].origin)) <= 9: return index
	return -1


func _map_scale() -> float:
	var area := _map_area()
	return minf(area.size.x / chart_bounds.size.x, area.size.y / chart_bounds.size.y)


func _map_area() -> Rect2:
	return Rect2(80, 132, 1080, 680) if reference_only else PLOT_AREA


func _map_origin() -> Vector2:
	var area := _map_area()
	return area.position + (area.size - chart_bounds.size * _map_scale()) * 0.5


func _chart_rect() -> Rect2:
	return Rect2(_map_origin(), chart_bounds.size * _map_scale())


func _to_map(en: Vector2) -> Vector2:
	return _map_origin() + Vector2(en.x - _east_min, _north_max - en.y) * _map_scale()


func _from_map(point: Vector2) -> Vector2:
	var value := (point - _map_origin()) / _map_scale()
	return Vector2(clampf(value.x + _east_min, _east_min, _east_max), clampf(_north_max - value.y, _north_min, _north_max))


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
	_paper_sound()


func _ray_end(ray: Dictionary) -> Vector2:
	var origin: Vector2 = ray.origin
	var direction := Game.en_from_polar(float(ray.bearing), 1.0)
	var distance := INF
	if absf(direction.x) > 0.00001:
		distance = minf(distance, ((_east_max if direction.x > 0 else _east_min) - origin.x) / direction.x)
	if absf(direction.y) > 0.00001:
		distance = minf(distance, ((_north_max if direction.y > 0 else _north_min) - origin.y) / direction.y)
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
				if point.x < _east_min or point.x > _east_max or point.y < _north_min or point.y > _north_max:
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
	if frame == null: return
	begin_panel(false)
	paper(Rect2(Vector2.ZERO, design_size))
	if reference_only:
		legend(str(Game.current_post.get("sector", "River Sector")).to_upper() + " / FIELD MAP", Vector2(44, 34), 28, INK)
		legend("100 METRE GRID", Vector2(80, 104), 24, INK)
		_draw_map_grid()
		_draw_landmarks()
		return
	_draw_map_grid()
	_draw_landmarks()
	_draw_constructions()
	_draw_lines()
	_draw_marks()


func _draw_map_grid() -> void:
	var chart := _chart_rect()
	var grid_font := 32 if reference_only else PLOT_GRID_FONT
	draw_rect(chart, Color(0.95, 0.92, 0.78, 0.22))
	draw_rect(chart, INK, false, 1.5)
	for e in range(int(ceil(_east_min / 100.0)) * 100, int(_east_max) + 1, 100):
		var major := e % 500 == 0
		var alpha := (0.42 if major else 0.15) if reference_only else (0.58 if major else 0.20)
		var weight := (1.8 if major else 0.9) if reference_only else (2.4 if major else 1.0)
		draw_line(_to_map(Vector2(e, _north_min)), _to_map(Vector2(e, _north_max)), Color(0.23, 0.25, 0.18, alpha), weight)
		if major and reference_only:
			centered("%03d" % int((e - Game.grid_origin.x) / 10),_to_map(Vector2(e,_north_min))+Vector2(-34,37),68,grid_font,INK)
	for n in range(int(ceil(_north_min / 100.0)) * 100, int(_north_max) + 1, 100):
		var major := n % 500 == 0
		var alpha := (0.42 if major else 0.15) if reference_only else (0.58 if major else 0.20)
		var weight := (1.8 if major else 0.9) if reference_only else (2.4 if major else 1.0)
		draw_line(_to_map(Vector2(_east_min, n)), _to_map(Vector2(_east_max, n)), Color(0.23, 0.25, 0.18, alpha), weight)
		if major and reference_only:
			var at := _to_map(Vector2(_east_min,n)) + Vector2(7,-6)
			legend("%03d" % int((n - Game.grid_origin.y) / 10), at, grid_font, INK)
	if not reference_only:
		for label: Dictionary in _plot_grid_labels(): legend(str(label.value),label.at,PLOT_GRID_FONT,INK)
	for index in 5:
		var contour := PackedVector2Array()
		var terrain: Dictionary = Game.valley.get("terrain", {})
		var terrain_heading := deg_to_rad(float(terrain.get("heading_degrees", 0)))
		for point in 26:
			var local := Vector2(-1500 + point * 120, 2130 + index * 52 + sin(point * 0.58 + index * 0.7) * 72)
			contour.append(_to_map(local.rotated(-terrain_heading)))
		for point in range(1, contour.size()):
			_chart_stroke(contour[point - 1], contour[point], Color(0.34, 0.33, 0.22, 0.25), 1)
	var river_n := float(Game.valley.get("river_n", 1200))
	var river_from: Array = Game.valley.get("river_from", [_east_min, river_n])
	var river_to: Array = Game.valley.get("river_to", [_east_max, river_n])
	var river_a := _to_map(Vector2(float(river_from[0]), float(river_from[1])))
	var river_b := _to_map(Vector2(float(river_to[0]), float(river_to[1])))
	var river_width := maxf(3.0, float(Game.valley.get("terrain", {}).get("river_width", 40.0)) * _map_scale())
	_chart_stroke(river_a, river_b, Color("6d8e94"), river_width)
	_chart_stroke(river_a, river_b, Color("a0b2ae"), maxf(1, river_width * 0.35))
	for road: Dictionary in Game.valley.get("roads", []):
		_chart_stroke(_to_map(Vector2(float(road.from[0]), float(road.from[1]))), _to_map(Vector2(float(road.to[0]), float(road.to[1]))), Color("96794e"), 5)


## Thin crowded grid annotations without moving a value away from its grid line.
func _plot_grid_labels() -> Array[Dictionary]:
	var labels: Array[Dictionary] = []
	var chart := _chart_rect()
	var ascent := mono_font().get_ascent(PLOT_GRID_FONT)
	var height := mono_font().get_height(PLOT_GRID_FONT)
	var east_y := chart.end.y-12
	var previous_end := -INF
	for e in range(int(ceil(_east_min/500.0))*500,int(_east_max)+1,500):
		var value := "%03d" % int((e-Game.grid_origin.x)/10)
		var width := mono_font().get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,PLOT_GRID_FONT).x
		var at := _to_map(Vector2(e,_north_min))+Vector2(-width*.5,-12)
		var ink := Rect2(at-Vector2(0,ascent),Vector2(width,height))
		if ink.position.x < 4 or ink.end.x > design_size.x-4 or ink.position.x < previous_end+14: continue
		labels.append({"axis":"east","coordinate":float(e),"value":value,"at":at,"ink":ink})
		previous_end = ink.end.x
	var previous_bottom := -INF
	for n in range(int(floor(_north_max/500.0))*500,int(ceil(_north_min/500.0))*500-1,-500):
		var value := "%03d" % int((n-Game.grid_origin.y)/10)
		var at := _to_map(Vector2(_east_min,n))+Vector2(7,-6)
		var width := mono_font().get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,PLOT_GRID_FONT).x
		var ink := Rect2(at-Vector2(0,ascent),Vector2(width,height))
		if ink.position.y < 4 or ink.end.y > east_y-ascent-12 or ink.position.y < previous_bottom+14: continue
		labels.append({"axis":"north","coordinate":float(n),"value":value,"at":at,"ink":ink})
		previous_bottom = ink.end.y
	return labels


func _draw_landmarks() -> void:
	var landmark_font := 30 if reference_only else PLOT_LANDMARK_FONT
	for landmark: Dictionary in Game.landmarks:
		var point := _to_map(Vector2(float(landmark.x), float(landmark.n)))
		draw_rect(Rect2(point - Vector2(4, 4), Vector2(8, 8)), INK)
		legend(str(landmark.name), point + Vector2(9, -7), landmark_font, INK)
	var tower := _to_map(Vector2.ZERO)
	draw_circle(tower, 7, RED)
	legend("TOWER " + str(Game.current_post.get("number", "09")), tower + Vector2(12, 32 if reference_only else 44), 32 if reference_only else PLOT_LANDMARK_FONT, RED)
	var north := Vector2(1120, 168) if reference_only else Vector2(_chart_rect().end.x - 44,_chart_rect().position.y + 64)
	draw_circle(north, 29, Color(PAPER, 0.92))
	draw_arc(north, 27, 0, TAU, 48, INK, 1.5, true)
	legend("N", north + Vector2(-10, -36), 32, INK)
	draw_line(north + Vector2(0, 20), north - Vector2(0, 21), INK, 2)
	draw_line(north + Vector2(-20, 0), north + Vector2(20, 0), Color(INK, 0.6), 1)
	draw_colored_polygon(PackedVector2Array([north - Vector2(0, 23), north + Vector2(-7, -8), north + Vector2(7, -8)]), INK)


func _draw_lines() -> void:
	for index in lines.size():
		var line: Dictionary = lines[index]
		if _drag_created and not _drag_moved and _drag_kind.begins_with("line") and index == _drag_index: continue
		_draw_measurement(line.start, line.end, index == selected_line)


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
		_draw_origin(circle.origin, color)
		if radius > 10:
			_construction_label("%d m" % int(round(circle.radius)), centre + Vector2(-radius * 0.72, -radius * 0.70), color)
		if selected_circle == index and is_dragging(): _chart_stroke(centre, _to_map(_hover), Color(color, 0.5), 1)
	for index in bearing_rays.size():
		var ray: Dictionary = bearing_rays[index]
		var start := _to_map(ray.origin)
		var color := BEARING_INK if index == selected_ray else BEARING_INK.lightened(0.12)
		_draw_origin(ray.origin, color)
		if _drag_created and not _drag_moved and _drag_kind.begins_with("ray") and index == _drag_index: continue
		var end := _to_map(_ray_end(ray))
		_chart_stroke(start, end, color, 3 if index == selected_ray else 2)
		var backward := (start - end).normalized()
		_chart_stroke(end, end + backward.rotated(0.45) * 16, color)
		_chart_stroke(end, end + backward.rotated(-0.45) * 16, color)
		_construction_label("%05.1f°" % float(ray.bearing), start.lerp(end, 0.86) + Vector2(12, -12), color)
	if tool == "mark":
		for fix: Dictionary in intersection_points():
			var at := _to_map(fix.point)
			var bright := at.distance_to(_to_map(_hover)) <= 2
			draw_arc(at, 13 if bright else 8, 0, TAU, 32, RED if bright else INK, 2, true)


func _draw_origin(origin: Vector2, color: Color) -> void:
	var at := _to_map(origin)
	_chart_stroke(at - Vector2(5, 0), at + Vector2(5, 0), color)
	_chart_stroke(at - Vector2(0, 5), at + Vector2(0, 5), color)
	var grip := _origin_grip_point(origin)
	draw_rect(Rect2(grip - Vector2(4, 4), Vector2(8, 8)), color, false, 1.5)
	_chart_stroke(at, grip, Color(color, 0.4), 1)


func _draw_marks() -> void:
	for index in marked_points.size():
		var mark: Dictionary = marked_points[index]
		var at := _to_map(mark.point)
		var color := RED if index == selected_point else INK
		for direction: Vector2 in [Vector2(1, 0), Vector2(0, 1)]:
			_chart_stroke(at - direction * 10, at + direction * 10, color, 2.5)
		draw_arc(at, 6, 0, TAU, 24, color, 2, true)
		_construction_label(Game.grid_of(mark.point), at + Vector2(14, 48), color)


func _construction_label(value: String, at: Vector2, color: Color, font_size: int = PLOT_LABEL_FONT) -> void:
	var dimensions := mono_font().get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var chart := _chart_rect().grow(-5)
	at.x = clampf(at.x, chart.position.x + 4, chart.end.x - dimensions.x - 4)
	at.y = clampf(at.y, chart.position.y + font_size + 4, chart.end.y - 6)
	draw_rect(Rect2(at + Vector2(-4, -font_size), Vector2(dimensions.x + 8, font_size + 7)), Color(0.87, 0.82, 0.65, 0.94))
	legend(value, at, font_size, color)


func _draw_measurement(start: Vector2, end: Vector2, selected: bool) -> void:
	var a := _to_map(start)
	var b := _to_map(end)
	var color := RED if selected else INK
	_chart_stroke(a, b, color, 3 if selected else 2)
	for at: Vector2 in [a, b]:
		draw_circle(at, 6, color)
		draw_circle(at, 2, PAPER)
	var offset := end - start
	var degrees := fposmod(rad_to_deg(atan2(offset.x, offset.y)), 360.0)
	_construction_label("%05.1f° / %d m" % [degrees, int(round(offset.length()))], a.lerp(b, 0.5) + Vector2(12, -12), color)
