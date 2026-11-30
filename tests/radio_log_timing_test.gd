extends Node
## Real radio packets print after audible playback, with explicit failure fallback.

var _failures: PackedStringArray = []
var _messages: Array[Dictionary] = []


func _ready() -> void:
	Game.radio_traffic.connect(func(message: Dictionary) -> void: _messages.append(message.duplicate(true)))
	await _test_voice_first()
	await _test_failure_fallback()
	await _test_audibility()
	await _test_retune_and_aliases()
	await _test_call_and_session_lifecycle()
	await Sound.shutdown()
	if _failures.is_empty():
		print("RADIO LOG TIMING TEST PASSED")
		get_tree().quit(0)
	else:
		for failure: String in _failures: printerr("FAILED: " + failure)
		get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition: _failures.append(message)


func _start(alias: bool = false) -> void:
	TestSession.start()
	Game.paused = true
	TestSession.program_air(Game.radio, "A", 0, "R1")
	TestSession.program_air(Game.radio, "B", 0 if alias else 1, "R2")
	Game.radio.select_tx("A")
	_messages.clear()


func _status() -> Dictionary:
	var before := Game.radio_log.size()
	_check(bool(TestSession.instruct(Game.radio, "status").accepted), "a real released PTT status request is accepted")
	_check(Game.radio_log.size() == before + 1 and str(Game.radio_log.back().who) == "YOU", "the final operator transcript prints immediately while the pilot waits")
	for message: Dictionary in _messages:
		if str(message.kind) == "pilot": return message.duplicate(true)
	_check(false, "status produces an identified canonical pilot packet for speech")
	return {}


func _rows(id: String) -> Array:
	return Game.radio_log.filter(func(row: Dictionary) -> bool: return str((row.get("traffic", {}) as Dictionary).get("id", "")) == id)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _test_voice_first() -> void:
	_start()
	var packet := _status()
	var id := str(packet.id)
	await _wait(0.12)
	_check(_rows(id).is_empty(), "synthesis preparation never prints the pilot's text")
	Game.radio_speech_started(id)
	await _wait(0.15)
	_check(_rows(id).is_empty(), "audible playback has a positive gap before paper ink")
	Game.radio_speech_started(id)
	await _wait(0.32)
	var printed := _rows(id)
	_check(printed.size() == 1, "ink follows the first audible start even if an alias repeats the callback")
	if not printed.is_empty():
		_check(printed[0].traffic == packet and str(printed[0].text) == str(packet.text), "deferred ink retains the exact canonical text and traffic identity")
		Game.note_radio_log_line(str(printed[0].who) + ": " + str(printed[0].text), int(printed[0].id), 0)
		var note: Dictionary = Game.recorded_entries.back().duplicate(true)
		Game.radio_speech_failed(id)
		_check(_rows(id).size() == 1 and Game.recorded_entries.back() == note, "a later failure neither duplicates ink nor rewrites a copied reference")
	_check(Game.paused, "the print delay completes on wall time while the scenario clock is paused")


func _test_failure_fallback() -> void:
	_start()
	var packet := _status()
	var id := str(packet.id)
	Game.radio_speech_failed(id)
	_check(_rows(id).size() == 1, "an actual speech failure prints the still-receivable canonical reply immediately")
	Game.radio_speech_failed(id)
	Game.radio_speech_started(id)
	await _wait(0.45)
	_check(_rows(id).size() == 1, "duplicate receiver failures and late audio cannot duplicate fallback ink")


func _test_audibility() -> void:
	_start()
	var packet := _status()
	var id := str(packet.id)
	Game.radio.set_volume(0.0, "A")
	Game.radio_speech_started(id)
	await _wait(0.45)
	_check(_rows(id).is_empty(), "a zero-gain playback event is not evidence of hearing a reply")
	Game.radio.set_volume(0.75, "A")
	Game.radio_speech_started(id)
	await _wait(0.45)
	_check(_rows(id).size() == 1, "the first later audible start can schedule a physically retained message")
	_start()
	packet = _status()
	id = str(packet.id)
	Game.radio_speech_started(id)
	Game.radio.set_volume(0.0, "A")
	await _wait(0.45)
	Game.radio.set_volume(0.75, "A")
	Game.radio_speech_failed(id)
	_check(_rows(id).is_empty(), "muting before the print deadline cannot leave ghost ink for later unmuting")


func _test_retune_and_aliases() -> void:
	_start()
	var packet := _status()
	var id := str(packet.id)
	Game.radio_speech_started(id)
	var frequency := float(Game.radio.presets.R1.frequency)
	Game.radio.set_frequency(frequency + 1.0, "R1")
	Game.radio.set_frequency(frequency, "R1")
	Game.radio_speech_started(id)
	Game.radio_speech_failed(id)
	await _wait(0.45)
	_check(_rows(id).is_empty(), "retuning away permanently invalidates queued ink even if the operator retunes back")
	_start(true)
	packet = _status()
	id = str(packet.id)
	Game.radio_speech_started(id)
	Game.radio.set_frequency(float(Game.radio.presets.R1.frequency) + 1.0, "R1")
	await _wait(0.45)
	_check(_rows(id).size() == 1, "an independently tuned alias keeps one shared reply audible when the other receiver retunes")
	Game.radio_speech_started(id)
	Game.radio_speech_failed(id)
	_check(_rows(id).size() == 1, "two receiver callbacks never create two copies of one pilot")


func _test_call_and_session_lifecycle() -> void:
	_start()
	var packet := _status()
	var id := str(packet.id)
	Game.radio_speech_started(id)
	Game.radio_speech_cancelled(id)
	Game.radio_speech_failed(id)
	await _wait(0.45)
	_check(_rows(id).is_empty(), "explicit cancellation removes even an already scheduled line")
	_start()
	_check(bool(TestSession.instruct(Game.radio, "order", "251-152", 90).accepted), "the fixture creates a real aircraft conversation")
	Game.radio.tick(Radio.SEND_TIME + 0.1)
	packet = _messages.back().duplicate(true)
	id = str(packet.id)
	Game.radio_speech_started(id)
	_check(bool(TestSession.instruct(Game.radio, "confirm").accepted), "a real readback confirmation advances the aircraft phase")
	await _wait(0.45)
	Game.radio_speech_failed(id)
	_check(_rows(id).is_empty(), "a superseded readback cannot print after its conversation phase changes")
	_start()
	packet = _status()
	id = str(packet.id)
	Game.radio_speech_started(id)
	Game.radio.cancel_all()
	Game.radio_speech_failed(id)
	await _wait(0.45)
	_check(_rows(id).is_empty(), "cancelled radio generations suppress late text")
	_start()
	packet = _status()
	id = str(packet.id)
	Game.radio_speech_started(id)
	_start()
	Game.radio_speech_failed(id)
	Game.radio_speech_started(id)
	await _wait(0.45)
	_check(_rows(id).is_empty(), "replacement assignments cannot receive ink from an earlier session")
