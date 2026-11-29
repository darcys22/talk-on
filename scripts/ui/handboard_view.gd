class_name HandboardView
extends StationView
## Portrait paper texture on the real handboard. Observations flow down the
## page in the order written; individual rows can be rubbed out with a click.

const PAPER_SIZE := Vector2(900, 1210)
const CONTENT_TOP := 178.0
const PAPER_PHYSICAL_SIZE := Vector2(0.216, 0.290)
const REFERENCE_CARD_SIZE := Vector2(0.13, 0.09)

var _entries: VBoxContainer
var _page: VBoxContainer
var _scroll: ScrollContainer
var _notes: TextEdit
var _entry_signature := ""
var _card_guards: Dictionary = {}


func _ready() -> void:
	super._ready()
	mouse_filter = Control.MOUSE_FILTER_STOP
	Game.notepad_changed.connect(_refresh_entries)
	Game.data_card_changed.connect(_refresh_card_guard)
	_refresh_entries()
	_refresh_card_guard()


func _build() -> void:
	design_size = PAPER_SIZE
	make_text("FIELD NOTES", Rect2(48, 80, 804, 60), 42, INK)
	_scroll = ScrollContainer.new()
	_scroll.name = "FieldNotesPageScroll"
	_scroll.position = Vector2(48, CONTENT_TOP)
	_scroll.size = Vector2(804, PAPER_SIZE.y - CONTENT_TOP - 56.0)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	frame.add_child(_scroll)
	_scroll.get_v_scroll_bar().custom_minimum_size.x = 24
	_page = VBoxContainer.new()
	_page.name = "FlowingNotesPage"
	_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page.add_theme_constant_override("separation", 22)
	_scroll.add_child(_page)
	_entries = VBoxContainer.new()
	_entries.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_entries.add_theme_constant_override("separation", 10)
	_page.add_child(_entries)
	_notes = TextEdit.new()
	_notes.name = "FreehandNotes"
	_notes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notes.scroll_fit_content_height = true
	_notes.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_notes.add_theme_font_override("font", mono_font())
	_notes.add_theme_font_size_override("font_size", 40)
	_notes.add_theme_color_override("font_color", Color("303d45"))
	_notes.add_theme_color_override("caret_color", INK)
	var pencil_area := StyleBoxFlat.new()
	pencil_area.bg_color = Color.TRANSPARENT
	pencil_area.content_margin_left = 0
	pencil_area.content_margin_top = 0
	pencil_area.content_margin_right = 0
	pencil_area.content_margin_bottom = 0
	_notes.add_theme_stylebox_override("normal", pencil_area)
	_notes.add_theme_stylebox_override("focus", pencil_area)
	_notes.text_changed.connect(func() -> void: Game.set_field_notes(_notes.text.left(2000)))
	_notes.caret_changed.connect(_reveal_caret)
	_page.add_child(_notes)
	# The authored card is rendered above this paper by CardDrag. This invisible
	# guard prevents an unhandled card click from editing or erasing notes below.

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
	_layout_content()
	_refresh_card_guard()


func _card_design_rect(serial: int = -1) -> Rect2:
	var dimensions := REFERENCE_CARD_SIZE / PAPER_PHYSICAL_SIZE * PAPER_SIZE
	return Rect2(Game.card_offset("handboard", serial) * PAPER_SIZE - dimensions * 0.5, dimensions)


func reference_card_rect(serial: int = -1) -> Rect2:
	var physical := Game.get_data_card(serial)
	if physical.is_empty() or str(physical.mount) != "handboard": return Rect2()
	var rect := _card_design_rect(serial)
	var start := viewport_point(rect.position)
	return Rect2(start, viewport_point(rect.end) - start)


func _refresh_card_guard() -> void:
	if frame == null: return
	var mounted: Array[int] = []
	for serial: int in Game.data_card_serials():
		if str(Game.get_data_card(serial).mount) == "handboard": mounted.append(serial)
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
			if _notes.has_focus(): _notes.release_focus()
		var rect := _card_design_rect(serial)
		var guard := _card_guards[serial] as Control
		guard.position = rect.position
		guard.size = rect.size


func _layout_content() -> void:
	var readings_height := _entries.get_combined_minimum_size().y if not Game.recorded_entries.is_empty() else 0.0
	_entries.visible = not Game.recorded_entries.is_empty()
	# Recorded lines and free writing share the entire sheet. Longer content
	# continues below the paper instead of being trapped in a half-page pane.
	_notes.custom_minimum_size.y = maxf(240.0, _scroll.size.y - readings_height - (22.0 if _entries.visible else 0.0))


func _reveal_caret() -> void:
	if not _notes.has_focus(): return
	var caret_y := _notes.position.y + _notes.get_caret_draw_pos().y
	if caret_y < _scroll.scroll_vertical + 12:
		_scroll.scroll_vertical = int(maxf(caret_y - 12, 0))
	elif caret_y > _scroll.scroll_vertical + _scroll.size.y - 64:
		_scroll.scroll_vertical = int(caret_y - _scroll.size.y + 64)


func _reveal_entry(entry_id: int) -> void:
	var row := entry_control(entry_id)
	if row != null: _scroll.ensure_control_visible(row)


func _refresh_entries() -> void:
	if _entries == null:
		return
	var observations: Array = Game.recorded_entries
	var signature := str(observations)
	if signature == _entry_signature:
		return
	_entry_signature = signature
	for child in _entries.get_children():
		_entries.remove_child(child)
		child.queue_free()
	for observation: Dictionary in observations:
		_make_entry(observation)
	if not observations.is_empty():
		_reveal_entry.call_deferred(int(observations.back().id))


func _make_entry(observation: Dictionary) -> void:
	var row := PanelContainer.new()
	row.name = "RecordedEntry%d" % int(observation.id)
	row.custom_minimum_size = Vector2(0, 66)
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.tooltip_text = "Right-click to erase this recorded observation."
	var paper_row := StyleBoxFlat.new()
	paper_row.bg_color = Color.TRANSPARENT
	paper_row.content_margin_left = 2
	paper_row.content_margin_right = 2
	paper_row.content_margin_top = 8
	paper_row.content_margin_bottom = 8
	row.add_theme_stylebox_override("panel", paper_row)
	var value := Label.new()
	value.text = str(observation.get("text", ""))
	value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	value.add_theme_font_override("font", mono_font())
	value.add_theme_font_size_override("font_size", 40)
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
	draw_line(Vector2(48, 151), Vector2(852, 151), Color(0.28, 0.32, 0.23, 0.35), 1)
