class_name ValleyAssets
extends RefCounted
## Imported Blender landmarks/vehicles, plus small shared terrain primitives.

static var _materials: Dictionary = {}
static var _meshes: Dictionary = {}


static func material(color: Color, metallic: float = 0.0) -> StandardMaterial3D:
	var key := color.to_html() + ":" + str(metallic)
	if not _materials.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = 0.88
		mat.metallic = metallic
		_materials[key] = mat
	return _materials[key]


static func box(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var key := "box:" + str(size)
	if not _meshes.has(key):
		var geometry := BoxMesh.new()
		geometry.size = size
		_meshes[key] = geometry
	var node := MeshInstance3D.new()
	node.mesh = _meshes[key]
	node.material_override = material(color)
	node.position = at
	parent.add_child(node)
	return node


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
	for index in multi.instance_count:
		var size := rng.randf_range(0.8, 1.35)
		var basis := Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3.ONE * size)
		var position := Vector3(rng.randf_range(-90, 90), 0, rng.randf_range(-70, 70))
		multi.set_instance_transform(index, Transform3D(basis, position) * local)
	forest.multimesh = multi
	root.add_child(forest)
	prototype.free()
	return root
