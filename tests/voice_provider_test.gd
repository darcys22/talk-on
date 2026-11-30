extends Node

class StoredDevice extends VoiceFixtures.Device:
	var saved_config := {}
	var saved_keys := {}
	func save_browser(config: Dictionary, credentials: Dictionary) -> void:
		saved_config = config.duplicate(true)
		saved_keys = credentials.duplicate(true)

class QuotaHttp extends VoiceFixtures.TranscriptionReplyHttp:
	func send_json(url: String, _headers: PackedStringArray, body: Dictionary, _method: int = HTTPClient.METHOD_POST) -> Dictionary:
		calls.append({"url":url,"body":body.duplicate(true)})
		await get_tree().process_frame
		return {"ok":false,"status":429,"json":{},"error":VoiceHttp.provider_error({"error":{"type":"insufficient_quota","code":"credit_balance_exhausted","message":"fixture-hidden-service-data"}},"Rejected.",429)}

class HeldSynthesis extends VoiceSynthesis:
	func start(_text: String, _flight: String, _model: String, _key: String, _http: VoiceHttp) -> void: pass

class SpeechSocket extends VoiceSocket:
	var sent: Array[Dictionary] = []
	func send_json(value: Dictionary) -> void: sent.append(value.duplicate(true))

var _speech_sequence := 0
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
	_test_interpretation_context()
	await _test_binary_http()
	await _test_http_errors()
	await _test_socket_timeout()
	await _test_openai_upload()
	await _test_upload_validation()
	await _test_model_access()
	await _test_transcript_events()
	await _test_interpreter_quota()
	await _test_error_stages()
	await _test_openai_speech()
	_test_synthesis_guardrails()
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
	service.save_settings({"unexpected_secret": "must-not-export"}, "fixture-openai-key")
	_check(service.ready_problem() == "", "configured OpenAI key is usable")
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
	_check(service._recorded.is_empty(), "release discards the controller's raw microphone recording")
	service.download_evaluation()
	_check(device.exported.contains('"transcript"') and device.exported.contains('"interpret_ms"'), "OpenAI diagnostics retain recognized words and processing timings")
	_check(not device.exported.contains("fixture-openai-key") and not device.exported.contains("must-not-export"), "diagnostic exports contain neither keys nor unrecognized settings")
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
	service.begin_ptt({"utterance_id":"pending-cancel","receiver":"A","callsign":"Anvil"})
	device.pcm_chunk.emit(VoiceFixtures.tone())
	service.end_ptt()
	service.cancel()
	_check(service._recognitions.is_empty() and bool(held[0].stopped), "pause/leave cancels the outstanding microphone transaction immediately")
	service.forget_keys()
	_check(service.ready_problem().contains("OpenAI") and service._recorded.is_empty(), "forget removes the configured key and retains no microphone recording")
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


func _test_http_errors() -> void:
	var http := VoiceHttp.new()
	add_child(http)
	var cases := [
		{"status":401,"details":{"code":"invalid_api_key","param":null},"tag":"invalid_api_key"},
		{"status":404,"details":{"code":"model_not_found","param":"model"},"tag":"model_not_found; model"},
		{"status":429,"details":{"code":"rate_limit_exceeded","type":"rate_limit_error"},"tag":"rate_limit_exceeded"},
		{"status":429,"details":{"code":"credit_balance_exhausted","type":"insufficient_quota"},"tag":"credit_balance_exhausted"},
		{"status":429,"details":{"code":"organization_spend_limit_exceeded"},"tag":"organization_spend_limit_exceeded"},
		{"status":429,"details":{"code":"project_spend_limit_exceeded"},"tag":"project_spend_limit_exceeded"},
		{"status":429,"details":{"code":"organization_usage_limit_exceeded"},"tag":"organization_usage_limit_exceeded"},
		{"status":429,"details":{"code":"slow_down","type":"insufficient_quota"},"tag":"slow_down"},
		{"status":429,"details":{"code":"fixture-secret-raw","type":"insufficient_quota"},"tag":"insufficient_quota"},
		{"status":400,"details":{"code":"unknown_parameter","param":"session.audio.input.transcription.model"},"tag":"unknown_parameter; session.audio.input.transcription.model"},
		{"status":400,"details":{"code":"fixture-secret-raw","type":"fixture-secret-raw","param":"https://fixture-secret-raw"},"tag":"HTTP 400"}
	]
	for index in cases.size():
		var fixture: Dictionary = cases[index]
		fixture.details.message = "Never echo fixture-secret-raw, captured speech or a provider URL."
		var job := VoiceHttp.Job.new()
		job.request = HTTPRequest.new()
		http.add_child(job.request)
		http._jobs[index] = job
		var responses: Array[Dictionary] = []
		job.completed.connect(func(response: Dictionary) -> void: responses.append(response))
		var payload := {"error":fixture.details}
		http._received(HTTPRequest.RESULT_SUCCESS, int(fixture.status), ["Content-Type: application/json"], JSON.stringify(payload).to_utf8_buffer(), index)
		_check(responses.size() == 1 and not bool(responses[0].ok) and str(responses[0].error).contains(str(fixture.tag)), "HTTP rejection retains only the known actionable error identifiers")
		_check(responses.size() == 1 and not JSON.stringify(responses[0]).contains("fixture-secret-raw") and (responses[0].json as Dictionary).is_empty() and (responses[0].body as PackedByteArray).is_empty(), "raw provider errors cannot escape through messages, JSON or body fields")
	var specific := VoiceHttp.provider_error({"code":"slow_down","type":"insufficient_quota"},"Rejected.",429)
	_check(specific.contains("slow_down") and not specific.contains("quota"), "a known specific error code takes precedence over a broader quota type")
	var quota := VoiceHttp.provider_error({"type":"insufficient_quota"},"Rejected.",429)
	_check(quota.contains("quota is exhausted") and not quota.contains("Wait"), "a quota type without a recognized code cannot be presented as a transient rate limit")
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


