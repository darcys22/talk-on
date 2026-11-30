extends Node
## Actual Main/menu/input integration with replaceable external device/provider edges.

class Http extends VoiceFixtures.Http:
	signal release_response
	var failure := ""
	var hold_response := false
	func send_json(url: String, headers: PackedStringArray, body: Dictionary, method: int = HTTPClient.METHOD_POST) -> Dictionary:
		if hold_response: await release_response
		if failure != "":
			await get_tree().process_frame
			return {"ok": false, "error": failure, "json": {}}
		return await super.send_json(url,headers,body,method)

class Device extends VoiceFixtures.Device:
	var play_counts: Dictionary = {}
	func play(id: String, pcm: PackedByteArray, gain: float) -> void:
		play_counts[id] = int(play_counts.get(id,0)) + 1
		super.play(id,pcm,gain)

class Synthesis extends VoiceFixtures.Synthesis:
	var auto_complete := true
	var failure := ""
	func start(_text: String, _flight: String, _model: String, _key: String, _http: VoiceHttp) -> void:
		if auto_complete: deliver.call_deferred()
	func deliver() -> void:
		if stopped: return
		if failure != "":
			stopped = true
			completed.emit({"ok":false,"error":failure})
		else: super.deliver()

var _failures: PackedStringArray = []
var _main: Node
var _voice: VoiceRadioController
var _device: Device
var _http: Http
var _recognition_jobs: Array[VoiceRecognition] = []
var _synthesis_jobs: Array[Synthesis] = []
var _auto_recognition := true
var _auto_synthesis := true
var _synthesis_failure := ""
var _audible_events: Array[String] = []
var _transcript := "Anvil, grid zero eight three two six seven, heading one eight zero."
var _log_start := 0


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
	_log_start = int(Game.radio_log.back().id) if not Game.radio_log.is_empty() else 0


func _run() -> void:
	_voice = VoiceRadioController.new()
	_device = Device.new()
	_http = Http.new()
	_voice.device = _device
	_voice.transport = _http
	_voice.speech_audible.connect(func(id: String, _slots: Array) -> void: _audible_events.append(id))
	_voice.recognition_factory = func() -> VoiceRecognition:
		var job := VoiceFixtures.Recognition.new()
		job.auto_complete = _auto_recognition
		job.transcript = _transcript
		_recognition_jobs.append(job)
		return job
	_voice.synthesis_factory = func() -> VoiceSynthesis:
		var job := Synthesis.new()
		job.auto_complete = _auto_synthesis
		job.failure = _synthesis_failure
		_synthesis_jobs.append(job)
		return job
	_main = load("res://scenes/main.tscn").instantiate()
	_main.voice_persistent = false
	_main.voice = _voice
	add_child(_main)
	await _frames(5)
	await _test_settings()
	await _test_keyboard_transmission()
	await _test_mouse_transmission()
	await _test_wall_radio_messages()
	await _test_pilot_timing_and_fallback()
	await _test_live_receiver_volume()
	_test_drill_fits()
	await _test_cancel_and_focus()
	await _test_late_completion()
	await _test_forget_and_pause_settings()


