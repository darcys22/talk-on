class_name Tower
extends Node3D
## Assembles the observation post from reusable, mesh-built instrument assets.
## Station positions remain the gameplay contract; art can change independently.

const FLOOR_Y := 30.0
const HALF := 3.0
const WALL_H := 2.8
const SILL := 1.2
const LINTEL := 2.0
const THICK := 0.3

const CONCRETE := Color(0.48, 0.48, 0.40)
const STEEL := Color(0.23, 0.27, 0.21)
const BRASS := Color(0.72, 0.58, 0.28)
const STENCIL := Color(0.92, 0.88, 0.72)

## Each station: {"id", "pos", "radius", "prompt"}.
var stations: Array = []
var scope_camera: Camera3D

var _wind_label: Label3D
var _clock_label: Label3D
var _lamp_material: StandardMaterial3D
var _refresh := 0.0
var _art := TowerAssets.new()
var _wind_needle: Node3D
var _speed_needle: Node3D


func _ready() -> void:
	_build_shell()
	_build_stations()
	# Keep the two needle pivots independent; all other geometry is static.
	StaticBatch.merge(self, [_wind_needle, _speed_needle])


func _process(delta: float) -> void:
	_refresh -= delta
	if _refresh > 0.0:
		return
	_refresh = 0.5
	# Needles lag and wobble a little, so one glance is never exact.
	var shown_from := snappedf(Game.wind_from + randf_range(-6.0, 6.0), 5.0)
	var shown_speed := maxf(Game.wind_speed + randf_range(-0.6, 0.6), 0.0)
	_wind_label.text = "%03d DEG  /  %.0f M/S" % [int(fposmod(shown_from, 360.0)), shown_speed]
	_wind_needle.rotation.z = -deg_to_rad(shown_from)
	_speed_needle.rotation.z = deg_to_rad(115.0 - minf(shown_speed, 20.0) * 11.5)
	var t := int(ceil(Game.time_left))
	_clock_label.text = "%02d:%02d" % [t / 60, t % 60]
	var strength: float = Game.radio.signal_strength()
	var lamp := Color(0.15, 0.15, 0.12)
	if Game.radio.generator_on:
		lamp = Color(0.9, 0.35, 0.1).lerp(Color(0.3, 1.0, 0.3), strength)
	_lamp_material.albedo_color = lamp
	_lamp_material.emission = lamp


## The station the camera is looking at from close by, or an empty dictionary.
func station_in_view(cam: Camera3D) -> Dictionary:
	var origin := cam.global_position
	var forward := -cam.global_transform.basis.z
	var best := {}
	var best_angle := 999.0
	for st: Dictionary in stations:
		var to: Vector3 = (st.pos as Vector3) - origin
		var dist := to.length()
		if dist > 3.2 or dist < 0.01:
			continue
		var angle := forward.angle_to(to)
		var allowed := atan2(float(st.radius), dist) + 0.12
		if angle < allowed and angle < best_angle:
			best = st
			best_angle = angle
	return best


