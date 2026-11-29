class_name RangingOverlay
extends Control
## The edges and engravings of real optics. The valley is still rendered by
## the player's 3D camera; this surface never captures the pointer.

const FONT: Font = preload("res://assets/ui/fonts/Cousine-Regular.ttf")
const INK := Color(0.09, 0.13, 0.10, 0.83)
const LIGHT := Color(0.84, 0.86, 0.71, 0.85)
const EYECUP := Color(0.012, 0.016, 0.012, 1.0)

var tool: RangingTool


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func _process(_delta: float) -> void:
	visible = tool != null and tool.optics_active
	if visible:
		queue_redraw()


func _draw() -> void:
	if tool == null or not tool.optics_active:
		return
	var centre := size * 0.5
	var radius := minf(size.y * 0.42, size.x * 0.28)
	var scale := minf(size.x / 1280.0, size.y / 720.0)
	if tool.equipped == "binoculars":
		_draw_binoculars(centre, radius, scale)
	else:
		_draw_rangefinder(centre, radius, scale)


func _mask(centre: Vector2, outline: PackedVector2Array) -> void:
	# A ring of quads leaves the optical aperture open to the actual 3D view.
	# Its radial construction also handles the overlapping binocular eyepieces.
	var far := size.length() * 2.0
	for index in outline.size() - 1:
		var a := outline[index]
		var b := outline[index + 1]
		var outer_a := centre + (a - centre).normalized() * far
		var outer_b := centre + (b - centre).normalized() * far
		draw_colored_polygon(PackedVector2Array([a, b, outer_b, outer_a]), EYECUP)
	draw_polyline(outline, Color(0.028, 0.035, 0.026), 8.0, true)
	draw_polyline(outline, Color(0.20, 0.23, 0.17, 0.7), 1.1, true)


func _circle(centre: Vector2, radius: float) -> PackedVector2Array:
	var outline := PackedVector2Array()
	for index in 193:
		var angle := TAU * index / 192.0
		outline.append(centre + Vector2(cos(angle), sin(angle)) * radius)
	return outline


func _draw_rangefinder(centre: Vector2, radius: float, scale: float) -> void:
	_mask(centre, _circle(centre, radius))
	var spacing := radius / 6.0
	_engraved_line(centre - Vector2(radius * 0.88, 0), centre - Vector2(23 * scale, 0), scale)
	_engraved_line(centre + Vector2(23 * scale, 0), centre + Vector2(radius * 0.88, 0), scale)
	for index in range(-5, 6):
		if index == 0:
			continue
		var at := centre + Vector2(index * spacing, 0)
		var height := (8.0 if absi(index) % 2 == 0 else 4.0) * scale
		_engraved_line(at - Vector2(0, height), at + Vector2(0, height), scale)
	var gap := clampf(tool.split_offset(), -250.0, 250.0) * scale
	_engraved_line(centre - Vector2(0, radius * 0.62), centre - Vector2(0, 4 * scale), scale * 1.5)
	var lower := centre + Vector2(gap, 0)
	_engraved_line(lower + Vector2(0, 4 * scale), lower + Vector2(0, radius * 0.62), scale * 1.5, Color(0.40, 0.15, 0.10, 0.88))
	_text("COINCIDENCE / METRES", centre + Vector2(0, -radius * 0.82), 12 * scale, INK)
	_text("DRUM  %04d m" % int(round(tool.drum)), centre + Vector2(0, radius * 0.81), 21 * scale, INK)
	_text("WHEEL FOCUSES  /  CLICK READING TO NOTE  /  V LOWER", Vector2(centre.x, maxf(18 * scale, centre.y - radius - 20 * scale)), 13 * scale, LIGHT)


func _draw_binoculars(centre: Vector2, radius: float, scale: float) -> void:
	var half_separation := radius * 0.43
	var alpha := acos(half_separation / radius)
	var outline := PackedVector2Array()
	for index in 97:
		var angle := lerpf(alpha, TAU - alpha, float(index) / 96.0)
		outline.append(centre - Vector2(half_separation, 0) + Vector2(cos(angle), sin(angle)) * radius)
	for index in 97:
		var angle := lerpf(PI + alpha, TAU + PI - alpha, float(index) / 96.0)
		outline.append(centre + Vector2(half_separation, 0) + Vector2(cos(angle), sin(angle)) * radius)
	outline.append(outline[0])
	_mask(centre, outline)
	var pixels_per_radian := size.y * 0.5 / tan(deg_to_rad(12.0 * 0.5))
	var spacing := pixels_per_radian * 0.01  # Ten milliradians between ticks.
	_engraved_line(centre - Vector2(spacing * 5.2, 0), centre + Vector2(spacing * 5.2, 0), scale)
	for index in range(-5, 6):
		var height := (11.0 if absi(index) % 2 == 0 else 6.0) * scale
		var at := centre + Vector2(index * spacing, 0)
		_engraved_line(at - Vector2(0, height), at + Vector2(0, height), scale)
		if index != 0 and absi(index) % 2 == 0:
			_text(str(absi(index) * 10), at + Vector2(0, 29 * scale), 13 * scale, INK)
	_engraved_line(centre - Vector2(0, spacing * 1.4), centre + Vector2(0, spacing * 1.4), scale)
	# 1.8 m stadiametric bracket at the current manual estimate. Twelve-degree
	# binocular optics use the same vertical image scale as the 3D camera.
	var estimate := maxf(tool.binocular_range, 50.0)
	var bracket_height := 1.8 / estimate * pixels_per_radian
	var foot := centre + Vector2(radius * 0.64, radius * 0.36)
	var head := foot - Vector2(0, bracket_height)
	_engraved_line(foot - Vector2(22 * scale, 0), foot + Vector2(22 * scale, 0), scale)
	_engraved_line(head - Vector2(17 * scale, 0), head + Vector2(17 * scale, 0), scale)
	_engraved_line(foot + Vector2(26 * scale, 0), head + Vector2(26 * scale, 0), scale)
	_text("1.8 m", foot + Vector2(0, 25 * scale), 14 * scale, INK)
	_text("ESTIMATE  %04d m" % int(round(tool.binocular_range)), centre + Vector2(0, radius * 0.77), 20 * scale, INK)
	_text("MIL SCALE  /  WHEEL SETS ESTIMATE  /  CLICK READING TO NOTE  /  V LOWER", Vector2(centre.x, maxf(18 * scale, centre.y - radius - 20 * scale)), 12 * scale, LIGHT)


func _engraved_line(a: Vector2, b: Vector2, width: float, color: Color = INK) -> void:
	draw_line(a, b, Color(0.88, 0.90, 0.77, 0.30), maxf(width + 1.0, 1.5), true)
	draw_line(a, b, color, maxf(width, 0.7), true)


func _text(value: String, baseline: Vector2, font_size: float, color: Color) -> void:
	var pixels := maxi(9, int(round(font_size)))
	var dimensions := FONT.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels)
	var at := baseline - Vector2(dimensions.x * 0.5, 0)
	var outline := Color(0.92, 0.94, 0.80, 0.95) if color.get_luminance() < 0.45 else Color(0.02, 0.03, 0.02, 0.95)
	var stroke := maxi(1, int(round(float(pixels) / 20.0)))
	draw_string_outline(FONT, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, stroke, outline)
	draw_string(FONT, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)
