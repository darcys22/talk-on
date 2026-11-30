class_name TitleView
extends StationView
## Country atlas and assignment dossier. Deployment always uses the campaign.

const ATLAS: Texture2D = preload("res://assets/ui/country_atlas.svg")
const ATLAS_RECT := Rect2(38, 150, 738, 505)

var selected_post := "post09"
var selected_mission := "first_light"
var selected_seed := -1
var voice_ready := false
var launch_button: Button
var _pins: Dictionary = {}
var _mission_buttons: Array[Button] = []
var _mission_list: VBoxContainer
var _post_name: Label
var _post_summary: Label
var _mission_summary: Label
var _status: Label
var _random: Button
var _guide: Panel
var _post: Dictionary = {}
var _missions: Array[Dictionary] = []


func _build() -> void:
	design_size = Vector2(1280, 820)
	for post: Dictionary in Game.campaign.catalog():
		var uv: Array = post.atlas_uv
		var at := ATLAS_RECT.position + Vector2(float(uv[0]), float(uv[1])) * ATLAS_RECT.size
		var id := str(post.id)
		var pin := make_button(str(post.number), Rect2(at - Vector2(23, 23), Vector2(46, 46)), func() -> void: select_post(id))
		pin.name = "PostPin" + str(post.number)
		pin.add_theme_font_override("font", display_font())
		pin.add_theme_font_size_override("font_size", 19)
		_pins[id] = pin
	_post_name = make_text("", Rect2(820, 171, 397, 38), 25, AMBER)
	_post_name.add_theme_font_override("font", display_font())
	_post_name.clip_text = true
	_post_summary = _wrapped_label(Rect2(820, 216, 397, 76), 16, PAPER)
	var mission_scroll := ScrollContainer.new()
	mission_scroll.position = Vector2(818, 315)
	mission_scroll.size = Vector2(401, 217)
	mission_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	frame.add_child(mission_scroll)
	_mission_list = VBoxContainer.new()
	_mission_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mission_list.add_theme_constant_override("separation", 12)
	mission_scroll.add_child(_mission_list)
	_mission_summary = _wrapped_label(Rect2(820, 547, 397, 42), 14, PAPER)
	_status = make_text("", Rect2(820, 591, 397, 18), 12, AMBER)
	launch_button = make_button("START TRAINING", Rect2(818, 614, 401, 40), activate_selected, Color("725933"))
	launch_button.name = "StartButton"
	launch_button.add_theme_font_override("font", display_font())
	_random = make_button("SELECT GENERATED POST", Rect2(963, 684, 256, 43), func() -> void: select_post("random"), Color("405b50"))
	_random.name = "RandomAssignmentButton"
	make_button("EXIT", Rect2(38, 771, 85, 31), func() -> void: action_requested.emit("quit"), STEEL, true)
	var guide_button := make_button("OPERATOR'S GUIDE", Rect2(135, 771, 191, 31), func() -> void: _guide.show(), STEEL, true)
	guide_button.name = "OperatorGuideButton"
	var settings_button := make_button("VOICE SETTINGS", Rect2(338, 771, 167, 31), func() -> void: action_requested.emit("voice_settings"), STEEL, true)
	settings_button.name = "VoiceSettingsButton"
	_build_guide()
	select_post(selected_post)


