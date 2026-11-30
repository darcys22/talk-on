class_name Radio
extends RefCounted
## Five channel memories, two monitored receivers and aircraft-owned conversations.
## Speech instructions enter one validated command path; references never fill orders.

signal traffic(message: Dictionary)
signal changed

enum Phase { IDLE, SENDING, READBACK, INBOUND, APPROACH, RUN_IN }

const WARM_TIME := 8.0
const SEND_TIME := 0.4
const RUN_IN_TIME := 30.0
const CUE_GRACE := 8.0
const GO_AROUND_TIME := 30.0
const READBACK_TIMEOUT := 90.0
const MIN_SIGNAL := 0.6
const RADIO_IDS := ["R1", "R2", "R3", "R4", "R5"]
const RECEIVER_IDS := ["A", "B"]
const TYPE_IDS := ["VHF", "UHF", "FM", "HF"]
const TYPE_DEFINITIONS := {
	"VHF": {"name": "VHF AM", "type": "VHF", "modes": ["AM"], "mode": "AM", "min": 108.0, "max": 151.975, "tx_min": 116.0, "step": 0.025, "frequency": 124.0},
	"UHF": {"name": "UHF AM", "type": "UHF", "modes": ["AM"], "mode": "AM", "min": 225.0, "max": 399.975, "tx_min": 225.0, "step": 0.025, "frequency": 251.0},
	"FM": {"name": "FM", "type": "FM", "modes": ["FM"], "mode": "FM", "min": 30.0, "max": 87.975, "tx_min": 30.0, "step": 0.025, "frequency": 40.0},
	"HF": {"name": "HF", "type": "HF", "modes": ["USB", "LSB", "AM"], "mode": "USB", "min": 2.0, "max": 29.999, "tx_min": 2.0, "step": 0.001, "frequency": 5.0},
}

var game: Node
var presets: Dictionary = {}
var receivers: Dictionary = {}
var program_memory := "R1"
var tx_slot := "A"
var generator_on := false
var warm := 0.0
var ground_frequency := 47.3
var tuning_tolerance := 0.0125
var air_nets: Array[Dictionary] = []
var conversations: Dictionary = {}
var drafts: Dictionary = {}
var status := "Station power is off. Program a channel and assign receiver A or B."
var _generation := 0
var _clock := 0.0
var _next_call_id := 0
var _next_sequence := 0
var _next_message_id := 0
var _held_utterance := ""
var _utterances: Dictionary = {}
var _last_applied: Dictionary = {}


func _init(owner: Node) -> void:
	game = owner
	_reset_hardware()
	game.session_stopped.connect(cancel_all)


func _reset_hardware() -> void:
	presets.clear()
	var defaults := ["VHF", "VHF", "UHF", "FM", "HF"]
	for index in RADIO_IDS.size(): presets[RADIO_IDS[index]] = TYPE_DEFINITIONS[defaults[index]].duplicate(true)
	presets.R2.frequency = 125.0
	receivers = {"A": {"preset": "R1", "volume": 0.75, "squelch": true, "rx": false},
		"B": {"preset": "R2", "volume": 0.75, "squelch": true, "rx": false}}
	program_memory = "R1"
	tx_slot = "A"
	generator_on = false
	warm = 0.0


func reset(new_air_nets: Array, new_ground_frequency: float = 47.3, new_tolerance: float = 0.0125) -> void:
	cancel_all()
	_reset_hardware()
	configure_contacts(new_air_nets, new_ground_frequency, new_tolerance)
	status = "Station power is off. Program a channel and assign receiver A or B."
	changed.emit()


func _invalidate_transmissions() -> void:
	cancel_pending_transmissions()
	drafts.clear()
	for slot: String in receivers: receivers[slot].rx = false


## Pause/focus loss must invalidate released requests as well as a held key.
func cancel_pending_transmissions() -> void:
	_generation += 1
	_held_utterance = ""
	_utterances.clear()
	_last_applied.clear()
	changed.emit()


func cancel_all() -> void:
	_invalidate_transmissions()
	for call: Dictionary in active_conversations(): game.aircraft_run_cancelled.emit(str(call.id))
	conversations.clear()
	changed.emit()


## New teaching orders retain tuning but invalidate old recordings and spoken drafts.
func configure_contacts(new_air_nets: Array, new_ground_frequency: float, new_tolerance: float) -> void:
	_invalidate_transmissions()
	ground_frequency = new_ground_frequency
	tuning_tolerance = maxf(new_tolerance, 0.0001)
	air_nets.clear()
	for net: Dictionary in new_air_nets:
		if str(net.get("flight", "")) != "" and TYPE_DEFINITIONS.has(normalize_type(str(net.get("set_id", "")))):
			var configured := net.duplicate(true)
			configured.set_id = normalize_type(str(configured.set_id))
			air_nets.append(configured)
	changed.emit()


