class_name TitleView
extends StationView
## Field-station briefing, with mouse-driven entry.


func _build() -> void:
	design_size = Vector2(1000, 650)
	var start := make_button("TAKE YOUR POST", Rect2(624, 539, 320, 66), func() -> void: action_requested.emit("start"), Color("725933"))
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
	legend("Alone above the valley. Every call carries a consequence.", Vector2(67, 232), 15, INK)
	draw_line(Vector2(68, 249), Vector2(916, 249), Color("8f815f"), 1)
	var work := [
		"01  Read the orders on the wall.",
		"02  Read your compass. Measure the range.",
		"03  Draw a line; copy its bearing and range.",
		"04  Tune the channel; enter grid at the desk.",
		"05  Transmit, check readback, clear the run-in.",
	]
	for i in work.size():
		legend(work[i], Vector2(67, 286 + i * 36), 16, INK)
	var controls := [
		"W A S D walk   RIGHT DRAG look",
		"M held map   T plotting table",
		"C compass   TAB notes   B binoculars",
		"F rangefinder   V sight   P tripod",
		"R transmit desk   U radio tuner",
		"Click readings to jot them down.",
		"Right-click a note to erase it.",
	]
	for i in controls.size():
		legend(controls[i], Vector2(552, 280 + i * 30), 13, INK)
	legend("KEEP TRANSMISSIONS SHORT.", Vector2(69, 478), 16, RED)
	legend("THE SET WARMS UP. THE AIRCRAFT TAKES TIME. THE ENEMY LISTENS.", Vector2(226, 630), 11, BRASS.lightened(0.45))
	for p: Vector2 in [Vector2(16, 16), Vector2(984, 16), Vector2(16, 634), Vector2(984, 634)]:
		screw(p)
