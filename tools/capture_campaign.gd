extends Node
## Render atlas, assignment geography and north-up regional charts from real scenes.

var _main: Node
var _output := "/tmp/talk-on-campaign-review"
var _suffix := ""
var _muted := false


func _ready() -> void:
	_capture.call_deferred()


func _capture() -> void:
	_muted = Sound.is_muted()
	Game.campaign.configure_profile("", false)
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output-dir="): _output = argument.trim_prefix("--output-dir=")
	if DirAccess.make_dir_recursive_absolute(_output) != OK:
		push_error("Cannot create campaign review directory.")
		get_tree().quit(1)
		return
	_main = load("res://scenes/main.tscn").instantiate()
	_main.voice_persistent = false
	get_tree().root.add_child(_main)
	await get_tree().process_frame
	var home := _main.views.title as TitleView
	for dimensions: Vector2i in [Vector2i(1440, 900), Vector2i(960, 600)]:
		get_window().size = dimensions
		get_window().content_scale_size = dimensions
		_suffix = "_%dx%d" % [dimensions.x, dimensions.y]
		Game.campaign.configure_profile("", false)
		_main.set_mode("title")
		home.select_post("post09")
		await _save("00_atlas_first_light")
		home.select_post("post14")
		await _save("01_locked_quarry_dossier")
		home._guide.show()
		await _save("01b_operator_guide")
		home._guide.hide()
		Game.campaign.record_result("post09", "first_light", {"success": true, "reason": "Training complete", "lessons_completed": 3, "score": 100, "grade": "OK"})
		home.select_post("post14")
		await _save("02_unlocked_quarry_dossier")
		home.select_post("post22")
		await _save("03_estuary_dossier")
		home.select_post("random")
		await _save("04_generated_assignment_dossier")
		for post_id: String in ["post09", "post14", "post22"]:
			var missions := Game.campaign.missions_for(post_id)
			if not _main.start_assignment(post_id, str(missions[0].id), 9022):
				push_error("Campaign capture cannot launch " + post_id)
				get_tree().quit(1)
				return
			Sound.set_muted(true, false)
			_main.valley.set_process(false)
			await _save("10_" + post_id + "_room")
			var at: Vector3 = _main.tower.post_to_world(Vector3(-0.45, Tower.FLOOR_Y, 3.60))
			var target: Vector3 = (_main.surfaces.map as WorldSurface).global_position + _main.tower.global_basis.x * 0.1
			_main.player.focus_at(at, target, Player.FOV_NORMAL)
			await _save("11_" + post_id + "_regional_chart")
			_main.player.reset_post()
			_walk_roof()
			_main.player.look_heading(Game.post_heading + 24.0, -2.0)
			_main._open_tool("compass")
			_main.player._process(1.0)
			await _save("12_" + post_id + "_roof_and_compass")
			_main._open_tool("compass")
		for seed in [81427, 91633]:
			if not _main.start_assignment("random", "random", seed):
				push_error("Generated review assignment failed.")
				get_tree().quit(1)
				return
			Sound.set_muted(true, false)
			_main.player.reset_post()
			_walk_roof()
			_main.player.look_heading(Game.post_heading + 24.0, -2.0)
			_main._open_tool("compass")
			_main.player._process(1.0)
			await _save("20_random_%d_roof" % seed)
			_main._open_tool("compass")
		Game.leave_assignment()
	Sound.set_muted(_muted, false)
	await Sound.shutdown()
	print("CAMPAIGN REVIEW COMPLETE")
	get_tree().quit(0)


func _walk_roof() -> void:
	var ascent := (Tower.stair_top() - Tower.stair_base()).normalized()
	var landing := Tower.stair_top() + ascent * 0.3
	for local: Vector2 in [Tower.stair_base() - ascent * 0.8, landing, ascent * landing.dot(ascent), Vector2.ZERO]:
		var world: Vector3 = _main.tower.post_to_world(Vector3(local.x, Tower.FLOOR_Y, local.y))
		for step in 500:
			var delta := Vector2(world.x - _main.player.position.x, world.z - _main.player.position.z)
			if delta.length() < 0.001: break
			var move := delta.normalized() * minf(delta.length(), 0.05)
			if not _main.player.walk_step(Vector3(move.x, 0, move.y)):
				push_error("Campaign review walking route was blocked.")
				get_tree().quit(1)
				return


func _save(name: String) -> void:
	for frame in 20:
		Game.paused = true
		_main.player.active = false
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path := _output.path_join(name + _suffix + ".png")
	if get_tree().root.get_texture().get_image().save_png(path) != OK:
		push_error("Cannot save campaign review " + path)
		get_tree().quit(1)
		return
	print("CAMPAIGN REVIEW: " + path)
