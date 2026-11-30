extends Node
## Actual Main/menu/input integration with replaceable external device/provider edges.

class Http extends VoiceFixtures.Http:
	var failure := ""
	func send_json(url: String, headers: PackedStringArray, body: Dictionary, method: int = HTTPClient.METHOD_POST) -> Dictionary:
		if failure != "":
			await get_tree().process_frame
			return {"ok": false, "error": failure, "json": {}}
		return await super.send_json(url,headers,body,method)

var _failures: PackedStringArray = []
var _main: Node
var _voice: VoiceRadioController
var _device: VoiceFixtures.Device
var _http: Http
var _recognition_jobs: Array[VoiceRecognition] = []
var _auto_recognition := true


func _ready() -> void:
	var muted := Sound.is_muted()
	var accumulated := Input.use_accumulated_input
	Sound.set_muted(true, false)
	Input.use_accumulated_input = false
	var display := Vector2i(960,600) if "--small" in OS.get_cmdline_user_args() else Vector2i(1440,900)
	get_window().size = display
	get_window().content_scale_size = display
	Game.set_process(false)
	await _run()
	_main.queue_free()
	await get_tree().process_frame
	Input.use_accumulated_input = accumulated
	Sound.set_muted(muted, false)
	await Sound.shutdown()
	if _failures.is_empty():
		print("VOICE UI TEST PASSED")
		get_tree().quit(0)
	else:
		for failure in _failures: printerr("FAILED: " + failure)
		print("VOICE UI TEST FAILED (%d)" % _failures.size())
		get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition: _failures.append(message)


func _frames(count: int = 3) -> void:
	for frame in count:
		Game.paused = true
		if _main != null: _main.player.active = false
		await get_tree().process_frame


func _click(control: Control) -> void:
	var point := control.get_global_transform_with_canvas() * (control.size * .5)
	await _button(point, true)
	await _button(point, false)


