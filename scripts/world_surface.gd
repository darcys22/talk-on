class_name WorldSurface
extends Node3D
## A real room surface: project the pointer onto its plane and forward native
## GUI events to the texture's viewport. No camera or input mode is changed.

var surface_id := ""
var physical_size := Vector2.ONE
var viewport: SubViewport
var view: StationView
var mesh: MeshInstance3D
var _last_pointer := Vector2.ZERO
var _pointer_inside := false
var accepts_pointer := true


func setup(id: String, control: StationView, dimensions: Vector2, pixels: Vector2i) -> void:
	surface_id = id
	physical_size = dimensions
	view = control
	viewport = SubViewport.new()
	viewport.name = id.capitalize() + "Viewport"
	viewport.size = pixels
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.handle_input_locally = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	view.in_world = true
	viewport.add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.show()
	view.opened()
	mesh = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = dimensions
	mesh.mesh = quad
	mesh.layers = 4
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_texture = viewport.get_texture()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	mesh.material_override = material
	add_child(mesh)


func use_authored_paper(paper_mesh: MeshInstance3D) -> void:
	assert(paper_mesh != null, "The handheld map needs its authored paper mesh.")
	var material := (mesh.material_override as StandardMaterial3D).duplicate() as StandardMaterial3D
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.roughness = 0.93
	paper_mesh.material_override = material
	mesh.hide()


func hit_test(camera: Camera3D, pointer: Vector2, allow_outside: bool = false) -> Dictionary:
	if not accepts_pointer or not is_visible_in_tree():
		return {}
	return ray_projection(camera, pointer, allow_outside)


func ray_projection(camera: Camera3D, pointer: Vector2, allow_outside: bool = false) -> Dictionary:
	if not is_visible_in_tree():
		return {}
	var inverse := global_transform.affine_inverse()
	var origin := inverse * camera.project_ray_origin(pointer)
	var direction := inverse.basis * camera.project_ray_normal(pointer)
	if direction.z >= -0.00001:
		return {}
	var depth := -origin.z / direction.z
	if depth <= 0.0:
		return {}
	var point := origin + direction * depth
	var uv := Vector2(point.x / physical_size.x + 0.5, 0.5 - point.y / physical_size.y)
	var inside := Rect2(Vector2.ZERO, Vector2.ONE).has_point(uv)
	if not inside and not allow_outside:
		return {}
	return {"position": uv * Vector2(viewport.size), "distance": camera.global_position.distance_to(global_transform * point), "inside": inside}


func forward_pointer(event: InputEvent, point: Vector2) -> void:
	if not accepts_pointer:
		return
	if not _pointer_inside:
		viewport.notify_mouse_entered()
		_pointer_inside = true
	var local_event := event.duplicate() as InputEvent
	if local_event is InputEventMouse:
		local_event.position = point
		local_event.global_position = point
	if local_event is InputEventMouseMotion:
		local_event.relative = point - _last_pointer
	_last_pointer = point
	viewport.push_input(local_event, true)


func pointer_exited() -> void:
	if _pointer_inside:
		viewport.notify_mouse_exited()
		_pointer_inside = false


func viewport_point_on_screen(camera: Camera3D, point: Vector2) -> Vector2:
	var uv := point / Vector2(viewport.size)
	return camera.unproject_position(global_transform * Vector3((uv.x - 0.5) * physical_size.x, (0.5 - uv.y) * physical_size.y, 0))
