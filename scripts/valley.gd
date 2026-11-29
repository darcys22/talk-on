class_name Valley
extends Node3D
## Everything outside the glass: ground, river, landmarks, units and the
## effects of strikes. Scenery is assembled from reusable low-poly assets.

const GROUND := Color(0.36, 0.42, 0.28)
const ENEMY := Color(0.2, 0.2, 0.17)
const FRIEND := Color(0.42, 0.45, 0.32)
const PANEL := Color(0.95, 0.85, 0.15)
const SMOKE_LIFETIME := 10.0

var _units: Node3D
var _effects: Node3D
var _ground_marks: Node3D
var _airborne_effects: Node3D
var _unit_nodes: Dictionary = {}
var _plane: Node3D
var _plane_dir := Vector3.ZERO
var _plane_time := 0.0
var _plane_total := 0.0
var _planes: Dictionary = {}


func _ready() -> void:
	_build_ground()
	_build_landmarks()
	# Scenery never moves; units, aircraft and strike effects stay separate.
	StaticBatch.merge(self)
	_units = Node3D.new()
	add_child(_units)
	_effects = Node3D.new()
	_effects.name = "StrikeEffects"
	add_child(_effects)
	_ground_marks = Node3D.new()
	_ground_marks.name = "GroundMarks"
	_effects.add_child(_ground_marks)
	_airborne_effects = Node3D.new()
	_airborne_effects.name = "AirborneEffects"
	_effects.add_child(_airborne_effects)
	_build_plane()
	Game.mission_started.connect(_on_mission_started)
	Game.objectives_changed.connect(_refresh_units)
	Game.unit_destroyed.connect(_on_unit_destroyed)
	Game.impacts.connect(_on_impacts)
	Game.aircraft_run.connect(_on_aircraft_run)
	Game.aircraft_run_started.connect(_on_aircraft_run_started)
	Game.aircraft_run_cancelled.connect(_on_aircraft_run_cancelled)
	Game.mission_ended.connect(_on_mission_ended)


func _process(delta: float) -> void:
	if _plane.visible:
		_plane_time += delta
		_plane.position += _plane_dir * 150.0 * delta
		if _plane_time > _plane_total + 14.0:
			_plane.visible = false
	for call_id: String in _planes.keys():
		var flight: Dictionary = _planes[call_id]
		flight.elapsed += delta
		var model: Node3D = flight.model
		model.position += (flight.direction as Vector3) * 150.0 * delta
		if float(flight.elapsed) > float(flight.duration) + 14.0:
			_on_aircraft_run_cancelled(call_id)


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
	# Finished Blender-authored folded terrain is beyond every mission target.
	var ridge := ImportedAssets.make("valley_ridge")
	ridge.name = "AuthoredOuterValleyRidge"
	ridge.position = Game.world_of(Vector2(0, 3400))
	add_child(ridge)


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
	# Authored oak gates and mossy boundary stones add foreground parallax.
	# Their 1.7m height at230/370m cannot hide distant mission targets.
	for side: float in [-1.0, 1.0]:
		for north: float in [230.0, 370.0]:
			var gate := ImportedAssets.make("field_gate")
			gate.position = Game.world_of(Vector2(side * 10.0, north))
			gate.rotation.y = PI * 0.5
			landmarks.add_child(gate)


# --- Units -----------------------------------------------------------------

func _on_mission_started(_index: int) -> void:
	_clear_effects(_ground_marks)
	_refresh_units()


func _refresh_units() -> void:
	for child in _units.get_children():
		child.queue_free()
	_clear_effects(_airborne_effects)
	_unit_nodes.clear()
	_plane.visible = false
	_clear_planes()
	for unit: Dictionary in Game.targets + Game.friendlies:
		var node := _make_unit(unit)
		node.position = Game.world_of(unit.en)
		_units.add_child(node)
		_unit_nodes[unit.id] = node


func _clear_effects(container: Node3D) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


func _make_unit(unit: Dictionary) -> Node3D:
	var color := FRIEND if unit.friendly else ENEMY
	return ValleyAssets.unit(str(unit.type), color, bool(unit.friendly))


func _on_unit_destroyed(unit: Dictionary) -> void:
	var node: Node3D = _unit_nodes.get(unit.id)
	if node == null:
		return
	node.visible = false
	var at := Game.world_of(unit.en)
	var wreck := _box(Vector3(4, 1.2, 5), at + Vector3(0, 0.6, 0), Color(0.06, 0.06, 0.06), _ground_marks)
	wreck.name = "GroundWreck"
	var column := _cylinder(3.0, 60.0, at + Vector3(0, 30, 0), Color(0.1, 0.1, 0.1, 0.55), 5.0, _airborne_effects)
	column.name = "WreckSmoke"
	column.rotation_degrees.z = 8.0
	_fade_airborne(column, SMOKE_LIFETIME, 15.0, Vector3(1.8, 1.25, 1.8))


# --- Strike effects --------------------------------------------------------

func _on_impacts(points: Array, radius: float) -> void:
	for p: Vector2 in points:
		var at := Game.world_of(p)
		# A scar that stays for the rest of the mission.
		var scar := _cylinder(radius * 0.45, 0.3, at + Vector3(0, 0.25, 0), Color(0.12, 0.1, 0.08), -1.0, _ground_marks)
		scar.name = "GroundScar"
		var flash := _sphere(radius * 0.5, at + Vector3(0, radius * 0.3, 0), Color(1.0, 0.7, 0.25, 0.95))
		var dust := _sphere(radius * 0.35, at + Vector3(0, radius * 0.3, 0), Color(0.45, 0.42, 0.38, 0.7))
		_fade_airborne(flash, 0.5, 0.0, Vector3.ONE * 1.8)
		_fade_airborne(dust, 6.0, 3.0, Vector3(1.5, 2.0, 1.5))


func _fade_airborne(effect: MeshInstance3D, lifetime: float, rise: float, size: Vector3) -> void:
	# Binding ownership to the visual also cancels its callbacks on reset.
	var fade := effect.create_tween().set_parallel(true)
	fade.tween_property(effect, "position:y", effect.position.y + rise, lifetime)
	fade.tween_property(effect, "scale", size, lifetime)
	fade.tween_property(effect.material_override, "albedo_color:a", 0.0, lifetime)
	fade.chain().tween_callback(effect.queue_free)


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


func _on_aircraft_run_started(call_id: String, flight_id: String, aim: Vector2, heading: float, duration: float) -> void:
	_on_aircraft_run_cancelled(call_id)
	var model := ValleyAssets.aircraft()
	model.name = "Aircraft_" + call_id
	var direction := Strike.dir_from_bearing(heading)
	model.position = Game.world_of(aim - direction * 150.0 * duration, 160.0)
	model.rotation.y = -deg_to_rad(heading)
	add_child(model)
	_planes[call_id] = {"flight": flight_id, "model": model, "direction": Game.world_of(direction), "elapsed": 0.0, "duration": duration}


func _on_aircraft_run_cancelled(call_id: String) -> void:
	if not _planes.has(call_id): return
	var model: Node3D = _planes[call_id].model
	_planes.erase(call_id)
	remove_child(model)
	model.queue_free()


func _clear_planes() -> void:
	for call_id: String in _planes.keys(): _on_aircraft_run_cancelled(call_id)


func _on_mission_ended(_result: Dictionary) -> void:
	_plane.visible = false
	_clear_planes()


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
	_airborne_effects.add_child(node)
	return node
