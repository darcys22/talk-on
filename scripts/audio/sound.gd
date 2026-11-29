extends Node
## Imported original soundscape. Autoload as Sound after Game.
## start_session() is called from the player's Start gesture, never on load.

const CLIPS := {
	"wind": preload("res://assets/audio/wind_loop.wav"),
	"generator": preload("res://assets/audio/generator_loop.wav"),
	"aircraft": preload("res://assets/audio/aircraft_prop_loop.wav"),
	"whistle": preload("res://assets/audio/bomb_whistle.wav"),
	"impact": preload("res://assets/audio/bomb_impact.wav"),
	"click": preload("res://assets/audio/switch_click.wav"),
	"paper": preload("res://assets/audio/paper_move.wav"),
	"teleprinter": preload("res://assets/audio/teleprinter.wav"),
	"squelch": preload("res://assets/audio/radio_squelch.wav"),
	"static": preload("res://assets/audio/radio_static_loop.wav"),
}
const AMBIENCE_BUS := "TalkOnAmbience"
const EFFECTS_BUS := "TalkOnEffects"
const CONFIG_PATH := "user://sound.cfg"

## Public handles for audio smoke checks and future mix settings.
var streams: Dictionary = {}
var players: Dictionary = {}
var session_started := false

var _muted := false
var _generator_gain := 0.0
var _flight_active := false
var _flight_elapsed := 0.0
var _flight_duration := 0.0
var _flight_start := Vector3.ZERO
var _flight_direction := Vector3.ZERO
var _flight_aim := Vector2.ZERO
var _whistle_started := false
var _last_click_ms := -1000
var _last_paper_ms := -1000
var _last_printer_ms := -1000
var _impact_voice := 0
var _impact_players: Array[AudioStreamPlayer3D] = []
var _random := RandomNumberGenerator.new()


func _ready() -> void:
	_ensure_bus(AMBIENCE_BUS)
	_ensure_bus(EFFECTS_BUS)
	for key: String in CLIPS:
		streams[key] = CLIPS[key]
	streams["printer"] = streams.teleprinter
	_make_player("wind", AMBIENCE_BUS, -24.0, true)
	_make_player("generator", AMBIENCE_BUS, -80.0, true)
	_make_player("static", AMBIENCE_BUS, -80.0, true)
	_make_player("click", EFFECTS_BUS, -17.0)
	_make_player("paper", EFFECTS_BUS, -20.0)
	_make_player("teleprinter", EFFECTS_BUS, -21.0)
	_make_player("printer", EFFECTS_BUS, -27.0)
	_make_player("squelch", EFFECTS_BUS, -22.0)
	_make_spatial("aircraft", -10.0, 1400.0, true)
	_make_spatial("whistle", -12.0, 1300.0)
	for i in 4:
		var voice := _make_spatial("impact", -10.0, 1600.0)
		voice.name = "Impact%d" % i
		_impact_players.append(voice)
	_random.seed = 909
	var config := ConfigFile.new()
	if config.load(CONFIG_PATH) == OK:
		_muted = bool(config.get_value("mix", "muted", false))
	_apply_mute()
	Game.aircraft_run.connect(_on_aircraft_run)
	Game.impacts.connect(_on_impacts)
	Game.log_line.connect(_on_log_line)
	Game.mission_started.connect(_on_mission_started)
	Game.mission_ended.connect(_on_mission_ended)


func start_session() -> void:
	if players.is_empty():
		return
	var first_start := not session_started
	session_started = true
	_apply_mute()
	# Re-enabling sound is also a recovery gesture if a background loop stopped.
	# Leave already-playing loops alone so this never resets their phase.
	for key: String in ["wind", "generator", "static"]:
		var player: AudioStreamPlayer = players[key]
		if not player.playing:
			player.play()
	if first_start:
		(players.teleprinter as AudioStreamPlayer).play()


func click() -> void:
	if not session_started or Time.get_ticks_msec() - _last_click_ms < 35:
		return
	_last_click_ms = Time.get_ticks_msec()
	var player: AudioStreamPlayer = players.click
	player.pitch_scale = _random.randf_range(0.96, 1.04)
	player.play()


