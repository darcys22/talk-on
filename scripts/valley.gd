class_name Valley
extends Node3D
## Everything outside the glass: ground, river, landmarks, units and the
## effects of strikes. Scenery is assembled from reusable low-poly assets.

const GROUND := Color(0.36, 0.42, 0.28)
const ENEMY := Color(0.2, 0.2, 0.17)
const FRIEND := Color(0.42, 0.45, 0.32)
const PANEL := Color(0.95, 0.85, 0.15)

var _units: Node3D
var _effects: Node3D
var _unit_nodes: Dictionary = {}
var _smoke_node: MeshInstance3D
var _plane: Node3D
var _plane_dir := Vector3.ZERO
var _plane_time := 0.0
var _plane_total := 0.0
var _scenery_rng := RandomNumberGenerator.new()


func _ready() -> void:
	_scenery_rng.seed = 9
	_build_ground()
	_build_landmarks()
	# Scenery never moves; units, aircraft and strike effects stay separate.
	StaticBatch.merge(self)
	_units = Node3D.new()
	add_child(_units)
	_effects = Node3D.new()
	add_child(_effects)
	_build_smoke()
	_build_plane()
	Game.mission_started.connect(_on_mission_started)
	Game.unit_destroyed.connect(_on_unit_destroyed)
	Game.impacts.connect(_on_impacts)
	Game.smoke_changed.connect(_on_smoke_changed)
	Game.aircraft_run.connect(_on_aircraft_run)


func _process(delta: float) -> void:
	if _smoke_node.visible and not Game.smoke.is_empty():
		_smoke_node.position = Game.world_of(Game.smoke.en, 30.0)
	if _plane.visible:
		_plane_time += delta
		_plane.position += _plane_dir * 150.0 * delta
		if _plane_time > _plane_total + 14.0:
			_plane.visible = false


# --- Scenery ---------------------------------------------------------------

func _build_ground() -> void:
	var ground := MeshInstance3D.new()
	ground.name = "ValleyFloor"
	var plane := PlaneMesh.new()
	plane.size = Vector2(12000.0, 12000.0)
	ground.mesh = plane
	ground.material_override = ValleyAssets.material(GROUND)
	add_child(ground)

	var fields := Node3D.new()
	fields.name = "FieldParcels"
	add_child(fields)
	var palette := [Color(0.40, 0.44, 0.29), Color(0.46, 0.46, 0.31), Color(0.36, 0.41, 0.28), Color(0.49, 0.45, 0.31), Color(0.33, 0.39, 0.27)]
	# Flat parcels add distance cues without hiding any mission targets.
	for row in 5:
		for col in 7:
			var centre := Vector2(-1800.0 + col * 590.0, 350.0 + row * 530.0)
			var color: Color = palette[(row * 3 + col) % palette.size()]
			ValleyAssets.box(fields, Vector3(565, 0.03, 490), Game.world_of(centre, 0.025), color)
			for stripe in 3:
				var at := centre + Vector2(0, -170.0 + stripe * 165.0)
				ValleyAssets.box(fields, Vector3(555, 0.025, 1.5), Game.world_of(at, 0.055), color.darkened(0.07))

	var river_n := float(Game.valley.get("river_n", 1200.0))
	var river := Node3D.new()
	river.name = "RiverAndBanks"
	add_child(river)
	for side: float in [-1, 1]:
		ValleyAssets.box(river, Vector3(7000, 0.16, 10), Game.world_of(Vector2(0, river_n + side * 25), 0.06), Color(0.43, 0.42, 0.31))
		ValleyAssets.box(river, Vector3(7000, 0.14, 3), Game.world_of(Vector2(0, river_n + side * 19), 0.12), Color(0.28, 0.34, 0.28))
	ValleyAssets.box(river, Vector3(7000, 0.06, 38), Game.world_of(Vector2(0, river_n), 0.15), Color(0.24, 0.38, 0.42))
	for i in 5:
		ValleyAssets.box(river, Vector3(7000, 0.025, 0.5), Game.world_of(Vector2(0, river_n - 15 + i * 7), 0.20), Color(0.35, 0.46, 0.47))

	var roads := Node3D.new()
	roads.name = "RoadNetwork"
	add_child(roads)
	for road: Dictionary in Game.valley.get("roads", []):
		var a := Vector2(float(road.from[0]), float(road.from[1]))
		var b := Vector2(float(road.to[0]), float(road.to[1]))
		var mid := (a + b) * 0.5
		var direction := Game.world_of(b - a)
		var verge := ValleyAssets.box(roads, Vector3(12, 0.09, a.distance_to(b)), Game.world_of(mid, 0.16), Color(0.42, 0.41, 0.31))
		verge.rotation.y = atan2(direction.x, direction.z)
		var surface := ValleyAssets.box(roads, Vector3(8, 0.12, a.distance_to(b)), Game.world_of(mid, 0.24), Color(0.58, 0.55, 0.44))
		surface.rotation.y = verge.rotation.y
		for side: float in [-1, 1]:
			var offset := Vector3(side * 2.15, 0, 0).rotated(Vector3.UP, surface.rotation.y)
			var rut := ValleyAssets.box(roads, Vector3(0.45, 0.025, a.distance_to(b)), surface.position + offset + Vector3.UP * 0.075, Color(0.47, 0.45, 0.35))
			rut.rotation.y = surface.rotation.y
	# Faceted overlapping ridges close the valley, well beyond all targets.
	for layer in 2:
		for i in 9:
			var hill := MeshInstance3D.new()
			hill.name = "Ridge_%d_%d" % [layer, i]
			var sphere := SphereMesh.new()
			sphere.radius = 1.0
			sphere.height = 2.0
			sphere.radial_segments = 12
			sphere.rings = 5
			hill.mesh = sphere
			var tint := Color(0.31, 0.37, 0.31) if layer == 0 else Color(0.36, 0.42, 0.39)
			hill.material_override = ValleyAssets.material(tint)
			hill.scale = Vector3(_scenery_rng.randf_range(600, 1050), _scenery_rng.randf_range(100, 250) + layer * 90, _scenery_rng.randf_range(420, 720))
			hill.position = Game.world_of(Vector2(-3900.0 + i * 950.0, 3650.0 + layer * 850.0 + _scenery_rng.randf_range(-150, 150)), -40)
			add_child(hill)