func _test_openai_upload() -> void:
	var server := VoiceFixtures.TranscriptionServer.new()
	add_child(server)
	var error := server.listen()
	_check(error == OK, "local transcription server starts for real multipart HTTP")
	if error != OK:
		server.queue_free()
		return
	var http := VoiceFixtures.TranscriptionHttp.new()
	http.server_url = server.url()
	add_child(http)
	var recognition := VoiceRecognition.new()
	add_child(recognition)
	var results: Array[Dictionary] = []
	recognition.completed.connect(func(result: Dictionary) -> void: results.append(result))
	recognition.start("fixture-upload-key", "gpt-transcribe", http)
	var pcm := VoiceFixtures.tone()
	recognition.push_pcm(pcm.slice(0, 12000))
	for i in 4: await get_tree().process_frame
	_check(http.requested_urls.is_empty() and results.is_empty(), "OpenAI capture sends no partial recording")
	recognition.push_pcm(pcm.slice(12000))
	recognition.finish()
	recognition.finish()
	for i in 200:
		if not server.request_body.is_empty(): break
		await get_tree().process_frame
	_check(http.requested_urls == PackedStringArray(["https://api.openai.com/v1/audio/transcriptions"]), "release starts exactly one OpenAI file transcription request")
	_check(not server.request_body.is_empty() and results.is_empty(), "the real HTTP request can wait for the provider without a false socket timeout")
	var content_type := ""
	for header in server.request_headers:
		if header.to_lower().begins_with("content-type:"): content_type = header
	var boundary := content_type.get_slice("boundary=", 1)
	_check(not boundary.is_empty(), "multipart content type includes its generated boundary")
	var body_text := server.request_body.get_string_from_ascii()
	_check(body_text.contains('name="model"\r\n\r\ngpt-transcribe\r\n') and body_text.contains('name="response_format"\r\n\r\njson\r\n'), "the request selects the documented file model and final JSON response")
	var file_header := 'Content-Disposition: form-data; name="file"; filename="radio.wav"\r\nContent-Type: audio/wav\r\n\r\n'
	var file_start := body_text.find(file_header) + file_header.length()
	var file_end := server.request_body.size() - ("\r\n--%s--\r\n" % boundary).length()
	var wav := server.request_body.slice(file_start, file_end)
	_check(wav.size() == pcm.size() + 44 and wav.slice(0,4).get_string_from_ascii() == "RIFF" and wav.slice(8,12).get_string_from_ascii() == "WAVE", "uploaded audio carries a complete WAV container rather than raw PCM")
	_check(wav.size() >= 44 and wav.decode_u32(24) == 24000 and wav.decode_u16(22) == 1 and wav.decode_u16(34) == 16 and wav.decode_u32(40) == pcm.size() and wav.slice(44) == pcm, "WAV metadata and exact captured signed PCM agree")
	var loaded := AudioStreamWAV.load_from_buffer(wav)
	_check(loaded != null and loaded.mix_rate == VoiceAudio.SAMPLE_RATE and loaded.data == pcm, "Godot's independent WAV decoder reads the upload with the original samples")
	server.respond({"text":"Anvil, grid 083-267, heading 180."})
	for i in 200:
		if not results.is_empty(): break
		await get_tree().process_frame
	_check(results.size() == 1 and bool(results[0].get("ok", false)) and str(results[0].get("transcript", "")) == "Anvil, grid 083-267, heading 180.", "only the final HTTP transcript completes recognition with its exact digits")
	_check(results.size() == 1 and is_equal_approx(float(results[0].get("audio_seconds", 0)), .5), "upload reports the captured duration without its WAV or multipart headers")
	recognition.queue_free()
	http.queue_free()
	server.queue_free()
	await get_tree().process_frame
	await _test_cancelled_upload()


