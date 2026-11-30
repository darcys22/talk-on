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
		camera.fov = Player.FOV_NORMAL
		camera.position = Vector3(3.40,31.62,-.10)
		camera.look_at(Vector3(3.40,31.40,1.65))
		await _save("01_front_operator" + suffix)
		Game.radio.toggle_squelch("A")
		Game.radio.toggle_squelch("B")
		Game.radio.select_tx("B")
		await _save("01b_open_squelch_tx_B" + suffix)
		camera.fov = 35
		camera.position = tower.radio_model.to_global(Vector3(-1.10,.95,2.0))
		camera.look_at(tower.radio_model.to_global(Vector3(-.60,.56,1.10)))
		await _save("01c_tx_B_gate_closeup" + suffix)
		Game.radio.select_tx("A")
		await _save("01d_tx_A_gate_closeup" + suffix)
		camera.fov = 40
		camera.position = tower.radio_model.to_global(Vector3(-.90,1.45,1.85))
		camera.look_at(tower.radio_model.to_global(Vector3(-.43,1.17,1.10)))
		await _save("01e_squelch_open_closeup" + suffix)
		Game.radio.toggle_squelch("A")
		Game.radio.toggle_squelch("B")
		await _save("01f_squelch_closed_closeup" + suffix)
		camera.fov = Player.FOV_NORMAL
		camera.position = Vector3(3.40,31.62,-.10)
		camera.look_at(Vector3(3.40,31.40,1.65))
		Game.radio.set_receiver_rx("A",true)
		Game.radio.set_receiver_rx("B",true)
		await _save("02_dual_reception" + suffix)
		var context := Game.radio.begin_transmission("art-ptt" + suffix)
		if not _press_control(mechanical,camera,"TransmitButton"):
			await _finish(1)
			return
		mechanical.microphone_level = .65
		await _save("03_transmitting_A_monitoring_B" + suffix)
		_release_control(mechanical)
		Game.radio.cancel_transmission(context)
		mechanical.microphone_level = 0
		Game.radio.set_receiver_rx("A",false)
		Game.radio.set_receiver_rx("B",false)
		camera.fov = Player.FOV_NORMAL
		camera.position = Vector3(-.05,31.62,2.80)
		camera.look_at(Vector3(1.76,31.38,2.80))
		await _save("04_programming_side" + suffix)
		var program_frequency := float(Game.radio.presets[Game.radio.program_memory].frequency)
		Game.radio.set_frequency(float(Game.radio.air_nets[0].frequency))
		await _save("04a_signal_without_assignment" + suffix)
		Game.radio.set_frequency(program_frequency)
		for slot: String in ["A","B"]:
			Game.radio.assign_receiver("A","R1")
			Game.radio.assign_receiver("B","R2")
			if not _press_control(mechanical,camera,"Assign" + slot + "Button"):
				await _finish(1)
				return
			await _save("04e_load_" + slot + "_button_held" + suffix,1)
			_release_control(mechanical)
			for frame in 45: await get_tree().process_frame
			await _save("04f_load_" + slot + "_assigned" + suffix)
		Game.radio.assign_receiver("A","R1")
		Game.radio.assign_receiver("B","R2")
		Game.radio.toggle_generator()
		await _save("04b_programming_power_off" + suffix)
		var receiver := tower.radio_model.find_child("ReceiverSidePanel", true, false) as Node3D
		camera.fov = 40
		camera.position = receiver.to_global(Vector3(-.90,1.10,1.65))
		camera.look_at(receiver.to_global(Vector3(-.55,.78,.56)))
		await _save("04c_power_off_closeup" + suffix)
		Game.radio.toggle_generator()
		Game.radio.tick(Radio.WARM_TIME + .1)
		await _save("04d_power_on_closeup" + suffix)
		camera.fov = 44
		camera.position = tower.radio_model.to_global(Vector3(.45,1.35,2.65))
		camera.look_at(tower.radio_model.to_global(Vector3(0,.99,1.17)))
		await _save("06_receiver_assembly_rest" + suffix)
		for id: String in ["Earpiece","TransmitterMicrophone","TransmitButton"]:
			var held_context := Game.radio.begin_transmission("art-held-" + id + suffix)
			if not _press_control(mechanical,camera,id):
				await _finish(1)
				return
			mechanical.microphone_level = .55
			await _save("06_" + id.to_snake_case() + "_held" + suffix)
			_release_control(mechanical)
			Game.radio.cancel_transmission(held_context)
			mechanical.microphone_level = 0
			await _save("06_" + id.to_snake_case() + "_released" + suffix)
		camera.fov = 61
		camera.position = Vector3(.40,32.60,-.10)
		camera.look_at(Vector3(3.20,31.40,2.80))
		await _save("05_cabinet_three_quarter" + suffix)
		camera.fov = 35
		camera.position = Vector3(3.05,Tower.FLOOR_Y+Player.EYE_HEIGHT,-.70)
		camera.look_at(Vector3(3.05,Tower.FLOOR_Y+2.85,1.47))
		await _save("07_radio_drill" + suffix)
	print("VOICE RADIO CAPTURE PASSED")
	await _finish(0)


func _press_control(mechanical: MechanicalRadio,camera: Camera3D,id: String) -> bool:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = camera.unproject_position(mechanical.control_position(id))
	var hit := mechanical.hit_test(camera,event.position)
	if str(hit.get("id","")) != id:
		push_error("Radio capture pointer missed " + id + ": " + str(hit))
		return false
	mechanical.handle_pointer(event,hit)
	return true


func _release_control(mechanical: MechanicalRadio) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = false
	event.position = Vector2(-80,-80)
	mechanical.handle_pointer(event,{})


func _save(name: String,frames: int = 12) -> void:
	for frame in frames: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_output.path_join(name))
	print("VOICE RADIO REVIEW: " + _output.path_join(name))


func _finish(code: int) -> void:
	await Sound.shutdown()
	get_tree().quit(code)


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
