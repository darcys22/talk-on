extends Node

class StoredDevice extends VoiceFixtures.Device:
	var saved_config := {}
	var saved_keys := {}
	func save_browser(config: Dictionary, credentials: Dictionary) -> void:
		saved_config = config.duplicate(true)
		saved_keys = credentials.duplicate(true)

var _failures: PackedStringArray = []
var _received: Array[Dictionary] = []
var _delivered: PackedStringArray = []
var _rx_started: PackedStringArray = []


func _ready() -> void:
	await _run()
	await Sound.shutdown()
	if _failures.is_empty():
		print("VOICE PROVIDER TEST PASSED")
		get_tree().quit(0)
	else:
		for failure in _failures: printerr("FAILED: " + failure)
		get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition: _failures.append(message)


func _run() -> void:
	await _test_binding_migration()
	_test_vault()
	_test_protocols()
	await _test_binary_http()
	await _test_delayed_speech_token()
	await _test_socket_timeout()
	await _test_openai_stream()
	await _test_openai_speech()
	await _test_final_transcript()
	var service := VoiceRadioController.new()
	service.persist_settings = false
	var device := VoiceFixtures.Device.new()
	var http := VoiceFixtures.Http.new()
	service.device = device
	service.transport = http
	service.recognition_factory = func() -> VoiceRecognition: return VoiceFixtures.Recognition.new()
	service.synthesis_factory = func() -> VoiceSynthesis: return VoiceFixtures.Synthesis.new()
	service.instruction_ready.connect(func(context: Dictionary, instruction: Dictionary) -> void: _received.append({"context": context, "instruction": instruction}))
	service.speech_delivered.connect(func(id: String) -> void: _delivered.append(id))
	service.speech_started.connect(func(_id: String, slot: String) -> void: _rx_started.append(slot))
	var errors: PackedStringArray = []
	service.error_occurred.connect(func(message: String) -> void: errors.append(message))
	add_child(service)
	await get_tree().process_frame
	_check(not bool(service.settings().openai_configured), "isolated service never reads the player's credentials")
	_check(not service.begin_ptt({"utterance_id":"missing-key"}) and errors.size() == 1 and errors[0].contains("OpenAI key"), "an unusable provider configuration emits a typed error instead of a routine stage")
	errors.clear()
	service.save_settings({"provider": "openai", "unexpected_secret": "must-not-export"}, "fixture-openai-key", "fixture-cartesia-key")
	_check(service.ready_problem() == "", "configured selected provider is usable")
	_check(not JSON.stringify(service.settings()).contains("fixture-openai-key"), "public settings never expose a key")
	var context := {"utterance_id": "voice-1", "receiver": "A", "flight": "dive_bomber", "call_id": "call-1", "session": 2, "frequency": 124.35}
	_check(service.begin_ptt(context), "PTT begins through the actual service")
	context.receiver = "B"
	device.pcm_chunk.emit(VoiceFixtures.tone())
	await get_tree().process_frame
	_check(_received.is_empty() and http.calls.is_empty(), "partial microphone audio cannot execute a command or reach the interpreter")
	service.end_ptt()
	for i in 5: await get_tree().process_frame
	_check(_received.size() == 1 and str(_received[0].context.receiver) == "A", "async result retains the original transmit receiver")
	_check(str(_received[0].instruction.transcript).begins_with("Anvil"), "the actual recognized transcript is attached locally")
	_check(str(_received[0].instruction.grid) == "083-267", "leading-zero grid survives interpretation")
	_check(errors.is_empty(), "successful capture, recognition and interpretation emit no error events")
	service.device_event({"type":"playback_error","id":"retired-playback","message":"Late error from cancelled playback."})
	_check(errors.is_empty(), "a retired playback cannot raise an unrelated current error")
	_check(not JSON.stringify(http.calls[0].body).contains("frequency") and not JSON.stringify(http.calls[0].body).contains("targets"), "interpreter receives only minimum channel context and no world truth")
	var emitted := _received.size()
	service.cancel()
	service.compare_last()
	for i in 8: await get_tree().process_frame
	_check(_received.size() == emitted, "same-recording provider comparison never executes another instruction")
	_check(service.evaluation_export().contains('"dry_run": true'), "comparison is explicitly labelled as a dry run")
	_check(not service.evaluation_export().contains("fixture-openai-key") and not service.evaluation_export().contains("fixture-cartesia-key") and not service.evaluation_export().contains("must-not-export"), "evaluation exports contain neither keys nor unrecognized settings")
	service.set_mix(false, 0.0, 1.0)
	service.speak({"id": "pilot-1", "flight": "dive_bomber", "text": "Grid 083-267, heading 180."}, ["A", "B"])
	for i in 3: await get_tree().process_frame
	_check(device.played.size() == 1, "same message monitored by A/B has one audio source")
	_check(_rx_started.has("A") and _rx_started.has("B"), "one deduplicated source illuminates both monitored receiver lamps")
	_check(float(device.played["pilot-1"].gain) > 0.20, "shared-channel speech follows the louder eligible receiver")
	service.cancel_speech("A")
	_check(device.played.has("pilot-1") and float(device.played["pilot-1"].gain) > 0.20, "retuning A leaves shared-channel playback running on B")
	device.finish("pilot-1")
	_check(_delivered == PackedStringArray(["pilot-1"]), "completed audible speech reports one delivery")
	service.speak({"id": "pilot-2", "flight": "fighter", "text": "Running in."}, ["B"])
	for i in 3: await get_tree().process_frame
	service.cancel_speech("B")
	_check(not device.played.has("pilot-2") and not _delivered.has("pilot-2"), "retuning cancellation cannot count as hearing a clearance request")
	service.set_mix(true)
	service.speak({"id": "pilot-muted", "flight": "fighter", "text": "Running in."}, ["A"])
	for i in 3: await get_tree().process_frame
	device.finish("pilot-muted")
	_check(not _delivered.has("pilot-muted"), "muted voice does not start a heard-message timing window")
	var held: Array[VoiceRecognition] = []
	service.recognition_factory = func() -> VoiceRecognition:
		var job := VoiceFixtures.Recognition.new()
		job.auto_complete = false
		held.append(job)
		return job
	service.compare_last()
	await get_tree().process_frame
	_check(service._comparisons.size() == 1, "comparison recognition is registered for lifecycle cancellation")
	service.cancel()
	_check(service._comparisons.is_empty() and bool(held[0].stopped), "pause/leave cancels the comparison stream immediately")
	service.forget_keys()
	_check(service.ready_problem().contains("OpenAI") and service._last_pcm.is_empty(), "forget clears both configured keys and the in-memory comparison recording")
	service.queue_free()
	await get_tree().process_frame