func _test_cancelled_upload() -> void:
	var server := VoiceFixtures.TranscriptionServer.new()
	add_child(server)
	var error := server.listen()
	_check(error == OK, "local delayed transcription server starts")
	if error != OK:
		server.queue_free()
		return
	var http := VoiceFixtures.TranscriptionHttp.new()
	http.server_url = server.url()
	add_child(http)
	var recognition := VoiceRecognition.new()
	add_child(recognition)
	var results: Array[Dictionary] = []
	recognition.completed.connect(func(result: Dictionary) -> void: results.append(result))
	recognition.start("fixture-upload-key", "gpt-transcribe", http)
	recognition.push_pcm(VoiceFixtures.tone())
	recognition.finish()
	for i in 200:
		if not server.request_body.is_empty(): break
		await get_tree().process_frame
	recognition.cancel()
	recognition.queue_free()
	await get_tree().process_frame
	server.respond({"text":"Anvil, CLEARED HOT."})
	for i in 8: await get_tree().process_frame
	_check(results.size() == 1 and bool(results[0].get("cancelled", false)), "a final transcript arriving after upload cancellation cannot complete another instruction")
	var invalid := VoiceRecognition.new()
	add_child(invalid)
	var invalid_results: Array[Dictionary] = []
	invalid.completed.connect(func(result: Dictionary) -> void: invalid_results.append(result))
	invalid.start("fixture-upload-key", "gpt-transcribe", http)
	invalid.push_pcm(PackedByteArray([1,2,3]))
	invalid.finish()
	_check(invalid_results.size() == 1 and not bool(invalid_results[0].get("ok", true)) and http.requested_urls.size() == 1, "unaligned PCM is rejected locally before an upload can begin")
	invalid.queue_free()
	http.queue_free()
	server.queue_free()
	await get_tree().process_frame


func _test_upload_validation() -> void:
	var http := VoiceFixtures.TranscriptionReplyHttp.new()
	add_child(http)
	for reply: Dictionary in [{}, {"text":null}, {"text":180}, {"text":""}]:
		http.reply = reply
		var recognition := VoiceRecognition.new()
		add_child(recognition)
		var results: Array[Dictionary] = []
		recognition.completed.connect(func(result: Dictionary) -> void: results.append(result))
		recognition.start("fixture-key", "gpt-transcribe", http)
		recognition.push_pcm(VoiceFixtures.tone())
		recognition.finish()
		for i in 4: await get_tree().process_frame
		var expected := "No speech was recognized" if reply.get("text") is String else "returned no final transcript"
		_check(results.size() == 1 and not bool(results[0].get("ok", true)) and str(results[0].get("error", "")).contains(expected), "malformed provider replies are distinguished from a valid empty transcript")
		recognition.queue_free()
	var cancelled := VoiceRecognition.new()
	add_child(cancelled)
	cancelled.start("fixture-key", "gpt-transcribe", http)
	cancelled.push_pcm(VoiceFixtures.tone())
	var before := http.requests
	cancelled.cancel()
	cancelled.finish()
	_check(http.requests == before and cancelled._key.is_empty() and cancelled._audio.is_empty(), "cancelling before release discards capture and credentials without any upload")
	cancelled.queue_free()
	http.queue_free()
	await get_tree().process_frame


func _test_model_access() -> void:
	var service := VoiceRadioController.new()
	service.persist_settings = false
	service.device = VoiceFixtures.Device.new()
	var http := VoiceFixtures.ModelAccessHttp.new()
	service.transport = http
	var errors: PackedStringArray = []
	service.error_occurred.connect(func(message: String) -> void: errors.append(message))
	add_child(service)
	service.save_settings({}, "fixture-openai-key")
	await service.test_connection()
	_check(http.requests.size() == 3 and str(http.requests[0].url).ends_with("/gpt-transcribe") and str(http.requests[1].url).ends_with("/gpt-6.2-sol") and str(http.requests[2].url).ends_with("/gpt-realtime-2.1-mini"), "OpenAI connection checks cover recognition, interpretation and pilot speech models in order")
	_check(errors.is_empty() and service.status.begins_with("OpenAI model access passed"), "model access checks pass without uploading microphone audio")
	http.requests.clear()
	http.unavailable_model = "gpt-transcribe"
	await service.test_connection()
	_check(http.requests.size() == 1 and errors.size() == 1 and errors[0].begins_with("OpenAI speech recognition:") and errors[0].contains("model_not_found"), "a missing recognition model fails its own stage before claiming connection success")
	service.queue_free()
	await get_tree().process_frame


