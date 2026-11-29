class_name RadioView
extends StationView
## Mouse-operated valve set and clipped strike card.

const TUNE_CENTRE := Vector2(356, 296)
const HEADING_CENTRE := Vector2(169, 480)
const TUNING_WINDOW := Rect2(222, 116, 443, 78)
const VOLUME_CENTRE := Vector2(590, 374)
const TYPE_CENTRE := Vector2(108, 128)
const SET_IDS := ["VHF", "UHF", "FM1", "FM2", "HF"]

var generator_button: Button
var transmit_button: Button
var confirm_button: Button
var repeat_button: Button
var clear_button: Button
var abort_button: Button
var flight_button: Button
var mark_button: Button
var clip_button: Button
var set_power_button: Button
var mode_button: Button
var squelch_button: Button
var grid_input: LineEdit
var fine_button: Button
var _status: Label
var _drag := ""
var _tune_remainder := 0.0
var _fine_tune := false
var _type_remainder := 0.0


func _build() -> void:
	design_size = Vector2(1120, 680)
	generator_button = make_button("", Rect2(36, 214, 137, 87), func() -> void: Game.radio.toggle_generator(), Color("4b5140"))
	for state: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		var transparent := StyleBoxEmpty.new()
		generator_button.add_theme_stylebox_override(state, transparent)
	generator_button.name = "GeneratorSwitch"
	generator_button.tooltip_text = "Start the generator and let the valves warm."
	set_power_button = make_button("SET POWER", Rect2(36, 305, 137, 27), func() -> void: Game.radio.toggle_set_power(), STEEL, true)
	set_power_button.name = "SetPowerSwitch"
	mode_button = make_button("MODE", Rect2(36, 410, 137, 27), _cycle_mode, STEEL, true)
	mode_button.name = "ModeSelector"
	fine_button = make_button("COARSE / CLICK FOR FINE", Rect2(231, 388, 247, 29), func() -> void: _fine_tune = not _fine_tune, STEEL, true)
	fine_button.name = "FineTuningSwitch"
	fine_button.tooltip_text = "Fine tuning moves one channel per wheel step. Coarse moves five."
	squelch_button = make_button("SQUELCH", Rect2(518, 405, 164, 29), func() -> void: Game.radio.toggle_squelch(), STEEL, true)
	squelch_button.name = "SquelchSwitch"
	flight_button = make_button("CONTACT", Rect2(295, 436, 194, 63), func() -> void: pass, STEEL, true)
	flight_button.name = "ContactReadout"
	flight_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark_button = make_button("MARK\nNONE", Rect2(519, 436, 163, 63), func() -> void: Game.toggle_mark(), STEEL, true)
	mark_button.name = "SmokeSwitch"
	mark_button.tooltip_text = "Select red smoke only after firing a marker."
	transmit_button = make_button("KEY HANDSET  /  TRANSMIT", Rect2(295, 525, 387, 57), func() -> void: Game.radio.transmit_card(), Color("3c4e40"), true)
	transmit_button.name = "TransmitHandset"
	confirm_button = make_button("CORRECT", Rect2(772, 398, 142, 40), func() -> void: Game.radio.confirm_readback(), Color("465846"), true)
	confirm_button.name = "ConfirmReadback"
	repeat_button = make_button("SAY AGAIN", Rect2(926, 398, 142, 40), func() -> void: Game.radio.say_again(), Color("635338"), true)
	repeat_button.name = "RepeatReadback"
	clip_button = make_button("CLIP OPTIONAL REFERENCE", Rect2(772, 580, 296, 32), _move_reference, Color("655439"), true)
	clip_button.name = "ClipStrikeCardButton"
	clear_button = make_button("CLEARED HOT", Rect2(772, 461, 296, 51), func() -> void: Game.radio.clear_hot(), Color("8c3d30"))
	clear_button.name = "ClearHotButton"
	clear_button.tooltip_text = "Clear the aircraft only while it is running in."
	abort_button = make_button("ABORT", Rect2(772, 527, 296, 40), func() -> void: Game.radio.abort(), Color("503b31"), true)
	abort_button.name = "AbortButton"
	_status = make_text("", Rect2(37, 630, 658, 35), 13, PAPER)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	grid_input = LineEdit.new()
	grid_input.name = "ManualGridInput"
	grid_input.position = Vector2(772, 138)
	grid_input.size = Vector2(296, 43)
	grid_input.placeholder_text = "000-000"
	grid_input.max_length = 7
	grid_input.add_theme_font_override("font", mono_font())
	grid_input.add_theme_font_size_override("font_size", 29)
	grid_input.add_theme_color_override("font_color", INK)
	grid_input.add_theme_color_override("caret_color", RED)
	var entry_style := StyleBoxFlat.new()
	entry_style.bg_color = Color("c6b993")
	entry_style.border_color = Color("6e654c")
	entry_style.set_border_width_all(1)
	grid_input.add_theme_stylebox_override("normal", entry_style)
	grid_input.add_theme_stylebox_override("focus", entry_style)
	grid_input.text_changed.connect(func(value: String) -> void: Game.set_card_grid(value))
	frame.add_child(grid_input)
	leave_button(Rect2(908, 622, 182, 38))


