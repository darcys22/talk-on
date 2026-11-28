class_name HandboardView
extends StationView
## A writable field worksheet. Readings are copied deliberately, one at a time.

var _frame: Control
var _readings: Label
var _status: Label
var _notes: TextEdit


func _build() -> void:
	_frame = Control.new()
	_frame.size = Vector2(900, 620)
	add_child(_frame)
	var board := StyleBoxFlat.new()
	board.bg_color = Color("33271d")
	board.border_color = Color("9d7441")
	board.set_border_width_all(7)
	board.set_corner_radius_all(10)
	var backing := Panel.new()
	backing.size = _frame.size
	backing.add_theme_stylebox_override("panel", board)
	_frame.add_child(backing)
	var sheet := TextureRect.new()
	sheet.texture = PAPER_TEXTURE
	sheet.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sheet.position = Vector2(24, 25)
	sheet.size = Vector2(852, 570)
	sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(sheet)
	var clip := Panel.new()
	clip.position = Vector2(360, 9)
	clip.size = Vector2(180, 27)
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var clip_style := StyleBoxFlat.new()
	clip_style.bg_color = Color("a38a56")
	clip_style.border_color = Color("544633")
	clip_style.set_border_width_all(3)
	clip_style.set_corner_radius_all(5)
	clip.add_theme_stylebox_override("panel", clip_style)
	_frame.add_child(clip)
	_label("TOWER NINE / FIELD HANDBOARD", Vector2(54, 45), Vector2(790, 40), 27)
	_label("OBSERVE  /  WRITE  /  PLOT  /  PRINT  /  CLIP", Vector2(56, 89), Vector2(790, 25), 14)
	_label("COPIED READINGS", Vector2(56, 145), Vector2(300, 30), 18)
	_readings = _label("", Vector2(56, 185), Vector2(330, 220), 20)
	_status = _label("", Vector2(56, 414), Vector2(325, 125), 15)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label("PENCIL NOTES", Vector2(420, 145), Vector2(350, 30), 18)
	_notes = TextEdit.new()
	_notes.position = Vector2(420, 184)
	_notes.size = Vector2(400, 340)
	_notes.placeholder_text = "Write landmarks, corrections, reminders..."
	_notes.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_notes.add_theme_font_override("font", mono_font())
	_notes.add_theme_font_size_override("font_size", 18)
	_notes.add_theme_color_override("font_color", Color("303d45"))
	_notes.add_theme_color_override("font_placeholder_color", Color("777361"))
	var paper := StyleBoxFlat.new()
	paper.bg_color = Color("dfd2b4")
	paper.border_color = Color("ad9e80")
	paper.set_border_width_all(1)
	_notes.add_theme_stylebox_override("normal", paper)
	_notes.add_theme_stylebox_override("focus", paper)
	_notes.text_changed.connect(_save_notes)
	_frame.add_child(_notes)
	_button("READ COMPASS", Rect2(52, 550, 215, 38), func() -> void: action_requested.emit("compass"))
	_button("USE RANGEFINDER", Rect2(280, 550, 235, 38), func() -> void: action_requested.emit("scope"))
	_button("LOWER HANDBOARD", Rect2(550, 550, 275, 38), func() -> void: exit_requested.emit())


func _process(_delta: float) -> void:
	if not visible:
		return
	var factor := minf(size.x / 950.0, size.y / 670.0)
	_frame.scale = Vector2.ONE * factor
	_frame.position = (size - _frame.size * factor) * 0.5
	var notes: Dictionary = Game.notepad
	var lines: PackedStringArray = []
	lines.append("BEARING  %s" % ("%05.1f deg" % float(notes.bearing) if notes.has("bearing") else "-- not recorded"))
	lines.append("")
	lines.append("RANGE    %s" % ("%d m" % int(notes.range) if notes.has("range") else "-- not recorded"))
	lines.append("")
	lines.append("AIR SET  %s" % str(notes.get("radio_set", "-- not recorded")))
	lines.append("FREQ     %s" % ("%.3f MHz" % float(notes.frequency) if notes.has("frequency") else "-- not recorded"))
	lines.append("")
	lines.append("GRID     %s" % str(Game.card.get("grid", "-- plot on table")))
	_readings.text = "\n".join(lines)
	if _notes.text != Game.field_notes_text and not _notes.has_focus():
		_notes.text = Game.field_notes_text
	if Game.card_inserted:
		_status.text = "Strike card is clipped to the radio. Read it and set the dials manually."
	elif Game.card_carried:
		_status.text = "Printed strike card in hand. Take it to the radio and clip it in place."
	elif not Game.printed_card.is_empty():
		_status.text = "Strike card printed. Collect it from the wall printer's output tray."
	else:
		_status.text = Game.card_status if Game.card_status != "" else "Copy your readings and air frequency. Plot the grid on the table, then use the wall printer to make a strike card."


func _save_notes() -> void:
	Game.set_field_notes(_notes.text.left(1400))


func _label(value: String, at: Vector2, dimensions: Vector2, font_size: int) -> Label:
	var label := Label.new()
	label.text = value
	label.position = at
	label.size = dimensions
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", mono_font())
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color("2c332c"))
	_frame.add_child(label)
	return label


func _button(value: String, rect: Rect2, callback: Callable) -> void:
	var button := Button.new()
	button.text = value
	button.position = rect.position
	button.size = rect.size
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override("font", mono_font())
	button.add_theme_font_size_override("font_size", 15)
	for state: String in ["normal", "hover", "pressed"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("41483b").lightened(0.12 if state == "hover" else 0.0).darkened(0.12 if state == "pressed" else 0.0)
		style.border_color = Color("a8915d")
		style.set_border_width_all(2)
		style.set_corner_radius_all(3)
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", Color("e1d3af"))
	button.add_theme_color_override("font_hover_color", Color("fff1cc"))
	button.pressed.connect(callback)
	_frame.add_child(button)
