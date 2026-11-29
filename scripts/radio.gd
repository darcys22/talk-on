class_name Radio
extends RefCounted
## Five independent communications sets behind a shared generator.
## AIR calls use the operator's manual settings; data cards are optional references.
## Switching nets does not erase instructions already sent to a flight.

enum Phase { IDLE, SENDING, READBACK, INBOUND, RUN_IN }

const WARM_TIME := 8.0
const SEND_TIME := 3.0
const RUN_IN_TIME := 12.0
const GO_AROUND_TIME := 30.0
const FREQ_MIN := 2.0
const FREQ_MAX := 399.975
const MIN_SIGNAL := 0.6
const SET_DEFINITIONS := {
	"VHF": {"name": "VHF AM", "band": "VHF", "type": "AM", "modes": ["AM"], "mode": "AM", "min": 108.0, "max": 151.975, "tx_min": 116.0, "step": 0.025, "frequency": 124.0},
	"UHF": {"name": "UHF AM", "band": "UHF", "type": "AM", "modes": ["AM"], "mode": "AM", "min": 225.0, "max": 399.975, "tx_min": 225.0, "step": 0.025, "frequency": 251.0},
	"FM1": {"name": "FM 1", "band": "FM", "type": "FM", "modes": ["FM"], "mode": "FM", "min": 30.0, "max": 87.975, "tx_min": 30.0, "step": 0.025, "frequency": 40.0},
	"FM2": {"name": "FM 2", "band": "FM", "type": "FM", "modes": ["FM"], "mode": "FM", "min": 30.0, "max": 87.975, "tx_min": 30.0, "step": 0.025, "frequency": 50.0},
	"HF": {"name": "HF", "band": "HF", "type": "HF", "modes": ["USB", "LSB", "AM"], "mode": "USB", "min": 2.0, "max": 29.999, "tx_min": 2.0, "step": 0.001, "frequency": 5.0},
}

var game: Node
var sets: Dictionary = {}
var active_set := "VHF"
var generator_on := false
var target_freq := 124.35
var target_set := "VHF"
var target_mode := "AM"
var ground_frequency := 47.3
var tuning_tolerance := 0.0125
var air_nets: Array[Dictionary] = []
var phase: Phase = Phase.IDLE
var timer := 0.0
var pending: Dictionary = {}
var cleared := false
var go_arounds := 0
var status := "Station power is off. Choose a set and enter the target grid."

var freq: float:
	get:
		return float(sets[active_set].frequency)
	set(value):
		set_frequency(value)

var warm: float:
	get:
		return float(sets[active_set].warm)
	set(value):
		sets[active_set].warm = clampf(value, 0.0, 1.0)

var volume: float:
	get:
		return float(sets[active_set].volume)
	set(value):
		set_volume(value)


func _init(owner: Node) -> void:
	game = owner
	_reset_sets()


func _reset_sets() -> void:
	sets = SET_DEFINITIONS.duplicate(true)
	for id: String in sets:
		sets[id].power = true
		sets[id].warm = 0.0
		sets[id].volume = 0.75
		sets[id].squelch = true
		sets[id].receive_frequency = float(sets[id].frequency)
		sets[id].receive_mode = str(sets[id].mode)
	sets.VHF.receive_frequency = 124.35
	sets.UHF.receive_frequency = 251.5
	sets.FM1.receive_frequency = ground_frequency
	sets.FM2.receive_frequency = ground_frequency
	if sets.has(target_set):
		sets[target_set].receive_frequency = target_freq
		sets[target_set].receive_mode = target_mode


func reset(new_target_freq: float, new_target_set: String = "VHF", new_target_mode: String = "AM", new_ground_frequency: float = 47.3, new_tolerance: float = 0.0125, new_air_nets: Array = []) -> void:
	target_freq = new_target_freq
	target_set = new_target_set if SET_DEFINITIONS.has(new_target_set) else "VHF"
	target_mode = new_target_mode
	ground_frequency = new_ground_frequency
	tuning_tolerance = maxf(new_tolerance, 0.0001)
	air_nets.clear()
	for net: Dictionary in new_air_nets:
		if str(net.get("flight", "")) != "" and SET_DEFINITIONS.has(str(net.get("set_id", ""))):
			air_nets.append(net.duplicate(true))
	if air_nets.is_empty():
		air_nets.append({"flight": str(game.flights_left[0]) if not game.flights_left.is_empty() else "",
			"set_id": target_set, "frequency": target_freq, "mode": target_mode})
	_reset_sets()
	active_set = "VHF"
	generator_on = false
	phase = Phase.IDLE
	timer = 0.0
	pending = {}
	cleared = false
	go_arounds = 0
	status = "Station power is off. Choose a set and enter the target grid."
	_sync_idle_contact()


