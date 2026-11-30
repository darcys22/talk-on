class_name VoiceRadioController
extends Node
## Owns bounded voice transactions. Radio remains the sole game-rule authority.

signal instruction_ready(context: Dictionary, instruction: Dictionary)
signal capture_cancelled(context: Dictionary)
signal status_changed(message: String)
signal error_occurred(message: String)
signal input_level_changed(level: float)
signal settings_changed
signal speech_started(message_id: String, slot: String)
signal speech_finished(message_id: String, slot: String)
signal speech_delivered(message_id: String)
signal speech_failed(message_id: String, slot: String)

const CONFIG_PATH := "user://voice_settings.cfg"
const BINDINGS_VERSION := 1
const DEFAULTS := {
	"provider": "openai", "microphone": "", "ptt_key": "E", "ab_key": "X", "bindings_version": BINDINGS_VERSION, "speech_gain": 0.8,
	"interpreter_model": "gpt-6.2-sol", "openai_stt": "gpt-transcribe", "openai_tts": "gpt-realtime-2.1-mini",
	"cartesia_stt": "ink-2", "cartesia_tts": "sonic-3.6-2026-08-27"}

## Set before adding to the tree. Isolated tests never read a player's keys.
var persist_settings := true
var config_path := CONFIG_PATH
var transport: VoiceHttp
var device: VoiceDevice
var recognition_factory: Callable
var synthesis_factory: Callable
var message_validator: Callable
var routing_validator: Callable
var status := "Voice settings are loading."
var recording := false
var _config: Dictionary = DEFAULTS.duplicate(true)
var _keys := {"openai": "", "cartesia": ""}
var _vault := VoiceVault.new()
var _loaded := false
var _generation := 0
var _context: Dictionary = {}
var _recorded := PackedByteArray()
var _recognitions: Dictionary = {}
var _comparisons: Dictionary = {}
var _metrics: Array[Dictionary] = []
var _last_pcm := PackedByteArray()
var _last_context: Dictionary = {}
var _last_provider := ""
var _record_started := 0
var _utterance_times: Dictionary = {}
var _test_recording := false
var _test_after_permission := false
var _test_deadline := 0
var _muted := false
var _volumes := {"A": 0.75, "B": 0.75}
var _queues := {"A": [], "B": []}
var _active: Dictionary = {}
var _synthesis: Dictionary = {}
var _seen: Dictionary = {}


func _ready() -> void:
	if transport == null: transport = VoiceHttp.new()
	add_child(transport)
	if device == null: device = VoiceDevice.new()
	device.persist_settings = persist_settings
	device.event.connect(device_event)
	device.pcm_chunk.connect(_pcm_chunk)
	device.level_changed.connect(func(value: float) -> void: input_level_changed.emit(value))
	add_child(device)
	if not OS.has_feature("web"):
		if persist_settings:
			var file := ConfigFile.new()
			if file.load(config_path) == OK:
				var saved := {}
				for key: String in DEFAULTS:
					if file.has_section_key("voice", key): saved[key] = file.get_value("voice", key)
				if _load_saved_config(saved): _save_native_config()
			_keys.merge(_vault.load_credentials(), true)
		_loaded = true
		if not _vault.last_error.is_empty(): _set_error(_vault.last_error)
		else: _set_status("Voice settings ready. Enter your own API key to enable the radio microphone.")
		settings_changed.emit()


func settings() -> Dictionary:
	var result := _config.duplicate(true)
	result.openai_configured = not str(_keys.openai).is_empty()
	result.cartesia_configured = not str(_keys.cartesia).is_empty()
	result.loaded = _loaded
	return result


func save_settings(config: Dictionary, openai_key: String = "", cartesia_key: String = "") -> void:
	cancel()
	_apply_config(config)
	_config.bindings_version = BINDINGS_VERSION
	if not openai_key.strip_edges().is_empty(): _keys.openai = openai_key.strip_edges()
	if not cartesia_key.strip_edges().is_empty(): _keys.cartesia = cartesia_key.strip_edges()
	if persist_settings:
		if OS.has_feature("web"):
			if _loaded: device.save_browser(_config, _keys)
		else:
			_save_native_config()
			_vault.save_credentials(_keys)
	if not _vault.last_error.is_empty(): _set_error(_vault.last_error)
	else: _set_status("Voice settings saved locally. No keys are included in the game or repository.")
	settings_changed.emit()


