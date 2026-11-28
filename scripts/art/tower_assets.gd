class_name TowerAssets
extends RefCounted
## Small, reusable assemblies for Tower 9. Dimensions are metres; all detail
## is ordinary geometry and shared materials, including on the Web renderer.

const ENAMEL := Color(0.22, 0.29, 0.24)
const EDGE := Color(0.13, 0.18, 0.16)
const BRASS := Color(0.62, 0.45, 0.22)
const WOOD := Color(0.27, 0.15, 0.085)
const PAPER := Color(0.79, 0.73, 0.54)
const INK := Color(0.13, 0.16, 0.14)
const BLACK := Color(0.045, 0.055, 0.05)
const CHROME := Color(0.48, 0.52, 0.49)

var _materials: Dictionary = {}
var _bevel_meshes: Dictionary = {}


func material(color: Color, metallic: float = 0.0) -> StandardMaterial3D:
	var key := "%s/%.2f" % [color.to_html(), metallic]
	if not _materials.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.metallic = metallic
		mat.roughness = lerpf(0.86, 0.36, metallic)
		_materials[key] = mat
	return _materials[key]


func group(parent: Node, title: String, pos: Vector3 = Vector3.ZERO) -> Node3D:
	var root := Node3D.new()
	root.name = title
	root.position = pos
	parent.add_child(root)
	return root


func box(parent: Node, size: Vector3, pos: Vector3, color: Color, metallic: float = 0.0, bevel: float = 0.0) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	if bevel > 0.0:
		node.mesh = _bevel_mesh(size, bevel)
	else:
		var mesh := BoxMesh.new()
		mesh.size = size
		node.mesh = mesh
	node.position = pos
	node.material_override = material(color, metallic)
	parent.add_child(node)
	return node


func cylinder(parent: Node, radius: float, height: float, pos: Vector3, color: Color, metallic: float = 0.0, top_radius: float = -1.0, segments: int = 16) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = radius if top_radius < 0.0 else top_radius
	mesh.height = height
	mesh.radial_segments = segments
	node.mesh = mesh
	node.position = pos
	node.material_override = material(color, metallic)
	parent.add_child(node)
	return node


func rod(parent: Node, a: Vector3, b: Vector3, radius: float, color: Color, metallic: float = 0.0) -> MeshInstance3D:
	var delta := b - a
	var node := cylinder(parent, radius, delta.length(), (a + b) * 0.5, color, metallic, -1.0, 10)
	var direction := delta.normalized()
	var axis := Vector3.UP.cross(direction)
	if axis.length_squared() > 0.000001:
		node.quaternion = Quaternion(axis.normalized(), acos(clampf(Vector3.UP.dot(direction), -1.0, 1.0)))
	elif direction.y < 0.0:
		node.rotation.x = PI
	return node


func text(parent: Node, value: String, pos: Vector3, font_size: int = 24, pixel_size: float = 0.0012, color: Color = PAPER) -> Label3D:
	var label := Label3D.new()
	label.text = value
	label.font_size = font_size
	label.pixel_size = pixel_size
	label.modulate = color
	label.outline_size = 0
	label.no_depth_test = false
	label.position = pos
	parent.add_child(label)
	return label


## Front of a plaque is local +Z. A tiny lip keeps lettering in the object.
func plaque(parent: Node, value: String, pos: Vector3, size: Vector2, yaw: float = 0.0) -> Node3D:
	var root := group(parent, "Plaque", pos)
	root.rotation.y = yaw
	box(root, Vector3(size.x, size.y, 0.014), Vector3.ZERO, BLACK, 0.25, 0.006)
	text(root, value, Vector3(0, 0, 0.009), 28, minf(size.x / maxf(value.length(), 1) / 19.0, size.y / 40.0), PAPER)
	for x: float in [-0.5, 0.5]:
		var screw := cylinder(root, 0.007, 0.006, Vector3(x * (size.x - 0.03), 0, 0.011), BRASS, 0.7, -1.0, 8)
		screw.rotation.x = PI * 0.5
	return root