static func normalize_type(type_id: String) -> String:
	return type_id.to_upper()


func _slot(slot: String) -> String:
	return tx_slot if slot == "" else slot.to_upper()


func _memory(memory: String) -> String:
	return program_memory if memory == "" else memory.to_upper()


func _program_locked(memory: String) -> bool:
	return is_transmitting() and str(_utterances[_held_utterance].context.preset) == memory


func select_memory(memory: String) -> bool:
	memory = memory.to_upper()
	if not presets.has(memory): return false
	program_memory = memory
	changed.emit()
	return true


func set_type(type_id: String, memory: String = "") -> bool:
	memory = _memory(memory)
	type_id = normalize_type(type_id)
	if not presets.has(memory) or not TYPE_DEFINITIONS.has(type_id) or _program_locked(memory): return false
	var previous: Dictionary = presets[memory]
	if str(previous.type) == type_id: return true
	var configured: Dictionary = TYPE_DEFINITIONS[type_id].duplicate(true)
	if str(previous.mode) in configured.modes: configured.mode = previous.mode
	if float(previous.frequency) >= float(configured.min) and float(previous.frequency) <= float(configured.max):
		configured.frequency = snappedf(float(previous.frequency), float(configured.step))
	presets[memory] = configured
	changed.emit()
	return true


func set_mode(mode: String, memory: String = "") -> bool:
	memory = _memory(memory)
	mode = mode.to_upper()
	if not presets.has(memory) or _program_locked(memory) or mode not in presets[memory].modes: return false
	presets[memory].mode = mode
	changed.emit()
	return true


func set_frequency(value: float, memory: String = "") -> bool:
	memory = _memory(memory)
	if not presets.has(memory) or not is_finite(value) or _program_locked(memory): return false
	var definition: Dictionary = presets[memory]
	definition.frequency = clampf(snappedf(value, float(definition.step)), float(definition.min), float(definition.max))
	changed.emit()
	return true


func tune(amount: float, memory: String = "") -> void:
	memory = _memory(memory)
	if presets.has(memory): set_frequency(float(presets[memory].frequency) + amount, memory)


func detune(amount: float) -> void:
	var slot_memory := str(receivers[tx_slot].preset)
	tune(amount, slot_memory)


func assign_receiver(slot: String, memory: String) -> bool:
	slot = _slot(slot)
	memory = memory.to_upper()
	if not receivers.has(slot) or not presets.has(memory): return false
	if is_transmitting() and transmitting_slot() == slot: return false
	if str(receivers[slot].preset) != memory:
		receivers[slot].preset = memory
		receivers[slot].rx = false
	changed.emit()
	return true


func select_tx(slot: String) -> bool:
	slot = _slot(slot)
	if not receivers.has(slot) or is_transmitting(): return false
	tx_slot = slot
	changed.emit()
	return true


func switch_tx() -> bool:
	return select_tx("B" if tx_slot == "A" else "A")


func set_volume(value: float, slot: String = "") -> void:
	slot = _slot(slot)
	if receivers.has(slot) and is_finite(value):
		receivers[slot].volume = clampf(value, 0.0, 1.0)
		changed.emit()


func toggle_squelch(slot: String = "") -> void:
	slot = _slot(slot)
	if receivers.has(slot):
		receivers[slot].squelch = not bool(receivers[slot].squelch)
		changed.emit()


func set_receiver_rx(slot: String, active: bool) -> void:
	if receivers.has(slot): receivers[slot].rx = active and is_ready(slot)


func toggle_generator() -> void:
	generator_on = not generator_on
	if not generator_on:
		warm = 0.0
		if is_transmitting(): cancel_transmission(_utterances[_held_utterance].context)
		for slot: String in receivers: receivers[slot].rx = false
	status = "Station power on. Receivers are warming." if generator_on else "Station power off. AIR traffic cannot be heard."
	game.say("RADIO", status)
	changed.emit()


func is_ready(slot: String = "") -> bool:
	return receivers.has(_slot(slot)) and generator_on and warm >= 1.0


func _receiver_net(slot: String) -> Dictionary:
	slot = _slot(slot)
	if not receivers.has(slot): return {}
	return presets.get(str(receivers[slot].preset), {})


func _net_signal(net: Dictionary, slot: String) -> float:
	return _definition_signal(net, _receiver_net(slot))


