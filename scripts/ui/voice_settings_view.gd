class_name VoiceSettingsView
extends StationView
## OpenAI credentials, microphone controls and local voice evaluation.

var service: Node
var _microphone: OptionButton
var _ptt: OptionButton
var _switch: OptionButton
var _openai: LineEdit
var _saved: Label
var _active_settings: Label
var _status: Label
var _meter: ProgressBar
var _summary: RichTextLabel
var _microphone_test: Button
const BINDINGS := ["E", "X", "T", "G", "H", "J", "K", "L", "Y", "Z", "F", "Space"]


func _build() -> void:
	design_size = Vector2(1120, 780)
	_active_settings = make_text("", Rect2(52, 86, 1013, 23), 14, AMBER)
	_active_settings.name = "ActiveVoiceSettings"
	_openai = _secret("OPENAI KEY", Rect2(52, 164, 454, 42))
	_openai.name = "OpenAIKeyInput"
	_saved = make_text("", Rect2(52, 217, 454, 25), 13, AMBER)
	var save := make_button("APPLY & SAVE", Rect2(52, 261, 276, 44), _save, Color("526447"))
	save.name = "SaveVoiceSettingsButton"
	var forget := make_button("FORGET KEY", Rect2(340, 261, 166, 44), _forget, Color("633e32"))
	forget.name = "ForgetVoiceKeysButton"
	var preview := make_button("PREVIEW PILOT VOICE", Rect2(52, 331, 220, 40), _preview_voice, STEEL, true)
	preview.name = "PreviewPilotVoiceButton"
	var connection := make_button("TEST CONNECTION", Rect2(286, 331, 220, 40), _test_connection, STEEL, true)
	connection.name = "TestVoiceConnectionButton"
	_status = make_text("", Rect2(52, 400, 454, 228), 14, AMBER)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_microphone = _choice("MICROPHONE", Rect2(566, 164, 499, 40), ["System default"])
	_microphone.name = "MicrophoneChoice"
	var permission := make_button("ENABLE / REFRESH MICROPHONES", Rect2(566, 235, 499, 38), _enable_microphone, STEEL, true)
	permission.name = "EnableMicrophoneButton"
	_meter = ProgressBar.new()
	_meter.position = Vector2(566, 287)
	_meter.size = Vector2(499, 18)
	_meter.max_value = 1.0
	_meter.show_percentage = false
	frame.add_child(_meter)
	_microphone_test = make_button("TEST MICROPHONE / 3S", Rect2(566, 320, 499, 40), _test_microphone, STEEL, true)
	_microphone_test.name = "TestMicrophoneButton"
	_ptt = _choice("HOLD TO TALK", Rect2(566, 410, 241, 40), BINDINGS)
	_ptt.name = "PushToTalkBinding"
	_switch = _choice("SWITCH A / B", Rect2(822, 410, 243, 40), BINDINGS)
	_switch.name = "SwitchReceiverBinding"
	make_text("VOICE EVALUATION", Rect2(566, 475, 499, 20), 15, AMBER)
	_summary = RichTextLabel.new()
	_summary.position = Vector2(566, 505)
	_summary.size = Vector2(499, 106)
	_summary.add_theme_font_override("normal_font", mono_font())
	_summary.add_theme_font_size_override("normal_font_size", 13)
	_summary.add_theme_color_override("default_color", PAPER)
	frame.add_child(_summary)
	var export_button := make_button("EXPORT EVALUATION", Rect2(566, 628, 499, 34), _export, STEEL, true)
	export_button.name = "ExportVoiceEvaluationButton"
	var back := make_button("BACK TO ATLAS", Rect2(52, 706, 250, 43), func() -> void: action_requested.emit("voice_settings_back"), STEEL)
	back.name = "VoiceSettingsBackButton"
	var disclosure := make_text("Pilot voices are AI generated. Held PTT audio is sent to OpenAI.", Rect2(330, 707, 735, 43), 12, PAPER)
	disclosure.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for choice in [_microphone, _ptt, _switch]: choice.item_selected.connect(_draft_changed)
	_openai.text_changed.connect(_draft_changed)


func bind(controller: Node) -> void:
	service = controller
	service.status_changed.connect(_on_status)
	service.input_level_changed.connect(func(level: float) -> void: _meter.value = clampf(level, 0.0, 1.0))
	service.settings_changed.connect(_load)
	_load()


