extends Node
## User procedure and independent-radio regression checks.
## godot --headless --path . res://tests/procedure_test.tscn

var _failures: PackedStringArray = []


func _ready() -> void:
	_test_independent_notes()
	_test_recorded_entries()
	_test_rangefinder_bearing_snapshot()
	_test_print_carry_attach()
	_test_precise_attack_heading()
	_test_optional_reference_at_radio()
	_test_set_memory_and_power()
	_test_programmable_types()
	_test_randomized_air_nets()
	_test_equivalent_pending_memory()
	_test_contact_gates()
	_test_supported_air_nets()
	_test_frequency_selects_flight()
	_test_readback_and_release_are_separate()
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
	TestSession.start(index)
	Game.mission.tutorial = false # Exercise finite operational radio rules here.
	Game.paused = true  # Drive the clocks explicitly; this test never renders.


func _prepare_card(set_id: String = "", frequency: float = -1.0, mode: String = "") -> void:
	if set_id == "":
		set_id = str(Game.mission.radio_set)
	if frequency < 0.0:
		frequency = float(Game.mission.frequency)
	Game.note_bearing(26.5)
	Game.note_range(1140.0)
	Game.note_frequency(frequency, set_id, mode)
	Game.set_target_grid("251-152")
	_check(Game.print_reference_card(), "complete notes and a plotted grid can be printed")
	_check(Game.take_data_card(), "printed data card can be taken from the card table")
	_check(Game.attach_data_card("radio"), "carried AIR card can be clipped to the radio")


func _warm_air_set() -> void:
	var radio: Radio = Game.radio
	radio.select_radio("R1")
	radio.set_type(str(radio.air_nets[0].set_id))
	radio.set_mode(str(radio.air_nets[0].mode))
	radio.freq = float(radio.air_nets[0].frequency)
	if not radio.generator_on:
		radio.toggle_generator()
	Game.tick(Radio.WARM_TIME + 0.25)


func _test_independent_notes() -> void:
	_start()
	_check(not Game.print_reference_card(), "empty notes cannot print an AIR card")
	Game.note_range(1140.0)
	_check(Game.notepad.has("range") and not Game.notepad.has("bearing"), "scope range does not invent a compass bearing")
	Game.note_frequency(124.35, "VHF")
	_check(Game.notepad.has("range") and not Game.notepad.has("bearing"), "noting frequency preserves an independently recorded range")
	_check(not Game.print_reference_card(), "a missing bearing still prevents printing")
	Game.note_bearing(386.5)
	_check(is_equal_approx(float(Game.notepad.bearing), 26.5), "handwritten compass bearing wraps to a full circle")
	Game.set_field_notes("Trucks east of red barn. Friendly panels at bridge.")
	_check(Game.field_notes_text.contains("red barn") and Game.notepad.has("frequency"), "handwriting and measurements coexist")
	_check(not Game.print_reference_card(), "measured notes still need a plotted grid")
	Game.set_target_grid("251-152")
	_check(Game.print_card_problem() == "", "complete handboard and plot satisfy print prerequisites")
	Game.note_bearing(30.0)
	Game.note_range(1200.0)
	_check(Game.notepad.has("frequency") and str(Game.notepad.radio_set) == "VHF", "recording new bearing/range preserves independently recorded radio notes")


func _test_recorded_entries() -> void:
	_start()
	Game.note_range(1000.0)
	Game.note_range(1200.0)
	var second_range_id := int(Game.recorded_entries.back().id)
	Game.note_bearing(25.0)
	Game.note_frequency(124.35, "VHF", "AM")
	Game.note_reading("wind_direction", 600.0, "WIND FROM", "deg")
	Game.note_reading("wind_speed", 5.0, "WIND SPEED", "m/s")
	Game.set_field_notes("Keep this handwritten reminder.")
	_check(Game.recorded_entries.size() == 6, "separate observations remain as individual handboard entries")
	_check(Game.remove_recorded_entry(second_range_id) and is_equal_approx(float(Game.notepad.range), 1000.0), "removing one range observation restores the earlier retained reading")
	_check(not Game.remove_recorded_entry(second_range_id), "an already removed observation is not removed twice")
	_check(Game.notepad.has("frequency") and Game.notepad.has("bearing"), "removing one observation preserves unrelated measurements")
	_check(is_equal_approx(float(Game.notepad.wind_direction), 240.0), "generic compass-like wind direction wraps consistently")
	Game.clear_note("bearing")
	_check(not Game.notepad.has("bearing") and Game.notepad.has("range"), "clearing bearing does not clear range")
	Game.clear_note("frequency")
	_check(not Game.notepad.has("frequency") and not Game.notepad.has("radio_set") and not Game.notepad.has("mode"), "clearing a frequency removes its associated set and mode")
	_check(Game.notepad.has("wind_direction") and Game.notepad.has("wind_speed"), "clearing a radio reading preserves generic wind observations")
	Game.clear_note("wind_direction")
	_check(not Game.notepad.has("wind_direction") and is_equal_approx(float(Game.notepad.wind_speed), 5.0), "generic readings clear independently")
	_check(Game.field_notes_text.contains("handwritten"), "removing recorded observations preserves freehand text")


