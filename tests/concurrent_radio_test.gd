extends Node3D
## Two monitored nets, bounded voice deadlines and identified aircraft lifetimes.

var _failures: PackedStringArray = []
var _starts: Array[Dictionary] = []
var _messages: Array[Dictionary] = []
var _impacts := 0
var _valley: Valley
var _utterance := 0


func _ready() -> void:
	_valley = Valley.new()
	add_child(_valley)
	Game.aircraft_run_started.connect(_record_start)
	Game.impacts.connect(_record_impact)
	Game.radio.traffic.connect(_record_message)
	var saved_mute := Sound.is_muted()
	Sound.set_muted(true, false)
	Sound.start_session()
	Sound.set_process(false)
	Game.set_process(false)
	_test_dual_monitoring()
	_test_concurrent_strikes()
	await get_tree().create_timer(0.12).timeout
	_test_independent_abort()
	await get_tree().create_timer(0.12).timeout
	_test_bounded_delivery_and_stale_clearance()
	_test_large_tick_and_message_expiry()
	_test_readback_timeout()
	_test_abandon_and_restart()
	_test_completion_gates()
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


func _record_message(message: Dictionary) -> void:
	_messages.append(message.duplicate(true))


func _start() -> Radio:
	TestSession.start()
	Game.mission.tutorial = false
	Game.paused = true
	_starts.clear()
	_messages.clear()
	_impacts = 0
	var radio: Radio = Game.radio
	TestSession.program_air(radio, "A", 0, "R1")
	TestSession.program_air(radio, "B", 1, "R2")
	radio.select_tx("A")
	return radio


func _begin_two_calls(radio: Radio) -> Array[Dictionary]:
	_check(bool(TestSession.instruct(radio, "order", "700-700", 25, "A").accepted), "A starts Anvil's spoken target order")
	_check(bool(TestSession.instruct(radio, "order", "600-600", 137, "B").accepted), "B accepts Magpie while Anvil has an independent call")
	var anvil := radio.conversation_for_flight("dive_bomber")
	var magpie := radio.conversation_for_flight("fighter")
	_check(radio.conversations.size() == 2 and str(anvil.id) != str(magpie.id), "the two aircraft have distinct conversation identities")
	radio.tick(Radio.SEND_TIME + 0.01)
	_check(str(anvil.pending.heard_grid) != "" and str(magpie.pending.heard_grid) != "", "both monitored receivers deliver their readbacks regardless of TX selection")
	TestSession.instruct(radio, "confirm", null, null, "A")
	# Dispatch Magpie35s after Anvil so75s and40s ETA clocks reach approach together.
	radio.tick(35.0)
	TestSession.instruct(radio, "confirm", null, null, "B")
	_check(int(anvil.phase) == Radio.Phase.INBOUND and int(magpie.phase) == Radio.Phase.INBOUND and is_equal_approx(float(anvil.timer), float(magpie.timer)), "aircraft ETAs advance independently and overlap without changing their timers")
	radio.tick(40.0 - Radio.RUN_IN_TIME)
	_check(anvil.phase == Radio.Phase.APPROACH and magpie.phase == Radio.Phase.APPROACH, "each arriving aircraft owns its own cue-delivery allowance")
	radio.speech_delivered(str(anvil.cue_id))
	radio.speech_delivered(str(magpie.cue_id))
	_check(anvil.phase == Radio.Phase.RUN_IN and magpie.phase == Radio.Phase.RUN_IN and _starts.size() == 2, "two delivered cues start independent authored attack runs")
	return [anvil, magpie]


func _test_dual_monitoring() -> void:
	var radio := _start()
	var a: Dictionary = radio.air_nets[0]
	var b: Dictionary = radio.air_nets[1]
	_check(radio.monitoring_slots(a) == ["A"] and radio.monitoring_slots(b) == ["B"], "A and B independently monitor the assigned nets")
	_utterance += 1
	var context := radio.begin_transmission("monitor-%d" % _utterance)
	_check(radio.monitoring_slots(a).is_empty() and radio.monitoring_slots(b) == ["B"], "PTT suppresses only its half-duplex receiver while the other remains audible")
	radio.cancel_transmission(context)
	radio.assign_receiver("B", "R1")
	_check(radio.monitoring_slots(a) == ["A", "B"] and radio.conversations.is_empty(), "duplicate receiver assignments identify one net without creating an aircraft")
	TestSession.instruct(radio, "order", "700-700", 25, "A")
	_check(not bool(TestSession.instruct(radio, "order", "600-600", 90, "B").accepted) and radio.conversations.size() == 1, "equivalent receiver assignments cannot duplicate a live flight")
	radio.tick(Radio.SEND_TIME + 0.01)
	var pilots: Array[Dictionary] = []
	for message: Dictionary in _messages:
		if message.kind == "pilot": pilots.append(message)
	_check(pilots.size() == 2 and pilots[1].receivers == ["A", "B"], "one identified readback lists both listening paths for playback deduplication")