func _test_binary_http() -> void:
	var http := VoiceHttp.new()
	add_child(http)
	var job := VoiceHttp.Job.new()
	job.request = HTTPRequest.new()
	http.add_child(job.request)
	http._jobs[1] = job
	var responses: Array[Dictionary] = []
	job.completed.connect(func(result: Dictionary) -> void: responses.append(result))
	var binary := PackedByteArray([0xff, 0x80, 0x00, 0x01])
	http._received(HTTPRequest.RESULT_SUCCESS, 200, ["Content-Type: audio/pcm"], binary, 1)
	_check(responses.size() == 1 and responses[0].body == binary and (responses[0].json as Dictionary).is_empty(), "successful raw TTS bytes bypass UTF-8/JSON decoding")
	http.queue_free()
	await get_tree().process_frame


func _test_delayed_speech_token() -> void:
	var http := VoiceFixtures.DelayedTokenHttp.new()
	add_child(http)
	var recognition := VoiceRecognition.new()
	add_child(recognition)
	var results: Array[Dictionary] = []
	recognition.completed.connect(func(result: Dictionary) -> void: results.append(result))
	# This production token path yields just like OpenAI's browser client-secret
	# request. The socket exists in the tree before any connection is started.
	recognition.start("cartesia_openai", "fixture-key", "ink-2", http)
	recognition.push_pcm(VoiceFixtures.tone())
	recognition.finish()
	for i in 4: await get_tree().process_frame
	_check(results.is_empty(), "waiting for a speech token cannot time out an unstarted socket")
	http.respond.emit({"ok": false, "error": "Fixture token permission denied."})
	_check(results.size() == 1 and str(results[0].get("error", "")) == "Fixture token permission denied.", "a delayed token failure retains its actual error instead of a premature stream timeout")
	recognition.queue_free()
	recognition = VoiceRecognition.new()
	add_child(recognition)
	var cancelled_results: Array[Dictionary] = []
	recognition.completed.connect(func(result: Dictionary) -> void: cancelled_results.append(result))
	recognition.start("cartesia_openai", "fixture-key", "ink-2", http)
	await get_tree().process_frame
	recognition.cancel()
	http.respond.emit({"ok": true, "json": {"token": "fixture-token-never-connect"}})
	for i in 4: await get_tree().process_frame
	_check(cancelled_results.size() == 1 and bool(cancelled_results[0].get("cancelled", false)) and not recognition._socket._started, "a late token cannot connect a cancelled capture")
	recognition.queue_free()
	http.queue_free()
	await get_tree().process_frame


