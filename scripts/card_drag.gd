class_name CardDrag
extends Node3D
## One authored index card, carried by the pointer and placed on real surfaces.

const CARD_SIZE := Vector2(0.13, 0.09)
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

	func _write(value: String, at: Vector2, pixels: int, color: Color) -> void:
		draw_string(FONT, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)


var card: Node3D
var _main: Node
var _tower: Node3D
var _surfaces: Dictionary
var _face: PrintedFace
var _serial := -1
var _dragging := false
var _source_mount := ""
var _source_uv := Vector2.ZERO
var _drag_serial := -1
var _grab := Vector2.ZERO
var _pointer := Vector2.ZERO
var _radio_plane_z := 1.004
var _radio_meshes: Array[Node] = []


func bind(owner_main: Node, owner_tower: Node3D, world_surfaces: Dictionary) -> void:
	_main = owner_main
	_tower = owner_tower
	_surfaces = world_surfaces
	card = ImportedAssets.make("reference_card")
	add_child(card)
	var paper := card.find_child("ReferenceCardPaper", true, false) as MeshInstance3D
	assert(paper != null, "Reference card needs its authored paper mesh.")
	var viewport := SubViewport.new()
	viewport.name = "PrintedReferenceFace"
	viewport.size = Vector2i(1024, 708)
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(viewport)
	_face = PrintedFace.new()
	_face.size = Vector2(viewport.size)
	_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport.add_child(_face)
	var material := StandardMaterial3D.new()
	material.albedo_texture = viewport.get_texture()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.roughness = 0.95
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	paper.material_override = material
	var radio: Node3D = _tower.radio_model
	_radio_meshes = radio.find_children("*", "MeshInstance3D", true, false)
	var mount := radio.find_child("ReferenceCardMount", true, false) as Node3D
	if mount != null:
		_radio_plane_z = (radio.global_transform.affine_inverse() * mount.global_position).z
	Game.data_card_changed.connect(_state_changed)
	_state_changed()


