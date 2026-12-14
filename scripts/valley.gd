class_name Valley
extends Node3D
## Everything outside the glass: ground, river, landmarks, units and the
## effects of strikes. Scenery is assembled once per installed survey.

const GROUND := Color(0.36, 0.42, 0.28)
const SUN_ROTATION := Vector3(-25.0, -48.0, 0.0)
const PARKED_YAW := {"truck": [100, 73, 119, 37], "tank": [122, 93, 63]}
const SMOKE_LIFETIME := 10.0

var _units: Node3D
var _effects: Node3D
var _ground_marks: Node3D
var _airborne_effects: Node3D
var _unit_nodes: Dictionary = {}
var _planes: Dictionary = {}
var _scenery: Node3D
var environment_revision := 0
var _terrain: Dictionary = {}
var _terrain_heading := 0.0
var _roads: Array[Dictionary] = []
var _river_n := 1200.0
var _river_half_width := 20.0
var _palette: Array[Color] = []
var _environment_signature := 0
var _ground_material: ShaderMaterial


func _ready() -> void:
	if not Game.valley.get("terrain", {}).is_empty(): rebuild_environment()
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
	Game.mission_started.connect(_on_mission_started)
	Game.objectives_changed.connect(_refresh_units)
	Game.unit_destroyed.connect(_on_unit_destroyed)
	Game.impacts.connect(_on_impacts)
	Game.aircraft_run_started.connect(_on_aircraft_run_started)
	Game.aircraft_run_cancelled.connect(_on_aircraft_run_cancelled)
	Game.session_stopped.connect(_on_session_stopped)
	Game.post_changed.connect(func(_id: String) -> void: rebuild_environment())


func rebuild_environment() -> void:
	_environment_signature = hash([Game.valley, Game.landmarks])
	if _scenery != null:
		remove_child(_scenery)
		_scenery.queue_free()
	_scenery = Node3D.new()
	_scenery.name = "PostScenery"
	add_child(_scenery)
	_terrain = Game.valley.get("terrain", {})
	_terrain_heading = float(_terrain.get("heading_degrees", 0.0))
	var river_from: Array = Game.valley.get("river_from", [-6000.0, Game.valley.get("river_n", 1200.0)])
	var river_to: Array = Game.valley.get("river_to", [6000.0, Game.valley.get("river_n", 1200.0)])
	var a := Vector2(float(river_from[0]), float(river_from[1])).rotated(deg_to_rad(_terrain_heading))
	var b := Vector2(float(river_to[0]), float(river_to[1])).rotated(deg_to_rad(_terrain_heading))
	_river_n = (a.y + b.y) * 0.5
	_river_half_width = maxf(float(_terrain.get("river_width", 40.0)), 0.0) * 0.5
	_roads.clear()
	for road: Dictionary in Game.valley.get("roads", []):
		_roads.append({"from": Vector2(float(road.from[0]), float(road.from[1])).rotated(deg_to_rad(_terrain_heading)),
			"to": Vector2(float(road.to[0]), float(road.to[1])).rotated(deg_to_rad(_terrain_heading))})
	_palette.clear()
	for color: String in _terrain.get("palette", ["66704a", "75754f", "5c6947", "7d734f", "546347"]):
		_palette.append(Color(color))
	if _palette.is_empty(): _palette.append(GROUND)
	var mask := ValleyLandscape.new().populate(_scenery, _roads, _river_half_width, deg_to_rad(_terrain_heading))
	_build_ground(mask)
	_build_landmarks()
	# Rebuild fixed scenery only; never bake units, aircraft or strike effects.
	StaticBatch.merge(_scenery)
	# Keep opposite slopes independently cullable at high magnification.
	_build_ridges()
	environment_revision += 1


func _terrain_world(at: Vector2) -> Vector3:
	return Game.world_of(at.rotated(-deg_to_rad(_terrain_heading)))


