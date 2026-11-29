class_name TestSession
extends RefCounted
## Deterministic fixture setup through the same assignment entry point as play.

const MISSION_IDS := ["first_light", "crossroads", "danger_close"]
const SEED := 9022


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