func _state_changed() -> void:
	var serial := int(Game.printed_card.get("serial", -1))
	if _dragging and (serial != _drag_serial or Game.card_mount != ""):
		_dragging = false
	if serial != _serial:
		_serial = serial
		_face.snapshot = Game.printed_card
		_face.queue_redraw()
		(_face.get_viewport() as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE
	_update_pose()


func _process(_delta: float) -> void:
	if card != null:
		_update_pose()


func _update_pose() -> void:
	card.visible = Game.has_data_card() and _main.mode == "walk" and not _main.ranging.optics_active
	if not card.visible:
		return
	var camera: Camera3D = _main.player.camera
	if _dragging:
		var direction := camera.project_ray_normal(_pointer)
		var distance := 0.42 / maxf(direction.dot(-camera.global_basis.z), 0.2)
		var position := camera.project_ray_origin(_pointer) + direction * distance
		position -= camera.global_basis.x * _grab.x + camera.global_basis.y * _grab.y
		card.global_transform = Transform3D(camera.global_basis.orthonormalized(), position)
		_set_layers(card, 2)
		return
	match Game.card_mount:
		"map", "handboard":
			var surface: WorldSurface = _surfaces[Game.card_mount]
			var uv := Game.card_offset()
			var at := Vector3((uv.x - 0.5) * surface.physical_size.x, (0.5 - uv.y) * surface.physical_size.y, FACE_GAP)
			card.global_transform = Transform3D(surface.global_basis.orthonormalized(), surface.to_global(at))
			_set_layers(card, 2 if Game.card_mount == "handboard" else 4)
		"radio":
			var radio: Node3D = _tower.radio_model
			var uv := Game.card_offset("radio")
			var xy := Vector2(RADIO_RECT.position.x + uv.x * RADIO_RECT.size.x, RADIO_RECT.end.y - uv.y * RADIO_RECT.size.y)
			var z := _radio_face_depth(xy)
			card.global_transform = Transform3D(radio.global_basis.orthonormalized(), radio.to_global(Vector3(xy.x, xy.y, z)))
			_set_layers(card, 4)
		"printer":
			var tray: Node3D = _tower.card_output_anchor
			var basis := tray.global_basis.orthonormalized() * Basis.from_euler(Vector3(-PI * 0.5, 0, 0))
			card.global_transform = Transform3D(basis, tray.global_position + tray.global_basis.y.normalized() * 0.006)
			_set_layers(card, 4)
		_:
			card.global_transform = Transform3D(camera.global_basis.orthonormalized(), camera.to_global(Vector3(-0.20, -0.05, -0.45)))
			_set_layers(card, 2)


func _set_layers(node: Node, layer: int) -> void:
	if node is VisualInstance3D:
		node.layers = layer
	for child in node.get_children():
		_set_layers(child, layer)


func card_position() -> Vector3:
	return card.global_position


func hit_test(camera: Camera3D, pointer: Vector2, allow_outside: bool = false) -> Dictionary:
	if card == null or not card.is_visible_in_tree():
		return {}
	if _dragging and allow_outside:
		return {"id": "reference_card", "distance": camera.global_position.distance_to(card.global_position), "prompt": "Release onto the clipboard, map or radio; right-click cancels."}
	var inverse := card.global_transform.affine_inverse()
	var origin := inverse * camera.project_ray_origin(pointer)
	var direction := inverse.basis * camera.project_ray_normal(pointer)
	if direction.z >= -0.00001:
		return {}
	var depth := (0.001 - origin.z) / direction.z
	if depth <= 0:
		return {}
	var at := origin + direction * depth
	if absf(at.x) > CARD_SIZE.x * 0.5 or absf(at.y) > CARD_SIZE.y * 0.5:
		return {}
	return {"id": "reference_card", "position": card.to_global(at), "distance": camera.global_position.distance_to(card.to_global(at)), "grab": Vector2(at.x, at.y), "prompt": "Drag reference card to place it. Right-click to discard it."}


func handle_pointer(event: InputEventMouse, hit: Dictionary = {}) -> void:
	if event is InputEventMouseMotion and _dragging:
		_pointer = event.position
		_update_pose()
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if _dragging:
				cancel_drag()
			elif not hit.is_empty():
				Game.discard_data_card()
				Sound.paper()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and not hit.is_empty() and not _dragging:
				_source_mount = Game.card_mount
				_source_uv = Game.card_offset()
				_drag_serial = int(Game.printed_card.get("serial", -1))
				_grab = hit.get("grab", Vector2.ZERO)
				_pointer = event.position
				if not Game.card_carried and not Game.take_data_card():
					return
				_dragging = true
				_update_pose()
			elif not event.pressed and _dragging:
				_pointer = event.position
				var drop := _drop_target(_main.player.camera, _pointer)
				if drop.is_empty():
					cancel_drag()
				else:
					_dragging = false
					Game.attach_data_card(str(drop.mount), drop.uv)
					Sound.paper()
					_update_pose()


func is_dragging() -> bool:
	return _dragging


func cancel_drag() -> void:
	if not _dragging:
		return
	_dragging = false
	if Game.has_data_card() and Game.card_carried and int(Game.printed_card.get("serial", -1)) == _drag_serial and _source_mount != "":
		Game.attach_data_card(_source_mount, _source_uv)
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
		uv -= Vector2(_grab.x, -_grab.y) / surface.physical_size
		uv = _clamp_uv(uv, surface.physical_size)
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
			uv -= Vector2(_grab.x, -_grab.y) / RADIO_RECT.size
			if obstruction + 0.01 >= distance and (closest.is_empty() or distance < float(closest.distance)):
				closest = {"mount": "radio", "uv": _clamp_uv(uv, RADIO_RECT.size), "distance": distance}
	return closest


func _clamp_uv(uv: Vector2, physical_size: Vector2) -> Vector2:
	var half := CARD_SIZE / physical_size * 0.5
	return uv.clamp(half, Vector2.ONE - half)


func _radio_face_depth(at: Vector2) -> float:
	var z := _radio_plane_z + FACE_GAP
	var area := Rect2(at - CARD_SIZE * 0.5, CARD_SIZE)
	for node in _radio_meshes:
		var mesh := node as MeshInstance3D
		if not mesh.is_visible_in_tree(): continue
		var bounds := ImportedAssets.relative_transform(mesh, _tower.radio_model) * mesh.get_aabb()
		if area.intersects(Rect2(Vector2(bounds.position.x, bounds.position.y), Vector2(bounds.size.x, bounds.size.y))):
			z = maxf(z, bounds.end.z + FACE_GAP)
	return z
