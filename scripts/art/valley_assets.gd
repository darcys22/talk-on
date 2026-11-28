class_name ValleyAssets
extends RefCounted
## Reusable low-poly scenery, vehicles and aircraft. Geometry and materials
## are shared between instances; all shapes work in the WebGL renderer.

const TIMBER := Color(0.27, 0.23, 0.18)
const ROOF := Color(0.22, 0.27, 0.28)
const STONE := Color(0.67, 0.66, 0.57)
const RUBBER := Color(0.10, 0.12, 0.12)
const WINDOW := Color(0.26, 0.40, 0.43)
const METAL := Color(0.32, 0.36, 0.34)
const PANEL := Color(0.95, 0.85, 0.15)

static var _materials: Dictionary = {}
static var _meshes: Dictionary = {}


static func material(color: Color, metallic: float = 0.0) -> StandardMaterial3D:
	var key := color.to_html() + ":" + str(metallic)
	if not _materials.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = 0.86 if metallic == 0.0 else 0.58
		mat.metallic = metallic
		_materials[key] = mat
	return _materials[key]


static func box(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var key := "box:" + str(size)
	if not _meshes.has(key):
		var mesh := BoxMesh.new()
		mesh.size = size
		_meshes[key] = mesh
	return _instance(parent, _meshes[key], at, color)


static func cylinder(parent: Node3D, radius: float, height: float, at: Vector3, color: Color, top: float = -1.0, segments: int = 12) -> MeshInstance3D:
	var key := "cylinder:%s:%s:%s:%s" % [radius, height, top, segments]
	if not _meshes.has(key):
		var mesh := CylinderMesh.new()
		mesh.bottom_radius = radius
		mesh.top_radius = radius if top < 0.0 else top
		mesh.height = height
		mesh.radial_segments = segments
		_meshes[key] = mesh
	return _instance(parent, _meshes[key], at, color)


static func _instance(parent: Node3D, mesh: Mesh, at: Vector3, color: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material(color)
	node.position = at
	parent.add_child(node)
	return node


static func beam(parent: Node3D, a: Vector3, b: Vector3, width: float, color: Color) -> MeshInstance3D:
	var node := box(parent, Vector3(width, a.distance_to(b), width), (a + b) * 0.5, color)
	node.quaternion = Quaternion(Vector3.UP, (b - a).normalized())
	return node


static func roof(parent: Node3D, width: float, length: float, rise: float, at: Vector3, color: Color = ROOF) -> MeshInstance3D:
	var key := "roof:%s:%s:%s" % [width, length, rise]
	if not _meshes.has(key):
		var a := Vector3(-width * 0.5, 0, -length * 0.5)
		var b := Vector3(width * 0.5, 0, -length * 0.5)
		var c := Vector3(0, rise, -length * 0.5)
		var d := Vector3(-width * 0.5, 0, length * 0.5)
		var e := Vector3(width * 0.5, 0, length * 0.5)
		var f := Vector3(0, rise, length * 0.5)
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for triangle: Array in [[a, c, b], [d, e, f], [b, c, f], [b, f, e], [c, a, d], [c, d, f], [a, b, e], [a, e, d]]:
			var normal: Vector3 = (triangle[1] - triangle[0]).cross(triangle[2] - triangle[0]).normalized()
			for vertex: Vector3 in triangle:
				surface.set_normal(normal)
				surface.add_vertex(vertex)
		_meshes[key] = surface.commit()
	var node := _instance(parent, _meshes[key], at, color)
	var material_key := "roof:" + color.to_html()
	if not _materials.has(material_key):
		var mat: StandardMaterial3D = material(color).duplicate()
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_materials[material_key] = mat
	node.material_override = _materials[material_key]
	return node


static func landmark(kind: String) -> Node3D:
	var root := Node3D.new()
	root.name = kind.to_pascal_case()
	match kind:
		"barn": _barn(root)
		"church": _church(root)
		"bridge": _bridge(root)
		"water_tower": _water_tower(root)
		"chimney": _factory(root)
		"farm": _farm(root)
	StaticBatch.merge(root)
	return root


static func _barn(root: Node3D) -> void:
	var red := Color(0.56, 0.22, 0.16)
	box(root, Vector3(24, 9, 14), Vector3(0, 4.5, 0), red)
	roof(root, 26, 16, 5.2, Vector3(0, 9, 0))
	box(root, Vector3(25, 0.6, 15), Vector3(0, 0.3, 0), STONE.darkened(0.2))
	for x: float in [-11.7, -8.0, -4.0, 0.0, 4.0, 8.0, 11.7]:
		box(root, Vector3(0.22, 8.6, 0.18), Vector3(x, 4.7, 7.06), red.lightened(0.16))
	for side: float in [-1.0, 1.0]:
		box(root, Vector3(4.4, 6.7, 0.24), Vector3(side * 2.3, 3.7, 7.22), TIMBER)
		beam(root, Vector3(side * 0.2, 0.6, 7.4), Vector3(side * 4.4, 6.8, 7.4), 0.3, STONE)
		box(root, Vector3(0.3, 9, 0.3), Vector3(side * 11.8, 4.5, 7.16), STONE)
		box(root, Vector3(0.18, 2.4, 3.2), Vector3(side * 12.08, 5.6, 0), WINDOW)
	box(root, Vector3(9.6, 0.3, 0.45), Vector3(0, 7.25, 7.3), STONE)
	box(root, Vector3(2.8, 2.0, 0.2), Vector3(0, 10.0, 7.9), TIMBER)
	box(root, Vector3(25.4, 0.35, 0.35), Vector3(0, 9.0, 7.6), STONE)
	# A low fence and a feed trough give the yard a readable scale.
	_fence(root, Vector3(-21, 0, 15), Vector3(-21, 0, -12), 6)
	box(root, Vector3(3.5, 1.0, 1.5), Vector3(-16, 0.5, 4), TIMBER)


static func _church(root: Node3D) -> void:
	box(root, Vector3(16, 11, 30), Vector3(0, 5.5, 0), STONE)
	box(root, Vector3(17.0, 0.8, 31.0), Vector3(0, 0.4, 0), STONE.darkened(0.2))
	roof(root, 18, 32, 5, Vector3(0, 11, 0), Color(0.25, 0.29, 0.31))
	for side: float in [-1.0, 1.0]:
		for z: float in [-9.0, -1.0, 7.0]:
			box(root, Vector3(0.18, 4.3, 2.0), Vector3(side * 8.08, 6.7, z), WINDOW.darkened(0.25))
			box(root, Vector3(1.0, 9, 1.2), Vector3(side * 8.1, 4.5, z + 3.3), STONE.darkened(0.06))
	box(root, Vector3(8, 29, 8), Vector3(0, 14.5, -16), STONE.darkened(0.05))
	box(root, Vector3(9.0, 1.0, 9.0), Vector3(0, 27.6, -16), STONE.lightened(0.08))
	for side: float in [-1.0, 1.0]:
		box(root, Vector3(0.15, 5, 3.2), Vector3(side * 4.08, 23, -16), TIMBER.darkened(0.3))
		box(root, Vector3(3.2, 5, 0.15), Vector3(0, 23, -16 + side * 4.08), TIMBER.darkened(0.3))
	var spire := cylinder(root, 6.4, 15, Vector3(0, 36, -16), ROOF, 0, 4)
	spire.rotation_degrees.y = 45
	box(root, Vector3(0.35, 3.5, 0.35), Vector3(0, 45, -16), METAL)
	box(root, Vector3(2.2, 0.35, 0.35), Vector3(0, 45.3, -16), METAL)
	box(root, Vector3(3.2, 5.5, 0.22), Vector3(0, 2.75, 15.14), TIMBER)
	box(root, Vector3(4.3, 0.5, 3), Vector3(0, 0.25, 16.5), STONE)
	_fence(root, Vector3(-17, 0, 17), Vector3(-17, 0, -14), 7)


static func _bridge(root: Node3D) -> void:
	var steel := Color(0.31, 0.38, 0.35)
	box(root, Vector3(14, 1.5, 56), Vector3(0, 1.2, 0), STONE.darkened(0.2))
	box(root, Vector3(9.5, 0.15, 56), Vector3(0, 2.02, 0), Color(0.44, 0.43, 0.37))
	for side: float in [-1.0, 1.0]:
		for z: float in [-21.0, 0.0, 21.0]:
			box(root, Vector3(2.4, 4, 4.0), Vector3(side * 5.2, -0.1, z), STONE)
		for y: float in [2.5, 7.0]:
			box(root, Vector3(0.55, 0.45, 56), Vector3(side * 6.1, y, 0), steel)
		for i in 8:
			var z := -28.0 + i * 8.0
			box(root, Vector3(0.5, 4.5, 0.5), Vector3(side * 6.1, 4.75, z), steel)
			if i < 7:
				beam(root, Vector3(side * 6.1, 2.5, z), Vector3(side * 6.1, 7.0, z + 8.0), 0.35, steel)
	for z: float in [-30.5, 30.5]:
		box(root, Vector3(17, 2.4, 4), Vector3(0, 0.5, z), STONE)


static func _water_tower(root: Node3D) -> void:
	var steel := Color(0.40, 0.46, 0.43)
	for x: float in [-4.5, 4.5]:
		for z: float in [-4.5, 4.5]:
			cylinder(root, 0.45, 23, Vector3(x, 11.5, z), steel)
			box(root, Vector3(2, 1, 2), Vector3(x, 0.5, z), STONE)
	for side: float in [-1.0, 1.0]:
		for low: float in [2.0, 12.0]:
			beam(root, Vector3(-4.5, low, side * 4.5), Vector3(4.5, low + 10, side * 4.5), 0.22, steel)
			beam(root, Vector3(side * 4.5, low, -4.5), Vector3(side * 4.5, low + 10, 4.5), 0.22, steel)
	cylinder(root, 7, 8, Vector3(0, 26, 0), Color(0.57, 0.62, 0.59), -1, 16)
	for y: float in [22.2, 26.0, 29.7]:
		cylinder(root, 7.15, 0.25, Vector3(0, y, 0), steel.darkened(0.15), -1, 16)
	cylinder(root, 7.5, 3, Vector3(0, 31.4, 0), ROOF, 0, 16)
	for x: float in [-1.2, 1.2]:
		box(root, Vector3(0.16, 24, 0.16), Vector3(x, 12, 5.1), steel)
	for i in 24:
		box(root, Vector3(2.4, 0.14, 0.14), Vector3(0, 0.8 + i, 5.1), steel)


static func _factory(root: Node3D) -> void:
	var brick := Color(0.48, 0.32, 0.25)
	cylinder(root, 3.8, 53, Vector3(0, 26.5, 0), brick, 2.6, 16)
	for y: float in [4, 17, 31, 44, 52]:
		var radius := lerpf(3.8, 2.6, y / 53.0)
		cylinder(root, radius + 0.18, 0.5, Vector3(0, y, 0), brick.darkened(0.15), -1, 16)
	cylinder(root, 2.8, 0.5, Vector3(0, 53.2, 0), Color(0.17, 0.17, 0.15), -1, 16)
	box(root, Vector3(50, 10, 30), Vector3(30, 5, 0), brick)
	for x: float in [13, 30, 47]:
		roof(root, 18, 32, 4, Vector3(x, 10, 0), ROOF)
		box(root, Vector3(10, 3.2, 0.2), Vector3(x, 6.7, 15.1), WINDOW)
		for offset: float in [-3.3, 0, 3.3]:
			box(root, Vector3(0.3, 3.4, 0.3), Vector3(x + offset, 6.7, 15.2), STONE.darkened(0.2))
	box(root, Vector3(7, 6, 0.25), Vector3(30, 3, 15.2), METAL.darkened(0.25))
	box(root, Vector3(12, 3.5, 7), Vector3(60, 1.75, 5), METAL)


static func _farm(root: Node3D) -> void:
	var plaster := Color(0.82, 0.80, 0.68)
	box(root, Vector3(20, 7.5, 12), Vector3(0, 3.75, 0), plaster)
	roof(root, 22, 14, 4.3, Vector3(0, 7.5, 0), Color(0.43, 0.27, 0.21))
	box(root, Vector3(2.3, 6, 2.0), Vector3(-5, 10, 0), STONE)
	for x: float in [-6.0, 5.5]:
		box(root, Vector3(2.7, 2.4, 0.2), Vector3(x, 4.8, 6.1), WINDOW)
		for side: float in [-1, 1]:
			box(root, Vector3(0.8, 2.6, 0.2), Vector3(x + side * 1.85, 4.8, 6.2), Color(0.27, 0.35, 0.28))
	box(root, Vector3(2.4, 4.5, 0.22), Vector3(0, 2.25, 6.16), TIMBER)
	box(root, Vector3(10, 5.5, 10), Vector3(22, 2.75, -6), TIMBER.lightened(0.12))
	roof(root, 11.5, 11.5, 3.5, Vector3(22, 5.5, -6))
	_fence(root, Vector3(-15, 0, 14), Vector3(30, 0, 14), 10)
	for i in 3:
		cylinder(root, 2, 3, Vector3(28, 1.5, 0.5 + i * 4), Color(0.62, 0.55, 0.31), -1, 10)


static func _fence(root: Node3D, a: Vector3, b: Vector3, spans: int) -> void:
	for i in spans + 1:
		var p := a.lerp(b, float(i) / spans)
		box(root, Vector3(0.3, 2.1, 0.3), p + Vector3.UP, TIMBER)
	for y: float in [0.8, 1.65]:
		beam(root, a + Vector3.UP * y, b + Vector3.UP * y, 0.2, TIMBER)


static func wood() -> Node3D:
	var root := Node3D.new()
	root.name = "MillWood"
	var rng := RandomNumberGenerator.new()
	rng.seed = 91
	var trunks: Array[Transform3D] = []
	var conifers: Array[Transform3D] = []
	var crowns: Array[Transform3D] = []
	for i in 50:
		var p := Vector3(rng.randf_range(-90, 90), 0, rng.randf_range(-70, 70))
		var height := rng.randf_range(10, 18)
		trunks.append(Transform3D(Basis.from_scale(Vector3(0.45, height * 0.6, 0.45)), p + Vector3.UP * height * 0.3))
		if i % 3 != 0:
			for tier in 3:
				var width := (4.8 - tier * 1.0) * height / 14.0
				var scale := Vector3(width, height * 0.5, width)
				conifers.append(Transform3D(Basis.from_scale(scale), p + Vector3.UP * height * (0.43 + tier * 0.18)))
		else:
			for crown in 2:
				var scale := Vector3(height * 0.35, height * 0.33, height * 0.30)
				crowns.append(Transform3D(Basis.from_scale(scale), p + Vector3(crown * 2.4 - 1.2, height * (0.62 + crown * 0.16), 0)))
	var trunk := CylinderMesh.new()
	trunk.bottom_radius = 1
	trunk.top_radius = 0.65
	trunk.height = 1
	trunk.radial_segments = 6
	var cone := CylinderMesh.new()
	cone.bottom_radius = 1
	cone.top_radius = 0
	cone.height = 1
	cone.radial_segments = 7
	var crown_mesh := SphereMesh.new()
	crown_mesh.radius = 1
	crown_mesh.height = 2
	crown_mesh.radial_segments = 7
	crown_mesh.rings = 3
	_multimesh(root, "Trunks", trunk, TIMBER, trunks)
	_multimesh(root, "Conifers", cone, Color(0.19, 0.29, 0.22), conifers)
	_multimesh(root, "BroadleafCrowns", crown_mesh, Color(0.32, 0.39, 0.23), crowns)
	return root


static func _multimesh(parent: Node3D, node_name: String, mesh: Mesh, color: Color, transforms: Array[Transform3D]) -> void:
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.mesh = mesh
	instances.instance_count = transforms.size()
	for i in transforms.size():
		instances.set_instance_transform(i, transforms[i])
	var node := MultiMeshInstance3D.new()
	node.name = node_name
	node.multimesh = instances
	node.material_override = material(color)
	parent.add_child(node)


static func unit(kind: String, color: Color, friendly: bool) -> Node3D:
	var root := Node3D.new()
	root.name = kind.to_pascal_case()
	match kind:
		"truck": _truck(root, color)
		"tank": _tank(root, color)
		"bunker": _bunker(root)
		_: _infantry(root, color)
	if friendly:
		box(root, Vector3(5, 0.15, 3), Vector3(0, 0.1, 5), PANEL)
		box(root, Vector3(0.18, 0.03, 3), Vector3(0, 0.2, 5), PANEL.darkened(0.15))
	StaticBatch.merge(root)
	return root


static func _truck(root: Node3D, paint: Color) -> void:
	box(root, Vector3(2.5, 0.35, 6.6), Vector3(0, 1.1, 0), METAL.darkened(0.2))
	box(root, Vector3(2.5, 1.5, 1.9), Vector3(0, 2.15, -2.2), paint)
	box(root, Vector3(2.55, 0.14, 2.0), Vector3(0, 2.96, -2.2), paint.lightened(0.15))
	box(root, Vector3(1.95, 0.7, 0.05), Vector3(0, 2.4, -3.18), WINDOW)
	box(root, Vector3(0.09, 0.75, 0.08), Vector3(0, 2.4, -3.22), paint)
	box(root, Vector3(2.1, 0.7, 0.65), Vector3(0, 1.7, -3.0), paint.darkened(0.08))
	box(root, Vector3(1.05, 0.55, 0.04), Vector3(0, 1.6, -3.35), RUBBER)
	for x: float in [-0.83, 0.83]:
		cylinder(root, 0.22, 0.12, Vector3(x, 1.8, -3.4), Color(0.84, 0.77, 0.52)).rotation_degrees.x = 90
	box(root, Vector3(2.8, 0.2, 0.3), Vector3(0, 1.03, -3.45), METAL)
	box(root, Vector3(2.6, 1.2, 4.2), Vector3(0, 1.8, 1.05), paint)
	# The canvas is faceted, rather than a solid rectangular cargo block.
	roof(root, 2.65, 4.3, 0.65, Vector3(0, 2.4, 1.05), paint.lightened(0.2))
	for z: float in [-0.9, 0.1, 1.1, 2.1, 3.1]:
		beam(root, Vector3(-1.35, 2.45, z), Vector3(0, 3.08, z), 0.055, paint.darkened(0.2))
		beam(root, Vector3(0, 3.08, z), Vector3(1.35, 2.45, z), 0.055, paint.darkened(0.2))
	for side: float in [-1, 1]:
		box(root, Vector3(0.06, 0.7, 1.1), Vector3(side * 1.29, 2.4, -2.25), WINDOW)
		for z: float in [-2.4, 1.1, 2.65]:
			cylinder(root, 0.68, 0.35, Vector3(side * 1.28, 0.72, z), RUBBER).rotation_degrees.z = 90
			cylinder(root, 0.32, 0.38, Vector3(side * 1.3, 0.72, z), paint.darkened(0.2)).rotation_degrees.z = 90


static func _tank(root: Node3D, paint: Color) -> void:
	box(root, Vector3(3.3, 1.1, 6.4), Vector3(0, 1.15, 0), paint)
	box(root, Vector3(3.1, 0.55, 5.7), Vector3(0, 1.9, 0.1), paint.lightened(0.08))
	for side: float in [-1, 1]:
		box(root, Vector3(0.75, 1.15, 6.8), Vector3(side * 1.7, 0.8, 0), RUBBER)
		box(root, Vector3(0.85, 0.16, 7), Vector3(side * 1.7, 1.48, 0), paint)
		for i in 6:
			cylinder(root, 0.46, 0.1, Vector3(side * 2.1, 0.77, -2.7 + i * 1.05), paint.darkened(0.15)).rotation_degrees.z = 90
	cylinder(root, 1.45, 0.85, Vector3(0, 2.45, 0), paint, 1.2, 8)
	cylinder(root, 0.48, 0.16, Vector3(0.3, 2.98, 0.15), paint.darkened(0.15))
	box(root, Vector3(0.8, 0.6, 0.65), Vector3(0, 2.5, -1.2), paint.darkened(0.12))
	cylinder(root, 0.13, 4.6, Vector3(0, 2.5, -3.5), paint.darkened(0.2)).rotation_degrees.x = 90
	beam(root, Vector3(0.9, 2.8, 0.5), Vector3(0.9, 4.5, 0.5), 0.035, METAL)


static func _bunker(root: Node3D) -> void:
	box(root, Vector3(8, 2.5, 8), Vector3(0, 1.25, 0), STONE.darkened(0.14))
	box(root, Vector3(9.4, 0.75, 9.4), Vector3(0, 2.65, 0), STONE.darkened(0.25))
	box(root, Vector3(5.3, 0.5, 0.12), Vector3(0, 1.75, 4.07), RUBBER)
	for side: float in [-1, 1]:
		box(root, Vector3(0.12, 0.5, 4), Vector3(side * 4.07, 1.75, 0), RUBBER)
	for i in 6:
		box(root, Vector3(1.4, 0.5, 1), Vector3(-3.6 + i * 1.4, 0.25, 5), Color(0.44, 0.41, 0.28))


static func _infantry(root: Node3D, paint: Color) -> void:
	var earth := Color(0.43, 0.37, 0.25)
	box(root, Vector3(10, 0.3, 4.5), Vector3(0, 0.1, 0.6), earth.darkened(0.15))
	for row in 2:
		for i in 7:
			box(root, Vector3(1.3, 0.42, 0.8), Vector3(-4.3 + i * 1.4 + row * 0.25, 0.35 + row * 0.36, 0), earth.lightened(0.10))
	for i in 4:
		var x := -3.0 + i * 2.0
		box(root, Vector3(0.6, 0.9, 0.4), Vector3(x, 1.0, 1.0), paint)
		cylinder(root, 0.32, 0.28, Vector3(x, 1.65, 1), paint.darkened(0.15), 0.18, 8)
		beam(root, Vector3(x + 0.25, 1.1, 0.7), Vector3(x + 0.25, 1.15, -0.65), 0.07, TIMBER)


static func aircraft() -> Node3D:
	var root := Node3D.new()
	root.name = "StrikeAircraft"
	var paint := Color(0.31, 0.37, 0.31)
	var body := cylinder(root, 0.9, 10.5, Vector3(0, 0, 0), paint, 0.25)
	body.rotation_degrees.x = 90
	var nose := cylinder(root, 0.9, 1.8, Vector3(0, 0, -5.8), paint.darkened(0.15), 0.65)
	nose.rotation_degrees.x = -90
	box(root, Vector3(0.12, 4.0, 0.1), Vector3(0, 0, -6.85), RUBBER)
	box(root, Vector3(15, 0.22, 2.2), Vector3(0, -0.3, -0.6), paint)
	for side: float in [-1, 1]:
		box(root, Vector3(2.2, 0.23, 1.6), Vector3(side * 6.5, -0.3, -0.4), paint.darkened(0.1))
		box(root, Vector3(0.75, 0.06, 1.9), Vector3(side * 4.8, -0.15, -0.6), Color(0.80, 0.76, 0.59))
	box(root, Vector3(5.2, 0.15, 1.5), Vector3(0, 0.2, 4.3), paint)
	box(root, Vector3(0.16, 2.0, 1.8), Vector3(0, 1.0, 4.3), paint)
	var canopy := box(root, Vector3(1.25, 0.75, 2.4), Vector3(0, 0.9, -1.6), WINDOW)
	canopy.rotation_degrees.x = 10
	box(root, Vector3(1.3, 0.12, 0.16), Vector3(0, 1.3, -1.6), paint)
	StaticBatch.merge(root)
	return root
