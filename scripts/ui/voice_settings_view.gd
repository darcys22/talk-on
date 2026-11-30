class_name VoiceSettingsView
extends StationView
## Local credentials, microphone and provider comparison. No secrets are drawn.

var service: Node
var _provider: OptionButton
var _microphone: OptionButton
var _ptt: OptionButton
var _switch: OptionButton
var _openai: LineEdit
var _cartesia: LineEdit
var _saved: Label
var _active_route: Label
var _route_detail: Label
var _status: Label
var _meter: ProgressBar
var _summary: RichTextLabel
var _microphone_test: Button
const BINDINGS := ["E", "X", "T", "G", "H", "J", "K", "L", "Y", "Z", "F", "Space"]


func _build() -> void:
	design_size = Vector2(1120, 780)
	_active_route = make_text("", Rect2(52, 86, 1013, 23), 14, AMBER)
	_active_route.name = "ActiveVoiceRoute"
	_provider = _choice("VOICE ROUTE", Rect2(52, 150, 454, 40), ["CARTESIA + OPENAI", "OPENAI ONLY"])
	_provider.name = "VoiceProviderChoice"
	_route_detail = make_text("", Rect2(52, 196, 454, 21), 12, PAPER)
	_openai = _secret("OPENAI KEY", Rect2(52, 250, 454, 42))
	_openai.name = "OpenAIKeyInput"
	_cartesia = _secret("CARTESIA KEY / ALSO USED FOR COMPARISON", Rect2(52, 338, 454, 42))
	_cartesia.name = "CartesiaKeyInput"
	_saved = make_text("", Rect2(52, 392, 454, 30), 13, AMBER)
	_saved.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var save := make_button("APPLY & SAVE", Rect2(52, 438, 276, 44), _save, Color("526447"))
	save.name = "SaveVoiceSettingsButton"
	var forget := make_button("FORGET KEYS", Rect2(340, 438, 166, 44), _forget, Color("633e32"))
	forget.name = "ForgetVoiceKeysButton"
	var preview_voice := make_button("PREVIEW PILOT VOICE", Rect2(52, 504, 454, 40), _preview_voice, STEEL, true)
	preview_voice.name = "PreviewPilotVoiceButton"
	_microphone = _choice("MICROPHONE", Rect2(566, 150, 499, 40), ["System default"])
	_microphone.name = "MicrophoneChoice"
	var permission := make_button("ENABLE / REFRESH MICROPHONES", Rect2(566, 204, 499, 38), _enable_microphone, STEEL, true)
	permission.name = "EnableMicrophoneButton"
	_meter = ProgressBar.new()
	_meter.position = Vector2(566, 260)
	_meter.size = Vector2(499, 18)
	_meter.max_value = 1.0
	_meter.show_percentage = false
	frame.add_child(_meter)
	_microphone_test = make_button("TEST MICROPHONE / 3S", Rect2(566, 291, 241, 40), _test_microphone, STEEL, true)
	_microphone_test.name = "TestMicrophoneButton"
	var preview := make_button("TEST CONNECTION", Rect2(822, 291, 243, 40), _test_connection, STEEL, true)
	preview.name = "TestVoiceConnectionButton"
	_ptt = _choice("HOLD TO TALK", Rect2(566, 378, 241, 40), BINDINGS)
	_ptt.name = "PushToTalkBinding"
	_switch = _choice("SWITCH A / B", Rect2(822, 378, 243, 40), BINDINGS)
	_switch.name = "SwitchReceiverBinding"
	var compare := make_button("COMPARE LAST TRANSMISSION", Rect2(566, 438, 499, 44), _compare, STEEL, true)
	compare.name = "CompareVoiceButton"
	_summary = RichTextLabel.new()
	_summary.position = Vector2(566, 502)
	_summary.size = Vector2(499, 106)
	_summary.add_theme_font_override("normal_font", mono_font())
	_summary.add_theme_font_size_override("normal_font_size", 13)
	_summary.add_theme_color_override("default_color", PAPER)
	frame.add_child(_summary)
	var export_button := make_button("EXPORT COMPARISON", Rect2(566, 618, 499, 34), _export, STEEL, true)
	export_button.name = "ExportVoiceEvaluationButton"
	_status = make_text("", Rect2(52, 566, 454, 116), 14, AMBER)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var back := make_button("BACK TO ATLAS", Rect2(52, 706, 250, 43), func() -> void: action_requested.emit("voice_settings_back"), STEEL)
	back.name = "VoiceSettingsBackButton"
	var disclosure := make_text("Pilot voices are AI generated. Held PTT audio is sent to the selected services.\nComparison sends the last clip to both routes; it never repeats a game action.", Rect2(330, 707, 735, 43), 12, PAPER)
	disclosure.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for choice in [_provider, _microphone, _ptt, _switch]: choice.item_selected.connect(_draft_changed)
	_openai.text_changed.connect(_draft_changed)
	_cartesia.text_changed.connect(_draft_changed)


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
	if service == null or _provider == null: return
	var config: Dictionary = service.settings()
	_provider.select(0 if str(config.get("provider", "cartesia_openai")) == "cartesia_openai" else 1)
	_ptt.select(maxi(BINDINGS.find(str(config.get("ptt_key", "E"))), 0))
	_switch.select(maxi(BINDINGS.find(str(config.get("ab_key", "X"))), 0))
	_saved.text = "OPENAI: %s    CARTESIA: %s" % ["SAVED" if bool(config.get("openai_configured", false)) else "NOT SET", "SAVED" if bool(config.get("cartesia_configured", false)) else "NOT SET"]
	_refresh_microphones(str(config.get("microphone", "")))
	_summary.text = str(service.evaluation_summary())
	_update_route()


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
	service.save_settings(_draft_config(), _openai.text.strip_edges(), _cartesia.text.strip_edges())
	_openai.clear()
	_cartesia.clear()


