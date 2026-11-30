class_name VoiceRecognition
extends Node
## One bounded OpenAI PTT recording. Audio is uploaded on release, never saved.

signal completed(result: Dictionary)

var _transport: VoiceHttp
var _model := ""
var _key := ""
var _audio := PackedByteArray()
var _released := false
var _done := false
var _started := 0
var _audio_seconds := 0.0


func start(key: String, model: String, transport: VoiceHttp) -> void:
	if _done or _transport != null: return
	_model = model
	_key = key
	_transport = transport
	_started = Time.get_ticks_msec()


func push_pcm(pcm: PackedByteArray) -> void:
	if _done or _released: return
	if pcm.size() % 2 != 0: return _failed("Microphone audio was not valid 16-bit PCM. Check the selected microphone.")
	if _audio.size() + pcm.size() > int(VoiceAudio.MAX_SECONDS * VoiceAudio.SAMPLE_RATE * 2):
		return _failed("Transmission exceeded 30 seconds. Use shorter radio turns.")
	_audio.append_array(pcm)


func finish() -> void:
	if _done or _released: return
	_released = true
	if _transport == null: return _failed("The microphone recording was not initialized.")
	if _audio.is_empty(): return _failed("No speech was recorded. Hold transmit while speaking, then release.")
	_audio_seconds = float(_audio.size()) / (VoiceAudio.SAMPLE_RATE * 2)
	var boundary := "talk-on-" + Crypto.new().generate_random_bytes(16).hex_encode()
	var body := PackedByteArray()
	var fields := {"model": _model, "response_format": "json"}
	for field: String in fields:
		body.append_array(("--%s\r\nContent-Disposition: form-data; name=\"%s\"\r\n\r\n%s\r\n" % [boundary, field, fields[field]]).to_utf8_buffer())
	body.append_array(("--%s\r\nContent-Disposition: form-data; name=\"file\"; filename=\"radio.wav\"\r\nContent-Type: audio/wav\r\n\r\n" % boundary).to_utf8_buffer())
	body.append_array(VoiceAudio.wav_bytes(_audio))
	body.append_array(("\r\n--%s--\r\n" % boundary).to_utf8_buffer())
	var headers := PackedStringArray(["Authorization: Bearer " + _key, "Content-Type: multipart/form-data; boundary=" + boundary])
	_key = ""
	_audio.clear()
	var result: Dictionary = await _transport.send("https://api.openai.com/v1/audio/transcriptions", headers, body)
	if _done: return
	if not bool(result.ok): return _failed(str(result.error))
	var transcript: Variant = result.json.get("text")
	if not transcript is String: return _failed("Speech recognition returned no final transcript. Please say again.")
	if transcript.strip_edges().is_empty(): return _failed("No speech was recognized. Hold transmit while speaking, then release.")
	_finish({"ok": true, "transcript": transcript.strip_edges(), "elapsed_ms": Time.get_ticks_msec() - _started, "audio_seconds": _audio_seconds})


func cancel() -> void:
	_finish({"ok": false, "cancelled": true, "error": "Transmission cancelled."})


func _failed(message: String) -> void:
	_finish({"ok": false, "error": message})


func _finish(result: Dictionary) -> void:
	if _done: return
	_done = true
	_key = ""
	_audio.clear()
	completed.emit(result)
