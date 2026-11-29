class_name StationView
extends Control
## Shared physical-panel styling and responsive mouse coordinates.

signal exit_requested
signal action_requested(action: String)

const PAPER := Color("cbbd96")
const INK := Color("292a23")
const STEEL := Color("272d29")
const AMBER := Color("e7c988")
const BRASS := Color("947342")
const RED := Color("953f32")
const GREEN := Color("6d8060")
const PAPER_TEXTURE: Texture2D = preload("res://assets/ui/paper.svg")
const METAL_TEXTURE: Texture2D = preload("res://assets/ui/metal.svg")
const MONO_FONT: Font = preload("res://assets/ui/fonts/Cousine-Regular.ttf")
const DISPLAY_FONT: Font = preload("res://assets/ui/fonts/Cousine-Bold.ttf")

var design_size := Vector2(1120, 650)
var frame: Control
var in_world := false


static func mono_font() -> Font:
	return MONO_FONT


static func display_font() -> Font:
	return DISPLAY_FONT


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP if in_world else Control.MOUSE_FILTER_IGNORE
	frame = Control.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(frame)
	visible = false
	_build()
	resized.connect(_layout)
	_layout()


func _layout() -> void:
	if frame == null:
		return
	var margin := 0.0 if in_world else 28.0
	var factor := minf((size.x - margin) / design_size.x, (size.y - margin) / design_size.y)
	factor = clampf(factor, 0.3, 1.3)
	frame.scale = Vector2.ONE * factor
	frame.size = design_size
	frame.position = (size - design_size * factor) * 0.5
	queue_redraw()


func _build() -> void:
	pass


func opened() -> void:
	queue_redraw()


func handle_key(_key: int, _event: InputEventKey) -> void:
	pass


func handle_mouse(_event: InputEvent) -> void:
	pass


func _gui_input(event: InputEvent) -> void:
	if in_world:
		handle_mouse(event)


func panel_point(viewport_position: Vector2) -> Vector2:
	return frame.get_global_transform_with_canvas().affine_inverse() * viewport_position


func viewport_point(panel_position: Vector2) -> Vector2:
	return frame.get_global_transform_with_canvas() * panel_position


func begin_panel(dim_background: bool = true) -> void:
	if dim_background and not in_world:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.015, 0.02, 0.017, 0.42))
	draw_set_transform(frame.position, 0.0, frame.scale)


func plate(rect: Rect2, color: Color = STEEL, radius: int = 8) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color("0d100e")
	style.set_border_width_all(3)
	style.set_corner_radius_all(radius)
	style.shadow_color = Color(0, 0, 0, 0.65)
	style.shadow_size = 7
	style.shadow_offset = Vector2(0, 5)
	draw_style_box(style, rect)
	draw_texture_rect(METAL_TEXTURE, rect.grow(-4), false, Color(1, 1, 1, 0.22))
	draw_line(rect.position + Vector2(9, 5), rect.position + Vector2(rect.size.x - 9, 5), color.lightened(0.18), 2)


func paper(rect: Rect2) -> void:
	draw_rect(Rect2(rect.position + Vector2(5, 7), rect.size), Color(0, 0, 0, 0.4))
	draw_texture_rect(PAPER_TEXTURE, rect, false)
	draw_rect(rect, Color("74674d"), false, 1)


func screw(at: Vector2, radius: float = 4.5) -> void:
	draw_circle(at + Vector2(0, 1), radius + 1, Color("141915"))
	draw_circle(at, radius, Color("797a65"))
	draw_line(at + Vector2(-radius * 0.6, 1), at + Vector2(radius * 0.6, -1), Color("252b25"), 1.5)


func legend(value: String, at: Vector2, font_size: int = 16, color: Color = AMBER, width: float = -1.0) -> void:
	draw_string(mono_font(), at, value, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, color)


func centered(value: String, at: Vector2, width: float, font_size: int = 16, color: Color = AMBER) -> void:
	draw_string(mono_font(), at, value, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, color)