func _test_interpreter_quota() -> void:
	var service := VoiceRadioController.new()
	service.persist_settings = false
	var device := VoiceFixtures.Device.new()
	var http := QuotaHttp.new()
	http.reply = {"text":"Anvil, grid 083-267, heading 180."}
	service.device = device
	service.transport = http
	var errors: PackedStringArray = []
	var applied: Array[Dictionary] = []
	var transcripts: Array[Dictionary] = []
	service.error_occurred.connect(func(message: String) -> void: errors.append(message))
	service.instruction_ready.connect(func(_context: Dictionary, instruction: Dictionary) -> void: applied.append(instruction))
	service.transcript_ready.connect(func(context: Dictionary, transcript: String) -> void: transcripts.append({"context":context,"text":transcript,"requests":http.calls.size()}))
	add_child(service)
	service.save_settings({}, "fixture-quota-key")
	_check(service.begin_ptt({"utterance_id":"quota-transcript","receiver":"A","flight":"dive_bomber","callsign":"Anvil"}), "recognition begins through the production controller and upload path")
	device.pcm_chunk.emit(VoiceFixtures.tone())
	service.end_ptt()
	for i in 5: await get_tree().process_frame
	_check(http.requests == 1 and http.calls.size() == 1 and str(http.calls[0].url) == "https://api.openai.com/v1/responses" and str(http.calls[0].body.input).contains("Anvil, grid 083-267, heading 180."), "the recognized OpenAI transcript reaches the command interpreter exactly once")
	_check(transcripts.size() == 1 and str(transcripts[0].text) == "Anvil, grid 083-267, heading 180." and int(transcripts[0].requests) == 0, "final words are available for wall ink before the command request")
	_check(errors.size() == 1 and errors[0].begins_with("OpenAI command interpretation:") and errors[0].contains("credit_balance_exhausted") and errors[0].count("OpenAI command interpretation:") == 1, "an interpreter quota error identifies OpenAI and the failing step once")
	_check(applied.is_empty() and device.played.is_empty() and service._active.is_empty(), "an interpreter quota rejection applies no command or pilot speech")
	_check(bool(service.settings().openai_configured) and not service.settings().has("provider"), "a rejected command preserves the OpenAI key without restoring obsolete route settings")
	_check(not service.evaluation_export().contains("fixture-quota-key") and not service.evaluation_export().contains("fixture-hidden-service-data"), "failure diagnostics expose neither credentials nor echoed service text")
	service.queue_free()
	await get_tree().process_frame


func _test_transcript_events() -> void:
	var service := VoiceRadioController.new()
	service.persist_settings = false
	var device := VoiceFixtures.Device.new()
	var http := VoiceFixtures.Http.new()
	var jobs: Array[VoiceRecognition] = []
	service.device = device
	service.transport = http
	service.recognition_factory = func() -> VoiceRecognition:
		var job := VoiceFixtures.Recognition.new()
		job.auto_complete = false
		jobs.append(job)
		return job
	var transcripts: Array[Dictionary] = []
	var instructions: Array[Dictionary] = []
	service.transcript_ready.connect(func(context: Dictionary, transcript: String) -> void:
		transcripts.append({"context":context,"text":transcript,"requests":http.calls.size()})
		# Mutating a nested value on the deep copy cannot change the issued
		# context that interpretation will later return to Radio.
		if context.has("fixture_nested"): context.fixture_nested.value = "observer-copy"
	)
	service.instruction_ready.connect(func(context: Dictionary, _instruction: Dictionary) -> void: instructions.append(context))
	add_child(service)
	service.save_settings({}, "fixture-key")
	var context := {"utterance_id":"transcript-event","receiver":"A","flight":"dive_bomber","fixture_nested":{"value":"issued"}}
	service.begin_ptt(context)
	context.receiver = "B"
	context.fixture_nested.value = "caller-copy"
	device.pcm_chunk.emit(VoiceFixtures.tone())
	_check(transcripts.is_empty() and http.calls.is_empty(), "captured partial microphone audio cannot emit transcript ink")
	service.end_ptt()
	var final := {"ok":true,"transcript":"Anvil, grid 083-267.","elapsed_ms":1,"audio_seconds":.5}
	jobs[0].completed.emit(final)
	jobs[0].completed.emit(final)
	_check(transcripts.size() == 1 and (transcripts[0].context as Dictionary).is_read_only() and transcripts[0].context.receiver == "A" and int(transcripts[0].requests) == 0, "one final transcript exposes a read-only issued-context copy before interpretation starts")
	_check(http.calls.size() == 1, "duplicate recognition callbacks cannot print or interpret a second transmission")
	for i in 4: await get_tree().process_frame
	_check(instructions.size() == 1 and instructions[0].fixture_nested.value == "issued", "transcript observers cannot alter the private issued context by changing their deep copy")
	service.begin_ptt({"utterance_id":"cancelled-transcript","receiver":"A"})
	device.pcm_chunk.emit(VoiceFixtures.tone())
	service.end_ptt()
	service.cancel()
	jobs[1].completed.emit(final)
	_check(transcripts.size() == 1 and http.calls.size() == 1, "a final result after capture cancellation cannot print words or reach the LLM")
	service.queue_free()
	await get_tree().process_frame


