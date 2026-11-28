extends Node
## User procedure and independent-radio regression checks.
## godot --headless --path . res://tests/procedure_test.tscn

var _failures: PackedStringArray = []


func _ready() -> void:
	_test_independent_notes()
	_test_print_carry_attach()
	_test_set_memory_and_power()
	_test_contact_gates()
	_test_supported_air_nets()
	_test_contact_loss_preserves_flight()
	await Sound.shutdown()
	if _failures.is_empty():
		print("PROCEDURE TEST PASSED")
		get_tree().quit(0)
	else:
		for failure in _failures:
			printerr("FAILED: " + failure)
		print("PROCEDURE TEST FAILED (%d)" % _failures.size())
		get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _start(index: int = 0) -> void:
	Game.start_mission(index)
	Game.paused = true  # Drive the clocks explicitly; this test never renders.


func _prepare_card(set_id: String = "", frequency: float = -1.0, mode: String = "") -> void:
	if set_id == "":
		set_id = str(Game.mission.radio_set)
	if frequency < 0.0:
		frequency = float(Game.mission.frequency)
	Game.note_bearing(26.5)
	Game.note_range(1140.0)
	Game.note_frequency(frequency, set_id, mode)
	Game.set_card_grid("251-152")
	_check(Game.print_strike_card(), "complete notes and a plotted grid can be printed")
	_check(Game.take_printed_card(), "printed AIR card can be taken from the orders printer")
	_check(Game.insert_strike_card(), "carried AIR card can be clipped to the radio")
	Game.cycle_flight()


func _warm_air_set() -> void:
	var radio: Radio = Game.radio
	radio.select_set(radio.target_set)
	radio.set_mode(radio.target_mode)
	radio.freq = radio.target_freq
	if not radio.generator_on:
		radio.toggle_generator()
	Game.tick(Radio.WARM_TIME + 0.25)


func _test_independent_notes() -> void:
	_start()
	_check(not Game.print_strike_card(), "empty notes cannot print an AIR card")
	Game.note_range(1140.0)
	_check(Game.notepad.has("range") and not Game.notepad.has("bearing"), "scope range does not invent a compass bearing")
	Game.note_frequency(124.35, "VHF")
	_check(Game.notepad.has("range") and not Game.notepad.has("bearing"), "noting frequency preserves an independently recorded range")
	_check(not Game.print_strike_card(), "a missing bearing still prevents printing")
	Game.note_bearing(386.5)
	_check(is_equal_approx(float(Game.notepad.bearing), 26.5), "handwritten compass bearing wraps to a full circle")
	Game.set_field_notes("Trucks east of red barn. Friendly panels at bridge.")
	_check(Game.field_notes_text.contains("red barn") and Game.notepad.has("frequency"), "handwriting and measurements coexist")
	_check(not Game.print_strike_card(), "measured notes still need a plotted grid")
	Game.set_card_grid("251-152")
	_check(Game.print_card_problem() == "", "complete handboard and plot satisfy print prerequisites")
	Game.set_notepad(30.0, 1200.0)
	_check(Game.notepad.has("frequency") and str(Game.notepad.radio_set) == "VHF", "legacy bearing/range update preserves independently recorded radio notes")


func _test_print_carry_attach() -> void:
	_start()
	_check(not Game.take_printed_card() and not Game.insert_strike_card(), "a card cannot be taken or attached before printing")
	Game.note_bearing(26.5)
	Game.note_range(1140.0)
	Game.note_frequency(124.35, "VHF", "AM")
	Game.set_card_grid("251-152")
	var original_tuning := Game.radio.freq
	_check(Game.print_strike_card(), "valid AIR card prints")
	_check(not Game.card_carried and not Game.card_inserted, "printing does not teleport the card to the hand or radio")
	var serial := int(Game.printed_card.serial)
	_check(str(Game.printed_card.grid) == "251-152" and is_equal_approx(float(Game.printed_card.frequency), 124.35), "paper snapshots the manual grid and frequency")
	_check(Game.take_printed_card() and Game.card_carried and not Game.card_inserted, "taking the card changes only the carry stage")
	_check(not Game.take_printed_card(), "the same printed card cannot be picked up twice")
	_check(Game.insert_strike_card() and Game.card_inserted and not Game.card_carried, "insertion moves the carried card onto the radio")
	_check(is_equal_approx(Game.radio.freq, original_tuning), "attaching paper never automatically tunes the radio")
	_check(int(Game.printed_card.serial) == serial and str(Game.card.grid) == "251-152", "attachment retains the snapshot serial and its grid")
	Game.note_range(1150.0)
	_check(Game.printed_card.is_empty() and not Game.card_carried and not Game.card_inserted, "measurement changes invalidate stale paper and attachment")
	_check(not Game.insert_strike_card(), "a stale AIR card cannot be silently reattached")
	_check(Game.print_strike_card() and int(Game.printed_card.serial) > serial, "reprinting creates a fresh paper serial")
	Game.set_field_notes("New caution written after printing")
	_check(not Game.has_current_printed_card(), "changing handwritten notes also invalidates old paper")