func _test_rangefinder_bearing_snapshot() -> void:
	_start()
	var rangefinder := RangingTool.new()
	rangefinder.deployed = true
	rangefinder.yaw = 36.8
	rangefinder.drum = 1140.0
	rangefinder.note_range()
	_check(Game.notepad.has("range") and not Game.notepad.has("bearing"), "rangefinder distance and compass bearing are copied by separate actions")
	rangefinder.note_bearing()
	_check(is_equal_approx(float(Game.notepad.bearing), 36.8), "rangefinder bearing is recorded at one-decimal precision")
	rangefinder.yaw = 37.4
	_check(is_equal_approx(float(Game.notepad.bearing), 36.8), "turning the rangefinder after copying leaves the handwritten reading unchanged")
	rangefinder.yaw = 359.96
	_check(is_zero_approx(rangefinder.bearing()), "rangefinder bearing rounds across north without displaying360 degrees")
	rangefinder.free()


func _test_print_carry_attach() -> void:
	_start()
	_check(not Game.take_data_card() and not Game.attach_data_card("radio"), "a card cannot be taken or attached before printing")
	_check(not Game.note_plot(Vector2.ZERO, Vector2.ZERO), "a zero-length plot is not recorded as a measurement")
	_check(Game.note_plot(Vector2(100, 200), Vector2(400, 600)), "a measured map line records its data")
	_check(is_equal_approx(float(Game.notepad.range), 500.0) and is_equal_approx(float(Game.notepad.bearing), rad_to_deg(atan2(300.0, 400.0))), "map bearing and distance are measured from the chosen start point")
	_check(str(Game.notepad.grid) == "240-110" and str(Game.target_order.grid) == "", "map line records its endpoint on the handboard without filling the radio's grid drums")
	var original_tuning := Game.radio.freq
	_check(Game.print_reference_card(), "a plotting reference card prints without any AIR frequency")
	_check(Game.card_mount == "printer" and not Game.card_carried and not Game.card_inserted, "printing leaves the data card in the printer")
	var serial := int(Game.printed_card.serial)
	var snapshot := Game.printed_card.duplicate(true)
	_check(str(snapshot.grid) == "240-110" and is_zero_approx(float(snapshot.frequency)), "paper snapshots the plot while leaving unrecorded AIR data blank")
	_check(Game.take_data_card() and Game.card_carried and Game.card_mount == "", "taking the card changes only the carry stage")
	_check(not Game.take_data_card(), "the same printed card cannot be picked up twice")
	_check(Game.attach_data_card("map") and Game.card_mount == "map" and not Game.card_carried, "a carried data card can be pinned to the plotting board")
	Game.note_range(800.0)
	Game.set_field_notes("New caution written after printing")
	_check(Game.printed_card_stale and Game.has_data_card(), "new notes mark the old snapshot as earlier data without deleting the reference")
	_check(Game.printed_card == snapshot and Game.card_mount == "map", "pinned reference and its nested entries remain immutable while new notes are taken")
	_check(Game.take_data_card() and Game.card_carried, "a pinned map reference can be picked up again")
	Game.set_target_grid("777-888")
	_check(Game.attach_data_card("radio") and Game.card_inserted and Game.card_mount == "radio", "the same data card can be clipped to the radio")
	_check(str(Game.target_order.grid) == "777-888" and is_equal_approx(Game.radio.freq, original_tuning), "attaching a reference never fills the manual grid or tunes the set")
	_check(int(Game.printed_card.serial) == serial, "moving the data card retains its physical serial")
	_check(Game.take_data_card() and not Game.card_inserted and not Game.attach_data_card("invalid"), "a radio reference can be taken but cannot be attached to an unknown mount")
	_check(Game.attach_data_card("map"), "a reference card can return to the plotting board")
	_check(Game.print_reference_card() and int(Game.printed_card.serial) > serial and Game.card_mount == "printer", "reprinting creates a fresh data card in the output tray")
	_check(Game.reference_cards.size() == 2 and str(Game.get_data_card(serial).mount) == "map" and Game.get_data_card(serial).snapshot == snapshot, "reprinting preserves the earlier mounted physical reference")
	_check(str(Game.printed_card.grid) == "240-110" and str(Game.target_order.grid) == "777-888", "reference printing prefers the recorded map grid over separately entered radio digits")
	var plot_id := int(Game.recorded_entries[0].id)
	Game.remove_recorded_entry(plot_id)
	_check(not Game.notepad.has("grid") and str(Game.target_order.grid) == "777-888", "removing an old map observation preserves a separately entered manual radio grid")


