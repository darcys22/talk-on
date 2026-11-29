class_name DebriefView
extends StationView
## A stamped after-action sheet, kept separate from the working instruments.

var _result: Dictionary = {}
var _continue: Button


func _build() -> void:
	design_size = Vector2(820, 620)
	_continue = make_button("RETURN TO ATLAS", Rect2(461, 532, 299, 52), func() -> void: action_requested.emit("continue"), Color("5c6143"))
	make_button("RETRY ASSIGNMENT", Rect2(57, 540, 175, 38), func() -> void: action_requested.emit("restart"), STEEL, true)


func show_result(result: Dictionary) -> void:
	_result = result
	queue_redraw()


func _draw() -> void:
	if frame == null:
		return
	begin_panel()
	plate(Rect2(Vector2.ZERO, design_size), Color("2c3026"))
	paper(Rect2(32, 31, 756, 475))
	var training := bool(_result.get("tutorial", false))
	legend("TRAINING COMPLETE" if training else "AFTER-ACTION REPORT", Vector2(58, 83), 30, INK)
	legend("POST " + str(Game.current_post.get("number", "09")) + " / " + str(Game.mission.get("title", "")).to_upper(), Vector2(59, 114), 15, INK)
	draw_line(Vector2(58, 135), Vector2(760, 135), INK, 1)
	var lines := [
		"RESULT          " + str(_result.get("reason", "")),
		"TARGETS         %d OF %d DESTROYED" % [int(_result.get("destroyed", 0)), int(_result.get("total", 0))],
		"OWN LOSSES      %d OF %d" % [int(_result.get("friendly_losses", 0)), int(_result.get("friendlies", 0))],
		"TRANSMISSIONS   %d" % int(_result.get("transmissions", 0)),
		"SCORE           %d" % int(_result.get("score", 0)),
	]
	if training:
		lines = [
			"LESSONS         %d OF %d COMPLETE" % [int(_result.get("lessons_completed", 0)), Game.tutorial_lesson_count()],
			"PRACTICE        UNTIMED / REPEAT SORTIES",
			"TRANSMISSIONS   %d" % int(_result.get("transmissions", 0)),
			"NEXT            OPERATIONAL ASSIGNMENTS",
			"                TIME AND SORTIE LIMITS APPLY",
		]
	for i in lines.size():
		legend(lines[i], Vector2(61, 179 + i * 44), 18, INK)
	var stamp_color := GREEN.darkened(0.35) if _result.get("success", false) else RED
	draw_arc(Vector2(660, 376), 69, 0, TAU, 64, stamp_color, 3, true)
	draw_arc(Vector2(660, 376), 63, 0, TAU, 64, stamp_color, 1, true)
	centered(str(_result.get("grade", "F")), Vector2(594, 397), 132, 62, stamp_color)
	legend("FILED / " + str(Game.current_post.get("sector", "River Sector")).to_upper(), Vector2(61, 471), 14, RED)
	for p: Vector2 in [Vector2(16, 16), Vector2(804, 16), Vector2(16, 604), Vector2(804, 604)]:
		screw(p)