func _test_socket_timeout() -> void:
	var server := VoiceFixtures.SpeechServer.new()
	add_child(server)
	var error := server.listen()
	_check(error == OK, "local timeout server starts")
	if error != OK:
		server.queue_free()
		return
	var socket := VoiceSocket.new()
	add_child(socket)
	var errors: PackedStringArray = []
	socket.failed.connect(func(message: String) -> void: errors.append(message))
	socket.start(server.url(), [], [], 0.001)
	for i in 8: await get_tree().process_frame
	_check(errors == PackedStringArray(["Speech stream timed out."]) and not socket.is_processing(), "a genuinely expired started socket fails once and stops processing")
	socket.start(server.url())
	for i in 4: await get_tree().process_frame
	_check(errors.size() == 1 and not socket.is_processing(), "a retired socket cannot reconnect or emit another failure")
	socket.queue_free()
	server.queue_free()
	await get_tree().process_frame


func _test_openai_stream() -> void:
	var server := VoiceFixtures.SpeechServer.new()
	add_child(server)
	var error := server.listen()
	_check(error == OK, "local speech server starts for the real WebSocket regression")
	if error != OK:
		server.queue_free()
		return
	var recognition := VoiceRecognition.new()
	add_child(recognition)
	recognition._provider = "openai"
	recognition._model = "gpt-live-transcribe"
	recognition._socket = VoiceSocket.new()
	recognition.add_child(recognition._socket)
	recognition._socket.packet.connect(recognition._packet)
	recognition._socket.failed.connect(recognition._failed)
	var results: Array[Dictionary] = []
	var received_pcm := PackedByteArray()
	var commits: Array[Dictionary] = []
	recognition.completed.connect(func(result: Dictionary) -> void: results.append(result))
	server.packet.connect(func(event: Dictionary) -> void:
		match str(event.get("type", "")):
			"session.update":
				_check(str(event.session.type) == "transcription" and event.session.audio.input.turn_detection == null, "OpenAI transcription starts in explicit commit mode")
				server.send({"type": "session.updated"})
			"input_audio_buffer.append": received_pcm.append_array(Marshalls.base64_to_raw(str(event.audio)))
			"input_audio_buffer.commit":
				commits.append(event)
				server.send({"type": "conversation.item.input_audio_transcription.completed", "transcript": "Anvil, grid zero eight three two six seven."})
	)
	var pcm := VoiceFixtures.tone()
	recognition.push_pcm(pcm)
	recognition.finish()
	for i in 4: await get_tree().process_frame
	_check(results.is_empty(), "audio and release can wait through token latency before the OpenAI socket starts")
	recognition._socket.start(server.url(), [], [], 2.0)
	for i in 200:
		if not results.is_empty(): break
		await get_tree().process_frame
	_check(results.size() == 1 and bool(results[0].get("ok", false)), "an idle socket subsequently connects and completes a real OpenAI-shaped WebSocket turn")
	_check(received_pcm == pcm and commits.size() == 1, "queued capture reaches the socket verbatim and commits once after session readiness")
	for i in 4: await get_tree().process_frame
	_check(results.size() == 1, "a completed stream cannot emit a late disconnect or timeout")
	recognition.queue_free()
	server.queue_free()
	await get_tree().process_frame


