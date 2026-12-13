class_name ValleyLandscape
extends RefCounted
## One build per geography. Work in metres east and forward in the post frame.
## The parent rotation takes every batch back to global EN, including its bounds.

const TREES := {"oak": 15.0, "fir": 17.0, "poplar": 20.0, "copse": 14.0, "hedge": 2.3}
const HOUSES := ["weavers", "market", "gables", "inn"]
const FIELD_ORIGIN := Vector2(102, 87)
const FIELD_SIZE := Vector2(294, 250)
const MASK_SIZE := 2048
const MASK_SPAN := 4096.0
const MASK_ORIGIN := Vector2(-2048, -1536)

var _sites := {}
var _roads: Array[Dictionary]
var _water_width: float
var _heading: float
var _rng := RandomNumberGenerator.new()
var _batches := {}
var _clearings: Array[Vector3] = []
var _plots: Array[Rect2] = []
var _mask := Image.create_empty(MASK_SIZE, MASK_SIZE, false, Image.FORMAT_RGBA8)
var _brushes := {}
var _quarry: bool


func populate(parent: Node3D, roads: Array[Dictionary], half_width: float, heading: float) -> Texture2D:
	_roads = roads
	_water_width = half_width
	_heading = heading
	_quarry = not Game.valley.terrain.get("fields", true)
	_rng.seed = hash(Game.landmarks)
	_mask.fill(Color.BLACK)
	for lm: Dictionary in Game.landmarks:
		var p := Vector2(lm.x, lm.n).rotated(_heading)
		_sites[lm.type] = p
		if lm.type != "wood":
			_clearings.append(Vector3(p.x, p.y, 0))
		if lm.type not in ["wood", "crossroads"]:
			_shade(p, 18 if lm.type in ["farm", "church", "barn", "chimney"] else 8)
	for meadow: Vector3 in Game.valley.clearings:
		var p := Vector2(meadow.x, meadow.y).rotated(_heading)
		_clearings.append(Vector3(p.x, p.y, meadow.z))

	_settlements()
	_farmsteads()
	_lanes()
	_pastures()
	_woods()
	var landscape := Node3D.new()
	landscape.name = "Landscape"
	landscape.rotation.y = -_heading
	parent.add_child(landscape)
	for cell: Vector2i in _batches:
		var block := Node3D.new()
		block.name = "Sector_%d_%d" % [cell.x, cell.y]
		landscape.add_child(block)
		for model: String in _batches[cell]:
			block.add_child(ValleyAssets.instances(model, _batches[cell][model]))
	_mask.convert(Image.FORMAT_RG8)
	_mask.generate_mipmaps()
	return ImageTexture.create_from_image(_mask)


func _open(p: Vector2, radius: float, height: float) -> bool:
	if absf(p.y - _sites.bridge.y) < _water_width + radius: return false
	for road in _roads:
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p, road.from, road.to)) < radius + 6:
			return false
	for clearing in _clearings:
		var site := Vector2(clearing.x, clearing.y)
		if p.distance_squared_to(site) < (radius + clearing.z + 34) ** 2: return false
		# The narrowest view is downstairs. Include the width of the room,
		# the object's crown and the area immediately beside each landmark.
		var along := p.dot(site) / maxf(site.length_squared(), 1.0)
		if along < 0 or along > 1 or 30.0 * (1 - along) > height + 2: continue
		if p.distance_squared_to(site * along) < (radius + 16 + clearing.z * along) ** 2: return false
	return true


func _place(model: String, p: Vector2, yaw := 0.0, size := Vector3.ONE) -> void:
	var cell := Vector2i((p / 520.0).floor())
	if not _batches.has(cell): _batches[cell] = {}
	var group: Dictionary = _batches[cell]
	if not group.has(model): group[model] = []
	var basis := Basis(Vector3.UP, yaw).scaled_local(size)
	group[model].append(Transform3D(basis, Game.world_of(p)))


# Red holds soft ground contact beyond the room's directional shadow range.
# Green is gravel. Both live on the terrain itself so nothing floats over it.
func _pixel(p: Vector2) -> Vector2i:
	return Vector2i(((p - MASK_ORIGIN) * (MASK_SIZE / MASK_SPAN)).round())


