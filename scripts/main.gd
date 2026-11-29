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
var card_drag: CardDrag
var workshop: WorkshopControls
var voice: VoiceRadioController
## Hosts/tests can opt out of device persistence before this scene is added.
var voice_persistent := true
var _ptt_context: Dictionary = {}
var _ptt_mouse := false
var _utterance_serial := 0
var _voice_return_mode := "title"
var _receiver_routes: Dictionary = {}
var _manual_spread := 0
var _drag_mechanism: Node
var _last_result: Dictionary = {}
var _notice := ""
var _notice_time := 0.0
var _right_look := false
var _right_pending: InputEventMouseButton
var _right_surface: WorldSurface
var _right_card_hit: Dictionary = {}
var _right_point := Vector2.ZERO
var _right_travel := 0.0
var _drag_surface: WorldSurface
var _hover_surface: WorldSurface
var _keyboard_surface: WorldSurface


func _ready() -> void:
	if voice == null: voice = VoiceRadioController.new()
	voice.persist_settings = voice_persistent
	voice.message_validator = Game.radio.is_message_current
	voice.routing_validator = func(message: Dictionary, slot: String) -> bool:
		return slot in Game.radio.monitoring_slots(message.get("channel", {}))
	add_child(voice)
	voice.instruction_ready.connect(_on_voice_instruction)
	voice.capture_cancelled.connect(_on_capture_cancelled)
	voice.status_changed.connect(_on_voice_status)
	voice.input_level_changed.connect(func(level: float) -> void:
		if mechanical_radio != null: mechanical_radio.microphone_level = level
	)
	voice.speech_started.connect(func(_id: String, slot: String) -> void:
		if mechanical_radio != null: mechanical_radio.set_receive_activity(slot, true)
		Sound.set_radio_speaking(slot, true)
	)
	voice.speech_finished.connect(func(_id: String, slot: String) -> void:
		if mechanical_radio != null: mechanical_radio.set_receive_activity(slot, false)
		Sound.set_radio_speaking(slot, false)
	)
	voice.speech_delivered.connect(Game.radio.speech_delivered)
	_build_environment()
	valley = Valley.new()
	add_child(valley)
	tower = Tower.new()
	add_child(tower)
	player = Player.new()
	player.post = tower
	add_child(player)
	player.reset_post()
	player.walked.connect(func() -> void:
		if ranging != null and ranging.deployed and ranging.optics_active and ranging.equipped == "rangefinder":
			ranging.lower_optics()
	)
	var layer := CanvasLayer.new()
	add_child(layer)
	for entry: Array in [["title", TitleView.new()], ["pause", PauseView.new()], ["debrief", DebriefView.new()], ["voice_settings", VoiceSettingsView.new()]]:
		views[entry[0]] = entry[1]
		layer.add_child(entry[1])
		(entry[1] as StationView).action_requested.connect(_on_station_action)
	(views.voice_settings as VoiceSettingsView).bind(voice)
	var controls := {"map": MapView.new()}
	for definition: Dictionary in tower.get_control_surfaces():
		var id := str(definition.id)
		if id == "map": _add_surface(id, controls[id], definition.anchor, definition.size, Vector2i(1240, 900))
	_add_surface("handboard", HandboardView.new(), player.handboard_surface_anchor, Vector2(0.216, 0.2904), Vector2i(900, 1210))
	var reference_map := MapView.new()
	reference_map.reference_only = true
	_add_surface("reference_map", reference_map, player.reference_map_surface_anchor, Vector2(0.523, 0.383), Vector2i(1240, 900))
	(surfaces.reference_map as WorldSurface).accepts_pointer = false
	(surfaces.reference_map as WorldSurface).use_authored_paper(player.reference_map_paper)
	var left_page := RadioManualView.new()
	left_page.page_index = 0
	var right_page := RadioManualView.new()
	right_page.page_index = 1
	_add_surface("manual_left", left_page, player.manual_left_anchor, Vector2(0.178, 0.232), Vector2i(640, 840))
	_add_surface("manual_right", right_page, player.manual_right_anchor, Vector2(0.178, 0.232), Vector2i(640, 840))
	(surfaces.manual_left as WorldSurface).use_authored_paper(player.manual_left_paper)
	(surfaces.manual_right as WorldSurface).use_authored_paper(player.manual_right_paper)
	mechanical_radio = MechanicalRadio.new()
	add_child(mechanical_radio)
	mechanical_radio.setup(tower.radio_model)
	mechanical_radio.ptt_pressed.connect(func() -> void: _begin_ptt(true))
	mechanical_radio.ptt_released.connect(_end_ptt)
	mechanical_radio.ptt_cancelled.connect(_cancel_ptt)
	workshop = WorkshopControls.new()
	add_child(workshop)
	workshop.setup(tower.map_table_model, tower.card_printer_model)
	ranging = RangingTool.new()
	add_child(ranging)
	ranging.setup(player)
	card_drag = CardDrag.new()
	add_child(card_drag)
	card_drag.bind(self, tower, surfaces)
	var optics := RangingOverlay.new()
	optics.tool = ranging
	layer.add_child(optics)
	hud = Hud.new()
	layer.add_child(hud)
	hud.tool_requested.connect(_open_tool)
	hud.mute_requested.connect(_toggle_audio)
	Game.mission_ended.connect(_on_mission_ended)
	Game.tower_shaken.connect(player.shake)
	Game.post_changed.connect(_on_post_changed)
	Game.mission_started.connect(_on_assignment_started)
	Game.radio_traffic.connect(_on_radio_traffic)
	Game.session_stopped.connect(_on_voice_session_stopped)
	get_window().focus_exited.connect(_cancel_voice_work)
	_on_post_changed(str(Game.current_post.get("id", "")))
	set_mode("title")


