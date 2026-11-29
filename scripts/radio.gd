class_name Radio
extends RefCounted
## Five programmable radio memories behind a shared station power supply.
## AIR calls use the operator's manual settings; data cards are optional references.
## Switching nets does not erase instructions already sent to a flight.

enum Phase { IDLE, SENDING, READBACK, INBOUND, RUN_IN }

const WARM_TIME := 8.0
const SEND_TIME := 3.0
const RUN_IN_TIME := 12.0
const GO_AROUND_TIME := 30.0
const READBACK_TIMEOUT := 90.0
const MIN_SIGNAL := 0.6
const RADIO_IDS := ["R1", "R2", "R3", "R4", "R5"]
const TYPE_IDS := ["VHF", "UHF", "FM", "HF"]
const TYPE_DEFINITIONS := {
	"VHF": {"name": "VHF AM", "band": "VHF", "type": "VHF", "modes": ["AM"], "mode": "AM", "min": 108.0, "max": 151.975, "tx_min": 116.0, "step": 0.025, "frequency": 124.0},
	"UHF": {"name": "UHF AM", "band": "UHF", "type": "UHF", "modes": ["AM"], "mode": "AM", "min": 225.0, "max": 399.975, "tx_min": 225.0, "step": 0.025, "frequency": 251.0},
	"FM": {"name": "FM", "band": "FM", "type": "FM", "modes": ["FM"], "mode": "FM", "min": 30.0, "max": 87.975, "tx_min": 30.0, "step": 0.025, "frequency": 40.0},
	"HF": {"name": "HF", "band": "HF", "type": "HF", "modes": ["USB", "LSB", "AM"], "mode": "USB", "min": 2.0, "max": 29.999, "tx_min": 2.0, "step": 0.001, "frequency": 5.0},
}

var game: Node
var sets: Dictionary = {}
var active_radio := "R1"
var generator_on := false
var target_freq := 124.35
var target_set := "VHF"
var target_mode := "AM"
var ground_frequency := 47.3
var tuning_tolerance := 0.0125
var air_nets: Array[Dictionary] = []
## One conversation per aircraft, independent of the preset used to reach it.
var conversations: Dictionary = {}
var _next_call_id := 0
var _last_flight := ""
var _fixture_state: Dictionary = {"phase": Phase.IDLE, "timer": 0.0, "pending": {}, "cleared": false, "go_arounds": 0}
# Compatibility views for procedure fixtures. Gameplay-wide gates use
# has_active_calls(); operator actions always resolve the actually tuned call.
var phase: Phase:
	get: return _state_view().phase
	set(value): _state_view().phase = value
var timer: float:
	get: return float(_state_view().timer)
	set(value): _state_view().timer = value
var pending: Dictionary:
	get: return _state_view().pending
	set(value): _state_view().pending = value
var cleared: bool:
	get: return bool(_state_view().cleared)
	set(value): _state_view().cleared = value
var go_arounds: int:
	get: return int(_state_view().go_arounds)
	set(value): _state_view().go_arounds = value
var status := "Station power is off. Choose a set and enter the target grid."

var freq: float:
	get:
		return float(sets[active_radio].frequency)
	set(value):
		set_frequency(value)

var warm: float:
	get:
		return float(sets[active_radio].warm)
	set(value):
		sets[active_radio].warm = clampf(value, 0.0, 1.0)

var volume: float:
	get:
		return float(sets[active_radio].volume)
	set(value):
		set_volume(value)


func _init(owner: Node) -> void:
	game = owner
	_reset_sets()
	game.mission_ended.connect(_on_mission_ended)


func _reset_sets() -> void:
	sets.clear()
	var defaults := ["VHF", "VHF", "UHF", "FM", "HF"]
	for index in RADIO_IDS.size():
		var id: String = RADIO_IDS[index]
		sets[id] = TYPE_DEFINITIONS[defaults[index]].duplicate(true)
		sets[id].slot = id
		sets[id].power = true
		sets[id].warm = 0.0
		sets[id].volume = 0.75
		sets[id].squelch = true
	sets.R2.frequency = 125.0


