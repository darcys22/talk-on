extends Node3D
## Exercise the real mixer, including mute, buses, every clip and loop recovery.
## Optional evidence reel: -- --output=/tmp/talk-on-audio-mix.wav

var _failures: PackedStringArray = []
var _capture: AudioEffectCapture
var _evidence := PackedVector2Array()
var _flight_evidence := PackedVector2Array()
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
	var gains := {"wind": -24.0, "generator": -25.0, "static": -32.0, "click": -17.0, "paper": -20.0, "teleprinter": -21.0, "squelch": -22.0, "aircraft": Sound.AIRCRAFT_DB, "whistle": Sound.WHISTLE_DB, "impact": Sound.IMPACT_DB}
	for key: String in gains:
		var player: Node
		match key:
			"aircraft": player = Sound.get("_flight_players")[0]
			"whistle": player = Sound.get("_whistle_players")[0]
			"impact": player = Sound.get("_impact_players")[0]
			_: player = Sound.players[key]
		player.set("volume_db", gains[key])
		if player is AudioStreamPlayer3D:
			player.position = Vector3(0, 0, -10)
			_check(player.attenuation_model == AudioStreamPlayer3D.ATTENUATION_DISABLED and player.max_db <= gains[key], "spatial source cannot amplify its gain near the listener: " + key)
		await _settle()
		player.call("play")
		var samples := await _read_mix(0.30)
		var metrics := _metrics(samples)
		_check(samples.size() > 0 and metrics.rms > 0.00001, "real mixer emits nonzero " + key)
		_check(metrics.peak < 0.18 and metrics.rms100 < 0.055, "nearby clip has a comfortable peak and100ms loudness: " + key)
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
	await _test_full_flight(camera)
	await _test_finite_endpoints()
	_check(FileAccess.file_exists(Sound.CONFIG_PATH) == existed and (not existed or FileAccess.get_file_as_bytes(Sound.CONFIG_PATH) == config_before), "all audio checks preserve the player's saved preference")


func _stop_voices() -> void:
	for child in Sound.get_children():
		if child is AudioStreamPlayer or child is AudioStreamPlayer3D:
			child.call("stop")