func scope(parent: Node, pos: Vector3) -> Node3D:
	var root := group(parent, "BrassRangefinder", pos)
	# Three splayed legs meet a bearing turntable, rather than a solid pedestal.
	for angle: float in [0.0, TAU / 3.0, TAU * 2.0 / 3.0]:
		var foot := Vector3(sin(angle) * 0.38, 0.04, cos(angle) * 0.38)
		rod(root, foot, Vector3(0, 1.15, 0), 0.028, ENAMEL, 0.35)
		box(root, Vector3(0.13, 0.025, 0.11), foot, BLACK)
		rod(root, Vector3(foot.x * 0.5, 0.58, foot.z * 0.5), Vector3(0, 0.62, 0), 0.012, BRASS, 0.6)
	cylinder(root, 0.14, 0.07, Vector3(0, 1.14, 0), BLACK, 0.4)
	cylinder(root, 0.125, 0.06, Vector3(0, 1.19, 0), BRASS, 0.7)
	for i in 12:
		var angle := float(i) * TAU / 12.0
		box(root, Vector3(0.008, 0.012, 0.022), Vector3(sin(angle) * 0.115, 1.225, cos(angle) * 0.115), PAPER).rotation.y = angle
	box(root, Vector3(0.18, 0.17, 0.2), Vector3(0, 1.3, 0), ENAMEL, 0.4, 0.025)
	var tube := cylinder(root, 0.085, 0.72, Vector3(0, 1.46, -0.13), BRASS, 0.72)
	tube.rotation.x = PI * 0.5
	for z: float in [-0.5, -0.35, 0.12, 0.24]:
		cylinder(root, 0.099, 0.045, Vector3(0, 1.46, z), BLACK, 0.3).rotation.x = PI * 0.5
	cylinder(root, 0.077, 0.012, Vector3(0, 1.46, -0.526), Color(0.035, 0.16, 0.18), 0.6).rotation.x = PI * 0.5
	cylinder(root, 0.051, 0.1, Vector3(0, 1.46, 0.29), BLACK).rotation.x = PI * 0.5
	# Cross tube and two hand wheels give it a readable mechanical silhouette.
	rod(root, Vector3(-0.23, 1.4, 0), Vector3(0.23, 1.4, 0), 0.066, ENAMEL, 0.4)
	for side: float in [-1.0, 1.0]:
		cylinder(root, 0.095, 0.035, Vector3(side * 0.255, 1.38, 0.07), BRASS, 0.7).rotation.z = PI * 0.5
		rod(root, Vector3(side * 0.28, 1.38, 0.07), Vector3(side * 0.28, 1.31, 0.17), 0.012, CHROME, 0.6)
		rod(root, Vector3(side * 0.28, 1.31, 0.17), Vector3(side * 0.35, 1.31, 0.17), 0.025, BLACK)
	plaque(root, "OPTICAL / No. 09", Vector3(0, 1.27, 0.11), Vector2(0.22, 0.055))
	return root


