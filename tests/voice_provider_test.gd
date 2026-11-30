extends Node

class StoredDevice extends VoiceFixtures.Device:
	var saved_config := {}
	var saved_keys := {}
	func save_browser(config: Dictionary, credentials: Dictionary) -> void:
		saved_config = config.duplicate(true)
		saved_keys = credentials.duplicate(true)

class Cartesia429Http extends VoiceHttp:
	signal token_reply(response: Dictionary)
	var requests: Array[Dictionary] = []
	func send_json(url: String, _headers: PackedStringArray, body: Dictionary, _method: int = HTTPClient.METHOD_POST) -> Dictionary:
		requests.append({"url":url,"body":body.duplicate(true)})
		if url.ends_with("/access-token"): return await token_reply
		await get_tree().process_frame
		return {"ok":false,"status":429,"json":{},"error":VoiceHttp.provider_error({"error":{"type":"insufficient_quota","code":"credit_balance_exhausted","message":"fixture-hidden-provider-data"}},"Rejected.",429)}

class HeldSynthesis extends VoiceSynthesis:
	func start(_text: String, _flight: String, _config: Dictionary, _key: String, _http: VoiceHttp) -> void: pass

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
	await _test_http_errors()
	await _test_delayed_speech_token()
	await _test_socket_timeout()
	await _test_openai_upload()
	await _test_upload_validation()
	await _test_recorded_comparison()
	await _test_model_access()
	await _test_cartesia_interpreter_quota()
	await _test_immutable_error_stages()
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
		{"status":429,"details":{"error_code":"quota_exceeded"},"tag":"quota_exceeded","top_level":true},
		{"status":429,"details":{"error_code":"concurrency_limited"},"tag":"concurrency_limited","top_level":true},
		{"status":429,"details":{"error_code":"fixture-secret-raw","title":"fixture-secret-raw","request_id":"fixture-secret-raw","doc_url":"https://fixture-secret-raw"},"tag":"HTTP 429","top_level":true},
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
		var payload: Dictionary = fixture.details if bool(fixture.get("top_level",false)) else {"error":fixture.details}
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
	recognition.start("openai", "fixture-upload-key", "gpt-transcribe", http)
	var pcm := VoiceFixtures.tone()
	recognition.push_pcm(pcm.slice(0, 12000))
	for i in 4: await get_tree().process_frame
	_check(http.requested_urls.is_empty() and results.is_empty() and recognition._socket == null, "OpenAI capture sends no partial recording and creates no Realtime socket")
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
	recognition.start("openai", "fixture-upload-key", "gpt-transcribe", http)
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
	invalid.start("openai", "fixture-upload-key", "gpt-transcribe", http)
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
		recognition.start("openai", "fixture-key", "gpt-transcribe", http)
		recognition.push_pcm(VoiceFixtures.tone())
		recognition.finish()
		for i in 4: await get_tree().process_frame
		var expected := "No speech was recognized" if reply.get("text") is String else "returned no final transcript"
		_check(results.size() == 1 and not bool(results[0].get("ok", true)) and str(results[0].get("error", "")).contains(expected), "malformed provider replies are distinguished from a valid empty transcript")
		recognition.queue_free()
	http.reply = {"text":"Anvil, say again."}
	var deferred := VoiceRecognition.new()
	add_child(deferred)
	var deferred_results: Array[Dictionary] = []
	deferred.completed.connect(func(result: Dictionary) -> void: deferred_results.append(result))
	deferred.start.call_deferred("openai", "fixture-key", "gpt-transcribe", http)
	deferred.push_pcm(VoiceFixtures.tone())
	deferred.finish()
	for i in 4: await get_tree().process_frame
	_check(deferred_results.size() == 1 and bool(deferred_results[0].get("ok", false)), "a comparison clip queued and released before deferred start uploads and completes once")
	deferred.queue_free()
	var cancelled := VoiceRecognition.new()
	add_child(cancelled)
	cancelled.start("openai", "fixture-key", "gpt-transcribe", http)
	cancelled.push_pcm(VoiceFixtures.tone())
	var before := http.requests
	cancelled.cancel()
	cancelled.finish()
	_check(http.requests == before and cancelled._key.is_empty() and cancelled._queue.is_empty(), "cancelling before release discards capture and credentials without any upload")
	cancelled.queue_free()
	http.queue_free()
	await get_tree().process_frame


