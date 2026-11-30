class_name CardDrag
extends Node3D
## Individually authored reference cards, dragged onto real working surfaces.

const CARD_SIZE := Vector2(0.13, 0.09)
const MOUNT_SCALES := {"printer": 1.4, "handboard": 1.4, "map": 6.0, "radio": 4.0}
const RADIO_RECT := Rect2(-1.23, 0.18, 2.46, 2.14)
const FACE_GAP := 0.003

class PrintedFace extends Control:
	const FONT: Font = preload("res://assets/ui/fonts/BarlowCondensed-SemiBold.ttf")
	var snapshot: Dictionary = {}

	func _draw() -> void:
		var ink := Color("29372f")
		var red := Color("8d4435")
		draw_rect(Rect2(Vector2.ZERO, size), Color("ded0a7"))
		for line in range(12, 708, 13):
			draw_line(Vector2(0, line), Vector2(1024, line), Color(0.3, 0.25, 0.15, 0.025), 1)
		draw_rect(Rect2(30, 28, 964, 652), Color("918568"), false, 3)
		draw_rect(Rect2(42, 40, 940, 628), Color("a59673"), false, 1)
		if str(snapshot.get("kind", "field")) == "radio":
			_draw_radios(ink, red)
			return
		_write("FIELD DATA / %03d" % int(snapshot.get("serial", 0)), Vector2(64, 88), 52, ink)
		draw_line(Vector2(64, 110), Vector2(960, 110), ink, 2)
		draw_rect(Rect2(822, 48, 138, 54), red, false, 2)
		_write("T9", Vector2(858, 90), 52, red)
		_write("GRID", Vector2(64, 154), 42, ink)
		_write(str(snapshot.get("grid", "--- ---")), Vector2(56, 284), 156, red)
		draw_line(Vector2(64, 310), Vector2(960, 310), ink, 3)
		_write("BEARING", Vector2(64, 370), 44, ink)
		_write("RANGE / m", Vector2(548, 370), 44, ink)
		_write("%05.1f°" % float(snapshot.get("bearing", 0)), Vector2(60, 479), 108, ink)
		_write(str(int(round(float(snapshot.get("range", 0))))), Vector2(544, 479), 108, ink)
		draw_line(Vector2(64, 510), Vector2(960, 510), ink, 3)
		_write("AIR NET", Vector2(64, 567), 42, ink)
		var frequency := float(snapshot.get("frequency", 0))
		_write("%.3f" % frequency if frequency > 0 else "---.---", Vector2(60, 660), 102, ink)
		var net := "%s %s" % [snapshot.get("radio_set", ""), snapshot.get("mode", "")]
		_write(net.strip_edges(), Vector2(690, 645), 48, ink)

	func _draw_radios(ink: Color, red: Color) -> void:
		_write("RADIO PRESETS", Vector2(64, 93), 64, ink)
		_write("%03d" % int(snapshot.get("serial", 0)), Vector2(836, 90), 50, red)
		draw_line(Vector2(64, 116), Vector2(960, 116), ink, 3)
		var memories: Array = snapshot.get("memories", [])
		var row_height := 512.0 / maxi(memories.size(), 1)
		var number_size := int(clampf(row_height * 0.70, 68, 104))
		var callsign_size := int(clampf(row_height * 0.55, 52, 88))
		var frequency_size := int(clampf(row_height * 0.98, 88, 152))
		var type_size := int(clampf(row_height * 0.36, 36, 52))
		for index in memories.size():
			var memory: Dictionary = memories[index]
			var top := 134.0 + index * row_height
			var baseline := top + row_height * 0.78
			_write(str(memory.radio_id), Vector2(64, baseline), number_size, red)
			_write_fitted("%.3f" % float(memory.frequency), Vector2(172, baseline), frequency_size, 440, ink)
			var callsign := str(memory.get("callsign", ""))
			var identity := callsign.to_upper() if callsign != "" else "SAVED CHANNEL"
			_write_fitted(identity, Vector2(650, top + row_height * 0.47), callsign_size, 310, ink)
			_write_fitted("%s / %s" % [str(memory.type), str(memory.mode)], Vector2(650, top + row_height * 0.86), type_size, 310, ink)
			draw_line(Vector2(64, top + row_height - 1), Vector2(960, top + row_height - 1), Color(ink, 0.3), 1)

	func _write_fitted(value: String, at: Vector2, pixels: int, width: float, color: Color) -> void:
		var text_width := FONT.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
		_write(value, at, mini(pixels, int(floor(pixels * width / maxf(text_width, 1.0)))), color)

	func _write(value: String, at: Vector2, pixels: int, color: Color) -> void:
		draw_string(FONT, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)


