class_name PauseView
extends StationView


func _build() -> void:
	design_size = Vector2(590, 510)
	make_button("RETURN TO THE TOWER", Rect2(66, 183, 458, 56), func() -> void: action_requested.emit("resume"), Color("4a5942"))
	make_button("RESTART THIS MISSION", Rect2(66, 262, 458, 50), func() -> void: action_requested.emit("restart"), STEEL, true)
	var leave := make_button("RETURN TO ATLAS", Rect2(66, 334, 458, 45), func() -> void: action_requested.emit("quit"), Color("513d31"), true)
	leave.name = "LeavePostButton"
	var voice := make_button("VOICE SETTINGS", Rect2(66, 400, 458, 40), func() -> void: action_requested.emit("voice_settings"), STEEL, true)
	voice.name = "PauseVoiceSettingsButton"


func _draw() -> void:
	if frame == null:
		return
	begin_panel()
	plate(Rect2(Vector2.ZERO, design_size), Color("253128"))
	centered("POST SECURED", Vector2(45, 90), 500, 34, PAPER)
	centered("The mission clock is stopped.", Vector2(45, 124), 500, 14, BRASS.lightened(0.5))
	draw_line(Vector2(66, 148), Vector2(524, 148), BRASS, 2)
	centered("POST " + str(Game.current_post.get("number", "09")) + "  /  STAND BY", Vector2(66, 477), 458, 12, BRASS.lightened(0.4))
	for p: Vector2 in [Vector2(17, 17), Vector2(573, 17), Vector2(17, 493), Vector2(573, 493)]:
		screw(p)