func _test_error_stages() -> void:
	var service := VoiceRadioController.new()
	service.persist_settings = false
	var device := VoiceFixtures.Device.new()
	service.device = device
	service.transport = VoiceFixtures.Http.new()
	var recognitions: Array[VoiceRecognition] = []
	service.recognition_factory = func() -> VoiceRecognition:
		var job := VoiceFixtures.Recognition.new()
		job.auto_complete = false
		recognitions.append(job)
		return job
	var errors: PackedStringArray = []
	service.error_occurred.connect(func(message: String) -> void: errors.append(message))
	add_child(service)
	service.save_settings({}, "fixture-key")
	service.begin_ptt({"utterance_id":"stt-error","receiver":"A","callsign":"Anvil"})
	device.pcm_chunk.emit(VoiceFixtures.tone())
	service.end_ptt()
	recognitions[0].completed.emit({"ok":false,"error":VoiceHttp.provider_error({"code":"rate_limit_exceeded"},"Rejected.",429)})
	_check(errors.size() == 1 and errors[0].begins_with("OpenAI speech recognition:") and errors[0].contains("rate_limit_exceeded"), "recognition errors identify the OpenAI speech step")
	var held: Array[HeldSynthesis] = []
	service.synthesis_factory = func() -> VoiceSynthesis:
		var job := HeldSynthesis.new()
		held.append(job)
		return job
	service.speak({"id":"pilot-speech-error","flight":"dive_bomber","text":"Anvil, ready."},["A"])
	held[0].completed.emit({"ok":false,"error":VoiceHttp.provider_error({"code":"insufficient_quota"},"Rejected.",429)})
	_check(errors.size() == 2 and errors[1].begins_with("OpenAI pilot speech:") and errors[1].contains("insufficient_quota") and errors[1].count("OpenAI pilot speech:") == 1, "synthesis errors identify the OpenAI pilot speech step once")
	service.queue_free()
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
	synthesis._model = "gpt-realtime-2.1-mini"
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
				_check(not event.session.has("model"), "a pilot speech session update cannot try to change its creation-time model")
				server.send({"type": "session.updated"})
				server.send({"type": "session.updated"})
			"response.create":
				requests.append(event)
				_check(str(event.response.conversation) == "none" and str(event.response.instructions).contains("Anvil, running in."), "pilot speech reads only the prepared line outside a conversation")
				server.send(_speech_packet("response.created", {"response":{"id":"foreign-response","metadata":{"talk_on_speech":"not-this-job"}}}))
				server.send(_speech_packet("response.created", {"response":{"id":"speech-response","metadata":event.response.metadata}}))
				server.send(_speech_packet("response.output_item.added", {"item":{"id":"speech-item","type":"message","role":"assistant"}}))
				server.send(_speech_packet("response.content_part.added", {"part":{"type":"audio"}}))
				var audio := _speech_packet("response.output_audio.delta", {"delta":Marshalls.raw_to_base64(pcm)})
				server.send(audio)
				server.send(audio) # A repeated event cannot append the same samples twice.
				server.send(_speech_packet("response.output_audio.delta", {"response_id":"foreign-response","delta":Marshalls.raw_to_base64(pcm)}))
				server.send(_speech_packet("response.output_audio.delta", {"item_id":"foreign-item","delta":Marshalls.raw_to_base64(pcm)}))
				server.send(_speech_packet("response.output_audio.delta", {"content_index":1,"delta":Marshalls.raw_to_base64(pcm)}))
				server.send(_speech_packet("response.output_audio.done"))
				server.send(_speech_packet("response.output_audio_transcript.done", {"transcript":"Anvil, running in."}))
				server.send(_speech_packet("response.done", {"response":{"id":"foreign-response","status":"completed"}}))
				server.send(_speech_packet("response.done", {"response":_speech_snapshot("Anvil, running in.")}))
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


func _speech_packet(type: String, fields: Dictionary = {}) -> Dictionary:
	_speech_sequence += 1
	var event := {"type":type,"event_id":"speech-event-%d" % _speech_sequence,"response_id":"speech-response","item_id":"speech-item","output_index":0,"content_index":0}
	event.merge(fields,true)
	return event


func _speech_snapshot(transcript: String) -> Dictionary:
	return {"id":"speech-response","status":"completed","output":[{"id":"speech-item","type":"message","role":"assistant","content":[{"type":"output_audio","transcript":transcript}]}]}


func _prepared_speech(text: String) -> VoiceSynthesis:
	var job := VoiceSynthesis.new()
	add_child(job)
	job._model = "fixture-model"
	job._voice = "cedar"
	job._spoken = VoiceAudio.spoken_text(text)
	job._socket = SpeechSocket.new()
	job.add_child(job._socket)
	job._packet({"type":"session.created"})
	job._packet({"type":"session.updated"})
	job._packet(_speech_packet("response.created", {"response":{"id":"speech-response","metadata":{"talk_on_speech":job._request_tag}}}))
	job._packet(_speech_packet("response.output_item.added", {"item":{"id":"speech-item","type":"message","role":"assistant"}}))
	job._packet(_speech_packet("response.content_part.added", {"part":{"type":"audio"}}))
	return job


func _finish_speech(job: VoiceSynthesis, transcript: String, final_event: bool = true, snapshot: bool = true) -> void:
	job._packet(_speech_packet("response.output_audio.delta", {"delta":Marshalls.raw_to_base64(VoiceFixtures.tone())}))
	job._packet(_speech_packet("response.output_audio.done"))
	if final_event: job._packet(_speech_packet("response.output_audio_transcript.done", {"transcript":transcript}))
	job._packet(_speech_packet("response.done", {"response":_speech_snapshot(transcript) if snapshot else {"id":"speech-response","status":"completed"}}))


