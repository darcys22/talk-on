class_name ReviewPose
extends RefCounted
## Repeatable standing operator poses for tests and art captures only.


static func at_station(main: Node, id: String) -> void:
	main.ranging.stow()
	main.player.map_raised = false
	main.player.handboard_raised = false
	match id:
		"map":
			main.player.focus_at(Vector3(0, Tower.FLOOR_Y, 1.4), (main.surfaces.map as WorldSurface).global_position + Vector3(0.25, 0, 0), Player.FOV_NORMAL)
		"transmit":
			main.player.focus_at(Vector3(1.4, Tower.FLOOR_Y, -0.4), Vector3(0.5, Tower.FLOOR_Y + 1.25, 1.85), 68.0)
		"tuning":
			main.player.focus_at(Vector3(-1.3, Tower.FLOOR_Y, 1.2), Vector3(-1.3, Tower.FLOOR_Y + 1.3, 3.1), 64.0)
