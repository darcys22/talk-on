class_name CompassView
extends StationView
## Controls around the imported handheld compass; its needle is the readout.

var _caption: Label
var _write: Button
var _lower: Button


func _build() -> void:
	_caption = Label.new()
	_caption.text = "LENSATIC COMPASS\nRead your bearing at the fixed red index. The red needle points north."
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.add_theme_font_override("font", mono_font())
	_caption.add_theme_font_size_override("font_size", 19)
	_caption.add_theme_color_override("font_color", PAPER)
	_caption.add_theme_constant_override("outline_size", 4)
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_caption)
	_write = Button.new()
	_write.text = "WRITE BEARING ON HANDBOARD"
	_write.pressed.connect(func() -> void: action_requested.emit("write_bearing"))
	_lower = Button.new()
	_lower.text = "LOWER COMPASS"
	_lower.pressed.connect(func() -> void: exit_requested.emit())
	for button in [_write, _lower]:
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_override("font", mono_font())
		button.add_theme_font_size_override("font_size", 16)
		for state: String in ["normal", "hover", "pressed"]:
			var style := StyleBoxFlat.new()
			style.bg_color = Color("303c35").lightened(0.12 if state == "hover" else 0.0).darkened(0.12 if state == "pressed" else 0.0)
			style.border_color = BRASS
			style.set_border_width_all(2)
			style.set_corner_radius_all(3)
			button.add_theme_stylebox_override(state, style)
		button.add_theme_color_override("font_color", PAPER)
		button.add_theme_color_override("font_hover_color", Color("fff1cc"))
		add_child(button)


func _process(_delta: float) -> void:
	if not visible:
		return
	_caption.position = Vector2(0, size.y * 0.13)
	_caption.size = Vector2(size.x, 80)
	_write.size = Vector2(minf(380, size.x - 32), 48)
	_write.position = Vector2((size.x - _write.size.x) * 0.5, size.y - 126)
	_lower.size = Vector2(minf(230, size.x - 32), 40)
	_lower.position = Vector2((size.x - _lower.size.x) * 0.5, size.y - 68)