func _test_concurrent_strikes() -> void:
	var radio := _start()
	var saved := radio.presets.duplicate(true)
	var calls := _begin_two_calls(radio)
	var planes: Dictionary = _valley.get("_planes")
	_check(planes.size() == 2 and Sound.active_flights().size() == 2, "two real imported aircraft and identified spatial flybys coexist")
	_check((planes[str(calls[0].id)].model as Node3D).position.distance_to((planes[str(calls[1].id)].model as Node3D).position) > 100, "a new run does not reposition the other aircraft")
	for event: Dictionary in _starts:
		_check(is_equal_approx(float(event.duration), Radio.RUN_IN_TIME), "visual flight duration is the same30s deadline as the radio pass")
	Sound._tick_flights(3.0)
	var gain_sum := 0.0
	for entry: Dictionary in Sound.active_flights().values():
		var voice: AudioStreamPlayer3D = Sound.get("_flight_players")[int(entry.voice)]
		gain_sum += db_to_linear(voice.volume_db)
	_check(gain_sum <= db_to_linear(Sound.AIRCRAFT_DB) + 0.000001, "concurrent aircraft retain the quiet aggregate gain budget")
	TestSession.instruct(radio, "clear", null, null, "B")
	_check(bool(calls[1].cleared) and not bool(calls[0].cleared), "Magpie's clearance cannot authorize Anvil")
	TestSession.instruct(radio, "clear", null, null, "A")
	radio.select_tx("B")
	radio.tick(Radio.RUN_IN_TIME + 0.01)
	_check(_impacts == 2 and not radio.has_active_calls(), "both accepted clearances release independently of later TX selection")
	_check(radio.presets == saved, "aircraft lifecycle never rewrites saved channel memories")
	Sound._tick_flights(Radio.RUN_IN_TIME + Sound.FLIGHT_TAIL + 1.0)
	_valley._process(Radio.RUN_IN_TIME + 15.0)
	_check(Sound.active_flights().is_empty() and (_valley.get("_planes") as Dictionary).is_empty(), "every identified model and finite aircraft sound retires")
	for voice: AudioStreamPlayer3D in Sound.get("_flight_players"):
		_check(not voice.playing, "a retired flyby leaves no sustained engine playback")


func _test_independent_abort() -> void:
	var radio := _start()
	var calls := _begin_two_calls(radio)
	TestSession.instruct(radio, "clear", null, null, "A")
	var wrong := TestSession.instruct(radio, "abort", null, null, "B", "Anvil")
	_check(not bool(wrong.accepted) and radio.conversations.size() == 2 and bool(calls[0].cleared), "wrong-channel callsign cannot abort another net")
	TestSession.instruct(radio, "abort", null, null, "B")
	_check(radio.conversations.size() == 1 and radio.conversations.has("dive_bomber") and bool(calls[0].cleared), "aborting B leaves A's call and clearance untouched")
	_check((_valley.get("_planes") as Dictionary).size() == 1 and Sound.active_flights().size() == 1, "abort retires only the matching aircraft's model and sound")
	TestSession.instruct(radio, "abort", null, null, "A")
	_check(not radio.has_active_calls() and _impacts == 0, "a previously cleared aircraft can still abort before its release deadline")
	_check((_valley.get("_planes") as Dictionary).is_empty() and Sound.active_flights().is_empty(), "all aborted run-ins stop locally and immediately")


func _test_bounded_delivery_and_stale_clearance() -> void:
	var radio := _start()
	TestSession.instruct(radio, "order", "700-700", 25)
	radio.tick(Radio.SEND_TIME + 0.01)
	TestSession.instruct(radio, "confirm")
	var call := radio.current_conversation("A")
	radio.tick(float(call.timer) - Radio.RUN_IN_TIME)
	var old_cue := str(call.cue_id)
	radio.set_volume(0.0, "A")
	radio.tick(Radio.CUE_GRACE)
	_check(call.phase == Radio.Phase.RUN_IN and is_equal_approx(float(call.timer), Radio.RUN_IN_TIME), "muted/offline cue cannot hold an aircraft beyond the8s delivery cap")
	_utterance += 1
	var late := radio.begin_transmission("late-%d" % _utterance)
	radio.finish_transmission(late)
	radio.tick(Radio.RUN_IN_TIME + 0.01)
	_check(call.phase == Radio.Phase.INBOUND and int(call.go_arounds) == 1 and _impacts == 0, "an uncleared pass goes around at its deadline despite pending recognition")
	var result := radio.submit_instruction(late, {"action": "clear", "recipient": "", "grid": null, "heading": null,
		"needs_clarification": false, "clarification": "", "transcript": "Cleared hot."})
	_check(not bool(result.accepted) and not bool(call.cleared), "late recognition cannot backdate clearance into an expired pass")
	radio.tick(Radio.GO_AROUND_TIME)
	_check(call.phase == Radio.Phase.APPROACH and int(call.pass) == 2, "the go-around has a new pass identity")
	radio.speech_delivered(old_cue)
	_check(call.phase == Radio.Phase.APPROACH, "a delayed old pilot cue cannot start the new pass")
	radio.tick(Radio.CUE_GRACE)
	radio.tick(Radio.RUN_IN_TIME + 0.01)
	_check(not radio.has_active_calls() and _impacts == 0, "two unanswered passes retire the aircraft without indefinite busy state")