func map_table(parent: Node, pos: Vector3) -> Node3D:
	var root := group(parent, "PlottingTable", pos)
	for x: float in [-0.72, 0.72]:
		for z: float in [-0.4, 0.4]:
			box(root, Vector3(0.095, 0.8, 0.095), Vector3(x, 0.4, z), WOOD, 0.0, 0.012)
			box(root, Vector3(0.11, 0.1, 0.11), Vector3(x, 0.07, z), EDGE, 0.2)
		box(root, Vector3(0.06, 0.08, 0.84), Vector3(x, 0.24, 0), WOOD)
	box(root, Vector3(1.52, 0.08, 0.065), Vector3(0, 0.24, 0), WOOD)
	box(root, Vector3(1.8, 0.11, 1.1), Vector3(0, 0.84, 0), WOOD, 0.0, 0.03)
	box(root, Vector3(1.69, 0.025, 1.0), Vector3(0, 0.908, 0), BLACK)
	box(root, Vector3(1.52, 0.009, 0.85), Vector3(0, 0.926, 0), PAPER)
	# Cartography is engraved geometry, so it stays sharp without a texture import.
	for i in 11:
		box(root, Vector3(0.002, 0.001, 0.82), Vector3(-0.72 + i * 0.144, 0.932, 0), INK.lightened(0.27))
	for i in 7:
		box(root, Vector3(1.48, 0.001, 0.002), Vector3(0, 0.932, -0.4 + i * 0.133), INK.lightened(0.27))
	for i in 12:
		var x1 := -0.72 + i * 0.12
		var x2 := x1 + 0.12
		rod(root, Vector3(x1, 0.935, sin(x1 * 4.0) * 0.055 - 0.06), Vector3(x2, 0.935, sin(x2 * 4.0) * 0.055 - 0.06), 0.012, Color(0.3, 0.45, 0.49))
	box(root, Vector3(0.018, 0.002, 0.79), Vector3(0.14, 0.935, 0), Color(0.67, 0.4, 0.24)).rotation.y = 0.13
	var map_title := text(root, "RIVER VALLEY / SECTOR 09", Vector3(-0.15, 0.94, -0.34), 26, 0.00072, INK)
	map_title.rotation.x = -PI * 0.5
	for mark: Vector2 in [Vector2(-0.45, -0.18), Vector2(0.34, -0.16), Vector2(0.13, 0.15), Vector2(-0.22, 0.27)]:
		box(root, Vector3(0.025, 0.004, 0.018), Vector3(mark.x, 0.938, mark.y), INK)
	# A transparent-looking open brass protractor and a pencil beside the map.
	for i in 12:
		var a := float(i) * PI / 12.0
		var b := float(i + 1) * PI / 12.0
		rod(root, Vector3(cos(a) * 0.15 + 0.38, 0.946, sin(a) * 0.15 + 0.18), Vector3(cos(b) * 0.15 + 0.38, 0.946, sin(b) * 0.15 + 0.18), 0.007, BRASS, 0.5)
	rod(root, Vector3(0.23, 0.946, 0.18), Vector3(0.53, 0.946, 0.18), 0.007, BRASS, 0.5)
	var ruler := box(root, Vector3(0.54, 0.012, 0.05), Vector3(-0.24, 0.944, 0.34), WOOD.lightened(0.3), 0.1)
	ruler.rotation.y = -0.12
	for i in 9:
		box(root, Vector3(0.003, 0.002, 0.014), Vector3(-0.46 + i * 0.055, 0.952, 0.34), BLACK)
	rod(root, Vector3(-0.64, 0.95, -0.24), Vector3(-0.57, 0.95, 0.04), 0.009, Color(0.68, 0.38, 0.14))
	plaque(root, "PLOTTING TABLE / 09", Vector3(0, 0.82, 0.56), Vector2(0.53, 0.075))
	return root


