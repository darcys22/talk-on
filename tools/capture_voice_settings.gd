extends Node
## Render actual menu/settings controls with isolated, empty credentials.
## Does not request microphone permission, contact providers or persist settings.

var _output := "/tmp/talk-on-voice-settings-review"
var _manual_metrics: Array[Dictionary] = []
var _manual_only := false
var _settings_only := false


func _ready() -> void:
	_capture.call_deferred()


func _capture() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output-dir="): _output = argument.trim_prefix("--output-dir=")
		elif argument == "--manual-only": _manual_only = true
		elif argument == "--settings-only": _settings_only = true
	DirAccess.make_dir_recursive_absolute(_output)
	Game.campaign.configure_profile("", false)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.voice_persistent = false
	get_tree().root.add_child(main)
	for frame in 8: await get_tree().process_frame
	Sound.set_muted(true, false)
	for size: Vector2i in [Vector2i(1440,900),Vector2i(960,600)]:
		get_window().size = size
		get_window().content_scale_size = size
		var suffix := "_%dx%d.png" % [size.x,size.y]
		if not _manual_only:
			if not _settings_only:
				main.set_mode("title")
				await _save("01_atlas_voice_footer" + suffix)
				(main.views.title.find_child("OperatorGuide", true, false) as Panel).show()
				await _save("02_operator_guide" + suffix)
				(main.views.title.find_child("OperatorGuide", true, false) as Panel).hide()
			main.voice.save_settings({"provider": "cartesia_openai"})
			main.set_mode("voice_settings")
			await _save("03_cartesia_openai_settings" + suffix)
			main.voice.save_settings({"provider": "openai"})
			main.set_mode("voice_settings")
			await _save("04_openai_only_settings" + suffix)
			var settings: VoiceSettingsView = main.views.voice_settings
			settings._provider.select(0)
			settings._provider.item_selected.emit(0)
			settings._test_connection()
			await _save("09_unsaved_cartesia_choice" + suffix)
			main.voice.save_settings({"provider":"cartesia_openai"})
			main.voice._set_error("OpenAI command interpretation: " + VoiceHttp.provider_error({"code":"credit_balance_exhausted"},"Rejected.",429))
			await _save("10_cartesia_openai_quota" + suffix)
		if _settings_only: continue
		TestSession.start(0, main)
		Game.paused = true
		main.player.active = false
		main.valley.set_process(false)
		ReviewPose.at_station(main, "transmit")
		main.player.focus_fov = Player.FOV_NORMAL
		main.player.camera.fov = Player.FOV_NORMAL
		Game.note_plot(Vector2.ZERO, Vector2(510, 1020))
		Game.note_frequency(float(Game.radio.air_nets[0].frequency), "VHF", "AM")
		while main.views.manual_left.page_index > 0:
			main._on_station_action("manual_previous")
		main._open_tool("manual")
		main._open_tool("handboard")
		for spread in 8:
			if spread > 0: main._on_station_action("manual_next")
			await _save("05_manual_%02d_%02d" % [spread * 2 + 1, spread * 2 + 2] + suffix)
			for side: String in ["left", "right"]:
				var page: RadioManualView = main.views["manual_" + side]
				var body: RichTextLabel = page.get("_body")
				var anchor: Node3D = main.player.manual_left_anchor if side == "left" else main.player.manual_right_anchor
				var screen: Vector2 = main.player.camera.unproject_position(anchor.global_position)
				var screen_top: Vector2 = main.player.camera.unproject_position(anchor.global_position + anchor.global_basis.y.normalized() * (.232 * 30.0 / 840.0))
				_manual_metrics.append({"size": str(size), "page": page.page_index + 1, "fov": main.player.camera.fov,
					"content_height": body.get_content_height(), "available_height": body.size.y,
					"projected_body_font_px": screen.distance_to(screen_top)})
	main.set_mode("title")
	if not _settings_only:
		var report := FileAccess.open(_output.path_join("manual-content-review.json"), FileAccess.WRITE)
		report.store_string(JSON.stringify(_manual_metrics, "  "))
	main.queue_free()
	for frame in 3: await get_tree().process_frame
	print("VOICE SETTINGS CAPTURE PASSED")
	await Sound.shutdown()
	get_tree().quit(0)


func _save(name: String) -> void:
	for frame in 12: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_output.path_join(name))
	print("VOICE SETTINGS REVIEW: " + _output.path_join(name))