func _test_precise_attack_heading() -> void:
	_start()
	Game.note_plot(Vector2.ZERO, Vector2(510, 1020))
	Game.print_reference_card()
	Game.take_data_card()
	Game.attach_data_card("radio")
	var reference_heading := int(Game.printed_card.heading)
	Game.set_attack_heading(27.0)
	_check(int(Game.target_order.heading) == 27, "attack heading supports one-degree settings between old compass sectors")
	Game.set_attack_heading(387.4)
	_check(int(Game.target_order.heading) == 27, "attack heading wraps and rounds to a whole degree")
	Game.set_attack_heading(-1.0)
	_check(int(Game.target_order.heading) == 359, "negative fine heading wraps through north")
	Game.set_attack_heading(359.7)
	_check(int(Game.target_order.heading) == 0, "rounding through north produces000 rather than360")
	Game.set_attack_heading(INF)
	_check(int(Game.target_order.heading) == 0, "non-finite heading input is ignored")
	Game.set_attack_heading(127.0)
	Game.set_target_grid("251-152")
	_warm_air_set()
	_check(Game.radio.transmit_target(), "fine attack headings transmit without a card-derived heading")
	var call := Game.radio.current_conversation()
	_check(int(call.pending.heading) == 127, "pending instructions preserve a precise manual attack heading")
	Game.set_attack_heading(128.0)
	_check(int(Game.target_order.heading) == 128 and int(call.pending.heading) == 127, "turning the fine wheel after transmission cannot rewrite pending instructions")
	_check(int(Game.printed_card.heading) == reference_heading and Game.card_inserted, "heading wheels never rewrite or remove an optional physical reference")
	_check(Strike.dir_from_bearing(float(call.pending.heading)).distance_to(Vector2(sin(deg_to_rad(127.0)), cos(deg_to_rad(127.0)))) < 0.0001, "strike geometry uses the precise attack angle")


func _test_optional_reference_at_radio() -> void:
	_start()
	var radio: Radio = Game.radio
	_warm_air_set()
	_check(radio.transmit_problem().contains("grid"), "a manual target grid is required even when no reference card exists")
	Game.set_target_grid("garbage")
	_check(radio.transmit_problem().contains("valid target grid"), "malformed manual grids are rejected")
	for invalid_grid in ["abc-def", "+12-152", "251-+12", "1000-001", "251152"]:
		_check(not Game.is_valid_grid(invalid_grid), "manual grid rejects invalid syntax: " + invalid_grid)
	_check(Game.is_valid_grid("001-002"), "manual grids retain their required leading zeros")
	Game.set_target_grid("251-152")
	_check(radio.contact_flight() == "dive_bomber", "a live tuned AIR net selects its flight without a separate selector")
	_check(Game.printed_card.is_empty() and Game.notepad.is_empty() and radio.transmit_problem() == "", "manual radio operation works without printed cards or handboard notes")
	_check(radio.transmit_target() and str(radio.current_conversation().pending.flight) == "dive_bomber" and str(radio.current_conversation().pending.grid) == "251-152", "a card-free call snapshots manual target settings and the actually contacted flight")
	_start()
	Game.note_plot(Vector2.ZERO, Vector2(510, 1020))
	Game.note_frequency(251.5, "UHF", "AM")
	Game.print_reference_card()
	Game.take_data_card()
	Game.attach_data_card("radio")
	var reference_grid := str(Game.printed_card.grid)
	Game.set_target_grid("235-149")
	_warm_air_set()
	_check(radio.transmit_problem() == "", "an optional reference with an incorrect AIR frequency does not gate actual tuned contact")
	_check(radio.transmit_target() and str(radio.current_conversation().pending.grid) == "235-149" and str(radio.current_conversation().pending.grid) != reference_grid, "the transmitted grid comes from the manual operating draft, never from an attached reference")