func _test_recorded_comparison() -> void:
	var service := VoiceRadioController.new()
	service.persist_settings = false
	service.device = VoiceFixtures.Device.new()
	var http := VoiceFixtures.TranscriptionReplyHttp.new()
	http.reply = {"text":"Anvil, grid 083-267, heading 180."}
	service.transport = http
	var applied: Array[Dictionary] = []
	service.instruction_ready.connect(func(_context: Dictionary, instruction: Dictionary) -> void: applied.append(instruction))
	add_child(service)
	service.save_settings({"provider":"openai"}, "fixture-openai-key", "fixture-cartesia-key")
	service._last_pcm = VoiceFixtures.tone()
	service._last_context = {"flight":"dive_bomber","receiver":"A","utterance_id":"comparison-upload"}
	service._last_provider = "cartesia_openai"
	service.compare_last()
	for i in 8: await get_tree().process_frame
	_check(service._comparisons.is_empty() and service._metrics.size() == 1 and bool(service._metrics[0].get("dry_run",false)) and str(service._metrics[0].get("provider","")) == "openai", "actual OpenAI upload recognition completes the controller's deferred comparison path")
	_check(http.requests == 1 and http.calls.size() == 1 and applied.is_empty(), "recorded comparison uploads once and interprets once without applying a radio instruction")
	service.queue_free()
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
	service.save_settings({"provider":"openai"}, "fixture-openai-key", "fixture-cartesia-key")
	await service.test_connection()
	_check(http.requests.size() == 3 and str(http.requests[0].url).ends_with("/gpt-transcribe") and str(http.requests[1].url).ends_with("/gpt-6.2-sol") and str(http.requests[2].url).ends_with("/gpt-realtime-2.1-mini"), "OpenAI connection checks cover recognition, interpretation and pilot speech models in order")
	_check(errors.is_empty() and service.status.begins_with("Provider model access passed"), "model access checks pass without uploading microphone audio")
	http.requests.clear()
	http.unavailable_model = "gpt-transcribe"
	await service.test_connection()
	_check(http.requests.size() == 1 and errors.size() == 1 and errors[0].begins_with("OpenAI speech recognition:") and errors[0].contains("model_not_found"), "a missing recognition model fails its own stage before claiming connection success")
	http.requests.clear()
	http.unavailable_model = ""
	service.save_settings({"provider":"cartesia_openai"})
	await service.test_connection()
	_check(http.requests.size() == 2 and str(http.requests[0].url).ends_with("/gpt-6.2-sol") and int(http.requests[0].method) == HTTPClient.METHOD_GET and str(http.requests[1].url).ends_with("/access-token") and int(http.requests[1].method) == HTTPClient.METHOD_POST, "Cartesia route checks its own authentication and only its OpenAI interpreter model")
	service.queue_free()
	await get_tree().process_frame


func _test_cartesia_interpreter_quota() -> void:
	var service := VoiceRadioController.new()
	service.persist_settings = false
	var device := VoiceFixtures.Device.new()
	var http := Cartesia429Http.new()
	service.device = device
	service.transport = http
	var errors: PackedStringArray = []
	var applied: Array[Dictionary] = []
	service.error_occurred.connect(func(message: String) -> void: errors.append(message))
	service.instruction_ready.connect(func(_context: Dictionary, instruction: Dictionary) -> void: applied.append(instruction))
	add_child(service)
	service.save_settings({"provider":"cartesia_openai"}, "fixture-cartesia-route-openai-key", "fixture-cartesia-route-key")
	_check(service.begin_ptt({"utterance_id":"cartesia-quota","receiver":"A","flight":"dive_bomber"}), "Cartesia recognition begins through the production controller and provider")
	device.pcm_chunk.emit(VoiceFixtures.tone())
	service.end_ptt()
	var job: VoiceRecognition = service._recognitions["cartesia-quota"]
	job._packet({"type":"transcript","is_final":false,"text":"uncommitted partial"})
	job._packet({"type":"transcript","is_final":true,"text":"Anvil, grid 083-267, heading 180."})
	_check(http.requests.size() == 1 and applied.is_empty(), "Cartesia final chunks still wait for provider flush before reaching OpenAI commands")
	job._packet({"type":"flush_done"})
	for i in 5: await get_tree().process_frame
	_check(http.requests.size() == 2 and str(http.requests[1].url) == "https://api.openai.com/v1/responses" and str(http.requests[1].body.input).contains("Anvil, grid 083-267, heading 180."), "the actual assembled Cartesia transcript reaches the OpenAI command interpreter")
	_check(errors.size() == 1 and errors[0].begins_with("OpenAI command interpretation:") and errors[0].contains("credit_balance_exhausted") and errors[0].count("OpenAI command interpretation:") == 1, "a Cartesia-route interpreter quota error identifies OpenAI and the exact failing step once")
	_check(applied.is_empty() and device.played.is_empty() and service._active.is_empty(), "an interpreter quota rejection applies no command or pilot speech")
	_check(service.settings().provider == "cartesia_openai" and bool(service.settings().openai_configured) and bool(service.settings().cartesia_configured), "a rejected OpenAI command does not alter the saved Cartesia route or credentials")
	_check(not service.evaluation_export().contains("fixture-cartesia-route") and not service.evaluation_export().contains("fixture-hidden-provider-data"), "provider attribution does not leak credentials or echoed provider text into evaluation")
	http.token_reply.emit({"ok":true,"json":{"token":"fixture-retired-token"}})
	service.queue_free()
	await get_tree().process_frame


