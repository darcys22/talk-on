class_name Hud
extends Control
## The little that is always on screen: a dot, the interaction prompt, and
## radio chatter as text (standing in for voices until there is audio).

signal tool_requested(which: String)
signal mute_requested

const LINE_LIFE := 12.0
const MAX_LINES := 2

var prompt := ""
var show_crosshair := true
var show_log := true
var binoculars := false
var show_tools := false
var interaction_hot := false
var card_in_hand := false
var audio_muted := false
var rangefinder_available := false
var rangefinder_deployed := false
var rangefinder_optics := false

var _prompt_label: Label
var _log_label: Label
var _lines: Array = []
var _tools: GridContainer
var _audio_button: Button
var _card_label: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_label = _make_label(16)
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prompt_label.offset_left = 24.0
	_prompt_label.offset_right = -24.0
	_prompt_label.anchor_top = 1.0
	_prompt_label.anchor_bottom = 1.0
	_prompt_label.offset_top = -148.0
	_prompt_label.offset_bottom = -104.0
	_log_label = _make_label(15)
	_log_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_log_label.anchor_top = 0.55
	_log_label.offset_left = 24.0
	_log_label.offset_bottom = -90.0
	_log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log_label.anchor_right = 0.6
	Game.log_line.connect(_on_log_line)
	Game.mission_started.connect(func(_i: int) -> void: _lines.clear())
	_tools = GridContainer.new()
	_tools.columns = 5
	_tools.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tools.add_theme_constant_override("h_separation", 8)
	_tools.add_theme_constant_override("v_separation", 5)
	add_child(_tools)
	for item: String in ["map", "compass", "handboard", "binoculars", "rangefinder", "optics", "deploy"]:
		var button := Button.new()
		button.text = {"map": "MAP [M]", "compass": "COMPASS [C]", "handboard": "NOTES [TAB]", "rangefinder": "RANGEFINDER [F]", "binoculars": "BINOCULARS [B]", "optics": "LOOK THROUGH [V]", "deploy": "PLACE [P]"}[item]
		button.name = "Tool" + item.capitalize()
		button.set_meta("tool_id", item)
		button.custom_minimum_size = Vector2(132, 30)
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_override("font", StationView.mono_font())
		button.add_theme_font_size_override("font_size", 12)
		_style_tool(button)
		button.pressed.connect(func() -> void: tool_requested.emit(item))
		_tools.add_child(button)
	_audio_button = Button.new()
	_audio_button.custom_minimum_size = Vector2(104, 38)
	_audio_button.focus_mode = Control.FOCUS_NONE
	_audio_button.add_theme_font_override("font", StationView.mono_font())
	_audio_button.add_theme_font_size_override("font_size", 13)
	_style_tool(_audio_button)
	_audio_button.pressed.connect(func() -> void: mute_requested.emit())
	add_child(_audio_button)
	_card_label = _make_label(14)
	_card_label.text = "REFERENCE CARD IN HAND"
	_card_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_card_label.offset_left = 24
	_card_label.offset_bottom = -156


func _style_tool(button: Button) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.08, 0.10, 0.08, 0.94)
	normal.border_color = Color("79623f")
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(2)
	normal.content_margin_left = 12
	normal.content_margin_right = 12
	var hover: StyleBoxFlat = normal.duplicate()
	hover.bg_color = Color("343a2e")
	hover.border_color = Color("c5a76c")
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	button.add_theme_color_override("font_color", Color("d7c694"))


func _make_label(font_size: int) -> Label:
	var label := Label.new()
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", StationView.mono_font())
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color(0.95, 0.93, 0.85))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	label.add_theme_constant_override("outline_size", 6)
	add_child(label)
	return label


func _on_log_line(who: String, text: String) -> void:
	_lines.append({"text": "%s: %s" % [who, text], "age": 0.0})
	while _lines.size() > MAX_LINES:
		_lines.pop_front()


func _process(delta: float) -> void:
	_prompt_label.text = prompt
	_tools.visible = show_tools
	var sight := _tools.get_node("ToolOptics") as Button
	sight.visible = rangefinder_available
	sight.text = "LOWER [V]" if rangefinder_optics else "LOOK THROUGH [V]"
	var tripod := _tools.get_node("ToolDeploy") as Button
	tripod.visible = rangefinder_available or rangefinder_deployed
	tripod.disabled = not rangefinder_available
	tripod.text = "PICK UP [P]" if rangefinder_deployed else "PLACE [P]"
	_tools.position = Vector2(24, size.y - _tools.get_combined_minimum_size().y - 20)
	_audio_button.visible = show_tools
	_audio_button.position = Vector2(size.x - 130, 20)
	_audio_button.size = Vector2(106, 38)
	_audio_button.text = "SOUND OFF" if audio_muted else "SOUND ON"
	_card_label.visible = show_tools and card_in_hand
	var shown: PackedStringArray = []
	for line: Dictionary in _lines:
		if not Game.paused:
			line.age += delta
		if line.age < LINE_LIFE:
			shown.append(line.text)
	_log_label.text = "\n".join(shown) if show_log else ""
	queue_redraw()


func _draw() -> void:
	var centre := size * 0.5
	if binoculars:
		_draw_mask(centre, minf(size.x, size.y) * 0.46)
	elif show_crosshair:
		if interaction_hot:
			draw_arc(centre, 7, 0, TAU, 24, Color(0.94, 0.77, 0.42), 1.5)
		else:
			draw_circle(centre, 2.0, Color(1, 1, 1, 0.55))


## Blacks out everything outside a circle, for binoculars.
func _draw_mask(centre: Vector2, radius: float) -> void:
	var black := Color.BLACK
	draw_rect(Rect2(0, 0, centre.x - radius, size.y), black)
	draw_rect(Rect2(centre.x + radius, 0, size.x - centre.x - radius, size.y), black)
	draw_rect(Rect2(0, 0, size.x, centre.y - radius), black)
	draw_rect(Rect2(0, centre.y + radius, size.x, size.y - centre.y - radius), black)
	var ring := radius * 0.45
	draw_arc(centre, radius + ring * 0.5, 0.0, TAU, 96, black, ring + 2.0)