func _choice(caption: String, rect: Rect2, values: Array) -> OptionButton:
	make_text(caption, Rect2(rect.position - Vector2(0, 29), Vector2(rect.size.x, 24)), 15, AMBER)
	var control := OptionButton.new()
	control.position = rect.position
	control.size = rect.size
	control.add_theme_font_override("font", mono_font())
	control.add_theme_font_size_override("font_size", 16)
	for value in values: control.add_item(str(value))
	frame.add_child(control)
	return control


func _secret(caption: String, rect: Rect2) -> LineEdit:
	make_text(caption, Rect2(rect.position - Vector2(0, 29), Vector2(rect.size.x, 24)), 15, AMBER)
	var control := LineEdit.new()
	control.position = rect.position
	control.size = rect.size
	control.secret = true
	control.placeholder_text = "Paste a key to add or replace it"
	control.add_theme_font_override("font", mono_font())
	control.add_theme_font_size_override("font_size", 16)
	frame.add_child(control)
	return control


func _load() -> void:
	if service == null or _microphone == null: return
	var config: Dictionary = service.settings()
	_ptt.select(maxi(BINDINGS.find(str(config.get("ptt_key", "E"))), 0))
	_switch.select(maxi(BINDINGS.find(str(config.get("ab_key", "X"))), 0))
	_saved.text = "OPENAI KEY: " + ("SAVED" if bool(config.get("openai_configured", false)) else "NOT SET")
	_refresh_microphones(str(config.get("microphone", "")))
	_summary.text = str(service.evaluation_summary())
	_update_active()


func _refresh_microphones(selected: String = "") -> void:
	_microphone.clear()
	_microphone.add_item("System default")
	_microphone.set_item_metadata(0, "")
	for device: Dictionary in service.microphone_devices():
		if str(device.get("id", "")) == "": continue
		_microphone.add_item(str(device.get("label", "Microphone")))
		var index := _microphone.item_count - 1
		_microphone.set_item_metadata(index, str(device.id))
		if str(device.id) == selected: _microphone.select(index)


func _save() -> void:
	if _ptt.selected == _switch.selected:
		_on_status("Choose different keys for push-to-talk and A/B switching.")
		return
	service.save_settings(_draft_config(), _openai.text.strip_edges())
	_openai.clear()
	_update_active()


func _forget() -> void:
	service.forget_keys()
	_openai.clear()
	_update_active()


func _enable_microphone() -> void:
	service.request_microphone()
	_refresh_microphones()


func _test_microphone() -> void:
	if not _require_applied(): return
	service.test_microphone()


func _test_connection() -> void:
	if not _require_applied(): return
	service.test_connection()


func _preview_voice() -> void:
	if not _require_applied(): return
	service.preview_voice()


func _draft_config() -> Dictionary:
	return {"microphone": str(_microphone.get_selected_metadata()), "ptt_key": BINDINGS[_ptt.selected], "ab_key": BINDINGS[_switch.selected]}


func _has_unsaved_changes() -> bool:
	if service == null: return false
	if not _openai.text.strip_edges().is_empty(): return true
	var saved: Dictionary = service.settings()
	var draft := _draft_config()
	for field: String in draft:
		if str(draft[field]) != str(saved.get(field, "")): return true
	return false


func _draft_changed(_value: Variant) -> void:
	_update_active()


func _update_active() -> void:
	if service == null: return
	_active_settings.text = "ACTIVE: OPENAI"
	if _has_unsaved_changes(): _active_settings.text += "   |   UNSAVED CHANGES — APPLY & SAVE"


func _require_applied() -> bool:
	if not _has_unsaved_changes(): return true
	_on_status("Apply & Save changes before testing voice.")
	_update_active()
	return false


func _export() -> void:
	service.download_evaluation()


func _on_status(message: String) -> void:
	_status.text = "" if message == "Voice settings applied." or message.begins_with("Voice settings ready") or message.begins_with("Saved voice key removed") else message
	_summary.text = str(service.evaluation_summary())


func opened() -> void:
	_load()


func closed() -> void:
	_microphone_test.text = "TEST MICROPHONE / 3S"
	service.cancel()
	_openai.clear()


func _draw() -> void:
	if frame == null: return
	begin_panel()
	plate(Rect2(0, 0, 1120, 780), Color("26352b"))
	legend("OPENAI / RADIO SETUP", Vector2(50, 62), 31, AMBER)
	draw_line(Vector2(535, 120), Vector2(535, 667), BRASS, 1.0)
	for point in [Vector2(14, 14), Vector2(1106, 14), Vector2(14, 766), Vector2(1106, 766)]: screw(point)