func _test_synthesis_guardrails() -> void:
	var job := _prepared_speech("Anvil, confirm readback. We're inbound on VHF.")
	var results: Array[Dictionary] = []
	job.completed.connect(func(result: Dictionary) -> void: results.append(result))
	job._packet({"type":"session.created"})
	job._packet({"type":"session.updated"})
	job._packet({"type":"session.updated"})
	var sent: Array[Dictionary] = (job._socket as SpeechSocket).sent
	_check(sent.size() == 2 and str(sent[0].type) == "session.update" and str(sent[1].type) == "response.create", "duplicate session events cannot issue another pilot speech generation")
	_finish_speech(job,"Anvil, confirm read back. We are inbound on V. H. F.")
	_check(results.size() == 1 and bool(results[0].get("ok",false)), "harmless readback spacing, unambiguous contractions and radio acronym punctuation preserve the prepared words")
	job.free()
	var expected := "Anvil, grid 083-267, heading 180."
	for actual: String in ["Anvil, grid 083-268, heading 180.", "Anvil, grid 083-267, heading 181.", "Anvil, grid 083267, heading 180.", "Magpie, grid 083-267, heading 180.", "An vil, grid 083-267, heading 180.", "Anvil, grid 083-267, heading 180. Goodbye."]:
		job = _prepared_speech(expected)
		var rejected: Array[Dictionary] = []
		job.completed.connect(func(result: Dictionary) -> void: rejected.append(result))
		_finish_speech(job,actual)
		_check(rejected.size() == 1 and not bool(rejected[0].get("ok",true)) and not rejected[0].has("pcm") and str(rejected[0].get("error","")).contains("did not match"), "changed figures, missing grid breaks, different callsigns and added words cannot pass pilot speech validation")
		job.free()
	_check(VoiceSynthesis.normalize_words("Do not release.") != VoiceSynthesis.normalize_words("Do release.") and VoiceSynthesis.normalize_words("He's inbound.") != VoiceSynthesis.normalize_words("He is inbound."), "negations stay present and ambiguous contractions are not expanded")
	job = _prepared_speech(expected)
	var missing: Array[Dictionary] = []
	job.completed.connect(func(result: Dictionary) -> void: missing.append(result))
	job._packet(_speech_packet("response.output_audio_transcript.delta", {"delta":VoiceAudio.spoken_text(expected)}))
	_finish_speech(job,"",false,false)
	_check(missing.size() == 1 and str(missing[0].get("error","")).contains("no final transcript") and not missing[0].has("pcm"), "a missing final protocol transcript is distinguished from changed words, even when partial text matched")
	job.free()
	job = _prepared_speech(expected)
	var snapshot: Array[Dictionary] = []
	job.completed.connect(func(result: Dictionary) -> void: snapshot.append(result))
	_finish_speech(job,expected,false,true)
	_check(snapshot.size() == 1 and bool(snapshot[0].get("ok",false)), "the same response's final audio-item snapshot can provide its complete transcript")
	job.free()
	job = _prepared_speech(expected)
	var conflict: Array[Dictionary] = []
	job.completed.connect(func(result: Dictionary) -> void: conflict.append(result))
	job._packet(_speech_packet("response.output_audio_transcript.done", {"transcript":expected}))
	_finish_speech(job,"Anvil, grid 083-268, heading 180.",false,true)
	_check(conflict.size() == 1 and str(conflict[0].get("error","")).contains("conflicting final transcripts") and not conflict[0].has("pcm"), "conflicting final protocol snapshots cannot replace the buffered transcript")
	job.free()
	job = _prepared_speech(expected)
	var extra: Array[Dictionary] = []
	job.completed.connect(func(result: Dictionary) -> void: extra.append(result))
	job._packet(_speech_packet("response.output_item.added", {"output_index":1,"item":{"id":"another-item","type":"message","role":"assistant"}}))
	_check(extra.size() == 1 and not bool(extra[0].get("ok",true)), "another message inside the owned response cannot be silently dropped")
	job.free()
	job = _prepared_speech(expected)
	var cancelled: Array[Dictionary] = []
	job.completed.connect(func(result: Dictionary) -> void: cancelled.append(result))
	job.cancel()
	_finish_speech(job,expected)
	job._packet({"type":"session.updated"})
	_check(cancelled.size() == 1 and bool(cancelled[0].get("cancelled",false)) and job._pcm.is_empty() and (job._socket as SpeechSocket).sent.size() == 3, "cancelled speech discards late stream packets and cannot launch another response")
	job.free()