func dial(at: Vector2, radius: float, fraction: float, label_text: String = "", major_ticks: int = 10) -> void:
	draw_circle(at + Vector2(0, 4), radius + 7, Color("0a0c0b"))
	draw_circle(at, radius + 4, BRASS.darkened(0.25))
	draw_circle(at, radius, PAPER.darkened(0.08))
	for i in major_ticks * 5 + 1:
		var angle := lerpf(PI * 0.8, PI * 2.2, float(i) / float(major_ticks * 5))
		var radial := Vector2(cos(angle), sin(angle))
		var major := i % 5 == 0
		draw_line(at + radial * (radius - (12.0 if major else 7.0)), at + radial * (radius - 3.0), INK, 1.5 if major else 1.0)
	var needle_angle := lerpf(PI * 0.8, PI * 2.2, clampf(fraction, 0, 1))
	var needle := Vector2(cos(needle_angle), sin(needle_angle))
	draw_line(at - needle * 9, at + needle * radius * 0.72, RED, 3)
	draw_circle(at, 5, INK)
	if not label_text.is_empty():
		centered(label_text, at + Vector2(-radius, radius * 0.57), radius * 2, 12, INK)


func knob(at: Vector2, radius: float, fraction: float) -> void:
	draw_circle(at + Vector2(1, 5), radius + 5, Color("090c0a"))
	draw_circle(at, radius + 3, BRASS.darkened(0.1))
	draw_circle(at, radius, Color("151b18"))
	for i in 32:
		var angle := TAU * i / 32.0
		var v := Vector2(cos(angle), sin(angle))
		draw_line(at + v * (radius - 5), at + v * radius, Color("42483d"), 1.5)
	var angle := lerpf(PI * 0.75, PI * 2.25, clampf(fraction, 0, 1))
	var v := Vector2(cos(angle), sin(angle))
	draw_circle(at, radius * 0.66, Color("252a25"))
	draw_line(at + v * radius * 0.35, at + v * radius * 0.81, PAPER, 3)


func make_button(value: String, rect: Rect2, callback: Callable, color: Color = STEEL, small: bool = false) -> Button:
	var button := Button.new()
	button.text = value
	button.position = rect.position
	button.size = rect.size
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", mono_font())
	button.add_theme_font_size_override("font_size", 13 if small else 16)
	button.add_theme_color_override("font_color", PAPER.lightened(0.14))
	button.add_theme_color_override("font_hover_color", Color("fff0bd"))
	button.add_theme_color_override("font_disabled_color", Color("777b6a"))
	for state: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = color
		if state == "hover":
			style.bg_color = color.lightened(0.12)
		elif state == "pressed":
			style.bg_color = color.darkened(0.2)
		elif state == "disabled":
			style.bg_color = color.darkened(0.14)
		style.border_color = BRASS if state in ["hover", "focus"] else Color("101510")
		style.set_border_width_all(2)
		style.set_corner_radius_all(4)
		style.shadow_size = 0 if state == "pressed" else 3
		style.shadow_offset = Vector2(0, 2)
		style.shadow_color = Color(0, 0, 0, 0.45)
		button.add_theme_stylebox_override(state, style)
	button.pressed.connect(func() -> void:
		click_sound()
		callback.call()
	)
	frame.add_child(button)
	return button


func leave_button(rect: Rect2 = Rect2(930, 590, 160, 40)) -> Button:
	var button := make_button("STEP AWAY", rect, func() -> void: exit_requested.emit(), STEEL, true)
	button.visible = not in_world
	return button


func make_text(value: String, rect: Rect2, font_size: int = 18, color: Color = PAPER) -> Label:
	var label := Label.new()
	label.text = value
	label.position = rect.position
	label.size = rect.size
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", mono_font())
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	frame.add_child(label)
	return label


func click_sound() -> void:
	var sound := get_node_or_null("/root/Sound")
	if sound != null and sound.has_method("click"):
		sound.call("click")


## Kept for compatibility with simple extension views.
func make_panel(panel_size: Vector2, background: Color, text_color: Color, font_size: int = 18) -> Label:
	design_size = panel_size
	var panel := Panel.new()
	panel.size = panel_size
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = background
	panel.add_theme_stylebox_override("panel", style)
	frame.add_child(panel)
	return make_text("", Rect2(Vector2(28, 22), panel_size - Vector2(56, 44)), font_size, text_color)


static func bar(value: float, width: int = 10) -> String:
	var filled := clampi(int(round(value * width)), 0, width)
	return "#".repeat(filled) + "-".repeat(width - filled)