func _add_surface(id: String, view: StationView, anchor: Node3D, dimensions: Vector2, pixels: Vector2i) -> void:
	var surface := WorldSurface.new()
	surface.name = id.capitalize() + "WorldSurface"
	anchor.add_child(surface)
	surface.setup(id, view, dimensions, pixels)
	view.action_requested.connect(_on_station_action)
	views[id] = view
	surfaces[id] = surface


func _process(delta: float) -> void:
	_notice_time = maxf(_notice_time - delta, 0.0)
	player.text_entry_active = _text_entry_has_focus()
	hud.show_tools = mode == "walk"
	hud.card_in_hand = Game.card_carried
	hud.audio_muted = Sound.is_muted()
	hud.rangefinder_deployed = ranging.deployed
	hud.rangefinder_available = (ranging.equipped == "rangefinder" and not ranging.deployed) or ranging.within_reach()
	hud.rangefinder_optics = ranging.optics_active and ranging.equipped == "rangefinder"
	hud.interaction_hot = false
	hud.prompt = ""
	# Explicit setup tests use a reference listening level, independent of the
	# muted/turned-down in-world receivers. Gameplay still respects every control.
	var setup_audio := mode == "voice_settings"
	voice.set_mix(not setup_audio and (Sound.is_muted() or mode in ["pause", "debrief", "title"]), 0.75 if setup_audio else float(Game.radio.receivers.A.volume), 0.75 if setup_audio else float(Game.radio.receivers.B.volume))
	for slot: String in ["A", "B"]:
		var receiver: Dictionary = Game.radio.receivers[slot]
		var preset: Dictionary = Game.radio.presets[str(receiver.preset)]
		var route := {"type": preset.type, "mode": preset.mode, "frequency": preset.frequency, "ready": Game.radio.is_ready(slot)}
		if _receiver_routes.has(slot) and _receiver_routes[slot] != route: voice.cancel_speech(slot)
		_receiver_routes[slot] = route
	if not _ptt_context.is_empty() and not _radio_within_reach(): _cancel_ptt()
	hud.radio_available = mode == "walk" and _radio_within_reach()
	hud.transmitting = not _ptt_context.is_empty()
	hud.transmit_slot = Game.radio.tx_slot
	var home := views.title as TitleView
	var ready := voice.ready_problem() == ""
	if home.voice_ready != ready:
		home.voice_ready = ready
		home.queue_redraw()
	var voice_config := voice.settings()
	hud.ptt_binding = str(voice_config.get("ptt_key", "T"))
	hud.ab_binding = str(voice_config.get("ab_key", "X"))
	if mode == "walk":
		if ranging.optics_active:
			hud.prompt = ""
			return
		var pointer := get_viewport().get_mouse_position()
		if not get_viewport().get_visible_rect().has_point(pointer):
			hud.prompt = _notice if _notice_time > 0 else ""
			Input.set_default_cursor_shape(Input.CURSOR_ARROW)
			return
		if _drag_mechanism != null and _drag_mechanism.is_dragging():
			var grabbed: Dictionary = _drag_mechanism.hit_test(player.camera, pointer, true)
			hud.prompt = str(grabbed.get("prompt", ""))
			hud.interaction_hot = true
			Input.set_default_cursor_shape(Input.CURSOR_DRAG)
			return
		if card_drag.is_dragging():
			hud.prompt = "Drag the card onto your handboard, plotting paper or radio; release to place"
			hud.interaction_hot = true
			Input.set_default_cursor_shape(Input.CURSOR_DRAG)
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
		elif hud.prompt == "":
			hud.prompt = Game.tutorial_hint()
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if hud.interaction_hot else Input.CURSOR_ARROW)


