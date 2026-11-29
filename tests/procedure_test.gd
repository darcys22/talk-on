extends Node
## Recorded information, two receiver paths and explicit spoken command semantics.

var _failures: PackedStringArray = []
var _utterance := 0


func _ready() -> void:
	Game.set_process(false)
	_test_reference_independence()
	_test_memories_and_receivers()
	_test_programming_limits()
	_test_partial_spoken_order()
	_test_corrections_and_readback()
	_test_explicit_authorizations()
	_test_recording_context()
	_test_randomized_air_nets()
	await Sound.shutdown()
	if _failures.is_empty():
		print("PROCEDURE TEST PASSED")
		get_tree().quit(0)
	else:
		for failure in _failures: printerr("FAILED: " + failure)
		print("PROCEDURE TEST FAILED (%d)" % _failures.size())
		get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition: _failures.append(message)


func _start() -> Radio:
	TestSession.start()
	Game.mission.tutorial = false
	Game.paused = true
	TestSession.program_air(Game.radio, "A", 0, "R1")
	TestSession.program_air(Game.radio, "B", 1, "R2")
	Game.radio.select_tx("A")
	return Game.radio


func _capture(radio: Radio) -> Dictionary:
	_utterance += 1
	var context := radio.begin_transmission("procedure-%d" % _utterance)
	_check(not context.is_empty(), "a ready receiver can start a real PTT transaction")
	if not context.is_empty(): _check(radio.finish_transmission(context), "release completes the issued PTT transaction")
	return context


func _say(radio: Radio, action: String, transcript: String, extra: Dictionary = {}) -> Dictionary:
	var parsed := {"action": action, "recipient": "", "grid": null, "heading": null,
		"needs_clarification": false, "clarification": "", "transcript": transcript}
	parsed.merge(extra, true)
	return radio.submit_instruction(_capture(radio), parsed)


func _test_reference_independence() -> void:
	var radio := _start()
	_check(not Game.print_reference_card(), "blank paper cannot print a completed field reference")
	Game.note_range(1140.0)
	_check(not Game.notepad.has("bearing"), "range recording never invents a bearing")
	Game.note_bearing(386.5)
	Game.note_frequency(124.35, "VHF")
	_check(is_equal_approx(float(Game.notepad.bearing), 26.5), "compass notes wrap through north")
	Game.note_plot(Vector2.ZERO, Vector2(510, 1020))
	Game.set_field_notes("Friendly panels by the bridge.")
	_check(Game.print_reference_card() and Game.take_data_card() and Game.attach_data_card("radio"), "a recorded field reference can be printed, carried and attached")
	var snapshot := Game.printed_card.duplicate(true)
	Game.note_range(800.0)
	_check(Game.printed_card == snapshot and Game.card_inserted, "new observations do not alter an old physical card")
	_check(radio.drafts.is_empty(), "notes and optional attached cards never fill a spoken target draft")
	var result := TestSession.instruct(radio, "order", "001-002", 127)
	var call := radio.current_conversation("A")
	_check(bool(result.accepted) and str(call.pending.grid) == "001-002" and int(call.pending.heading) == 127, "speech supplies precise grid/heading independently of the reference")
	_check(str(call.pending.grid) != str(snapshot.grid), "the game never corrects a spoken target from the card")
	var recorded_id := int(Game.recorded_entries.back().id)
	_check(Game.remove_recorded_entry(recorded_id) and Game.field_notes_text.contains("Friendly"), "erasing an observation preserves handwritten reminders")
	_check(str(call.pending.grid) == "001-002" and Game.printed_card == snapshot, "erasing a note cannot rewrite a sent order or printed card")