func reset(new_target_freq: float, new_target_set: String = "VHF", new_target_mode: String = "AM", new_ground_frequency: float = 47.3, new_tolerance: float = 0.0125, new_air_nets: Array = []) -> void:
	cancel_all()
	_reset_sets()
	active_radio = "R1"
	generator_on = false
	status = "Station power is off. Choose a set and enter the target grid."
	configure_contacts(new_target_freq, new_target_set, new_target_mode, new_ground_frequency, new_tolerance, new_air_nets)


func cancel_all() -> void:
	for call: Dictionary in active_conversations():
		game.aircraft_run_cancelled.emit(str(call.id))
	conversations.clear()
	_last_flight = ""
	_fixture_state = {"phase": Phase.IDLE, "timer": 0.0, "pending": {}, "cleared": false, "go_arounds": 0}


func _on_mission_ended(_result: Dictionary) -> void:
	cancel_all()


## New orders change available contacts while preserving the operator's knobs.
func configure_contacts(new_target_freq: float, new_target_set: String, new_target_mode: String, new_ground_frequency: float, new_tolerance: float, new_air_nets: Array) -> void:
	target_freq = new_target_freq
	target_set = normalize_type(new_target_set) if TYPE_DEFINITIONS.has(normalize_type(new_target_set)) else "VHF"
	target_mode = new_target_mode
	ground_frequency = new_ground_frequency
	tuning_tolerance = maxf(new_tolerance, 0.0001)
	air_nets.clear()
	for net: Dictionary in new_air_nets:
		if str(net.get("flight", "")) != "" and TYPE_DEFINITIONS.has(normalize_type(str(net.get("set_id", "")))):
			var configured := net.duplicate(true)
			configured.set_id = normalize_type(str(configured.set_id))
			air_nets.append(configured)
	if air_nets.is_empty():
		air_nets.append({"flight": str(game.flights_left[0]) if not game.flights_left.is_empty() else "",
			"set_id": target_set, "frequency": target_freq, "mode": target_mode})
	_sync_idle_contact()


func default_mode_for(set_id: String) -> String:
	var type_id := str(sets[set_id].type) if sets.has(set_id) else normalize_type(set_id)
	return str(TYPE_DEFINITIONS.get(type_id, TYPE_DEFINITIONS.VHF).mode)


static func normalize_type(type_id: String) -> String:
	return type_id.to_upper()