func _test_vault() -> void:
	var prefix := "/tmp/talk-on-voice-vault-%d" % Time.get_ticks_usec()
	var vault := VoiceVault.new(prefix)
	_check(vault.save_credentials({"openai": "fixture-encryption-secret", "cartesia": "fixture-other-secret"}), "native credentials save without a passphrase and discard retired fields")
	var encrypted := FileAccess.get_file_as_bytes(prefix + ".credentials")
	_check(not encrypted.hex_encode().contains("fixture-encryption-secret".to_utf8_buffer().hex_encode()), "saved credentials are encrypted rather than plain JSON")
	var reloaded := VoiceVault.new(prefix)
	_check(reloaded.load_credentials() == {"openai": "fixture-encryption-secret"}, "fresh vault instance decrypts only the retained OpenAI secret")
	var device_key := FileAccess.get_file_as_bytes(prefix + ".device")
	_check(device_key.size() == 32, "generated key is 256 bits")
	var legacy := FileAccess.open_encrypted(prefix + ".credentials", FileAccess.WRITE, device_key)
	legacy.store_string(JSON.stringify({"openai": "fixture-preserved-secret", "cartesia": "fixture-retired-secret"}))
	legacy.close()
	_check(reloaded.load_credentials() == {"openai": "fixture-preserved-secret"}, "loading a legacy vault preserves OpenAI and removes the retired secret from runtime")
	_check(FileAccess.get_file_as_bytes(prefix + ".device") == device_key, "legacy migration preserves the generated encryption key")
	var migrated := FileAccess.open_encrypted(prefix + ".credentials", FileAccess.READ, device_key)
	var persisted: Variant = JSON.parse_string(migrated.get_as_text())
	migrated.close()
	_check(persisted == {"openai": "fixture-preserved-secret"}, "legacy migration rewrites the encrypted file without the retired credential")
	_check(VoiceVault.new(prefix).load_credentials() == {"openai": "fixture-preserved-secret"}, "a fresh instance reloads the migrated OpenAI key")
	device_key.fill(0)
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
	var maximum := PackedByteArray()
	maximum.resize(24000)
	for i in 12000: maximum.encode_s16(i * 2, 32767 if i % 2 == 0 else -32768)
	_check(float(VoiceAudio.pcm_metrics(VoiceAudio.radio_pcm(maximum)).peak) <= 0.651, "both playback backends receive finite peak-capped speech")


func _test_interpretation_context() -> void:
	var raw := "anvil, read back correct over"
	var context := {"callsign":"Anvil", "flight":"dive_bomber", "receiver":"A", "call_id":"call-7", "procedure_phase":"awaiting_readback",
		"pending":{"grid":"917-653","heading":243}, "targets":[{"name":"HIDDEN_TARGET","east":2719}], "frequency":130.125}
	var body := RadioInterpreter.request_body(raw, context, "fixture-model")
	var input: Dictionary = JSON.parse_string(str(body.input))
	_check(str(input.transcript) == raw and str(input.radio_context.contact) == "Anvil" and str(input.radio_context.procedure_phase) == "awaiting_readback", "interpretation receives unchanged recognized words, the public callsign and the immutable public procedure phase")
	_check(not str(body.input).contains("dive_bomber") and not str(body.input).contains("917-653") and not str(body.input).contains("243") and not str(body.input).contains("HIDDEN_TARGET") and not str(body.input).contains("130.125"), "language context cannot leak hidden target positions, pending target figures, internal aircraft IDs or tuning data")
	context.procedure_phase = "HIDDEN_TARGET_STATE"
	var unknown: Dictionary = JSON.parse_string(str(RadioInterpreter.request_body(raw, context, "fixture-model").input))
	_check(str(unknown.radio_context.procedure_phase) == "no_active_call" and not JSON.stringify(unknown).contains("HIDDEN_TARGET_STATE"), "unrecognized procedure fields cannot pass arbitrary state into the language model")
	var fallback: Dictionary = JSON.parse_string(str(RadioInterpreter.request_body(raw, {"flight":"fixture-flight"}, "fixture-model").input))
	_check(str(fallback.radio_context.contact) == "" and not JSON.stringify(fallback).contains("fixture-flight"), "a missing callsign cannot expose an internal aircraft ID as the spoken contact")
	var parsed := {"action":"confirm","recipient":"Magpie","grid":null,"heading":null,"needs_clarification":false,"clarification":""}
	var response := {"status":"completed","output":[{"content":[{"type":"output_text","text":JSON.stringify(parsed)}]}]}
	var result := RadioInterpreter.parse_response(response, raw)
	_check(bool(result.ok) and str(result.instruction.transcript) == raw and str(result.instruction.recipient) == "Magpie" and result.instruction.grid == null and result.instruction.heading == null, "structured parsing preserves raw speech and an explicitly different recipient without filling figures or rewriting callsigns")