func _test_full_flight(camera: Camera3D) -> void:
	TestSession.start(1)
	Game.set_process(false) # Keep the test independent of mission deadlines.
	Game.paused = false
	_stop_voices()
	var wind: AudioStreamPlayer = Sound.players.wind
	wind.play()
	await _settle()
	var ambient := _metrics(await _read_mix(0.50))
	var radio: Radio = Game.radio
	radio.generator_on = true
	for id: String in radio.sets: radio.sets[id].warm = 1.0
	for net: Dictionary in radio.air_nets:
		if str(net.flight) == "level_bomber":
			radio.set_type(str(net.set_id))
			radio.set_mode(str(net.mode))
			radio.freq = float(net.frequency)
	var aim := Vector2(120, 1000)
	Game.set_target_grid(Game.grid_of(aim))
	Game.set_attack_heading(0)
	_check(radio.transmit_target(), "the full-flight sound check calls a real aircraft on its assigned channel")
	radio.tick(Radio.SEND_TIME + 0.1)
	var call := radio.current_conversation()
	if call.is_empty(): return
	call.pending.heard_grid = call.pending.grid # Operator checked this readback.
	radio.confirm_readback()
	radio.tick(float(call.timer) - Radio.RUN_IN_TIME)
	radio.clear_hot()
	_check(int(call.phase) == Radio.Phase.RUN_IN and bool(call.cleared), "actual confirmation and clearance start an identified production run")
	Sound.start_session()
	Sound.set_process(true)
	camera.position = Vector3(0, 31.7, 0)
	# The real12s run passes the tower and releases the actual bomber's stick.
	var mixed := PackedVector2Array()
	var started := Time.get_ticks_msec()
	var previous_elapsed := 0.0
	var impacted := false
	var stressed := false
	var drain_time := maxf(Sound.FLIGHT_TAIL, (Sound.streams.impact as AudioStream).get_length() / 0.97 + 1.0) + 0.4
	_capture.clear_buffer()
	while true:
		var elapsed := (Time.get_ticks_msec() - started) / 1000.0
		if elapsed > Radio.RUN_IN_TIME + drain_time:
			break
		radio.tick(elapsed - previous_elapsed)
		previous_elapsed = elapsed
		if not impacted and not radio.has_active_calls():
			impacted = true
			Sound.click()
			Sound.paper()
		if not stressed and elapsed >= Radio.RUN_IN_TIME + 1.0:
			stressed = true
			# Stress allocation near overlapping impact tails, while the plane
			# departs. This must remain quiet even at2m.
			camera.position = Game.world_of(aim, 4.0)
			Game.impacts.emit([aim, aim, aim], 45.0)
			Game.impacts.emit([aim, aim, aim], 45.0)
			var group_gain := 0.0
			for voice: AudioStreamPlayer3D in Sound.get("_impact_players"):
				if voice.playing:
					group_gain += db_to_linear(voice.volume_db)
			_check(group_gain <= db_to_linear(Sound.IMPACT_DB) + 0.000001, "overlapping bomb tails share one fixed gain budget")
		mixed.append_array(await _read_mix(0.10))
	var metrics := _metrics(mixed)
	_check(impacted and Game.last_impacts.size() == int(Game.aircraft.level_bomber.count), "the actual cleared bomber resolves its complete weapon stick")
	_check(mixed.size() > AudioServer.get_mix_rate() * Radio.RUN_IN_TIME, "full runtime approach, weapons release and departure reach the mixer")
	_check(metrics.peak < 0.22 and metrics.rms100 < 0.055, "full flight plus overlapping bombs stays below peak and100ms RMS limits")
	_check(metrics.rms100 < ambient.rms100 * 8.0, "flyover cannot jump more than18dB above wind ambience")
	_check(metrics.step < 0.06, "flight, whoosh and impacts have no large sample discontinuities")
	_check(absf(metrics.left_energy - metrics.right_energy) > (metrics.left_energy + metrics.right_energy) * 0.01, "bounded flight retains positional stereo")
	print("AUDIO FLIGHT frames=%d peak=%.6f max100ms_rms=%.6f wind100ms_rms=%.6f max_step=%.6f" % [mixed.size(), metrics.peak, metrics.rms100, ambient.rms100, metrics.step])
	_flight_evidence = mixed
	_evidence.append_array(mixed)
	_stop_nonspatial()
	await _assert_silent_tail("natural flight and bomb departure")
	Sound.set_process(false)
	_stop_voices()


func _stop_nonspatial() -> void:
	for child in Sound.get_children():
		if child is AudioStreamPlayer:
			child.stop()


func _assert_silent_tail(context: String) -> void:
	await _settle()
	# stop() drains queued mixer blocks. Assert a fresh quarter second of
	# silence after that bounded drain, rather than including the stop ramp.
	await get_tree().create_timer(0.25).timeout
	_capture.clear_buffer()
	var tail := await _read_mix(0.25)
	_check(tail.size() > 0 and _metrics(tail).peak < 0.000001, "actual effect output is silent after " + context)
	_check(Sound.active_flights().is_empty(), "identified flight timers end after " + context)
	for child in Sound.get_children():
		if child is AudioStreamPlayer3D:
			_check(not child.playing, "spatial playback ends after " + context)
	print("AUDIO TAIL %s peak=%.8f" % [context, _metrics(tail).peak])


