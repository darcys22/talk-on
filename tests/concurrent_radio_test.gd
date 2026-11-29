extends Node3D
## Separate channels share a station, never a conversation or aircraft timer.

var _failures: PackedStringArray = []
var _starts: Array[Dictionary] = []
var _impacts := 0
var _valley: Valley


func _ready() -> void:
	_valley = Valley.new()
	add_child(_valley)
	Game.aircraft_run_started.connect(_record_start)
	Game.impacts.connect(_record_impact)
	var saved_mute := Sound.is_muted()
	Sound.set_muted(true, false)
	Sound.start_session()
	Sound.set_process(false)
	Game.set_process(false)
	_test_concurrent_strikes()
	await get_tree().create_timer(0.12).timeout
	await _test_concurrent_mix()
	_test_independent_abort()
	await get_tree().create_timer(0.12).timeout
	_test_contact_timeouts()
	await get_tree().create_timer(0.12).timeout
	_test_completion_gates()
	await get_tree().create_timer(0.12).timeout
	_test_abandon_session()
	await get_tree().create_timer(0.12).timeout
	_test_mission_reset()
	Sound.set_muted(saved_mute, false)
	await Sound.shutdown()
	if _failures.is_empty():
		print("CONCURRENT RADIO TEST PASSED")
		get_tree().quit(0)
	else:
		for failure: String in _failures: printerr("FAILED: " + failure)
		print("CONCURRENT RADIO TEST FAILED (%d)" % _failures.size())
		get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition: _failures.append(message)


func _record_start(id: String, flight: String, aim: Vector2, heading: float, duration: float) -> void:
	_starts.append({"id": id, "flight": flight, "aim": aim, "heading": heading, "duration": duration})


func _record_impact(_points: Array, _radius: float) -> void:
	_impacts += 1


func _start() -> Radio:
	TestSession.start(0)
	Game.mission.tutorial = false
	Game.paused = true
	_starts.clear()
	_impacts = 0
	var radio: Radio = Game.radio
	radio.generator_on = true
	for id: String in radio.sets: radio.sets[id].warm = 1.0
	for index in 2:
		var net: Dictionary = radio.air_nets[index]
		radio.select_radio("R%d" % (index + 1))
		radio.set_type(str(net.set_id))
		radio.set_mode(str(net.mode))
		radio.freq = float(net.frequency)
	radio.select_radio("R1")
	return radio


func _begin_two_calls(radio: Radio) -> Array[Dictionary]:
	Game.set_target_grid("700-700")
	Game.set_attack_heading(25)
	_check(radio.transmit_target(), "R1 starts Anvil's call")
	var anvil := radio.conversation_for_flight("dive_bomber")
	radio.select_radio("R2")
	Game.set_target_grid("600-600")
	Game.set_attack_heading(137)
	_check(radio.transmit_problem() == "" and radio.transmit_target(), "a second channel accepts Magpie while Anvil is still transmitting")
	var magpie := radio.conversation_for_flight("fighter")
	_check(radio.conversations.size() == 2 and str(anvil.id) != str(magpie.id), "two aircraft own distinct conversations")
	_check(str(anvil.pending.grid) == "700-700" and int(anvil.pending.heading) == 25 and str(magpie.pending.grid) == "600-600" and int(magpie.pending.heading) == 137, "each transmitted target and heading remain immutable")
	radio.tick(Radio.SEND_TIME + 0.1)
	_check(int(anvil.phase) == Radio.Phase.READBACK and str(anvil.pending.heard_grid) == "", "Anvil's readback waits on its own unattended channel")
	_check(int(magpie.phase) == Radio.Phase.READBACK and str(magpie.pending.heard_grid) != "", "Magpie's readback arrives on the selected channel")
	radio.select_radio("R1")
	radio.tick(0.1)
	anvil.pending.heard_grid = anvil.pending.grid # Operator checked the readback.
	radio.confirm_readback()
	# Anvil takes75s and Magpie40s. Dispatch Magpie35s later so their actual
	# independent ETA clocks produce overlapping run-ins, without editing timers.
	radio.tick(35.0)
	radio.select_radio("R2")
	magpie.pending.heard_grid = magpie.pending.grid
	radio.confirm_readback()
	_check(int(anvil.phase) == Radio.Phase.INBOUND and int(magpie.phase) == Radio.Phase.INBOUND, "both aircraft can be inbound concurrently")
	_check(not Game.flights_left.has("dive_bomber") and not Game.flights_left.has("fighter"), "each dispatched operational sortie is consumed exactly once")
	_check(is_equal_approx(float(anvil.timer), float(magpie.timer)), "different dispatch times preserve independent aircraft ETAs")
	radio.tick(40.0 - Radio.RUN_IN_TIME)
	_check(int(anvil.phase) == Radio.Phase.RUN_IN and int(magpie.phase) == Radio.Phase.RUN_IN and _starts.size() == 2, "both independent ETAs generate identified run-in events")
	return [anvil, magpie]