func forget_keys() -> void:
	cancel()
	_last_pcm.clear()
	_last_context.clear()
	_keys = {"openai": "", "cartesia": ""}
	if persist_settings:
		if OS.has_feature("web"): device.forget_browser()
		else: _vault.forget()
	_set_status("Saved voice keys removed. Re-enter them to use microphone radio.")
	settings_changed.emit()


func microphone_devices() -> Array[Dictionary]:
	return device.devices.duplicate(true) if device != null else []


func ready_problem() -> String:
	if not _loaded: return "Voice settings are still loading."
	if str(_keys.openai).is_empty(): return "Enter an OpenAI key in Voice Settings."
	if str(_config.provider) == "cartesia_openai" and str(_keys.cartesia).is_empty(): return "Enter a Cartesia key or select OpenAI only."
	return ""


func request_microphone() -> void:
	_set_status("Requesting the selected microphone. Allow microphone access when prompted.")
	device.request_microphone(str(_config.microphone))


func begin_ptt(context: Dictionary) -> bool:
	var problem := ready_problem()
	if not problem.is_empty():
		_set_error(problem)
		return false
	if recording or _test_recording: return false
	if not device.microphone_ready:
		request_microphone()
		_set_error("Enable the microphone, then hold transmit again.")
		return false
	if _recognitions.size() >= 3:
		_set_error("Three transmissions are still processing. Wait for the radio response.")
		return false
	if not device.begin_capture():
		_set_error("The selected microphone is unavailable. Check Voice Settings.")
		return false
	recording = true
	_context = context.duplicate(true)
	_recorded.clear()
	_record_started = Time.get_ticks_msec()
	var id := str(_context.get("utterance_id", ""))
	_utterance_times[id] = {"released": 0}
	var job: VoiceRecognition = recognition_factory.call() if recognition_factory.is_valid() else VoiceRecognition.new()
	add_child(job)
	_recognitions[id] = job
	job.completed.connect(_recognized.bind(id, _context.duplicate(true), _generation, str(_config.provider)))
	var key := str(_keys.cartesia) if str(_config.provider) == "cartesia_openai" else str(_keys.openai)
	var model := str(_config.cartesia_stt) if str(_config.provider) == "cartesia_openai" else str(_config.openai_stt)
	job.start(str(_config.provider), key, model, transport)
	_update_playback_gains()
	_set_status("Transmitting on " + str(_context.get("receiver", "")) + ". Release to send.")
	return true


func end_ptt() -> void:
	if not recording: return
	device.end_capture()
	recording = false
	var id := str(_context.get("utterance_id", ""))
	if _utterance_times.has(id): _utterance_times[id].released = Time.get_ticks_msec()
	var metrics := VoiceAudio.pcm_metrics(_recorded)
	if float(metrics.seconds) < 0.25 or float(metrics.rms) < 0.001:
		_cancel_capture("No clear speech detected. Hold transmit while speaking, then release.", true)
		return
	_last_pcm = _recorded.duplicate()
	_last_context = _context.duplicate(true)
	_last_provider = str(_config.provider)
	if _recognitions.has(id): (_recognitions[id] as VoiceRecognition).finish()
	_context.clear()
	_recorded.clear()
	_update_playback_gains()
	_set_status("Transmission released. Waiting for speech recognition.")


func cancel() -> void:
	_generation += 1
	_cancel_capture("")
	for id: String in _recognitions.keys():
		if _recognitions.has(id): (_recognitions[id] as VoiceRecognition).cancel()
	_recognitions.clear()
	for id: int in _comparisons.keys():
		if _comparisons.has(id): (_comparisons[id] as VoiceRecognition).cancel()
	_comparisons.clear()
	for id: String in _synthesis.keys():
		if _synthesis.has(id): (_synthesis[id] as VoiceSynthesis).cancel()
	_synthesis.clear()
	if transport != null: transport.cancel_all()
	if device != null: device.stop_all()
	for id: String in _active:
		_update_speech_metric(id, {"completed": false, "cancelled": true})
		for slot: String in _active[id].slots: speech_finished.emit(id, slot)
	_active.clear()
	_queues = {"A": [], "B": []}
	_seen.clear()
	_test_recording = false
	_test_after_permission = false
	_utterance_times.clear()