func _process(delta: float) -> void:
	for call_id: String in _planes.keys():
		var flight: Dictionary = _planes[call_id]
		flight.elapsed += delta
		var model: Node3D = flight.model
		model.position += (flight.direction as Vector3) * 150.0 * delta
		if float(flight.elapsed) > float(flight.duration) + 14.0:
			_on_aircraft_run_cancelled(call_id)


# --- Scenery ---------------------------------------------------------------

func _build_ground(mask: Texture2D) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# The long edges of the parcels carry the field hedges. The material
	# supplies smaller details continuously across these boundaries.
	for row in range(-24, 24):
		for col in range(-21, 21):
			var corner := ValleyLandscape.FIELD_ORIGIN + Vector2(col, row) * ValleyLandscape.FIELD_SIZE
			var tint := _terrain_color(corner)
			for uv: Vector2 in [Vector2.ZERO, Vector2.DOWN, Vector2.ONE, Vector2.ZERO, Vector2.ONE, Vector2.RIGHT]:
				var p := corner + uv * ValleyLandscape.FIELD_SIZE
				surface.set_normal(Vector3.UP)
				surface.set_uv(p)
				surface.set_color(tint)
				surface.add_vertex(_terrain_world(p))
	var terrain := MeshInstance3D.new()
	terrain.name = "ContiguousValleyTerrain"
	terrain.mesh = surface.commit()
	var material := ShaderMaterial.new()
	material.shader = preload("res://scripts/art/valley_ground.gdshader")
	material.set_shader_parameter("noise_map", preload("res://assets/textures/valley_noise.png"))
	material.set_shader_parameter("land_use", mask)
	material.set_shader_parameter("vehicle_ground", preload("res://assets/textures/vehicle_ground.png"))
	material.set_shader_parameter("mask_origin", ValleyLandscape.MASK_ORIGIN)
	material.set_shader_parameter("mask_span", ValleyLandscape.MASK_SPAN)
	material.set_shader_parameter("water_color", Color(_terrain.water_color))
	material.set_shader_parameter("bank_color", Color(_terrain.bank_color))
	material.set_shader_parameter("cropland", bool(_terrain.fields))
	material.set_shader_parameter("river", Vector2(_river_n, _river_half_width))
	for index in _roads.size():
		var road := _roads[index]
		material.set_shader_parameter("through_road" if index == 0 else "cross_road",
			Vector4(road.from.x, road.from.y, road.to.x, road.to.y))
	_ground_material = material
	terrain.material_override = material
	_scenery.add_child(terrain)


func _build_ridges() -> void:
	var scale_values: Array = _terrain.get("ridge_scale", [1.0, 1.0, 1.0])
	var profile := Vector3(scale_values[0], scale_values[1], scale_values[2])
	var rock := ShaderMaterial.new()
	rock.shader = preload("res://scripts/art/valley_ridge.gdshader")
	rock.set_shader_parameter("noise_map", preload("res://assets/textures/valley_noise.png"))
	for side in 4:
		var ridge := ImportedAssets.make("valley_ridge")
		ImportedAssets.first_mesh(ridge).material_override = rock
		var angle := side * PI * .5
		ridge.position = _terrain_world(Vector2(side * 347, 2770 + side * 113).rotated(angle))
		ridge.rotation.y = angle - deg_to_rad(_terrain_heading)
		ridge.scale = profile * Vector3(1.08, [1.18, .73, 1.32, .95][side], 1)
		_scenery.add_child(ridge)


func _terrain_color(at: Vector2) -> Color:
	var base := Color(_terrain.ground_color)
	if not _terrain.fields or at.length() > 2650: return base
	var cell := Vector2i(((at - ValleyLandscape.FIELD_ORIGIN) / ValleyLandscape.FIELD_SIZE).round())
	return _palette[posmod(hash(cell), _palette.size())]


