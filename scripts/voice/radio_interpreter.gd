class_name RadioInterpreter
extends RefCounted
## A language adapter, never a source of target truth or aircraft state changes.

const ACTIONS := ["order", "correct", "confirm", "repeat", "clear", "abort", "status", "unrecognized"]
const PROCEDURE_PHASES := ["no_active_call", "sending_order", "awaiting_pilot_readback", "awaiting_readback", "inbound", "awaiting_clearance"]
const INSTRUCTIONS := """Interpret one final microphone transcript from a fictional radio-control game.
Return only the supplied schema. Identify what the player EXPLICITLY said; do not decide whether their target coordinates, plot or readback are correct.
Actions: order=new target instruction; correct=explicit correction to a previous order; confirm=explicit acknowledgement that the pilot readback is correct; repeat=request repeat/say again; clear=explicit weapons clearance ('cleared hot'); abort=explicit stop attack; status=status/radio check; unrecognized=unrelated, ambiguous or incomplete intent.
Transcription spacing, punctuation and capitalization are not changes of intent. 'Readback', 'read back' and 'read-back' mean the same thing. OVER is a radio ending, not a new instruction or a reason to ask for clarification.
'Anvil, read back correct, over' is confirm, not a correction. When procedure_phase is awaiting_readback, a direct acknowledgement such as 'Anvil, correct, over' is also confirm. This acknowledges the readback; it never clears weapons release. Outside awaiting_readback, bare 'correct' is ambiguous. 'Correction, grid ...' or an explicit replacement heading is correct, not confirm.
Confirm, repeat, clear, abort and status do not require the player to repeat target figures. Leave grid and heading null unless those fields were explicitly spoken.
Questions such as 'Is that readback correct?' or 'Confirm?' are not acknowledgements. Quoted or reported pilot words, hypothetical examples and negated acknowledgements are never confirm. 'Readback not correct' is not confirm; if no replacement figures were given, ask what needs correcting.
Never classify quoted pilot words, a question about clearance, 'not cleared', 'do not fire', hypothetical examples or negated commands as clear. A negative instruction to stop the attack is abort.
Recipient is the explicitly addressed callsign, or empty when none was spoken. Never choose a different channel based on the callsign.
Grid is exactly three easting digits, hyphen, three northing digits; preserve leading zeroes and digit order. Heading is integer 0..359. Missing fields are null. Interpret 'niner' as nine and aviation 'tree/fife' as three/five. Explicit corrections replace only the corrected field. Do not invent numbers, use a default heading, retrieve numbers from notes, or correct against a hidden target.
If competing numbers or unclear intent cannot be resolved from the speaker's explicit correction, set needs_clarification true and give a brief question without suggesting new values. Otherwise false and empty clarification.
The supplied contact is the public callsign on the selected channel; procedure_phase is the public conversation state at PTT down. These provide language context only. Preserve an explicitly different recipient exactly; never substitute the selected contact, repair a name by similarity or invent a missing recipient. Context contains no target positions or target-order figures. The game, not you, validates whether the command is allowed in that phase.
"""


static func schema() -> Dictionary:
	return {"type": "object", "additionalProperties": false,
		"required": ["action", "recipient", "grid", "heading", "needs_clarification", "clarification"],
		"properties": {
			"action": {"type": "string", "enum": ACTIONS},
			"recipient": {"type": "string"},
			"grid": {"type": ["string", "null"]},
			"heading": {"type": ["integer", "null"]},
			"needs_clarification": {"type": "boolean"},
			"clarification": {"type": "string"}}}


static func request_body(transcript: String, context: Dictionary, model: String) -> Dictionary:
	var phase := str(context.get("procedure_phase", "no_active_call"))
	if phase not in PROCEDURE_PHASES: phase = "no_active_call"
	var safe_context := {"contact": str(context.get("callsign", "")),
		"procedure_phase": phase, "call_id": str(context.get("call_id", "")), "receiver": str(context.get("receiver", ""))}
	return {"model": model, "store": false, "reasoning": {"effort": "low"},
		"max_output_tokens": 900, "instructions": INSTRUCTIONS,
		"input": JSON.stringify({"radio_context": safe_context, "transcript": transcript}),
		"text": {"format": {"type": "json_schema", "name": "radio_instruction", "strict": true, "schema": schema()}}}


static func parse_response(response: Dictionary, transcript: String) -> Dictionary:
	if str(response.get("status", "")) != "completed": return {"ok": false, "error": "The radio interpreter did not complete. Please say again."}
	var text := ""
	for item: Dictionary in response.get("output", []):
		for content: Dictionary in item.get("content", []):
			if str(content.get("type", "")) == "refusal": return {"ok": false, "error": "The radio interpreter could not process this transmission. Please rephrase it."}
			if str(content.get("type", "")) == "output_text": text += str(content.get("text", ""))
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary: return {"ok": false, "error": "The radio interpreter returned an invalid instruction. Please say again."}
	if not validate_instruction(parsed): return {"ok": false, "error": "The radio interpreter returned an invalid instruction. Please say again."}
	parsed.transcript = transcript
	return {"ok": true, "instruction": parsed, "usage": response.get("usage", {})}


static func validate_instruction(value: Dictionary) -> bool:
	for field in ["action", "recipient", "grid", "heading", "needs_clarification", "clarification"]:
		if not value.has(field): return false
	if not value.action is String or str(value.action) not in ACTIONS: return false
	if not value.recipient is String or not value.needs_clarification is bool or not value.clarification is String: return false
	if value.grid != null and not value.grid is String: return false
	if value.heading != null:
		if not (value.heading is int or value.heading is float): return false
		if float(value.heading) != floor(float(value.heading)) or int(value.heading) < 0 or int(value.heading) > 359: return false
	if value.grid != null:
		var regex := RegEx.new()
		regex.compile("^[0-9]{3}-[0-9]{3}$")
		if regex.search(str(value.grid)) == null: return false
	return value.size() == 6
