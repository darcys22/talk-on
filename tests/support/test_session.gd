class_name TestSession
extends RefCounted
## Deterministic fixture setup through the same assignment entry point as play.

const MISSION_IDS := ["first_light", "crossroads", "danger_close"]
const SEED := 9022
static var _utterance := 0


static func start(index: int = 0, main: Node = null) -> bool:
	Game.campaign.configure_profile("", false)
	index = clampi(index, 0, MISSION_IDS.size() - 1)
	for prior in index:
		var result := {"success": true, "score": 100, "grade": "A"}
		if prior == 0:
			result.reason = "Training complete"
			result.lessons_completed = 3
		Game.campaign.record_result("post09", MISSION_IDS[prior], result)
	var started: bool
	if main == null:
		started = Game.start_assignment("post09", MISSION_IDS[index], SEED)
		Game.paused = true
	else:
		started = main.start_assignment("post09", MISSION_IDS[index], SEED)
	return started


## Program a real stored channel and assign it to one of the two receivers.
static func program_air(radio: Radio, slot: String = "A", net_index: int = 0, preset: String = "R1") -> void:
	var net: Dictionary = radio.air_nets[net_index]
	radio.select_memory(preset)
	radio.set_type(str(net.set_id), preset)
	radio.set_mode(str(net.mode), preset)
	radio.set_frequency(float(net.frequency), preset)
	radio.assign_receiver(slot, preset)
	radio.select_tx(slot)
	if not radio.generator_on: radio.toggle_generator()
	if radio.warm < 1.0: radio.tick(Radio.WARM_TIME * (1.0 - radio.warm) + 0.01)


## Exercise the production press/release and instruction path with a known transcript.
static func instruct(radio: Radio, action: String = "order", grid: Variant = null, heading: Variant = null, slot: String = "", recipient: String = "") -> Dictionary:
	if slot != "": radio.select_tx(slot)
	_utterance += 1
	var context := radio.begin_transmission("fixture-%d" % _utterance)
	if context.is_empty(): return {"accepted": false, "code": "unavailable", "message": radio.status}
	if not radio.finish_transmission(context): return {"accepted": false, "code": "cancelled", "message": radio.status}
	var phrase := "Target grid %s, attack heading %s." % [str(grid), str(heading)]
	match action:
		"confirm": phrase = "Readback correct."
		"repeat": phrase = "Say again."
		"clear": phrase = "Cleared hot."
		"abort": phrase = "Abort, abort, abort."
		"status": phrase = "Say status."
		"correct": phrase = "Correction, grid %s, attack heading %s." % [str(grid), str(heading)]
	return radio.submit_instruction(context, {"action": action, "recipient": recipient, "grid": grid,
		"heading": heading, "needs_clarification": false, "clarification": "", "transcript": phrase})