func set_mix(muted: bool, volume_a: float = 0.75, volume_b: float = 0.75) -> void:
	_muted = muted
	_volumes = {"A": clampf(volume_a, 0.0, 1.0), "B": clampf(volume_b, 0.0, 1.0)}
	_update_playback_gains()


func cancel_speech(slot: String) -> void:
	if slot not in ["A", "B"]: return
	# One shared net has one source, with an independent set of listeners.
	var waiting: Array[Dictionary] = []
	for owner: String in _queues:
		for entry: Dictionary in _queues[owner]:
			entry.slots.erase(slot)
			if not entry.slots.is_empty(): waiting.append(entry)
	_queues = {"A": [], "B": []}
	for entry in waiting: _queues[str(entry.slots[0])].append(entry)
	for id: String in _active.keys():
		var entry: Dictionary = _active[id]
		if not slot in entry.slots: continue
		entry.slots.erase(slot)
		speech_finished.emit(id, slot)
		if entry.slots.is_empty(): _drop_active(id)
	_update_playback_gains()
	_start_queues()


func speak(message: Dictionary, slots: Array = []) -> void:
	if slots.is_empty(): slots = message.get("receivers", [])
	if slots.is_empty() or ready_problem() != "": return
	var id := str(message.get("id", ""))
	if id.is_empty() or _seen.has(id): return
	var listeners: Array[String] = []
	for value in slots:
		var slot := str(value)
		if slot in ["A", "B"] and slot not in listeners and _message_current(message, slot): listeners.append(slot)
	if listeners.is_empty(): return
	_seen[id] = true
	if _seen.size() > 256: _seen.erase(_seen.keys()[0])
	var owner := listeners[0]
	var queue: Array = _queues[owner]
	if queue.size() >= 6:
		var dropped: Dictionary = queue.pop_front()
		for slot: String in dropped.slots: speech_failed.emit(str(dropped.message.id), slot)
	var entry := {"message": message.duplicate(true), "slots": listeners, "queued": Time.get_ticks_msec(), "generation": _generation, "started": false}
	if int(message.get("priority", 0)) > 0: queue.push_front(entry)
	else: queue.append(entry)
	_start_queues()


func test_microphone() -> void:
	if recording or _test_recording: return
	if not device.microphone_ready:
		_test_after_permission = true
		request_microphone()
		return
	if not device.begin_capture(): return
	_test_recording = true
	_recorded.clear()
	_test_deadline = Time.get_ticks_msec() + 3000
	_set_status("Microphone test: speak for three seconds. Playback stays on this device.")


func test_connection() -> void:
	var problem := ready_problem()
	if not problem.is_empty(): return _set_error(problem)
	var generation := _generation
	var provider := str(_config.provider)
	_set_status("Checking provider keys and model access; no microphone audio is sent.")
	var checks := [{"stage":"command interpretation", "model":str(_config.interpreter_model)}]
	if provider == "openai":
		checks.push_front({"stage":"speech recognition", "model":str(_config.openai_stt)})
		checks.append({"stage":"pilot speech", "model":str(_config.openai_tts)})
	for check: Dictionary in checks:
		var result: Dictionary = await transport.send_json("https://api.openai.com/v1/models/" + str(check.model).uri_encode(), ["Authorization: Bearer " + str(_keys.openai)], {}, HTTPClient.METHOD_GET)
		if generation != _generation: return
		if not bool(result.ok): return _set_error(_stage_error("openai", str(check.stage), str(result.error)))
	if provider == "cartesia_openai":
		var cartesia: Dictionary = await transport.send_json("https://api.cartesia.ai/access-token", ["Authorization: Bearer " + str(_keys.cartesia), "Cartesia-Version: " + VoiceRecognition.CARTESIA_VERSION], {"grants": {"stt": true, "tts": true}, "expires_in": 60})
		if generation != _generation: return
		if not bool(cartesia.ok): return _set_error(_stage_error(provider, "authentication", str(cartesia.error)))
	_set_status("Provider model access passed. Use voice preview and a microphone transmission to check audio.")


func preview_voice() -> void:
	if ready_problem() != "": return _set_error(ready_problem())
	speak({"id": "preview-%d" % Time.get_ticks_msec(), "flight": "dive_bomber", "text": "Anvil, radio check. Grid zero eight three, two six seven. Heading one eight zero.", "priority": 1, "preview": true}, ["A"])
	_set_status("Requesting a short AI-generated voice preview. This uses the selected provider.")