func _test_concurrent_strikes() -> void:
	var radio := _start()
	var presets := radio.sets.duplicate(true)
	# Trying the same flight through an equivalent memory cannot reserve a
	# second aircraft, even when another sortie of that type is listed.
	Game.set_target_grid("700-700")
	_check(radio.transmit_target(), "the first channel accepts a call")
	radio.select_radio("R3")
	radio.set_type("VHF")
	radio.freq = float(radio.air_nets[0].frequency)
	Game.flights_left.append("dive_bomber")
	_check(not radio.transmit_target() and radio.conversations.size() == 1 and _starts.is_empty(), "equivalent memories and duplicate sorties cannot duplicate an active aircraft")
	radio.abort()
	radio = _start()
	presets = radio.sets.duplicate(true)
	var calls := _begin_two_calls(radio)
	var planes: Dictionary = _valley.get("_planes")
	_check(planes.size() == 2 and Sound.active_flights().size() == 2, "two authored aircraft and separate spatial flybys coexist")
	_check((planes[str(calls[0].id)].model as Node3D).position.distance_to((planes[str(calls[1].id)].model as Node3D).position) > 100.0, "the second run-in does not move the first aircraft onto its path")
	Sound._tick_flights(3.0)
	var gain_sum := 0.0
	for entry: Dictionary in Sound.active_flights().values():
		var voice: AudioStreamPlayer3D = Sound.get("_flight_players")[int(entry.voice)]
		gain_sum += db_to_linear(voice.volume_db)
		_check(voice.attenuation_model == AudioStreamPlayer3D.ATTENUATION_DISABLED and voice.max_db <= Sound.AIRCRAFT_DB, "each simultaneous flyby retains non-amplifying spatial attenuation")
	_check(gain_sum <= db_to_linear(Sound.AIRCRAFT_DB) + 0.000001, "all simultaneous aircraft share the established quiet gain budget")
	radio.clear_hot() # R2 reaches only Magpie.
	_check(bool(calls[1].cleared) and not bool(calls[0].cleared), "clearance on Magpie's channel cannot clear Anvil")
	radio.select_radio("R1")
	radio.clear_hot()
	_check(bool(calls[0].cleared), "returning to Anvil's channel permits its independent clearance")
	radio.select_radio("R5")
	radio.tick(Radio.RUN_IN_TIME + 0.1)
	_check(_impacts == 2 and not radio.has_active_calls(), "both cleared strikes release independently even after the operator changes channels")
	for id: String in ["R1", "R2"]:
		_check(radio.sets[id] == presets[id], "concurrent strike lifecycles preserve saved preset settings: " + id)
	Sound._tick_flights(Radio.RUN_IN_TIME + Sound.FLIGHT_TAIL + 1.0)
	_valley._process(Radio.RUN_IN_TIME + 15.0)
	_check(Sound.active_flights().is_empty() and (_valley.get("_planes") as Dictionary).is_empty(), "every concurrent visual and audio flyby retires after its finite departure")
	for voice: AudioStreamPlayer3D in Sound.get("_flight_players"):
		_check(not voice.playing, "retired concurrent aircraft cannot leave a sustained engine loop")


