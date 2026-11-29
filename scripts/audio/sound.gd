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
const AIRCRAFT_DB := -20.0
const IMPACT_DB := -20.0
const WHISTLE_DB := -32.0
const FLIGHT_TAIL := 4.0
const MAX_FLIGHT_VOICES := 4

## Public handles for audio smoke checks and future mix settings.
var streams: Dictionary = {}
var players: Dictionary = {}
var session_started := false

var _muted := false
var _generator_gain := 0.0
var _flight_active := false
var _flight_elapsed := 0.0
var _flight_duration := 0.0
var _flight_deadline_ms := 0
var _one_shot_deadlines: Dictionary = {}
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
var _flights: Dictionary = {}
var _flight_players: Array[AudioStreamPlayer3D] = []
var _whistle_players: Array[AudioStreamPlayer3D] = []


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
	_flight_players.append(_make_spatial("aircraft", AIRCRAFT_DB, 4000.0, true))
	_whistle_players.append(_make_spatial("whistle", WHISTLE_DB, 2600.0))
	for i in 4:
		var voice := _make_spatial("impact", IMPACT_DB, 4000.0)
		voice.name = "Impact%d" % i
		_impact_players.append(voice)
	_random.seed = 909
	var config := ConfigFile.new()
	if config.load(CONFIG_PATH) == OK:
		_muted = bool(config.get_value("mix", "muted", false))
	_apply_mute()
	Game.aircraft_run.connect(_on_aircraft_run)
	Game.aircraft_run_started.connect(_on_aircraft_run_started)
	Game.aircraft_run_cancelled.connect(_on_aircraft_run_cancelled)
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
		_play_one_shot(players.teleprinter)


func click() -> void:
	if not session_started or Time.get_ticks_msec() - _last_click_ms < 35:
		return
	_last_click_ms = Time.get_ticks_msec()
	var player: AudioStreamPlayer = players.click
	player.pitch_scale = _random.randf_range(0.96, 1.04)
	_play_one_shot(player)


func paper() -> void:
	if not session_started or Time.get_ticks_msec() - _last_paper_ms < 160:
		return
	_last_paper_ms = Time.get_ticks_msec()
	_play_one_shot(players.paper)


func _play_one_shot(player: Node) -> void:
	player.call("stop")
	var stream: AudioStream = player.get("stream")
	var duration := stream.get_length() / maxf(float(player.get("pitch_scale")), 0.01)
	_one_shot_deadlines[player] = Time.get_ticks_msec() + ceili((duration + 0.10) * 1000)
	player.call("play")


func _expire_one_shots() -> void:
	var now := Time.get_ticks_msec()
	for player: Node in _one_shot_deadlines.keys():
		if now >= int(_one_shot_deadlines[player]):
			# Do not trust web Sample's playing/finished state to enforce the end.
			player.call("stop")
			_one_shot_deadlines.erase(player)
	if _flight_active and now >= _flight_deadline_ms:
		(players.aircraft as AudioStreamPlayer3D).stop()
		_flight_active = false
	for call_id: String in _flights.keys():
		if now >= int(_flights[call_id].deadline):
			_on_aircraft_run_cancelled(call_id)


func _stop_transients() -> void:
	_flight_active = false
	_whistle_started = true
	_flight_deadline_ms = 0
	for call_id: String in _flights.keys(): _on_aircraft_run_cancelled(call_id)
	for player: Node in _one_shot_deadlines:
		player.call("stop")
	_one_shot_deadlines.clear()
	if not players.is_empty():
		(players.aircraft as AudioStreamPlayer3D).stop()
		(players.whistle as AudioStreamPlayer3D).stop()
		for voice in _impact_players:
			voice.stop()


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
	_release_players(true)
	await get_tree().create_timer(maxf(AudioServer.get_time_to_next_mix() + 0.05, 0.08)).timeout


func _exit_tree() -> void:
	_release_players()


