extends Node3D
## All working controls live on room objects. The pointer is always visible.

var mode := ""
var player: Player
var tower: Tower
var valley: Valley
var hud: Hud
var views: Dictionary = {}
var surfaces: Dictionary = {}
var mechanical_radio: MechanicalRadio
var ranging: RangingTool
var _drag_mechanism: Node
var _last_result: Dictionary = {}
var _notice := ""
var _notice_time := 0.0
var _right_look := false
var _right_pending: InputEventMouseButton
var _right_surface: WorldSurface
var _right_point := Vector2.ZERO
var _right_travel := 0.0
var _drag_surface: WorldSurface
var _hover_surface: WorldSurface
var _keyboard_surface: WorldSurface
var _focus_id := ""
var _saved_position := Vector3.ZERO
var _saved_heading := 0.0
var _saved_pitch := 0.0


func _ready() -> void:
	_build_environment()
	valley = Valley.new()
	add_child(valley)
	tower = Tower.new()
	add_child(tower)
	player = Player.new()
	add_child(player)
	player.walked.connect(func() -> void:
		_focus_id = ""
		if ranging != null and ranging.deployed and ranging.optics_active and ranging.equipped == "rangefinder":
			ranging.lower_optics()
	)
	var layer := CanvasLayer.new()
	add_child(layer)
	for entry: Array in [["title", TitleView.new()], ["pause", PauseView.new()], ["debrief", DebriefView.new()]]:
		views[entry[0]] = entry[1]
		layer.add_child(entry[1])
		(entry[1] as StationView).action_requested.connect(_on_station_action)
		(entry[1] as StationView).exit_requested.connect(func() -> void: set_mode("walk"))
	var controls := {"map": MapView.new()}
	for definition: Dictionary in tower.get_control_surfaces():
		var id := str(definition.id)
		if id == "map": _add_surface(id, controls[id], definition.anchor, definition.size, Vector2i(1240, 900))
	_add_surface("handboard", HandboardView.new(), player.handboard_surface_anchor, Vector2(0.216, 0.2904), Vector2i(900, 1210))
	mechanical_radio = MechanicalRadio.new()
	add_child(mechanical_radio)
	mechanical_radio.setup(tower.radio_model)
	ranging = RangingTool.new()
	add_child(ranging)
	ranging.setup(player)
	var optics := RangingOverlay.new()
	optics.tool = ranging
	layer.add_child(optics)
	hud = Hud.new()
	layer.add_child(hud)
	hud.tool_requested.connect(_open_tool)
	hud.mute_requested.connect(_toggle_audio)
	Game.mission_ended.connect(_on_mission_ended)
	Game.tower_shaken.connect(player.shake)
	set_mode("title")


func _add_surface(id: String, view: StationView, anchor: Node3D, dimensions: Vector2, pixels: Vector2i) -> void:
	var surface := WorldSurface.new()
	surface.name = id.capitalize() + "WorldSurface"
	anchor.add_child(surface)
	surface.setup(id, view, dimensions, pixels)
	view.action_requested.connect(_on_station_action)
	view.exit_requested.connect(_leave_station)
	views[id] = view
	surfaces[id] = surface


func _process(delta: float) -> void:
	_notice_time = maxf(_notice_time - delta, 0.0)
	player.text_entry_active = _text_entry_has_focus()
	hud.binoculars = false
	hud.show_crosshair = false
	hud.show_tools = mode == "walk"
	hud.card_in_hand = Game.card_carried
	hud.audio_muted = Sound.is_muted()
	hud.interaction_hot = false
	hud.prompt = ""
	if mode == "walk":
		if ranging.optics_active:
			hud.prompt = ""
			return
		var pointer := get_viewport().get_mouse_position()
		if not get_viewport().get_visible_rect().has_point(pointer):
			hud.prompt = _notice if _notice_time > 0 else ""
			Input.set_default_cursor_shape(Input.CURSOR_ARROW)
			return
		var hit := interactable_at(pointer)
		if not hit.is_empty():
			hud.interaction_hot = true
			hud.prompt = str(hit.get("prompt", ""))
		else:
			var station := _hovered_station(pointer)
			if not station.is_empty():
				hud.prompt = _station_prompt(station)
				hud.interaction_hot = true
		if _notice_time > 0:
			hud.prompt = _notice
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if hud.interaction_hot else Input.CURSOR_ARROW)