func _wrapped_label(rect: Rect2, pixels: int, color: Color) -> Label:
	var label := make_text("", rect, pixels, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _build_guide() -> void:
	_guide = Panel.new()
	_guide.name = "OperatorGuide"
	_guide.position = Vector2(145, 122)
	_guide.size = Vector2(990, 570)
	_guide.mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color("253128")
	style.border_color = BRASS
	style.set_border_width_all(3)
	style.set_corner_radius_all(7)
	style.shadow_size = 30
	style.shadow_color = Color(0, 0, 0, 0.65)
	_guide.add_theme_stylebox_override("panel", style)
	frame.add_child(_guide)
	var text := RichTextLabel.new()
	text.position = Vector2(38, 30)
	text.size = Vector2(914, 450)
	text.add_theme_font_override("normal_font", mono_font())
	text.add_theme_font_size_override("normal_font_size", 20)
	text.add_theme_color_override("default_color", PAPER)
	text.text = "OPERATOR'S BRIEF\n\nFirst light is an untimed, three-lesson introduction. Finish it to open the other posts.\n\n1. Read the orders. Click AIR frequencies and the clock to note them.\n2. Walk upstairs. B observes; C raises a sighting compass.\n3. R carries the rangefinder; P places it. Click its eyepiece to look.\n   Wheel zooms; RNG measures the surface under the crosshair.\n   R leaves it; click AZT / RNG / ELE readings to note them.\n4. At the large table, drag bearing lines and range circles. Mark the fix.\n5. Power the radio. Program R1-R5 and assign flight channels to A/B.\n6. Near the radio, hold T. Say callsign, grid and heading; release to send.\n7. Listen and check the wall log. Say READBACK CORRECT, SAY AGAIN or CORRECTION.\n8. X switches transmit A/B. Say CLEARED HOT on approach; ABORT cancels.\n   Both receivers listen. Separate flights can run together.\n\nWASD walk / RIGHT-DRAG look / TAB notes / M map / Q watch\nN opens the radio manual beside TAB notes. Turn pages on the book.\nOperate controls on the objects. Click log lines to copy their text."
	_guide.add_child(text)
	var close := Button.new()
	close.text = "BACK TO THE ATLAS"
	close.position = Vector2(628, 501)
	close.size = Vector2(323, 42)
	close.add_theme_font_override("font", display_font())
	close.add_theme_font_size_override("font_size", 17)
	close.pressed.connect(func() -> void: _guide.hide())
	_guide.add_child(close)
	_guide.hide()


func select_post(post_id: String, prefer_next: bool = true) -> void:
	selected_post = post_id
	selected_seed = -1
	_post = {}
	if post_id == "random":
		_post = {"title": "FIELD ASSIGNMENT", "name": "Uncharted post", "summary": "A new tower facing, surrounding terrain and target challenge on every dispatch."}
		_missions = [{"id": "random", "title": "Generated assignment", "summary": "Fresh terrain, landmarks, wind, targets and flight channels.", "difficulty": 3, "tutorial": false, "completed": false, "unlocked": Game.campaign.can_launch("random", "random")}]
	else:
		for post: Dictionary in Game.campaign.catalog():
			if str(post.id) == post_id: _post = post
		_missions = Game.campaign.missions_for(post_id)
	if _missions.is_empty(): return
	if prefer_next or not _missions.any(func(mission: Dictionary) -> bool: return str(mission.id) == selected_mission):
		selected_mission = str(_missions[0].id)
		for mission: Dictionary in _missions:
			if bool(mission.unlocked) and not bool(mission.completed):
				selected_mission = str(mission.id)
				break
	_refresh()


func _select_mission(index: int) -> void:
	if index < _missions.size():
		selected_mission = str(_missions[index].id)
		_refresh()


func _ensure_mission_buttons(count: int) -> void:
	while _mission_buttons.size() < count:
		var index := _mission_buttons.size()
		var button := make_button("", Rect2(0, 0, 401, 64), func() -> void: _select_mission(index), Color("4b5140"))
		button.name = "MissionChoice%d" % (index + 1)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size = Vector2(0, 64)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 15)
		button.reparent(_mission_list)
		_mission_buttons.append(button)


func _refresh() -> void:
	if launch_button == null: return
	_ensure_mission_buttons(_missions.size())
	_post_name.text = str(_post.get("title", "POST")) if selected_post == "random" else str(_post.get("title", "POST")) + " / " + str(_post.get("name", ""))
	_post_summary.text = str(_post.get("summary", ""))
	for index in _mission_buttons.size():
		var button := _mission_buttons[index]
		button.visible = index < _missions.size()
		if not button.visible: continue
		var mission: Dictionary = _missions[index]
		var selected := str(mission.id) == selected_mission
		var condition := "COMPLETED" if bool(mission.completed) else ("AVAILABLE" if bool(mission.unlocked) else "LOCKED")
		var level := "UNTIMED TRAINING" if bool(mission.tutorial) else "DIFFICULTY %d" % int(mission.difficulty)
		button.text = "%02d  %s\n    %s / %s" % [index + 1, str(mission.title), level, condition]
		button.add_theme_color_override("font_color", AMBER if selected else (PAPER if bool(mission.unlocked) else Color("a2aa98")))
		for state: String in ["normal", "hover", "pressed", "focus"]:
			var box := button.get_theme_stylebox(state).duplicate() as StyleBoxFlat
			box.border_color = BRASS.lightened(0.3) if selected else Color("141d16")
			box.set_border_width_all(2 if selected else 1)
			button.add_theme_stylebox_override(state, box)
		if selected:
			_mission_summary.text = str(mission.summary)
			launch_button.text = "START TRAINING" if bool(mission.tutorial) else "DEPLOY TO POST"
	var unlocked := Game.campaign.can_launch(selected_post, selected_mission)
	launch_button.disabled = not unlocked
	_status.text = "READY FOR DISPATCH" if unlocked else ("FINISH FIRST LIGHT TO UNLOCK" if not Game.campaign.tutorial_complete() else "COMPLETE THE PRECEDING ASSIGNMENT")
	if Game.campaign.profile_error != "": _status.text = "PROGRESS SAVE UNAVAILABLE"
	_random.disabled = not Game.campaign.tutorial_complete()
	for post: Dictionary in Game.campaign.catalog():
		var pin := _pins[str(post.id)] as Button
		pin.tooltip_text = str(post.name) + (" — complete training to unlock" if not bool(post.unlocked) else "")
		for state: String in ["normal", "hover", "pressed", "focus"]:
			var box := pin.get_theme_stylebox(state).duplicate() as StyleBoxFlat
			box.set_corner_radius_all(23)
			box.bg_color = Color("8c7040") if str(post.id) == selected_post else (Color("384e40") if bool(post.unlocked) else Color("3c4440"))
			box.border_color = AMBER if str(post.id) == selected_post else Color("a6a17c")
			pin.add_theme_stylebox_override(state, box)
	queue_redraw()


