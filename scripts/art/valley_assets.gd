class_name ValleyAssets
extends RefCounted
## Imported Blender landmarks, vehicles and instanced authored groves.


static func landmark(kind: String) -> Node3D:
	if kind == "crossroads":
		return Node3D.new()
	return ImportedAssets.make("factory" if kind == "chimney" else kind)


static func unit(kind: String, _color: Color, friendly: bool) -> Node3D:
	var node := ImportedAssets.make(kind if kind in ["truck", "tank", "bunker"] else "infantry")
	if friendly:
		var panel := ImportedAssets.make("recognition_panel")
		panel.position = Vector3(0, 0.05, 5)
		node.add_child(panel)
	return node


static func aircraft() -> Node3D:
	return ImportedAssets.make("aircraft")


static func wood() -> Node3D:
	var root := Node3D.new()
	root.name = "AuthoredBroadleafGrove"
	var prototype := ImportedAssets.make("tree")
	var source := ImportedAssets.first_mesh(prototype)
	if source == null:
		prototype.free()
		return root
	var local := ImportedAssets.relative_transform(source, prototype)
	var forest := MultiMeshInstance3D.new()
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = source.mesh
	multi.instance_count = 48
	var rng := RandomNumberGenerator.new()
	rng.seed = 923
	var transforms: Array[Transform3D] = []
	var bounds := AABB()
	for index in multi.instance_count:
		var size := rng.randf_range(0.8, 1.35)
		var basis := Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3.ONE * size)
		var position := Vector3(rng.randf_range(-90, 90), 0, rng.randf_range(-70, 70))
		var transform := Transform3D(basis, position) * local
		multi.set_instance_transform(index, transform)
		transforms.append(transform)
		var instance_bounds: AABB = transform * source.mesh.get_aabb()
		bounds = instance_bounds if index == 0 else bounds.merge(instance_bounds)
	# Keep the same authored transforms available for CPU geometry queries,
	# avoiding a rendering-server readback (and the dummy renderer's empty data).
	multi.set_meta("instance_transforms", transforms)
	multi.set_meta("instance_aabb", bounds)
	forest.multimesh = multi
	root.add_child(forest)
	prototype.free()
	return root