func _test_openai_speech() -> void:
	var server := VoiceFixtures.SpeechServer.new()
	add_child(server)
	var error := server.listen()
	_check(error == OK, "local pilot speech server starts")
	if error != OK:
		server.queue_free()
		return
	var synthesis := VoiceSynthesis.new()
	add_child(synthesis)
	synthesis._config = {"openai_tts": "gpt-realtime-2.1-mini"}
	synthesis._voice = "cedar"
	synthesis._spoken = "Anvil, running in."
	synthesis._socket = VoiceSocket.new()
	synthesis.add_child(synthesis._socket)
	synthesis._socket.packet.connect(synthesis._packet)
	synthesis._socket.failed.connect(synthesis._failed)
	var results: Array[Dictionary] = []
	var requests: Array[Dictionary] = []
	synthesis.completed.connect(func(result: Dictionary) -> void: results.append(result))
	var pcm := VoiceFixtures.tone()
	server.packet.connect(func(event: Dictionary) -> void:
		match str(event.get("type", "")):
			"session.update":
				_check(str(event.session.type) == "realtime" and event.session.output_modalities == ["audio"], "prepared OpenAI speech requests a GA realtime audio session")
				server.send({"type": "session.updated"})
			"response.create":
				requests.append(event)
				_check(str(event.response.conversation) == "none" and str(event.response.instructions).contains("Anvil, running in."), "pilot speech reads only the prepared line outside a conversation")
				server.send({"type": "response.output_audio.delta", "delta": Marshalls.raw_to_base64(pcm)})
				server.send({"type": "response.output_audio_transcript.done", "transcript": "Anvil, running in."})
				server.send({"type": "response.done", "response": {"status": "completed"}})
	)
	for i in 4: await get_tree().process_frame
	_check(results.is_empty(), "pilot synthesis can await a browser token without a false timeout")
	synthesis._socket.start(server.url(), [], [], 2.0)
	for i in 200:
		if not results.is_empty(): break
		await get_tree().process_frame
	_check(results.size() == 1 and bool(results[0].get("ok", false)) and requests.size() == 1, "prepared pilot speech completes after a delayed socket start")
	_check(results.size() == 1 and results[0].get("pcm", PackedByteArray()) == VoiceAudio.radio_pcm(pcm), "real speech packets remain buffered and checked before playback")
	synthesis.queue_free()
	server.queue_free()
	await get_tree().process_frame


func _test_final_transcript() -> void:
	var recognition := VoiceRecognition.new()
	add_child(recognition)
	recognition._provider = "cartesia_openai"
	recognition._released = true
	recognition._socket = VoiceSocket.new()
	recognition.add_child(recognition._socket)
	var results: Array[Dictionary] = []
	recognition.completed.connect(func(result: Dictionary) -> void: results.append(result))
	recognition._packet({"type": "transcript", "is_final": false, "text": "wrong partial"})
	recognition._packet({"type": "transcript", "is_final": true, "text": "An"})
	recognition._packet({"type": "transcript", "is_final": true, "text": "vil, grid 083-267."})
	_check(results.is_empty(), "final text chunks still wait for explicit provider flush completion")
	recognition._packet({"type": "flush_done"})
	_check(results.size() == 1 and str(results[0].transcript) == "Anvil, grid 083-267.", "Cartesia deltas join verbatim without injecting spaces into words")
	recognition.queue_free()
	await get_tree().process_frame


func _test_vault() -> void:
	var prefix := "/tmp/talk-on-voice-vault-%d" % Time.get_ticks_usec()
	var vault := VoiceVault.new(prefix)
	_check(vault.save_credentials({"openai": "fixture-encryption-secret", "cartesia": "fixture-other-secret"}), "native credentials save without a passphrase")
	var encrypted := FileAccess.get_file_as_bytes(prefix + ".credentials")
	_check(not encrypted.hex_encode().contains("fixture-encryption-secret".to_utf8_buffer().hex_encode()), "saved credentials are encrypted rather than plain JSON")
	var reloaded := VoiceVault.new(prefix)
	_check(str(reloaded.load_credentials().get("openai", "")) == "fixture-encryption-secret", "fresh vault instance automatically decrypts with its generated local device key")
	_check(FileAccess.get_file_as_bytes(prefix + ".device").size() == 32, "generated key is 256 bits")
	vault.forget()
	_check(not FileAccess.file_exists(prefix + ".credentials") and not FileAccess.file_exists(prefix + ".device"), "forget removes ciphertext and its local key")


func _test_protocols() -> void:
	var input := {"action": "clear", "recipient": "Anvil", "grid": null, "heading": null, "needs_clarification": false, "clarification": ""}
	_check(RadioInterpreter.validate_instruction(input), "explicit no-coordinate clearance fits the shared schema")
	input.heading = 360
	_check(not RadioInterpreter.validate_instruction(input), "out-of-range bearing cannot escape schema validation")
	input.heading = null
	input.grid = "83-267"
	_check(not RadioInterpreter.validate_instruction(input), "lost leading-zero grid is rejected instead of silently repaired")
	var response := RadioInterpreter.parse_response({"status": "completed", "output": [{"content": [{"type": "refusal"}]}]}, "anything")
	_check(not bool(response.ok), "model refusals are handled without executing a command")
	_check(VoiceAudio.spoken_text("Grid 083-267, frequency 124.35") == "Grid zero eight three break two six seven, frequency one two four decimal three five", "speech preserves grid and frequency digits with an explicit group break")
	var request := VoiceSynthesis.cartesia_request("Grid zero eight three", "fighter", "sonic-3.6-2026-08-27")
	_check(str(request.voice) != str(VoiceSynthesis.cartesia_request("test", "dive_bomber", "test").voice), "actual aircraft IDs select distinct pilot voices")
	_check(str(request.normalization) == "off" and int(request.output_format.sample_rate) == 24000, "Cartesia speaks prepared digits in the shared PCM format")
	var maximum := PackedByteArray()
	maximum.resize(24000)
	for i in 12000: maximum.encode_s16(i * 2, 32767 if i % 2 == 0 else -32768)
	_check(float(VoiceAudio.pcm_metrics(VoiceAudio.radio_pcm(maximum)).peak) <= 0.651, "both playback backends receive finite peak-capped speech")


