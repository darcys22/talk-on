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
const STATIC_DB := -29.0
const SQUELCH_DB := -22.0

## Source clips and named room/UI channels. Spatial voices belong to their pools.
var streams: Dictionary = {}
var players: Dictionary = {}
var session_started := false

var _muted := false
var _generator_gain := 0.0
var _one_shot_deadlines: Dictionary = {}
var _last_click_ms := -1000
var _last_paper_ms := -1000
var _last_printer_ms := -1000
var _impact_voice := 0
var _speech_receivers: Dictionary = {}
var _radio_cue_slots: Array[String] = []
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
	_make_player("squelch", EFFECTS_BUS, SQUELCH_DB)
	_add_flight_voice()
	for i in 4:
		var voice := _make_spatial("impact", IMPACT_DB, 4000.0)
		voice.name = "Impact%d" % i
		_impact_players.append(voice)
	_random.seed = 909
	var config := ConfigFile.new()
	if config.load(CONFIG_PATH) == OK:
		_muted = bool(config.get_value("mix", "muted", false))
	_apply_mute()
	Game.aircraft_run_started.connect(_on_aircraft_run_started)
	Game.aircraft_run_cancelled.connect(_on_aircraft_run_cancelled)
	Game.impacts.connect(_on_impacts)
	Game.log_line.connect(_on_log_line)
	Game.mission_started.connect(_on_mission_started)
	Game.orders_changed.connect(_on_orders_changed)
	Game.session_stopped.connect(_stop_transients)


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
	for call_id: String in _flights.keys():
		if now >= int(_flights[call_id].deadline):
			_on_aircraft_run_cancelled(call_id)


func _stop_transients() -> void:
	_speech_receivers.clear()
	_radio_cue_slots.clear()
	for call_id: String in _flights.keys(): _on_aircraft_run_cancelled(call_id)
	for player: Node in _one_shot_deadlines:
		player.call("stop")
	_one_shot_deadlines.clear()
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
	# stop() retires mixer references asynchronously. A SceneTreeTimer can
	# consume the long frame that created it (for example a synchronous test),
	# so wait for actual mixer ownership to drain rather than game-time sleep.
	var retiring: Array[AudioStreamPlayback] = []
	for child in get_children():
		if (child is AudioStreamPlayer or child is AudioStreamPlayer3D) and child.playing:
			retiring.append(child.get_stream_playback())
	_release_players(true)
	var deadline := Time.get_ticks_msec() + 1000
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		var drained := true
		for playback in retiring:
			# The array and this loop each hold one reference. Anything else
			# belongs to the player queued for deletion or the audio mixer.
			if playback.get_reference_count() > 2:
				drained = false
				break
		if drained: break
	retiring.clear()


func _exit_tree() -> void:
	_release_players()


func _release_players(free_players: bool = false) -> void:
	session_started = false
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
	var duck := 0.25 if Game.paused else (0.55 if not _speech_receivers.is_empty() else 1.0)
	(players.wind as AudioStreamPlayer).volume_db = -24.0 + linear_to_db(duck)
	var generator_target := 1.0 if Game.radio.generator_on and Game.running else 0.0
	_generator_gain = move_toward(_generator_gain, generator_target, delta * 0.55)
	var generator_player: AudioStreamPlayer = players.generator
	generator_player.volume_db = -25.0 + linear_to_db(maxf(_generator_gain * duck, 0.0001))
	generator_player.pitch_scale = 0.85 + 0.15 * Game.radio.warm
	var static_gain := 0.0
	for slot: String in ["A", "B"]:
		var receiver: Dictionary = Game.radio.receivers[slot]
		if not Game.radio.is_ready(slot) or Game.radio.transmitting_slot() == slot: continue
		# A tuned frequency is not a continuously transmitting carrier. Open
		# squelch admits idle hiss; an actual carrier quietens the noise bed.
		var noise := 1.0 if not bool(receiver.squelch) else 0.0
		if bool(receiver.rx): noise = 1.0 - Game.radio.signal_strength(slot) * 0.80
		static_gain = maxf(static_gain, noise * float(receiver.volume))
	(players.static as AudioStreamPlayer).volume_db = STATIC_DB + linear_to_db(maxf(static_gain * duck, 0.00001))
	(players.squelch as AudioStreamPlayer).volume_db = SQUELCH_DB + linear_to_db(maxf(_radio_cue_volume(), 0.00001))
	if Game.paused:
		# Cancel finite effects instead of pausing a looping WebAudio sample,
		# which can restart its source when resumed in Godot4.7.2.
		_stop_transients()
		return
	_tick_flights(delta)


func active_flights() -> Dictionary:
	return _flights


func _add_flight_voice() -> void:
	var index := _flight_players.size()
	var plane := _make_spatial("aircraft", AIRCRAFT_DB, 4000.0, true)
	plane.name = "AircraftFlight%d" % index
	_flight_players.append(plane)
	var whistle := _make_spatial("whistle", WHISTLE_DB, 2600.0)
	whistle.name = "WhistleFlight%d" % index
	_whistle_players.append(whistle)


func _on_aircraft_run_started(call_id: String, flight: String, aim: Vector2, heading: float, duration: float) -> void:
	if not session_started: return
	_on_aircraft_run_cancelled(call_id)
	# Repeated practice sorties reuse the same finite pool. Identical events
	# replace their voice; selecting another preset never creates a new plane.
	var used: Array[int] = []
	for entry: Dictionary in _flights.values(): used.append(int(entry.voice))
	var index := 0
	while index in used: index += 1
	if index >= MAX_FLIGHT_VOICES: return
	if index >= _flight_players.size():
		_add_flight_voice()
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


func _tick_flights(delta: float) -> void:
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
	if who not in ["NOTEPAD", "STRIKE CARD"] and Time.get_ticks_msec() - _last_printer_ms > 240:
		_last_printer_ms = Time.get_ticks_msec()
		_play_one_shot(players.printer)


func _on_mission_started(_assignment: Dictionary) -> void:
	_stop_transients()
	_speech_receivers.clear()
	_generator_gain = 0.0
	_on_orders_changed()


func _on_orders_changed() -> void:
	if session_started: _play_one_shot(players.teleprinter)


func set_radio_speaking(slot: String, speaking: bool) -> void:
	if speaking: _speech_receivers[slot] = true
	else:
		_speech_receivers.erase(slot)
		_radio_cue_slots.erase(slot)
		var volume := _radio_cue_volume()
		if volume <= .01:
			(players.squelch as AudioStreamPlayer).stop()
			_one_shot_deadlines.erase(players.squelch)
		else:
			(players.squelch as AudioStreamPlayer).volume_db = SQUELCH_DB + linear_to_db(volume)


## One cue per audible transmission, after synthesis and at receiver volume.
func radio_voice_started(slots: Array) -> void:
	_radio_cue_slots.clear()
	for value in slots:
		var slot := str(value)
		if slot in ["A", "B"] and slot not in _radio_cue_slots: _radio_cue_slots.append(slot)
	var volume := _radio_cue_volume()
	if not session_started or _muted or volume <= .01: return
	(players.squelch as AudioStreamPlayer).volume_db = SQUELCH_DB + linear_to_db(volume)
	_play_one_shot(players.squelch)


func _radio_cue_volume() -> float:
	if Game.paused: return 0.0
	var volume := 0.0
	for slot in _radio_cue_slots:
		if Game.radio.is_ready(slot) and Game.radio.transmitting_slot() != slot:
			volume = maxf(volume, float(Game.radio.receivers[slot].volume))
	return volume * 0.8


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
	return player