func radio(parent: Node, pos: Vector3) -> Dictionary:
	var root := group(parent, "ValveRadioCabinet", pos)
	for x: float in [-0.88, 0.88]:
		box(root, Vector3(0.12, 0.15, 0.45), Vector3(x, 0.08, 0), BLACK, 0.25)
	box(root, Vector3(2.13, 1.3, 0.57), Vector3(0, 0.78, 0), ENAMEL, 0.25, 0.055)
	box(root, Vector3(1.99, 1.12, 0.045), Vector3(0, 0.81, -0.3), EDGE, 0.3, 0.018)
	box(root, Vector3(1.86, 0.9, 0.018), Vector3(0, 0.82, -0.329), ENAMEL.lightened(0.07), 0.2, 0.012)
	# The tuning glass has a long calibrated band and a separate brass needle.
	box(root, Vector3(0.91, 0.18, 0.022), Vector3(-0.16, 1.05, -0.35), BRASS, 0.65, 0.008)
	box(root, Vector3(0.86, 0.135, 0.012), Vector3(-0.16, 1.05, -0.366), PAPER)
	for i in 15:
		box(root, Vector3(0.008, 0.03 if i % 3 else 0.055, 0.003), Vector3(-0.55 + i * 0.055, 1.065, -0.374), INK)
	box(root, Vector3(0.008, 0.12, 0.006), Vector3(-0.08, 1.05, -0.38), Color(0.68, 0.19, 0.09))
	var scale := text(root, "2    4    6    8    10", Vector3(-0.16, 1.0, -0.38), 22, 0.0011, INK)
	scale.rotation.y = PI
	_gauge(root, Vector3(-0.72, 1.05, -0.35), 0.14, "SIGNAL", true)
	_gauge(root, Vector3(0.57, 1.05, -0.35), 0.14, "POWER", true)
	for x: float in [-0.58, -0.16, 0.26, 0.68]:
		cylinder(root, 0.105, 0.07, Vector3(x, 0.66, -0.38), BLACK, 0.2).rotation.x = PI * 0.5
		cylinder(root, 0.045, 0.008, Vector3(x, 0.66, -0.42), BRASS, 0.65).rotation.x = PI * 0.5
		box(root, Vector3(0.009, 0.05, 0.008), Vector3(x, 0.68, -0.429), PAPER).rotation.z = -0.4
	for i in 8:
		box(root, Vector3(0.17, 0.012, 0.008), Vector3(-0.8, 0.48 + i * 0.033, -0.347), BLACK)
	for x: float in [-0.95, 0.95]:
		rod(root, Vector3(x, 0.45, -0.37), Vector3(x, 1.2, -0.37), 0.018, CHROME, 0.7)
		for y: float in [0.45, 1.2]:
			rod(root, Vector3(x, y, -0.37), Vector3(x, y, -0.32), 0.018, CHROME, 0.7)
	plaque(root, "FIELD TRANSMITTER / TYPE 9", Vector3(0.05, 1.31, -0.343), Vector2(0.86, 0.09), PI)
	plaque(root, "TUNE     GAIN     FLIGHT     MARK", Vector3(0.06, 0.48, -0.348), Vector2(1.42, 0.06), PI)
	# Bakelite handset and its dropped cable on the right side.
	rod(root, Vector3(0.88, 0.81, -0.43), Vector3(0.88, 1.1, -0.43), 0.04, BLACK)
	for y: float in [0.8, 1.11]:
		cylinder(root, 0.07, 0.07, Vector3(0.88, y, -0.44), BLACK).rotation.x = PI * 0.5
	var last := Vector3(0.88, 0.8, -0.43)
	for i in 10:
		var next := Vector3(0.88 + sin(i * 0.9) * 0.028, 0.77 - i * 0.045, -0.39)
		rod(root, last, next, 0.009, BLACK)
		last = next
	var lamp_mat := StandardMaterial3D.new()
	lamp_mat.emission_enabled = true
	lamp_mat.emission_energy_multiplier = 0.7
	var lamp := cylinder(root, 0.037, 0.022, Vector3(0.8, 1.33, -0.354), BRASS, 0.7)
	lamp.rotation.x = PI * 0.5
	var lens := cylinder(root, 0.026, 0.01, Vector3(0.8, 1.33, -0.372), PAPER)
	lens.rotation.x = PI * 0.5
	lens.material_override = lamp_mat
	return {"root": root, "lamp_material": lamp_mat}