func _test_independent_abort() -> void:
	var radio := _start()
	var calls := _begin_two_calls(radio)
	radio.select_radio("R1")
	radio.clear_hot()
	radio.select_radio("R5")
	radio.confirm_readback()
	radio.say_again()
	radio.clear_hot()
	radio.abort()
	_check(radio.conversations.size() == 2 and bool(calls[0].cleared) and not bool(calls[1].cleared), "an unrelated channel cannot acknowledge, repeat, clear or abort another flight")
	radio.select_radio("R2")
	radio.abort()
	_check(radio.conversations.size() == 1 and radio.conversations.has("dive_bomber") and bool(calls[0].cleared), "aborting Magpie releases only its channel and leaves Anvil's clearance intact")
	_check((_valley.get("_planes") as Dictionary).size() == 1 and Sound.active_flights().size() == 1, "abort stops only the matching aircraft model and sound")
	radio.select_radio("R1")
	radio.abort()
	_check(not radio.has_active_calls() and _impacts == 0, "each aircraft can still be aborted before release, without resolving either strike")
	_check((_valley.get("_planes") as Dictionary).is_empty() and Sound.active_flights().is_empty(), "all aborted run-ins stop their finite playback immediately")


func _test_concurrent_mix() -> void:
	var radio := _start()
	var calls := _begin_two_calls(radio)
	var camera := Camera3D.new()
	add_child(camera)
	camera.make_current()
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 2.0
	AudioServer.add_bus_effect(0, capture)
	Sound.set_muted(false, false)
	Game.paused = false
	Sound._tick_flights(3.0)
	var flight: Dictionary = Sound.active_flights()[str(calls[0].id)]
	var voice: AudioStreamPlayer3D = Sound.get("_flight_players")[int(flight.voice)]
	camera.position = voice.position + Vector3(2, 0, 0)
	Sound.set_process(true)
	await get_tree().create_timer(0.12).timeout
	capture.clear_buffer()
	await get_tree().create_timer(0.25).timeout
	var samples := capture.get_buffer(capture.get_frames_available())
	radio.select_radio("R1")
	radio.clear_hot()
	radio.select_radio("R2")
	radio.clear_hot()
	camera.position = Game.world_of(Game.en_of_grid(str(calls[0].pending.grid)), 4.0)
	radio.tick(Radio.RUN_IN_TIME + 0.1)
	capture.clear_buffer()
	await get_tree().create_timer(0.35).timeout
	samples.append_array(capture.get_buffer(capture.get_frames_available()))
	var metrics := _mix_metrics(samples)
	_check(samples.size() > 0 and float(metrics.rms) > 0.00001, "identified concurrent flybys and real strike impacts reach the actual audio mixer")
	_check(float(metrics.peak) < 0.22 and float(metrics.rms100) < 0.055, "two live aircraft and overlapping bomb releases retain comfortable mixed peak and100ms loudness")
	print("AUDIO CONCURRENT frames=%d peak=%.6f max100ms_rms=%.6f" % [samples.size(), metrics.peak, metrics.rms100])
	# Exercise each identified voice's departure, then let the real finite bomb
	# samples and their watchdogs drain. Stop only continuing room ambience.
	Sound._tick_flights(Radio.RUN_IN_TIME + Sound.FLIGHT_TAIL + 1.0)
	await get_tree().create_timer((Sound.streams.impact as AudioStream).get_length() / 0.97 + 0.3).timeout
	for child: Node in Sound.get_children():
		if child is AudioStreamPlayer: child.stop()
	await get_tree().create_timer(0.15).timeout
	capture.clear_buffer()
	await get_tree().create_timer(0.20).timeout
	var tail := _mix_metrics(capture.get_buffer(capture.get_frames_available()))
	_check(float(tail.peak) < 0.000001 and Sound.active_flights().is_empty(), "all concurrent aircraft and bomb tails become actual output silence")
	print("AUDIO CONCURRENT TAIL peak=%.8f" % tail.peak)
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	Sound.set_process(false)
	Sound.set_muted(true, false)
	Game.paused = true
	camera.queue_free()