func _build_landmarks() -> void:
	var landmarks := Node3D.new()
	landmarks.name = "Landmarks"
	add_child(landmarks)
	for lm: Dictionary in Game.landmarks:
		var en := Vector2(float(lm.x), float(lm.n))
		var node: Node3D
		if str(lm.type) == "wood":
			node = ValleyAssets.wood()
		else:
			node = ValleyAssets.landmark(str(lm.type))
		node.position = Game.world_of(en)
		landmarks.add_child(node)


# --- Units -----------------------------------------------------------------

func _on_mission_started(_index: int) -> void:
	for child in _units.get_children():
		child.queue_free()
	for child in _effects.get_children():
		child.queue_free()
	_unit_nodes.clear()
	_plane.visible = false
	for unit: Dictionary in Game.targets + Game.friendlies:
		var node := _make_unit(unit)
		node.position = Game.world_of(unit.en)
		_units.add_child(node)
		_unit_nodes[unit.id] = node


func _make_unit(unit: Dictionary) -> Node3D:
	var color := FRIEND if unit.friendly else ENEMY
	return ValleyAssets.unit(str(unit.type), color, bool(unit.friendly))


func _on_unit_destroyed(unit: Dictionary) -> void:
	var node: Node3D = _unit_nodes.get(unit.id)
	if node == null:
		return
	node.visible = false
	var at := Game.world_of(unit.en)
	_box(Vector3(4, 1.2, 5), at + Vector3(0, 0.6, 0), Color(0.06, 0.06, 0.06), _effects)
	var column := _cylinder(3.0, 60.0, at + Vector3(0, 30, 0), Color(0.1, 0.1, 0.1, 0.55), 5.0, _effects)
	column.rotation_degrees.z = 8.0


# --- Strike effects --------------------------------------------------------

func _on_impacts(points: Array, radius: float) -> void:
	for p: Vector2 in points:
		var at := Game.world_of(p)
		# A scar that stays for the rest of the mission.
		_cylinder(radius * 0.45, 0.3, at + Vector3(0, 0.25, 0), Color(0.12, 0.1, 0.08), -1.0, _effects)
		var flash := _sphere(radius * 0.5, at + Vector3(0, radius * 0.3, 0), Color(1.0, 0.7, 0.25, 0.95))
		var dust := _sphere(radius * 0.35, at + Vector3(0, radius * 0.3, 0), Color(0.45, 0.42, 0.38, 0.7))
		# Each tween belongs to its own node, so clearing effects also stops it.
		var burst := flash.create_tween().set_parallel(true)
		burst.tween_property(flash, "scale", Vector3.ONE * 1.8, 0.35)
		burst.tween_property(flash.material_override, "albedo_color:a", 0.0, 0.5)
		burst.chain().tween_callback(flash.queue_free)
		var settle := dust.create_tween().set_parallel(true)
		settle.tween_property(dust, "scale", Vector3(1.5, 2.0, 1.5), 6.0)
		settle.tween_property(dust.material_override, "albedo_color:a", 0.0, 6.0)
		settle.chain().tween_callback(dust.queue_free)


func _build_smoke() -> void:
	_smoke_node = _cylinder(5.0, 60.0, Vector3.ZERO, Color(0.9, 0.1, 0.1, 0.7), 9.0)
	_smoke_node.visible = false


func _on_smoke_changed() -> void:
	_smoke_node.visible = not Game.smoke.is_empty()
	if _smoke_node.visible:
		_smoke_node.position = Game.world_of(Game.smoke.en, 30.0)


func _build_plane() -> void:
	_plane = ValleyAssets.aircraft()
	_plane.visible = false
	add_child(_plane)


func _on_aircraft_run(aim: Vector2, heading: float, duration: float) -> void:
	var dir2 := Strike.dir_from_bearing(heading)
	_plane_dir = Game.world_of(dir2)
	_plane.position = Game.world_of(aim - dir2 * 150.0 * duration, 160.0)
	_plane.rotation = Vector3(0.0, -deg_to_rad(heading), 0.0)
	_plane_time = 0.0
	_plane_total = duration
	_plane.visible = true


# --- Mesh helpers ----------------------------------------------------------

func _mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return mat


func _box(size: Vector3, pos: Vector3, color: Color, parent: Node = null) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.material_override = _mat(color)
	node.position = pos
	(parent if parent != null else self).add_child(node)
	return node


## top_radius < 0 means "same as the bottom"; 0 makes a cone.
func _cylinder(radius: float, height: float, pos: Vector3, color: Color, top_radius: float = -1.0, parent: Node = null) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = radius if top_radius < 0.0 else top_radius
	mesh.height = height
	mesh.radial_segments = 12
	node.mesh = mesh
	node.material_override = _mat(color)
	node.position = pos
	(parent if parent != null else self).add_child(node)
	return node


func _sphere(radius: float, pos: Vector3, color: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 8
	node.mesh = mesh
	node.material_override = _mat(color)
	node.position = pos
	_effects.add_child(node)
	return node