func teleprinter(parent: Node, pos: Vector3) -> Node3D:
	var root := group(parent, "Teleprinter", pos)
	for x: float in [-0.27, 0.27]:
		for z: float in [-0.19, 0.19]:
			box(root, Vector3(0.055, 0.65, 0.055), Vector3(x, 0.325, z), EDGE, 0.3)
	box(root, Vector3(0.72, 0.065, 0.64), Vector3(0, 0.67, -0.03), WOOD, 0.0, 0.018)
	box(root, Vector3(0.61, 0.25, 0.42), Vector3(0, 0.84, 0), ENAMEL, 0.25, 0.035)
	var keyboard := box(root, Vector3(0.58, 0.085, 0.25), Vector3(0, 0.77, -0.3), BLACK, 0.1, 0.015)
	keyboard.rotation.x = 0.18
	for row in 3:
		for key in 9:
			cylinder(root, 0.018, 0.022, Vector3(-0.235 + key * 0.058 + (row % 2) * 0.012, 0.83 + row * 0.008, -0.39 + row * 0.07), PAPER, 0.1, -1.0, 8)
	box(root, Vector3(0.25, 0.022, 0.025), Vector3(0, 0.81, -0.455), BLACK, 0.2, 0.005)
	rod(root, Vector3(-0.3, 1.0, 0), Vector3(0.3, 1.0, 0), 0.045, BLACK)
	rod(root, Vector3(-0.32, 1.0, 0), Vector3(-0.37, 1.0, 0), 0.064, BRASS, 0.6)
	var sheet := box(root, Vector3(0.42, 0.34, 0.006), Vector3(0, 1.15, 0.025), PAPER)
	sheet.rotation.x = 0.14
	var order := text(root, "TOWER NINE\n--------------\nORDERS RECEIVED\n\nRIVER SECTOR\nSTAND BY", Vector3(0, 1.17, -0.012), 22, 0.001, INK)
	order.rotation.y = PI
	for i in 6:
		box(root, Vector3(0.15, 0.012, 0.008), Vector3(0.2, 0.85 + i * 0.026, -0.216), BLACK)
	plaque(root, "TELEPRINTER / INCOMING", Vector3(0, 0.72, -0.353), Vector2(0.61, 0.06), PI)
	return root


func wind_instruments(parent: Node, pos: Vector3) -> Dictionary:
	var root := group(parent, "WindInstruments", pos)
	root.rotation.y = PI * 0.5
	box(root, Vector3(0.86, 0.49, 0.05), Vector3.ZERO, ENAMEL, 0.3, 0.025)
	var direction := _gauge(root, Vector3(-0.22, 0.03, 0.04), 0.16, "N  /  WIND", false)
	var speed := _gauge(root, Vector3(0.22, 0.03, 0.04), 0.16, "M / S", false)
	plaque(root, "WIND OBSERVATION", Vector3(0, 0.32, 0), Vector2(0.7, 0.075))
	var readout := text(root, "WIND", Vector3(0, -0.16, 0.04), 25, 0.001, PAPER)
	return {"root": root, "direction": direction, "speed": speed, "label": readout}


func clock(parent: Node, pos: Vector3) -> Label3D:
	var root := group(parent, "StationClock", pos)
	root.rotation.y = PI
	_gauge(root, Vector3.ZERO, 0.23, "MISSION TIME", false)
	box(root, Vector3(0.25, 0.075, 0.008), Vector3(0, -0.08, 0.065), BLACK)
	return text(root, "00:00", Vector3(0, -0.08, 0.073), 30, 0.0012, PAPER)


func launcher(parent: Node, pos: Vector3) -> Node3D:
	var root := group(parent, "SmokeSignalLauncher", pos)
	box(root, Vector3(0.3, 0.16, 0.38), Vector3(0, -0.15, 0), ENAMEL, 0.3, 0.025)
	rod(root, Vector3(-0.08, -0.13, -0.13), Vector3(0.08, -0.13, 0.13), 0.025, CHROME, 0.6)
	var barrel := cylinder(root, 0.085, 0.73, Vector3.ZERO, ENAMEL, 0.45)
	barrel.rotation.z = -PI * 0.5
	for x: float in [-0.28, 0.23]:
		cylinder(root, 0.098, 0.045, Vector3(x, 0, 0), BRASS, 0.65).rotation.z = PI * 0.5
	cylinder(root, 0.066, 0.012, Vector3(0.375, 0, 0), BLACK).rotation.z = PI * 0.5
	rod(root, Vector3(-0.22, -0.03, 0), Vector3(-0.25, -0.2, 0), 0.034, WOOD)
	for i in 3:
		cylinder(root, 0.036, 0.16, Vector3(-0.16 + i * 0.12, -0.24, 0.25), Color(0.53, 0.2, 0.12), 0.3)
	return root


