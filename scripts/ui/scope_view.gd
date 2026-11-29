class_name ScopeView
extends StationView
## Brass split-image rangefinder. Bearings are read on the handheld compass.

const FOV := 4.0
const FINE := 0.035
const YAW_LIMIT := 90.0
const PITCH_MIN := -35.0
const PITCH_MAX := 4.0
const DRUM_MIN := 100.0
const DRUM_MAX := 4000.0
const SPLIT_GAIN := 250000.0
const LENS_CENTRE := Vector2(640, 303)
const LENS_RADIUS := 277.0
const RANGE_KNOB := Vector2(500, 654)

var camera: Camera3D
var yaw := 0.0
var pitch := -1.5
var drum := 1000.0
var note_button: Button
var _dragging := false
var _range_drag := false


func _build() -> void:
	design_size = Vector2(1280, 720)
	make_button("COMPASS", Rect2(151, 633, 129, 43), func() -> void: action_requested.emit("compass"), STEEL, true)
	make_button("HAND BOARD", Rect2(295, 633, 138, 43), func() -> void: action_requested.emit("handboard"), STEEL, true)
	note_button = make_button("NOTE RANGE", Rect2(704, 633, 163, 43), jot, Color("655439"), true)
	note_button.name = "ScopeNoteButton"
	leave_button(Rect2(887, 633, 178, 43))


func opened() -> void:
	_dragging = false
	_range_drag = false
	_apply()
	queue_redraw()


func bearing() -> float:
	return fposmod(yaw, 360.0)


func true_range() -> float:
	if camera == null:
		return INF
	var origin := camera.global_position
	var dir := -camera.global_transform.basis.z
	if dir.y > -0.0005:
		return INF
	var hit := origin + dir * (origin.y / -dir.y)
	return Vector2(hit.x, hit.z).length()


func split_offset() -> float:
	var true_r := true_range()
	var inv_true := 0.0 if is_inf(true_r) else 1.0 / true_r
	return clampf(SPLIT_GAIN * (1.0 / drum - inv_true), -250, 250)


func jot() -> void:
	Game.note_range(snappedf(drum, 10.0))
	Game.say("HANDBOARD", "Range reading written down. Read the bearing on your compass.")
	var sound := get_node_or_null("/root/Sound")
	if sound != null and sound.has_method("paper"):
		sound.call("paper")


func handle_key(key: int, _event: InputEventKey) -> void:
	if key == KEY_SPACE:
		jot()


func handle_mouse(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		var p := panel_point(button.position)
		if button.button_index == MOUSE_BUTTON_LEFT:
			if button.pressed and Rect2(545, 642, 140, 35).has_point(p):
				jot()
			_dragging = button.pressed and p.distance_to(LENS_CENTRE) <= LENS_RADIUS
			_range_drag = button.pressed and p.distance_to(RANGE_KNOB) <= 48
		elif button.pressed:
			var step := 10.0 if button.shift_pressed else 50.0
			if button.button_index == MOUSE_BUTTON_WHEEL_UP:
				drum += step
			elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				drum -= step
	elif event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		var fine := 0.2 if motion.shift_pressed else 1.0
		if _dragging:
			yaw += motion.relative.x * FINE * fine / frame.scale.x
			pitch -= motion.relative.y * FINE * fine / frame.scale.y
		elif _range_drag:
			drum += (motion.relative.x - motion.relative.y) * 2.0 * fine / frame.scale.x
	_apply()
	queue_redraw()


func _process(_delta: float) -> void:
	if visible:
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_dragging = false
			_range_drag = false
		_apply()
		queue_redraw()


func _apply() -> void:
	yaw = clampf(yaw, -YAW_LIMIT, YAW_LIMIT)
	pitch = clampf(pitch, PITCH_MIN, PITCH_MAX)
	drum = clampf(drum, DRUM_MIN, DRUM_MAX)
	if camera != null:
		camera.rotation_degrees = Vector3(pitch, -yaw, 0)
		camera.fov = FOV


func _draw() -> void:
	if frame == null:
		return
	var centre := frame.position + LENS_CENTRE * frame.scale
	var radius := LENS_RADIUS * frame.scale.x
	var black := Color("080b09")
	draw_rect(Rect2(0, 0, maxf(centre.x - radius, 0), size.y), black)
	draw_rect(Rect2(centre.x + radius, 0, maxf(size.x - centre.x - radius, 0), size.y), black)
	draw_rect(Rect2(centre.x - radius, 0, radius * 2, maxf(centre.y - radius, 0)), black)
	draw_rect(Rect2(centre.x - radius, centre.y + radius, radius * 2, maxf(size.y - centre.y - radius, 0)), black)
	draw_arc(centre, radius * 1.25, 0, TAU, 128, black, radius * 0.5 + 3, true)
	begin_panel(false)
	# Layered, scuffed eyepiece surround and lens engravings.
	draw_arc(LENS_CENTRE, LENS_RADIUS + 15, 0, TAU, 128, Color("252b24"), 27, true)
	draw_arc(LENS_CENTRE, LENS_RADIUS + 27, 0, TAU, 128, BRASS.darkened(0.35), 4, true)
	draw_arc(LENS_CENTRE, LENS_RADIUS + 2, 0, TAU, 128, Color("b49a61"), 2, true)
	for i in 12:
		var a := TAU * i / 12.0
		screw(LENS_CENTRE + Vector2(cos(a), sin(a)) * (LENS_RADIUS + 16), 3)
	centered("TOWER NINE  /  OPTICAL RANGEFINDER", Vector2(358, 20), 564, 13, BRASS.lightened(0.5))
	_draw_reticle()
	plate(Rect2(128, 603, 960, 105), Color("202a23"), 5)
	for x in [140.0, 1076.0]:
		screw(Vector2(x, 616), 4)
		screw(Vector2(x, 695), 4)
	knob(RANGE_KNOB, 37, (drum - DRUM_MIN) / (DRUM_MAX - DRUM_MIN))
	legend("RANGE DRUM", Vector2(550, 640), 12, PAPER)
	legend("%04d m" % int(snappedf(drum, 10.0)), Vector2(550, 668), 23, AMBER)
	centered("HOLD TO TRAVERSE  /  WHEEL TURNS RANGE DRUM  /  MATCH THE TWO HALF-LINES", Vector2(168, 696), 875, 11, PAPER.darkened(0.2))


func _draw_reticle() -> void:
	var line := Color(0.07, 0.08, 0.065, 0.8)
	draw_line(LENS_CENTRE - Vector2(LENS_RADIUS, 0), LENS_CENTRE - Vector2(23, 0), line, 1.2)
	draw_line(LENS_CENTRE + Vector2(23, 0), LENS_CENTRE + Vector2(LENS_RADIUS, 0), line, 1.2)
	for i in range(-4, 5):
		if i == 0:
			continue
		var x := LENS_CENTRE.x + i * 50
		draw_line(Vector2(x, LENS_CENTRE.y - 4), Vector2(x, LENS_CENTRE.y + 4), line, 1)
	var gap := split_offset()
	draw_line(LENS_CENTRE - Vector2(0, LENS_RADIUS * 0.48), LENS_CENTRE - Vector2(0, 3), line, 2)
	draw_line(LENS_CENTRE + Vector2(gap, 3), LENS_CENTRE + Vector2(gap, LENS_RADIUS * 0.48), Color(0.6, 0.16, 0.1, 0.9), 2)