var cards: Dictionary = {}
var card: Node3D:
	get: return cards.get(Game.active_card_serial)
var _faces: Dictionary = {}
var _main: Node
var _tower: Node3D
var _surfaces: Dictionary
var _dragging := false
var _source_mount := ""
var _source_uv := Vector2.ZERO
var _drag_serial := -1
var _grab := Vector2.ZERO
var _pointer := Vector2.ZERO
var _radio_plane_z := 1.004
var _radio_meshes: Array[Node] = []
var _clamping_offsets := false


static func mount_scale(mount: String) -> float:
	return float(MOUNT_SCALES.get(mount, MOUNT_SCALES.handboard))


static func mounted_size(mount: String) -> Vector2:
	return CARD_SIZE * mount_scale(mount)


func bind(owner_main: Node, owner_tower: Node3D, world_surfaces: Dictionary) -> void:
	_main = owner_main
	_tower = owner_tower
	_surfaces = world_surfaces
	var radio: Node3D = _tower.radio_model
	_radio_meshes = radio.find_children("*", "MeshInstance3D", true, false)
	var mount := radio.find_child("ReferenceCardMount", true, false) as Node3D
	if mount != null:
		_radio_plane_z = (radio.global_transform.affine_inverse() * mount.global_position).z
	Game.data_card_changed.connect(_state_changed)
	_state_changed()


func _make_card(serial: int) -> void:
	var model := ImportedAssets.make("reference_card")
	model.name = "ReferenceCard%03d" % serial
	add_child(model)
	cards[serial] = model
	var paper := model.find_child("ReferenceCardPaper", true, false) as MeshInstance3D
	assert(paper != null, "Reference card needs its authored paper mesh.")
	var viewport := SubViewport.new()
	viewport.name = "PrintedReferenceFace%03d" % serial
	viewport.size = Vector2i(1024, 708)
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(viewport)
	var face := PrintedFace.new()
	face.size = Vector2(viewport.size)
	face.snapshot = Game.get_data_card(serial).snapshot
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport.add_child(face)
	_faces[serial] = face
	var material := StandardMaterial3D.new()
	material.albedo_texture = viewport.get_texture()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.roughness = 0.95
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	paper.material_override = material


func _state_changed() -> void:
	if _clamping_offsets: return
	_clamping_offsets = true
	for serial: int in Game.data_card_serials():
		var mount := str(Game.get_data_card(serial).mount)
		if mount not in ["map", "handboard", "radio"]: continue
		var physical_size: Vector2 = RADIO_RECT.size if mount == "radio" else (_surfaces[mount] as WorldSurface).physical_size
		Game.set_card_offset(mount, _clamp_uv(Game.card_offset(mount, serial), physical_size, mount), serial)
	_clamping_offsets = false
	if _dragging:
		var physical := Game.get_data_card(_drag_serial)
		if physical.is_empty() or str(physical.mount) != "": _dragging = false
	for serial: int in cards.keys():
		if not Game.has_data_card(serial):
			(cards[serial] as Node3D).hide()
			(cards[serial] as Node3D).queue_free()
			((_faces[serial] as Control).get_viewport() as SubViewport).queue_free()
			cards.erase(serial)
			_faces.erase(serial)
	for serial: int in Game.data_card_serials():
		if not cards.has(serial): _make_card(serial)
	_update_pose()


func _process(_delta: float) -> void:
	_update_pose()


func _update_pose() -> void:
	var ordered := Game.data_card_serials()
	ordered.sort_custom(func(a: int, b: int) -> bool: return int(Game.get_data_card(a).order) < int(Game.get_data_card(b).order))
	var ranks: Dictionary = {}
	for serial: int in ordered:
		var mount := str(Game.get_data_card(serial).mount)
		var rank := int(ranks.get(mount, 0))
		ranks[mount] = rank + 1
		if cards.has(serial): _update_card_pose(serial, cards[serial], rank)