func _test_settings() -> void:
	var home := _main.views.title as TitleView
	_check(not bool(_voice.settings().openai_configured), "isolated Main never reads the player's saved key")
	await _click(home.find_child("VoiceSettingsButton", true, false))
	_check(_main.mode == "voice_settings" and _main.views.voice_settings.visible and not home.visible, "the atlas opens OpenAI setup without deploying")
	var view := _main.views.voice_settings as VoiceSettingsView
	_check(VoiceSettingsView.BINDINGS[view._ptt.selected] == "E" and "T" in VoiceSettingsView.BINDINGS, "voice settings default to E while retaining T as an option")
	_check(view._openai.secret, "the OpenAI key input masks its text")
	view._openai.text = "fixture-ui-openai-key"
	await _click(view.find_child("SaveVoiceSettingsButton", true, false))
	var config := _voice.settings()
	_check(bool(config.openai_configured) and not config.has("provider"), "Apply & Save configures the single OpenAI service")
	_check(view._openai.text == "" and view._saved.text == "OPENAI KEY: SAVED", "the saved key is cleared from its input and identified as saved")
	_check(not JSON.stringify(config).contains("fixture-ui") and not _voice.evaluation_export().contains("fixture-ui"), "public settings and evaluation export contain no entered key")
	_check(view._active_settings.text == "ACTIVE: OPENAI", "settings clearly identify the applied OpenAI configuration")
	view._microphone.select(1)
	view._microphone.item_selected.emit(1)
	_check(view._active_settings.text.contains("UNSAVED CHANGES"), "draft microphone changes are marked before applying")
	var requests_before := _http.calls.size()
	for button_name: String in ["TestVoiceConnectionButton","PreviewPilotVoiceButton","TestMicrophoneButton"]:
		await _click(view.find_child(button_name,true,false))
		_check(_http.calls.size() == requests_before and not _device.recording and view._status.text.begins_with("Apply & Save") and _voice.settings().microphone == "", "voice tests cannot silently use an unapplied microphone setting")
	await _click(view.find_child("VoiceSettingsBackButton",true,false))
	await _click(home.find_child("VoiceSettingsButton",true,false))
	_check(view._microphone.selected == 0 and view._active_settings.text == "ACTIVE: OPENAI", "reopening discards unapplied controls without changing active settings")
	view._microphone.select(1)
	view._microphone.item_selected.emit(1)
	await _click(view.find_child("SaveVoiceSettingsButton",true,false))
	_check(_voice.settings().microphone == "fixture-microphone" and view._active_settings.text == "ACTIVE: OPENAI", "Apply & Save activates the chosen microphone immediately")
	view._openai.text = "fixture-ui-unsaved-key"
	view._openai.text_changed.emit(view._openai.text)
	await _click(view.find_child("PreviewPilotVoiceButton",true,false))
	_check(view._status.text.begins_with("Apply & Save") and view._active_settings.text.contains("UNSAVED CHANGES"), "an entered replacement key cannot be used before applying")
	view._openai.clear()
	await _click(view.find_child("SaveVoiceSettingsButton",true,false))
	await _click(view.find_child("ExportVoiceEvaluationButton",true,false))
	_check(_device.exported != "" and not _device.exported.contains("fixture-ui"), "the OpenAI evaluation export remains available without exposing a key")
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


func _test_wall_radio_messages() -> void:
	await _new_assignment()
	_check(_main.hud.error_message == "" and not _main.hud._error_label.visible, "training starts without a routine screen banner")
	_voice.request_microphone()
	_main._use_station({"id":"clock_note"})
	_main._use_station({"id":"radio_log_note","displayed_text":"ANVIL: Ready for tasking."})
	await _frames()
	_check(_main.hud.error_message == "" and Game.notepad.has("time"), "microphone readiness and copied observations stay off the HUD")
	await _transmit_clip()
	Game.radio.tick(Radio.SEND_TIME+.01)
	await _frames()
	_check(_log_count("YOU",_transcript) == 1 and _log_count("ANVIL","Confirm readback.") == 1 and _main.hud.error_message == "", "successful speech prints raw YOU and one canonical pilot readback without a red popup")
	await _new_assignment()
	var original := _http.instruction.duplicate(true)
	_http.instruction = {"action":"unrecognized","recipient":"Anvil","grid":null,"heading":null,"needs_clarification":true,"clarification":"Which target grid?"}
	_transcript = "Anvil, I have a target, uh, wait."
	await _transmit_clip()
	_check(_log_count("YOU",_transcript) == 1 and _log_count("ANVIL","Say again. Which target grid?") == 1 and _main.hud.error_message == "", "clarification talkback is printed once instead of being duplicated as a HUD error")
	_http.instruction = original
	await _new_assignment()
	_http.failure = "Fixture quota reached."
	await _transmit_clip()
	_check(_log_count("YOU",_transcript) == 1 and _log_count("VOICE",_http.failure) == 1 and not Game.radio.has_active_calls() and _main.hud.error_message == "", "interpreter failure retains raw operator words and writes its service error only on the wall log")
	_http.failure = ""
	await _new_assignment()
	_auto_recognition = false
	await _key(KEY_E,true)
	_device.pcm_chunk.emit(VoiceFixtures.tone())
	await _key(KEY_E,false)
	var job: VoiceRecognition = _recognition_jobs.back()
	job.completed.emit({"ok":false,"error":"Fixture recognition failure."})
	await _frames(7)
	_auto_recognition = true
	_check(_log_count("VOICE","Fixture recognition failure.") == 1 and _log_count("YOU") == 0 and _main.hud.error_message == "", "recognition errors print on the wall without inventing operator words or a red popup")
	_main.player.global_position = Vector3.ZERO
	await _key(KEY_E,true)
	await _key(KEY_E,false)
	_check(_log_count("RADIO","Stand near the radio") == 1 and _main.hud.error_message == "", "out-of-reach radio use reports only on the wall log")
	await _key(KEY_R,true)
	await _key(KEY_R,false)
	await _key(KEY_P,true)
	await _key(KEY_P,false)
	_check(_main.hud.error_message != "" and _main.hud._error_label.visible, "nonradio invalid tripod placement still gets a brief equipment error")
	_transcript = "Anvil, grid zero eight three two six seven, heading one eight zero."