func _release_players(free_players: bool = false) -> void:
	session_started = false
	_flight_active = false
	for child in get_children():
		if child is AudioStreamPlayer:
			child.stop()
			child.stream = null
		elif child is AudioStreamPlayer3D:
			child.stop()
			child.stream = null
		if free_players and (child is AudioStreamPlayer or child is AudioStreamPlayer3D):
			child.queue_free()
	players.clear()
	streams.clear()
	_impact_players.clear()
	_flights.clear()
	_flight_players.clear()
	_whistle_players.clear()
	_one_shot_deadlines.clear()


func _process(delta: float) -> void:
	if not session_started:
		return
	_expire_one_shots()
	var duck := 0.25 if Game.paused else 1.0
	(players.wind as AudioStreamPlayer).volume_db = -24.0 + linear_to_db(duck)
	var generator_target := 1.0 if Game.radio.generator_on and Game.running else 0.0
	_generator_gain = move_toward(_generator_gain, generator_target, delta * 0.55)
	var generator_player: AudioStreamPlayer = players.generator
	generator_player.volume_db = -25.0 + linear_to_db(maxf(_generator_gain * duck, 0.0001))
	generator_player.pitch_scale = 0.85 + 0.15 * Game.radio.warm
	var current_call := Game.radio.current_conversation()
	var talking := int(current_call.get("phase", Radio.Phase.IDLE)) in [Radio.Phase.SENDING, Radio.Phase.READBACK]
	var squelch: bool = Game.radio.sets[Game.radio.active_radio].squelch
	var receiving := Game.radio.is_ready() and (talking or not squelch)
	var static_gain := (1.0 - Game.radio.signal_strength() * 0.65) * Game.radio.volume if receiving else 0.0
	(players.static as AudioStreamPlayer).volume_db = -32.0 + linear_to_db(maxf(static_gain * duck, 0.0001))
	if Game.paused:
		# Cancel finite effects instead of pausing a looping WebAudio sample,
		# which can restart its source when resumed in Godot4.7.2.
		_stop_transients()
		return
	_tick_flight(delta)
	_tick_bomb_whistle()
	_tick_concurrent_flights(delta)


func _tick_flight(delta: float) -> void:
	if not _flight_active:
		return
	_flight_elapsed += delta
	var plane: AudioStreamPlayer3D = players.aircraft
	plane.position = _flight_start + _flight_direction * 150.0 * _flight_elapsed
	var approach := smoothstep(0.0, 3.0, _flight_elapsed)
	var depart := 1.0 - smoothstep(_flight_duration, _flight_duration + FLIGHT_TAIL, _flight_elapsed)
	plane.volume_db = AIRCRAFT_DB + linear_to_db(maxf(approach * depart, 0.0001))
	plane.pitch_scale = lerpf(1.02, 0.98, smoothstep(_flight_duration - 2.0, _flight_duration + 4.0, _flight_elapsed))
	if _flight_elapsed > _flight_duration + FLIGHT_TAIL:
		plane.stop()
		_flight_active = false


func _tick_bomb_whistle() -> void:
	# The old three-argument signal is retained for isolated playback fixtures.
	# Production calls have individual voices, handled below.
	if not _flight_active or not _flights.is_empty(): return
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
	player.volume_db = WHISTLE_DB
	_play_one_shot(player)


func _on_aircraft_run(aim: Vector2, heading: float, duration: float) -> void:
	if not session_started:
		return
	if not _flights.is_empty(): return
	_flight_aim = aim
	_flight_direction = Game.world_of(Strike.dir_from_bearing(heading))
	_flight_start = Game.world_of(aim, 160.0) - _flight_direction * 150.0 * duration
	_flight_duration = maxf(duration, 0.01)
	_flight_deadline_ms = Time.get_ticks_msec() + ceili((_flight_duration + FLIGHT_TAIL) * 1000)
	_flight_elapsed = 0.0
	_flight_active = true
	_whistle_started = false
	var player: AudioStreamPlayer3D = players.aircraft
	player.position = _flight_start
	player.volume_db = -80.0
	player.play()