func _test_binding_migration() -> void:
	var prefix := "/tmp/talk-on-bindings-%d" % OS.get_process_id()
	var settings_path := prefix + ".cfg"
	var saved := ConfigFile.new()
	saved.set_value("voice","ptt_key","T")
	saved.set_value("voice","ab_key","H")
	saved.set_value("voice","microphone","fixture-custom-mic")
	saved.set_value("voice","speech_gain",.42)
	saved.set_value("voice","openai_stt","gpt-live-transcribe")
	saved.set_value("voice","provider","retired-route")
	saved.set_value("voice","retired_model","retired-model")
	saved.save(settings_path)
	var vault := VoiceVault.new(prefix)
	vault.save_credentials({"openai":"fixture-migration-key"})
	var encrypted := FileAccess.get_file_as_bytes(prefix+".credentials")
	var device_key := FileAccess.get_file_as_bytes(prefix+".device")
	var service := VoiceRadioController.new()
	service.config_path = settings_path
	service._vault = vault
	service.device = VoiceFixtures.Device.new()
	add_child(service)
	_check(service.settings().ptt_key == "E" and service.settings().ab_key == "H" and service.settings().microphone == "fixture-custom-mic" and is_equal_approx(float(service.settings().speech_gain),.42), "legacy desktop default T migrates to E while custom controls, microphone and gain survive")
	_check(service.settings().openai_stt == "gpt-transcribe", "a saved Realtime-only transcription model migrates to the documented bounded-upload model")
	_check(bool(service.settings().openai_configured) and FileAccess.get_file_as_bytes(prefix+".credentials") == encrypted and FileAccess.get_file_as_bytes(prefix+".device") == device_key,"desktop binding migration leaves encrypted credentials and the device key untouched")
	saved = ConfigFile.new()
	saved.load(settings_path)
	_check(int(saved.get_value("voice","bindings_version",0)) == VoiceRadioController.BINDINGS_VERSION and saved.get_value("voice","ptt_key") == "E","desktop migration persists its completion marker")
	_check(not saved.has_section_key("voice","provider") and not saved.has_section_key("voice","retired_model"), "native preferences drop obsolete route and model fields when loaded")
	service.save_settings({"ptt_key":"T"})
	service.queue_free()
	await get_tree().process_frame
	saved = ConfigFile.new()
	saved.load(settings_path)
	saved.set_value("voice","provider","retired-route")
	saved.save(settings_path)
	var reloaded := VoiceRadioController.new()
	reloaded.config_path = settings_path
	reloaded._vault = VoiceVault.new(prefix)
	reloaded.device = VoiceFixtures.Device.new()
	add_child(reloaded)
	_check(reloaded.settings().ptt_key == "T" and reloaded.settings().ab_key == "H","an explicit later T rebind survives desktop reload after the migration")
	var normalized := ConfigFile.new()
	normalized.load(settings_path)
	_check(not normalized.has_section_key("voice","provider"), "obsolete route fields are removed even when binding and model migration already ran")
	reloaded.queue_free()
	await get_tree().process_frame
	var browser := VoiceRadioController.new()
	browser.persist_settings = false
	var device := StoredDevice.new()
	browser.device = device
	add_child(browser)
	browser.persist_settings = true # Ready already ran with isolated persistence disabled.
	browser.device_event({"type":"loaded","config":{"ptt_key":"T","ab_key":"G","openai_stt":"gpt-live-transcribe","provider":"retired-route","retired_model":"retired-model"},"credentials":{"openai":"fixture-browser-key"}})
	_check(browser.settings().ptt_key == "E" and device.saved_config.ptt_key == "E" and device.saved_config.ab_key == "G" and device.saved_keys.openai == "fixture-browser-key","browser loaded settings migrate once through the real save boundary while preserving keys and custom A/B")
	_check(not device.saved_config.has("provider") and not device.saved_config.has("retired_model") and not browser.settings().has("provider"), "browser preferences drop obsolete route and model fields while retaining the key")
	_check(browser.settings().openai_stt == "gpt-transcribe" and device.saved_config.openai_stt == "gpt-transcribe", "browser migration persists a file-compatible transcription model automatically")
	device.saved_config.ptt_key = "T"
	browser.device_event({"type":"loaded","config":device.saved_config,"credentials":device.saved_keys})
	_check(browser.settings().ptt_key == "T","versioned browser settings preserve an explicit T rebind")
	browser.device_event({"type":"loaded","config":{"bindings_version":VoiceRadioController.BINDINGS_VERSION,"ptt_key":"H","openai_stt":"gpt-live-transcribe"},"credentials":device.saved_keys})
	_check(device.saved_config.ptt_key == "H" and device.saved_config.openai_stt == "gpt-transcribe", "the transcription model migration saves independently of the completed PTT binding migration")
	browser.device_event({"type":"loaded","config":{"ptt_key":"G","ab_key":"H","openai_stt":"gpt-4o-mini-transcribe"},"credentials":device.saved_keys})
	_check(browser.settings().ptt_key == "G" and browser.settings().ab_key == "H","nondefault legacy PTT bindings remain customized")
	_check(browser.settings().openai_stt == "gpt-4o-mini-transcribe", "a custom compatible file-transcription model is preserved")
	browser.persist_settings = false
	browser.queue_free()
	await get_tree().process_frame
	for suffix: String in [".cfg",".credentials",".device"]: DirAccess.remove_absolute(prefix+suffix)