func default_mode_for(set_id: String) -> String:
	return str(SET_DEFINITIONS.get(set_id, SET_DEFINITIONS.VHF).mode)


func select_set(set_id: String) -> bool:
	if not sets.has(set_id):
		return false
	active_set = set_id
	status = "%s selected. Its tuning and controls were retained." % str(sets[set_id].name)
	_sync_idle_contact()
	return true


func set_mode(mode: String) -> bool:
	mode = mode.to_upper()
	if mode not in sets[active_set].modes:
		status = "%s supports %s." % [sets[active_set].name, "/".join(PackedStringArray(sets[active_set].modes))]
		return false
	sets[active_set].mode = mode
	_sync_idle_contact()
	return true


func set_volume(value: float) -> void:
	sets[active_set].volume = clampf(value, 0.0, 1.0)
	_sync_idle_contact()


func toggle_squelch() -> void:
	sets[active_set].squelch = not bool(sets[active_set].squelch)


func toggle_set_power(set_id: String = "") -> void:
	if set_id == "":
		set_id = active_set
	if not sets.has(set_id):
		return
	sets[set_id].power = not bool(sets[set_id].power)
	if not sets[set_id].power:
		sets[set_id].warm = 0.0
	status = "%s power %s." % [sets[set_id].name, "on" if sets[set_id].power else "off"]
	_sync_idle_contact()


func toggle_generator() -> void:
	generator_on = not generator_on
	if generator_on:
		status = "Station power on. Receivers are warming."
		game.say("RADIO", status)
	else:
		for id: String in sets:
			sets[id].warm = 0.0
		status = "Station power off. AIR traffic cannot be heard."
		game.say("RADIO", status)
	# Pending instructions belong to the aircraft, not to this selector switch.
	_sync_idle_contact()


func set_frequency(value: float) -> void:
	var definition: Dictionary = sets[active_set]
	var channel := snappedf(value, float(definition.step))
	sets[active_set].frequency = clampf(channel, float(definition.min), float(definition.max))
	_sync_idle_contact()


func tune(amount: float) -> void:
	set_frequency(freq + amount)


func detune(amount: float) -> void:
	tune(amount)


func is_ready() -> bool:
	return generator_on and bool(sets[active_set].power) and warm >= 1.0


func signal_strength() -> float:
	if not is_ready():
		return 0.0
	var strength := 0.0
	for net in air_nets:
		if _net_available(net):
			strength = maxf(strength, _net_signal(net))
	if not pending.is_empty():
		strength = maxf(strength, _net_signal({"set_id": pending.radio_set, "mode": pending.mode, "frequency": pending.frequency}))
	# Ground traffic is audible on the two FM sets, but never selects an aircraft.
	if active_set in ["FM1", "FM2"]:
		strength = maxf(strength, _net_signal({"set_id": active_set, "mode": "FM", "frequency": ground_frequency}))
	return strength


func _net_signal(net: Dictionary) -> float:
	if str(net.get("set_id", "")) != active_set or str(net.get("mode", "")) != str(sets[active_set].mode):
		return 0.0
	return clampf(1.0 - absf(freq - float(net.get("frequency", 0.0))) / (tuning_tolerance * 2.5), 0.0, 1.0)


func _net_available(net: Dictionary) -> bool:
	return game.flights_left.has(str(net.get("flight", "")))


func contact_data() -> Dictionary:
	if not is_ready() or volume <= 0.01:
		return {}
	var candidates: Array[Dictionary] = air_nets.duplicate(true)
	if not pending.is_empty():
		candidates.push_front({"flight": pending.flight, "set_id": pending.radio_set, "mode": pending.mode, "frequency": pending.frequency})
	for net in candidates:
		var pending_contact := not pending.is_empty() and str(net.flight) == str(pending.flight)
		if not _net_available(net) and not pending_contact:
			continue
		if absf(freq - float(net.frequency)) > tuning_tolerance or _net_signal(net) < MIN_SIGNAL:
			continue
		var data := net.duplicate(true)
		var aircraft: Dictionary = game.aircraft.get(str(data.flight), {})
		data["callsign"] = str(aircraft.get("callsign", data.flight))
		data["name"] = str(aircraft.get("name", data.flight))
		return data
	return {}


func contact_flight() -> String:
	return str(contact_data().get("flight", ""))


func _sync_idle_contact() -> void:
	if phase != Phase.IDLE or game.card.is_empty():
		return
	var flight := contact_flight()
	if str(game.card.get("flight", "")) != flight:
		game.card.flight = flight
		game.card_changed.emit()