func paper() -> void:
	if not session_started or Time.get_ticks_msec() - _last_paper_ms < 160:
		return
	_last_paper_ms = Time.get_ticks_msec()
	(players.paper as AudioStreamPlayer).play()


func set_muted(value: bool, persist: bool = true) -> void:
	_muted = value
	_apply_mute()
	# Capture/test silence must survive an interrupted process without changing
	# the player's saved preference. Only an explicit UI toggle is persistent.
	if not persist:
		return
	var config := ConfigFile.new()
	config.set_value("mix", "muted", _muted)
	config.save(CONFIG_PATH)


func is_muted() -> bool:
	return _muted


func shutdown() -> void:
	# Audio playback is mixed on another thread. Let its queued references drain
	# before headless tests terminate the tree immediately after a click or impact.
	_release_players()
	await get_tree().create_timer(maxf(AudioServer.get_time_to_next_mix() + 0.05, 0.08)).timeout


func _exit_tree() -> void:
	_release_players()


func _release_players() -> void:
	session_started = false
	_flight_active = false
	for child in get_children():
		if child is AudioStreamPlayer:
			child.stop()
			child.stream = null
		elif child is AudioStreamPlayer3D:
			child.stop()
			child.stream = null
	players.clear()
	streams.clear()
	_impact_players.clear()


func _process(delta: float) -> void:
	if not session_started:
		return
	var duck := 0.25 if Game.paused else 1.0
	(players.wind as AudioStreamPlayer).volume_db = -24.0 + linear_to_db(duck)
	var generator_target := 1.0 if Game.radio.generator_on and Game.running else 0.0
	_generator_gain = move_toward(_generator_gain, generator_target, delta * 0.55)
	var generator_player: AudioStreamPlayer = players.generator
	generator_player.volume_db = -25.0 + linear_to_db(maxf(_generator_gain * duck, 0.0001))
	generator_player.pitch_scale = 0.85 + 0.15 * Game.radio.warm
	var talking := Game.radio.phase in [Radio.Phase.SENDING, Radio.Phase.READBACK]
	var squelch: bool = Game.radio.sets[Game.radio.active_set].squelch
	var receiving := Game.radio.is_ready() and (talking or not squelch)
	var static_gain := (1.0 - Game.radio.signal_strength() * 0.65) * Game.radio.volume if receiving else 0.0
	(players.static as AudioStreamPlayer).volume_db = -32.0 + linear_to_db(maxf(static_gain * duck, 0.0001))
	for key: String in ["aircraft", "whistle"]:
		(players[key] as AudioStreamPlayer3D).stream_paused = Game.paused
	for impact_player in _impact_players:
		impact_player.stream_paused = Game.paused
	if Game.paused:
		return
	_tick_flight(delta)
	_tick_bomb_whistle()


func _tick_flight(delta: float) -> void:
	if not _flight_active:
		return
	_flight_elapsed += delta
	var plane: AudioStreamPlayer3D = players.aircraft
	plane.position = _flight_start + _flight_direction * 150.0 * _flight_elapsed
	var approach := smoothstep(0.0, 2.0, _flight_elapsed)
	var depart := 1.0 - smoothstep(_flight_duration + 1.0, _flight_duration + 9.0, _flight_elapsed)
	plane.volume_db = -10.0 + linear_to_db(maxf(approach * depart, 0.0001))
	plane.pitch_scale = lerpf(1.12, 0.87, smoothstep(_flight_duration - 2.0, _flight_duration + 3.0, _flight_elapsed))
	if _flight_elapsed > _flight_duration + 9.0:
		plane.stop()
		_flight_active = false


func _tick_bomb_whistle() -> void:
	var radio: Radio = Game.radio
	if radio.phase not in [Radio.Phase.RUN_IN, Radio.Phase.INBOUND]:
		(players.whistle as AudioStreamPlayer3D).stop()
	if _whistle_started or radio.phase != Radio.Phase.RUN_IN or not radio.cleared:
		return
	var aircraft: Dictionary = Game.aircraft.get(radio.pending.get("flight", ""), {})
	if aircraft.get("weapon", "") not in ["bomb", "stick"] or radio.timer > 2.25:
		return
	_whistle_started = true
	var player: AudioStreamPlayer3D = players.whistle
	player.position = Game.world_of(_flight_aim, 75.0)
	player.play()