func _unhandled_input(event: InputEvent) -> void:
	if mode == "walk" and event is InputEventMouse:
		_route_pointer(event)
		return
	if not event is InputEventKey:
		return
	var key_event := event as InputEventKey
	var key := key_event.physical_keycode if key_event.physical_keycode != 0 else key_event.keycode
	if mode == "walk" and _text_entry_has_focus():
		if key == KEY_ESCAPE and key_event.pressed:
			_release_text_focus()
		else:
			_keyboard_surface.viewport.push_input(event, true)
		get_viewport().set_input_as_handled()
		return
	if not key_event.pressed or key_event.echo:
		return
	match mode:
		"title":
			if key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]: start_mission(0)
		"walk":
			match key:
				KEY_ESCAPE: set_mode("pause")
				KEY_C: _open_tool("compass")
				KEY_TAB: _open_tool("handboard")
				KEY_M: _open_tool("map")
				KEY_R: focus_station("radio")
				KEY_B: _open_tool("binoculars")
				KEY_F: _open_tool("rangefinder")
				KEY_V: _open_tool("optics")
				KEY_P: _open_tool("deploy")
		"pause":
			if key == KEY_ESCAPE: set_mode("walk")
			elif key == KEY_R: start_mission(Game.mission_index)
			elif key == KEY_Q: _on_station_action("quit")
		"debrief":
			if key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]: _after_debrief()