func _input(event: InputEvent) -> void:
	# A key-up must finish its captured transmission even if focus has moved to
	# paper or a Control consumed the original key-down.
	if event is InputEventKey and not event.pressed and not _ptt_context.is_empty():
		var code: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		if code == OS.find_keycode_from_string(str(voice.settings().get("ptt_key", "T"))):
			_end_ptt()
			get_viewport().set_input_as_handled()
			return
	if mode == "walk" and _ptt_mouse and event is InputEventMouse:
		mechanical_radio.handle_pointer(event, {})
		get_viewport().set_input_as_handled()
		return
	# Preserve a paper drag when the pointer crosses a toolbar button.
	if mode == "walk" and card_drag != null and card_drag.is_dragging() and event is InputEventMouse:
		card_drag.handle_pointer(event, {})
		get_viewport().set_input_as_handled()
	elif mode == "walk" and _drag_mechanism != null and _drag_mechanism.is_dragging() and event is InputEventMouse:
		var hit: Dictionary = _drag_mechanism.hit_test(player.camera, event.position, true)
		if not hit.is_empty() and _deck_distance(event.position) + 0.03 >= float(hit.distance):
			_drag_mechanism.handle_pointer(event, hit)
		else:
			_drag_mechanism.cancel_drag()
		if not _drag_mechanism.is_dragging(): _drag_mechanism = null
		get_viewport().set_input_as_handled()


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
	if mode == "walk":
		var config := voice.settings()
		if key == OS.find_keycode_from_string(str(config.get("ptt_key", "T"))):
			_begin_ptt()
			get_viewport().set_input_as_handled()
			return
		if key == OS.find_keycode_from_string(str(config.get("ab_key", "X"))):
			if _radio_within_reach() and _ptt_context.is_empty(): Game.radio.switch_tx()
			else: _show_notice("Stand near the radio and release PTT before switching A/B.")
			get_viewport().set_input_as_handled()
			return
	match mode:
		"title":
			if key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]: (views.title as TitleView).activate_selected()
		"walk":
			match key:
				KEY_ESCAPE: set_mode("pause")
				KEY_C: _open_tool("compass")
				KEY_TAB: _open_tool("handboard")
				KEY_M: _open_tool("map")
				KEY_B: _open_tool("binoculars")
				KEY_R: _open_tool("rangefinder")
				KEY_V: _open_tool("lower_binoculars")
				KEY_P: _open_tool("deploy")
				KEY_Q: _open_tool("watch")
				KEY_N: _open_tool("manual")
		"pause":
			if key == KEY_ESCAPE: set_mode("walk")
			elif key == KEY_R: _restart_assignment()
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
	if card_drag.is_dragging():
		card_drag.handle_pointer(event, {})
		get_viewport().set_input_as_handled()
		return
	if not _right_look and _right_pending == null and _drag_surface == null and _drag_mechanism == null:
		var card_hit := _visible_card_hit(event.position)
		if not card_hit.is_empty():
			if event is InputEventMouseButton and event.pressed:
				_release_text_focus()
			if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
				_right_pending = event.duplicate()
				_right_card_hit = card_hit
				_right_surface = null
				_right_travel = 0
				get_viewport().set_input_as_handled()
				return
			card_drag.handle_pointer(event, card_hit)
			get_viewport().set_input_as_handled()
			return
	if _right_pending != null and event is InputEventMouseMotion:
		_right_travel += event.relative.length()
		if _right_travel > 5.0:
			_right_pending = null
			_right_surface = null
			_right_card_hit = {}
			_right_look = true
			_release_text_focus()
			player.leave_focus()
			player.focus_fov = Player.FOV_NORMAL
		else:
			return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if not event.pressed and _right_pending != null:
			if not _right_card_hit.is_empty():
				card_drag.handle_pointer(_right_pending, _right_card_hit)
			elif _right_surface != null:
				_right_surface.forward_pointer(_right_pending, _right_point)
				_right_surface.forward_pointer(event, _right_point)
			_right_pending = null
			_right_surface = null
			_right_card_hit = {}
			get_viewport().set_input_as_handled()
			return
		if not event.pressed and _right_look:
			_right_look = false
			return
		var under := surface_at(event.position)
		if event.pressed and not under.is_empty() and str((under.surface as WorldSurface).surface_id) in ["map", "handboard"]:
			_right_pending = event.duplicate()
			_right_surface = under.surface
			_right_card_hit = {}
			_right_point = under.position
			_right_travel = 0
			return
		if event.pressed and (under.is_empty() or str((under.surface as WorldSurface).surface_id) not in ["map", "handboard"]):
			_release_text_focus()
			_right_look = true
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
			if event is InputEventMouseButton and event.pressed: _release_text_focus()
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
	var obstruction := _foreground_obstruction(pointer)
	for surface: WorldSurface in surfaces.values():
		var hit := surface.hit_test(player.camera, pointer)
		if not hit.is_empty() and obstruction + 0.03 < float(hit.distance): continue
		if not hit.is_empty() and (best.is_empty() or float(hit.distance) < float(best.distance)):
			best = hit
			best["surface"] = surface
	return best