func _test_readback_timeout() -> void:
	var radio := _start()
	radio.set_volume(0.0, "A")
	TestSession.instruct(radio, "order", "700-700", 25)
	radio.tick(Radio.SEND_TIME + 0.01)
	var call := radio.current_conversation("A")
	_check(call.pending.heard_grid == "", "an inaudible receiver does not deliver a hidden readback")
	radio.tick(Radio.READBACK_TIMEOUT + 0.01)
	_check(not radio.has_active_calls() and Game.flights_left.has("dive_bomber"), "unanswered readback expires without consuming an undispatched sortie")
	radio.set_volume(0.75, "A")
	_check(bool(TestSession.instruct(radio, "order", "700-700", 25).accepted), "the expired channel immediately accepts another real order")


func _test_large_tick_and_message_expiry() -> void:
	var radio := _start()
	TestSession.instruct(radio, "order", "700-700", 25)
	radio.tick(Radio.SEND_TIME + 0.01)
	var readback: Dictionary = _messages.back().duplicate(true)
	_check(radio.is_message_current(readback), "a current readback is eligible for voice playback")
	TestSession.instruct(radio, "confirm")
	_check(not radio.is_message_current(readback), "late synthesis cannot play an obsolete readback after dispatch")
	var call := radio.current_conversation("A")
	# A stalled frame crossing the entire first pass must not create a fresh38s
	# allowance at its end; the cue deadline is anchored to scheduled approach.
	radio.tick(float(call.timer) + Radio.CUE_GRACE + 1.0)
	_check(call.phase == Radio.Phase.INBOUND and int(call.go_arounds) == 1 and _impacts == 0, "large frame advances cannot extend an expired approach allowance")
	TestSession.instruct(radio, "abort")
	var final_ack: Dictionary = _messages.back().duplicate(true)
	_check(bool(final_ack.terminal) and radio.is_message_current(final_ack), "final abort acknowledgement remains audible after its call retires")
	radio.tick(15.1)
	_check(not radio.is_message_current(final_ack), "even terminal acknowledgements have a finite playback deadline")


func _test_abandon_and_restart() -> void:
	var radio := _start()
	_begin_two_calls(radio)
	_utterance += 1
	var context := radio.begin_transmission("abandon-%d" % _utterance)
	radio.finish_transmission(context)
	Game.leave_assignment()
	_check(not radio.has_active_calls() and (_valley.get("_planes") as Dictionary).is_empty() and Sound.active_flights().is_empty(), "abandonment cancels every domain/model/audio lifecycle")
	_check(not bool(radio.submit_instruction(context, {"action": "abort", "transcript": "Abort."}).accepted), "a completion from the abandoned recording cannot affect the next session")
	_check(not Game.campaign.completed("post09", "first_light"), "leaving never awards campaign progress")
	radio = _start()
	_begin_two_calls(radio)
	TestSession.start(1)
	_check(not radio.has_active_calls() and radio.drafts.is_empty() and (_valley.get("_planes") as Dictionary).is_empty(), "restart replaces calls, speech drafts and authored aircraft together")


func _test_completion_gates() -> void:
	var radio := _start()
	TestSession.instruct(radio, "order", "700-700", 25)
	for target: Dictionary in Game.targets: target.alive = false
	Game.tick(Game.END_DELAY + 1.0)
	_check(Game.running and radio.has_active_calls(), "objective completion waits for outstanding aircraft work")
	TestSession.instruct(radio, "abort")
	Game.tick(0.1)
	_check(not bool(TestSession.instruct(radio, "order", "700-700", 25).accepted), "completed objectives cannot be reopened with a fresh order")
	Game.tick(Game.END_DELAY + 0.1)
	_check(not Game.running and not radio.has_active_calls(), "report follows once the final call has resolved")
	radio = _start()
	TestSession.instruct(radio, "order", "700-700", 25)
	Game.time_left = 0.0
	Game.tick(0.1)
	Game.tick(1.1)
	_check(not Game.running and not radio.has_active_calls(), "forced assignment expiry cancels remaining conversations")