func _test_binding_migration() -> void:
	var prefix := "/tmp/talk-on-bindings-%d" % OS.get_process_id()
	var settings_path := prefix + ".cfg"
	var saved := ConfigFile.new()
	saved.set_value("voice","ptt_key","T")
	saved.set_value("voice","ab_key","H")
	saved.set_value("voice","microphone","fixture-custom-mic")
	saved.set_value("voice","speech_gain",.42)
	saved.save(settings_path)
	var vault := VoiceVault.new(prefix)
	vault.save_credentials({"openai":"fixture-migration-key","cartesia":"fixture-migration-cartesia"})
	var encrypted := FileAccess.get_file_as_bytes(prefix+".credentials")
	var device_key := FileAccess.get_file_as_bytes(prefix+".device")
	var service := VoiceRadioController.new()
	service.config_path = settings_path
	service._vault = vault
	service.device = VoiceFixtures.Device.new()
	add_child(service)
	_check(service.settings().ptt_key == "E" and service.settings().ab_key == "H" and service.settings().microphone == "fixture-custom-mic" and is_equal_approx(float(service.settings().speech_gain),.42), "legacy desktop default T migrates to E while custom controls, microphone and gain survive")
	_check(bool(service.settings().openai_configured) and FileAccess.get_file_as_bytes(prefix+".credentials") == encrypted and FileAccess.get_file_as_bytes(prefix+".device") == device_key,"desktop binding migration leaves encrypted credentials and the device key untouched")
	saved.load(settings_path)
	_check(int(saved.get_value("voice","bindings_version",0)) == VoiceRadioController.BINDINGS_VERSION and saved.get_value("voice","ptt_key") == "E","desktop migration persists its completion marker")
	service.save_settings({"ptt_key":"T"})
	service.queue_free()
	await get_tree().process_frame
	var reloaded := VoiceRadioController.new()
	reloaded.config_path = settings_path
	reloaded._vault = VoiceVault.new(prefix)
	reloaded.device = VoiceFixtures.Device.new()
	add_child(reloaded)
	_check(reloaded.settings().ptt_key == "T" and reloaded.settings().ab_key == "H","an explicit later T rebind survives desktop reload after the migration")
	reloaded.queue_free()
	await get_tree().process_frame
	var browser := VoiceRadioController.new()
	browser.persist_settings = false
	var device := StoredDevice.new()
	browser.device = device
	add_child(browser)
	browser.persist_settings = true # Ready already ran with isolated persistence disabled.
	browser.device_event({"type":"loaded","config":{"ptt_key":"T","ab_key":"G"},"credentials":{"openai":"fixture-browser-key","cartesia":"fixture-browser-cartesia"}})
	_check(browser.settings().ptt_key == "E" and device.saved_config.ptt_key == "E" and device.saved_config.ab_key == "G" and device.saved_keys.openai == "fixture-browser-key","browser loaded settings migrate once through the real save boundary while preserving keys and custom A/B")
	device.saved_config.ptt_key = "T"
	browser.device_event({"type":"loaded","config":device.saved_config,"credentials":device.saved_keys})
	_check(browser.settings().ptt_key == "T","versioned browser settings preserve an explicit T rebind")
	browser.device_event({"type":"loaded","config":{"ptt_key":"G","ab_key":"H"},"credentials":device.saved_keys})
	_check(browser.settings().ptt_key == "G" and browser.settings().ab_key == "H","nondefault legacy PTT bindings remain customized")
	browser.persist_settings = false
	browser.queue_free()
	await get_tree().process_frame
	for suffix: String in [".cfg",".credentials",".device"]: DirAccess.remove_absolute(prefix+suffix)
