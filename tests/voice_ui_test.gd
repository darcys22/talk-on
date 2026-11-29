extends Node
## Actual Main/menu/input integration with replaceable external device/provider edges.

var _failures: PackedStringArray = []
var _main: Node
var _voice: VoiceRadioController
var _device: VoiceFixtures.Device
var _http: VoiceFixtures.Http
var _recognition_jobs: Array[VoiceRecognition] = []
var _auto_recognition := true


func _ready() -> void:
	var muted := Sound.is_muted()
	var accumulated := Input.use_accumulated_input
	Sound.set_muted(true, false)
	Input.use_accumulated_input = false
	get_window().size = Vector2i(1440, 900)
	get_window().content_scale_size = Vector2i(1440, 900)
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
	_http = VoiceFixtures.Http.new()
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
	await _test_cancel_and_focus()
	await _test_late_completion()
	await _test_forget_and_pause_settings()


func _test_settings() -> void:
	var home := _main.views.title as TitleView
	_check(not bool(_voice.settings().openai_configured), "isolated Main never reads the player's saved keys")
	await _click(home.find_child("VoiceSettingsButton", true, false))
	_check(_main.mode == "voice_settings" and _main.views.voice_settings.visible and not home.visible, "real atlas settings button opens voice setup without deploying")
	var view := _main.views.voice_settings as VoiceSettingsView
	_check(view._openai.secret and view._cartesia.secret, "both provider inputs mask their text")
	view._provider.select(1)
	view._openai.text = "fixture-ui-openai-key"
	view._cartesia.text = "fixture-ui-cartesia-key"
	await _click(view.find_child("SaveVoiceSettingsButton", true, false))
	var config := _voice.settings()
	_check(config.provider == "openai" and bool(config.openai_configured) and bool(config.cartesia_configured), "actual save control stores the chosen route and both supplied credentials")
	_check(view._openai.text == "" and view._cartesia.text == "" and view._cartesia.editable, "saved secrets are cleared from controls and both keys can be entered for comparison in either route")
	_check(not JSON.stringify(config).contains("fixture-ui") and not _voice.evaluation_export().contains("fixture-ui"), "public settings and comparison export contain no entered credentials")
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
	await _key(KEY_T, true)
	_check(_voice.recording and Game.radio.is_transmitting() and _main.mechanical_radio.ptt_active, "keyboard down starts actual controller capture and cabinet TX indication")
	await _key(KEY_X, true)
	await _key(KEY_X, false)
	_check(Game.radio.tx_slot == "A", "A/B hotkey cannot redirect a held transmission")
	_device.pcm_chunk.emit(VoiceFixtures.tone())
	_check(not Game.radio.has_active_calls(), "captured speech cannot execute before release")
	# Move typing focus while T is held; Main must still receive its key-up.
	var notes := _main.views.handboard as HandboardView
	_main._keyboard_surface = _main.surfaces.handboard
	notes._notes.grab_focus()
	await _key(KEY_T, false)
	await _frames(6)
	_check(not _voice.recording and not Game.radio.is_transmitting() and not _main.mechanical_radio.ptt_active, "PTT key-up completes even after paper takes keyboard focus")
	var call := Game.radio.conversation_for_flight("dive_bomber")
	_check(not call.is_empty() and call.pending.grid == "083-267" and int(call.pending.heading) == 180, "released microphone travels through recognition/interpreter/Main into the spoken order")
	_check(_main.player.global_transform.is_equal_approx(body) and _main.player.camera.global_transform.is_equal_approx(camera), "talking and switching controls never move the player or camera")
	await _key(KEY_T, true)
	_check(not _voice.recording, "typing T in notes does not key the radio")
	await _key(KEY_T, false)
	_main._release_text_focus()
	await _key(KEY_X, true)
	await _key(KEY_X, false)
	_check(Game.radio.tx_slot == "B", "released A/B hotkey selects the other TX path")


func _test_mouse_transmission() -> void:
	await _new_assignment()
	var point: Vector2 = _main.player.camera.unproject_position(_main.mechanical_radio.control_position("TransmitButton"))
	_check(str(_main.interactable_at(point).get("id", "")) == "TransmitButton", "the finished radio's physical PTT button is the nearest visible target")
	await _button(point, true)
	_check(_voice.recording and _main.mechanical_radio.ptt_active, "pressing the physical PTT starts the same microphone controller")
	_device.pcm_chunk.emit(VoiceFixtures.tone())
	await _button(point + Vector2(250, -160), false)
	await _frames(6)
	_check(not _voice.recording and not _main.mechanical_radio.is_dragging() and Game.radio.has_active_calls(), "mouse-up outside the button submits once and releases captured input")


func _test_cancel_and_focus() -> void:
	await _new_assignment()
	await _key(KEY_T, true)
	_device.pcm_chunk.emit(VoiceFixtures.tone())
	_main.set_mode("pause")
	await _frames()
	_check(not _voice.recording and not Game.radio.is_transmitting() and not Game.radio.has_active_calls(), "pause discards an unfinished microphone transmission")
	await _key(KEY_T, false)
	_main.set_mode("walk")
	await _key(KEY_T, true)
	_device.event.emit({"type": "microphone_lost", "message": "Fixture microphone disconnected."})
	await _frames()
	_check(not _voice.recording and not Game.radio.is_transmitting() and not _main.mechanical_radio.ptt_active, "device loss releases Main/domain/cabinet transmit state together")
	await _key(KEY_T, false)
	await _key(KEY_T, true)
	_main.get_window().focus_exited.emit()
	await _frames()
	_check(not _voice.recording and not Game.radio.is_transmitting(), "window focus loss cannot leave a stuck PTT key")
	await _key(KEY_T, false)
	await _key(KEY_T, true)
	_main.player.global_position = Vector3.ZERO
	await _frames()
	_check(not _voice.recording and not Game.radio.is_transmitting(), "leaving radio range cancels capture without teleporting back")
	await _key(KEY_T, false)
	await _key(KEY_T, true)
	_check(not _voice.recording and not Game.radio.is_transmitting() and _main.player.global_position.is_equal_approx(Vector3.ZERO), "a distant hotkey cannot use or move the operator to the radio")
	await _key(KEY_T, false)


func _test_late_completion() -> void:
	await _new_assignment()
	_auto_recognition = false
	await _key(KEY_T, true)
	_device.pcm_chunk.emit(VoiceFixtures.tone())
	await _key(KEY_T, false)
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
