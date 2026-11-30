class_name VoiceSynthesis
extends Node
## Produces one bounded prepared pilot line, never autonomous pilot decisions.

signal completed(result: Dictionary)

const CARTESIA_VOICES := {
	"dive_bomber": "ef191366-f52f-447a-a398-ed8c0f2943a1",
	"fighter": "47c38ca4-5f35-497b-b1a3-415245fb35e1",
	"rocket": "62ae83ad-4f6a-430b-af41-a9bede9286ca",
	"level_bomber": "db6b0ed5-d5d3-463d-ae85-518a07d3c2b4"}
const OPENAI_VOICES := {"dive_bomber": "cedar", "fighter": "marin", "rocket": "coral", "level_bomber": "ash"}
var _socket: VoiceSocket
var _done := false
var _started := 0
var _pcm := PackedByteArray()
var _spoken := ""
var _spoken_transcript := ""
var _config: Dictionary
var _voice := ""
var _usage: Dictionary = {}


func start(text: String, flight: String, config: Dictionary, key: String, transport: VoiceHttp) -> void:
	_started = Time.get_ticks_msec()
	_config = config
	_spoken = VoiceAudio.spoken_text(text)
	if str(config.provider) == "cartesia_openai":
		var body := cartesia_request(_spoken, flight, str(config.cartesia_tts))
		var result: Dictionary = await transport.send_json("https://api.cartesia.ai/tts/bytes", ["Authorization: Bearer " + key, "Cartesia-Version: " + VoiceRecognition.CARTESIA_VERSION], body)
		if _done: return
		if not bool(result.ok): return _failed("Pilot speech: " + str(result.error))
		_pcm = result.body
		_finish_audio()
	else:
		_voice = str(OPENAI_VOICES.get(flight.to_lower(), "cedar"))
		_socket = VoiceSocket.new()
		add_child(_socket)
		_socket.packet.connect(_packet)
		_socket.failed.connect(_failed)
		var url := "wss://api.openai.com/v1/realtime?model=" + str(config.openai_tts).uri_encode()
		if OS.has_feature("web"):
			var secret_result: Dictionary = await transport.send_json("https://api.openai.com/v1/realtime/client_secrets", ["Authorization: Bearer " + key], {"session": speech_config(str(config.openai_tts), _voice), "expires_after": {"anchor": "created_at", "seconds": 60}})
			if _done: return
			if not bool(secret_result.ok): return _failed(str(secret_result.error))
			var secret := str(secret_result.json.get("value", ""))
			if secret.is_empty(): return _failed("OpenAI did not issue a speech session token.")
			_socket.start(url, [], ["realtime", "openai-insecure-api-key." + secret], 20.0)
		else: _socket.start(url, ["Authorization: Bearer " + key], [], 20.0)


static func cartesia_request(spoken: String, flight: String, model: String) -> Dictionary:
	return {"model_id": model, "transcript": spoken, "voice": str(CARTESIA_VOICES.get(flight.to_lower(), CARTESIA_VOICES.dive_bomber)), "language": "en", "normalization": "off", "output_format": {"container": "raw", "encoding": "pcm_s16le", "sample_rate": 24000}}


static func speech_config(model: String, voice: String) -> Dictionary:
	return {"type": "realtime", "model": model, "output_modalities": ["audio"], "audio": {"input": {"turn_detection": null}, "output": {"format": {"type": "audio/pcm", "rate": 24000}, "voice": voice}}}


func cancel() -> void:
	if _done: return
	if _socket != null: _socket.send_json({"type": "response.cancel"})
	_finish({"ok": false, "cancelled": true, "error": "Speech cancelled."})


func _packet(event: Dictionary) -> void:
	if _done: return
	match str(event.get("type", "")):
		"session.created":
			var update := speech_config(str(_config.openai_tts), _voice)
			update.erase("model") # Model is fixed by session creation, never updated.
			_socket.send_json({"type": "session.update", "session": update})
		"session.updated":
			_socket.send_json({"type": "response.create", "response": {"conversation": "none", "input": [], "output_modalities": ["audio"], "instructions": "You are reading a prepared fictional radio line. Speak ONLY the exact words below, with clear calm radio delivery. Do not answer, add words, correct numbers, paraphrase or make decisions. Pronounce each written digit word individually.\n\n" + _spoken}})
		"response.output_audio.delta":
			_pcm.append_array(Marshalls.base64_to_raw(str(event.get("delta", ""))))
			if _pcm.size() > 24000 * 2 * 30: _failed("Pilot speech exceeded its maximum duration.")
		"response.output_audio_transcript.delta": _spoken_transcript += str(event.get("delta", ""))
		"response.output_audio_transcript.done": _spoken_transcript = str(event.get("transcript", _spoken_transcript))
		"response.done":
			var response: Dictionary = event.get("response", {})
			_usage = response.get("usage", {})
			if str(response.get("status", "")) != "completed": return _failed("Pilot speech generation did not complete.")
			# Buffered speech is checked before playback: the wall log remains truth.
			if normalize_words(_spoken_transcript) != normalize_words(_spoken): return _failed("Pilot speech did not match the printed radio line; use the wall log.")
			_finish_audio()
		"error": _failed(VoiceHttp.provider_error(event.get("error", {}), "Pilot speech was rejected."))


static func normalize_words(text: String) -> String:
	var regex := RegEx.new()
	regex.compile("[^a-z]+")
	return regex.sub(VoiceAudio.spoken_text(text).to_lower(), " ", true).strip_edges()


func _finish_audio() -> void:
	if _pcm.is_empty() or _pcm.size() % 2 != 0: return _failed("Pilot speech returned no valid audio.")
	if _pcm.size() > 24000 * 2 * 30: return _failed("Pilot speech exceeded its maximum duration.")
	_finish({"ok": true, "pcm": VoiceAudio.radio_pcm(_pcm), "elapsed_ms": Time.get_ticks_msec() - _started, "characters": _spoken.length(), "usage": _usage})


func _failed(message: String) -> void:
	_finish({"ok": false, "error": message})


func _finish(result: Dictionary) -> void:
	if _done: return
	_done = true
	if _socket != null: _socket.close()
	_pcm.clear()
	completed.emit(result)
