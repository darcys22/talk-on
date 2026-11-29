class_name VoiceDevice
extends Node
## Platform microphone, browser vault and finite speech playback boundary.

signal event(data: Dictionary)
signal pcm_chunk(pcm: PackedByteArray)
signal level_changed(value: float)

const MIC_BUS := "TalkOnMicrophoneCapture"
var microphone_ready := false
var recording := false
var persist_settings := true
var devices: Array[Dictionary] = []
var _bridge: JavaScriptObject
var _capture: AudioEffectCapture
var _microphone: AudioStreamPlayer
var _frames := PackedVector2Array()
var _playbacks: Dictionary = {}


func _ready() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval(FileAccess.get_file_as_string("res://assets/voice/local_voice.js"), true)
		_bridge = JavaScriptBridge.get_interface("TalkOnVoiceLocal")
		if persist_settings: _bridge.initialize()
		else: event.emit({"type": "loaded", "config": {}, "credentials": {}})
	else:
		_refresh_native_devices()


func request_microphone(device: String = "") -> void:
	if OS.has_feature("web"):
		_bridge.requestMicrophone(device)
		return
	OS.request_permissions()
	if not device.is_empty() and device in AudioServer.get_input_device_list(): AudioServer.input_device = device
	if _microphone == null:
		if AudioServer.get_bus_index(MIC_BUS) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, MIC_BUS)
		var index := AudioServer.get_bus_index(MIC_BUS)
		AudioServer.set_bus_mute(index, true)
		_capture = AudioEffectCapture.new()
		_capture.buffer_length = 1.0
		AudioServer.add_bus_effect(index, _capture)
		_microphone = AudioStreamPlayer.new()
		_microphone.bus = MIC_BUS
		_microphone.stream = AudioStreamMicrophone.new()
		add_child(_microphone)
	microphone_ready = true
	_refresh_native_devices()
	event.emit({"type": "microphone_ready"})


func begin_capture() -> bool:
	if not microphone_ready: return false
	_frames.clear()
	if OS.has_feature("web"):
		recording = bool(_bridge.beginCapture())
	else:
		_capture.clear_buffer()
		_microphone.play()
		recording = true
	return recording


func end_capture() -> void:
	if OS.has_feature("web"):
		_bridge.endCapture()
		_drain_web()
	else:
		_drain_native()
		_flush_frames()
		if _microphone != null: _microphone.stop()
	recording = false
	level_changed.emit(0.0)


func save_browser(config: Dictionary, credentials: Dictionary) -> void:
	_bridge.save(JSON.stringify(config), JSON.stringify(credentials))


func forget_browser() -> void:
	_bridge.forget()


func play(id: String, pcm: PackedByteArray, gain: float) -> void:
	stop(id)
	var seconds := float(pcm.size()) / 48000.0
	if pcm.is_empty() or seconds > VoiceAudio.MAX_SECONDS:
		event.emit({"type": "playback_error", "id": id, "message": "Pilot speech was empty or too long."})
		return
	var entry := {"deadline": Time.get_ticks_msec() + int((seconds + 0.25) * 1000.0)}
	if OS.has_feature("web"):
		_playbacks[id] = entry
		_bridge.play(id, Marshalls.raw_to_base64(pcm), clampf(gain, 0.0, 0.35))
	else:
		var stream := AudioStreamWAV.new()
		stream.format = AudioStreamWAV.FORMAT_16_BITS
		stream.mix_rate = VoiceAudio.SAMPLE_RATE
		stream.stereo = false
		stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
		stream.data = pcm
		var player := AudioStreamPlayer.new()
		player.stream = stream
		player.volume_db = linear_to_db(maxf(clampf(gain, 0.0, 0.35), 0.00001))
		add_child(player)
		entry.player = player
		_playbacks[id] = entry
		player.play()
		event.emit({"type": "playback_started", "id": id})


func set_gain(id: String, gain: float) -> void:
	if not _playbacks.has(id): return
	gain = clampf(gain, 0.0, 0.35)
	if OS.has_feature("web"): _bridge.gain(id, gain)
	else: (_playbacks[id].player as AudioStreamPlayer).volume_db = linear_to_db(maxf(gain, 0.00001))


func stop(id: String) -> void:
	if not _playbacks.has(id): return
	if OS.has_feature("web"): _bridge.stop(id)
	else:
		var player: AudioStreamPlayer = _playbacks[id].player
		player.stop()
		player.stream = null
		player.queue_free()
	_playbacks.erase(id)


func stop_all() -> void:
	for id: String in _playbacks.keys(): stop(id)


func download(name: String, json: String) -> void:
	if OS.has_feature("web"): _bridge.download(name, json)
	else:
		var file := FileAccess.open("user://" + name, FileAccess.WRITE)
		if file != null:
			file.store_string(json)
			file.close()
			event.emit({"type": "exported", "message": "Evaluation saved in the game’s local app-data folder."})


func _process(_delta: float) -> void:
	if OS.has_feature("web"): _drain_web()
	else: _drain_native()
	for id: String in _playbacks.keys():
		if Time.get_ticks_msec() >= int(_playbacks[id].deadline):
			stop(id)
			event.emit({"type": "playback_error" if OS.has_feature("web") else "playback_finished", "id": id, "message": "Speech playback stopped at its deadline."})


func _drain_web() -> void:
	if _bridge == null: return
	var parsed: Variant = JSON.parse_string(str(_bridge.drain()))
	if not parsed is Dictionary: return
	for data: Dictionary in parsed.get("events", []):
		var type := str(data.get("type", ""))
		if type == "microphone_ready": microphone_ready = true
		elif type in ["microphone_error", "microphone_lost"]: microphone_ready = false
		elif type == "devices":
			devices.clear()
			for device: Dictionary in data.devices: devices.append({"id": str(device.id), "label": str(device.name)})
		elif type in ["playback_finished", "playback_error"]:
			stop(str(data.get("id", "")))
		event.emit(data)
	for chunk: String in parsed.get("chunks", []):
		if recording: pcm_chunk.emit(Marshalls.base64_to_raw(chunk))
	if recording: level_changed.emit(float(parsed.get("level", 0.0)))


func _drain_native() -> void:
	if _capture == null or not recording: return
	var available := _capture.get_frames_available()
	if available <= 0: return
	var buffer := _capture.get_buffer(available)
	_frames.append_array(buffer)
	if _frames.size() >= int(AudioServer.get_mix_rate() * 0.08): _flush_frames()


func _flush_frames() -> void:
	if _frames.is_empty(): return
	var pcm := VoiceAudio.resample(_frames, AudioServer.get_mix_rate())
	_frames.clear()
	var metrics := VoiceAudio.pcm_metrics(pcm)
	level_changed.emit(float(metrics.rms))
	pcm_chunk.emit(pcm)


func _refresh_native_devices() -> void:
	devices.clear()
	for name in AudioServer.get_input_device_list(): devices.append({"id": str(name), "label": str(name)})


func _exit_tree() -> void:
	stop_all()
	if OS.has_feature("web"):
		if _bridge != null: _bridge.releaseMicrophone()
	elif _microphone != null:
		_microphone.stop()
		_microphone.stream = null
		var index := AudioServer.get_bus_index(MIC_BUS)
		if index >= 0 and _capture != null:
			for i in range(AudioServer.get_bus_effect_count(index) - 1, -1, -1):
				if AudioServer.get_bus_effect(index, i) == _capture: AudioServer.remove_bus_effect(index, i)