## Call once when new orders arrive. Selecting/tuning a radio never changes a net.
static func randomized_air_nets(configs: Array, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var nets: Array[Dictionary] = []
	var channels: Dictionary = {}
	var used: Dictionary = {}
	const CHANNEL_COUNT := 1440 # 116.000–151.975 MHz, inclusive.
	for config: Dictionary in configs:
		var flight := str(config.get("flight", ""))
		if flight.is_empty():
			continue
		if not channels.has(flight):
			var channel := rng.randi_range(0, CHANNEL_COUNT - 1)
			# Bounded linear probing guarantees a distinct channel on collision.
			while used.has(channel) and used.size() < CHANNEL_COUNT:
				channel = (channel + 1) % CHANNEL_COUNT
			channels[flight] = 116.0 + channel * 0.025
			used[channel] = true
		var net := config.duplicate(true)
		net.set_id = "VHF"
		net.mode = "AM"
		net.frequency = channels[flight]
		nets.append(net)
	return nets


func active_type() -> String:
	return str(sets[active_radio].type)


func select_radio(radio_id: String) -> bool:
	if not sets.has(radio_id):
		return false
	active_radio = radio_id
	status = "%s selected: %s. Its controls were retained." % [radio_id, str(sets[radio_id].name)]
	_sync_idle_contact()
	return true


func set_type(type_id: String) -> bool:
	type_id = normalize_type(type_id)
	if not TYPE_DEFINITIONS.has(type_id):
		return false
	if active_type() == type_id:
		return true
	var previous: Dictionary = sets[active_radio]
	var configured: Dictionary = TYPE_DEFINITIONS[type_id].duplicate(true)
	for key: String in ["slot", "power", "warm", "volume", "squelch"]:
		configured[key] = previous[key]
	if str(previous.mode) in configured.modes:
		configured.mode = previous.mode
	if float(previous.frequency) >= float(configured.min) and float(previous.frequency) <= float(configured.max):
		configured.frequency = snappedf(float(previous.frequency), float(configured.step))
	sets[active_radio] = configured
	status = "%s type set to %s. Tune its channel." % [active_radio, configured.name]
	_sync_idle_contact()
	return true



func set_mode(mode: String) -> bool:
	mode = mode.to_upper()
	if mode not in sets[active_radio].modes:
		status = "%s supports %s." % [sets[active_radio].name, "/".join(PackedStringArray(sets[active_radio].modes))]
		return false
	sets[active_radio].mode = mode
	_sync_idle_contact()
	return true


func set_volume(value: float) -> void:
	sets[active_radio].volume = clampf(value, 0.0, 1.0)
	_sync_idle_contact()


func toggle_squelch() -> void:
	sets[active_radio].squelch = not bool(sets[active_radio].squelch)


func toggle_set_power(set_id: String = "") -> void:
	if set_id == "":
		set_id = active_radio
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
	var definition: Dictionary = sets[active_radio]
	var channel := snappedf(value, float(definition.step))
	sets[active_radio].frequency = clampf(channel, float(definition.min), float(definition.max))
	_sync_idle_contact()


func tune(amount: float) -> void:
	set_frequency(freq + amount)


func detune(amount: float) -> void:
	tune(amount)


func is_ready() -> bool:
	return generator_on and bool(sets[active_radio].power) and warm >= 1.0


func signal_strength() -> float:
	if not is_ready():
		return 0.0
	var strength := 0.0
	for net in air_nets:
		if _net_available(net):
			strength = maxf(strength, _net_signal(net))
	for call: Dictionary in active_conversations():
		strength = maxf(strength, _net_signal(_pending_net(call)))
	# Ground traffic is audible on the two FM sets, but never selects an aircraft.
	if active_type() == "FM":
		strength = maxf(strength, _net_signal({"set_id": "FM", "mode": "FM", "frequency": ground_frequency}))
	return strength


func _net_signal(net: Dictionary) -> float:
	if normalize_type(str(net.get("set_id", ""))) != active_type() or str(net.get("mode", "")) != str(sets[active_radio].mode):
		return 0.0
	return clampf(1.0 - absf(freq - float(net.get("frequency", 0.0))) / (tuning_tolerance * 2.5), 0.0, 1.0)


func _net_available(net: Dictionary) -> bool:
	var flight := str(net.get("flight", ""))
	return game.flights_left.has(flight) or conversations.has(flight)


func contact_data() -> Dictionary:
	if not is_ready() or volume <= 0.01:
		return {}
	var candidates: Array[Dictionary] = air_nets.duplicate(true)
	for call: Dictionary in active_conversations():
		candidates.push_front(_pending_net(call))
	for net in candidates:
		if not _net_available(net):
			continue
		if absf(freq - float(net.frequency)) > tuning_tolerance or _net_signal(net) < MIN_SIGNAL:
			continue
		var data := net.duplicate(true)
		data["radio_id"] = active_radio
		var aircraft: Dictionary = game.aircraft.get(str(data.flight), {})
		data["callsign"] = str(aircraft.get("callsign", data.flight))
		data["name"] = str(aircraft.get("name", data.flight))
		return data
	return {}


func contact_flight() -> String:
	return str(contact_data().get("flight", ""))


## Describe a stored channel without selecting, powering or listening to it.
func memory_description(radio_id: String) -> Dictionary:
	if not sets.has(radio_id):
		return {}
	var saved: Dictionary = sets[radio_id]
	var description := {"radio_id": radio_id, "type": str(saved.type),
		"frequency": float(saved.frequency), "mode": str(saved.mode), "flight": "", "callsign": ""}
	for net: Dictionary in air_nets:
		if normalize_type(str(net.set_id)) != str(saved.type) or str(net.mode) != str(saved.mode):
			continue
		if absf(float(net.frequency) - float(saved.frequency)) > tuning_tolerance:
			continue
		description.flight = str(net.flight)
		var aircraft: Dictionary = game.aircraft.get(str(net.flight), {})
		description.callsign = str(aircraft.get("callsign", net.flight))
		break
	return description


func _sync_idle_contact() -> void:
	if game.card.is_empty():
		return
	var flight := contact_flight()
	if str(game.card.get("flight", "")) != flight:
		game.card.flight = flight


func callsign(call: Dictionary = {}) -> String:
	if call.is_empty(): call = _state_view()
	var aircraft: Dictionary = game.aircraft.get(call.pending.get("flight", ""), {})
	return str(aircraft.get("callsign", "Flight")).to_upper()


func has_active_calls() -> bool:
	return not conversations.is_empty()


func active_conversations() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for call: Dictionary in conversations.values(): result.append(call)
	return result


func conversation_for_flight(flight: String) -> Dictionary:
	return conversations.get(flight, {})


## Exact channel identity, even if station power/contact is temporarily lost.
func current_conversation() -> Dictionary:
	for call: Dictionary in active_conversations():
		var packet: Dictionary = call.pending
		if active_type() == str(packet.radio_set) and str(sets[active_radio].mode) == str(packet.mode) and absf(freq - float(packet.frequency)) <= tuning_tolerance:
			return call
	return {}


func _state_view() -> Dictionary:
	var selected := current_conversation()
	if not selected.is_empty(): return selected
	if conversations.has(_last_flight): return conversations[_last_flight]
	if not conversations.is_empty(): return conversations.values()[0]
	return _fixture_state


func _pending_net(call: Dictionary) -> Dictionary:
	var packet: Dictionary = call.pending
	return {"flight": packet.flight, "set_id": packet.radio_set, "mode": packet.mode, "frequency": packet.frequency}


func _air_contact_problem(use_pending: bool = false, call: Dictionary = {}) -> String:
	if not generator_on:
		return "Station power is off."
	if not bool(sets[active_radio].power):
		return "%s is powered off." % sets[active_radio].name
	if warm < 1.0:
		return "%s valves are still warming." % sets[active_radio].name
	if freq < float(sets[active_radio].tx_min):
		return "That VHF channel is receive-only. Transmit starts at 116.000 MHz."
	if volume <= 0.01:
		return "Turn up the selected set's volume to hear the flight."
	if use_pending:
		if call.is_empty(): call = _state_view()
		var packet: Dictionary = call.pending
		if packet.is_empty(): return "No active call on this AIR channel."
		if active_type() != str(packet.radio_set):
			return "This flight is on %s. Select a radio programmed for that type." % str(packet.radio_set)
		if str(sets[active_radio].mode) != str(packet.mode):
			return "This flight requires %s mode." % str(packet.mode)
		if absf(freq - float(packet.frequency)) > tuning_tolerance or _net_signal(_pending_net(call)) < MIN_SIGNAL:
			return "Return to %s %.3f MHz for %s." % [packet.radio_set, packet.frequency, callsign(call)]
		return ""
	if not contact_data().is_empty():
		return ""
	var nearest: Dictionary = {}
	var smallest_error := INF
	for net in air_nets:
		if not _net_available(net) or str(net.set_id) != active_type():
			continue
		var error := absf(freq - float(net.frequency))
		if error < smallest_error:
			nearest = net
			smallest_error = error
	if nearest.is_empty():
		return "No available flight on this type. Program a radio for a type listed in the AIR orders."
	if smallest_error <= tuning_tolerance and str(sets[active_radio].mode) != str(nearest.mode):
		return "AIR contact requires %s mode." % str(nearest.mode)
	return "No AIR contact. Tune %s to %.3f MHz." % [nearest.set_id, nearest.frequency]


func transmit_problem() -> String:
	if game.is_tutorial() and game.targets_alive() == 0:
		return "Target destroyed. New orders are printing; wait for your next lesson."
	var problem := _air_contact_problem()
	if problem != "": return problem
	var contact := contact_data()
	if conversations.has(str(contact.flight)):
		return "%s already has an active call on this channel. Check the wall log, or cancel that call." % str(contact.callsign).to_upper()
	if not game.is_valid_grid(str(game.card.get("grid", ""))):
		return "Enter a valid target grid (000-000) on the radio."
	return ""


func transmit_card() -> bool:
	var problem := transmit_problem()
	if problem != "":
		_reject(problem)
		return false
	var contact := contact_data()
	var flight := str(contact.flight)
	game.card.flight = flight
	_next_call_id += 1
	var call := {
		"id": "%s-%d" % [flight, _next_call_id],
		"phase": Phase.IDLE, "timer": 0.0, "cleared": false,
		"go_arounds": 0, "readback_wait": 0.0,
		"pending": {
			"flight": flight, "grid": str(game.card.grid),
			"heard_grid": "", "heading": int(game.card.heading),
			"radio_set": str(contact.set_id), "mode": str(contact.mode), "frequency": float(contact.frequency),
			"radio_id": active_radio,
			"card_serial": int(game.printed_card.get("serial", 0)) if game.card_inserted else 0,
		},
	}
	conversations[flight] = call
	_last_flight = flight
	_send(call)
	return true


func _operator_call(required_phase: int = -1) -> Dictionary:
	var call := current_conversation()
	if call.is_empty():
		var problem := _air_contact_problem()
		_reject(problem if problem != "" else "No active call on this AIR channel. Tune the aircraft's channel shown in the wall log.")
		return {}
	var problem := _air_contact_problem(true, call)
	if problem != "":
		_reject(problem)
		return {}
	if required_phase >= 0 and int(call.phase) != required_phase:
		_reject("%s is not ready for that instruction. Check its latest message on the wall log." % callsign(call))
		return {}
	return call


func confirm_readback() -> void:
	var call := _operator_call(Phase.READBACK)
	if call.is_empty(): return
	if str(call.pending.get("heard_grid", "")) == "":
		_reject("Wait for the pilot's readback.")
		return
	game.consume_flight(str(call.pending.flight))
	var aircraft: Dictionary = game.aircraft.get(call.pending.flight, {})
	call.phase = Phase.INBOUND
	call.timer = float(aircraft.get("eta", 60.0))
	game.say("YOU", "%s, readback correct." % callsign(call))
	game.say(callsign(call), "Inbound. %d seconds." % int(call.timer))
	status = "%s inbound." % callsign(call)


func say_again() -> void:
	var call := _operator_call(Phase.READBACK)
	if call.is_empty(): return
	game.say("YOU", "%s, negative. Say again." % callsign(call))
	_send(call)


func clear_hot() -> void:
	var call := _operator_call(Phase.RUN_IN)
	if call.is_empty() or bool(call.cleared): return
	call.cleared = true
	game.add_exposure(game.EXPOSURE_SHORT, false)
	game.say("YOU", "%s, cleared hot." % callsign(call))
	status = "%s cleared hot. Abort is still live." % callsign(call)


func abort() -> void:
	var call := _operator_call()
	if call.is_empty(): return
	match int(call.phase):
		Phase.INBOUND, Phase.RUN_IN:
			game.add_exposure(game.EXPOSURE_SHORT, false)
			game.say("YOU", "%s, abort, abort, abort." % callsign(call))
			game.say(callsign(call), "Aborting. Returning to base.")
			status = "%s aborted. That flight has gone home." % callsign(call)
		Phase.READBACK, Phase.SENDING:
			game.say("YOU", "%s, disregard my last." % callsign(call))
			status = "%s call cancelled." % callsign(call)
	_retire_call(call, true)


func _retire_call(call: Dictionary, cancel_run: bool = false) -> void:
	if cancel_run:
		game.aircraft_run_cancelled.emit(str(call.id))
	conversations.erase(str(call.pending.flight))
	_fixture_state = {"phase": Phase.IDLE, "timer": 0.0, "pending": {}, "cleared": false, "go_arounds": 0}
	_sync_idle_contact()


func _reject(message: String) -> void:
	status = message
	game.say("RADIO", message)


func tick(delta: float) -> void:
	if generator_on:
		for id: String in sets:
			if bool(sets[id].power) and float(sets[id].warm) < 1.0:
				sets[id].warm = minf(float(sets[id].warm) + delta / WARM_TIME, 1.0)
	_sync_idle_contact()
	# Snapshot the collection: a completed/aborted call may retire during a tick.
	for call: Dictionary in active_conversations():
		_tick_call(call, delta)


func _tick_call(call: Dictionary, delta: float) -> void:
	match int(call.phase):
		Phase.SENDING:
			call.timer -= delta
			if float(call.timer) <= 0.0: _readback(call)
		Phase.READBACK:
			call.readback_wait += delta
			if float(call.readback_wait) >= READBACK_TIMEOUT:
				game.say("RADIO", "%s received no readback acknowledgement. Call expired; the aircraft is available again." % callsign(call))
				status = "%s call expired. Retune and transmit again." % callsign(call)
				_retire_call(call, true)
			elif str(call.pending.get("heard_grid", "")) == "" and _air_contact_problem(true, call) == "":
				_deliver_readback(call)
		Phase.INBOUND:
			call.timer -= delta
			if float(call.timer) <= RUN_IN_TIME: _begin_run_in(call)
		Phase.RUN_IN:
			call.timer -= delta
			if float(call.timer) <= 0.0: _end_run_in(call)


func _send(call: Dictionary) -> void:
	game.add_exposure(game.EXPOSURE_PER_TRANSMISSION, true)
	call.phase = Phase.SENDING
	call.timer = SEND_TIME
	call.readback_wait = 0.0
	call.pending.heard_grid = ""
	game.say("YOU", "%s, Tower Nine. Target grid %s. Attack heading %03d. No mark." % [callsign(call), call.pending.grid, call.pending.heading])
	status = "Transmitting to %s." % callsign(call)


func _readback(call: Dictionary) -> void:
	call.phase = Phase.READBACK
	call.readback_wait = 0.0
	if _air_contact_problem(true, call) != "":
		# The pilot waits on its own channel; another channel remains usable.
		game.say("RADIO", "%s has a readback waiting on %s %.3f MHz." % [callsign(call), call.pending.radio_set, call.pending.frequency])
		return
	_deliver_readback(call)


func _deliver_readback(call: Dictionary) -> void:
	var error_chance := 0.10 + 0.5 * (1.0 - _net_signal(_pending_net(call)))
	call.pending.heard_grid = call.pending.grid
	if game.rng.randf() < error_chance:
		call.pending.heard_grid = garble(call.pending.grid, game.rng)
	game.say(callsign(call), "Copy grid %s, heading %03d. No mark. Confirm." % [call.pending.heard_grid, call.pending.heading])
	status = "Check %s's readback against your entered target grid." % callsign(call)


func _aim(call: Dictionary) -> Vector2:
	return game.en_of_grid(str(call.pending.heard_grid))


func _begin_run_in(call: Dictionary) -> void:
	call.phase = Phase.RUN_IN
	call.cleared = false
	var aim := _aim(call)
	game.aircraft_run_started.emit(str(call.id), str(call.pending.flight), aim, float(call.pending.heading), float(call.timer))
	if _air_contact_problem(true, call) == "":
		game.say(callsign(call), "Running in, heading %03d. Request clearance." % call.pending.heading)
		status = "%s: CLEARED HOT or ABORT." % callsign(call)
	else:
		game.say("RADIO", "%s is running in. Return to %s %.3f MHz for clearance." % [callsign(call), call.pending.radio_set, call.pending.frequency])


func _end_run_in(call: Dictionary) -> void:
	if bool(call.cleared):
		game.resolve_strike(str(call.pending.flight), _aim(call), float(call.pending.heading))
		if _air_contact_problem(true, call) == "": game.say(callsign(call), "Weapons away. Off target.")
		status = "%s strike delivered. Assess it through your optics." % callsign(call)
		_retire_call(call)
	elif int(call.go_arounds) < 1:
		call.go_arounds += 1
		call.phase = Phase.INBOUND
		call.timer = GO_AROUND_TIME + RUN_IN_TIME
		if _air_contact_problem(true, call) == "": game.say(callsign(call), "No clearance. Going around.")
		status = "%s going around for one more pass." % callsign(call)
	else:
		game.say("RADIO", "%s received no clearance and has returned to base." % callsign(call))
		status = "%s has gone home." % callsign(call)
		_retire_call(call)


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