func compare_last() -> void:
	if not _comparisons.is_empty(): return _set_status("A comparison is already processing.")
	if _last_pcm.is_empty(): return _set_status("Make a microphone transmission first. Its in-memory recording can then be compared.")
	if str(_keys.openai).is_empty() or str(_keys.cartesia).is_empty(): return _set_status("Both provider keys are needed to compare the same recording.")
	var provider := "cartesia_openai" if _last_provider == "openai" else "openai"
	var generation := _generation
	var context := _last_context.duplicate(true)
	var job: VoiceRecognition = recognition_factory.call() if recognition_factory.is_valid() else VoiceRecognition.new()
	add_child(job)
	var job_id := job.get_instance_id()
	_comparisons[job_id] = job
	_set_status("Comparing the last recording with the other provider. This is a paid dry run; no game command will execute.")
	job.start.call_deferred(provider, str(_keys.cartesia) if provider == "cartesia_openai" else str(_keys.openai), str(_config.cartesia_stt) if provider == "cartesia_openai" else str(_config.openai_stt), transport)
	job.push_pcm(_last_pcm)
	job.finish()
	var result: Dictionary = await job.completed
	_comparisons.erase(job_id)
	job.queue_free()
	if generation != _generation: return
	if not bool(result.ok): return _set_error(_stage_error(provider, "speech recognition", str(result.get("error", "Comparison failed."))))
	await _interpret(str(result.transcript), context, generation, provider, true, int(result.get("elapsed_ms", 0)), float(result.get("audio_seconds", 0.0)))


func evaluation_summary() -> String:
	if _metrics.is_empty(): return "No transmissions or comparisons yet. Make a radio transmission, then compare the same recording with the other provider."
	var lines := PackedStringArray(["Local voice evaluation: %d recorded results" % _metrics.size()])
	for provider in ["openai", "cartesia_openai"]:
		var recognition: Array[float] = []
		var understanding: Array[float] = []
		var first_voice: Array[float] = []
		var errors := 0
		for row in _metrics:
			if str(row.provider) != provider: continue
			if str(row.get("kind", "")) == "speech":
				if float(row.get("first_audio_ms", -1)) >= 0: first_voice.append(float(row.first_audio_ms))
			elif bool(row.get("ok", false)):
				recognition.append(float(row.get("stt_ms", 0)))
				understanding.append(float(row.get("interpret_ms", 0)))
			else: errors += 1
		var name := "OpenAI only" if provider == "openai" else "Cartesia + OpenAI"
		lines.append("%s: %d turns / %d failed; median recognition %.2fs, understanding %.2fs, first voice %.2fs" % [name, recognition.size(), errors, _median(recognition) / 1000.0, _median(understanding) / 1000.0, _median(first_voice) / 1000.0])
	lines.append("Compare the recognized digits and commands in your exported results. Rate voice clarity and errors after each route.")
	return "\n".join(lines)


func _median(values: Array[float]) -> float:
	values.sort()
	return values[int(values.size() * 0.5)] if not values.is_empty() else 0.0


func evaluation_export() -> String:
	return JSON.stringify({"format": "talk-on-voice-evaluation-v1", "models": _config.duplicate(true), "results": _metrics.duplicate(true), "raw_recordings_saved": false}, "  ")


func download_evaluation() -> void:
	device.download("talk-on-voice-evaluation.json", evaluation_export())


func _load_saved_config(values: Dictionary) -> bool:
	var saved := values.duplicate(true)
	var legacy := int(saved.get("bindings_version", 0)) < BINDINGS_VERSION
	if legacy and str(saved.get("ptt_key", "")) == "T": saved.ptt_key = "E"
	var live_model := str(saved.get("openai_stt", "")) == "gpt-live-transcribe"
	if live_model: saved.openai_stt = DEFAULTS.openai_stt
	saved.bindings_version = BINDINGS_VERSION
	_apply_config(saved)
	return (legacy or live_model) and not values.is_empty()


func _save_native_config() -> void:
	var saved := ConfigFile.new()
	for key: String in DEFAULTS: saved.set_value("voice", key, _config[key])
	saved.save(config_path)