func _build_shell() -> void:
	var shell := _art.group(self, "ObservationRoom")
	var span := HALF * 2.0 + THICK * 2.0
	var off := HALF + THICK * 0.5
	var upper_h := WALL_H - LINTEL
	_art.box(shell, Vector3(span, THICK, span), Vector3(0, FLOOR_Y - THICK * 0.5, 0), CONCRETE.darkened(0.25))
	_art.box(shell, Vector3(span, THICK, span), Vector3(0, FLOOR_Y + WALL_H + THICK * 0.5, 0), CONCRETE.darkened(0.1))
	_art.box(shell, Vector3(5.0, FLOOR_Y, 5.0), Vector3(0, FLOOR_Y * 0.5 - THICK, 0), CONCRETE.darkened(0.3))
	_art.box(shell, Vector3(span, WALL_H, THICK), Vector3(0, FLOOR_Y + WALL_H * 0.5, off), CONCRETE)
	var low_y := FLOOR_Y + SILL * 0.5
	var up_y := FLOOR_Y + LINTEL + upper_h * 0.5
	_art.box(shell, Vector3(span, SILL, THICK), Vector3(0, low_y, -off), CONCRETE)
	_art.box(shell, Vector3(span, upper_h, THICK), Vector3(0, up_y, -off), CONCRETE)
	for side: float in [-1.0, 1.0]:
		_art.box(shell, Vector3(THICK, SILL, span), Vector3(off * side, low_y, 0), CONCRETE)
		_art.box(shell, Vector3(THICK, upper_h, span), Vector3(off * side, up_y, 0), CONCRETE)
		_art.box(shell, Vector3(0.4, WALL_H, 0.4), Vector3(off * side, FLOOR_Y + WALL_H * 0.5, -off), CONCRETE.darkened(0.15))
	# Olive-painted lower walls, capped with timber observation sills.
	_art.box(shell, Vector3(5.98, 0.94, 0.028), Vector3(0, FLOOR_Y + 0.51, -2.986), TowerAssets.ENAMEL.lightened(0.07))
	_art.box(shell, Vector3(5.98, 0.98, 0.028), Vector3(0, FLOOR_Y + 0.53, 2.986), TowerAssets.ENAMEL.lightened(0.07))
	_art.box(shell, Vector3(6.1, 0.065, 0.34), Vector3(0, FLOOR_Y + SILL, -3.0), TowerAssets.WOOD, 0.0, 0.015)
	for side: float in [-1.0, 1.0]:
		_art.box(shell, Vector3(0.028, 0.94, 6.0), Vector3(side * 2.986, FLOOR_Y + 0.51, 0), TowerAssets.ENAMEL.lightened(0.07))
		_art.box(shell, Vector3(0.34, 0.065, 6.1), Vector3(side * 3.0, FLOOR_Y + SILL, 0), TowerAssets.WOOD, 0.0, 0.015)
		# Narrow steel mullions keep the long view open.
		for z: float in [-1.3, 1.3]:
			_art.box(shell, Vector3(0.055, 0.8, 0.055), Vector3(side * 3.03, FLOOR_Y + 1.6, z), TowerAssets.EDGE, 0.4)
		_art.box(shell, Vector3(0.055, 0.09, 6.0), Vector3(side * 2.98, FLOOR_Y + 0.055, 0), TowerAssets.EDGE)
	for z: float in [-2.98, 2.98]:
		_art.box(shell, Vector3(6.0, 0.09, 0.055), Vector3(0, FLOOR_Y + 0.055, z), TowerAssets.EDGE)
	# Panel joints and floor divisions add scale without decals or big textures.
	for x: float in [-2.0, -1.0, 0.0, 1.0, 2.0]:
		_art.box(shell, Vector3(0.009, 0.96, 0.006), Vector3(x, FLOOR_Y + 0.51, -2.968), TowerAssets.EDGE.lightened(0.1))
		_art.box(shell, Vector3(0.012, 0.002, 5.9), Vector3(x, FLOOR_Y + 0.002, 0), CONCRETE.darkened(0.38))
	for z: float in [-2.0, -1.0, 0.0, 1.0, 2.0]:
		_art.box(shell, Vector3(5.9, 0.002, 0.012), Vector3(0, FLOOR_Y + 0.002, z), CONCRETE.darkened(0.38))
	for x: float in [-2.1, 0.0, 2.1]:
		_art.box(shell, Vector3(0.1, 0.14, 6.0), Vector3(x, FLOOR_Y + 2.72, 0), TowerAssets.EDGE, 0.3)
	for z: float in [-2.1, 2.1]:
		_art.box(shell, Vector3(5.9, 0.06, 0.08), Vector3(0, FLOOR_Y + 2.76, z), TowerAssets.EDGE, 0.3)
	# Caged practical lamp and conduit; it is the room's only local light.
	var fixture := _art.group(shell, "CagedCeilingLamp", Vector3(0, FLOOR_Y + 2.53, 0.55))
	_art.cylinder(fixture, 0.16, 0.09, Vector3(0, 0.12, 0), TowerAssets.EDGE, 0.5)
	_art.cylinder(fixture, 0.1, 0.14, Vector3.ZERO, Color(0.94, 0.76, 0.43))
	for i in 6:
		var a := i * TAU / 6.0
		_art.rod(fixture, Vector3(sin(a) * 0.125, -0.1, cos(a) * 0.125), Vector3(sin(a) * 0.125, 0.1, cos(a) * 0.125), 0.009, TowerAssets.EDGE, 0.6)
	_art.cylinder(fixture, 0.14, 0.018, Vector3(0, -0.1, 0), TowerAssets.EDGE, 0.5)
	_art.rod(shell, Vector3(0, FLOOR_Y + 2.69, 0.55), Vector3(0, FLOOR_Y + 2.69, 2.96), 0.016, TowerAssets.EDGE, 0.4)
	_art.rod(shell, Vector3(0, FLOOR_Y + 2.69, 2.96), Vector3(0, FLOOR_Y + 1.53, 2.96), 0.016, TowerAssets.EDGE, 0.4)
	var bulb := OmniLight3D.new()
	bulb.name = "WarmPracticalLight"
	bulb.position = Vector3(0, FLOOR_Y + 2.46, 0.55)
	bulb.light_color = Color(1.0, 0.77, 0.47)
	bulb.light_energy = 0.85
	bulb.omni_range = 7.0
	add_child(bulb)
	# Storage stays outside the central walking route.
	_art.crate(self, Vector3(2.34, FLOOR_Y, 2.41), Vector3(0.82, 0.48, 0.6), "SIGNAL STORES")
	_art.crate(self, Vector3(2.35, FLOOR_Y + 0.49, 2.43), Vector3(0.66, 0.35, 0.48), "DRY CELLS")
	_build_wall_details()