func _transmit_clip() -> void:
	await _key(KEY_E,true)
	_device.pcm_chunk.emit(VoiceFixtures.tone())
	await _key(KEY_E,false)
	await _frames(7)


func _log_count(who: String, text: String = "") -> int:
	return Game.radio_log.filter(func(row: Dictionary) -> bool: return int(row.id) > _log_start and str(row.who) == who and (text == "" or str(row.text).contains(text))).size()


func _pilot_rows(id: String) -> Array:
	return Game.radio_log.filter(func(row: Dictionary) -> bool: return str((row.get("traffic", {}) as Dictionary).get("id", "")) == id)


func _wait(seconds: float) -> void:
	Game.paused = true
	await get_tree().create_timer(seconds).timeout
	await _frames()


func _test_pilot_timing_and_fallback() -> void:
	Sound.set_muted(false,false)
	Game.set_process(true)
	await _new_assignment()
	_auto_synthesis = false
	_http.hold_response = true
	await _transmit_clip()
	_check(_log_count("YOU",_transcript) == 1 and not Game.radio.has_active_calls(), "the raw final transcript prints before a held interpreter response")
	_http.hold_response = false
	_http.release_response.emit()
	await _frames(6)
	Game.radio.tick(Radio.SEND_TIME+.01)
	await _frames(6)
	_check(_log_count("ANVIL") == 0 and _device.played.is_empty(), "real Main starts speech preparation without printing the canonical pilot line")
	_synthesis_jobs.back().deliver()
	await _frames()
	_check(not _device.played.is_empty() and _log_count("ANVIL") == 0, "the actual playback-start event precedes the paper readback")
	await _wait(.15)
	_check(_log_count("ANVIL") == 0, "the wall log preserves a positive delay after audible playback starts")
	await _wait(.32)
	_check(_log_count("ANVIL","Confirm readback.") == 1 and _main.hud.error_message == "", "Main's first-audible callback prints exactly one canonical readback after400ms")
	await _new_assignment()
	TestSession.instruct(Game.radio,"status")
	await _frames(6)
	var stale_id := str(_voice._active.keys()[0])
	Game.radio.set_frequency(float(Game.radio.presets.R1.frequency)+1.0,"R1")
	await _frames()
	_device.event.emit({"type":"playback_started","id":stale_id})
	await _wait(.45)
	_check(_log_count("ANVIL") == 0 and _device.played.is_empty(), "a late playback event cannot print or play after Main retunes the only receiver")
	_auto_synthesis = true
	await _new_assignment()
	_synthesis_failure = "Fixture speech backend failed."
	TestSession.instruct(Game.radio,"status")
	await _frames(8)
	_check(_log_count("ANVIL","Ready for your target grid") == 1 and _log_count("VOICE",_synthesis_failure) == 1 and _main.hud.error_message == "", "a failed speech backend falls back to one canonical paper reply plus its service error")
	_synthesis_failure = ""
	await _new_assignment()
	Sound.set_muted(true,false)
	var jobs_before := _synthesis_jobs.size()
	TestSession.instruct(Game.radio,"status")
	await _frames()
	_check(_synthesis_jobs.size() == jobs_before and _log_count("ANVIL","Ready for your target grid") == 1, "global app mute prints the reply without making a useless provider request")
	Sound.set_muted(false,false)
	await _new_assignment()
	_voice.forget_keys()
	jobs_before = _synthesis_jobs.size()
	TestSession.instruct(Game.radio,"status")
	await _frames()
	_check(_synthesis_jobs.size() == jobs_before and _log_count("ANVIL","Ready for your target grid") == 1, "missing credentials retain readable radio history without synthesizing speech")
	_voice.save_settings({},"fixture-ui-openai-key")
	Sound.set_muted(true,false)
	Game.set_process(false)