func _test_memories_and_receivers() -> void:
	var radio := _start()
	_check(radio.presets.size() == 5 and radio.receivers.size() == 2, "five stored channels feed exactly two receive paths")
	for saved: Dictionary in radio.presets.values():
		_check(not saved.has("volume") and not saved.has("squelch") and not saved.has("warm") and not saved.has("power"), "channel memory stores tuning instead of receiver runtime state")
	var assigned := radio.receivers.duplicate(true)
	radio.select_memory("R4")
	radio.set_frequency(47.3)
	radio.set_volume(0.25, "A")
	radio.toggle_squelch("A")
	_check(radio.tx_slot == "A" and radio.receivers.A.preset == assigned.A.preset and radio.receivers.B.preset == assigned.B.preset, "editing a memory does not select TX or reassign A/B")
	_check(is_equal_approx(float(radio.receivers.A.volume), 0.25) and not bool(radio.receivers.A.squelch) and is_equal_approx(float(radio.receivers.B.volume), 0.75) and bool(radio.receivers.B.squelch), "front volume/squelch belong to each receiver independently")
	radio.assign_receiver("B", "R4")
	_check(radio.receivers.B.preset == "R4" and radio.tx_slot == "A" and radio.program_memory == "R4", "assigning B preserves A transmit selection and programming selection")
	radio.switch_tx()
	_check(radio.tx_slot == "B" and radio.program_memory == "R4", "A/B transmit switch does not alter the programming selector")
	radio.toggle_generator()
	_check(not radio.is_ready("A") and not radio.is_ready("B") and is_zero_approx(radio.warm), "one main power action turns off both receive paths")
	radio.toggle_generator()
	radio.tick(Radio.WARM_TIME / 2.0)
	_check(radio.warm > 0.0 and radio.warm < 1.0 and not radio.is_ready("B"), "the station has one physical warm-up clock")
	radio.tick(Radio.WARM_TIME / 2.0)
	_check(radio.is_ready("A") and radio.is_ready("B"), "both receivers become ready after station warm-up")


func _test_programming_limits() -> void:
	var radio := _start()
	var original: Dictionary = radio.presets.R1.duplicate(true)
	radio.select_memory("R2")
	radio.set_type("HF")
	radio.set_mode("LSB")
	radio.set_frequency(8.127)
	_check(radio.presets.R1 == original and radio.presets.R2.type == "HF" and radio.presets.R2.mode == "LSB", "programming one memory retains another memory's type/channel")
	radio.set_frequency(1.0)
	_check(is_equal_approx(float(radio.presets.R2.frequency), 2.0), "HF respects its lower band limit")
	radio.set_frequency(99.0)
	_check(float(radio.presets.R2.frequency) <= 29.9999, "HF respects its upper band limit")
	radio.set_type("VHF")
	_check(not radio.set_mode("FM") and radio.presets.R2.mode == "AM", "a VHF preset rejects an incompatible modulation")
	radio.set_frequency(108.0)
	_check(radio.transmission_problem("B").contains("receive-only"), "VHF receive-only tuning cannot transmit")
	_check(not radio.select_memory("R6") and not radio.set_type("INVALID") and not radio.assign_receiver("C", "R1"), "invalid memory/type/receiver changes are rejected")
	_check(not radio.set_frequency(INF), "nonfinite tuning cannot corrupt a memory")


func _test_partial_spoken_order() -> void:
	var radio := _start()
	var first := TestSession.instruct(radio, "order", "083-267", null)
	_check(bool(first.accepted) and first.code == "incomplete" and not radio.has_active_calls(), "a spoken grid stays with this aircraft while it requests the missing heading")
	_check(radio.drafts.has("dive_bomber") and not radio.drafts["dive_bomber"].has("heading"), "no observation or hidden mission truth fills missing speech")
	var bad := TestSession.instruct(radio, "order", "83-267", null)
	_check(not bool(bad.accepted) and bad.code == "grid", "malformed leading-zero grids require clarification")
	var wrong := TestSession.instruct(radio, "order", null, 42, "A", "Magpie")
	_check(not bool(wrong.accepted) and not radio.has_active_calls(), "an explicit other-aircraft callsign cannot redirect the tuned channel")
	var complete := TestSession.instruct(radio, "order", null, 42)
	var call := radio.current_conversation("A")
	_check(bool(complete.accepted) and call.pending.grid == "083-267" and int(call.pending.heading) == 42, "a later heading completes the correct per-aircraft draft")
	_check(radio.drafts.is_empty(), "a completed call packet replaces its partial draft instead of leaving a second target authority")
	_check(not bool(TestSession.instruct(radio, "order", "200-200", 90).accepted), "another complete order cannot silently replace an active call")


func _test_corrections_and_readback() -> void:
	var radio := _start()
	TestSession.instruct(radio, "order", "251-152", 127)
	var call := radio.current_conversation("A")
	var corrected := TestSession.instruct(radio, "correct", "235-149", null)
	_check(bool(corrected.accepted) and call.pending.grid == "235-149" and int(call.pending.heading) == 127, "an explicit correction replaces only the spoken field before dispatch")
	radio.tick(Radio.SEND_TIME + 0.01)
	_check(call.phase == Radio.Phase.READBACK and call.pending.heard_grid != "", "a monitored receiver delivers a pilot readback")
	var original_readback := str(call.pending.heard_grid)
	var before := float(call.readback_wait)
	TestSession.instruct(radio, "repeat")
	_check(call.pending.heard_grid == original_readback and is_equal_approx(float(call.readback_wait), before), "repeat preserves the actual readback and never resets its deadline")
	TestSession.instruct(radio, "confirm")
	_check(call.phase == Radio.Phase.INBOUND and not bool(call.cleared), "explicit acknowledgement dispatches exactly one flight without clearing weapons")
	_check(not Game.flights_left.has("dive_bomber"), "dispatch consumes the operational sortie once")
	_check(not bool(TestSession.instruct(radio, "correct", "300-300", null).accepted), "changing an already dispatched order requires abort instead of overwriting its aim")