func _update_card_pose(serial: int, model: Node3D, rank: int) -> void:
	model.visible = _main.mode == "walk" and not _main.ranging.optics_active
	if not model.visible: return
	var physical := Game.get_data_card(serial)
	var camera: Camera3D = _main.player.camera
	if _dragging and serial == _drag_serial:
		var card_scale := mount_scale("handboard")
		var direction := camera.project_ray_normal(_pointer)
		var distance := 0.30 / maxf(direction.dot(-camera.global_basis.z), 0.2)
		var position := camera.project_ray_origin(_pointer) + direction * distance
		position -= (camera.global_basis.x * _grab.x + camera.global_basis.y * _grab.y) * card_scale
		var basis := camera.global_basis.orthonormalized() * Basis.from_scale(Vector3(card_scale, card_scale, 1))
		model.global_transform = Transform3D(basis, position)
		_set_layers(model, 2)
		return
	var lift := FACE_GAP + rank * 0.0015
	var card_scale := mount_scale(str(physical.mount))
	var scale_basis := Basis.from_scale(Vector3(card_scale, card_scale, 1))
	match str(physical.mount):
		"map", "handboard":
			var surface: WorldSurface = _surfaces[str(physical.mount)]
			var uv := Game.card_offset("", serial)
			var at := Vector3((uv.x - 0.5) * surface.physical_size.x, (0.5 - uv.y) * surface.physical_size.y, lift)
			model.global_transform = Transform3D(surface.global_basis.orthonormalized() * scale_basis, surface.to_global(at))
			_set_layers(model, 2 if str(physical.mount) == "handboard" else 4)
		"radio":
			var radio: Node3D = _tower.radio_model
			var uv := Game.card_offset("radio", serial)
			var xy := Vector2(RADIO_RECT.position.x + uv.x * RADIO_RECT.size.x, RADIO_RECT.end.y - uv.y * RADIO_RECT.size.y)
			var basis := radio.global_basis.orthonormalized() * scale_basis
			model.global_transform = Transform3D(basis, radio.to_global(Vector3(xy.x, xy.y, _radio_face_depth(xy) + rank * 0.0015)))
			_set_layers(model, 4)
		"printer":
			var tray: Node3D = _tower.card_output_anchor
			var basis := tray.global_basis.orthonormalized() * Basis.from_euler(Vector3(-PI * 0.5, 0, 0)) * scale_basis
			model.global_transform = Transform3D(basis, tray.to_global(Vector3(rank * 0.002, 0.006 + rank * 0.002, rank * 0.0015)))
			_set_layers(model, 4)
		_:
			model.global_transform = Transform3D(camera.global_basis.orthonormalized() * scale_basis, camera.to_global(Vector3(-0.20 + rank * 0.015, -0.05, -0.45 - rank * 0.002)))
			_set_layers(model, 2)


func _set_layers(node: Node, layer: int) -> void:
	if node is VisualInstance3D:
		node.layers = layer
	for child in node.get_children():
		_set_layers(child, layer)


func card_position(serial: int = -1) -> Vector3:
	var model := cards.get(Game.active_card_serial if serial < 0 else serial) as Node3D
	return model.global_position if model != null else Vector3.ZERO


func hit_test(camera: Camera3D, pointer: Vector2, allow_outside: bool = false) -> Dictionary:
	if _dragging and allow_outside and cards.has(_drag_serial):
		return {"id": "reference_card", "serial": _drag_serial, "distance": camera.global_position.distance_to(card_position(_drag_serial)), "prompt": "Release onto the clipboard, map or radio; right-click cancels."}
	var best: Dictionary = {}
	for serial: int in cards:
		var model := cards[serial] as Node3D
		if not model.is_visible_in_tree(): continue
		var inverse := model.global_transform.affine_inverse()
		var origin := inverse * camera.project_ray_origin(pointer)
		var direction := inverse.basis * camera.project_ray_normal(pointer)
		if direction.z >= -0.00001: continue
		var depth := (0.001 - origin.z) / direction.z
		if depth <= 0: continue
		var at := origin + direction * depth
		if absf(at.x) > CARD_SIZE.x * 0.5 or absf(at.y) > CARD_SIZE.y * 0.5: continue
		var distance := camera.global_position.distance_to(model.to_global(at))
		if best.is_empty() or distance < float(best.distance):
			best = {"id": "reference_card", "serial": serial, "position": model.to_global(at), "distance": distance, "grab": Vector2(at.x, at.y), "prompt": "Drag reference card to place it. Right-click to discard it."}
	return best


