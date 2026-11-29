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
	# Field, furrow, river and road colours share ONE continuous surface.
	# At kilometre distances centimetre-separated overlays collapse into the
	# same depth value, producing the old yellow flicker on the valley floor.
	var east_lines: Array[float] = [-6000.0, 6000.0]
	var north_lines: Array[float] = [-6000.0, 6000.0]
	for col in 7:
		var east := -1800.0 + col * 590.0
		east_lines.append_array([east - 282.5, east + 282.5])
	for row in 5:
		var north := 350.0 + row * 530.0
		north_lines.append_array([north - 245.0, north + 245.0])
		for stripe in 3:
			var line := north - 170.0 + stripe * 165.0
			north_lines.append_array([line - 0.75, line + 0.75])
	var river_n := float(Game.valley.get("river_n", 1200.0))
	for edge: float in [-30.0, -20.5, -20.0, -19.0, -17.5, 17.5, 19.0, 20.0, 20.5, 30.0]:
		north_lines.append(river_n + edge)
	for stripe in 5:
		var line := river_n - 15.0 + stripe * 7.0
		north_lines.append_array([line - 0.25, line + 0.25])
	for road: Dictionary in Game.valley.get("roads", []):
		var a := Vector2(float(road.from[0]), float(road.from[1]))
		var b := Vector2(float(road.to[0]), float(road.to[1]))
		if absf(a.x - b.x) < 0.01:
			north_lines.append_array([minf(a.y, b.y), maxf(a.y, b.y)])
			for offset: float in [-6.0, -4.0, -2.375, -1.925, 1.925, 2.375, 4.0, 6.0]:
				east_lines.append(a.x + offset)
		elif absf(a.y - b.y) < 0.01:
			east_lines.append_array([minf(a.x, b.x), maxf(a.x, b.x)])
			for offset: float in [-6.0, -4.0, -2.375, -1.925, 1.925, 2.375, 4.0, 6.0]:
				north_lines.append(a.y + offset)
	east_lines.sort()
	north_lines.sort()
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ix in east_lines.size() - 1:
		var x0 := east_lines[ix]
		var x1 := east_lines[ix + 1]
		if x1 - x0 < 0.001:
			continue
		for iz in north_lines.size() - 1:
			var n0 := north_lines[iz]
			var n1 := north_lines[iz + 1]
			if n1 - n0 < 0.001:
				continue
			var tint := _terrain_color(Vector2((x0 + x1) * 0.5, (n0 + n1) * 0.5))
			# Godot's front faces use clockwise winding viewed from above.
			for point: Vector2 in [Vector2(x0, n0), Vector2(x0, n1), Vector2(x1, n1), Vector2(x0, n0), Vector2(x1, n1), Vector2(x1, n0)]:
				surface.set_normal(Vector3.UP)
				surface.set_color(tint)
				surface.add_vertex(Game.world_of(point))
	var terrain := MeshInstance3D.new()
	terrain.name = "ContiguousValleyTerrain"
	terrain.mesh = surface.commit()
	var ground_material := StandardMaterial3D.new()
	ground_material.vertex_color_use_as_albedo = true
	ground_material.roughness = 1.0
	terrain.material_override = ground_material
	add_child(terrain)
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


func _terrain_color(at: Vector2) -> Color:
	var tint := GROUND
	var palette := [Color(0.40, 0.44, 0.29), Color(0.46, 0.46, 0.31), Color(0.36, 0.41, 0.28), Color(0.49, 0.45, 0.31), Color(0.33, 0.39, 0.27)]
	for row in 5:
		var north := 350.0 + row * 530.0
		if absf(at.y - north) > 245.0:
			continue
		for col in 7:
			var east := -1800.0 + col * 590.0
			if absf(at.x - east) > 282.5:
				continue
			tint = palette[(row * 3 + col) % palette.size()]
			for stripe in 3:
				if absf(at.y - (north - 170.0 + stripe * 165.0)) <= 0.75:
					tint = tint.darkened(0.07)
					break
			break
		break
	var river_n := float(Game.valley.get("river_n", 1200.0))
	var bank_distance := absf(at.y - river_n)
	if bank_distance >= 20.0 and bank_distance <= 30.0:
		tint = Color(0.43, 0.42, 0.31)
	if bank_distance <= 19.0:
		tint = Color(0.24, 0.38, 0.42)
		for stripe in 5:
			if absf(at.y - (river_n - 15.0 + stripe * 7.0)) <= 0.25:
				tint = Color(0.35, 0.46, 0.47)
	if bank_distance >= 17.5 and bank_distance <= 20.5:
		tint = Color(0.28, 0.34, 0.28)
	for road: Dictionary in Game.valley.get("roads", []):
		var a := Vector2(float(road.from[0]), float(road.from[1]))
		var b := Vector2(float(road.to[0]), float(road.to[1]))
		var direction := b - a
		var length_squared := direction.length_squared()
		if length_squared < 0.01:
			continue
		var along := (at - a).dot(direction) / length_squared
		if along < 0.0 or along > 1.0:
			continue
		var distance := at.distance_to(a + direction * along)
		if distance <= 6.0:
			tint = Color(0.42, 0.41, 0.31)
		if distance <= 4.0:
			tint = Color(0.58, 0.55, 0.44)
		if absf(distance - 2.15) <= 0.225:
			tint = Color(0.47, 0.45, 0.35)
	return tint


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