func mechanism_at(pointer: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var obstruction := _foreground_obstruction(pointer)
	var reference_obstruction := _reference_map_distance(pointer)
	var deck_obstruction := _deck_distance(pointer)
	for mechanism: Node in [mechanical_radio, ranging, workshop]:
		var hit: Dictionary = mechanism.hit_test(player.camera, pointer)
		if not hit.is_empty() and deck_obstruction + 0.03 < float(hit.distance): continue
		if not hit.is_empty() and reference_obstruction + 0.03 < float(hit.distance): continue
		if mechanism != ranging and not hit.is_empty() and obstruction + 0.03 < float(hit.distance): continue
		if not hit.is_empty() and (best.is_empty() or float(hit.distance) < float(best.distance)):
			best = hit
			best["mechanism"] = mechanism
	return best


func _foreground_obstruction(pointer: Vector2) -> float:
	var obstruction := ranging.occlusion_distance(player.camera, pointer) if ranging != null else INF
	obstruction = minf(obstruction, player.watch_occlusion_distance(pointer))
	obstruction = minf(obstruction, player.manual_occlusion_distance(pointer))
	return minf(obstruction, minf(_reference_map_distance(pointer), _deck_distance(pointer)))


func _deck_distance(pointer: Vector2) -> float:
	var origin := tower.world_to_post(player.camera.project_ray_origin(pointer))
	var direction := tower.global_basis.inverse() * player.camera.project_ray_normal(pointer)
	var plane_y := Tower.ROOF_Y
	if origin.y >= Tower.ROOF_Y and direction.y < -0.00001:
		plane_y = Tower.ROOF_Y
	elif origin.y <= Tower.ROOF_UNDERSIDE_Y and direction.y > 0.00001:
		plane_y = Tower.ROOF_UNDERSIDE_Y
	else:
		return INF
	var distance := (plane_y - origin.y) / direction.y
	if distance <= 0: return INF
	var point := origin + direction * distance
	var at := Vector2(point.x, point.z)
	return distance if Tower.ROOF_BOUNDS.has_point(at) and not Tower.ROOF_OPENING.has_point(at) else INF


func _on_post_changed(_post_id: String) -> void:
	tower.configure_post(Game.current_post)
	var reflections := get_node_or_null("ObservationRoomReflections") as ReflectionProbe
	if reflections != null:
		reflections.global_position = tower.post_to_world(Vector3(0, Tower.FLOOR_Y + 1.65, 0))
		reflections.rotation.y = tower.rotation.y


func _on_assignment_started(_assignment: Dictionary) -> void:
	_cancel_pointer_drag()
	player.reset_post()
	ranging.reset_equipment()
	tower._update_paper()


func _reference_map_distance(pointer: Vector2) -> float:
	if surfaces.has("reference_map"):
		var paper := (surfaces.reference_map as WorldSurface).ray_projection(player.camera, pointer)
		if not paper.is_empty(): return float(paper.distance)
	return INF


func interactable_at(pointer: Vector2) -> Dictionary:
	var card_hit := _visible_card_hit(pointer)
	if not card_hit.is_empty(): return card_hit
	var paper := surface_at(pointer)
	var hardware := mechanism_at(pointer)
	return hardware if not hardware.is_empty() and (paper.is_empty() or float(hardware.distance) < float(paper.distance)) else paper


func _visible_card_hit(pointer: Vector2) -> Dictionary:
	if card_drag == null: return {}
	var hit := card_drag.hit_test(player.camera, pointer)
	if hit.is_empty() or _foreground_obstruction(pointer) + 0.003 < float(hit.distance): return {}
	var paper := surface_at(pointer)
	if not paper.is_empty() and float(paper.distance) + 0.003 < float(hit.distance): return {}
	var hardware := mechanism_at(pointer)
	if not hardware.is_empty() and float(hardware.distance) + 0.003 < float(hit.distance): return {}
	var station := _hovered_station(pointer)
	if not station.is_empty() and player.camera.global_position.distance_to(station.pos) + 0.003 < float(hit.distance): return {}
	return hit


func _text_entry_has_focus() -> bool:
	if _keyboard_surface == null: return false
	var focused := _keyboard_surface.viewport.gui_get_focus_owner()
	return focused is TextEdit or focused is LineEdit


func _release_text_focus() -> void:
	if _keyboard_surface != null:
		var focused := _keyboard_surface.viewport.gui_get_focus_owner()
		if focused != null: focused.release_focus()
	_keyboard_surface = null


func start_assignment(post_id: String, mission_id: String, seed: int = -1) -> bool:
	_notice_time = 0.0
	if not Game.start_assignment(post_id, mission_id, seed):
		return false
	Sound.start_session()
	set_mode("walk")
	return true


func _restart_assignment() -> void:
	var request := Game.assignment.duplicate()
	if not request.is_empty():
		start_assignment(str(request.post_id), str(request.mission_id), int(request.seed))


func set_mode(new_mode: String) -> void:
	if mode == "voice_settings": (views.voice_settings as VoiceSettingsView).closed()
	_cancel_ptt()
	Game.radio.cancel_pending_transmissions()
	if voice != null: voice.cancel()
	mode = new_mode
	for key: String in ["title", "pause", "debrief", "voice_settings"]:
		(views[key] as Control).visible = key == mode
	player.active = mode == "walk"
	player.tool_mode = mode
	ranging.enabled = mode == "walk"
	if mode != "walk": ranging.lower_optics()
	player.camera.make_current()
	_cancel_pointer_drag()
	_release_text_focus()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Game.paused = mode != "walk"
	if mode == "title": (views.title as TitleView).opened()
	elif mode == "voice_settings": (views.voice_settings as VoiceSettingsView).opened()


func _open_tool(which: String) -> void:
	if mode != "walk": return
	_release_text_focus()
	_cancel_pointer_drag()
	if ranging.optics_active and which in ["compass", "handboard", "map", "watch", "manual"]: ranging.lower_optics()
	if which in ["compass", "map", "binoculars", "rangefinder", "deploy", "watch"]: player.manual_raised = false
	if which in ["compass", "map", "binoculars", "rangefinder", "deploy"]: player.watch_raised = false
	match which:
		"manual":
			player.manual_raised = not player.manual_raised
			if player.manual_raised:
				player.map_raised = false
				player.compass_raised = false
				player.watch_raised = false
				ranging.stow()
		"watch":
			player.watch_raised = not player.watch_raised
			if player.watch_raised:
				player.map_raised = false
				player.compass_raised = false
				ranging.stow()
		"compass":
			player.compass_raised = not player.compass_raised
			if player.compass_raised:
				player.map_raised = false
				ranging.stow()
		"handboard":
			player.handboard_raised = not player.handboard_raised
			if player.handboard_raised: player.map_raised = false
		"map":
			player.map_raised = not player.map_raised
			if player.map_raised:
				player.handboard_raised = false
				player.compass_raised = false
				ranging.stow()
		"binoculars":
			player.map_raised = false
			player.compass_raised = false
			player.handboard_raised = false
			ranging.toggle_binoculars()
		"rangefinder":
			player.map_raised = false
			player.compass_raised = false
			player.handboard_raised = false
			ranging.toggle_rangefinder()
			_show_notice(ranging.status)
		"lower_binoculars": ranging.lower_binoculars()
		"deploy":
			if not ranging.deploy(): _show_notice(ranging.status)
	Sound.paper()


func _cancel_pointer_drag() -> void:
	_drag_mechanism = null
	_drag_surface = null
	_right_pending = null
	_right_surface = null
	_right_card_hit = {}
	_right_look = false
	_right_travel = 0
	mechanical_radio.cancel_drag()
	ranging.cancel_drag()
	if workshop != null: workshop.cancel_drag()
	(views.map as MapView).cancel_drag()
	if card_drag != null: card_drag.cancel_drag()


func _use_station(station: Dictionary) -> void:
	match str(station.id):
		"radio_log_note":
			if Game.note_radio_log_line(str(station.get("displayed_text", "")), int(station.get("source_id", -1)), int(station.get("part", 0))):
				_show_notice("Printed radio line copied to your field notes.")
		"clock_note":
			var seconds := tower.clock_seconds_since_midnight()
			Game.note_reading("time", seconds, "Time")
			_show_notice("TIME %s written on your handboard." % Game.format_time_of_day(seconds))
		"frequency_note":
			Game.note_frequency(float(station.get("frequency", Game.mission.frequency)), str(station.get("set_id", Game.mission.get("radio_set", "VHF"))), str(station.get("radio_mode", Game.mission.get("radio_mode", "AM"))))
			_show_notice("AIR frequency written on your handboard.")
		"compass_note":
			Game.note_bearing(player.compass_reading())
			_show_notice("Compass bearing written on your handboard.")
		"card_print":
			Game.print_reference_card()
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


func _on_voice_status(message: String) -> void:
	if message.begins_with("Voice settings saved locally") or message.begins_with("Voice settings ready") or message.begins_with("Saved voice keys removed"): return
	_show_notice(message)


func _hovered_station(pointer: Vector2 = Vector2(-1, -1)) -> Dictionary:
	var at := get_viewport().get_mouse_position() if pointer.x < 0 else pointer
	var origin := player.camera.project_ray_origin(at)
	var direction := player.camera.project_ray_normal(at)
	var best: Dictionary = {}
	var best_distance := INF
	var obstruction := _foreground_obstruction(at)
	var targets: Array = tower.stations.duplicate()
	targets.append_array(player.compass_targets())
	targets.append_array(player.watch_targets())
	for station: Dictionary in targets:
		var offset: Vector3 = station.pos - origin
		var distance := offset.length()
		if obstruction + 0.03 < distance: continue
		if distance > 6.5 or distance < 0.01: continue
		if station.has("hit_anchor"):
			var anchor: Node3D = station.hit_anchor
			var inverse := anchor.global_transform.affine_inverse()
			var local_origin := inverse * origin
			var local_direction := inverse.basis * direction
			if absf(local_direction.z) < 0.00001: continue
			var depth := -local_origin.z / local_direction.z
			var point := local_origin + local_direction * depth
			var face_point := Vector2(point.x, point.y)
			var inside := (station.hit_rect as Rect2).has_point(face_point)
			if station.has("hit_circle"):
				inside = inside and face_point.length_squared() <= pow(float(station.hit_circle), 2)
			if depth > 0 and inside and distance < best_distance:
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
		"card_print": return "Print a RADIO PRESETS card" if Game.reference_card_kind == "radio" else "Print a FIELD DATA card"
		"wind_direction": return "Write wind direction"
		"wind_speed": return "Write wind speed"
	return str(station.get("prompt", ""))


func _on_station_action(action: String) -> void:
	match action:
		"manual_next", "manual_previous":
			var pages: Array = (views.manual_left as RadioManualView).pages
			_manual_spread = clampi(_manual_spread + (2 if action == "manual_next" else -2), 0, maxi(0, pages.size() - 2))
			(views.manual_left as RadioManualView).set_page(_manual_spread)
			(views.manual_right as RadioManualView).set_page(_manual_spread + 1)
			Sound.paper()
		"voice_settings":
			_voice_return_mode = mode
			set_mode("voice_settings")
		"voice_settings_back": set_mode(_voice_return_mode)
		"start":
			var home := views.title as TitleView
			start_assignment(home.selected_post, home.selected_mission, home.selected_seed)
		"resume": set_mode("walk")
		"restart": _restart_assignment()
		"continue": _after_debrief()
		"quit":
			Game.leave_assignment()
			set_mode("title")


func _toggle_audio() -> void:
	Sound.start_session()
	Sound.set_muted(not Sound.is_muted())
	if not Sound.is_muted(): Sound.click()


func _radio_within_reach() -> bool:
	if player == null or tower == null or tower.radio_model == null: return false
	var local := tower.world_to_post(player.global_position)
	if absf(local.y - Tower.FLOOR_Y) > 0.45: return false
	return player.global_position.distance_to(tower.radio_model.global_position) <= 3.0


func _begin_ptt(from_mouse: bool = false) -> void:
	if mode != "walk" or not _ptt_context.is_empty(): return
	if not _radio_within_reach():
		_show_notice("Stand near the radio to use its handset.")
		return
	var problem := voice.ready_problem()
	if problem != "":
		_show_notice(problem + " Open VOICE SETTINGS from the atlas or pause menu.")
		return
	_utterance_serial += 1
	var context: Dictionary = Game.radio.begin_transmission("operator-%d" % _utterance_serial)
	if context.is_empty():
		_show_notice(Game.radio.status)
		return
	if not voice.begin_ptt(context):
		Game.radio.cancel_transmission(context)
		return
	_ptt_context = context
	_ptt_mouse = from_mouse
	voice.cancel_speech(Game.radio.tx_slot)
	mechanical_radio.ptt_active = true


func _end_ptt() -> void:
	if _ptt_context.is_empty(): return
	var context := _ptt_context
	_ptt_context = {}
	_ptt_mouse = false
	mechanical_radio.ptt_active = false
	if Game.radio.finish_transmission(context): voice.end_ptt()
	else: voice.cancel()


func _cancel_ptt() -> void:
	if _ptt_context.is_empty(): return
	Game.radio.cancel_transmission(_ptt_context)
	_ptt_context = {}
	_ptt_mouse = false
	if mechanical_radio != null: mechanical_radio.ptt_active = false
	voice.cancel()


func _on_voice_instruction(context: Dictionary, instruction: Dictionary) -> void:
	var result := Game.radio.submit_instruction(context, instruction)
	if not bool(result.get("accepted", false)): _show_notice(str(result.get("message", "Transmission was not understood.")))


func _on_capture_cancelled(context: Dictionary) -> void:
	Game.radio.cancel_transmission(context)
	if str(_ptt_context.get("utterance_id", "")) == str(context.get("utterance_id", "")):
		_ptt_context = {}
		_ptt_mouse = false
		if mechanical_radio != null: mechanical_radio.ptt_active = false


func _on_radio_traffic(message: Dictionary) -> void:
	if str(message.get("kind", "")) != "pilot": return
	var slots: Array[String] = []
	for slot in message.get("receivers", []): slots.append(str(slot))
	if not slots.is_empty(): voice.speak(message, slots)


func _on_voice_session_stopped() -> void:
	_cancel_ptt()
	voice.cancel()


func _cancel_voice_work() -> void:
	_cancel_ptt()
	Game.radio.cancel_pending_transmissions()
	voice.cancel()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and voice != null: _cancel_voice_work()


func _exit_tree() -> void:
	if is_instance_valid(voice): voice.cancel()


func _on_mission_ended(result: Dictionary) -> void:
	_last_result = result
	(views.debrief as DebriefView).show_result(result)
	set_mode("debrief")


func _after_debrief() -> void:
	var request: Dictionary = _last_result.get("assignment", {})
	if not request.is_empty():
		(views.title as TitleView).select_post(str(request.post_id), bool(_last_result.get("success", false)))
	set_mode("title")


func _build_environment() -> void:
	var haze := Color("9faeae")
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("324e62")
	sky_material.sky_horizon_color = haze
	sky_material.ground_horizon_color = haze
	sky_material.ground_bottom_color = Color("343c31")
	var sky := Sky.new()
	sky.sky_material = sky_material
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.53
	env.ambient_light_color = Color("7f96aa")
	env.ambient_light_sky_contribution = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_light_color = haze
	env.fog_density = 0.000085
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-25.0, -48.0, 0.0)
	sun.light_color = Color("ffe0af")
	sun.light_energy = 1.20
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 160.0
	sun.shadow_bias = 0.035
	add_child(sun)
	# A single static capture gives the authored brass, steel and glass their
	# room reflections in the browser renderer as well as desktop builds.
	var reflections := ReflectionProbe.new()
	reflections.name = "ObservationRoomReflections"
	reflections.position = Vector3(0, Tower.FLOOR_Y + 1.65, 0)
	reflections.size = Vector3(11, 3.4, 8)
	reflections.cull_mask = 1
	reflections.reflection_mask = 1
	reflections.box_projection = true
	reflections.intensity = 0.65
	reflections.max_distance = 16
	reflections.update_mode = ReflectionProbe.UPDATE_ONCE
	add_child(reflections)