func _route_pointer(event: InputEventMouse) -> void:
	if ranging.optics_active:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
			_right_look = event.pressed
		elif event is InputEventMouseMotion and _right_look:
			ranging.aim_mouse(event)
		else:
			ranging.optical_input(event)
		get_viewport().set_input_as_handled()
		return
	if _right_pending != null and event is InputEventMouseMotion:
		_right_travel += event.relative.length()
		if _right_travel > 5.0:
			_right_pending = null
			_right_surface = null
			_right_look = true
			_release_text_focus()
			_focus_id = ""
			player.leave_focus()
			player.focus_fov = Player.FOV_NORMAL
		else:
			return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if not event.pressed and _right_pending != null:
			_right_surface.forward_pointer(_right_pending, _right_point)
			_right_surface.forward_pointer(event, _right_point)
			_right_pending = null
			_right_surface = null
			get_viewport().set_input_as_handled()
			return
		if not event.pressed and _right_look:
			_right_look = false
			return
		var under := surface_at(event.position)
		if event.pressed and not under.is_empty() and str((under.surface as WorldSurface).surface_id) in ["map", "handboard"]:
			_right_pending = event.duplicate()
			_right_surface = under.surface
			_right_point = under.position
			_right_travel = 0
			return
		if event.pressed and (under.is_empty() or str((under.surface as WorldSurface).surface_id) not in ["map", "handboard"]):
			_release_text_focus()
			_right_look = true
			_focus_id = ""
			player.leave_focus()
			player.focus_fov = Player.FOV_NORMAL
			return
	if event is InputEventMouseMotion and _right_look:
		player.handle_mouse(event)
		return
	var mechanism_hit: Dictionary = {}
	var mechanism: Node
	if _drag_mechanism != null:
		mechanism = _drag_mechanism
		mechanism_hit = mechanism.hit_test(player.camera, event.position, true)
	else:
		mechanism_hit = mechanism_at(event.position)
		mechanism = mechanism_hit.get("mechanism")
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _drag_mechanism == null and _drag_surface == null:
		var foreground := _hovered_station(event.position)
		var paper := surface_at(event.position)
		var nearer_than_hardware := mechanism_hit.is_empty() or player.camera.global_position.distance_to(foreground.get("pos", Vector3.INF)) < float(mechanism_hit.distance)
		var nearer_than_paper := paper.is_empty() or player.camera.global_position.distance_to(foreground.get("pos", Vector3.INF)) < float(paper.distance)
		if not foreground.is_empty() and nearer_than_hardware and nearer_than_paper:
			_release_text_focus()
			_use_station(foreground)
			get_viewport().set_input_as_handled()
			return
	if mechanism != null:
		var paper_hit := surface_at(event.position)
		if _drag_mechanism != null or paper_hit.is_empty() or float(mechanism_hit.distance) < float(paper_hit.distance):
			mechanism.handle_pointer(event, mechanism_hit)
			if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
				_drag_mechanism = mechanism if event.pressed and mechanism.is_dragging() else null
			get_viewport().set_input_as_handled()
			return
	var hit: Dictionary = {}
	if _drag_surface != null:
		hit = _drag_surface.hit_test(player.camera, event.position, true)
		if not hit.is_empty(): hit["surface"] = _drag_surface
	else:
		hit = surface_at(event.position)
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _drag_surface == null:
		var foreground := _hovered_station(event.position)
		if not foreground.is_empty() and (hit.is_empty() or player.camera.global_position.distance_to(foreground.pos) < float(hit.distance)):
			_release_text_focus()
			_use_station(foreground)
			get_viewport().set_input_as_handled()
			return
	var surface: WorldSurface = hit.get("surface")
	if surface != _hover_surface:
		if _hover_surface != null: _hover_surface.pointer_exited()
		_hover_surface = surface
	if surface != null:
		if event is InputEventMouseButton and event.pressed:
			if _keyboard_surface != surface: _release_text_focus()
			_keyboard_surface = surface
			if event.button_index == MOUSE_BUTTON_LEFT: _drag_surface = surface
		surface.forward_pointer(event, hit.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_release_text_focus()
		var station := _hovered_station(event.position)
		if not station.is_empty(): _use_station(station)
	if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_drag_surface = null


func surface_at(pointer: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var obstruction := ranging.occlusion_distance(player.camera, pointer) if ranging != null else INF
	for surface: WorldSurface in surfaces.values():
		var hit := surface.hit_test(player.camera, pointer)
		if not hit.is_empty() and obstruction + 0.03 < float(hit.distance): continue
		if not hit.is_empty() and (best.is_empty() or float(hit.distance) < float(best.distance)):
			best = hit
			best["surface"] = surface
	return best


func mechanism_at(pointer: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var obstruction := ranging.occlusion_distance(player.camera, pointer)
	for mechanism: Node in [mechanical_radio, ranging]:
		var hit: Dictionary = mechanism.hit_test(player.camera, pointer)
		if mechanism != ranging and not hit.is_empty() and obstruction + 0.03 < float(hit.distance): continue
		if not hit.is_empty() and (best.is_empty() or float(hit.distance) < float(best.distance)):
			best = hit
			best["mechanism"] = mechanism
	return best


func interactable_at(pointer: Vector2) -> Dictionary:
	var paper := surface_at(pointer)
	var hardware := mechanism_at(pointer)
	return hardware if not hardware.is_empty() and (paper.is_empty() or float(hardware.distance) < float(paper.distance)) else paper


func _text_entry_has_focus() -> bool:
	if _keyboard_surface == null: return false
	var focused := _keyboard_surface.viewport.gui_get_focus_owner()
	return focused is TextEdit or focused is LineEdit


func _release_text_focus() -> void:
	if _keyboard_surface != null:
		var focused := _keyboard_surface.viewport.gui_get_focus_owner()
		if focused != null: focused.release_focus()
	_keyboard_surface = null


func start_mission(index: int) -> void:
	_notice_time = 0.0
	_focus_id = ""
	player.reset_post()
	ranging.reset_equipment()
	Game.start_mission(index)
	Sound.start_session()
	set_mode("walk")


func set_mode(new_mode: String) -> void:
	if new_mode in ["map", "radio"]:
		if mode != "walk": set_mode("walk")
		focus_station(new_mode)
		return
	if new_mode in ["handboard", "compass"]:
		_open_tool(new_mode)
		return
	mode = new_mode
	for key: String in ["title", "pause", "debrief"]:
		(views[key] as Control).visible = key == mode
	player.active = mode == "walk"
	player.tool_mode = mode
	ranging.enabled = mode == "walk"
	if mode != "walk": ranging.lower_optics()
	player.camera.make_current()
	_right_look = false
	_right_pending = null
	_right_surface = null
	_drag_surface = null
	_drag_mechanism = null
	mechanical_radio.cancel_drag()
	_release_text_focus()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Game.paused = mode != "walk"
	hud.show_log = false


func focus_station(id: String) -> void:
	if not surfaces.has(id) and id != "radio": return
	_release_text_focus()
	if _focus_id == id:
		player.position = _saved_position
		player.leave_focus()
		player.look_heading(_saved_heading, _saved_pitch)
		player.focus_fov = Player.FOV_NORMAL
		_focus_id = ""
		return
	if _focus_id == "":
		_saved_position = player.position
		_saved_heading = -rad_to_deg(player.rotation.y)
		_saved_pitch = rad_to_deg(player.camera.rotation.x)
	_focus_id = id
	match id:
		"map": player.focus_at(Vector3(0, Tower.FLOOR_Y + 1.10, 0.30), Vector3(0.42, Tower.FLOOR_Y + 1.0, -0.80), 70.0)
		"radio": player.focus_at(Vector3(0, Tower.FLOOR_Y, 0.70), Vector3(-0.35, Tower.FLOOR_Y + 1.19, 3.0), 68.0)
	player.handboard_raised = false
	Sound.paper()


func _open_tool(which: String) -> void:
	if mode != "walk": return
	_release_text_focus()
	if ranging.optics_active and which in ["compass", "handboard", "map"]: ranging.lower_optics()
	match which:
		"compass": player.compass_raised = not player.compass_raised
		"handboard": player.handboard_raised = not player.handboard_raised
		"map": focus_station("map")
		"binoculars": ranging.toggle_binoculars()
		"rangefinder": ranging.toggle_rangefinder()
		"optics": ranging.toggle_optics()
		"deploy":
			if not ranging.deploy(): _show_notice(ranging.status)
	Sound.paper()


func _leave_station() -> void:
	player.handboard_raised = false
	player.compass_raised = false


func _use_station(station: Dictionary) -> void:
	match str(station.id):
		"launcher":
			var result := Game.fire_smoke()
			Game.say("LAUNCHER", result)
			_show_notice(result)
		"frequency_note":
			Game.note_frequency(float(station.get("frequency", Game.mission.frequency)), str(station.get("set_id", Game.mission.get("radio_set", "VHF"))), str(station.get("radio_mode", Game.mission.get("radio_mode", "AM"))))
			_show_notice("AIR frequency written on your handboard.")
		"compass_note":
			Game.note_bearing(snappedf(fposmod(-rad_to_deg(player.rotation.y), 360.0), 0.5))
			_show_notice("Compass bearing written on your handboard.")
		"card_print":
			Game.print_strike_card()
			_show_notice(Game.card_status)
		"card_take":
			if Game.card_mount == "printer": Game.take_data_card()
			_show_notice(Game.card_status)
		"wind_direction":
			Game.note_reading("wind_direction", Game.wind_from, "Wind from", "deg")
			_show_notice("Wind direction written on your handboard.")
		"wind_speed":
			Game.note_reading("wind_speed", Game.wind_speed, "Wind speed", "m/s")
			_show_notice("Wind speed written on your handboard.")
	Sound.paper()


func _show_notice(message: String) -> void:
	_notice = message
	_notice_time = 4.0


func _hovered_station(pointer: Vector2 = Vector2(-1, -1)) -> Dictionary:
	var at := get_viewport().get_mouse_position() if pointer.x < 0 else pointer
	var origin := player.camera.project_ray_origin(at)
	var direction := player.camera.project_ray_normal(at)
	var best: Dictionary = {}
	var best_distance := INF
	var targets: Array = tower.stations.duplicate()
	if player.compass_raised:
		targets.append({"id": "compass_note", "pos": player.compass_position(), "radius": 0.083, "prompt": "Write compass bearing"})
	for station: Dictionary in targets:
		if str(station.id) in ["map", "radio", "scope", "teleprinter", "card_printer"]: continue
		var offset: Vector3 = station.pos - origin
		var distance := offset.length()
		if distance > 6.5 or distance < 0.01: continue
		if station.has("hit_anchor"):
			var anchor: Node3D = station.hit_anchor
			var inverse := anchor.global_transform.affine_inverse()
			var local_origin := inverse * origin
			var local_direction := inverse.basis * direction
			if absf(local_direction.z) < 0.00001: continue
			var depth := -local_origin.z / local_direction.z
			var point := local_origin + local_direction * depth
			if depth > 0 and (station.hit_rect as Rect2).has_point(Vector2(point.x, point.y)) and distance < best_distance:
				best = station
				best_distance = distance
			continue
		var angle := direction.angle_to(offset)
		if angle < atan2(float(station.radius), distance) and distance < best_distance:
			best = station
			best_distance = distance
	return best


func _station_prompt(station: Dictionary) -> String:
	match str(station.id):
		"frequency_note": return "Click AIR frequency to write it down"
		"card_print": return "Print a data card"
		"card_take": return "Take the printed card"
		"wind_direction": return "Write wind direction"
		"wind_speed": return "Write wind speed"
	return str(station.get("prompt", ""))


func _on_station_action(action: String) -> void:
	match action:
		"start": start_mission(0)
		"resume": set_mode("walk")
		"restart": start_mission(Game.mission_index)
		"continue": _after_debrief()
		"quit":
			Game.running = false
			set_mode("title")
		"handboard", "compass", "map", "binoculars", "rangefinder", "optics", "deploy": _open_tool(action)
		"write_bearing": _use_station({"id": "compass_note"})
		"mute": _toggle_audio()


func _toggle_audio() -> void:
	Sound.set_muted(not Sound.is_muted())


func _on_mission_ended(result: Dictionary) -> void:
	_last_result = result
	(views.debrief as DebriefView).show_result(result)
	set_mode("debrief")


func _after_debrief() -> void:
	var next := Game.mission_index
	if _last_result.get("success", false): next = 0 if _last_result.get("last_mission", false) else next + 1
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
	sun.directional_shadow_max_distance = 160.0
	sun.shadow_bias = 0.035
	add_child(sun)