func _test_set_memory_and_power() -> void:
	_start()
	var radio: Radio = Game.radio
	_check(radio.sets.size() == 5, "R1–R5 are five independent programmable memories")
	radio.select_radio("R4")
	radio.freq = 47.3
	radio.set_volume(0.25)
	radio.toggle_squelch()
	radio.toggle_set_power()
	radio.select_radio("R5")
	radio.freq = 8.127
	_check(radio.set_mode("LSB"), "HF accepts lower sideband")
	radio.set_volume(0.60)
	radio.toggle_generator()
	Game.tick(4.0)
	var hf_warmth := radio.warm
	radio.select_radio("R1")
	radio.freq = 132.8
	_check(not radio.set_mode("FM") and str(radio.sets.R1.mode) == "AM", "VHF AM rejects an unsupported modulation")
	radio.select_radio("R5")
	_check(is_equal_approx(radio.freq, 8.127) and str(radio.sets.R5.mode) == "LSB", "switching sets retains HF frequency and mode")
	_check(is_equal_approx(radio.warm, hf_warmth) and is_equal_approx(radio.volume, 0.60), "switching retains independent warmth and volume")
	radio.select_radio("R4")
	_check(is_equal_approx(radio.freq, 47.3) and not bool(radio.sets.R4.squelch), "R4 retains its FM tuning and squelch independently")
	_check(not bool(radio.sets.R4.power) and is_zero_approx(radio.warm), "powered-off R4 did not warm while R5 was selected")
	radio.toggle_set_power()
	Game.tick(4.0)
	_check(radio.warm > 0.0 and radio.warm < 1.0, "switching one set on starts its own warm-up")
	radio.select_radio("R3")
	_check(is_equal_approx(radio.freq, 251.0) and bool(radio.sets.R3.squelch), "R3 UHF was not changed by operating R4 FM")
	radio.select_radio("R5")
	radio.freq = 1.0
	_check(is_equal_approx(radio.freq, 2.0), "HF tuning respects its lower band limit")
	radio.freq = 99.0
	_check(radio.freq <= 29.9999, "HF tuning respects its upper band limit")
	radio.select_radio("R1")
	radio.freq = 200.0
	_check(is_equal_approx(radio.freq, 151.975), "VHF cannot tune into the UHF band")


func _test_programmable_types() -> void:
	_start()
	var radio: Radio = Game.radio
	_check(str(radio.sets.R1.type) == "VHF" and str(radio.sets.R2.type) == "VHF", "R1 and R2 can both be VHF radios")
	radio.select_radio("R1")
	radio.freq = 124.35
	radio.set_volume(0.35)
	radio.toggle_squelch()
	var first: Dictionary = radio.sets.R1.duplicate(true)
	radio.select_radio("R2")
	radio.set_type("HF")
	radio.set_mode("LSB")
	radio.freq = 8.127
	radio.set_volume(0.6)
	radio.select_radio("R1")
	_check(radio.sets.R1 == first, "programming R2 does not alter R1's channel or controls")
	radio.select_radio("R2")
	_check(radio.active_type() == "HF" and str(radio.sets.R2.mode) == "LSB" and is_equal_approx(radio.freq, 8.127), "selected radio retains its programmed type, mode and frequency")
	radio.set_type("UHF")
	_check(is_equal_approx(radio.freq, 251) and str(radio.sets.R2.mode) == "AM" and is_equal_approx(radio.volume, 0.6), "changing type selects valid channel/mode while retaining receiver volume")
	_check(not radio.select_radio("R6") and not radio.set_type("INVALID") and radio.active_radio == "R2", "invalid memory or type cannot change the radio")


