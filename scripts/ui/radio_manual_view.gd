class_name RadioManualView
extends StationView
## One facing page of the held, authored operator's manual.

const BOOK_PATH := "res://data/radio_manual.json"
var page_index := 0
var pages: Array = []
var _section: Label
var _title: Label
var _body: RichTextLabel
var _number: Label
var _turn: Button


func _build() -> void:
	design_size = Vector2(640, 840)
	var document: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(BOOK_PATH))
	pages = document.pages
	_section = make_text("", Rect2(38, 30, 564, 32), 22, INK)
	_title = make_text("", Rect2(38, 82, 564, 95), 40, INK)
	_title.add_theme_font_override("font", display_font())
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body = RichTextLabel.new()
	_body.position = Vector2(38, 191)
	_body.size = Vector2(564, 553)
	_body.scroll_active = false
	_body.selection_enabled = false
	_body.add_theme_font_override("normal_font", mono_font())
	_body.add_theme_font_size_override("normal_font_size", 30)
	_body.add_theme_color_override("default_color", INK)
	_body.add_theme_constant_override("normal_line_separation", 5)
	frame.add_child(_body)
	_number = make_text("", Rect2(245, 781, 150, 35), 24, INK)
	_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var right := page_index % 2 == 1
	_turn = make_button("TURN >" if right else "< BACK", Rect2(430 if right else 30, 773, 180, 48), func() -> void: action_requested.emit("manual_next" if right else "manual_previous"), Color("7b6d4e"))
	_turn.name = "ManualNextPage" if right else "ManualPreviousPage"
	_turn.add_theme_font_size_override("font_size", 24)
	set_page(page_index)


func set_page(index: int) -> void:
	page_index = index
	if _body == null or pages.is_empty(): return
	var page: Dictionary = pages[clampi(index, 0, pages.size() - 1)]
	_section.text = str(page.section).to_upper()
	_title.text = str(page.title)
	_body.text = str(page.body)
	_number.text = "%02d / %02d" % [index + 1, pages.size()]
	_turn.disabled = index >= pages.size() - 1 if index % 2 == 1 else index == 0
	queue_redraw()


func _draw() -> void:
	if frame == null: return
	begin_panel(false)
	draw_rect(Rect2(Vector2.ZERO, design_size), Color("eadcb9"))
	draw_texture_rect(PAPER_TEXTURE, Rect2(Vector2.ZERO, design_size), false, Color(1, 1, 1, 0.32))
	draw_line(Vector2(38, 65), Vector2(602, 65), BRASS, 2.0)
	draw_line(Vector2(38, 759), Vector2(602, 759), BRASS, 1.0)
