extends Node
## Render the real game from repeatable art-review cameras.
## godot --path . --rendering-method gl_compatibility --resolution 1440x900 \
##   res://tools/capture_art.tscn -- --output-dir=/tmp/talk-on-art

const VIEWS := {
	"tower": [Vector3(4.4, 32.6, -2.8), Vector3(-0.7, 31.5, 2.0), 76.0],
	"radio": [Vector3(3.4, 31.8, 0.0), Vector3(3.4, 31.25, 1.85), 68.0],
	"receiver_side": [Vector3(0.4, 31.8, 2.85), Vector3(1.95, 31.35, 2.85), 66.0],
	"teleprinter": [Vector3(-2.4, 32.4, 1.0), Vector3(-3.05, 32.0, 3.5), 60.0],
	"radio_log": [Vector3(1.0, 32.1, 1.0), Vector3(0, 31.75, 3.6), 62.0],
	"card_printer": [Vector3(-3.7, 31.7, 1.2), Vector3(-4.65, 31.1, 2.8), 58.0],
	"clock": [Vector3(0, 32.75, 1.8), Vector3(0, 32.88, 3.82), 30.0],
	"map": [Vector3(-0.6, 32.3, 1.8), Vector3(0, 31.47, -1.1), 64.0],
	"wind": [Vector3(-3.6, 32.6, -1.5), Vector3(-5.42, 32.97, -1.6), 54.0],
	"valley": [Vector3(-1100, 480, 360), Vector3(150, 0, -1200), 62.0],
	"church": [Vector3(-642, 28, -1440), Vector3(-600, 15, -1500), 55.0],
	"barn": [Vector3(335, 20, -955), Vector3(300, 7, -1000), 55.0],
	"bridge": [Vector3(44, 14, -1150), Vector3(0, 3, -1200), 65.0],
	"water_tower": [Vector3(948, 26, -1640), Vector3(900, 16, -1700), 58.0],
	"factory": [Vector3(-1170, 33, -834), Vector3(-1080, 16, -900), 66.0],
	"vehicles": [Vector3(499, 8, -982), Vector3(510, 1.8, -1010), 60.0],
	"tanks": [Vector3(4, 8, -811), Vector3(25, 1.5, -860), 55.0, 1],
	"aircraft": [Vector3(14, 47, 16), Vector3(0, 40, 0), 58.0],
}


func _ready() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var tree := get_tree()
	var output_dir := "/tmp/talk-on-art"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output-dir="):
			output_dir = arg.trim_prefix("--output-dir=")
	if DirAccess.make_dir_recursive_absolute(output_dir) != OK:
		push_error("Cannot create art-review output directory: " + output_dir)
		tree.quit(1)
		return
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.voice_persistent = false
	tree.root.add_child(main)
	await tree.process_frame
	TestSession.start(0, main)
	main.set_mode("walk")
	Game.paused = true
	main.player.active = false
	main.player.hide()
	main.valley.set_process(false)
	main.hud.hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var camera := Camera3D.new()
	camera.near = 0.05
	camera.far = 9000.0
	tree.root.add_child(camera)
	camera.make_current()
	for view_name: String in VIEWS:
		var view: Array = VIEWS[view_name]
		if view.size() > 3:
			TestSession.start(view[3], main)
			Game.paused = true
			main.player.active = false
			main.hud.hide()
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			camera.make_current()
		if view_name == "aircraft":
			Game.aircraft_run_started.emit("art-aircraft", "fighter", Vector2.ZERO, 0.0, 2.0)
			var aircraft: Node3D = (main.valley.get("_planes") as Dictionary)["art-aircraft"].model
			aircraft.position = Vector3(0, 40, 0)
			aircraft.rotation = Vector3.ZERO
			aircraft.show()
		camera.position = view[0]
		camera.look_at(view[1])
		camera.fov = view[2]
		# Let shadows and environment reflections settle before reading pixels.
		for frame in 8:
			await tree.process_frame
		await RenderingServer.frame_post_draw
		var path := output_dir.path_join(view_name + ".png")
		if tree.root.get_texture().get_image().save_png(path) != OK:
			push_error("Could not save art-review image: " + path)
			tree.quit(1)
			return
		print("ART REVIEW: " + path)
		print("ART STATS: %s | draw calls %d | visible objects %d | primitives %d" % [
			view_name,
			int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		])
	print("ART REVIEW COMPLETE")
	await Sound.shutdown()
	tree.quit(0)