func _apply_config(values: Dictionary) -> void:
	for key: String in DEFAULTS:
		if not values.has(key): continue
		if key == "bindings_version": _config[key] = int(values[key])
		elif key == "speech_gain": _config[key] = clampf(float(values[key]), 0.0, 1.0)
		else: _config[key] = str(values[key]).strip_edges().substr(0, 128)
	if str(_config.provider) not in ["openai", "cartesia_openai"]: _config.provider = "openai"
	for key in ["interpreter_model", "openai_stt", "openai_tts", "cartesia_stt", "cartesia_tts"]:
		var regex := RegEx.new()
		regex.compile("^[a-zA-Z0-9_.-]{1,80}$")
		if regex.search(str(_config[key])) == null: _config[key] = DEFAULTS[key]


func device_event(data: Dictionary) -> void:
	match str(data.get("type", "")):
		"loaded":
			var migrated := _load_saved_config(data.get("config", {}))
			var credentials: Dictionary = data.get("credentials", {})
			_keys = {"openai": str(credentials.get("openai", "")), "cartesia": str(credentials.get("cartesia", ""))}
			_loaded = true
			if migrated and persist_settings: device.save_browser(_config, _keys)
			_set_status("Voice settings ready. Saved keys load automatically on this device.")
			settings_changed.emit()
		"storage_error":
			_loaded = true
			_set_error(str(data.get("message", "Local voice storage is unavailable.")))
			settings_changed.emit()
		"microphone_ready":
			_set_status("Microphone ready. Hold transmit near the radio to speak.")
			settings_changed.emit()
			if _test_after_permission:
				_test_after_permission = false
				test_microphone()
		"devices", "saved", "forgotten": settings_changed.emit()
		"focus_lost": _cancel_capture("Transmission cancelled when the game lost focus.")
		"microphone_lost", "microphone_error": _cancel_capture(str(data.get("message", "The microphone disconnected.")), true)
		"playback_started":
			var id := str(data.get("id", ""))
			if _active.has(id):
				_active[id].started = true
				_update_speech_metric(id, {"first_audio_ms": Time.get_ticks_msec() - int(_active[id].queued)})
				for slot: String in _active[id].slots: speech_started.emit(id, slot)
		"playback_finished", "playback_error":
			var id := str(data.get("id", ""))
			var current := _active.has(id) or id == "local-microphone-test"
			if _active.has(id):
				_prune_listeners(id)
				if _active.has(id):
					_update_speech_metric(id, {"completed": str(data.type) == "playback_finished", "audible": bool(_active[id].get("audible", false)), "total_ms": Time.get_ticks_msec() - int(_active[id].queued)})
					if str(data.type) == "playback_finished" and bool(_active[id].get("audible", false)): speech_delivered.emit(id)
					var entry: Dictionary = _active[id]
					_active.erase(id)
					for slot: String in entry.slots: speech_finished.emit(id, slot)
					_start_queues()
			if str(data.type) == "playback_error" and current: _set_error(str(data.get("message", "Pilot speech could not be played.")))
		"exported": _set_status(str(data.get("message", "Evaluation exported.")))


func _pcm_chunk(pcm: PackedByteArray) -> void:
	if not recording and not _test_recording: return
	_recorded.append_array(pcm)
	if recording:
		var id := str(_context.get("utterance_id", ""))
		if _recognitions.has(id): (_recognitions[id] as VoiceRecognition).push_pcm(pcm)


func _recognized(result: Dictionary, id: String, context: Dictionary, generation: int, provider: String) -> void:
	var timing: Dictionary = _utterance_times.get(id, {})
	_utterance_times.erase(id)
	if _recognitions.has(id):
		(_recognitions[id] as VoiceRecognition).queue_free()
		_recognitions.erase(id)
	if generation != _generation or bool(result.get("cancelled", false)): return
	if not bool(result.ok):
		var message := _stage_error(provider, "speech recognition", str(result.get("error", "Speech recognition failed.")))
		_add_metric({"kind": "transmission", "provider": provider, "ok": false, "error": message, "dry_run": false})
		if recording and str(_context.get("utterance_id", "")) == id: _cancel_capture(message, true)
		else:
			capture_cancelled.emit(context)
			_set_error(message)
		return
	var stt_ms := maxi(0, Time.get_ticks_msec() - int(timing.get("released", Time.get_ticks_msec())))
	await _interpret(str(result.transcript), context, generation, provider, false, stt_ms, float(result.get("audio_seconds", 0.0)))


