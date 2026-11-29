extends Node3D
## Repeatable review of the actual authored cabinet in the real observation room.
## No provider keys, microphone permission or network requests are used.

var _output := "/tmp/talk-on-voice-radio"


func _ready() -> void:
	_capture.call_deferred()


func _capture() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output-dir="): _output = argument.trim_prefix("--output-dir=")
	DirAccess.make_dir_recursive_absolute(_output)
	TestSession.start(0)
	Sound.set_muted(true, false)
	_build_environment()
	var valley := Valley.new()
	add_child(valley)
	var tower := Tower.new()
	add_child(tower)
	var mechanical := MechanicalRadio.new()
	add_child(mechanical)
	mechanical.setup(tower.radio_model)
	TestSession.program_air(Game.radio, "A", 0, "R1")
	TestSession.program_air(Game.radio, "B", 1, "R2")
	Game.radio.select_tx("A")
	Game.radio.select_memory("R3")
	Game.radio.set_type("VHF")
	Game.radio.set_frequency(128.125)
	var camera := Camera3D.new()
	camera.near = .04
	camera.far = 9000
	add_child(camera)
	camera.make_current()
	for size: Vector2i in [Vector2i(1440,900),Vector2i(960,600)]:
		get_window().size = size
		get_window().content_scale_size = size
		var suffix := "_%dx%d.png" % [size.x,size.y]
		camera.fov = 66
		camera.position = Vector3(3.40,31.62,-.10)
		camera.look_at(Vector3(3.40,31.40,1.65))
		await _save("01_front_operator" + suffix)
		Game.radio.set_receiver_rx("A",true)
		Game.radio.set_receiver_rx("B",true)
		await _save("02_dual_reception" + suffix)
		var context := Game.radio.begin_transmission("art-ptt" + suffix)
		mechanical.ptt_active = true
		mechanical.microphone_level = .65
		await _save("03_transmitting_A_monitoring_B" + suffix)
		Game.radio.cancel_transmission(context)
		mechanical.ptt_active = false
		mechanical.microphone_level = 0
		Game.radio.set_receiver_rx("A",false)
		Game.radio.set_receiver_rx("B",false)
		camera.fov = 68
		camera.position = Vector3(-.05,31.62,2.80)
		camera.look_at(Vector3(1.76,31.38,2.80))
		await _save("04_programming_side" + suffix)
		camera.fov = 61
		camera.position = Vector3(.40,32.60,-.10)
		camera.look_at(Vector3(3.20,31.40,2.80))
		await _save("05_cabinet_three_quarter" + suffix)
	print("VOICE RADIO CAPTURE PASSED")
	await Sound.shutdown()
	get_tree().quit(0)


func _save(name: String) -> void:
	for frame in 12: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_output.path_join(name))
	print("VOICE RADIO REVIEW: " + _output.path_join(name))


func _build_environment() -> void:
	var material := ProceduralSkyMaterial.new()
	material.sky_top_color = Color("324e62")
	material.sky_horizon_color = Color("9faeae")
	material.ground_horizon_color = Color("9faeae")
	material.ground_bottom_color = Color("343c31")
	var sky := Sky.new()
	sky.sky_material = material
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = .53
	environment.ambient_light_color = Color("7f96aa")
	environment.ambient_light_sky_contribution = .75
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1
	environment.tonemap_white = 6
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-25,-48,0)
	sun.light_color = Color("ffe0af")
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 160
	sun.shadow_bias = .035
	add_child(sun)
	var reflections := ReflectionProbe.new()
	reflections.position = Vector3(0,31.65,0)
	reflections.size = Vector3(11,3.4,8)
	reflections.cull_mask = 1
	reflections.reflection_mask = 1
	reflections.box_projection = true
	reflections.intensity = .65
	reflections.max_distance = 16
	add_child(reflections)