func _definition_signal(net: Dictionary, saved: Dictionary) -> float:
	if saved.is_empty() or str(net.get("set_id", "")) != str(saved.type) or str(net.get("mode", "")) != str(saved.mode): return 0.0
	return clampf(1.0 - absf(float(saved.frequency) - float(net.get("frequency", 0.0))) / (tuning_tolerance * 2.5), 0.0, 1.0)


func _net_available(net: Dictionary) -> bool:
	var flight := str(net.get("flight", ""))
	return game.flights_left.has(flight) or conversations.has(flight)


func signal_strength(slot: String = "") -> float:
	slot = _slot(slot)
	if not is_ready(slot): return 0.0
	return signal_strength_for_preset(str(receivers[slot].preset))


func signal_strength_for_preset(memory: String = "") -> float:
	memory = _memory(memory)
	if not generator_on or warm < 1.0 or not presets.has(memory): return 0.0
	var saved: Dictionary = presets[memory]
	var strength := 0.0
	for net: Dictionary in air_nets:
		if _net_available(net): strength = maxf(strength, _definition_signal(net, saved))
	for call: Dictionary in active_conversations(): strength = maxf(strength, _definition_signal(_pending_net(call), saved))
	if str(saved.type) == "FM":
		strength = maxf(strength, _definition_signal({"set_id": "FM", "mode": "FM", "frequency": ground_frequency}, saved))
	return strength


func contact_data(slot: String = "") -> Dictionary:
	slot = _slot(slot)
	if not is_ready(slot): return {}
	var candidates: Array[Dictionary] = air_nets.duplicate(true)
	for call: Dictionary in active_conversations(): candidates.push_front(_pending_net(call))
	for net: Dictionary in candidates:
		if not _net_available(net) or _net_signal(net, slot) < MIN_SIGNAL: continue
		var data := net.duplicate(true)
		data.radio_id = str(receivers[slot].preset)
		data.receiver = slot
		var aircraft: Dictionary = game.aircraft.get(str(data.flight), {})
		data.callsign = str(aircraft.get("callsign", data.flight))
		data.name = str(aircraft.get("name", data.flight))
		return data
	return {}


func contact_flight(slot: String = "") -> String:
	return str(contact_data(slot).get("flight", ""))


func memory_description(memory: String) -> Dictionary:
	if not presets.has(memory): return {}
	var saved: Dictionary = presets[memory]
	var description := {"radio_id": memory, "type": str(saved.type), "frequency": float(saved.frequency),
		"mode": str(saved.mode), "flight": "", "callsign": ""}
	for net: Dictionary in air_nets:
		if str(net.set_id) == str(saved.type) and str(net.mode) == str(saved.mode) and absf(float(net.frequency) - float(saved.frequency)) <= tuning_tolerance:
			description.flight = str(net.flight)
			description.callsign = str(game.aircraft.get(str(net.flight), {}).get("callsign", net.flight))
			break
	return description