func _test_randomized_air_nets() -> void:
	var configs: Array = [{"flight": "dive_bomber", "frequency": 124.35}, {"flight": "fighter"}, {"flight": "rocket"}, {"flight": "fighter"}]
	var original := configs.duplicate(true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 742
	var first := Radio.randomized_air_nets(configs, rng)
	rng.seed = 742
	_check(first == Radio.randomized_air_nets(configs, rng) and configs == original, "seeded net assignment is reproducible without changing configuration data")
	_check(first[1].frequency == first[3].frequency and first[0].frequency != first[1].frequency and first[1].frequency != first[2].frequency and first[0].frequency != first[2].frequency, "repeat sorties share a channel and distinct aircraft have distinct channels")
	for net: Dictionary in first:
		_check(net.set_id == "VHF" and net.mode == "AM" and float(net.frequency) >= 116 and float(net.frequency) <= 151.975 and is_equal_approx(snappedf(float(net.frequency), 0.025), float(net.frequency)), "random AIR channel is a valid25kHz VHF AM transmit channel")
	rng.seed = 743
	_check(first != Radio.randomized_air_nets(configs, rng), "a fresh seeded assignment can use different channels")
	_start()
	var channels: Array = Game.mission.air_nets.duplicate(true)
	Game.radio.select_radio("R2")
	Game.tick(1)
	_check(Game.mission.air_nets == channels, "radio selection and ticking never rerandomize active orders")


func _test_equivalent_pending_memory() -> void:
	_start()
	_warm_air_set()
	Game.set_target_grid("251-152")
	var radio: Radio = Game.radio
	_check(radio.transmit_target(), "R1 can call its programmed aircraft")
	var call := radio.current_conversation()
	var sent: Dictionary = call.pending.duplicate(true)
	radio.select_radio("R2")
	radio.set_type(str(sent.radio_set))
	radio.set_mode(str(sent.mode))
	radio.freq = float(sent.frequency)
	Game.tick(Radio.SEND_TIME + 0.1)
	_check(str(call.pending.radio_id) == "R1" and str(call.pending.heard_grid) != "", "pending snapshot retains its originating memory while equivalent R2 receives the same net")
	call.pending.heard_grid = call.pending.grid
	radio.confirm_readback()
	_check(call.phase == Radio.Phase.INBOUND and radio.active_radio == "R2", "an equivalently tuned memory can acknowledge the aircraft")


func _test_contact_gates() -> void:
	_start()
	_prepare_card()
	var radio: Radio = Game.radio
	radio.freq = float(radio.air_nets[0].frequency)
	_check(radio.transmit_problem().contains("Station power"), "main station power is required for transmission")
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
	radio.select_radio("R4")
	radio.freq = float(Game.mission.ground_frequency)
	_check(radio.signal_strength() > 0.9 and radio.transmit_problem().contains("type"), "an audible ground net does not select an aircraft")
	radio.select_radio("R1")
	radio.freq = float(radio.air_nets[0].frequency) + (-0.025 if float(radio.air_nets[0].frequency) > 151.95 else 0.025)
	_check(radio.transmit_problem().contains("Tune"), "an adjacent channel is not accepted as exact AIR contact")
	radio.freq = 114.0
	_check(radio.transmit_problem().contains("receive-only"), "VHF navigation channels cannot transmit")
	radio.freq = float(radio.air_nets[0].frequency)
	_check(radio.transmit_problem() == "", "correct attached card, power, warm-up, set, mode and channel permit the call")
	_start()
	_prepare_card("UHF", 251.5, "AM")
	_warm_air_set()
	_check(radio.transmit_problem() == "", "an optional card's different net does not replace or gate actual mission AIR contact")
	_start()
	_prepare_card("VHF", 124.375, "AM")
	_warm_air_set()
	_check(radio.transmit_problem() == "", "incorrect handwritten frequency does not gate a correctly tuned receiver")


func _test_supported_air_nets() -> void:
	var cases := [
		["VHF", 124.35, "AM"], ["UHF", 251.5, "AM"],
		["FM", 47.3, "FM"], ["HF", 5.012, "USB"],
	]
	for test_case: Array in cases:
		_start()
		var radio: Radio = Game.radio
		# Exercise the public mission-configuration API without adding forced HF missions.
		radio.reset([{"flight": str(Game.flights_left[0]), "frequency": float(test_case[1]), "set_id": str(test_case[0]), "mode": str(test_case[2])}], 47.3, 0.0005 if test_case[0] == "HF" else 0.0125)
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
	_check(Game.radio.active_type() == "VHF" and is_equal_approx(Game.radio.freq, Game.mission.frequency), "a fresh assignment uses its randomized VHF AIR net")
	_check(Game.radio.transmit_problem() == "", "the new assignment permits manually tuned contact")


func _test_frequency_selects_flight() -> void:
	_start()
	_warm_air_set()
	var radio: Radio = Game.radio
	_check(radio.contact_flight() == "dive_bomber", "the first randomized AIR channel contacts Anvil")
	var second_net: Dictionary = Game.mission.air_nets[1]
	radio.select_radio("R2")
	radio.set_type(str(second_net.set_id))
	radio.set_mode(str(second_net.mode))
	radio.freq = float(second_net.frequency)
	_check(radio.contact_flight() == "fighter", "turning to Magpie's channel selects the fighter")
	_check(str(radio.contact_data().callsign) == "Magpie" and radio.signal_strength() > 0.99, "contact readout exposes the tuned callsign and strong signal")
	Game.set_target_grid("251-152")
	_check(radio.transmit_target(), "a second listed aircraft can be called by tuning its net")
	var call := radio.current_conversation()
	var sent: Dictionary = call.pending.duplicate(true)
	radio.select_radio("R1")
	_check(is_equal_approx(radio.freq, float(radio.air_nets[0].frequency)) and is_equal_approx(float(radio.sets.R2.frequency), float(sent.frequency)), "two VHF memories independently retain Anvil and Magpie")
	_check(radio.contact_flight() == "dive_bomber" and str(call.pending.flight) == "fighter", "tuning another live flight during a call does not change pending aircraft")
	Game.tick(Radio.SEND_TIME + 0.1)
	_check(call.phase == Radio.Phase.READBACK and str(call.pending.heard_grid) == "", "another live AIR channel cannot receive the pending flight's readback")
	radio.confirm_readback()
	_check(Game.flights_left.has("fighter") and call.phase == Radio.Phase.READBACK, "confirming on another aircraft's channel cannot consume the pending flight")
	radio.select_radio("R2")
	Game.tick(0.1)
	_check(str(call.pending.heard_grid) != "", "returning to the frozen pending channel restores readback")
	call.pending.heard_grid = call.pending.grid
	radio.confirm_readback()
	_check(call.phase == Radio.Phase.INBOUND and not Game.flights_left.has("fighter"), "the contacted fighter alone is dispatched")
	_check(radio.contact_flight() == "fighter" and radio.signal_strength() > 0.99, "a dispatched aircraft stays in radio contact even after removal from available flights")
	radio.select_radio("R1")
	radio.abort()
	_check(call.phase == Radio.Phase.INBOUND and str(call.pending.flight) == "fighter", "a different live AIR net cannot abort the pending aircraft")
	radio.select_radio("R2")
	radio.abort()
	_check(not radio.has_active_calls() and radio.contact_flight() == "", "after that fighter returns home its exhausted channel no longer offers contact")
	radio.select_radio("R1")
	_check(radio.contact_flight() == "dive_bomber", "the remaining aircraft's channel is still available")
	_start(2)
	_warm_air_set()
	_check(radio.contact_flight() == "fighter", "duplicate fighter sorties share their listed callsign channel")
	Game.consume_flight("fighter")
	Game.tick(0.1)
	_check(radio.contact_flight() == "fighter", "one remaining duplicate sortie keeps that aircraft net available")
	Game.consume_flight("fighter")
	Game.tick(0.1)
	_check(radio.contact_flight() == "", "an aircraft net closes only after its final available sortie is consumed")


func _test_readback_and_release_are_separate() -> void:
	_start()
	Game.set_target_grid("251-152")
	_warm_air_set()
	var radio: Radio = Game.radio
	_check(radio.transmit_target(), "a manual grid call starts the readback procedure")
	Game.tick(Radio.SEND_TIME + 0.1)
	var call := radio.current_conversation()
	call.pending.heard_grid = call.pending.grid
	radio.confirm_readback()
	_check(call.phase == Radio.Phase.INBOUND and not call.cleared and Game.last_impacts.is_empty(), "READBACK CORRECT dispatches the flight without authorizing weapon release")
	var guard := 0
	while call.phase == Radio.Phase.INBOUND and guard < 200:
		Game.tick(0.5)
		guard += 1
	_check(call.phase == Radio.Phase.RUN_IN and not call.cleared, "the run-in still requires a separate clearance")
	radio.confirm_readback()
	_check(not call.cleared, "the readback acknowledgement control cannot issue clearance")
	radio.clear_hot()
	_check(call.cleared and Game.last_impacts.is_empty(), "CLEARED HOT authorizes the pending release without a redundant confirmation")
	radio.abort()
	Game.tick(Radio.RUN_IN_TIME + 1.0)
	_check(not radio.has_active_calls() and Game.last_impacts.is_empty(), "ABORT remains effective after clearance until weapons are actually released")


func _test_contact_loss_preserves_flight() -> void:
	_start()
	_prepare_card()
	_warm_air_set()
	var radio: Radio = Game.radio
	Game.rng.seed = 1
	_check(radio.transmit_target(), "valid prepared procedure starts a real call")
	var call := radio.current_conversation()
	var sent: Dictionary = call.pending.duplicate(true)
	radio.select_radio("R4")
	radio.freq = float(Game.mission.ground_frequency)
	Game.tick(Radio.SEND_TIME + 0.1)
	_check(call.phase == Radio.Phase.READBACK and str(call.pending.heard_grid) == "", "off-net pilot readback waits until it can be received")
	radio.confirm_readback()
	_check(call.phase == Radio.Phase.READBACK and Game.flights_left.has(sent.flight), "off-net confirmation neither dispatches nor consumes the flight")
	Game.note_bearing(40.0)
	Game.set_target_grid("235-149")
	_check(Game.card_inserted and Game.printed_card_stale and not Game.printed_card.is_empty(), "changed notes retain the attached physical reference with earlier readings")
	_check(str(call.pending.grid) == str(sent.grid) and int(call.pending.heading) == int(sent.heading) and is_equal_approx(float(call.pending.frequency), float(sent.frequency)), "editing the draft does not rewrite already-transmitted instructions")
	_check(Game.take_data_card() and Game.attach_data_card("map"), "the operator can move the optional reference during a pending call")
	_check(Game.print_reference_card() and Game.card_mount == "printer", "the operator can print another snapshot while the pilot is waiting")
	_check(str(call.pending.grid) == str(sent.grid) and int(call.pending.heading) == int(sent.heading), "moving and replacing references does not alter the transmitted target instructions")
	radio.select_radio("R1")
	Game.tick(0.1)
	_check(str(call.pending.heard_grid) != "", "returning to the retained AIR channel recovers the waiting readback")
	call.pending.heard_grid = call.pending.grid  # This test confirms a deliberately checked readback.
	radio.confirm_readback()
	_check(call.phase == Radio.Phase.INBOUND and not Game.flights_left.has(sent.flight), "confirmed call dispatches exactly that pending flight")
	radio.toggle_generator()
	var previous_timer := float(call.timer)
	Game.tick(1.0)
	_check(call.phase == Radio.Phase.INBOUND and call.timer < previous_timer and not call.pending.is_empty(), "generator loss does not delete or freeze an aircraft already inbound")
	radio.toggle_generator()
	Game.tick(Radio.WARM_TIME + 0.25)
	radio.select_radio("R3")
	var guard := 0
	while call.phase == Radio.Phase.INBOUND and guard < 200:
		Game.tick(0.5)
		guard += 1
	_check(call.phase == Radio.Phase.RUN_IN, "inbound aircraft reaches its run-in even while another set is selected")
	radio.clear_hot()
	_check(not call.cleared and not call.pending.is_empty(), "off-net clearance is refused without erasing pending instructions")
	radio.select_radio("R1")
	radio.clear_hot()
	_check(call.cleared, "restored AIR contact permits clearance during the window")
	radio.select_radio("R5")
	Game.tick(call.timer + 0.1)
	_check(not radio.has_active_calls() and Game.last_impacts.size() == 1, "previously cleared aircraft delivers its strike after the operator changes nets")
	_start(2)
	_check(Game.notepad.is_empty() and Game.field_notes_text == "" and Game.printed_card.is_empty(), "new missions clear manual notes and printed paper")
	_check(not Game.card_carried and not Game.card_inserted and Game.card_mount == "" and not radio.has_active_calls(), "new missions clear carry, attachment and pending call state")
	_check(Game.recorded_entries.is_empty(), "new missions clear recorded observation history")
