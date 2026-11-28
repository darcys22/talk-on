extends Node3D
## Builds the world and routes input between walking around the tower and
## the station views (scope, map, radio, teleprinter).

const STATION_MODES := ["scope", "map", "radio"]

var mode := ""
var player: Player
var tower: Tower
var valley: Valley
var hud: Hud
var views: Dictionary = {}

var _last_result: Dictionary = {}
var _tool_return_mode := "walk"
var _station_camera: Camera3D
var _notice := ""
var _notice_time := 0.0


func _ready() -> void:
	_build_environment()
	valley = Valley.new()
	add_child(valley)
	tower = Tower.new()
	add_child(tower)
	player = Player.new()
	add_child(player)

	var layer := CanvasLayer.new()
	add_child(layer)
	views = {
		"title": TitleView.new(),
		"scope": ScopeView.new(),
		"map": MapView.new(),
		"radio": RadioView.new(),
		"teleprinter": TeleprinterView.new(),
		"pause": PauseView.new(),
		"debrief": DebriefView.new(),
		"handboard": HandboardView.new(),
		"compass": CompassView.new(),
	}
	for key: String in views:
		layer.add_child(views[key])
		var view: StationView = views[key]
		view.exit_requested.connect(_leave_station)
		view.action_requested.connect(_on_station_action)
	# Added last so radio chatter stays readable on top of the scope mask.
	hud = Hud.new()
	layer.add_child(hud)
	hud.tool_requested.connect(_open_tool)
	hud.mute_requested.connect(_toggle_audio)
	(views.scope as ScopeView).camera = tower.scope_camera
	_station_camera = Camera3D.new()
	_station_camera.near = 0.05
	_station_camera.far = 9000.0
	add_child(_station_camera)

	Game.mission_ended.connect(_on_mission_ended)
	Game.tower_shaken.connect(player.shake)
	set_mode("title")


func _process(delta: float) -> void:
	_notice_time = maxf(_notice_time - delta, 0.0)
	hud.binoculars = mode == "walk" and player.binoculars
	hud.show_crosshair = mode == "walk" and not player.binoculars and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	hud.show_tools = mode == "walk"
	hud.card_in_hand = Game.card_carried
	hud.audio_muted = Sound.is_muted()
	hud.interaction_hot = false
	hud.prompt = ""
	if mode == "walk":
		var st := _hovered_station()
		if not st.is_empty():
			hud.prompt = _station_prompt(st)
			hud.interaction_hot = true
		elif Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			hud.prompt = "Click the room to look around"
		if _notice_time > 0:
			hud.prompt = _notice
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if hud.interaction_hot else Input.CURSOR_ARROW)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		if mode == "walk":
			if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				var station := _hovered_station(event.position)
				if not station.is_empty():
					_use_station(station)
				elif Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
					# Browser capture must happen inside an actual mouse press.
					Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				player.handle_mouse(event)
		elif views.has(mode):
			(views[mode] as StationView).handle_mouse(event)
		return
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	var key := key_event.physical_keycode
	match mode:
		"title":
			if key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
				start_mission(0)
		"walk":
			if key == KEY_ESCAPE:
				set_mode("pause")
			elif key == KEY_C:
				_open_tool("compass")
			elif key == KEY_TAB:
				_open_tool("handboard")
		"pause":
			if key == KEY_ESCAPE:
				set_mode("walk")
			elif key == KEY_R:
				start_mission(Game.mission_index)
			elif key == KEY_Q:
				_on_station_action("quit")
		"debrief":
			if key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
				_after_debrief()
		_:
			if key == KEY_ESCAPE:
				_leave_station()
			elif key == KEY_TAB and mode in STATION_MODES:
				_open_tool("handboard")
			elif key == KEY_C and mode == "scope":
				_open_tool("compass")
			else:
				(views[mode] as StationView).handle_key(key, key_event)


func start_mission(index: int) -> void:
	_notice_time = 0.0
	Game.start_mission(index)
	Sound.start_session()
	set_mode("walk")


func set_mode(new_mode: String) -> void:
	if mode == "scope" and new_mode in ["walk", "compass", "handboard"]:
		var scope: ScopeView = views.scope
		player.look_heading(scope.bearing(), scope.pitch)
	mode = new_mode
	for key: String in views:
		var view: StationView = views[key]
		view.visible = key == mode
	if views.has(mode):
		(views[mode] as StationView).opened()
	player.active = mode == "walk"
	player.tool_mode = mode
	if mode == "scope":
		tower.scope_camera.make_current()
	elif mode in ["map", "radio", "teleprinter"]:
		_position_station_camera(mode)
		_station_camera.make_current()
	else:
		player.camera.make_current()
	# Every station is mouse-operated; stepping away keeps a visible cursor.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Game.paused = mode in ["title", "pause", "debrief"]
	hud.show_log = false


func _interact() -> void:
	var st := tower.station_in_view(player.camera)
	if st.is_empty():
		return
	_use_station(st)