func _button(point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = point
	event.global_position = point
	event.pressed = pressed
	Input.parse_input_event(event)
	await _frames()


func _key(code: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	await _frames()


func _new_assignment() -> void:
	_check(TestSession.start(0, _main), "fixture uses the real assignment entry point")
	TestSession.program_air(Game.radio, "A", 0, "R1")
	TestSession.program_air(Game.radio, "B", 1, "R2")
	Game.radio.select_tx("A")
	ReviewPose.at_station(_main, "transmit")
	await _frames()
	_check(_main._radio_within_reach(), "standing operator can reach the real radio")


func _run() -> void:
	_voice = VoiceRadioController.new()
	_device = VoiceFixtures.Device.new()
	_http = Http.new()
	_voice.device = _device
	_voice.transport = _http
	_voice.recognition_factory = func() -> VoiceRecognition:
		var job := VoiceFixtures.Recognition.new()
		job.auto_complete = _auto_recognition
		_recognition_jobs.append(job)
		return job
	_voice.synthesis_factory = func() -> VoiceSynthesis: return VoiceFixtures.Synthesis.new()
	_main = load("res://scenes/main.tscn").instantiate()
	_main.voice_persistent = false
	_main.voice = _voice
	add_child(_main)
	await _frames(5)
	await _test_settings()
	await _test_keyboard_transmission()
	await _test_mouse_transmission()
	await _test_error_only_hud()
	_test_drill_fits()
	await _test_cancel_and_focus()
	await _test_late_completion()
	await _test_forget_and_pause_settings()


func _test_settings() -> void:
	var home := _main.views.title as TitleView
	_check(not bool(_voice.settings().openai_configured), "isolated Main never reads the player's saved keys")
	await _click(home.find_child("VoiceSettingsButton", true, false))
	_check(_main.mode == "voice_settings" and _main.views.voice_settings.visible and not home.visible, "real atlas settings button opens voice setup without deploying")
	var view := _main.views.voice_settings as VoiceSettingsView
	_check(VoiceSettingsView.BINDINGS[view._ptt.selected] == "E" and "T" in VoiceSettingsView.BINDINGS, "voice settings default to E while retaining T as a rebindable option")
	_check(view._openai.secret and view._cartesia.secret, "both provider inputs mask their text")
	view._provider.select(1)
	view._openai.text = "fixture-ui-openai-key"
	view._cartesia.text = "fixture-ui-cartesia-key"
	await _click(view.find_child("SaveVoiceSettingsButton", true, false))
	var config := _voice.settings()
	_check(config.provider == "openai" and bool(config.openai_configured) and bool(config.cartesia_configured), "actual save control stores the chosen route and both supplied credentials")
	_check(view._openai.text == "" and view._cartesia.text == "" and view._cartesia.editable, "saved secrets are cleared from controls and both keys can be entered for comparison in either route")
	_check(not JSON.stringify(config).contains("fixture-ui") and not _voice.evaluation_export().contains("fixture-ui"), "public settings and comparison export contain no entered credentials")
	_check(view._active_route.text == "ACTIVE: OPENAI ONLY", "settings identify the active applied route")
	view._provider.select(0)
	view._provider.item_selected.emit(0)
	_check(view._active_route.text.contains("ACTIVE: OPENAI ONLY") and view._active_route.text.contains("UNSAVED: CARTESIA + OPENAI") and view._route_detail.text.contains("OpenAI interprets commands"), "an unsaved Cartesia choice is distinguished from the still active OpenAI route and explains command processing")
	var requests_before := _http.calls.size()
	for button_name: String in ["TestVoiceConnectionButton","PreviewPilotVoiceButton","CompareVoiceButton"]:
		await _click(view.find_child(button_name,true,false))
		_check(_http.calls.size() == requests_before and view._status.text.begins_with("Apply & Save") and _voice.settings().provider == "openai", "network tests, preview and comparison cannot silently use the old applied route")
	await _click(view.find_child("VoiceSettingsBackButton",true,false))
	await _click(home.find_child("VoiceSettingsButton",true,false))
	_check(view._provider.selected == 1 and view._active_route.text == "ACTIVE: OPENAI ONLY", "reopening settings discards the unsaved route choice without applying it")
	view._provider.select(0)
	view._provider.item_selected.emit(0)
	await _click(view.find_child("SaveVoiceSettingsButton",true,false))
	_check(_voice.settings().provider == "cartesia_openai" and view._active_route.text == "ACTIVE: CARTESIA + OPENAI" and (view.find_child("SaveVoiceSettingsButton",true,false) as Button).text == "APPLY & SAVE", "Apply & Save activates the selected Cartesia route immediately")
	view._openai.text = "fixture-ui-unsaved-key"
	await _click(view.find_child("PreviewPilotVoiceButton",true,false))
	_check(view._status.text.begins_with("Apply & Save") and view._active_route.text.contains("UNSAVED CHANGES"), "an entered replacement key is not used by preview before applying")
	view._openai.clear()
	view._provider.select(1)
	view._provider.item_selected.emit(1)
	await _click(view.find_child("SaveVoiceSettingsButton",true,false))
	view._ptt.select(0)
	view._switch.select(0)
	await _click(view.find_child("SaveVoiceSettingsButton", true, false))
	_check(view._status.text.contains("different keys"), "settings reject a shared PTT/A-B binding")
	view._switch.select(1)
	await _click(view.find_child("SaveVoiceSettingsButton", true, false))
	await _click(view.find_child("VoiceSettingsBackButton", true, false))
	_check(_main.mode == "title" and not Game.running, "closing startup settings returns to the atlas")


func _test_keyboard_transmission() -> void:
	await _new_assignment()
	var body: Transform3D = _main.player.global_transform
	var camera: Transform3D = _main.player.camera.global_transform
	await _key(KEY_E, true)
	_check(_voice.recording and Game.radio.is_transmitting() and _main.mechanical_radio.ptt_active, "keyboard down starts actual controller capture and cabinet TX indication")
	await _key(KEY_X, true)
	await _key(KEY_X, false)
	_check(Game.radio.tx_slot == "A", "A/B hotkey cannot redirect a held transmission")
	_device.pcm_chunk.emit(VoiceFixtures.tone())
	_check(not Game.radio.has_active_calls(), "captured speech cannot execute before release")
	# Move typing focus while E is held; Main must still receive its key-up.
	var notes := _main.views.handboard as HandboardView
	_main._keyboard_surface = _main.surfaces.handboard
	notes._notes.grab_focus()
	await _key(KEY_E, false)
	await _frames(6)
	_check(not _voice.recording and not Game.radio.is_transmitting() and not _main.mechanical_radio.ptt_active, "PTT key-up completes even after paper takes keyboard focus")
	var call := Game.radio.conversation_for_flight("dive_bomber")
	_check(not call.is_empty() and call.pending.grid == "083-267" and int(call.pending.heading) == 180, "released microphone travels through recognition/interpreter/Main into the spoken order")
	_check(_main.player.global_transform.is_equal_approx(body) and _main.player.camera.global_transform.is_equal_approx(camera), "talking and switching controls never move the player or camera")
	await _key(KEY_E, true)
	_check(not _voice.recording, "typing E in notes does not key the radio")
	await _key(KEY_E, false)
	_main._release_text_focus()
	await _key(KEY_X, true)
	await _key(KEY_X, false)
	_check(Game.radio.tx_slot == "B", "released A/B hotkey selects the other TX path")


func _test_mouse_transmission() -> void:
	for id: String in ["TransmitButton", "Earpiece", "TransmitterMicrophone"]:
		await _new_assignment()
		var marker: Node3D = _main.mechanical_radio.controls[id].hit
		var target := marker.global_position
		target = marker.to_global(Vector3(.12 if id == "TransmitButton" else .085,0,0))
		var point: Vector2 = _main.player.camera.unproject_position(target)
		_check(str(_main.interactable_at(point).get("id", "")) == id, "the actual %s body is a usable push-to-talk target away from its centre" % id)
		await _button(point, true)
		_check(_voice.recording and _main.mechanical_radio.ptt_active, "holding %s starts the same microphone controller" % id)
		_check(_main.hud._radio_label.text.contains("RELEASE MOUSE TO SEND"), "the live PTT indicator describes the actual held input")
		_device.pcm_chunk.emit(VoiceFixtures.tone())
		var toolbar: Control = _main.hud.find_child("ToolMap",true,false)
		var release := toolbar.get_global_transform_with_canvas() * (toolbar.size*.5)
		await _button(release, false)
		await _frames(6)
		_check(not _voice.recording and not _main.mechanical_radio.is_dragging() and Game.radio.has_active_calls() and not _main.player.map_raised, "release over the HUD submits %s once without activating another control" % id)
	await _new_assignment()
	await _key(KEY_TAB,true)
	await _key(KEY_TAB,false)
	var point: Vector2 = _main.player.camera.unproject_position(_main.mechanical_radio.control_position("Earpiece"))
	await _button(point,true)
	_device.pcm_chunk.emit(VoiceFixtures.tone())
	var paper: WorldSurface = _main.surfaces.handboard
	await _button(paper.viewport_point_on_screen(_main.player.camera,Vector2(450,500)),false)
	await _frames(6)
	_check(not _voice.recording and Game.radio.has_active_calls() and Game.field_notes_text == "", "held earpiece capture releases over visible paper without typing or repeating a transmission")


func _test_error_only_hud() -> void:
	await _new_assignment()
	_check(_main.hud.error_message == "" and not _main.hud._error_label.visible, "training starts with no routine on-screen guidance banner")
	_voice.request_microphone()
	_main._use_station({"id":"clock_note"})
	_main._use_station({"id":"radio_log_note","displayed_text":"ANVIL: Ready for tasking."})
	await _frames()
	_check(_main.hud.error_message == "" and not _main.hud._error_label.visible and Game.notepad.has("time"), "microphone readiness and successful copied observations stay off the HUD")
	_http.failure = "OpenAI request failed: fixture authentication rejection."
	await _key(KEY_E,true)
	_device.pcm_chunk.emit(VoiceFixtures.tone())
	await _key(KEY_E,false)
	await _frames(7)
	_check(_main.hud._error_label.visible and _main.hud.error_message == "OpenAI command interpretation: " + _http.failure and not Game.radio.has_active_calls(), "a real provider failure becomes a brief error notice identifying its service and step without applying a command")
	_http.failure = ""
	_main._process(4.1)
	_main.hud._process(0)
	_check(_main.hud.error_message == "" and not _main.hud._error_label.visible, "error notices expire instead of turning into persistent status prose")
	_main.player.global_position = Vector3.ZERO
	await _key(KEY_R,true)
	await _key(KEY_R,false)
	await _key(KEY_P,true)
	await _key(KEY_P,false)
	_check(_main.hud.error_message != "" and _main.hud._error_label.visible, "an actual invalid tripod placement still reports its error")
	await _new_assignment()
	await _key(KEY_E,true)
	_device.pcm_chunk.emit(VoiceFixtures.tone())
	await _key(KEY_E,false)
	await _frames(7)
	_check(Game.radio.has_active_calls() and _main.hud.error_message == "", "successful capture, recognition and interpretation produce wall traffic without routine HUD stages")


func _test_drill_fits() -> void:
	var anchor := _main.tower.find_child("InstructionTextAnchor",true,false) as Node3D
	var board := anchor.get_parent() as Node3D if anchor != null else null
	_check(board != null,"the imported operator-drill board is present")
	if board == null: return
	var field := Rect2(-.65,-.34,1.30,.68)
	for name: String in ["RadioDrillHeading","RadioDrillInstructions"]:
		var ink := board.find_child(name,true,false) as Label3D
		_check(ink != null,"the short machine drill has named physical ink: "+name)
		if ink == null: continue
		var bounds := ink.get_aabb()
		for x: float in [bounds.position.x,bounds.end.x]:
			for y: float in [bounds.position.y,bounds.end.y]:
				var corner := board.to_local(ink.to_global(Vector3(x,y,0)))
				_check(field.has_point(Vector2(corner.x,corner.y)), name+" fits completely inside the authored painted field")


func _test_cancel_and_focus() -> void:
	await _new_assignment()
	await _key(KEY_E, true)
	_device.pcm_chunk.emit(VoiceFixtures.tone())
	_main.set_mode("pause")
	await _frames()
	_check(not _voice.recording and not Game.radio.is_transmitting() and not Game.radio.has_active_calls(), "pause discards an unfinished microphone transmission")
	await _key(KEY_E, false)
	_main.set_mode("walk")
	await _key(KEY_E, true)
	_device.event.emit({"type": "microphone_lost", "message": "Fixture microphone disconnected."})
	await _frames()
	_check(not _voice.recording and not Game.radio.is_transmitting() and not _main.mechanical_radio.ptt_active, "device loss releases Main/domain/cabinet transmit state together")
	await _key(KEY_E, false)
	await _key(KEY_E, true)
	_main.get_window().focus_exited.emit()
	await _frames()
	_check(not _voice.recording and not Game.radio.is_transmitting(), "window focus loss cannot leave a stuck PTT key")
	await _key(KEY_E, false)
	await _key(KEY_E, true)
	_main.player.global_position = Vector3.ZERO
	await _frames()
	_check(not _voice.recording and not Game.radio.is_transmitting(), "leaving radio range cancels capture without teleporting back")
	await _key(KEY_E, false)
	await _key(KEY_E, true)
	_check(not _voice.recording and not Game.radio.is_transmitting() and _main.player.global_position.is_equal_approx(Vector3.ZERO), "a distant hotkey cannot use or move the operator to the radio")
	await _key(KEY_E, false)


func _test_late_completion() -> void:
	await _new_assignment()
	_auto_recognition = false
	await _key(KEY_E, true)
	_device.pcm_chunk.emit(VoiceFixtures.tone())
	await _key(KEY_E, false)
	_check(not _voice.recording and not Game.radio.has_active_calls(), "a released recording can wait for a slow provider without executing an order")
	var job: VoiceRecognition = _recognition_jobs.back()
	_main.set_mode("pause")
	# Simulate even a misbehaving adapter reporting success after cancellation.
	job.completed.emit({"ok": true, "transcript": "Anvil, grid083267, heading180.", "elapsed_ms": 999, "audio_seconds": 0.5})
	await _frames(6)
	_check(not Game.radio.has_active_calls() and not _voice.recording, "late provider success after pause cannot create a stale target order")
	_auto_recognition = true


func _test_forget_and_pause_settings() -> void:
	await _click(_main.views.pause.find_child("PauseVoiceSettingsButton", true, false))
	_check(_main.mode == "voice_settings" and _main._voice_return_mode == "pause", "pause opens the same voice settings without replacing the mission")
	var view := _main.views.voice_settings as VoiceSettingsView
	await _click(view.find_child("ForgetVoiceKeysButton", true, false))
	_check(not bool(_voice.settings().openai_configured) and not bool(_voice.settings().cartesia_configured) and _voice.ready_problem() != "", "forget removes both entered keys and disables voice cleanly")
	await _click(view.find_child("VoiceSettingsBackButton", true, false))
	_check(_main.mode == "pause" and Game.running, "closing in-mission settings returns to its paused assignment")
	Game.leave_assignment()