func handle_pointer(event: InputEventMouse, hit: Dictionary = {}) -> void:
	if event is InputEventMouseMotion and _dragging:
		_pointer = event.position
		_update_pose()
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if _dragging:
				cancel_drag()
			elif not hit.is_empty():
				Game.discard_data_card(int(hit.get("serial", Game.active_card_serial)))
				Sound.paper()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and not hit.is_empty() and not _dragging:
				_drag_serial = int(hit.get("serial", Game.active_card_serial))
				var physical := Game.get_data_card(_drag_serial)
				if physical.is_empty(): return
				_source_mount = str(physical.mount)
				_source_uv = Game.card_offset("", _drag_serial)
				_grab = hit.get("grab", Vector2.ZERO)
				_pointer = event.position
				if _source_mount != "" and not Game.take_data_card(_drag_serial): return
				_dragging = true
				_update_pose()
			elif not event.pressed and _dragging:
				_pointer = event.position
				var drop := _drop_target(_main.player.camera, _pointer)
				if drop.is_empty():
					cancel_drag()
				else:
					_dragging = false
					Game.attach_data_card(str(drop.mount), drop.uv, _drag_serial)
					Sound.paper()
					_update_pose()


func is_dragging() -> bool:
	return _dragging


func cancel_drag() -> void:
	if not _dragging: return
	_dragging = false
	var physical := Game.get_data_card(_drag_serial)
	if not physical.is_empty() and str(physical.mount) == "" and _source_mount != "":
		Game.attach_data_card(_source_mount, _source_uv, _drag_serial)
	_update_pose()


func _drop_target(camera: Camera3D, pointer: Vector2) -> Dictionary:
	var closest: Dictionary = {}
	var obstruction: float = _main._foreground_obstruction(pointer)
	for mount: String in ["handboard", "map"]:
		var surface: WorldSurface = _surfaces[mount]
		var hit := surface.ray_projection(camera, pointer)
		if hit.is_empty() or obstruction + 0.01 < float(hit.distance):
			continue
		var uv: Vector2 = hit.position / Vector2(surface.viewport.size)
		uv -= Vector2(_grab.x, -_grab.y) * mount_scale(mount) / surface.physical_size
		uv = _clamp_uv(uv, surface.physical_size, mount)
		if closest.is_empty() or float(hit.distance) < float(closest.distance):
			closest = {"mount": mount, "uv": uv, "distance": hit.distance}
	var radio: Node3D = _tower.radio_model
	var inverse := radio.global_transform.affine_inverse()
	var origin := inverse * camera.project_ray_origin(pointer)
	var direction := inverse.basis * camera.project_ray_normal(pointer)
	if direction.z < -0.00001:
		var depth := (_radio_plane_z - origin.z) / direction.z
		var at := origin + direction * depth
		if depth > 0 and RADIO_RECT.has_point(Vector2(at.x, at.y)):
			var distance := camera.global_position.distance_to(radio.to_global(at))
			var uv := Vector2((at.x - RADIO_RECT.position.x) / RADIO_RECT.size.x, (RADIO_RECT.end.y - at.y) / RADIO_RECT.size.y)
			uv -= Vector2(_grab.x, -_grab.y) * mount_scale("radio") / RADIO_RECT.size
			if obstruction + 0.01 >= distance and (closest.is_empty() or distance < float(closest.distance)):
				closest = {"mount": "radio", "uv": _clamp_uv(uv, RADIO_RECT.size, "radio"), "distance": distance}
	return closest


func _clamp_uv(uv: Vector2, physical_size: Vector2, mount: String) -> Vector2:
	var half := mounted_size(mount) / physical_size * 0.5
	return uv.clamp(half, Vector2.ONE - half)


func _radio_face_depth(at: Vector2) -> float:
	var z := _radio_plane_z + FACE_GAP
	var size := mounted_size("radio")
	var area := Rect2(at - size * 0.5, size)
	for node in _radio_meshes:
		var mesh := node as MeshInstance3D
		if not mesh.is_visible_in_tree(): continue
		var bounds := ImportedAssets.relative_transform(mesh, _tower.radio_model) * mesh.get_aabb()
		if area.intersects(Rect2(Vector2(bounds.position.x, bounds.position.y), Vector2(bounds.size.x, bounds.size.y))):
			z = maxf(z, bounds.end.z + FACE_GAP)
	return z
