class_name ValleyAssets
extends RefCounted
## Imported Blender landmarks, vehicles and instanced authored groves.


static func landmark(kind: String) -> Node3D:
	if kind in ["crossroads", "wood"]:
		return Node3D.new()
	var node := ImportedAssets.make("factory" if kind == "chimney" else kind)
	if kind in ["barn", "church", "farm"]:
		_masonry(ImportedAssets.first_mesh(node).mesh)
	return node


# Compatibility lights in sRGB. Keep pale plaster and whitewashed boards
# below clipping in that renderer, particularly on the sun-facing gables.
static func _masonry(mesh: Mesh) -> void:
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		var plaster := mesh.surface_get_material(0) as BaseMaterial3D
		plaster.albedo_color = Color(.72, .74, .78)


static func unit(kind: String, friendly: bool) -> Node3D:
	var node := ImportedAssets.make(kind if kind in ["truck", "tank", "bunker"] else "infantry")
	if kind in ["truck", "tank"]:
		var paint := ImportedAssets.first_mesh(node).mesh.surface_get_material(0) as BaseMaterial3D
		paint.vertex_color_use_as_albedo = true
		if RenderingServer.get_current_rendering_method() == "gl_compatibility":
			paint.albedo_color = Color(.81, .83, .87)
	if friendly:
		var panel := ImportedAssets.make("recognition_panel")
		panel.position = Vector3(0, 0.05, 5)
		node.add_child(panel)
	return node


static func scorch(node: Node3D) -> void:
	# Keep the authored silhouette and its exact range surface. Only this
	# instance darkens, even when every vehicle shares the imported material.
	var body := ImportedAssets.first_mesh(node)
	var finish := body.mesh.surface_get_material(0).duplicate() as BaseMaterial3D
	finish.albedo_color = Color(.34, .27, .23)
	finish.roughness = 1.0
	finish.metallic = 0.0
	body.material_override = finish


static func aircraft() -> Node3D:
	return ImportedAssets.make("aircraft")


## Batch one single-mesh GLB per neighbourhood. The same local transforms and
## bounds feed both visibility culling and the live optical ray.
static func instances(model: String, placements: Array) -> MultiMeshInstance3D:
	var prototype := ImportedAssets.make(model)
	var source := ImportedAssets.first_mesh(prototype)
	assert(source != null and prototype.find_children("*", "MeshInstance3D", true, false).size() == 1)
	var local := ImportedAssets.relative_transform(source, prototype)
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = source.mesh
	multi.use_colors = (multi.mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_COLOR) != 0
	multi.instance_count = placements.size()
	var bounds := AABB()
	var transforms: Array[Transform3D] = []
	for index in placements.size():
		var transform: Transform3D = placements[index] * local
		multi.set_instance_transform(index, transform)
		if multi.use_colors:
			var sunlight := .5 + .5 * sin(transform.origin.x * 7 + transform.origin.z * 3)
			multi.set_instance_color(index, Color(.61, .77, .88).lerp(Color(1, .98, .76), sunlight))
		transforms.append(transform)
		var instance_bounds := transform * source.mesh.get_aabb()
		bounds = instance_bounds if index == 0 else bounds.merge(instance_bounds)
	multi.custom_aabb = bounds
	multi.set_meta("instance_transforms", transforms)
	multi.set_meta("instance_aabb", bounds)
	var batch := MultiMeshInstance3D.new()
	batch.name = model
	batch.multimesh = multi
	if model.begins_with("town_"): _masonry(multi.mesh)
	if multi.use_colors:
		# Godot imports the Blender pigment channel but leaves it disabled.
		var foliage := multi.mesh.surface_get_material(0) as BaseMaterial3D
		foliage.vertex_color_use_as_albedo = true
	prototype.free()
	return batch
