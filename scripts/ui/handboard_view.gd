class_name HandboardView
extends StationView
## Portrait paper texture on the real handboard. Observations flow down the
## page in the order written; individual rows can be rubbed out with a click.

const PAPER_SIZE := Vector2(900, 1210)

var _entries: VBoxContainer
var _empty: Label
var _notes: TextEdit
var _status: Label
var _entry_signature := ""


func _ready() -> void:
	super._ready()
	mouse_filter = Control.MOUSE_FILTER_STOP
	Game.notepad_changed.connect(_refresh_entries)
	_refresh_entries()


func _build() -> void:
	design_size = PAPER_SIZE
	make_text("TOWER NINE", Rect2(44, 35, 610, 57), 48, INK)
	make_text("FIELD HANDBOARD / OBSERVATIONS", Rect2(46, 96, 806, 39), 29, INK)
	make_text("Click instrument readings to write them here.\nRight-click a recorded row to erase it.", Rect2(46, 149, 806, 68), 29, INK)
	var lower := make_button("LOWER", Rect2(690, 38, 164, 46), func() -> void: exit_requested.emit(), Color("655d44"), true)
	lower.name = "LowerHandboardButton"
	lower.add_theme_font_size_override("font_size", 28)
	lower.tooltip_text = "Lower the board. Tab also raises and lowers it."
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(44, 235)
	scroll.size = Vector2(812, 474)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	frame.add_child(scroll)
	_entries = VBoxContainer.new()
	_entries.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_entries.add_theme_constant_override("separation", 9)
	scroll.add_child(_entries)
	_empty = Label.new()
	_empty.text = "No readings written yet.\n\nClick the compass, range drum,\nradio frequency or a plotted line."
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty.add_theme_font_override("font", mono_font())
	_empty.add_theme_font_size_override("font_size", 38)
	_empty.add_theme_color_override("font_color", INK.lightened(0.2))
	_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_entries.add_child(_empty)
	make_text("PENCIL NOTES", Rect2(46, 752, 806, 46), 34, INK)
	_notes = TextEdit.new()
	_notes.name = "FreehandNotes"
	_notes.position = Vector2(44, 809)
	_notes.size = Vector2(812, 296)
	_notes.placeholder_text = "Landmarks, corrections, reminders..."
	_notes.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_notes.add_theme_font_override("font", mono_font())
	_notes.add_theme_font_size_override("font_size", 42)
	_notes.add_theme_color_override("font_color", Color("303d45"))
	_notes.add_theme_color_override("font_placeholder_color", Color("777361"))
	_notes.add_theme_color_override("caret_color", INK)
	var pencil_area := StyleBoxFlat.new()
	pencil_area.bg_color = Color(0.88, 0.84, 0.72, 0.40)
	pencil_area.border_color = Color("aa9d7f")
	pencil_area.set_border_width_all(1)
	pencil_area.content_margin_left = 14
	pencil_area.content_margin_top = 12
	pencil_area.content_margin_right = 14
	_notes.add_theme_stylebox_override("normal", pencil_area)
	_notes.add_theme_stylebox_override("focus", pencil_area)
	_notes.text_changed.connect(func() -> void: Game.set_field_notes(_notes.text.left(2000)))
	frame.add_child(_notes)
	_status = make_text("", Rect2(46, 1130, 808, 67), 26, INK)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _layout() -> void:
	if frame == null:
		return
	var factor := minf(size.x / design_size.x, size.y / design_size.y)
	frame.size = design_size
	frame.scale = Vector2.ONE * factor
	frame.position = (size - design_size * factor) * 0.5
	queue_redraw()


func _process(_delta: float) -> void:
	if not visible:
		return
	_refresh_entries()
	if _notes.text != Game.field_notes_text and not _notes.has_focus():
		_notes.text = Game.field_notes_text
	if Game.card_carried:
		_status.text = "Reference card in hand. Pin it beside the map or radio if useful."
	elif not str(Game.card_mount).is_empty():
		_status.text = "Optional paper reference: " + str(Game.card_mount).to_upper()
	else:
		_status.text = "Optional reference cards can be printed at the small card table."


func _refresh_entries() -> void:
	if _entries == null:
		return
	var observations: Array = Game.recorded_entries
	var signature := str(observations)
	if signature == _entry_signature:
		return
	_entry_signature = signature
	for child in _entries.get_children():
		if child != _empty:
			_entries.remove_child(child)
			child.queue_free()
	_empty.visible = observations.is_empty()
	for observation: Dictionary in observations:
		_make_entry(observation)


func _make_entry(observation: Dictionary) -> void:
	var row := PanelContainer.new()
	row.name = "RecordedEntry%d" % int(observation.id)
	row.custom_minimum_size = Vector2(0, 96)
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.tooltip_text = "Right-click to erase this recorded observation."
	var paper_row := StyleBoxFlat.new()
	paper_row.bg_color = Color(0.90, 0.86, 0.73, 0.44)
	paper_row.border_color = Color(0.39, 0.39, 0.29, 0.28)
	paper_row.border_width_bottom = 1
	paper_row.content_margin_left = 14
	paper_row.content_margin_right = 14
	paper_row.content_margin_top = 13
	paper_row.content_margin_bottom = 13
	row.add_theme_stylebox_override("panel", paper_row)
	var value := Label.new()
	value.text = str(observation.get("text", ""))
	value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	value.add_theme_font_override("font", display_font())
	value.add_theme_font_size_override("font_size", 42)
	value.add_theme_color_override("font_color", Color("2e3b40"))
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(value)
	row.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			row.accept_event()
			Game.remove_recorded_entry(int(observation.id))
			var sound := get_node_or_null("/root/Sound")
			if sound != null:
				sound.paper()
	)
	_entries.add_child(row)


func entry_control(entry_id: int) -> Control:
	return _entries.get_node_or_null("RecordedEntry%d" % entry_id)


func _draw() -> void:
	if frame == null:
		return
	begin_panel(false)
	paper(Rect2(Vector2.ZERO, PAPER_SIZE))
	for y in [217.0, 732.0, 1119.0]:
		draw_line(Vector2(44, y), Vector2(856, y), Color("81775c"), 1.5)
	for y in range(849, 1105, 41):
		draw_line(Vector2(60, y), Vector2(839, y), Color(0.28, 0.35, 0.33, 0.14), 1)
