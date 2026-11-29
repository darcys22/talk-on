extends Node3D
## Exercise the real mixer, including mute, buses, every clip and loop recovery.
## Optional evidence reel: -- --output=/tmp/talk-on-audio-mix.wav

var _failures: PackedStringArray = []
var _capture: AudioEffectCapture
var _evidence := PackedVector2Array()
var _output := ""


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output="):
			_output = argument.trim_prefix("--output=")
	var saved_mute := Sound.is_muted()
	await _run()
	Sound.set_muted(saved_mute, false)
	if _capture != null:
		AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
		_capture = null
	if not _output.is_empty():
		_write_evidence()
	await Sound.shutdown()
	if _failures.is_empty():
		print("AUDIO TEST PASSED")
		get_tree().quit(0)
	else:
		for failure in _failures:
			printerr("FAILED: " + failure)
		print("AUDIO TEST FAILED (%d)" % _failures.size())
		get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _run() -> void:
	_check(not Sound.session_started and not (Sound.players.wind as AudioStreamPlayer).playing, "audio waits for a start gesture")
	var existed := FileAccess.file_exists(Sound.CONFIG_PATH)
	var config_before := FileAccess.get_file_as_bytes(Sound.CONFIG_PATH) if existed else PackedByteArray()
	Sound.set_muted(not Sound.is_muted(), false)
	Sound.set_muted(false, false)
	_check(FileAccess.file_exists(Sound.CONFIG_PATH) == existed and (not existed or FileAccess.get_file_as_bytes(Sound.CONFIG_PATH) == config_before), "temporary capture mute never writes the saved preference")
	for bus_name: String in [Sound.AMBIENCE_BUS, Sound.EFFECTS_BUS]:
		var index := AudioServer.get_bus_index(bus_name)
		_check(index > 0 and AudioServer.get_bus_send(index) == "Master" and not AudioServer.is_bus_mute(index), "audio bus reaches unmuted Master: " + bus_name)
	var count := AudioServer.bus_count
	Sound._ensure_bus(Sound.AMBIENCE_BUS)
	_check(AudioServer.bus_count == count, "initializing an existing bus leaves its order unchanged")
	var camera := Camera3D.new()
	add_child(camera)
	camera.make_current()
	Sound.start_session()
	(Sound.players.wind as AudioStreamPlayer).stop()
	Sound.start_session()
	_check((Sound.players.wind as AudioStreamPlayer).playing, "an enable gesture repairs a stopped ambient loop")
	# Freeze only the automation; playback still runs through the actual mixer.
	Sound.set_process(false)
	for child in Sound.get_children():
		if child is AudioStreamPlayer or child is AudioStreamPlayer3D:
			child.call("stop")
	_capture = AudioEffectCapture.new()
	_capture.buffer_length = 2.0
	AudioServer.add_bus_effect(0, _capture)
	var gains := {"wind": -24.0, "generator": -25.0, "static": -32.0, "click": -17.0, "paper": -20.0, "teleprinter": -21.0, "squelch": -22.0, "aircraft": -10.0, "whistle": -12.0, "impact": -10.0}
	for key: String in gains:
		var player: Node = Sound.players[key]
		player.set("volume_db", gains[key])
		if player is AudioStreamPlayer3D:
			player.position = Vector3(0, 0, -10)
		await _settle()
		player.call("play")
		var samples := await _read_mix(0.30)
		var metrics := _metrics(samples)
		_check(samples.size() > 0 and metrics.rms > 0.00001, "real mixer emits nonzero " + key)
		_check(metrics.peak < 0.98, "mixed clip retains digital headroom: " + key)
		print("AUDIO MIX %s frames=%d rms=%.6f peak=%.6f" % [key, samples.size(), metrics.rms, metrics.peak])
		_evidence.append_array(samples)
		player.call("stop")
	var wind: AudioStreamPlayer = Sound.players.wind
	wind.play()
	Sound.set_muted(true, false)
	await _settle()
	var muted_samples := await _read_mix(0.20)
	_check(muted_samples.size() > 0 and _metrics(muted_samples).peak < 0.000001, "mute silences the actual output")
	Sound.set_muted(false, false)
	await _settle()
	var restored_samples := await _read_mix(0.20)
	_check(_metrics(restored_samples).rms > 0.00001, "unmute restores audible output without restarting the mission")
	_check(FileAccess.file_exists(Sound.CONFIG_PATH) == existed and (not existed or FileAccess.get_file_as_bytes(Sound.CONFIG_PATH) == config_before), "all audio checks preserve the player's saved preference")


func _settle() -> void:
	await get_tree().create_timer(0.08).timeout
	_capture.clear_buffer()


func _read_mix(seconds: float) -> PackedVector2Array:
	await get_tree().create_timer(seconds).timeout
	var frames := _capture.get_frames_available()
	return _capture.get_buffer(frames) if frames > 0 else PackedVector2Array()


func _metrics(samples: PackedVector2Array) -> Dictionary:
	var energy := 0.0
	var peak := 0.0
	for frame: Vector2 in samples:
		energy += frame.length_squared()
		peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
	return {"rms": sqrt(energy / maxf(samples.size() * 2.0, 1.0)), "peak": peak}


func _write_evidence() -> void:
	var pcm := PackedByteArray()
	pcm.resize(_evidence.size() * 4)
	for index in _evidence.size():
		pcm.encode_s16(index * 4, roundi(clampf(_evidence[index].x, -1, 1) * 32767))
		pcm.encode_s16(index * 4 + 2, roundi(clampf(_evidence[index].y, -1, 1) * 32767))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.stereo = true
	wav.mix_rate = roundi(AudioServer.get_mix_rate())
	wav.data = pcm
	_check(wav.save_to_wav(_output) == OK, "mixed evidence WAV is saved")
	print("AUDIO MIX EVIDENCE " + _output)