func _test_immutable_error_stages() -> void:
	var service := VoiceRadioController.new()
	service.persist_settings = false
	var device := VoiceFixtures.Device.new()
	var http := Cartesia429Http.new()
	service.device = device
	service.transport = http
	var errors: PackedStringArray = []
	service.error_occurred.connect(func(message: String) -> void: errors.append(message))
	add_child(service)
	service.save_settings({"provider":"cartesia_openai"}, "fixture-key", "fixture-key")
	service.begin_ptt({"utterance_id":"cartesia-stt-error","receiver":"A"})
	device.pcm_chunk.emit(VoiceFixtures.tone())
	service.end_ptt()
	var recognition: VoiceRecognition = service._recognitions["cartesia-stt-error"]
	service._config.provider = "openai" # Mutate selection without changing this issued job.
	recognition._packet({"type":"error","status_code":429,"error_code":"concurrency_limited","title":"fixture-hidden-title","message":"fixture-hidden-provider-data"})
	_check(errors.size() == 1 and errors[0].begins_with("Cartesia speech recognition:") and errors[0].contains("concurrency_limited") and errors[0].contains("HTTP 429"), "late Cartesia recognition errors retain the issued provider and parse its top-level WebSocket schema")
	var held: Array[HeldSynthesis] = []
	service.synthesis_factory = func() -> VoiceSynthesis:
		var job := HeldSynthesis.new()
		held.append(job)
		return job
	service._config.provider = "cartesia_openai"
	service.speak({"id":"immutable-cartesia-speech","flight":"dive_bomber","text":"Anvil, ready."},["A"])
	service._config.provider = "openai"
	held[0].completed.emit({"ok":false,"error":VoiceHttp.provider_error({"error_code":"quota_exceeded"},"Rejected.",429)})
	_check(errors.size() == 2 and errors[1].begins_with("Cartesia pilot speech:") and errors[1].contains("quota_exceeded") and errors[1].count("Cartesia pilot speech:") == 1, "synthesis errors use the active job's provider rather than the current selector")
	_check(not JSON.stringify(errors).contains("fixture-hidden"), "WebSocket error titles and arbitrary text stay private")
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
				_check(not event.session.has("model"), "a pilot speech session update cannot try to change its creation-time model")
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
	saved.set_value("voice","openai_stt","gpt-live-transcribe")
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
	_check(service.settings().openai_stt == "gpt-transcribe", "a saved Realtime-only transcription model migrates to the documented bounded-upload model")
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
	browser.device_event({"type":"loaded","config":{"ptt_key":"T","ab_key":"G","openai_stt":"gpt-live-transcribe"},"credentials":{"openai":"fixture-browser-key","cartesia":"fixture-browser-cartesia"}})
	_check(browser.settings().ptt_key == "E" and device.saved_config.ptt_key == "E" and device.saved_config.ab_key == "G" and device.saved_keys.openai == "fixture-browser-key","browser loaded settings migrate once through the real save boundary while preserving keys and custom A/B")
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
