class_name MapView
extends StationView
## A paper plotting board: drag the red pin or swing the brass protractor.

const E_MIN := -1600.0
const E_MAX := 1600.0
const N_MIN := -150.0
const N_MAX := 2500.0
const PANEL := Vector2(1240, 670)
const SHEET := Rect2(286, 48, 914, 548)
const MAP_AREA := Rect2(306, 108, 874, 473)
const MAP_BOUNDS := Rect2(E_MIN, N_MIN, E_MAX - E_MIN, N_MAX - N_MIN)

var bearing := 0.0
var range_m := 1000.0
var plot_button: Button
var _drag := ""


func _build() -> void:
	design_size = PANEL
	plot_button = make_button("PENCIL DRAFT GRID", Rect2(32, 510, 222, 46), _commit, Color("655439"), true)
	plot_button.name = "PlotButton"
	plot_button.tooltip_text = "Copy the red pin's grid to your strike card."
	leave_button(Rect2(1020, 616, 180, 36))


func opened() -> void:
	_drag = ""
	queue_redraw()


func handle_key(key: int, _event: InputEventKey) -> void:
	# Enter remains an optional accessibility shortcut; the board is mouse-driven.
	if key == KEY_ENTER or key == KEY_KP_ENTER:
		_commit()


func handle_mouse(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		var p := panel_point(button.position)
		if button.button_index == MOUSE_BUTTON_LEFT:
			if button.pressed and SHEET.has_point(p):
				var distance := p.distance_to(_to_map(Vector2.ZERO))
				var pin_hit := p.distance_to(_to_map(_plot())) <= 18.0
				_drag = "bearing" if not pin_hit and distance >= 52.0 and distance <= 83.0 else "pin"
				_drag_to(p)
			elif not button.pressed:
				if not _drag.is_empty():
					_paper_sound()
				_drag = ""
		elif button.pressed and SHEET.has_point(p):
			var step := 10.0 if button.shift_pressed else 50.0
			if button.button_index == MOUSE_BUTTON_WHEEL_UP:
				range_m = clampf(range_m + step, 100, 3000)
			elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				range_m = clampf(range_m - step, 100, 3000)
	elif event is InputEventMouseMotion and not _drag.is_empty():
		_drag_to(panel_point((event as InputEventMouseMotion).position))
	queue_redraw()


func _drag_to(point: Vector2) -> void:
	var en := _from_map(point)
	if en.length() < 10.0:
		return
	bearing = fposmod(rad_to_deg(atan2(en.x, en.y)), 360.0)
	if _drag != "bearing":
		range_m = clampf(en.length(), 100, 3000)


func _commit() -> void:
	var grid := Game.grid_of(_plot())
	Game.set_card_grid(grid)
	Game.say("STRIKE CARD", "Grid %s pencilled in." % grid)
	_paper_sound()
	queue_redraw()


func _paper_sound() -> void:
	var sound := get_node_or_null("/root/Sound")
	if sound != null and sound.has_method("paper"):
		sound.call("paper")


func _process(_delta: float) -> void:
	if visible:
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_drag = ""
		queue_redraw()


func _plot() -> Vector2:
	return Game.en_from_polar(snappedf(bearing, 0.5), snappedf(range_m, 10.0))


func _map_scale() -> float:
	return minf(MAP_AREA.size.x / MAP_BOUNDS.size.x, MAP_AREA.size.y / MAP_BOUNDS.size.y)


func _map_origin() -> Vector2:
	return MAP_AREA.position + (MAP_AREA.size - MAP_BOUNDS.size * _map_scale()) * 0.5


func _to_map(en: Vector2) -> Vector2:
	return _map_origin() + Vector2(en.x - E_MIN, N_MAX - en.y) * _map_scale()


func _from_map(point: Vector2) -> Vector2:
	var p := (point - _map_origin()) / _map_scale()
	return Vector2(clampf(p.x + E_MIN, E_MIN, E_MAX), clampf(N_MAX - p.y, N_MIN, N_MAX))


func point_for_en(en: Vector2) -> Vector2:
	return viewport_point(_to_map(en))


func _draw() -> void:
	if frame == null:
		return
	begin_panel()
	plate(Rect2(Vector2.ZERO, design_size), Color("342b22"), 5)
	for x in [14.0, 1226.0]:
		for y in [15.0, 655.0]:
			screw(Vector2(x, y))
	paper(SHEET)
	# The chart is a printed field document rather than a live tactical display.
	legend("RIVER SECTOR / OBSERVATION POST 09", SHEET.position + Vector2(22, 26), 16, INK)
	legend("FIELD SURVEY     SCALE 1 : 20 000", SHEET.position + Vector2(22, 46), 11, INK.lightened(0.12))
	_draw_map_grid()
	_draw_landmarks()
	_draw_plotting_tools()
	_draw_notes()
	legend("DRAG PIN TO PLOT  /  BRASS RIM TO SWING ARM  /  WHEEL TO SLIDE RANGE", Vector2(297, 637), 13, PAPER)
	legend("TOWER NINE  /  PLOTTING BOARD", Vector2(31, 640), 12, BRASS.lightened(0.4))


func _draw_map_grid() -> void:
	for e in range(-1500, 1501, 100):
		var major := e % 500 == 0
		draw_line(_to_map(Vector2(e, 0)), _to_map(Vector2(e, N_MAX)), Color(0.23, 0.25, 0.18, 0.38 if major else 0.12), 1.4 if major else 0.7)
		if major:
			legend("%03d" % int((e - Game.GRID_ORIGIN.x) / 10), _to_map(Vector2(e, 0)) + Vector2(-12, 19), 12, INK)
	for n in range(0, 2501, 100):
		var major := n % 500 == 0
		draw_line(_to_map(Vector2(E_MIN, n)), _to_map(Vector2(E_MAX, n)), Color(0.23, 0.25, 0.18, 0.38 if major else 0.12), 1.4 if major else 0.7)
		if major:
			legend("%03d" % int((n - Game.GRID_ORIGIN.y) / 10), _to_map(Vector2(E_MIN, n)) + Vector2(6, -4), 12, INK)
	# Survey contours add geographic context without revealing units.
	for i in 5:
		var contour := PackedVector2Array()
		for j in 26:
			contour.append(_to_map(Vector2(-1500 + j * 120, 2130 + i * 52 + sin(j * 0.58 + i * 0.7) * 72)))
		draw_polyline(contour, Color(0.34, 0.33, 0.22, 0.25), 0.9, true)
	var river_n := float(Game.valley.get("river_n", 1200.0))
	draw_line(_to_map(Vector2(E_MIN, river_n)), _to_map(Vector2(E_MAX, river_n)), Color("6d8e94"), 7)
	draw_line(_to_map(Vector2(E_MIN, river_n)), _to_map(Vector2(E_MAX, river_n)), Color("9aaeb0"), 3)
	for road: Dictionary in Game.valley.get("roads", []):
		var a := Vector2(float(road.from[0]), float(road.from[1]))
		var b := Vector2(float(road.to[0]), float(road.to[1]))
		draw_line(_to_map(a), _to_map(b), Color("8f7751"), 4)
		draw_line(_to_map(a), _to_map(b), Color("e5d8b2"), 1.6)


func _draw_landmarks() -> void:
	for lm: Dictionary in Game.landmarks:
		var p := _to_map(Vector2(float(lm.x), float(lm.n)))
		draw_rect(Rect2(p - Vector2(3, 3), Vector2(6, 6)), INK)
		legend(str(lm.name), p + Vector2(7, -4), 12, INK)
	var north := SHEET.position + Vector2(SHEET.size.x - 42, 62)
	draw_line(north + Vector2(0, 32), north - Vector2(0, 15), INK, 2)
	draw_colored_polygon(PackedVector2Array([north - Vector2(0, 23), north + Vector2(-6, -7), north + Vector2(6, -7)]), INK)
	centered("N", north + Vector2(-15, -30), 30, 15, INK)


func _draw_plotting_tools() -> void:
	var tower := _to_map(Vector2.ZERO)
	var tip := _to_map(_plot())
	var direction := (tip - tower).normalized()
	var across := direction.orthogonal()
	# Transparent celluloid ruler with etched metric graduations.
	draw_line(tower + Vector2(3, 4), tip + Vector2(3, 4), Color(0.1, 0.08, 0.04, 0.25), 21)
	draw_line(tower, tip, Color(0.76, 0.65, 0.36, 0.42), 19)
	draw_line(tower - across * 10, tip - across * 10, BRASS, 1.3)
	draw_line(tower + across * 10, tip + across * 10, BRASS, 1.3)
	for metres in range(100, int(range_m), 100):
		var point := tower + direction * float(metres) * _map_scale()
		var length := 8.0 if metres % 500 == 0 else 4.0
		draw_line(point - across * 9, point - across * (9 - length), INK, 1)
	draw_arc(tower, 68, PI, TAU, 96, Color(0.68, 0.51, 0.26, 0.7), 16, true)
	for i in range(0, 181, 5):
		var angle := PI + deg_to_rad(i)
		var radial := Vector2(cos(angle), sin(angle))
		draw_line(tower + radial * (59 if i % 30 == 0 else 64), tower + radial * 77, INK, 1)
		if i % 30 == 0:
			centered("%03d" % posmod(i - 90, 360), tower + radial * 48 + Vector2(-15, 4), 30, 10, INK)
	draw_circle(tower, 5, RED)
	legend("TOWER 09", tower + Vector2(10, 16), 12, RED)
	draw_circle(tip + Vector2(2, 4), 8, Color(0, 0, 0, 0.35))
	draw_circle(tip, 7, RED)
	draw_circle(tip - Vector2(2, 2), 2, Color("dfa77d"))
	draw_line(tip - Vector2(12, 0), tip + Vector2(12, 0), RED, 1.5)
	draw_line(tip - Vector2(0, 12), tip + Vector2(0, 12), RED, 1.5)
	legend(Game.grid_of(_plot()), tip + Vector2(13, -10), 15, RED)


func _draw_notes() -> void:
	var notes := Rect2(30, 48, 225, 438)
	paper(notes)
	draw_rect(Rect2(95, 36, 95, 23), Color("313b34"))
	screw(Vector2(108, 44), 3)
	screw(Vector2(177, 44), 3)
	for line in 15:
		draw_line(Vector2(45, 119 + line * 23), Vector2(238, 119 + line * 23), Color(0.36, 0.4, 0.31, 0.17), 0.8)
	legend("FIELD NOTES", Vector2(48, 91), 20, INK)
	legend("Observed at the scope", Vector2(48, 112), 11, INK)
	if Game.notepad.is_empty():
		legend("No reading recorded.", Vector2(48, 158), 12, INK)
		legend("Read your compass;", Vector2(48, 181), 12, INK)
		legend("match the range drum.", Vector2(48, 204), 12, INK)
	else:
		var bearing_note := "%05.1f" % float(Game.notepad.bearing) if Game.notepad.has("bearing") else "NOT READ"
		var range_note := "%d m" % int(Game.notepad.range) if Game.notepad.has("range") else "NOT READ"
		legend("Bearing  " + bearing_note, Vector2(48, 158), 15, INK)
		legend("Range    " + range_note, Vector2(48, 181), 15, INK)
	legend("DRAFT GRID", Vector2(48, 257), 18, INK)
	legend("Grid", Vector2(48, 291), 12, INK)
	legend(str(Game.card.grid) if str(Game.card.grid) != "" else "--- ---", Vector2(48, 320), 27, RED)
	legend("Measured range", Vector2(48, 365), 12, INK)
	legend("%d m" % int(snappedf(range_m, 10)), Vector2(48, 389), 18, INK)
	legend("Drag the red plotting pin.", Vector2(48, 436), 11, INK)
	legend("Pencil, then print a card.", Vector2(48, 456), 11, INK)