func _test_live_receiver_volume() -> void:
	Sound.set_muted(false,false)
	Game.set_process(true)
	for slot: String in ["A","B"]:
		await _new_assignment()
		var jobs_before := _synthesis_jobs.size()
		TestSession.instruct(Game.radio,"status",null,null,slot)
		await _frames(8)
		if _device.played.is_empty():
			_check(false,"receiver "+slot+" begins a real fixture playback")
			continue
		var id := str(_device.played.keys()[0])
		await _wait(.45)
		Game.radio.set_volume(.9,slot)
		await _frames()
		var high := float(_device.played[id].gain)
		Game.radio.set_volume(.25,slot)
		await _frames()
		_check(high > float(_device.played[id].gain) * 2.5, "receiver "+slot+" adjusts an already playing voice at the actual device gain")
		Game.radio.set_volume(0.0,slot)
		await _frames()
		_check(_device.played.has(id) and _voice._active.has(id) and float(_device.played[id].gain) == 0.0, "turning "+slot+" to zero silences rather than destroys its active playback")
		Game.radio.set_volume(.6,slot)
		await _wait(.45)
		_check(_device.played.has(id) and float(_device.played[id].gain) > 0 and int(_device.play_counts[id]) == 1 and _synthesis_jobs.size() == jobs_before + 1 and _pilot_rows(id).size() == 1, "raising "+slot+" resumes the same voice without synthesis, replay or duplicate ink")
	await _new_assignment()
	Game.radio.set_volume(0.0,"A")
	await _frames()
	TestSession.instruct(Game.radio,"status")
	await _frames(8)
	if not _device.played.is_empty():
		var id := str(_device.played.keys()[0])
		_check(float(_device.played[id].gain) == 0 and id not in _audible_events, "the old net is physically retained but has never been audible")
		Game.radio.set_frequency(float(Game.radio.air_nets[1].frequency),"R1")
		Game.radio.set_volume(.8,"A")
		await _frames(1)
		_check(id not in _audible_events and not _device.played.has(id), "same-frame retune and volume raise cannot announce or resume the old aircraft")
		await _wait(.45)
		_check(_pilot_rows(id).is_empty(), "same-frame retune and unmute cannot schedule orphan wall-log ink")
	else: _check(false,"the muted old-net source exists before the retune race")
	await _new_assignment()
	TestSession.program_air(Game.radio,"B",0,"R2")
	Game.radio.select_tx("A")
	Game.radio.set_volume(0.0,"A")
	Game.radio.set_volume(0.0,"B")
	await _frames()
	var jobs_before := _synthesis_jobs.size()
	TestSession.instruct(Game.radio,"status")
	await _frames(8)
	if not _device.played.is_empty():
		var id := str(_device.played.keys()[0])
		await _wait(.45)
		_check(float(_device.played[id].gain) == 0 and _pilot_rows(id).is_empty(), "a physically tuned zero-volume alias pair starts no audible cue or pilot ink")
		Game.radio.set_volume(.8,"A")
		await _frames()
		var gain := float(_device.played[id].gain)
		Game.radio.set_volume(.3,"B")
		Game.radio.set_volume(0.0,"A")
		await _frames()
		_check(float(_device.played[id].gain) > 0 and float(_device.played[id].gain) < gain * .5, "a shared net follows the remaining receiver's volume when its first receiver is silenced")
		await _wait(.45)
		_check(_pilot_rows(id).size() == 1 and int(_device.play_counts[id]) == 1 and _synthesis_jobs.size() == jobs_before + 1, "two physical aliases retain one source and one delayed wall-log line")
		Game.radio.set_frequency(float(Game.radio.presets.R1.frequency)+1.0,"R1")
		await _frames()
		_check(_device.played.has(id), "retuning one alias preserves playback through the other receiver")
		Game.radio.set_frequency(float(Game.radio.presets.R2.frequency)+1.0,"R2")
		await _frames()
		_check(not _device.played.has(id) and not _voice._active.has(id), "retuning the final physical listener cancels the source instead of leaving stale playback")
	else: _check(false,"zero-volume aliases retain their physical speech source")
	Sound.set_muted(true,false)
	Game.set_process(false)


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
	_check(not Game.radio.has_active_calls() and not _voice.recording and _log_count("YOU") == 0, "late provider success after pause cannot create an order or operator ink")
	_auto_recognition = true


func _test_forget_and_pause_settings() -> void:
	await _click(_main.views.pause.find_child("PauseVoiceSettingsButton", true, false))
	_check(_main.mode == "voice_settings" and _main._voice_return_mode == "pause", "pause opens the same voice settings without replacing the mission")
	var view := _main.views.voice_settings as VoiceSettingsView
	await _click(view.find_child("ForgetVoiceKeysButton", true, false))
	_check(not bool(_voice.settings().openai_configured) and _voice.ready_problem() != "", "forget removes the OpenAI key and disables voice cleanly")
	var log_size := Game.radio_log.size()
	_voice.preview_voice()
	_voice.test_connection()
	await _frames()
	_check(Game.radio_log.size() == log_size,"settings-only preview and connection errors never pollute the play log")
	await _click(view.find_child("VoiceSettingsBackButton", true, false))
	_check(_main.mode == "pause" and Game.running, "closing in-mission settings returns to its paused assignment")
	Game.leave_assignment()
