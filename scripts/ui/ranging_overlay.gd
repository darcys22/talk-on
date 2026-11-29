class_name RangingOverlay
extends Control
## The edges and engravings of real optics. The valley is still rendered by
## the player's 3D camera; this surface never captures the pointer.

const FONT: Font = preload("res://assets/ui/fonts/Cousine-Regular.ttf")
const INK := Color(0.09, 0.13, 0.10, 0.83)
const LIGHT := Color(0.84, 0.86, 0.71, 0.85)
const EYECUP := Color(0.012, 0.016, 0.012, 1.0)
const OPTICAL_MASK: Shader = preload("res://scripts/ui/optical_mask.gdshader")

var tool: RangingTool
var _optical_edge: ColorRect


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_optical_edge = ColorRect.new()
	_optical_edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_optical_edge.show_behind_parent = true
	_optical_edge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var material := ShaderMaterial.new()
	material.shader = OPTICAL_MASK
	_optical_edge.material = material
	add_child(_optical_edge)
	visible = false


func _process(_delta: float) -> void:
	visible = tool != null and tool.optics_active
	_optical_edge.visible = visible and tool.equipped != "binoculars"
	if visible:
		(_optical_edge.material as ShaderMaterial).set_shader_parameter("aperture_half", aperture_bounds(size).size / size * .5)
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
		_draw_rangefinder(centre, scale)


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


## Shared by the etched display and optical input; no parallel hitbox arithmetic.
static func aperture_bounds(view_size: Vector2) -> Rect2:
	var extent := Vector2(minf(view_size.x * .88, view_size.y * 1.60), view_size.y * .84)
	return Rect2((view_size - extent) * .5, extent)


static func readout_layout(view_size: Vector2) -> Dictionary:
	var bounds := aperture_bounds(view_size)
	var scale := minf(view_size.x / 1280.0, view_size.y / 720.0)
	var cells := {}
	var fields := ["azimuth", "range", "elevation"]
	for index in fields.size():
		var width := bounds.size.x * .18
		var x := bounds.position.x + bounds.size.x * (.31 + index * .19)
		cells[fields[index]] = Rect2(x - width * .5, bounds.position.y + 4 * scale, width, 62 * scale)
	return cells


static func reading_at(pointer: Vector2, view_size: Vector2) -> String:
	var cells := readout_layout(view_size)
	for field: String in cells:
		if (cells[field] as Rect2).has_point(pointer): return field
	return ""


func _draw_rangefinder(centre: Vector2, scale: float) -> void:
	var bounds := aperture_bounds(size)
	var outer := bounds.size.y * .395
	var inner := bounds.size.y * .19
	var etched := Color(.055, .075, .045, .56)
	for radius in [outer, inner]:
		draw_arc(centre, radius, 0, TAU, 192, Color(.87, .89, .76, .16), 1.5 * scale, true)
		draw_arc(centre, radius, 0, TAU, 192, etched, maxf(.65, .70 * scale), true)
	var spacing := outer / 6.0
	for side: float in [-1.0, 1.0]:
		_reticle_line(centre + Vector2(side * 7 * scale, 0), centre + Vector2(side * outer * 1.36, 0), scale)
	for index in range(-8, 9):
		if index != 0:
			var half_tick := (6.0 if absi(index) % 2 == 0 else 4.0) * scale
			var at := centre + Vector2(index * spacing, 0)
			_reticle_line(at - Vector2(0, half_tick), at + Vector2(0, half_tick), scale)
	for index in range(-6, 7):
		if index == 0: continue
		var at := centre + Vector2(0, index * spacing)
		_reticle_line(at - Vector2(6 * scale, 0), at + Vector2(6 * scale, 0), scale)
	# The upper stroke is fixed. Turn the manual drum until the lower stroke
	# coincides with it; its subdued offset is the original ranging mechanic.
	var offset := tool.split_offset() * scale
	_reticle_line(centre - Vector2(0, 23 * scale), centre - Vector2(0, 5 * scale), scale)
	_reticle_line(centre + Vector2(offset, 5 * scale), centre + Vector2(offset, 23 * scale), scale, Color(.39, .13, .07, .72))
	var reading := tool.measurement_snapshot()
	var cells := readout_layout(size)
	var red := Color(.90, .28, .17, .99)
	for field: String in ["azimuth", "range", "elevation"]:
		var cell: Rect2 = cells[field]
		var midpoint := Vector2(cell.get_center().x, cell.position.y)
		_optical_text(str(reading.text[field]), midpoint + Vector2(0, 29 * scale), 28 * scale, red)
		_optical_text(str({"azimuth":"AZT", "range":"RNG", "elevation":"ELE"}[field]), midpoint + Vector2(0, 50 * scale), 14 * scale, Color(.16, .18, .12, .99))
	_optical_text("MODE", Vector2(bounds.position.x + 60 * scale, centre.y + 6 * scale), 17 * scale, INK)
	_optical_text("VIS", Vector2(bounds.position.x + 107 * scale, centre.y + 6 * scale), 18 * scale, red)
	_optical_text("%.1fx" % tool.optical_magnification(), Vector2(bounds.end.x - 75 * scale, centre.y + 6 * scale), 20 * scale, red)
	_optical_text("WHEEL ZOOM  /  CTRL+WHEEL 25m  /  SHIFT+WHEEL 1m", centre + Vector2(0, bounds.size.y * .415), 11 * scale, Color(.16, .18, .12, .99))


func _reticle_line(a: Vector2, b: Vector2, scale: float, ink: Color = Color(.055, .075, .045, .56)) -> void:
	draw_line(a, b, Color(.87, .89, .76, .17), maxf(1.1, scale * 1.5), true)
	draw_line(a, b, ink, maxf(.65, scale * .7), true)


func _optical_text(value: String, baseline: Vector2, font_size: float, color: Color) -> void:
	var pixels := maxi(9, int(round(font_size)))
	var dimensions := FONT.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels)
	var at := baseline - Vector2(dimensions.x * .5, 0)
	# Illuminated red ink has a dark cut edge. Dark legends have one warm lower
	# bevel, so the same small engraving remains legible over night and daylight.
	if color.r > .4:
		draw_string_outline(FONT, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, 1, Color(.015,.018,.012,.80))
	else:
		draw_string(FONT, at + Vector2(0, 1), value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, Color(.90,.88,.71,.78))
	draw_string(FONT, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)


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