func _use_station(st: Dictionary) -> void:
	var id := str(st.id)
	if id == "launcher":
		var result := Game.fire_smoke()
		Game.say("LAUNCHER", result)
		_show_notice(result)
		Sound.click()
	elif id == "frequency_note":
		Game.note_frequency(float(Game.mission.frequency), str(Game.mission.get("radio_set", "VHF")), str(Game.mission.get("radio_mode", "AM")))
		_show_notice("AIR frequency, set and mode written on your handboard.")
		Sound.paper()
	elif id == "card_printer":
		if not Game.printed_card.is_empty() and not Game.card_carried and not Game.card_inserted:
			Game.take_printed_card()
		else:
			Game.print_strike_card()
		_show_notice(Game.card_status)
		Sound.paper()
	elif id in STATION_MODES:
		Sound.click()
		set_mode(id)
	elif id.begins_with("radio_"):
		Game.radio.select_set(id.trim_prefix("radio_"))
		set_mode("radio")


func _show_notice(message: String) -> void:
	_notice = message
	_notice_time = 5.0


func _hovered_station(pointer: Vector2 = Vector2(-1, -1)) -> Dictionary:
	var cam := player.camera
	var origin := cam.global_position
	var direction := -cam.global_transform.basis.z
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		var at := get_viewport().get_mouse_position() if pointer.x < 0 else pointer
		origin = cam.project_ray_origin(at)
		direction = cam.project_ray_normal(at)
	var best: Dictionary = {}
	var best_angle := INF
	for station: Dictionary in tower.stations:
		if str(station.id) == "teleprinter":
			continue # Orders are printed on the wall, not hidden behind a modal.
		var offset: Vector3 = station.pos - origin
		var distance := offset.length()
		if distance > 3.2 or distance < 0.01:
			continue
		var angle := direction.angle_to(offset)
		var allowed := atan2(float(station.radius), distance) + 0.025
		if angle < allowed and angle < best_angle:
			best = station
			best_angle = angle
	return best


func _station_prompt(station: Dictionary) -> String:
	match str(station.id):
		"frequency_note": return "Copy air frequency to handboard"
		"card_printer":
			return "Take printed strike card" if not Game.printed_card.is_empty() and not Game.card_carried and not Game.card_inserted else "Print strike card"
		"radio": return "Radio rack"
		"map": return "Plotting table"
		"scope": return "Rangefinder"
		"launcher": return "Smoke marker launcher"
	return str(station.prompt)


func _open_tool(which: String) -> void:
	if which not in ["handboard", "compass"]:
		return
	if mode == "walk" or mode in STATION_MODES:
		_tool_return_mode = mode
	Sound.paper()
	set_mode(which)


func _leave_station() -> void:
	Sound.click()
	set_mode(_tool_return_mode if mode in ["handboard", "compass"] else "walk")


func _on_station_action(action: String) -> void:
	match action:
		"start": start_mission(0)
		"resume": set_mode("walk")
		"restart": start_mission(Game.mission_index)
		"continue": _after_debrief()
		"quit":
			Game.running = false
			set_mode("title")
		"handboard", "compass": _open_tool(action)
		"scope": set_mode("scope")
		"write_bearing":
			Game.note_bearing(snappedf(fposmod(-rad_to_deg(player.rotation.y), 360.0), 0.5))
			Sound.paper()
		"mute": _toggle_audio()


func _toggle_audio() -> void:
	Sound.set_muted(not Sound.is_muted())


func _position_station_camera(station: String) -> void:
	if tower.has_method("station_camera_transform"):
		_station_camera.global_transform = tower.station_camera_transform(station)
	else:
		var poses := {
			"map": [Vector3(0, 32.0, 0.8), Vector3(0, 30.9, -0.3)],
			"radio": [Vector3(0.25, 31.55, 1.25), Vector3(0, 31.1, 2.65)],
			"teleprinter": [Vector3(-1.6, 31.6, 1.5), Vector3(-2.2, 31.1, 2.65)],
		}
		var pose: Array = poses[station]
		_station_camera.position = pose[0]
		_station_camera.look_at(pose[1])
	_station_camera.fov = 58.0


func _on_mission_ended(result: Dictionary) -> void:
	_last_result = result
	(views.debrief as DebriefView).show_result(result)
	set_mode("debrief")


func _after_debrief() -> void:
	var next := Game.mission_index
	if _last_result.get("success", false):
		next = 0 if _last_result.get("last_mission", false) else next + 1
	start_mission(next)


func _build_environment() -> void:
	var haze := Color(0.72, 0.76, 0.73)
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.29, 0.43, 0.53)
	sky_material.sky_horizon_color = haze
	sky_material.ground_horizon_color = haze
	sky_material.ground_bottom_color = Color(0.24, 0.28, 0.22)
	var sky := Sky.new()
	sky.sky_material = sky_material
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.65
	env.ambient_light_color = Color(0.58, 0.66, 0.72)
	env.ambient_light_sky_contribution = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_light_color = haze
	env.fog_density = 0.00016
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-32.0, -48.0, 0.0)
	sun.light_color = Color(1.0, 0.88, 0.69)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	# Keep the shadow budget on the tower's small instruments and furniture.
	sun.directional_shadow_max_distance = 160.0
	sun.shadow_bias = 0.035
	add_child(sun)