func _on_aircraft_run(aim: Vector2, heading: float, duration: float) -> void:
	if not session_started:
		return
	_flight_aim = aim
	_flight_direction = Game.world_of(Strike.dir_from_bearing(heading))
	_flight_start = Game.world_of(aim, 160.0) - _flight_direction * 150.0 * duration
	_flight_duration = maxf(duration, 0.01)
	_flight_elapsed = 0.0
	_flight_active = true
	_whistle_started = false
	var player: AudioStreamPlayer3D = players.aircraft
	player.position = _flight_start
	player.volume_db = -80.0
	player.play()


func _on_impacts(points: Array, _radius: float) -> void:
	if not session_started or points.is_empty():
		return
	(players.whistle as AudioStreamPlayer3D).stop()
	var count := mini(points.size(), 3)
	for i in count:
		var voice := _impact_players[_impact_voice % _impact_players.size()]
		_impact_voice += 1
		voice.position = Game.world_of(points[i], 2.0)
		voice.pitch_scale = _random.randf_range(0.91, 1.05)
		voice.volume_db = -10.0 - 3.0 * log(float(count)) / log(2.0)
		voice.play()


func _on_log_line(who: String, _message: String) -> void:
	if not session_started:
		return
	if who == "TELEPRINTER":
		(players.teleprinter as AudioStreamPlayer).play()
	elif who == "YOU" or who in ["ANVIL", "MAGPIE", "HORNET", "DROVER"]:
		(players.squelch as AudioStreamPlayer).play()
	if who not in ["TELEPRINTER", "NOTEPAD", "STRIKE CARD"] and Time.get_ticks_msec() - _last_printer_ms > 240:
		_last_printer_ms = Time.get_ticks_msec()
		(players.printer as AudioStreamPlayer).play()


func _on_mission_started(_index: int) -> void:
	_flight_active = false
	_whistle_started = false
	_generator_gain = 0.0
	if players.is_empty():
		return
	(players.aircraft as AudioStreamPlayer3D).stop()
	(players.whistle as AudioStreamPlayer3D).stop()
	for voice in _impact_players:
		voice.stop()


func _on_mission_ended(_result: Dictionary) -> void:
	_flight_active = false
	if players.is_empty():
		return
	(players.aircraft as AudioStreamPlayer3D).stop()
	(players.whistle as AudioStreamPlayer3D).stop()


func _ensure_bus(bus_name: String) -> void:
	if AudioServer.get_bus_index(bus_name) >= 0:
		return
	# Godot 4.7.2's web Sample backend misorders runtime add_bus(-1) appends,
	# disconnecting Master. Growing the bus count uses the correct append path.
	# https://github.com/godotengine/godot/issues/119026
	AudioServer.bus_count += 1
	var index := AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, bus_name)
	AudioServer.set_bus_send(index, "Master")


func _apply_mute() -> void:
	AudioServer.set_bus_mute(AudioServer.get_bus_index(AMBIENCE_BUS), _muted)
	AudioServer.set_bus_mute(AudioServer.get_bus_index(EFFECTS_BUS), _muted)


func _loop_stream(source: AudioStreamWAV) -> AudioStreamWAV:
	var stream := source.duplicate() as AudioStreamWAV
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = int(round(stream.get_length() * stream.mix_rate))
	return stream


func _make_player(key: String, bus_name: String, volume: float, loop: bool = false) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = key.to_pascal_case()
	player.bus = bus_name
	player.stream = _loop_stream(streams[key]) if loop else streams[key]
	player.volume_db = volume
	add_child(player)
	players[key] = player
	return player


func _make_spatial(key: String, volume: float, hearing_distance: float, loop: bool = false) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.name = key.to_pascal_case()
	player.bus = EFFECTS_BUS
	player.stream = _loop_stream(streams[key]) if loop else streams[key]
	player.volume_db = volume
	player.unit_size = hearing_distance
	player.max_distance = 9000.0
	player.attenuation_filter_cutoff_hz = 7000.0
	add_child(player)
	players[key] = player
	return player
