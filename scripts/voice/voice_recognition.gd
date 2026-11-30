class_name VoiceRecognition
extends Node
## One PTT utterance; final transcript only. Audio is never written to disk.

signal completed(result: Dictionary)

const CARTESIA_VERSION := "2026-08-14"
var _transport: VoiceHttp
var _socket: VoiceSocket
var _provider := ""
var _model := ""
var _key := ""
var _queue: Array[PackedByteArray] = []
var _transcript := ""
var _released := false
var _ready := false
var _sent_end := false
var _done := false
var _started := 0
var _total_bytes := 0


func start(provider: String, key: String, model: String, transport: VoiceHttp) -> void:
	if _done or not _provider.is_empty(): return
	_provider = provider
	_model = model
	_transport = transport
	_started = Time.get_ticks_msec()
	if provider == "openai":
		# PTT is a bounded recording. Upload it once on release rather than
		# creating an ephemeral Realtime session for every radio turn.
		_key = key
		if _released: _upload_openai()
		return
	_socket = VoiceSocket.new()
	add_child(_socket)
	_socket.packet.connect(_packet)
	_socket.failed.connect(_failed)
	var token_result: Dictionary = await transport.send_json("https://api.cartesia.ai/access-token", ["Authorization: Bearer " + key, "Cartesia-Version: " + CARTESIA_VERSION], {"grants": {"stt": true, "tts": false}, "expires_in": 60})
	if _done: return
	if not bool(token_result.ok): return _failed(str(token_result.error))
	var token := str(token_result.json.get("token", ""))
	if token.is_empty(): return _failed("Cartesia did not issue a speech token. Check key permissions.")
	_socket.opened.connect(_cartesia_opened)
	_socket.start("wss://api.cartesia.ai/stt/websocket?access_token=" + token.uri_encode() + "&cartesia_version=" + CARTESIA_VERSION + "&model=" + model.uri_encode() + "&encoding=pcm_s16le&sample_rate=24000")


func push_pcm(pcm: PackedByteArray) -> void:
	if _done or _released: return
	if pcm.size() % 2 != 0: return _failed("Microphone audio was not valid 16-bit PCM. Check the selected microphone.")
	_total_bytes += pcm.size()
	if _total_bytes > int(VoiceAudio.MAX_SECONDS * VoiceAudio.SAMPLE_RATE * 2): return _failed("Transmission exceeded 30 seconds. Use shorter radio turns.")
	_queue.append(pcm)
	_flush()


func finish() -> void:
	if _done or _released: return
	_released = true
	if _provider == "openai": _upload_openai()
	else: _flush()


func _upload_openai() -> void:
	if _done or _sent_end: return
	_sent_end = true
	var pcm := PackedByteArray()
	for chunk in _queue: pcm.append_array(chunk)
	_queue.clear()
	if pcm.is_empty(): return _failed("No speech was recorded. Hold transmit while speaking, then release.")
	var boundary := "talk-on-" + Crypto.new().generate_random_bytes(16).hex_encode()
	var body := PackedByteArray()
	var fields := {"model": _model, "response_format": "json"}
	for field: String in fields:
		body.append_array(("--%s\r\nContent-Disposition: form-data; name=\"%s\"\r\n\r\n%s\r\n" % [boundary, field, fields[field]]).to_utf8_buffer())
	body.append_array(("--%s\r\nContent-Disposition: form-data; name=\"file\"; filename=\"radio.wav\"\r\nContent-Type: audio/wav\r\n\r\n" % boundary).to_utf8_buffer())
	body.append_array(VoiceAudio.wav_bytes(pcm))
	body.append_array(("\r\n--%s--\r\n" % boundary).to_utf8_buffer())
	var headers := PackedStringArray(["Authorization: Bearer " + _key, "Content-Type: multipart/form-data; boundary=" + boundary])
	_key = ""
	var result: Dictionary = await _transport.send("https://api.openai.com/v1/audio/transcriptions", headers, body)
	if _done: return
	if not bool(result.ok): return _failed("Speech recognition: " + str(result.error))
	var transcript: Variant = result.json.get("text")
	if not transcript is String: return _failed("Speech recognition returned no final transcript. Please say again.")
	_transcript = transcript
	_finish_transcript()


func cancel() -> void:
	_finish({"ok": false, "cancelled": true, "error": "Transmission cancelled."})


func _cartesia_opened() -> void:
	_ready = true
	_flush()


func _flush() -> void:
	if not _ready or _done: return
	for pcm in _queue: _socket.send_pcm(pcm)
	_queue.clear()
	if _released and not _sent_end:
		_sent_end = true
		_socket.send_json({"type": "finalize"})


func _packet(event: Dictionary) -> void:
	if _done: return
	var type := str(event.get("type", ""))
	if type == "error": return _failed(VoiceHttp.provider_error(event.get("error", {}), "Speech recognition rejected the request."))
	if type == "transcript" and bool(event.get("is_final", false)):
		_transcript += str(event.get("text", ""))
	elif type in ["flush_done", "done"] and _released:
		_finish_transcript()


func _finish_transcript() -> void:
	if _transcript.strip_edges().is_empty(): return _failed("No speech was recognized. Hold transmit while speaking, then release.")
	_finish({"ok": true, "transcript": _transcript.strip_edges(), "elapsed_ms": Time.get_ticks_msec() - _started, "audio_seconds": float(_total_bytes) / 48000.0})


func _failed(message: String) -> void:
	_finish({"ok": false, "error": message})


func _finish(result: Dictionary) -> void:
	if _done: return
	_done = true
	_key = ""
	_queue.clear()
	if _socket != null: _socket.close()
	completed.emit(result)