func _mix_metrics(samples: PackedVector2Array) -> Dictionary:
	var peak := 0.0
	var energy := 0.0
	var window_energy := 0.0
	var max_window := 0.0
	var window := maxi(1, roundi(AudioServer.get_mix_rate() * 0.1))
	for i in samples.size():
		peak = maxf(peak, maxf(absf(samples[i].x), absf(samples[i].y)))
		energy += samples[i].length_squared()
		window_energy += samples[i].length_squared()
		if i >= window: window_energy -= samples[i - window].length_squared()
		max_window = maxf(max_window, window_energy)
	return {"peak": peak, "rms": sqrt(energy / maxf(samples.size() * 2.0, 1.0)),
		"rms100": sqrt(max_window / maxf(mini(window, samples.size()) * 2.0, 1.0))}


func _test_contact_timeouts() -> void:
	var radio := _start()
	Game.set_target_grid("700-700")
	_check(radio.transmit_target(), "a call can wait for an unattended readback")
	radio.select_radio("R5")
	radio.tick(Radio.SEND_TIME + 0.1)
	radio.tick(Radio.READBACK_TIMEOUT + 0.1)
	_check(not radio.has_active_calls() and Game.flights_left.has("dive_bomber"), "lost-contact readback timeout releases its channel without consuming an undispatched sortie")
	radio.select_radio("R1")
	_check(radio.transmit_problem() == "" and radio.transmit_target(), "the expired channel immediately accepts a fresh call")
	radio.tick(Radio.SEND_TIME + 0.1)
	radio.current_conversation().pending.heard_grid = radio.current_conversation().pending.grid
	radio.confirm_readback()
	radio.generator_on = false
	radio.tick(75.0 - Radio.RUN_IN_TIME)
	_check(radio.has_active_calls(), "power loss does not freeze or discard an inbound aircraft")
	radio.tick(Radio.RUN_IN_TIME + 0.1)
	radio.tick(Radio.GO_AROUND_TIME)
	radio.tick(Radio.RUN_IN_TIME + 0.1)
	_check(not radio.has_active_calls() and _impacts == 0, "an unreachable aircraft makes one go-around then returns, releasing its channel without weapons")


func _test_abandon_session() -> void:
	var radio := _start()
	_begin_two_calls(radio)
	_check(not Game.campaign.completed("post09", "first_light"), "the active fixture has no completed tutorial result")
	Game.leave_assignment()
	_check(not Game.running and Game.paused and not radio.has_active_calls(), "leaving the post stops the session and releases every conversation")
	_check((_valley.get("_planes") as Dictionary).is_empty() and Sound.active_flights().is_empty(), "leaving the post retires all authored planes and spatial sound voices")
	_check(not Game.campaign.completed("post09", "first_light"), "abandoning an assignment cannot award tutorial or mission progress")


func _test_mission_reset() -> void:
	var radio := _start()
	_begin_two_calls(radio)
	_check(radio.has_active_calls(), "two live calls exist before restart")
	TestSession.start(1)
	_check(not radio.has_active_calls() and (_valley.get("_planes") as Dictionary).is_empty() and Sound.active_flights().is_empty(), "mission restart clears all conversations and every associated model and sound")
	_check(radio.current_conversation().is_empty(), "restart leaves no selected-channel instructions")


func _test_completion_gates() -> void:
	var radio := _start()
	Game.set_target_grid("700-700")
	radio.transmit_target()
	for target: Dictionary in Game.targets: target.alive = false
	Game.tick(Game.END_DELAY + 1.0)
	Game.tick(Game.END_DELAY + 1.0)
	_check(Game.running and radio.has_active_calls(), "destroying the final target cannot end the assignment with another aircraft still awaiting instructions")
	radio.abort()
	Game.tick(0.1)
	_check(Game.running and not radio.transmit_target() and not radio.has_active_calls(), "a new transmission cannot reopen an operational assignment during its completed-target debrief delay")
	Game.tick(Game.END_DELAY + 0.1)
	_check(not Game.running and not radio.has_active_calls(), "successful completion proceeds after the final conversation is released")
	_check(not radio.transmit_target() and not radio.has_active_calls(), "a stopped assignment cannot open another aircraft conversation")
	radio = _start()
	Game.set_target_grid("700-700")
	radio.transmit_target()
	Game.time_left = 0.0
	Game.tick(0.1)
	Game.tick(1.1)
	_check(not Game.running and not radio.has_active_calls(), "forced time-limit debrief cancels all remaining conversations instead of leaving frozen channels")