func _build_landmarks() -> void:
	var landmarks := Node3D.new()
	landmarks.name = "Landmarks"
	_scenery.add_child(landmarks)
	for lm: Dictionary in Game.landmarks:
		var en := Vector2(float(lm.x), float(lm.n))
		var node := ValleyAssets.landmark(str(lm.type))
		if str(lm.type) == "bridge":
			node.scale.z = maxf((_river_half_width * 2.0 + 16.0) / 56.0, 1.0)
		node.position = Game.world_of(en)
		node.rotation.y = -deg_to_rad(float(lm.get("heading_degrees", _terrain_heading)))
		node.set_meta("landmark_name", str(lm.name))
		landmarks.add_child(node)


# --- Units -----------------------------------------------------------------

func _on_mission_started(_assignment: Dictionary) -> void:
	if _environment_signature != hash([Game.valley, Game.landmarks]): rebuild_environment()
	_clear_effects(_ground_marks)
	_refresh_units()


func _refresh_units() -> void:
	_clear_effects(_units)
	_clear_effects(_airborne_effects)
	_unit_nodes.clear()
	_clear_planes()
	var units := Game.targets + Game.friendlies
	for index in units.size():
		var unit: Dictionary = units[index]
		var node := ValleyAssets.unit(unit.type, unit.friendly)
		if unit.type in PARKED_YAW:
			node.set_meta("vehicle", unit.type)
			var angles: Array = PARKED_YAW[unit.type]
			node.rotation.y = deg_to_rad(angles[index % angles.size()] - _terrain_heading)
		node.position = Game.world_of(unit.en)
		_units.add_child(node)
		_unit_nodes[unit.id] = node
	_update_contact_shadows()


func _update_contact_shadows() -> void:
	# Soft grounding for the small cast beyond the room shadow cascades.
	# Replacing a lesson removes its old silhouettes in the same frame.
	var footprints := PackedVector4Array()
	var projections := PackedVector4Array()
	for node: Node3D in _units.get_children() + _ground_marks.get_children():
		if not node.visible: continue
		if node.get_parent() == _ground_marks and not node.has_meta("vehicle"): continue
		var at := Vector2(node.position.x, -node.position.z).rotated(deg_to_rad(_terrain_heading))
		if node.has_meta("vehicle"):
			# Each model has two rows of eight projections in its local frame.
			# Select sunlight in world space, then rotate the stamp with the post.
			var local_yaw := node.rotation.y + deg_to_rad(_terrain_heading)
			var shadow_angle := deg_to_rad(90 + SUN_ROTATION.y) - node.rotation.y
			var tile := posmod(roundi(shadow_angle * 16 / TAU), 16)
			if node.get_meta("vehicle") == "tank": tile += 16
			projections.append(Vector4(cos(local_yaw), sin(local_yaw), tile % 8, floori(tile / 8.0)))
			footprints.append(Vector4(at.x, at.y, 0, 0))
		else:
			var model := ImportedAssets.first_mesh(node)
			var bounds := ImportedAssets.relative_transform(model, node) * model.get_aabb()
			projections.append(Vector4.ZERO)
			footprints.append(Vector4(at.x, at.y, bounds.size.x * .8, bounds.size.z * .8))
	_ground_material.set_shader_parameter("footprint_count", footprints.size())
	footprints.resize(16)
	projections.resize(16)
	_ground_material.set_shader_parameter("footprints", footprints)
	_ground_material.set_shader_parameter("projections", projections)


func _clear_effects(container: Node3D) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


func _on_unit_destroyed(unit: Dictionary) -> void:
	var node: Node3D = _unit_nodes.get(unit.id)
	if node == null or not node.visible or node.get_parent() != _units:
		return
	var at := Game.world_of(unit.en)
	if node.has_meta("vehicle"):
		ValleyAssets.scorch(node)
		node.reparent(_ground_marks)
		node.name = "GroundWreck"
	else:
		node.visible = false
		var wreck := _box(Vector3(4, 1.2, 5), at + Vector3(0, 0.6, 0), Color(0.06, 0.06, 0.06), _ground_marks)
		wreck.name = "GroundWreck"
	_update_contact_shadows()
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


func _on_session_stopped() -> void:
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