## Receiver connection is independent of its loudspeaker volume.
func receiving_slots(net: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for slot: String in RECEIVER_IDS:
		if is_ready(slot) and _net_signal(net, slot) >= MIN_SIGNAL and transmitting_slot() != slot:
			result.append(slot)
	return result


func monitoring_slots(net: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for slot: String in receiving_slots(net):
		if float(receivers[slot].volume) > 0.01: result.append(slot)
	return result


func callsign(call: Dictionary) -> String:
	return str(game.aircraft.get(str(call.pending.flight), {}).get("callsign", call.pending.flight)).to_upper()


func has_active_calls() -> bool:
	return not conversations.is_empty()


func active_conversations() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for call: Dictionary in conversations.values(): result.append(call)
	return result


func conversation_for_flight(flight: String) -> Dictionary:
	return conversations.get(flight, {})


func current_conversation(slot: String = "") -> Dictionary:
	for call: Dictionary in active_conversations():
		if _net_signal(_pending_net(call), _slot(slot)) >= MIN_SIGNAL: return call
	return {}


func _pending_net(call: Dictionary) -> Dictionary:
	var packet: Dictionary = call.pending
	return {"flight": packet.flight, "set_id": packet.radio_set, "mode": packet.mode, "frequency": packet.frequency}


func is_transmitting() -> bool:
	return _held_utterance != "" and _utterances.has(_held_utterance)


func transmitting_slot() -> String:
	return str(_utterances[_held_utterance].context.receiver) if is_transmitting() else ""


func transmission_problem(slot: String = "") -> String:
	slot = _slot(slot)
	if not game.running: return "Start an assignment before using the radio."
	if not generator_on: return "Station power is off."
	if warm < 1.0: return "The receivers are still warming."
	var net := _receiver_net(slot)
	if net.is_empty(): return "Assign a stored channel to this receiver."
	if float(net.frequency) < float(net.tx_min): return "That frequency is receive-only."
	if contact_data(slot).is_empty(): return "No AIR contact on receiver %s. Check its assigned type, mode and frequency." % slot
	return ""


## Contexts are issued/stored by Radio, not constructed by an AI or network adapter.
func begin_transmission(utterance_id: String) -> Dictionary:
	if is_transmitting() or utterance_id == "" or _utterances.has(utterance_id): return {}
	var problem := transmission_problem(tx_slot)
	if problem != "":
		status = problem
		game.say("RADIO", problem)
		return {}
	var contact := contact_data(tx_slot)
	var call := conversation_for_flight(str(contact.flight))
	_next_sequence += 1
	var context := {"generation": _generation, "utterance_id": utterance_id, "sequence": _next_sequence,
		"receiver": tx_slot, "preset": str(receivers[tx_slot].preset), "flight": str(contact.flight),
		"callsign": str(contact.callsign), "type": str(contact.set_id), "mode": str(contact.mode),
		"frequency": float(contact.frequency), "call_id": str(call.get("id", "")),
		"pass": int(call.get("pass", 0)), "procedure_phase": _procedure_phase(call), "started_at": _clock}
	_utterances[utterance_id] = {"context": context.duplicate(true), "released": false, "consumed": false,
		"transcript_recorded": false, "transcript": ""}
	_held_utterance = utterance_id
	status = "Transmitting on %s / %s." % [tx_slot, str(contact.callsign).to_upper()]
	changed.emit()
	return context


## Public conversation state helps interpret short acknowledgements, never figures.
func _procedure_phase(call: Dictionary) -> String:
	if call.is_empty(): return "no_active_call"
	match int(call.phase):
		Phase.SENDING: return "sending_order"
		Phase.READBACK: return "awaiting_readback" if str(call.pending.heard_grid) != "" else "awaiting_pilot_readback"
		Phase.INBOUND: return "inbound"
		Phase.APPROACH, Phase.RUN_IN: return "awaiting_clearance"
	return "no_active_call"


func _issued_record(context: Dictionary) -> Dictionary:
	var id := str(context.get("utterance_id", ""))
	var record: Dictionary = _utterances.get(id, {})
	if record.is_empty() or record.context != context or int(context.get("generation", -1)) != _generation: return {}
	return record


func finish_transmission(context: Dictionary) -> bool:
	var record := _issued_record(context)
	if record.is_empty() or _held_utterance != str(context.utterance_id) or bool(record.consumed): return false
	record.released = true
	record.released_at = _clock
	_held_utterance = ""
	changed.emit()
	return true


func cancel_transmission(context: Dictionary) -> void:
	var id := str(context.get("utterance_id", ""))
	if _issued_record(context).is_empty(): return
	_utterances.erase(id)
	if _held_utterance == id: _held_utterance = ""
	changed.emit()


func _result(accepted: bool, code: String, message: String, context: Dictionary = {}) -> Dictionary:
	status = message
	var result := {"accepted": accepted, "code": code, "message": message}
	if not context.is_empty():
		result.flight = str(context.flight)
		result.call_id = str(context.call_id)
	return result


func _reject_instruction(context: Dictionary, code: String, message: String, reply: bool = true) -> Dictionary:
	if reply: _pilot_for_context(context, message)
	return _result(false, code, message, context)


func _utterance_problem(context: Dictionary, record: Dictionary) -> Dictionary:
	if record.is_empty(): return {"code":"stale", "message":"That recording no longer belongs to this session."}
	if bool(record.consumed): return {"code":"duplicate", "message":"That transmission has already been processed."}
	if not bool(record.released): return {"code":"recording", "message":"Release push-to-talk before processing an instruction."}
	if not game.running: return {"code":"stale", "message":"The assignment has stopped."}
	var flight := str(context.flight)
	if int(context.sequence) <= int(_last_applied.get(flight, -1)): return {"code":"stale", "message":"A newer transmission already superseded this recording."}
	var call := conversation_for_flight(flight)
	if str(call.get("id", "")) != str(context.call_id) or int(call.get("pass", 0)) != int(context.pass):
		return {"code":"stale", "message":"That aircraft conversation or approach has changed."}
	return {}


## STT finals print before interpretation, without granting command authority.
func record_transcript(context: Dictionary, transcript: String) -> bool:
	var record := _issued_record(context)
	if not _utterance_problem(context,record).is_empty(): return false
	return _record_operator_transcript(context,record,transcript)


func _record_operator_transcript(context: Dictionary, record: Dictionary, transcript: String) -> bool:
	if bool(record.transcript_recorded) or transcript.strip_edges() == "": return false
	record.transcript_recorded = true
	record.transcript = transcript
	_traffic(context,"YOU",transcript,"operator")
	return true


func submit_instruction(context: Dictionary, parsed: Dictionary) -> Dictionary:
	var record := _issued_record(context)
	var problem := _utterance_problem(context,record)
	if not problem.is_empty(): return _result(false,str(problem.code),str(problem.message))
	# Direct domain callers use this same path; a production STT final has
	# already printed and cannot be replaced with rewritten interpreter text.
	if _record_operator_transcript(context,record,str(parsed.get("transcript", ""))):
		record = _issued_record(context)
		problem = _utterance_problem(context,record)
		if not problem.is_empty(): return _result(false,str(problem.code),str(problem.message))
	record.consumed = true
	var flight := str(context.flight)
	_last_applied[flight] = int(context.sequence)
	var call := conversation_for_flight(flight)
	var recipient := str(parsed.get("recipient", "")).strip_edges().to_lower()
	if recipient != "" and recipient not in [str(context.callsign).to_lower(), flight.to_lower()]:
		return _reject_instruction(context, "recipient", "Wrong callsign for this channel. This is %s." % str(context.callsign).to_upper())
	var transcript := str(record.transcript)
	if bool(parsed.get("needs_clarification", false)):
		return _reject_instruction(context, "clarify", "Say again. " + str(parsed.get("clarification", "Transmit the grid and attack heading clearly.")).left(180))
	var action := str(parsed.get("action", "unrecognized"))
	if action in ["confirm", "clear", "abort"] and not _explicit_action(action, transcript, context, call):
		var message := "Readback acknowledgement unclear. Say 'readback correct', 'say again', or send a correction." if action == "confirm" else "Say again your instruction explicitly."
		return _reject_instruction(context, "ambiguous", message)
	match action:
		"order", "correct": return _order_instruction(context, parsed, action == "correct")
		"confirm": return _confirm(context, call)
		"repeat": return _repeat(context, call)
		"clear": return _clear(context, call)
		"abort": return _abort(context, call)
		"status":
			var text := str(call.get("last_pilot_text", "Ready for your target grid and attack heading."))
			_pilot_for_context(context, text, 0, call)
			return _result(true, "status", text, context)
	return _reject_instruction(context, "unrecognized", "Say again. Send a target order, correction, readback confirmation, clearance or abort.")


## Critical verbs need direct, unquoted evidence as well as an interpreted action.
func _explicit_action(action: String, transcript: String, context: Dictionary, call: Dictionary) -> bool:
	if "?" in transcript or '"' in transcript or "“" in transcript or "”" in transcript: return false
	var words := _speech_words(transcript)
	var reported := RegEx.new()
	reported.compile("\\b(if|whether|quote|quoted)\\b|\\b(he|she|they|pilot)\\s+(said|says)\\b")
	if words == "" or reported.search(words) != null: return false
	var negation := RegEx.new()
	if action == "abort":
		# 'Do not fire' is an explicit stop command, whereas 'do not abort'
		# negates that stop. Treating all negative words alike would miss it.
		negation.compile("\\b(not|never|don't|dont)\\s+(abort|cancel|stop|cease|disregard|hold)\\b|\\bno abort\\b")
	else:
		negation.compile("\\b(not|never|negative|don't|dont|withhold|uncleared|hold)\\b|\\bno\\s+(clear|cleared|affirm)")
	if negation.search(words) != null: return false
	# A short answer has meaning only after this aircraft delivered its readback.
	# Do not let 'correct grid ...' or a question become a confirmation.
	if action == "confirm" and str(context.procedure_phase) == "awaiting_readback" and not call.is_empty() and int(call.phase) == Phase.READBACK and str(call.pending.heard_grid) != "":
		var acknowledgement := words
		var contact := _speech_words(str(context.callsign))
		if contact != "" and acknowledgement.begins_with(contact + " "): acknowledgement = acknowledgement.trim_prefix(contact + " ")
		if acknowledgement in ["correct", "correct over", "correct out"]: return true
	var phrases := {"clear": "\\b(clear(?:ed)? hot|cleared to engage)\\b",
		"confirm": "\\b(read ?back (?:is )?correct|affirm(?:ative)?|confirmed|confirm read ?back|that(?:'s| is) correct)\\b",
		"abort": "\\b(abort|cancel (?:the |that )?(?:attack|mission|strike)|stop (?:the |that )?attack|disregard|hold (?:your )?fire|cease fire|do not (?:fire|release|attack)|don't (?:fire|release|attack))\\b"}
	if not phrases.has(action): return false
	var positive := RegEx.new()
	positive.compile(str(phrases[action]))
	return positive.search(words) != null


## Normalise command-word boundaries only; the recorded transcript stays verbatim.
static func _speech_words(transcript: String) -> String:
	var separators := RegEx.new()
	separators.compile("[^a-z0-9']+")
	return separators.sub(transcript.to_lower().replace("’", "'"), " ", true).strip_edges()


func _order_instruction(context: Dictionary, parsed: Dictionary, correction: bool) -> Dictionary:
	var flight := str(context.flight)
	var call := conversation_for_flight(flight)
	if not correction and not call.is_empty(): return _reject_instruction(context, "busy", "An order is already active. Send a correction or finish this call.")
	if correction and not call.is_empty() and int(call.phase) not in [Phase.SENDING, Phase.READBACK]:
		return _reject_instruction(context, "phase", "The aircraft has already dispatched. Abort before sending a replacement target.")
	if game.targets_alive() == 0:
		return _reject_instruction(context, "complete", "All targets are resolved. Await the new orders or assignment report.")
	var grid: Variant = parsed.get("grid", null)
	var heading: Variant = parsed.get("heading", null)
	if grid != null and (not grid is String or not game.is_valid_grid(str(grid))):
		return _reject_instruction(context, "grid", "Say a six-digit grid, easting then northing, including leading zeroes.")
	if heading != null and (not (heading is int or heading is float) or not is_finite(float(heading)) or float(heading) != floor(float(heading)) or int(heading) < 0 or int(heading) > 359):
		return _reject_instruction(context, "heading", "Say an attack heading from zero zero zero through three five nine.")
	var draft: Dictionary = drafts.get(flight, {}).duplicate(true)
	if not call.is_empty(): draft = {"grid": str(call.pending.grid), "heading": int(call.pending.heading)}
	if grid != null: draft.grid = str(grid)
	if heading != null: draft.heading = int(heading)
	drafts[flight] = draft
	if not draft.has("grid") or not draft.has("heading"):
		var request := "Send target grid." if not draft.has("grid") else "Send attack heading."
		_pilot_for_context(context, request)
		return _result(true, "incomplete", request, context)
	if call.is_empty():
		_next_call_id += 1
		call = {"id": "%s-%d" % [flight, _next_call_id], "phase": Phase.SENDING, "timer": SEND_TIME,
			"pass": 0, "cleared": false, "go_arounds": 0, "readback_wait": 0.0, "last_pilot_text": "",
			"pending": {"flight": flight, "grid": str(draft.grid), "heard_grid": "", "heading": int(draft.heading),
				"radio_set": str(context.type), "mode": str(context.mode), "frequency": float(context.frequency),
				"radio_id": str(context.preset)}}
		conversations[flight] = call
	else:
		call.pending.grid = str(draft.grid)
		call.pending.heading = int(draft.heading)
		call.pending.heard_grid = ""
		call.phase = Phase.SENDING
		call.timer = SEND_TIME
		call.readback_wait = 0.0
	# Once complete, the call's frozen packet is the sole authority. Do not
	# carry a completed target into a later sortie as an implicit default.
	drafts.erase(flight)
	game.add_exposure(game.EXPOSURE_PER_TRANSMISSION, true)
	return _result(true, "order", "%s received the target order. Check its readback." % callsign(call), context)


func _confirm(context: Dictionary, call: Dictionary) -> Dictionary:
	if call.is_empty() or int(call.phase) != Phase.READBACK or str(call.pending.heard_grid) == "":
		return _reject_instruction(context, "phase", "Wait for the pilot's target readback before confirming.")
	game.consume_flight(str(call.pending.flight))
	call.phase = Phase.INBOUND
	call.timer = float(game.aircraft.get(str(call.pending.flight), {}).get("eta", 60.0))
	call.inbound_until = _clock + float(call.timer)
	_emit_pilot(call, "Inbound. %d seconds." % int(call.timer))
	return _result(true, "confirmed", "%s inbound." % callsign(call), context)


func _repeat(context: Dictionary, call: Dictionary) -> Dictionary:
	if call.is_empty(): return _reject_instruction(context, "phase", "No active order. Send target grid and attack heading.")
	var text := str(call.get("last_pilot_text", ""))
	if text == "": text = "Stand by for readback."
	_pilot_for_context(context, text, 0, call)
	return _result(true, "repeated", text, context)


func _clear(context: Dictionary, call: Dictionary) -> Dictionary:
	if call.is_empty() or int(call.phase) not in [Phase.APPROACH, Phase.RUN_IN] or float(call.timer) <= 0.0:
		return _reject_instruction(context, "phase", "Clearance requires the current approach. Await the pilot's request.")
	if int(call.phase) == Phase.APPROACH: _begin_run_in(call)
	if bool(call.cleared): return _result(true, "already_cleared", "Clearance already received for this pass.", context)
	call.cleared = true
	game.add_exposure(game.EXPOSURE_SHORT, false)
	_emit_pilot(call, "Cleared hot, continuing attack.", 2)
	return _result(true, "cleared", "%s cleared hot. Abort remains available before release." % callsign(call), context)


func _abort(context: Dictionary, call: Dictionary) -> Dictionary:
	if call.is_empty(): return _reject_instruction(context, "phase", "No active aircraft order on this channel.")
	game.add_exposure(game.EXPOSURE_SHORT, false)
	_emit_pilot(call, "Aborting. Returning to base." if int(call.phase) in [Phase.INBOUND, Phase.APPROACH, Phase.RUN_IN] else "Order cancelled.", 3, true)
	_retire_call(call, true)
	drafts.erase(str(context.flight))
	return _result(true, "aborted", "%s order cancelled." % str(context.callsign).to_upper(), context)


func _traffic(context: Dictionary, speaker: String, text: String, kind: String, priority: int = 0, call: Dictionary = {}, terminal: bool = false) -> String:
	_next_message_id += 1
	if call.is_empty(): call = conversation_for_flight(str(context.flight))
	var net := {"flight": str(context.flight), "set_id": str(context.type), "mode": str(context.mode), "frequency": float(context.frequency)}
	var id := "radio-%d-%d" % [_generation, _next_message_id]
	traffic.emit({"id": id, "session": _generation, "flight": str(context.flight),
		"call_id": str(call.get("id", context.get("call_id", ""))), "pass": int(call.get("pass", context.get("pass", 0))),
		"channel": net, "speaker": speaker, "text": text, "kind": kind, "priority": priority,
		"phase": int(call.get("phase", -1)), "revision": int(call.get("voice_revision", 0)),
		"sequence": int(context.get("sequence", 0)), "terminal": terminal, "expires_at": _clock + 15.0,
		"receivers": receiving_slots(net), "created_at": _clock})
	return id


func _pilot_for_context(context: Dictionary, text: String, priority: int = 0, call: Dictionary = {}, terminal: bool = false) -> String:
	return _traffic(context, str(context.callsign).to_upper(), text, "pilot", priority, call, terminal)


func _emit_pilot(call: Dictionary, text: String, priority: int = 0, terminal: bool = false) -> String:
	call.last_pilot_text = text
	call.voice_revision = int(call.get("voice_revision", 0)) + 1
	var packet: Dictionary = call.pending
	return _pilot_for_context({"flight": packet.flight, "callsign": callsign(call), "type": packet.radio_set,
		"mode": packet.mode, "frequency": packet.frequency, "call_id": call.id, "pass": int(call.pass)}, text, priority, call, terminal)


## Playback checks this before synthesis/play and while a queued voice is active.
## Final acknowledgements remain briefly valid after their call retires.
func is_message_current(message: Dictionary) -> bool:
	if int(message.get("session", -1)) != _generation or not game.running or _clock > float(message.get("expires_at", 0.0)): return false
	var net: Dictionary = message.get("channel", {})
	if receiving_slots(net).is_empty(): return false
	if bool(message.get("terminal", false)): return true
	var call := conversation_for_flight(str(message.get("flight", "")))
	if str(message.get("call_id", "")) == "":
		return call.is_empty() and int(message.get("sequence", 0)) >= int(_last_applied.get(str(message.get("flight", "")), 0))
	return not call.is_empty() and str(call.id) == str(message.call_id) and int(call.pass) == int(message.get("pass", -1)) and int(call.phase) == int(message.get("phase", -1)) and int(call.get("voice_revision", 0)) == int(message.get("revision", -1))


func _retire_call(call: Dictionary, cancel_run: bool = false) -> void:
	if cancel_run: game.aircraft_run_cancelled.emit(str(call.id))
	var flight := str(call.pending.flight)
	conversations.erase(flight)
	drafts.erase(flight)


func tick(delta: float) -> void:
	_clock += delta
	if generator_on: warm = minf(warm + delta / WARM_TIME, 1.0)
	for call: Dictionary in active_conversations(): _tick_call(call, delta)
	# Old callbacks also contain the sequence, so evicted records cannot be replayed.
	if _utterances.size() > 96:
		for id: String in _utterances.keys():
			if _utterances.size() <= 64: break
			if bool(_utterances[id].consumed): _utterances.erase(id)


func _tick_call(call: Dictionary, delta: float) -> void:
	match int(call.phase):
		Phase.SENDING:
			call.timer -= delta
			if float(call.timer) <= 0.0:
				call.phase = Phase.READBACK
				call.readback_wait = 0.0
				_deliver_readback(call)
		Phase.READBACK:
			call.readback_wait += delta
			if float(call.readback_wait) >= READBACK_TIMEOUT:
				game.say("RADIO", "%s received no readback acknowledgement. Call expired." % callsign(call))
				_retire_call(call, true)
			elif str(call.pending.heard_grid) == "": _deliver_readback(call)
		Phase.INBOUND:
			call.timer = float(call.inbound_until) - _clock
			if float(call.timer) <= RUN_IN_TIME:
				_request_approach(call)
				if _clock >= float(call.cue_deadline): _begin_run_in(call)
		Phase.APPROACH:
			call.cue_wait = _clock - float(call.approach_at)
			if _clock >= float(call.cue_deadline): _begin_run_in(call)
		Phase.RUN_IN:
			call.timer = float(call.release_at) - _clock
			if float(call.timer) <= 0.0: _end_run_in(call)


func _deliver_readback(call: Dictionary) -> void:
	var slots := monitoring_slots(_pending_net(call))
	if slots.is_empty(): return
	var strength := 0.0
	for slot: String in slots: strength = maxf(strength, _net_signal(_pending_net(call), slot))
	call.pending.heard_grid = call.pending.grid
	if game.rng.randf() < 0.10 + 0.5 * (1.0 - strength): call.pending.heard_grid = garble(str(call.pending.grid), game.rng)
	_emit_pilot(call, "Copy grid %s, heading %03d. No mark. Confirm readback." % [call.pending.heard_grid, call.pending.heading])


func _aim(call: Dictionary) -> Vector2:
	return game.en_of_grid(str(call.pending.heard_grid))


func _request_approach(call: Dictionary) -> void:
	call.phase = Phase.APPROACH
	call.pass += 1
	call.cleared = false
	call.approach_at = float(call.inbound_until) - RUN_IN_TIME
	call.cue_deadline = float(call.approach_at) + CUE_GRACE
	call.cue_wait = maxf(_clock - float(call.approach_at), 0.0)
	call.cue_id = _emit_pilot(call, "Running in, heading %03d. Request clearance." % call.pending.heading, 1)
	# The bounded allowance also covers a missing provider, muted receiver or
	# an off-net operator. Neither networking nor playback can freeze a flight.


## Called when this identified cue finishes on air; never extends its 8s cap.
func speech_delivered(message_id: String) -> void:
	for call: Dictionary in active_conversations():
		if int(call.phase) == Phase.APPROACH and str(call.get("cue_id", "")) == message_id:
			_begin_run_in(call)
			return


func _begin_run_in(call: Dictionary) -> void:
	call.phase = Phase.RUN_IN
	call.release_at = minf(_clock, float(call.cue_deadline)) + RUN_IN_TIME
	call.timer = float(call.release_at) - _clock
	if float(call.timer) <= 0.0:
		_end_run_in(call)
		return
	game.aircraft_run_started.emit(str(call.id), str(call.pending.flight), _aim(call), float(call.pending.heading), float(call.timer))
	status = "%s requests clearance. Speak CLEARED HOT or ABORT on its channel." % callsign(call)


func _end_run_in(call: Dictionary) -> void:
	if bool(call.cleared):
		game.resolve_strike(str(call.pending.flight), _aim(call), float(call.pending.heading))
		_emit_pilot(call, "Weapons away. Off target.", 1, true)
		_retire_call(call)
	elif int(call.go_arounds) < 1:
		call.go_arounds += 1
		call.phase = Phase.INBOUND
		call.timer = GO_AROUND_TIME + RUN_IN_TIME
		call.inbound_until = _clock + float(call.timer)
		_emit_pilot(call, "No clearance. Going around.")
		game.aircraft_run_cancelled.emit(str(call.id))
	else:
		_emit_pilot(call, "No clearance. Returning to base.", 1, true)
		_retire_call(call, true)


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
