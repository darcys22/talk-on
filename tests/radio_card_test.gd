extends Node
## Saved-radio notes and independent immutable reference-card state.

var _failures: PackedStringArray = []


func _ready() -> void:
	_test_radio_notes()
	_test_independent_cards()
	await Sound.shutdown()
	if _failures.is_empty():
		print("RADIO CARD TEST PASSED")
		get_tree().quit(0)
	else:
		for failure in _failures: printerr("FAILED: " + failure)
		print("RADIO CARD TEST FAILED (%d)" % _failures.size())
		get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition: _failures.append(message)


func _start() -> void:
	TestSession.start(0)
	Game.paused = true


func _save_channel(id: String, net: Dictionary) -> void:
	Game.radio.select_radio(id)
	Game.radio.set_type(str(net.set_id))
	Game.radio.set_mode(str(net.mode))
	Game.radio.set_frequency(float(net.frequency))


func _test_radio_notes() -> void:
	_start()
	var radio: Radio = Game.radio
	var net: Dictionary = radio.air_nets[1].duplicate(true)
	_save_channel("R2", net)
	radio.select_radio("R1")
	var before := radio.sets.duplicate(true)
	var operating_grid := str(Game.target_order.grid)
	Game.note_frequency(124.350, "VHF", "AM")
	var air_frequency := float(Game.notepad.frequency)
	var description := radio.memory_description("R2")
	_check(str(description.radio_id) == "R2" and str(description.flight) == str(net.flight) and str(description.callsign) == str(Game.aircraft[str(net.flight)].callsign), "saved memory resolves its own assigned callsign even while another radio is selected and power is off")
	_check(Game.note_radio_memory("R2"), "an existing numbered memory can be copied to the handboard")
	_check(radio.active_radio == "R1" and radio.sets == before and str(Game.target_order.grid) == operating_grid, "reading a preset never selects, tunes, powers or fills radio controls")
	_check(Game.recorded_entries.size() == 2 and str(Game.recorded_entries.back().text).contains("R2 / ") and str(Game.recorded_entries.back().text).contains("%.3f" % float(net.frequency)), "the handboard row names the memory and its saved frequency")
	_check(is_equal_approx(float(Game.notepad.frequency), air_frequency), "noting a preset preserves the separately copied AIR order frequency")
	_check(not Game.note_radio_memory("R9") and radio.memory_description("R9").is_empty(), "unknown preset labels cannot create notes")
	var note: Dictionary = Game.recorded_radio_memories()[0].duplicate(true)
	radio.select_radio("R2")
	radio.tune(0.25)
	_check(Game.recorded_radio_memories()[0] == note, "retuning cannot rewrite a recorded preset snapshot")
	_check(str(radio.memory_description("R2").callsign) == "", "an unassigned frequency does not invent an aircraft callsign")
	Game.note_radio_memory("R2")
	var later_id := int(Game.recorded_entries.back().id)
	_check(Game.remove_recorded_entry(later_id) and Game.recorded_radio_memories()[0] == note, "erasing the latest memory row restores its previous written snapshot")
	Game.reference_card_kind = "radio"
	_check(Game.print_reference_card() and str(Game.printed_card.kind) == "radio" and not Game.printed_card.has("grid"), "radio-only references print without any plot, bearing, range or grid")
	_check(Game.printed_card.memories == [note], "the radio card contains only explicitly noted saved memories")


func _test_independent_cards() -> void:
	_start()
	Game.reference_card_kind = "radio"
	_check(not Game.print_reference_card(), "a radio reference needs at least one written memory")
	Game.note_plot(Vector2.ZERO, Vector2(510, 1020))
	Game.reference_card_kind = "field"
	_check(Game.print_reference_card(), "the field reference keeps its normal measurement requirements")
	var field_serial := Game.active_card_serial
	var field_snapshot := Game.printed_card.duplicate(true)
	_check(Game.take_data_card(field_serial) and Game.attach_data_card("handboard", Vector2(0.5, 0.25), field_serial), "a field card can be placed independently")
	_save_channel("R2", Game.radio.air_nets[1])
	Game.note_radio_memory("R2")
	Game.reference_card_kind = "radio"
	_check(Game.print_reference_card(), "a separate radio reference can be printed while the field card remains mounted")
	var radio_serial := Game.active_card_serial
	var radio_snapshot := Game.printed_card.duplicate(true)
	_check(Game.reference_cards.size() == 2 and Game.get_data_card(field_serial).snapshot == field_snapshot and str(Game.get_data_card(field_serial).mount) == "handboard", "printing the second kind preserves the first physical card and its placement")
	_check(Game.take_data_card(radio_serial) and Game.attach_data_card("radio", Vector2(0.25, 0.2), radio_serial), "the radio card has its own free placement")
	Game.note_radio_memory("R1")
	_check(Game.get_data_card(radio_serial).snapshot == radio_snapshot and bool(Game.get_data_card(radio_serial).stale), "later recorded memories cannot mutate a printed radio reference")
	_check(Game.card_offset("handboard", field_serial).is_equal_approx(Vector2(0.5, 0.25)), "moving the radio reference never changes field-card offsets")
	var notes := Game.notepad.duplicate(true)
	_check(Game.discard_data_card(field_serial) and Game.has_data_card(radio_serial) and Game.reference_cards.size() == 1, "discard removes only the clicked serial")
	_check(Game.notepad == notes and Game.get_data_card(radio_serial).snapshot == radio_snapshot, "individual discard preserves notes and the other immutable card")
	for index in Game.MAX_REFERENCE_CARDS - 1:
		_check(Game.print_reference_card(), "printing remains available below the physical-card limit")
	var last_serial := Game.active_card_serial
	_check(not Game.print_reference_card() and Game.active_card_serial == last_serial and Game.card_status.contains("discard"), "the printer bounds texture/mesh use and explains how to make room")
	Game.discard_data_card(radio_serial)
	_check(Game.print_reference_card() and Game.active_card_serial == last_serial + 1, "discard frees one print slot without wasting a serial on a refused print")
	TestSession.start(0)
	Game.paused = true
	_check(Game.reference_cards.is_empty() and Game.printed_card.is_empty(), "mission reset clears every physical reference card")
