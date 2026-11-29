class_name TitleView
extends StationView
## Field-station briefing, with mouse-driven entry.


func _build() -> void:
	design_size = Vector2(1000, 650)
	var start := make_button("START TRAINING", Rect2(624, 539, 320, 66), func() -> void: action_requested.emit("start"), Color("725933"))
	start.name = "StartButton"
	make_button("EXIT", Rect2(42, 560, 130, 40), func() -> void: action_requested.emit("quit"), STEEL, true)


func _draw() -> void:
	if frame == null:
		return
	begin_panel()
	plate(Rect2(Vector2.ZERO, design_size), Color("253128"), 8)
	draw_string(display_font(), Vector2(39, 95), "TALK-ON", HORIZONTAL_ALIGNMENT_LEFT, -1, 77, PAPER)
	legend("TOWER NINE  /  FORWARD AIR CONTROL", Vector2(45, 120), 14, BRASS.lightened(0.45))
	plate(Rect2(707, 31, 239, 82), Color("172219"), 3)
	centered("POST 09", Vector2(717, 67), 219, 27, AMBER)
	centered("RIVER SECTOR", Vector2(717, 90), 219, 12, PAPER.darkened(0.1))
	draw_line(Vector2(39, 143), Vector2(947, 143), BRASS, 3)
	paper(Rect2(41, 166, 904, 337))
	legend("OPERATOR'S BRIEF", Vector2(66, 205), 25, INK)
	legend("Untimed training. Learn at your pace; new targets follow each lesson.", Vector2(67, 232), 15, INK)
	draw_line(Vector2(68, 249), Vector2(916, 249), Color("8f815f"), 1)
	var work := [
		"01  Read orders; note clock and AIR frequency.",
		"02  Walk upstairs; place the RF for ranging.",
		"03  Leave the sight; note bearing and range.",
		"04  Drag a bearing line and circle; mark the fix.",
		"05  Tune radio; enter grid; key the handset.",
		"06  Read WALL LOG; confirm; CLEARED HOT.",
	]
	for i in work.size():
		legend(work[i], Vector2(67, 280 + i * 34), 16, INK)
	var controls := [
		"W A S D walk / RIGHT DRAG look",
		"Hold LEFT + pull wheels",
		"B binoculars / C sighting compass",
		"R carry RF / enter or leave placed RF",
		"P place + view / pick up RF",
		"M map / TAB notes / Q wristwatch",
		"Wrong readback? REPEAT. ABORT cancels.",
	]
	for i in controls.size():
		legend(controls[i], Vector2(552, 280 + i * 30), 13, INK)
	legend("KEEP TRANSMISSIONS SHORT.", Vector2(69, 478), 16, RED)
	legend("NO TRAINING DEADLINE. NEW TARGETS PRINT AFTER EACH LESSON.", Vector2(226, 630), 11, BRASS.lightened(0.45))
	for p: Vector2 in [Vector2(16, 16), Vector2(984, 16), Vector2(16, 634), Vector2(984, 634)]:
		screw(p)