func callsign() -> String:
	var aircraft: Dictionary = game.aircraft.get(pending.get("flight", ""), {})
	return str(aircraft.get("callsign", "Flight")).to_upper()


func _air_contact_problem(use_pending: bool = false) -> String:
	if not generator_on:
		return "Station power is off."
	if not bool(sets[active_set].power):
		return "%s is powered off." % sets[active_set].name
	if warm < 1.0:
		return "%s valves are still warming." % sets[active_set].name
	if freq < float(sets[active_set].tx_min):
		return "That VHF channel is receive-only. Transmit starts at 116.000 MHz."
	if volume <= 0.01:
		return "Turn up the selected set's volume to hear the flight."
	if use_pending and not pending.is_empty():
		if active_set != str(pending.radio_set):
			return "This flight is on %s. Select that set." % str(pending.radio_set)
		if str(sets[active_set].mode) != str(pending.mode):
			return "This flight requires %s mode." % str(pending.mode)
		if absf(freq - float(pending.frequency)) > tuning_tolerance or _net_signal({"set_id": pending.radio_set, "mode": pending.mode, "frequency": pending.frequency}) < MIN_SIGNAL:
			return "Return to %s %.3f MHz for %s." % [pending.radio_set, pending.frequency, callsign()]
		return ""
	if not contact_data().is_empty():
		return ""
	var nearest: Dictionary = {}
	var smallest_error := INF
	for net in air_nets:
		if not _net_available(net) or str(net.set_id) != active_set:
			continue
		var error := absf(freq - float(net.frequency))
		if error < smallest_error:
			nearest = net
			smallest_error = error
	if nearest.is_empty():
		return "No available flight on this set. Select a set listed in the AIR orders."
	if smallest_error <= tuning_tolerance and str(sets[active_set].mode) != str(nearest.mode):
		return "AIR contact requires %s mode." % str(nearest.mode)
	return "No AIR contact. Tune %s to %.3f MHz." % [nearest.set_id, nearest.frequency]


func transmit_problem() -> String:
	var problem := _air_contact_problem()
	if problem != "":
		return problem
	if phase != Phase.IDLE:
		return "Channel is busy."
	if not game.is_valid_grid(str(game.card.get("grid", ""))):
		return "Enter a valid target grid (000-000) on the radio."
	return ""


func transmit_card() -> bool:
	var problem := transmit_problem()
	if problem != "":
		status = problem
		game.say("RADIO", problem)
		return false
	var contact := contact_data()
	game.card.flight = str(contact.flight)
	game.card_changed.emit()
	pending = {
		"flight": str(contact.flight), "grid": str(game.card.grid),
		"heard_grid": "", "heading": int(game.card.heading), "mark": bool(game.card.mark),
		"radio_set": str(contact.set_id), "mode": str(contact.mode), "frequency": float(contact.frequency),
		"card_serial": int(game.printed_card.get("serial", 0)) if game.card_inserted else 0,
	}
	go_arounds = 0
	cleared = false
	_send()
	return true


func confirm_readback() -> void:
	if phase != Phase.READBACK:
		return
	var problem := _air_contact_problem(true)
	if problem != "" or str(pending.get("heard_grid", "")) == "":
		status = problem if problem != "" else "Wait for the pilot's readback."
		return
	game.consume_flight(pending.flight)
	var aircraft: Dictionary = game.aircraft.get(pending.flight, {})
	phase = Phase.INBOUND
	timer = float(aircraft.get("eta", 60.0))
	game.say("YOU", "Readback correct.")
	game.say(callsign(), "Inbound. %d seconds." % int(timer))
	status = "Flight inbound."


func say_again() -> void:
	if phase != Phase.READBACK:
		return
	var problem := _air_contact_problem(true)
	if problem != "":
		status = problem
		return
	game.say("YOU", "Negative. Say again.")
	_send()


func clear_hot() -> void:
	if phase != Phase.RUN_IN:
		status = "No aircraft is running in."
		return
	var problem := _air_contact_problem(true)
	if problem != "":
		status = problem + " Clearance was not transmitted."
		return
	if cleared:
		return
	cleared = true
	game.add_exposure(game.EXPOSURE_SHORT, false)
	game.say("YOU", "Cleared hot.")
	status = "Cleared hot. Abort is still live."