func _forget() -> void:
	service.forget_keys()
	_openai.clear()
	_cartesia.clear()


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


func _compare() -> void:
	if not _require_applied(): return
	service.compare_last()


func _draft_config() -> Dictionary:
	return {"provider": "cartesia_openai" if _provider.selected == 0 else "openai", "microphone": str(_microphone.get_selected_metadata()), "ptt_key": BINDINGS[_ptt.selected], "ab_key": BINDINGS[_switch.selected]}


func _has_unsaved_changes() -> bool:
	if service == null: return false
	if not _openai.text.strip_edges().is_empty() or not _cartesia.text.strip_edges().is_empty(): return true
	var saved: Dictionary = service.settings()
	var draft := _draft_config()
	for field: String in draft:
		if str(draft[field]) != str(saved.get(field, "")): return true
	return false


func _draft_changed(_value: Variant) -> void:
	_update_route()


func _update_route() -> void:
	if service == null: return
	var active := str(service.settings().get("provider", "openai"))
	var selected := "cartesia_openai" if _provider.selected == 0 else "openai"
	_active_route.text = "ACTIVE: " + _route_name(active)
	if _has_unsaved_changes():
		_active_route.text += "   |   UNSAVED: %s — APPLY & SAVE" % _route_name(selected) if selected != active else "   |   UNSAVED CHANGES — APPLY & SAVE"
	_route_detail.text = "Cartesia speech in/out; OpenAI interprets commands." if selected == "cartesia_openai" else "OpenAI handles speech and command interpretation."


static func _route_name(provider: String) -> String:
	return "CARTESIA + OPENAI" if provider == "cartesia_openai" else "OPENAI ONLY"


func _require_applied() -> bool:
	if not _has_unsaved_changes(): return true
	_on_status("Apply & Save changes before testing or comparing this route.")
	_update_route()
	return false


func _export() -> void:
	service.download_evaluation()


func _on_status(message: String) -> void:
	_status.text = "" if message.begins_with("Voice settings saved locally") or message.begins_with("Voice settings ready") or message.begins_with("Saved voice keys removed") else message
	_summary.text = str(service.evaluation_summary())


func opened() -> void:
	_load()


func closed() -> void:
	_microphone_test.text = "TEST MICROPHONE / 3S"
	service.cancel()
	_openai.clear()
	_cartesia.clear()


func _draw() -> void:
	if frame == null: return
	begin_panel()
	plate(Rect2(0, 0, 1120, 780), Color("26352b"))
	legend("VOICE / RADIO SETUP", Vector2(50, 62), 31, AMBER)
	draw_line(Vector2(535, 120), Vector2(535, 667), BRASS, 1.0)
	for point in [Vector2(14, 14), Vector2(1106, 14), Vector2(14, 766), Vector2(1106, 766)]: screw(point)