func opened() -> void:
	if frame == null: return
	select_post(selected_post, false)
	queue_redraw()


func activate_selected() -> void:
	if _guide != null and _guide.visible:
		_guide.hide()
	elif Game.campaign.can_launch(selected_post, selected_mission):
		action_requested.emit("start")


func _draw() -> void:
	if frame == null: return
	begin_panel()
	plate(Rect2(Vector2.ZERO, design_size), Color("253128"), 8)
	legend("TALK-ON", Vector2(40, 77), 59, PAPER)
	legend("FIELD COMMAND / POST ASSIGNMENTS", Vector2(44, 106), 15, BRASS.lightened(0.5))
	draw_line(Vector2(40, 128), Vector2(1238, 128), BRASS, 2)
	plate(Rect2(890, 31, 347, 77), Color("172219"), 3)
	var complete := 0
	var total := 0
	for post: Dictionary in Game.campaign.catalog():
		complete += int(post.completed_count)
		total += (post.missions as Array).size()
	legend("SERVICE RECORD", Vector2(910, 60), 19, AMBER)
	legend("%02d / %02d ASSIGNMENTS COMPLETE" % [complete, total], Vector2(910, 89), 14, PAPER)
	draw_texture_rect(ATLAS, ATLAS_RECT, false)
	legend("THE BORDER PROVINCES", Vector2(58, 177), 15, Color("e2d6ad"))
	legend("N", Vector2(ATLAS_RECT.position.x + ATLAS_RECT.size.x * 0.89 - 7, 208), 18, AMBER)
	legend("QUARRY HIGHLANDS", ATLAS_RECT.position + Vector2(0.42, 0.18) * ATLAS_RECT.size, 13, INK)
	legend("LOWER RIVER", ATLAS_RECT.position + Vector2(0.30, 0.80) * ATLAS_RECT.size, 14, INK)
	for post: Dictionary in Game.campaign.catalog():
		var uv: Array = post.atlas_uv
		var at := ATLAS_RECT.position + Vector2(float(uv[0]), float(uv[1])) * ATLAS_RECT.size
		var selected := str(post.id) == selected_post
		if selected: draw_arc(at, 31, 0, TAU, 64, Color("dfc58b"), 2, true)
		var label_at := at + Vector2(37, -9)
		var name := str(post.name).to_upper()
		var status := "%d / %d COMPLETE" % [int(post.completed_count), (post.missions as Array).size()] if bool(post.unlocked) else "TRAINING REQUIRED"
		var width := maxf(mono_font().get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x,
			mono_font().get_string_size(status, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x) + 16
		var label_rect := Rect2(label_at + Vector2(-6, -17), Vector2(width, 40))
		draw_rect(label_rect, Color(0.08, 0.13, 0.12, 0.94))
		draw_rect(label_rect, Color(BRASS, 0.65), false, 1)
		legend(name, label_at, 14, AMBER if selected else PAPER)
		legend(status, label_at + Vector2(0, 18), 11, PAPER.darkened(0.07))
	plate(Rect2(796, 150, 445, 505), Color("1d2a21"), 5)
	draw_line(Vector2(820, 299), Vector2(1216, 299), BRASS.darkened(0.3), 1)
	plate(Rect2(38, 670, 1203, 77), Color("263d34"), 4)
	legend("RANDOM FIELD ASSIGNMENT", Vector2(59, 701), 23, AMBER)
	legend("A different tower facing, terrain, wind and target challenge." if Game.campaign.tutorial_complete() else "Complete First light to open generated posts and operational assignments.", Vector2(61, 728), 14, PAPER)
	legend("KEYS SAVED / CHECK YOUR MICROPHONE IN VOICE SETTINGS" if voice_ready else "SET UP YOUR MICROPHONE AND API KEYS IN VOICE SETTINGS", Vector2(527, 766), 11, AMBER)
	legend("HOLD T: TALK / X: A-B / N: MANUAL / TAB: NOTES", Vector2(527, 791), 12, PAPER.darkened(0.05))
	for at: Vector2 in [Vector2(17, 17), Vector2(1263, 17), Vector2(17, 803), Vector2(1263, 803)]: screw(at)