func opened() -> void:
	_drag = ""
	_tune_remainder = 0.0
	_update_controls()
	queue_redraw()


func handle_mouse(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		var p := panel_point(button.position)
		if button.button_index == MOUSE_BUTTON_LEFT:
			if not button.pressed:
				_drag = ""
			elif p.distance_to(TYPE_CENTRE) <= 52:
				_drag = "type"
				_type_remainder = 0
				_cycle_set(1)
			elif TUNING_WINDOW.has_point(p):
				_note_frequency()
			elif p.distance_to(TUNE_CENTRE) <= 105.0:
				_drag = "tune"
				_tune_remainder = 0.0
				click_sound()
			elif p.distance_to(HEADING_CENTRE) <= 89.0 and Game.radio.phase == Radio.Phase.IDLE:
				_drag = "heading"
				_set_heading(p)
			elif p.distance_to(VOLUME_CENTRE) <= 31.0:
				_drag = "volume"
		elif button.pressed and p.distance_to(TYPE_CENTRE) <= 55:
			_cycle_set(1 if button.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
		elif button.pressed and (p.distance_to(TUNE_CENTRE) <= 105 or TUNING_WINDOW.has_point(p)):
			var step := float(_set_definition().get("step", 0.025)) * (1.0 if _fine_tune or button.shift_pressed else 5.0)
			if button.button_index == MOUSE_BUTTON_WHEEL_UP:
				Game.radio.tune(step)
			elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				Game.radio.tune(-step)
	elif event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _drag == "type":
			_type_remainder += motion.relative.x - motion.relative.y
			if absf(_type_remainder) >= 24:
				_cycle_set(1 if _type_remainder > 0 else -1)
				_type_remainder = 0
		elif _drag == "tune":
			var definition := _set_definition()
			var bandwidth := float(definition.get("max", 60.0)) - float(definition.get("min", 30.0))
			var rate := float(definition.get("step", 0.025)) * 0.2 if _fine_tune or motion.shift_pressed else bandwidth / 700.0
			_tune_remainder += (motion.relative.x - motion.relative.y) * rate / frame.scale.x
			var channel_step := float(definition.get("step", 0.025))
			var channels := int(_tune_remainder / channel_step)
			if channels != 0:
				Game.radio.tune(channels * channel_step)
				_tune_remainder -= channels * channel_step
		elif _drag == "heading":
			_set_heading(panel_point(motion.position))
		elif _drag == "volume":
			Game.radio.set_volume(float(_set_definition().get("volume", 0.6)) + (motion.relative.x - motion.relative.y) * 0.005)
	_update_controls()
	queue_redraw()


func _set_heading(point: Vector2) -> void:
	var offset := point - HEADING_CENTRE
	if offset.length_squared() < 25:
		return
	var desired := posmod(int(round(rad_to_deg(atan2(offset.x, -offset.y)) / 45.0)), 8)
	var current := int(Game.card.heading) / 45
	if desired != current:
		Game.cycle_heading(desired - current)
		click_sound()


func _set_definition() -> Dictionary:
	return Game.radio.sets.get(Game.radio.active_set, {})


func _cycle_set(step: int) -> void:
	Game.radio.select_set(SET_IDS[posmod(SET_IDS.find(Game.radio.active_set) + step, SET_IDS.size())])
	click_sound()


func _move_reference() -> void:
	if Game.card_mount == "radio": Game.take_data_card()
	else: Game.attach_data_card("radio")


func _cycle_mode() -> void:
	var definition := _set_definition()
	var modes: Array = definition.get("modes", ["AM"])
	var current := modes.find(str(definition.get("mode", "AM")))
	Game.radio.set_mode(str(modes[posmod(current + 1, modes.size())]))


func _note_frequency() -> void:
	Game.note_frequency(Game.radio.freq, Game.radio.active_set, str(_set_definition().get("mode", "AM")))
	var sound := get_node_or_null("/root/Sound")
	if sound != null and sound.has_method("paper"):
		sound.call("paper")


func _process(_delta: float) -> void:
	if not visible:
		return
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_drag = ""
	_update_controls()
	queue_redraw()


func _update_controls() -> void:
	if generator_button == null:
		return
	var radio: Radio = Game.radio
	var definition := _set_definition()
	generator_button.text = ""
	set_power_button.text = "SET POWER  " + ("ON" if definition.get("power", true) else "OFF")
	mode_button.text = "MODE  " + str(definition.get("mode", "AM"))
	squelch_button.text = "SQUELCH  " + ("ON" if definition.get("squelch", true) else "OPEN")
	fine_button.text = "FINE / CLICK FOR COARSE" if _fine_tune else "COARSE / CLICK FOR FINE"
	var flight := str(radio.pending.get("flight", radio.contact_flight()))
	if flight.is_empty():
		flight_button.text = "NO AIR CONTACT\nTUNE A FLIGHT CHANNEL"
	else:
		var ac: Dictionary = Game.aircraft.get(flight, {})
		flight_button.text = "%s\n%s" % [str(ac.get("callsign", "?")).to_upper(), str(ac.get("name", "")).to_upper()]
	mark_button.text = "MARK\n" + ("RED SMOKE" if Game.card.mark else "NONE")
	flight_button.disabled = true
	mark_button.disabled = radio.phase != Radio.Phase.IDLE
	transmit_button.disabled = radio.phase != Radio.Phase.IDLE
	confirm_button.disabled = radio.phase != Radio.Phase.READBACK
	repeat_button.disabled = radio.phase != Radio.Phase.READBACK
	var active_call := radio.phase != Radio.Phase.IDLE
	confirm_button.visible = true
	repeat_button.visible = true
	clip_button.visible = true
	clip_button.disabled = not Game.card_carried and Game.card_mount != "radio"
	clip_button.text = "TAKE REFERENCE CARD" if Game.card_mount == "radio" else "CLIP OPTIONAL REFERENCE"
	grid_input.editable = not active_call
	var entered_grid := str(radio.pending.get("grid", Game.card.grid)) if active_call else str(Game.card.grid)
	if not grid_input.has_focus() and grid_input.text != entered_grid: grid_input.text = entered_grid
	clear_button.disabled = radio.phase != Radio.Phase.RUN_IN or radio.cleared
	abort_button.disabled = radio.phase == Radio.Phase.IDLE
	_status.text = radio.status


func _draw() -> void:
	if frame == null:
		return
	begin_panel()
	var radio: Radio = Game.radio
	plate(Rect2(0, 0, 726, 680), Color("303a31"))
	plate(Rect2(23, 21, 680, 47), Color("171e19"), 3)
	legend("FIELD TRANSMITTER No. 09", Vector2(44, 51), 24, PAPER)
	for p: Vector2 in [Vector2(13, 14), Vector2(712, 14), Vector2(13, 666), Vector2(712, 666), Vector2(205, 81), Vector2(682, 184)]:
		screw(p)
	_draw_frequency(radio)
	knob(TYPE_CENTRE, 48, float(SET_IDS.find(radio.active_set)) / 4.0)
	centered(radio.active_set, Vector2(46, 194), 124, 18, PAPER)
	centered("TYPE / DRAG OR WHEEL", Vector2(30, 76), 160, 10, PAPER)
	plate(Rect2(36, 214, 137, 87), Color("202820"), 4)
	legend("GENERATOR", Vector2(43, 230), 12, PAPER)
	draw_line(Vector2(105, 280), Vector2(105 + (20 if radio.generator_on else -20), 250), Color("a89968"), 9)
	draw_circle(Vector2(105, 280), 9, Color("111710"))
	draw_rect(Rect2(85 + (20 if radio.generator_on else -20), 242, 40, 13), RED if radio.generator_on else Color("65372c"))
	centered("RUN" if radio.generator_on else "OFF", Vector2(44, 296), 120, 10, AMBER)
	dial(Vector2(108, 371), 35, radio.signal_strength(), "SIGNAL")
	dial(Vector2(588, 285), 64, Game.exposure / 100.0, "ENEMY FIX")
	var definition := _set_definition()
	var minimum := float(definition.get("min", 30.0))
	var maximum := float(definition.get("max", 60.0))
	knob(TUNE_CENTRE, 88, (radio.freq - minimum) / maxf(maximum - minimum, 0.01))
	knob(VOLUME_CENTRE, 25, float(definition.get("volume", 0.6)))
	legend("VOL", VOLUME_CENTRE + Vector2(31, 5), 10, PAPER)
	centered("DRAG WHEEL / SCROLL TO TUNE", Vector2(243, 430), 226, 10, BRASS.lightened(0.5))
	_draw_valves(radio)
	_draw_heading()
	centered("TUNE THE CHANNEL TO REACH THE FLIGHT", Vector2(292, 608), 390, 10, PAPER)
	# Recessed ventilation slots down the cabinet's unpainted edge.
	for row in 24:
		draw_line(Vector2(695, 231 + row * 15), Vector2(708, 231 + row * 15), Color("101511"), 2.5)
	plate(Rect2(28, 622, 670, 48), Color("171d18"), 3)
	_draw_card(radio)


func _draw_frequency(radio: Radio) -> void:
	plate(TUNING_WINDOW, Color("111a14"), 3)
	var centre := TUNING_WINDOW.get_center()
	var step := float(_set_definition().get("step", 0.025))
	for i in 51:
		var x := centre.x + float(i - 25) * 8.0
		var frequency := radio.freq + float(i - 25) * step
		var major := i % 10 == 0
		draw_line(Vector2(x, 127), Vector2(x, 146 if major else 139), BRASS.lightened(0.4), 1.5 if major else 1)
		if major:
			centered("%.2f" % frequency, Vector2(x - 31, 160), 62, 11, AMBER)
	draw_line(Vector2(centre.x, 120), Vector2(centre.x, 164), RED.lightened(0.3), 3)
	centered("%07.3f  MC/S" % radio.freq, Vector2(285, 185), 310, 21, Color("f4df9e"))


func _draw_valves(radio: Radio) -> void:
	var at := Vector2(55, 360)
	var lit := radio.generator_on and bool(_set_definition().get("power", true))
	draw_circle(at, 9, Color("11150f"))
	draw_circle(at, 6, Color("c18138") if lit else Color("473a29"))
	var state := "COLD"
	if lit:
		state = "READY" if radio.is_ready() else "WARMING"
	legend(state, at + Vector2(16, 5), 12, Color("e7bc72") if lit else Color("829080"))


func _draw_heading() -> void:
	var centre := HEADING_CENTRE
	draw_circle(centre + Vector2(1, 5), 84, Color("0c100d"))
	draw_circle(centre, 81, BRASS.darkened(0.1))
	draw_circle(centre, 73, Color("d0c49b"))
	for i in 72:
		var a := i * TAU / 72.0 - PI * 0.5
		var radial := Vector2(cos(a), sin(a))
		draw_line(centre + radial * (60 if i % 9 == 0 else 67), centre + radial * 72, INK, 1.2)
	var names := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	for i in 8:
		var a := i * TAU / 8.0 - PI * 0.5
		var point := centre + Vector2(cos(a), sin(a)) * 48
		centered(names[i], point + Vector2(-15, 5), 30, 12, INK)
	var a := deg_to_rad(float(Game.card.heading)) - PI * 0.5
	var direction := Vector2(cos(a), sin(a))
	draw_line(centre - direction * 20, centre + direction * 62, RED, 4)
	draw_circle(centre, 10, Color("34372a"))
	centered("ATTACK HEADING", Vector2(76, 585), 186, 14, PAPER)
	centered("DRAG COMPASS DIAL", Vector2(72, 603), 194, 10, BRASS.lightened(0.5))


func _draw_card(radio: Radio) -> void:
	paper(Rect2(747, 24, 344, 575))
	draw_rect(Rect2(845, 11, 144, 30), Color("373e32"))
	screw(Vector2(858, 20), 3)
	screw(Vector2(975, 20), 3)
	legend("CALL CONTROLS", Vector2(772, 65), 24, INK)
	legend("TOWER 09  /  AIR SUPPORT", Vector2(772, 84), 11, INK)
	draw_line(Vector2(771, 97), Vector2(1067, 97), INK, 1)
	legend("TARGET GRID", Vector2(772, 126), 13, INK)
	var active_call := radio.phase != Radio.Phase.IDLE
	# The active call keeps its manual instructions independently of draft notes
	# and any optional printed reference.
	var reference: Dictionary = radio.pending if active_call else Game.card
	var flight_id := str(radio.pending.get("flight", radio.contact_flight()))
	var flight: Dictionary = Game.aircraft.get(flight_id, {})
	legend("FLIGHT   " + str(flight.get("callsign", "UNASSIGNED")).to_upper(), Vector2(772, 190), 14, INK)
	legend("HEADING  %03d" % int(reference.get("heading", Game.card.heading)), Vector2(772, 213), 14, INK)
	legend("MARK     " + ("RED SMOKE" if reference.get("mark", Game.card.mark) else "NONE"), Vector2(772, 236), 14, INK)
	legend("FREQ     %.3f" % float(reference.get("frequency", radio.freq) if active_call else radio.freq), Vector2(772, 268), 16, RED)
	legend("NET      %s / %s" % [reference.get("set_id", radio.active_set) if active_call else radio.active_set, reference.get("mode", _set_definition().get("mode", "AM")) if active_call else _set_definition().get("mode", "AM")], Vector2(772, 289), 13, INK)
	draw_line(Vector2(771, 302), Vector2(1067, 302), INK, 1)
	legend("PILOT / CHANNEL", Vector2(772, 324), 12, INK)
	var phase_text := "CHANNEL CLEAR"
	var detail := "Reference card is optional."
	var color := INK
	match radio.phase:
		Radio.Phase.SENDING:
			phase_text = "TRANSMITTING"
			detail = "Handset keyed. Stand by."
		Radio.Phase.READBACK:
			phase_text = "GRID  " + str(radio.pending.heard_grid)
			detail = "HEADING %03d  /  CONFIRM?" % int(radio.pending.heading)
			color = RED
		Radio.Phase.INBOUND:
			phase_text = "%s INBOUND" % radio.callsign()
			detail = "%d SECONDS TO TARGET" % int(ceil(radio.timer))
		Radio.Phase.RUN_IN:
			phase_text = "RUNNING IN  %02d" % int(ceil(radio.timer))
			detail = "CLEARED" if radio.cleared else "REQUEST CLEARANCE"
			color = GREEN.darkened(0.4) if radio.cleared else RED
	legend(phase_text, Vector2(772, 355), 18, color)
	legend(detail, Vector2(772, 379), 12, color)
	if Game.card_mount == "radio" and not Game.printed_card.is_empty():
		paper(Rect2(754, 622, 333, 50))
		var card: Dictionary = Game.printed_card
		legend("REF %s / %05.1f / %dm" % [card.get("grid", ""), float(card.get("bearing", 0)), int(card.get("range", 0))], Vector2(764, 640), 11, INK)
		legend("%s %.3f %s" % [card.get("radio_set", ""), float(card.get("frequency", 0)), card.get("mode", "")], Vector2(764, 658), 11, INK)