func active_flights() -> Dictionary:
	return _flights


func _on_aircraft_run_started(call_id: String, flight: String, aim: Vector2, heading: float, duration: float) -> void:
	if not session_started: return
	_on_aircraft_run_cancelled(call_id)
	# Repeated practice sorties reuse the same finite pool. Identical events
	# replace their voice; selecting another preset never creates a new plane.
	var used: Array[int] = []
	for entry: Dictionary in _flights.values(): used.append(int(entry.voice))
	var index := 0
	while index in used or (index == 0 and _flight_active): index += 1
	if index >= MAX_FLIGHT_VOICES: return
	if index >= _flight_players.size():
		var primary_plane: AudioStreamPlayer3D = players.aircraft
		var primary_whistle: AudioStreamPlayer3D = players.whistle
		var extra := _make_spatial("aircraft", AIRCRAFT_DB, 4000.0, true)
		extra.name = "AircraftFlight%d" % index
		_flight_players.append(extra)
		extra = _make_spatial("whistle", WHISTLE_DB, 2600.0)
		extra.name = "WhistleFlight%d" % index
		_whistle_players.append(extra)
		players.aircraft = primary_plane
		players.whistle = primary_whistle
	var direction := Game.world_of(Strike.dir_from_bearing(heading))
	var flight_duration := maxf(duration, 0.01)
	var group_db := AIRCRAFT_DB - linear_to_db(float(_flights.size() + 1))
	for entry: Dictionary in _flights.values():
		entry.budget_db = minf(float(entry.budget_db), group_db)
	var entry := {"flight": flight, "voice": index, "aim": aim, "direction": direction,
		"start": Game.world_of(aim, 160.0) - direction * 150.0 * flight_duration,
		"duration": flight_duration, "elapsed": 0.0, "whistle_started": false,
		"budget_db": group_db,
		"deadline": Time.get_ticks_msec() + ceili((flight_duration + FLIGHT_TAIL) * 1000)}
	_flights[call_id] = entry
	var player := _flight_players[index]
	player.stop()
	player.position = entry.start
	player.volume_db = -80.0
	player.play()


func _tick_concurrent_flights(delta: float) -> void:
	for call_id: String in _flights.keys():
		var entry: Dictionary = _flights[call_id]
		entry.elapsed += delta
		var elapsed := float(entry.elapsed)
		var duration := float(entry.duration)
		var player := _flight_players[int(entry.voice)]
		player.position = (entry.start as Vector3) + (entry.direction as Vector3) * 150.0 * elapsed
		var envelope := smoothstep(0.0, 3.0, elapsed) * (1.0 - smoothstep(duration, duration + FLIGHT_TAIL, elapsed))
		player.volume_db = float(entry.budget_db) + linear_to_db(maxf(envelope, 0.0001))
		player.pitch_scale = lerpf(1.02, 0.98, smoothstep(duration - 2.0, duration + 4.0, elapsed))
		var whistle := _whistle_players[int(entry.voice)]
		var call := Game.radio.conversation_for_flight(str(entry.flight))
		if str(call.get("id", "")) != call_id or int(call.get("phase", Radio.Phase.IDLE)) != Radio.Phase.RUN_IN:
			whistle.stop()
		elif not bool(entry.whistle_started) and bool(call.cleared) and float(call.timer) <= 2.25:
			var aircraft: Dictionary = Game.aircraft.get(entry.flight, {})
			if aircraft.get("weapon", "") in ["bomb", "stick"]:
				entry.whistle_started = true
				whistle.position = Game.world_of(entry.aim, 75.0)
				# All simultaneous whooshes share one quiet source budget.
				var budget := WHISTLE_DB - linear_to_db(float(maxi(_flights.size(), 1)))
				for other: AudioStreamPlayer3D in _whistle_players:
					if other.playing: other.volume_db = minf(other.volume_db, budget)
				whistle.volume_db = budget
				_play_one_shot(whistle)
		if elapsed > duration + FLIGHT_TAIL:
			_on_aircraft_run_cancelled(call_id)