func _interpret(transcript: String, context: Dictionary, generation: int, provider: String, dry_run: bool, stt_ms: int, seconds: float) -> void:
	var started := Time.get_ticks_msec()
	_set_status("Comparing interpreted radio words." if dry_run else "Interpreting the radio transmission.")
	var response: Dictionary = await transport.send_json("https://api.openai.com/v1/responses", ["Authorization: Bearer " + str(_keys.openai)], RadioInterpreter.request_body(transcript, context, str(_config.interpreter_model)))
	if generation != _generation: return
	var interpreted: Dictionary = RadioInterpreter.parse_response(response.json, transcript) if bool(response.ok) else {"ok": false, "error": str(response.error)}
	var row := {"kind": "transmission", "models": {"recognition": str(_config.cartesia_stt) if provider == "cartesia_openai" else str(_config.openai_stt), "interpreter": str(_config.interpreter_model)}, "provider": provider, "ok": bool(interpreted.ok), "dry_run": dry_run, "transcript": transcript, "stt_ms": stt_ms, "interpret_ms": Time.get_ticks_msec() - started, "audio_seconds": seconds}
	if bool(interpreted.ok):
		row.instruction = interpreted.instruction
		row.usage = interpreted.get("usage", {})
		_set_status("Comparison complete. Export evaluation to compare the two transcripts and commands." if dry_run else "Transmission interpreted. Check the wall radio log for the response.")
		if not dry_run: instruction_ready.emit(context, interpreted.instruction)
	else:
		row.error = _stage_error("openai", "command interpretation", str(interpreted.error))
		if not dry_run: capture_cancelled.emit(context)
		_set_error(str(row.error))
	_add_metric(row)


func _start_next(slot: String) -> void:
	if _occupied(slot): return
	var queue: Array = _queues[slot]
	if queue.is_empty(): return
	var entry: Dictionary = queue[0]
	var listeners: Array[String] = []
	for value: String in entry.slots:
		if _message_current(entry.message, value): listeners.append(value)
	entry.slots = listeners
	if int(entry.generation) != _generation or listeners.is_empty():
		queue.pop_front()
		_start_next(slot)
		return
	for value in listeners:
		if _occupied(value): return
	queue.pop_front()
	var id := str(entry.message.id)
	_active[id] = entry
	_active[id].provider = str(_config.provider)
	var job: VoiceSynthesis = synthesis_factory.call() if synthesis_factory.is_valid() else VoiceSynthesis.new()
	add_child(job)
	_synthesis[id] = job
	job.completed.connect(_synthesized.bind(slot, id, int(entry.generation)))
	var key := str(_keys.cartesia) if str(_config.provider) == "cartesia_openai" else str(_keys.openai)
	job.start(str(entry.message.get("text", "")), str(entry.message.get("flight", "")), _config.duplicate(true), key, transport)


func _synthesized(result: Dictionary, _owner: String, id: String, generation: int) -> void:
	if _synthesis.has(id):
		(_synthesis[id] as VoiceSynthesis).queue_free()
		_synthesis.erase(id)
	if generation != _generation or not _active.has(id): return
	_prune_listeners(id)
	if not _active.has(id): return
	if not bool(result.ok):
		var message := _stage_error(str(_active[id].provider), "pilot speech", str(result.get("error", "Pilot voice unavailable; read the wall log.")))
		_add_metric({"kind": "speech", "provider": str(_active[id].provider), "message_id": id, "ok": false, "error": message, "first_audio_ms": -1})
		_set_error(message)
		_drop_active(id, true)
		return
	_active[id].duration = float((result.pcm as PackedByteArray).size()) / 48000.0
	_active[id].audible = _gain_for(id) > 0.001
	_add_metric({"kind": "speech", "provider": str(_active[id].provider), "model": str(_config.cartesia_tts) if str(_active[id].provider) == "cartesia_openai" else str(_config.openai_tts), "message_id": id, "ok": true, "synthesis_ms": int(result.get("elapsed_ms", 0)), "characters": int(result.get("characters", 0)), "audio_seconds": float(_active[id].duration), "usage": result.get("usage", {}), "first_audio_ms": -1, "completed": false})
	device.play(id, result.pcm, _gain_for(id))