func _test_set_memory_and_power() -> void:
	_start()
	var radio: Radio = Game.radio
	_check(radio.sets.size() == 5, "VHF, UHF, FM1, FM2 and HF are separate sets")
	radio.select_set("FM1")
	radio.freq = 47.3
	radio.set_volume(0.25)
	radio.toggle_squelch()
	radio.toggle_set_power()
	radio.select_set("HF")
	radio.freq = 8.127
	_check(radio.set_mode("LSB"), "HF accepts lower sideband")
	radio.set_volume(0.60)
	radio.toggle_generator()
	Game.tick(4.0)
	var hf_warmth := radio.warm
	radio.select_set("VHF")
	radio.freq = 132.8
	_check(not radio.set_mode("FM") and str(radio.sets.VHF.mode) == "AM", "VHF AM rejects an unsupported modulation")
	radio.select_set("HF")
	_check(is_equal_approx(radio.freq, 8.127) and str(radio.sets.HF.mode) == "LSB", "switching sets retains HF frequency and mode")
	_check(is_equal_approx(radio.warm, hf_warmth) and is_equal_approx(radio.volume, 0.60), "switching retains independent warmth and volume")
	radio.select_set("FM1")
	_check(is_equal_approx(radio.freq, 47.3) and not bool(radio.sets.FM1.squelch), "FM1 retains its tuning and squelch independently")
	_check(not bool(radio.sets.FM1.power) and is_zero_approx(radio.warm), "powered-off FM1 did not warm while HF was selected")
	radio.toggle_set_power()
	Game.tick(4.0)
	_check(radio.warm > 0.0 and radio.warm < 1.0, "switching one set on starts its own warm-up")
	radio.select_set("FM2")
	_check(is_equal_approx(radio.freq, 50.0) and bool(radio.sets.FM2.squelch), "FM2 was not changed by operating FM1")
	radio.select_set("HF")
	radio.freq = 1.0
	_check(is_equal_approx(radio.freq, 2.0), "HF tuning respects its lower band limit")
	radio.freq = 99.0
	_check(radio.freq <= 29.9999, "HF tuning respects its upper band limit")
	radio.select_set("VHF")
	radio.freq = 200.0
	_check(is_equal_approx(radio.freq, 151.975), "VHF cannot tune into the UHF band")


func _test_contact_gates() -> void:
	_start()
	_prepare_card()
	var radio: Radio = Game.radio
	radio.freq = radio.target_freq
	_check(radio.transmit_problem().contains("Generator"), "master generator is required for transmission")
	radio.toggle_generator()
	_check(radio.transmit_problem().contains("warming"), "cold valves block contact")
	Game.tick(Radio.WARM_TIME + 0.25)
	radio.set_volume(0.0)
	_check(radio.transmit_problem().contains("volume"), "a silent receiver cannot be used for the readback procedure")
	radio.set_volume(0.75)
	radio.toggle_set_power()
	_check(radio.transmit_problem().contains("powered off"), "selected set power matters independently of the generator")
	radio.toggle_set_power()
	Game.tick(Radio.WARM_TIME + 0.25)
	radio.select_set("UHF")
	radio.freq = 251.5
	_check(radio.signal_strength() > 0.9 and radio.transmit_problem().contains("Select"), "a different live net is not the mission AIR net")
	radio.select_set("VHF")
	radio.freq = radio.target_freq + 0.025
	_check(radio.transmit_problem().contains("Tune"), "an adjacent channel is not accepted as exact AIR contact")
	radio.freq = 114.0
	_check(radio.transmit_problem().contains("receive-only"), "VHF navigation channels cannot transmit")
	radio.freq = radio.target_freq
	_check(radio.transmit_problem() == "", "correct attached card, power, warm-up, set, mode and channel permit the call")
	_start()
	_prepare_card("UHF", 251.5, "AM")
	_warm_air_set()
	_check(radio.transmit_problem().contains("printed orders"), "a valid but incorrect printed net cannot replace the ordered AIR net")
	_start()
	_prepare_card("VHF", 124.375, "AM")
	_warm_air_set()
	_check(radio.transmit_problem().contains("printed orders"), "incorrect handwritten AIR frequency remains an error even when the receiver is correctly tuned")