func _on_aircraft_run_cancelled(call_id: String) -> void:
	if not _flights.has(call_id): return
	var index := int(_flights[call_id].voice)
	_flight_players[index].stop()
	_whistle_players[index].stop()
	_one_shot_deadlines.erase(_whistle_players[index])
	_flights.erase(call_id)


func _on_impacts(points: Array, _radius: float) -> void:
	if not session_started or points.is_empty():
		return
	if _flights.is_empty(): (players.whistle as AudioStreamPlayer3D).stop()
	var count := mini(points.size(), 3)
	var started: Array[AudioStreamPlayer3D] = []
	for i in count:
		var voice := _impact_players[_impact_voice % _impact_players.size()]
		_impact_voice += 1
		voice.position = Game.world_of(points[i], 2.0)
		voice.pitch_scale = _random.randf_range(0.97, 1.02)
		voice.volume_db = -80.0
		_play_one_shot(voice)
		started.append(voice)
	var active_count := 0
	for voice in _impact_players:
		if _one_shot_deadlines.has(voice):
			active_count += 1
	# Sample playback on web has no bus limiter. Give the entire impact group
	# one fixed amplitude budget, including tails from an earlier stick.
	var group_db := IMPACT_DB - linear_to_db(float(maxi(active_count, 1)))
	for voice in _impact_players:
		if voice in started:
			voice.volume_db = group_db
		elif _one_shot_deadlines.has(voice):
			# Never turn up a decaying tail when another voice finishes.
			voice.volume_db = minf(voice.volume_db, group_db)


func _on_log_line(who: String, _message: String) -> void:
	if not session_started:
		return
	if who == "TELEPRINTER":
		_play_one_shot(players.teleprinter)
	elif who == "YOU" or who in ["ANVIL", "MAGPIE", "HORNET", "DROVER"]:
		_play_one_shot(players.squelch)
	if who not in ["TELEPRINTER", "NOTEPAD", "STRIKE CARD"] and Time.get_ticks_msec() - _last_printer_ms > 240:
		_last_printer_ms = Time.get_ticks_msec()
		_play_one_shot(players.printer)


func _on_mission_started(_index: int) -> void:
	_stop_transients()
	_whistle_started = false
	_generator_gain = 0.0


func _on_mission_ended(_result: Dictionary) -> void:
	_stop_transients()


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


func _one_shot_stream(source: AudioStreamWAV) -> AudioStreamWAV:
	var stream := source.duplicate() as AudioStreamWAV
	stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return stream


func _make_player(key: String, bus_name: String, volume: float, loop: bool = false) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = key.to_pascal_case()
	player.bus = bus_name
	player.stream = _loop_stream(streams[key]) if loop else _one_shot_stream(streams[key])
	player.volume_db = volume
	add_child(player)
	players[key] = player
	return player


func _make_spatial(key: String, volume: float, audible_distance: float, loop: bool = false) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.name = key.to_pascal_case()
	player.bus = EFFECTS_BUS
	player.stream = _loop_stream(streams[key]) if loop else _one_shot_stream(streams[key])
	player.volume_db = volume
	# Inverse attenuation adds unit_size/distance gain BEFORE max_db clamps.
	# Large unit sizes previously turned a -10dB plane into a +3dB source.
	# Linear falloff retains stereo/distance and can only make it quieter.
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	player.max_db = volume
	player.max_distance = audible_distance
	player.panning_strength = 0.65
	player.attenuation_filter_cutoff_hz = 2800.0
	add_child(player)
	players[key] = player
	return player