func _build_wall_details() -> void:
	var details := _art.group(self, "WallDetails")
	# Sealed access hatch on the back wall, a notice and a small first-aid box.
	_art.box(details, Vector3(0.62, 1.42, 0.065), Vector3(-1.34, FLOOR_Y + 0.73, 2.95), TowerAssets.EDGE, 0.3, 0.025)
	_art.box(details, Vector3(0.5, 1.28, 0.028), Vector3(-1.34, FLOOR_Y + 0.73, 2.9), TowerAssets.ENAMEL, 0.2, 0.016)
	_art.rod(details, Vector3(-1.15, FLOOR_Y + 0.8, 2.85), Vector3(-1.15, FLOOR_Y + 0.96, 2.85), 0.018, TowerAssets.BRASS, 0.6)
	_art.plaque(details, "SEALED / 09", Vector3(-1.34, FLOOR_Y + 1.1, 2.87), Vector2(0.37, 0.085), PI)
	_art.box(details, Vector3(0.42, 0.37, 0.09), Vector3(2.25, FLOOR_Y + 2.35, 2.91), TowerAssets.PAPER.darkened(0.15), 0.2, 0.02)
	_art.box(details, Vector3(0.18, 0.045, 0.009), Vector3(2.25, FLOOR_Y + 2.35, 2.86), Color(0.54, 0.15, 0.1))
	_art.box(details, Vector3(0.045, 0.18, 0.009), Vector3(2.25, FLOOR_Y + 2.35, 2.855), Color(0.54, 0.15, 0.1))
	_art.plaque(details, "OBSERVATION POST 09", Vector3(0, FLOOR_Y + 2.24, 2.97), Vector2(1.5, 0.18), PI)
	_art.plaque(details, "KEEP TRANSMISSIONS SHORT", Vector3(-2.97, FLOOR_Y + 2.3, 0.3), Vector2(1.0, 0.11), PI * 0.5)


func _build_stations() -> void:
	_art.scope(self, Vector3(0, FLOOR_Y, -2.45))
	_art.plaque(self, "RANGEFINDER", Vector3(0.72, FLOOR_Y + 1.01, -2.96), Vector2(0.54, 0.09))
	_add_station("scope", Vector3(0, FLOOR_Y + 1.4, -2.5), 0.45, "Use the scope")
	scope_camera = Camera3D.new()
	scope_camera.position = Vector3(0, FLOOR_Y + 1.6, -3.4)
	scope_camera.near = 0.5
	scope_camera.far = 9000.0
	scope_camera.fov = 4.0
	add_child(scope_camera)

	_art.map_table(self, Vector3(0, FLOOR_Y, -0.3))
	_add_station("map", Vector3(0, FLOOR_Y + 0.92, -0.3), 0.7, "Use the map table")

	var radio := _art.radio(self, Vector3(0, FLOOR_Y, 2.65))
	_lamp_material = radio.lamp_material
	_add_station("radio", Vector3(0, FLOOR_Y + 1.0, 2.4), 0.9, "Use the radio")

	_art.teleprinter(self, Vector3(-2.2, FLOOR_Y, 2.7))
	_art.plaque(self, "INCOMING ORDERS", Vector3(-2.2, FLOOR_Y + 1.68, 2.97), Vector2(0.69, 0.1), PI)
	_add_station("teleprinter", Vector3(-2.2, FLOOR_Y + 1.0, 2.6), 0.5, "Read the teleprinter")
	_clock_label = _art.clock(self, Vector3(2.0, FLOOR_Y + 1.75, 2.93))

	_art.launcher(self, Vector3(2.6, FLOOR_Y + 1.3, -0.8))
	_art.plaque(self, "SMOKE / RED", Vector3(2.96, FLOOR_Y + 0.95, -0.8), Vector2(0.56, 0.09), -PI * 0.5)
	_add_station("launcher", Vector3(2.6, FLOOR_Y + 1.3, -0.8), 0.45, "Fire a smoke marker at the card grid")
	var wind := _art.wind_instruments(self, Vector3(-2.94, FLOOR_Y + 0.85, -0.8))
	_wind_label = wind.label
	_wind_needle = wind.direction
	_speed_needle = wind.speed


func _add_station(id: String, pos: Vector3, radius: float, prompt: String) -> void:
	stations.append({"id": id, "pos": pos, "radius": radius, "prompt": prompt})
