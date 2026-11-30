class_name Hud
extends Control
## Tool controls, live radio activity and brief errors. Guidance stays on paper.

signal tool_requested(which: String)
signal mute_requested

var error_message := ""
var show_tools := false
var interaction_hot := false
var card_in_hand := false
var audio_muted := false
var rangefinder_available := false
var rangefinder_deployed := false
var rangefinder_optics := false
var radio_available := false
var transmitting := false
var mouse_transmitting := false
var transmit_slot := "A"
var ptt_binding := "E"
var ab_binding := "X"

var _error_label: Label
var _tools: GridContainer
var _audio_button: Button
var _card_label: Label
var _radio_label: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_error_label = _make_label(16)
	_error_label.name = "ErrorNotice"
	_error_label.add_theme_color_override("font_color", Color("f0b188"))
	_error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error_label.offset_left = 24.0
	_error_label.offset_right = -24.0
	_error_label.anchor_top = 1.0
	_error_label.anchor_bottom = 1.0
	_error_label.offset_top = -148.0
	_error_label.offset_bottom = -104.0
	_tools = GridContainer.new()
	_tools.columns = 6
	_tools.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tools.add_theme_constant_override("h_separation", 8)
	_tools.add_theme_constant_override("v_separation", 5)
	add_child(_tools)
	for item: String in ["map", "compass", "handboard", "binoculars", "rangefinder", "watch", "manual", "deploy"]:
		var button := Button.new()
		button.text = {"map": "MAP [M]", "compass": "COMPASS [C]", "handboard": "NOTES [TAB]", "rangefinder": "RANGEFINDER [R]", "binoculars": "BINOCULARS [B]", "watch": "WATCH [Q]", "manual": "MANUAL [N]", "deploy": "PLACE [P]"}[item]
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
	_radio_label = _make_label(14)
	_radio_label.offset_left = 24
	_radio_label.offset_top = 24
	_radio_label.offset_right = -160
	_radio_label.offset_bottom = 48
	_radio_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP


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


func _process(_delta: float) -> void:
	_error_label.text = error_message
	_error_label.visible = show_tools and error_message != ""
	_tools.visible = show_tools
	var rangefinder := _tools.get_node("ToolRangefinder") as Button
	rangefinder.text = "LEAVE RF [R]" if rangefinder_optics else ("USE RF [R]" if rangefinder_deployed else ("STOW RF [R]" if rangefinder_available else "RANGEFINDER [R]"))
	rangefinder.disabled = rangefinder_deployed and not rangefinder_available
	var tripod := _tools.get_node("ToolDeploy") as Button
	tripod.visible = rangefinder_available or rangefinder_deployed
	tripod.disabled = not rangefinder_available
	tripod.text = "PICK UP [P]" if rangefinder_deployed else "PLACE [P]"
	_tools.position = Vector2(24, size.y - _tools.get_combined_minimum_size().y - 20)
	_audio_button.visible = show_tools
	_audio_button.position = Vector2(size.x - 130, 20)
	_audio_button.size = Vector2(106, 38)
	_audio_button.text = "UNMUTE" if audio_muted else "MUTE"
	_audio_button.tooltip_text = "Enable game sound" if audio_muted else "Mute game sound"
	_card_label.visible = show_tools and card_in_hand
	_radio_label.visible = show_tools and (radio_available or transmitting)
	_radio_label.text = "TRANSMITTING %s — RELEASE %s TO SEND" % [transmit_slot, "MOUSE" if mouse_transmitting else ptt_binding] if transmitting else "RADIO %s / HOLD %s TO TALK / %s SWITCH A-B" % [transmit_slot, ptt_binding, ab_binding]
