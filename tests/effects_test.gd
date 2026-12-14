extends Node3D
## Airborne strike effects retire; ground damage survives until mission reset.

var _failures: PackedStringArray = []


func _check(condition: bool, message: String) -> void:
	if not condition: _failures.append(message)


func _advance_tweens(seconds: float) -> void:
	# Exercise the real bound animations without a ten-second wall-clock wait.
	for tween: Tween in get_tree().get_processed_tweens():
		tween.pause()
		tween.custom_step(seconds)
	await get_tree().process_frame
	await get_tree().process_frame


func _ready() -> void:
	var valley := Valley.new()
	add_child(valley)
	TestSession.start(0)
	Game.paused = true
	await get_tree().process_frame
	var ground := valley.get_node("StrikeEffects/GroundMarks")
	var air := valley.get_node("StrikeEffects/AirborneEffects")
	var unit: Dictionary = Game.targets[0]
	var vehicle: Node3D = valley._unit_nodes[unit.id]
	var parked := vehicle.global_transform
	var body := ImportedAssets.first_mesh(vehicle)
	var other := ImportedAssets.first_mesh(valley._unit_nodes[Game.targets[1].id])
	var paint := other.get_active_material(0)
	unit.alive = false
	Game.unit_destroyed.emit(unit)
	_check(body.is_visible_in_tree() and ground.is_ancestor_of(body) and vehicle.global_transform.is_equal_approx(parked),
		"the authored truck remains in place when its finish burns")
	_check(body.get_active_material(0) != paint and other.get_active_material(0) == paint,
		"damage to one truck leaves the rest of the convoy's paint intact")
	Game.impacts.emit([unit.en], 20.0)
	_check(ground.get_child_count() == 2, "impact and wreck create two persistent ground marks")
	_check(air.get_child_count() == 3, "flash, dust and wreck smoke begin as airborne effects")
	var saved_marks := ground.get_children()
	var smoke := air.get_node("WreckSmoke") as MeshInstance3D
	var start_height := smoke.position.y
	var start_alpha := (smoke.material_override as BaseMaterial3D).albedo_color.a
	await _advance_tweens(0.25)
	_check(smoke.position.y > start_height and (smoke.material_override as BaseMaterial3D).albedo_color.a < start_alpha, "wreck smoke rises and begins fading instead of hanging motionless")
	await _advance_tweens(0.75)
	_check(air.get_child_count() == 2, "the impact flash retires before the slower dust and smoke")
	await _advance_tweens(Valley.SMOKE_LIFETIME + 1.0)
	_check(air.get_child_count() == 0, "all airborne geometry is freed after its bounded lifetime")
	_check(ground.get_children() == saved_marks, "crater and ground wreck remain after airborne effects disappear")
	Game.objectives_changed.emit()
	await get_tree().process_frame
	_check(ground.get_children() == saved_marks, "new training objectives retain earlier ground scars")
	Game.aircraft_run_started.emit("effect-test", "fighter", Vector2.ZERO, 90.0, 2.0)
	valley._process(17.0)
	_check((valley.get("_planes") as Dictionary).is_empty(), "the authored aircraft also retires after its departure window")
	Game.impacts.emit([Vector2.ZERO], 20.0)
	TestSession.start(1)
	Game.paused = true
	await get_tree().process_frame
	await get_tree().process_frame
	_check(ground.get_child_count() == 0 and air.get_child_count() == 0, "mission restart clears ground and airborne effects")
	await _advance_tweens(Valley.SMOKE_LIFETIME + 1.0)
	_check(ground.get_child_count() == 0 and air.get_child_count() == 0, "retired bound animations cannot recreate effects after restart")
	await Sound.shutdown()
	if _failures.is_empty():
		print("EFFECTS TEST PASSED")
		get_tree().quit(0)
	else:
		for failure: String in _failures: printerr("FAILED: " + failure)
		get_tree().quit(1)
