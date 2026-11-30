extends Node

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
	_test_vault()
	_test_protocols()
	await _test_binary_http()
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