func _test_finite_endpoints() -> void:
	for child in Sound.get_children():
		if not (child is AudioStreamPlayer or child is AudioStreamPlayer3D): continue
		if child.name in ["Wind", "Generator", "Static"]: continue
		if child is AudioStreamPlayer3D and child in Sound.get("_flight_players"): continue
		_check((child.get("stream") as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_DISABLED, "one-shot stream is explicitly finite: " + str(child.name))
	Sound.set_process(true)
	Game.radio.cancel_all()
	Game.paused = false
	var aim := Vector2(120, 1000)
	# An accidental loop flag must still stop at the event's finite deadline.
	for voice: AudioStreamPlayer3D in Sound.get("_impact_players"):
		(voice.stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
		(voice.stream as AudioStreamWAV).loop_begin = 0
		(voice.stream as AudioStreamWAV).loop_end = roundi(voice.stream.get_length() * (voice.stream as AudioStreamWAV).mix_rate)
	Game.impacts.emit([aim], 45.0)
	await get_tree().create_timer((Sound.streams.impact as AudioStream).get_length() / 0.97 + 0.3).timeout
	await _assert_silent_tail("the one-shot deadline, even with an accidental loop flag")
	for voice: AudioStreamPlayer3D in Sound.get("_impact_players"):
		(voice.stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_DISABLED
	Game.aircraft_run_started.emit("audio-pause", "level_bomber", aim, 0.0, 1.0)
	Game.impacts.emit([aim, aim, aim], 45.0)
	await get_tree().create_timer(0.1).timeout
	Game.paused = true
	await get_tree().create_timer(0.1).timeout
	Game.paused = false
	await _assert_silent_tail("pause and unpause without restarting stale effects")
	Game.aircraft_run_started.emit("audio-reset", "level_bomber", aim, 0.0, 1.0)
	Game.impacts.emit([aim], 45.0)
	TestSession.start(0)
	Game.paused = false
	_stop_nonspatial() # New printed orders may make their own finite paper cue.
	await _assert_silent_tail("mission reset")
	TestSession.start(1)
	Game.paused = false
	Game.aircraft_run_started.emit("audio-end", "level_bomber", aim, 0.0, 1.0)
	Game.impacts.emit([aim], 45.0)
	Game.time_left = 0.0
	Game.tick(0.1)
	Game.tick(1.1)
	_stop_nonspatial()
	await _assert_silent_tail("mission end")
	Sound.set_process(false)


func _settle() -> void:
	await get_tree().create_timer(0.08).timeout
	_capture.clear_buffer()


func _read_mix(seconds: float) -> PackedVector2Array:
	await get_tree().create_timer(seconds).timeout
	var frames := _capture.get_frames_available()
	return _capture.get_buffer(frames) if frames > 0 else PackedVector2Array()


func _metrics(samples: PackedVector2Array) -> Dictionary:
	var energy := 0.0
	var left_energy := 0.0
	var right_energy := 0.0
	var peak := 0.0
	var window_energy := 0.0
	var maximum_window := 0.0
	var window := maxi(1, roundi(AudioServer.get_mix_rate() * 0.1))
	var step := 0.0
	for index in samples.size():
		var frame := samples[index]
		energy += frame.length_squared()
		left_energy += frame.x * frame.x
		right_energy += frame.y * frame.y
		window_energy += frame.length_squared()
		if index >= window:
			window_energy -= samples[index - window].length_squared()
		maximum_window = maxf(maximum_window, window_energy)
		peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
		if index > 0:
			var difference := frame - samples[index - 1]
			step = maxf(step, maxf(absf(difference.x), absf(difference.y)))
	return {"rms": sqrt(energy / maxf(samples.size() * 2.0, 1.0)), "peak": peak, "rms100": sqrt(maximum_window / maxf(mini(window, samples.size()) * 2.0, 1.0)), "step": step, "left_energy": left_energy, "right_energy": right_energy}


func _write_evidence() -> void:
	_write_wav(_evidence, _output)
	_write_wav(_flight_evidence, _output.get_basename() + "-flight.wav")


func _write_wav(samples: PackedVector2Array, path: String) -> void:
	var pcm := PackedByteArray()
	pcm.resize(samples.size() * 4)
	for index in samples.size():
		pcm.encode_s16(index * 4, roundi(clampf(samples[index].x, -1, 1) * 32767))
		pcm.encode_s16(index * 4 + 2, roundi(clampf(samples[index].y, -1, 1) * 32767))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.stereo = true
	wav.mix_rate = roundi(AudioServer.get_mix_rate())
	wav.data = pcm
	_check(wav.save_to_wav(path) == OK, "mixed evidence WAV is saved")
	print("AUDIO MIX EVIDENCE " + path)