func _test_explicit_authorizations() -> void:
	var radio := _start()
	TestSession.instruct(radio, "order", "700-700", 25)
	radio.tick(Radio.SEND_TIME + 0.01)
	TestSession.instruct(radio, "confirm")
	var call := radio.current_conversation("A")
	radio.tick(float(call.timer) - Radio.RUN_IN_TIME)
	_check(call.phase == Radio.Phase.APPROACH, "approach cue has a bounded delivery allowance")
	radio.speech_delivered(str(call.cue_id))
	_check(call.phase == Radio.Phase.RUN_IN and is_equal_approx(float(call.timer), Radio.RUN_IN_TIME), "delivered cue opens the full voice clearance window")
	for phrase: String in ["Do not clear hot.", "If I said cleared hot.", "Pilot said cleared hot.", "Are you cleared hot?"]:
		_check(not bool(_say(radio, "clear", phrase).accepted) and not bool(call.cleared), "negated, conditional, reported or queried clearance never fires: " + phrase)
	_check(bool(TestSession.instruct(radio, "clear").accepted) and bool(call.cleared), "explicit clearance authorizes only the current approach")
	_check(not bool(_say(radio, "abort", "Do not abort.").accepted) and radio.has_active_calls(), "negated abort does not cancel the aircraft")
	_check(bool(_say(radio, "abort", "Anvil, do not fire.").accepted) and not radio.has_active_calls(), "an explicit do-not-fire instruction aborts immediately rather than being confused with a negated abort")


func _test_recording_context() -> void:
	var radio := _start()
	var context := _capture(radio)
	radio.switch_tx()
	var parsed := {"action": "order", "recipient": "Anvil", "grid": "001-002", "heading": 127,
		"needs_clarification": false, "clarification": "", "transcript": "Anvil, grid zero zero one, zero zero two, heading one two seven."}
	var result := radio.submit_instruction(context, parsed)
	_check(bool(result.accepted) and radio.conversations.has("dive_bomber") and not radio.conversations.has("fighter"), "switching A/B during recognition cannot redirect the captured transmission")
	_check(not bool(radio.submit_instruction(context, parsed).accepted) and radio.conversations.size() == 1, "a repeated network completion cannot execute the order twice")
	var cancel_context := _capture(radio)
	radio.cancel_pending_transmissions()
	_check(not bool(radio.submit_instruction(cancel_context, parsed).accepted) and radio.conversations.size() == 1, "pause/focus cancellation invalidates released pending work while preserving active aircraft")
	radio.select_tx("A")
	_utterance += 1
	var held := radio.begin_transmission("held-%d" % _utterance)
	_check(not radio.switch_tx() and not radio.assign_receiver("A", "R3") and not radio.set_frequency(140.0, "R1"), "a held transmission locks its route and tuning until release")
	radio.cancel_transmission(held)
	_check(not radio.is_transmitting() and radio.switch_tx(), "cancelling capture releases the physical transmit route")
	var stale := _capture(radio)
	Game.leave_assignment()
	_check(not bool(radio.submit_instruction(stale, parsed).accepted) and not radio.has_active_calls(), "leaving a session invalidates every previous recording and call")


func _test_randomized_air_nets() -> void:
	var configs: Array = [{"flight": "dive_bomber"}, {"flight": "fighter"}, {"flight": "rocket"}, {"flight": "fighter"}]
	var original := configs.duplicate(true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 742
	var first := Radio.randomized_air_nets(configs, rng)
	rng.seed = 742
	_check(first == Radio.randomized_air_nets(configs, rng) and configs == original, "seeded AIR channel generation is reproducible without changing templates")
	_check(first[1].frequency == first[3].frequency and first[0].frequency != first[1].frequency and first[1].frequency != first[2].frequency, "repeat sorties share their aircraft's net while distinct flights receive distinct frequencies")
	for net: Dictionary in first:
		_check(net.set_id == "VHF" and net.mode == "AM" and float(net.frequency) >= 116 and float(net.frequency) <= 151.975 and is_equal_approx(snappedf(float(net.frequency), 0.025), float(net.frequency)), "AIR channels are valid 25kHz VHF AM transmit channels")
