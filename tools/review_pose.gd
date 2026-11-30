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
			var table: Node3D = main.tower.map_table_model
			var paper: WorldSurface = main.surfaces.map
			main.player.focus_at(table.to_global(Vector3(0,0,3.0)),paper.global_position + paper.global_basis.x*.45,Player.FOV_NORMAL)
		"transmit":
			main.player.focus_at(Vector3(3.40, Tower.FLOOR_Y, -0.10), Vector3(3.40, Tower.FLOOR_Y + 1.40, 1.65), 66.0)
		"tuning":
			main.player.focus_at(Vector3(-0.05, Tower.FLOOR_Y, 2.80), Vector3(1.76, Tower.FLOOR_Y + 1.38, 2.80), 68.0)
		"printer":
			var printer: Node3D = main.tower.card_printer_model
			main.player.focus_at(printer.to_global(Vector3(0,0,1.7)),printer.to_global(Vector3(0,1.15,.34)),Player.FOV_NORMAL)