func _test_supported_air_nets() -> void:
	var cases := [
		["VHF", 124.35, "AM"], ["UHF", 251.5, "AM"],
		["FM1", 47.3, "FM"], ["FM2", 52.8, "FM"], ["HF", 5.012, "USB"],
	]
	for test_case: Array in cases:
		_start()
		var radio: Radio = Game.radio
		# Exercise the public mission-configuration API without adding forced HF missions.
		radio.reset(float(test_case[1]), str(test_case[0]), str(test_case[2]), 47.3, 0.0005 if test_case[0] == "HF" else 0.0125)
		_prepare_card(str(test_case[0]), float(test_case[1]), str(test_case[2]))
		_warm_air_set()
		_check(radio.transmit_problem() == "", "%s can carry an appropriately configured AIR net" % str(test_case[0]))
		if test_case[0] == "HF":
			radio.set_mode("LSB")
			_check(radio.transmit_problem().contains("USB"), "HF sideband selection affects actual contact")
			radio.set_mode("USB")
			_check(radio.transmit_problem() == "", "restoring the required HF mode restores contact")
	_start(1)
	_prepare_card()
	_warm_air_set()
	_check(Game.radio.active_set == "UHF" and is_equal_approx(Game.radio.target_freq, 251.5), "mission two uses its configured UHF AIR net")
	_check(Game.radio.transmit_problem() == "", "mission two's printed UHF card can be used after manual tuning")


func _test_contact_loss_preserves_flight() -> void:
	_start()
	_prepare_card()
	_warm_air_set()
	var radio: Radio = Game.radio
	Game.rng.seed = 1
	_check(radio.transmit_card(), "valid prepared procedure starts a real call")
	var sent := radio.pending.duplicate(true)
	radio.select_set("FM1")
	radio.freq = float(Game.mission.ground_frequency)
	Game.tick(Radio.SEND_TIME + 0.1)
	_check(radio.phase == Radio.Phase.READBACK and str(radio.pending.heard_grid) == "", "off-net pilot readback waits until it can be received")
	radio.confirm_readback()
	_check(radio.phase == Radio.Phase.READBACK and Game.flights_left.has(sent.flight), "off-net confirmation neither dispatches nor consumes the flight")
	Game.note_bearing(40.0)
	Game.set_card_grid("235-149")
	_check(not Game.card_inserted and Game.printed_card.is_empty(), "changed handboard and plot invalidate the old attachment")
	_check(str(radio.pending.grid) == str(sent.grid) and int(radio.pending.heading) == int(sent.heading) and is_equal_approx(float(radio.pending.frequency), float(sent.frequency)), "editing the draft does not rewrite already-transmitted instructions")
	radio.select_set("VHF")
	Game.tick(0.1)
	_check(str(radio.pending.heard_grid) != "", "returning to the retained AIR channel recovers the waiting readback")
	radio.pending.heard_grid = radio.pending.grid  # This test confirms a deliberately checked readback.
	radio.confirm_readback()
	_check(radio.phase == Radio.Phase.INBOUND and not Game.flights_left.has(sent.flight), "confirmed call dispatches exactly that pending flight")
	radio.toggle_generator()
	var previous_timer := radio.timer
	Game.tick(1.0)
	_check(radio.phase == Radio.Phase.INBOUND and radio.timer < previous_timer and not radio.pending.is_empty(), "generator loss does not delete or freeze an aircraft already inbound")
	radio.toggle_generator()
	Game.tick(Radio.WARM_TIME + 0.25)
	radio.select_set("FM2")
	var guard := 0
	while radio.phase == Radio.Phase.INBOUND and guard < 200:
		Game.tick(0.5)
		guard += 1
	_check(radio.phase == Radio.Phase.RUN_IN, "inbound aircraft reaches its run-in even while another set is selected")
	radio.clear_hot()
	_check(not radio.cleared and not radio.pending.is_empty(), "off-net clearance is refused without erasing pending instructions")
	radio.select_set("VHF")
	radio.clear_hot()
	_check(radio.cleared, "restored AIR contact permits clearance during the window")
	radio.select_set("HF")
	Game.tick(radio.timer + 0.1)
	_check(radio.phase == Radio.Phase.IDLE and Game.last_impacts.size() == 1, "previously cleared aircraft delivers its strike after the operator changes nets")
	_start(2)
	_check(Game.notepad.is_empty() and Game.field_notes_text == "" and Game.printed_card.is_empty(), "new missions clear manual notes and printed paper")
	_check(not Game.card_carried and not Game.card_inserted and radio.pending.is_empty(), "new missions clear carry, attachment and pending call state")
