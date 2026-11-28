class_name StaticBatch
extends RefCounted
## Bake fixed prop parts into material batches. Moving pivots stay separate.
## Local transforms work before or after the asset is added to the scene tree.


static func merge(root: Node3D, exclude_roots: Array[Node3D] = []) -> void:
	var groups: Dictionary = {}
	var sources: Array[MeshInstance3D] = []
	_collect(root, Transform3D.IDENTITY, exclude_roots, groups, sources)
	if sources.size() < 2:
		return
	var batches := Node3D.new()
	batches.name = "StaticGeometry"
	root.add_child(batches)
	for key: String in groups:
		var group: Dictionary = groups[key]
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for part: Dictionary in group.parts:
			surface.append_from(part.mesh, part.surface, part.transform)
		var instance := MeshInstance3D.new()
		instance.name = "MaterialBatch%d" % batches.get_child_count()
		instance.mesh = surface.commit()
		instance.material_override = group.material
		instance.cast_shadow = group.shadow
		batches.add_child(instance)
	for source in sources:
		source.free()


static func _collect(node: Node, transform: Transform3D, excluded: Array[Node3D], groups: Dictionary, sources: Array[MeshInstance3D]) -> void:
	if node in excluded:
		return
	if node is MeshInstance3D:
		var instance := node as MeshInstance3D
		if instance.mesh == null or not instance.visible:
			return
		if instance.mesh is ArrayMesh and instance.mesh.get_blend_shape_count() > 0:
			return
		# Keep transparent parts separate so their depth sorting stays correct.
		for i in instance.mesh.get_surface_count():
			var mat := instance.get_active_material(i)
			if mat is BaseMaterial3D and mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				return
		for i in instance.mesh.get_surface_count():
			var mat := instance.get_active_material(i)
			# Primitive meshes and bevel meshes have different vertex attributes.
			var attributes := ""
			for array in instance.mesh.surface_get_arrays(i):
				attributes += "1" if array != null and not array.is_empty() else "0"
			var key := "%d:%s:%d" % [
				mat.get_instance_id() if mat != null else 0,
				attributes, instance.cast_shadow]
			if not groups.has(key):
				groups[key] = {"material": mat, "shadow": instance.cast_shadow, "parts": []}
			groups[key].parts.append({"mesh": instance.mesh, "surface": i, "transform": transform})
		sources.append(instance)
	for child in node.get_children():
		var child_transform := transform
		if child is Node3D:
			child_transform = transform * child.transform
		_collect(child, child_transform, excluded, groups, sources)