func _shade(p: Vector2, metres: float) -> void:
	var radius := maxi(1, roundi(metres * MASK_SIZE / MASK_SPAN))
	if not _brushes.has(radius):
		var size := radius * 2 + 1
		var brush := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
		for y in size:
			for x in size:
				var d := Vector2(x - radius, y - radius).length() / (radius + .5)
				brush.set_pixel(x, y, Color(1, 0, 0, .82 * (1.0 - smoothstep(.25, 1.0, d))))
		_brushes[radius] = brush
	var stamp: Image = _brushes[radius]
	_mask.blend_rect(stamp, Rect2i(Vector2i.ZERO, stamp.get_size()), _pixel(p) - Vector2i.ONE * radius)


func _gravel(a: Vector2, b: Vector2, width: float) -> void:
	var rect := Rect2(a, b - a).abs().grow(width * .5)
	_mask.fill_rect(Rect2i(_pixel(rect.position), _pixel(rect.end) - _pixel(rect.position)), Color(0, .9, 0))


func _settlements() -> void:
	var bridge: Vector2 = _sites.bridge
	var chapel: Vector2 = _sites.church
	var works: Vector2 = _sites.chimney
	var tank: Vector2 = _sites.water_tower
	# Two facing terraces per street, staggered blocks, a central square and
	# mill yards on the edge of the river town. Keep the bridge approach open.
	var centre := bridge + Vector2(162, _water_width + 176)
	_street(centre, 6, true)
	_street(centre + Vector2(0, 61), 7)
	_street(centre + Vector2(0, -61), 5)
	_street(centre + Vector2(0, 122), 4)
	_gravel(centre + Vector2(26, -61), centre + Vector2(26, 122), 7)
	_gravel(centre - Vector2(81, 0), Vector2(bridge.x, centre.y), 8)
	_street(chapel + Vector2(-57, 93), 5)
	_street(chapel + Vector2(-146, 32), 3)
	_street(works + Vector2(-45, 91), 4, false, true)
	_street(tank + Vector2(-54, 95), 4, false, true)
	_street(Vector2(-485, -684), 5)
	_street(Vector2(746, -292), 3)
	# The nearer market quarter is visible over the orchard without optics.
	var market := Vector2(-426, 514)
	_street(market, 5, true)
	_street(market + Vector2(0, 58), 6, false, true)
	_street(market + Vector2(0, -58), 4)
	_gravel(market + Vector2(26, -58), market + Vector2(26, 58), 7)
	_gravel(market + Vector2(26, 58), Vector2(market.x + 26, _sites.crossroads.y), 7)


func _street(centre: Vector2, count: int, square := false, industrial := false) -> void:
	var extent := 26.0 * count + 14
	if absf(centre.y - _sites.bridge.y) < _water_width + 28: return
	var plot := Rect2(centre - Vector2(extent, 27), Vector2(extent * 2, 54))
	for other in _plots:
		if other.intersects(plot): return
	_gravel(centre - Vector2(extent, 0), centre + Vector2(extent, 0), 9)
	for side: float in [-1, 1]:
		for col in range(-count, count + 1):
			var p := centre + Vector2(col * 26, side * _rng.randf_range(13.6, 16.0))
			var hall := square and side > 0 and col == 0
			var height := 31 if hall else (26 if industrial else 19)
			if not _open(p, 14, height): continue
			if col == 1 and count >= 4: continue
			if square and col in [-1, 0, 1] and not hall: continue
			if not hall and _rng.randf() < .16:
				_tree("oak", p, .85)
				continue
			var model: String = HOUSES[_rng.randi_range(0, HOUSES.size() - 1)]
			if industrial and _rng.randf() < .4: model = "mill"
			if hall: model = "hall"
			_place("town_" + model, p, 0.0 if side > 0 else PI, Vector3(_rng.randf_range(.91, 1.03), _rng.randf_range(.86, 1.07), 1))
			_shade(p, 18)
	_plots.append(plot)