func abort() -> void:
	if phase == Phase.IDLE:
		return
	var problem := _air_contact_problem(true)
	if problem != "":
		status = problem + " Abort was not transmitted."
		return
	match phase:
		Phase.INBOUND, Phase.RUN_IN:
			game.add_exposure(game.EXPOSURE_SHORT, false)
			game.say("YOU", "Abort, abort, abort.")
			game.say(callsign(), "Aborting. Returning to base.")
			status = "Strike aborted. That flight has gone home."
		Phase.READBACK, Phase.SENDING:
			game.say("YOU", "Disregard my last.")
			status = "Call cancelled."
	phase = Phase.IDLE
	pending = {}
	_sync_idle_contact()


func tick(delta: float) -> void:
	if generator_on:
		for id: String in sets:
			if bool(sets[id].power) and float(sets[id].warm) < 1.0:
				sets[id].warm = minf(float(sets[id].warm) + delta / WARM_TIME, 1.0)
	_sync_idle_contact()
	match phase:
		Phase.SENDING:
			timer -= delta
			if timer <= 0.0:
				_readback()
		Phase.READBACK:
			if str(pending.get("heard_grid", "")) == "" and _air_contact_problem(true) == "":
				_deliver_readback()
		Phase.INBOUND:
			timer -= delta
			if timer <= RUN_IN_TIME:
				_begin_run_in()
		Phase.RUN_IN:
			timer -= delta
			if timer <= 0.0:
				_end_run_in()


func _send() -> void:
	game.add_exposure(game.EXPOSURE_PER_TRANSMISSION, true)
	phase = Phase.SENDING
	timer = SEND_TIME
	pending.heard_grid = ""
	game.say("YOU", "%s, Tower Nine. Target grid %s. Attack heading %03d. %s." % [
		callsign(), pending.grid, pending.heading, _mark_words()])
	status = "Transmitting."


func _mark_words() -> String:
	return "Mark is red smoke" if pending.get("mark", false) else "No mark"


func _readback() -> void:
	phase = Phase.READBACK
	var problem := _air_contact_problem(true)
	if problem != "":
		status = problem + " Re-establish contact for the readback."
		return
	_deliver_readback()


func _deliver_readback() -> void:
	var error_chance := 0.10 + 0.5 * (1.0 - signal_strength())
	pending.heard_grid = pending.grid
	if game.rng.randf() < error_chance:
		pending.heard_grid = garble(pending.grid, game.rng)
	game.say(callsign(), "Copy grid %s, heading %03d. %s. Confirm." % [
		pending.heard_grid, pending.heading, _mark_words()])
	status = "Check the readback against your entered target grid."


func _aim() -> Dictionary:
	var en: Vector2 = game.en_of_grid(pending.heard_grid)
	var marked := false
	if pending.get("mark", false) and not game.smoke.is_empty():
		en = game.smoke.en
		marked = true
	return {"en": en, "marked": marked}


func _begin_run_in() -> void:
	phase = Phase.RUN_IN
	cleared = false
	var aim := _aim()
	game.aircraft_run.emit(aim.en, float(pending.heading), timer)
	if _air_contact_problem(true) == "":
		game.say(callsign(), "Running in, heading %03d. Request clearance." % pending.heading)
		status = "CLEAR HOT or ABORT."
	else:
		status = "AIR contact lost. Return to %s before the clearance window closes." % target_set


func _end_run_in() -> void:
	if cleared:
		var aim := _aim()
		if pending.get("mark", false) and not aim.marked and _air_contact_problem(true) == "":
			game.say(callsign(), "No smoke seen. Dropping on the grid.")
		game.resolve_strike(pending.flight, aim.en, float(pending.heading), aim.marked)
		if _air_contact_problem(true) == "":
			game.say(callsign(), "Weapons away. Off target.")
		status = "Strike delivered. Assess it through the scope."
		phase = Phase.IDLE
		pending = {}
		_sync_idle_contact()
	elif go_arounds < 1:
		go_arounds += 1
		phase = Phase.INBOUND
		timer = GO_AROUND_TIME + RUN_IN_TIME
		if _air_contact_problem(true) == "":
			game.say(callsign(), "No clearance. Going around.")
		status = "Flight going around for one more pass."
	else:
		if _air_contact_problem(true) == "":
			game.say(callsign(), "Fuel is low. Returning to base.")
		status = "Flight has gone home."
		phase = Phase.IDLE
		pending = {}
		_sync_idle_contact()


static func garble(grid: String, rng: RandomNumberGenerator) -> String:
	var parts := grid.split("-")
	if parts.size() != 2:
		return grid
	var which := rng.randi_range(0, 1)
	var value := parts[which].to_int()
	var step := rng.randi_range(1, 3) * 10
	if rng.randf() < 0.5:
		step = -step
	var changed := clampi(value + step, 0, 999)
	if changed == value:
		changed = clampi(value - step, 0, 999)
	parts[which] = "%03d" % changed
	return "-".join(parts)
