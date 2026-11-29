class_name ReviewPose
extends RefCounted
## Repeatable standing operator poses for tests and art captures only.


static func at_station(main: Node, id: String) -> void:
	main.ranging.stow()
	main.player.map_raised = false
	main.player.watch_raised = false
	main.player.handboard_raised = false
	match id:
		"map":
			main.player.focus_at(Vector3(-0.45, Tower.FLOOR_Y, 3.60), (main.surfaces.map as WorldSurface).global_position + Vector3(0.10, 0, 0), Player.FOV_NORMAL)
		"transmit":
			main.player.focus_at(Vector3(3.40, Tower.FLOOR_Y, -0.10), Vector3(3.40, Tower.FLOOR_Y + 1.40, 1.65), 66.0)
		"tuning":
			main.player.focus_at(Vector3(-0.05, Tower.FLOOR_Y, 2.80), Vector3(1.76, Tower.FLOOR_Y + 1.38, 2.80), 68.0)