func _farmsteads() -> void:
	# A kitchen yard and cart shed face the lane below the observation windows.
	# Leave a gap at the turn-in, and keep the doorways free of undergrowth.
	var yards: Array[Vector2] = [Vector2(-49, 111), Vector2(-211, -186), Vector2(455, 688), Vector2(308, -435)]
	if _quarry: yards.append(Vector2(166, 321))
	elif _water_width > 40: yards.append(Vector2(-180, 352))
	else: yards.append(Vector2(164, 258))
	for yard in yards:
		var plot := Rect2(yard - Vector2(35, 24), Vector2(70, 49))
		if not _open(yard, 38, 12) or _plots.any(func(other: Rect2) -> bool: return other.intersects(plot)): continue
		_plots.append(plot)
		_place("town_cottage", yard, .14)
		_place("town_shed", yard + Vector2(22, -9), -1.32)
		_gravel(yard + Vector2(-7, -13), yard + Vector2(17, -10), 8)
		_gravel(yard + Vector2(9, -13), yard + Vector2(9, -34), 4)
		_shade(yard, 16)
		_shade(yard + Vector2(22, -9), 8)
		for i in 5:
			if i != 3: _place("field_fence", yard + Vector2(i * 10 - 20, -21))
		for i in 4:
			_place("field_fence", yard + Vector2(-25, i * 10 - 16), PI / 2)
		for j in 9:
			var p := yard + Vector2(j * 6 - 26, _rng.randf_range(13, 17))
			_place("woodland_hedge", p, 0, Vector3(2, 1, 1))
			_shade(p, 4)
		for x: float in [-29, 29]:
			_tree("oak", yard + Vector2(x, 27), 1.1)


func _lanes() -> void:
	for road in _roads:
		var a: Vector2 = road.from
		var b: Vector2 = road.to
		var axis := a.direction_to(b)
		var normal := axis.rotated(PI / 2)
		var yaw := axis.angle()
		# A span is strung only between two existing poles.
		var previous := false
		for j in int(a.distance_to(b) / 40):
			var p := a + axis * (20 + j * 40) + normal * 10
			var accepted := _open(p, 2, 10) and not _in_plot(p)
			if accepted:
				_place("field_telegraph", p, yaw)
				if previous: _place("field_wires", p - axis * 40, yaw)
			previous = accepted
		for side: float in [-1, 1]:
			for j in int(a.distance_to(b) / 14):
				if sin(j * .37 + side) < .17 or _rng.randf() < .22: continue
				var p := a + axis * (j * 14) + normal * side * _rng.randf_range(16, 19)
				_tree("poplar", p, _rng.randf_range(.66, 1.04))
	# Extend the narrow farm road with an approach lane and two gated paddocks.
	var start: Vector2 = _roads[0].from
	_gravel(Vector2(0, 24), Vector2(start.x, 24), 5)
	_gravel(Vector2(start.x, 24), start, 5)
	_gravel(Vector2.ZERO, Vector2(0, 226), 5)
	_gravel(Vector2(0, 226), Vector2(175, 226), 4)
	for side: float in [-1, 1]:
		for distance: float in [80, 220]:
			var gate := start + Vector2(side * 13, distance)
			if not _open(gate, 2, 2): continue
			_place("field_gate", gate, PI / 2)
			for j in 9:
				var p := gate + Vector2(0, 8 + j * 10)
				if _open(p, 2, 2): _place("field_fence", p, PI / 2)


func _pastures() -> void:
	# Near walls, a few offsets and omissions break up the field pattern.
	for side: float in [-1, 1]:
		for j in 28:
			var p := Vector2(side * (11 + j * 4.6), 76 + sin(j * .41) * .75)
			if j in [6, 7]: continue
			_tree("hedge", p, _rng.randf_range(.74, 1.2), 0)
		for j in 9:
			_tree("poplar", Vector2(side * (13 + sin(j)), 114 + j * 12), _rng.randf_range(.66, .89))
		for j in 6:
			_place("field_fence", Vector2(side * (11 + j * 10), 45))
			_shade(Vector2(side * (11 + j * 10), 45), 3)
	_gravel(Vector2(-40, 77), Vector2(-40, 69), 4)
	_gravel(Vector2(-40, 69), Vector2(41, 69), 4)
	_gravel(Vector2(41, 69), Vector2(41, 132), 4)
	_gravel(Vector2(41, 132), Vector2(0, 132), 4)
	if not _quarry:
		for p: Vector2 in [Vector2(57, 104), Vector2(73, 106), Vector2(62, 116)]:
			if _open(p, 4, 4):
				_place("field_hayrick", p, _rng.randf_range(0, PI))
				_shade(p, 6)
	# Ragged hawthorn boundaries with gaps for the farm tracks.
	for row in range(-4, 8):
		for col in range(-5, 6):
			var p := FIELD_ORIGIN + Vector2(col, row) * FIELD_SIZE
			if _rng.randf() < .48 and p.length() > 390: continue
			var axis := Vector2.RIGHT if _rng.randf() < .48 else Vector2.DOWN
			var length := _rng.randi_range(19, 43)
			for j in length:
				if _rng.randf() < .08: continue
				var hedge := p + axis * (j * 4.8) + axis.orthogonal() * (sin(j * .3) + _rng.randf_range(-.7, .7))
				_tree("hedge", hedge, _rng.randf_range(.74, 1.2), axis.angle())
				if _rng.randf() < .095:
					_tree("oak", hedge, _rng.randf_range(.52, 1.04))
			if not _quarry and _rng.randf() < .35:
				for j in _rng.randi_range(3, 8):
					var hay := p + axis * (j * 18 + 15) + axis.orthogonal() * _rng.randf_range(20, 46)
					if _open(hay, 4, 4) and not _in_plot(hay):
						_place("field_hayrick", hay, _rng.randf_range(-.3, .3))
						_shade(hay, 5)
	for orchard: Vector2 in [Vector2(-154, 156), Vector2(260, -212), _sites.farm + Vector2(-117, -58)]:
		for i in 7:
			for j in 5:
				var p := orchard + Vector2(i * 10, j * 12) + Vector2(_rng.randf(), _rng.randf())
				if not _open(p, 4, 8) or _in_plot(p): continue
				_place("tree", p, _rng.randf_range(0, TAU), Vector3.ONE * _rng.randf_range(.41, .62))
				_shade(p, 5)