func _gain_for(id: String) -> float:
	if _muted or not _active.has(id): return 0.0
	var volume := 0.0
	for slot: String in _active[id].slots:
		if recording and str(_context.get("receiver", "")) == slot: continue
		volume = maxf(volume, float(_volumes.get(slot, 0.75)))
	return 0.28 * float(_config.speech_gain) * volume / sqrt(maxf(_active.size(), 1))


func _update_playback_gains() -> void:
	if device == null: return
	for id: String in _active:
		var gain := _gain_for(id)
		if gain <= 0.001: _active[id].audible = false
		device.set_gain(id, gain)


func _occupied(slot: String) -> bool:
	for entry: Dictionary in _active.values():
		if slot in entry.slots: return true
	return false


func _start_queues() -> void:
	_start_next("A")
	_start_next("B")
	_update_playback_gains()


func _prune_listeners(id: String) -> void:
	if not _active.has(id): return
	var entry: Dictionary = _active[id]
	for slot: String in entry.slots.duplicate():
		if not _message_current(entry.message, slot):
			entry.slots.erase(slot)
			speech_finished.emit(id, slot)
	if entry.slots.is_empty(): _drop_active(id)


func _drop_active(id: String, failed: bool = false) -> void:
	if not _active.has(id): return
	var entry: Dictionary = _active[id]
	_active.erase(id)
	_update_speech_metric(id, {"completed": false, "cancelled": not failed})
	device.stop(id)
	if _synthesis.has(id): (_synthesis[id] as VoiceSynthesis).cancel()
	for slot: String in entry.slots:
		if failed: speech_failed.emit(id, slot)
		speech_finished.emit(id, slot)
	_start_queues.call_deferred()


func _message_current(message: Dictionary, slot: String = "") -> bool:
	if bool(message.get("preview", false)): return true
	if message_validator.is_valid() and not bool(message_validator.call(message)): return false
	return not routing_validator.is_valid() or bool(routing_validator.call(message, slot))


func _cancel_capture(message: String, failed: bool = false) -> void:
	if device != null and (device.recording or _test_recording): device.end_capture()
	if not _context.is_empty():
		var context := _context.duplicate(true)
		var id := str(context.get("utterance_id", ""))
		_context.clear()
		if _recognitions.has(id): (_recognitions[id] as VoiceRecognition).cancel()
		capture_cancelled.emit(context)
	recording = false
	_test_recording = false
	_recorded.clear()
	input_level_changed.emit(0.0)
	_update_playback_gains()
	if not message.is_empty():
		if failed: _set_error(message)
		else: _set_status(message)


func _add_metric(row: Dictionary) -> void:
	_metrics.append(row)
	if _metrics.size() > 120: _metrics.pop_front()
	settings_changed.emit()


func _update_speech_metric(id: String, fields: Dictionary) -> void:
	for index in range(_metrics.size() - 1, -1, -1):
		if str(_metrics[index].get("kind", "")) == "speech" and str(_metrics[index].get("message_id", "")) == id:
			_metrics[index].merge(fields, true)
			return


func _set_status(message: String) -> void:
	status = message
	status_changed.emit(message)


static func _stage_error(provider: String, step: String, message: String) -> String:
	return "%s %s: %s" % ["Cartesia" if provider == "cartesia_openai" else "OpenAI", step, message]


func _set_error(message: String) -> void:
	_set_status(message)
	error_occurred.emit(message)


func _process(_delta: float) -> void:
	for id: String in _active.keys(): _prune_listeners(id)
	if _test_recording and Time.get_ticks_msec() >= _test_deadline:
		device.end_capture()
		_test_recording = false
		var pcm := _recorded.duplicate()
		_recorded.clear()
		if float(VoiceAudio.pcm_metrics(pcm).rms) < 0.001: _set_error("No microphone signal was captured. Check the selected input and OS permission.")
		else:
			device.play("local-microphone-test", VoiceAudio.radio_pcm(pcm), 0.25)
			_set_status("Local microphone playback. This recording was not uploaded or saved.")
	if recording and Time.get_ticks_msec() - _record_started >= 30000: _cancel_capture("Transmission stopped at 30 seconds. Use shorter radio turns.", true)


func _exit_tree() -> void:
	cancel()
	_last_pcm.clear()
	_last_context.clear()