func crate(parent: Node, pos: Vector3, size: Vector3, title: String) -> Node3D:
	var root := group(parent, "SupplyCrate", pos)
	box(root, size, Vector3(0, size.y * 0.5, 0), WOOD.lightened(0.12), 0.0, 0.015)
	for y: float in [0.06, size.y - 0.06]:
		box(root, Vector3(size.x + 0.018, 0.06, size.z + 0.018), Vector3(0, y, 0), WOOD.darkened(0.23))
	for x: float in [-size.x * 0.3, size.x * 0.3]:
		box(root, Vector3(0.035, size.y + 0.018, size.z + 0.03), Vector3(x, size.y * 0.5, 0), EDGE, 0.5)
	plaque(root, title, Vector3(0, size.y * 0.5, size.z * 0.5 + 0.02), Vector2(size.x * 0.72, 0.09))
	return root


func _gauge(parent: Node, pos: Vector3, radius: float, title: String, face_negative_z: bool) -> Node3D:
	var root := group(parent, "Dial", pos)
	if face_negative_z:
		root.rotation.y = PI
	cylinder(root, radius, 0.035, Vector3.ZERO, BRASS, 0.65).rotation.x = PI * 0.5
	cylinder(root, radius * 0.86, 0.012, Vector3(0, 0, 0.026), PAPER).rotation.x = PI * 0.5
	for i in 12:
		var angle := float(i) * TAU / 12.0
		var tick := box(root, Vector3(0.007, radius * 0.12, 0.003), Vector3(sin(angle) * radius * 0.7, cos(angle) * radius * 0.7, 0.034), INK)
		tick.rotation.z = -angle
	var needle := group(root, "Needle", Vector3(0, 0, 0.04))
	box(needle, Vector3(0.012, radius * 0.68, 0.004), Vector3(0, radius * 0.24, 0), Color(0.59, 0.16, 0.08)).rotation.z = 0.0
	cylinder(root, radius * 0.11, 0.008, Vector3(0, 0, 0.046), BLACK, 0.35).rotation.x = PI * 0.5
	text(root, title, Vector3(0, -radius * 0.46, 0.04), 22, radius * 0.006, INK)
	return needle


## Chamfered corners use 26 flat faces instead of a subdivision modifier.
## Reuse the same geometry for repeated legs/boxes and retain crisp highlights.
func _bevel_mesh(size: Vector3, amount: float) -> ArrayMesh:
	var b := minf(amount, minf(size.x, minf(size.y, size.z)) * 0.3)
	var key := "%s/%.4f" % [size, b]
	if _bevel_meshes.has(key):
		return _bevel_meshes[key]
	var h := size * 0.5
	var inner := h - Vector3.ONE * b
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for axis in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		for side: float in [-1.0, 1.0]:
			var points: Array[Vector3] = []
			for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var p := Vector3.ZERO
				p[axis] = h[axis] * side
				p[u] = inner[u] * corner.x
				p[v] = inner[v] * corner.y
				points.append(p)
			_face(surface, points)
		for su: float in [-1.0, 1.0]:
			for sv: float in [-1.0, 1.0]:
				var points: Array[Vector3] = []
				for pair: Vector2 in [Vector2(-1, 0), Vector2(1, 0), Vector2(1, 1), Vector2(-1, 1)]:
					var p := Vector3.ZERO
					p[axis] = inner[axis] * pair.x
					p[u] = (h[u] if pair.y == 0 else inner[u]) * su
					p[v] = (inner[v] if pair.y == 0 else h[v]) * sv
					points.append(p)
				_face(surface, points)
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				_face(surface, [Vector3(h.x * sx, inner.y * sy, inner.z * sz), Vector3(inner.x * sx, h.y * sy, inner.z * sz), Vector3(inner.x * sx, inner.y * sy, h.z * sz)])
	var mesh := surface.commit()
	_bevel_meshes[key] = mesh
	return mesh


func _face(surface: SurfaceTool, points: Array[Vector3]) -> void:
	var normal := (points[1] - points[0]).cross(points[2] - points[0]).normalized()
	var centre := Vector3.ZERO
	for p: Vector3 in points:
		centre += p
	if normal.dot(centre) < 0.0:
		points.reverse()
		normal = -normal
	# Godot treats clockwise vertex winding as the outside of a triangle.
	for i in range(1, points.size() - 1):
		for j: int in [0, i + 1, i]:
			surface.set_normal(normal)
			surface.add_vertex(points[j])