func _in_plot(p: Vector2) -> bool:
	for plot in _plots:
		if plot.has_point(p): return true
	return false


func _tree(kind: String, p: Vector2, scale: float, yaw := INF) -> void:
	var shrub := kind == "hedge"
	if _in_plot(p): return
	var size := Vector3.ONE * scale
	if shrub: size.x *= 1.85
	else: size.y *= _rng.randf_range(.89, 1.14)
	if not _open(p, 3 if shrub else 6 * scale, TREES[kind] * size.y): return
	if is_inf(yaw): yaw = _rng.randf_range(0, TAU)
	_place("woodland_" + kind, p, yaw, size)
	_shade(p, (3 if shrub else 8) * scale)
	if not shrub:
		_shade(p + Vector2(.74, .67).rotated(_heading) * scale * 9.0, 8 * scale)


func _woods() -> void:
	# Coppice edges follow the river. Vary the depth of each group so a bend
	# in the line reveals the opposite bank rather than a solid wall of trees.
	for side: float in [-1, 1]:
		for i in range(-210, 211):
			if sin(.16 * i + side) + cos(.29 * i) < -.2: continue
			var p := Vector2(i * 10, _sites.bridge.y + side * (_water_width + _rng.randf_range(9, 35)))
			_tree("poplar" if _rng.randf() < .16 else "copse", p, _rng.randf_range(.48, 1.11))
	_grove(_sites.wood, Vector2(133, 108), 490)
	for p: Vector2 in [Vector2(-105, 53), Vector2(119, 62), Vector2(-52, -116), Vector2(95, -84)]:
		_grove(p, Vector2(57, 55), 58)
	for p: Vector2 in [Vector2(-780, 570), Vector2(495, 1510), Vector2(-965, 1570),
			Vector2(1420, 1240), Vector2(-1450, 155), Vector2(617, -650), Vector2(-624, -930)]:
		_grove(p, Vector2(210, 89), 312)
	for p: Vector2 in [Vector2(-112, 445), Vector2(290, 346), Vector2(-400, 835),
			Vector2(589, 912), Vector2(-595, -161), Vector2(718, 55), Vector2(134, -347),
			Vector2(415, 247), Vector2(133, 620), Vector2(-391, -146), Vector2(-335, 328)]:
		_grove(p, Vector2(86, 40), 133)
	for i in 24:
		var p := Vector2.from_angle(i * TAU / 24) * _rng.randf_range(1870, 2240)
		_grove(p, Vector2(395, 103), 200)


func _grove(centre: Vector2, extent: Vector2, count: int) -> void:
	var yaw := centre.angle() + PI * .5
	for i in count:
		var angle := _rng.randf_range(0, TAU)
		var radius := sqrt(_rng.randf()) * (1 + .16 * sin(5 * angle) + .08 * cos(9 * angle))
		var p := centre + (Vector2.from_angle(angle) * radius * extent).rotated(yaw)
		var species := "copse"
		var scale := _rng.randf_range(.67, 1.27)
		if centre.length() > 1700:
			scale *= 1.24
		elif centre.length() < 200 or _rng.randf() < .23:
			species = "fir" if _rng.randf() < (.78 if _quarry else .43) else "oak"
		_tree(species, p, scale)
