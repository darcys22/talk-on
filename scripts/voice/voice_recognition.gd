class_name VoiceRecognition
extends Node
## One PTT utterance; final transcript only. Audio is never written to disk.

signal completed(result: Dictionary)

const CARTESIA_VERSION := "2026-08-14"
var _transport: VoiceHttp
var _socket: VoiceSocket
var _provider := ""
var _model := ""
var _queue: Array[PackedByteArray] = []
var _transcript := ""
var _released := false
var _ready := false
var _sent_end := false
var _done := false
var _started := 0
var _total_bytes := 0


func start(provider: String, key: String, model: String, transport: VoiceHttp) -> void:
	_provider = provider
	_model = model
	_transport = transport
	_started = Time.get_ticks_msec()
	_socket = VoiceSocket.new()
	add_child(_socket)
	_socket.packet.connect(_packet)
	_socket.failed.connect(_failed)
	if provider == "cartesia_openai":
		var token_result: Dictionary = await transport.send_json("https://api.cartesia.ai/access-token", ["Authorization: Bearer " + key, "Cartesia-Version: " + CARTESIA_VERSION], {"grants": {"stt": true, "tts": false}, "expires_in": 60})
		if _done: return
		if not bool(token_result.ok): return _failed(str(token_result.error))
		var token := str(token_result.json.get("token", ""))
		if token.is_empty(): return _failed("Cartesia did not issue a speech token. Check key permissions.")
		_socket.opened.connect(_cartesia_opened)
		_socket.start("wss://api.cartesia.ai/stt/websocket?access_token=" + token.uri_encode() + "&cartesia_version=" + CARTESIA_VERSION + "&model=" + model.uri_encode() + "&encoding=pcm_s16le&sample_rate=24000")
	else:
		var config := transcription_config(model)
		if OS.has_feature("web"):
			var secret_result: Dictionary = await transport.send_json("https://api.openai.com/v1/realtime/client_secrets", ["Authorization: Bearer " + key], {"session": config, "expires_after": {"anchor": "created_at", "seconds": 60}})
			if _done: return
			if not bool(secret_result.ok): return _failed(str(secret_result.error))
			var secret := str(secret_result.json.get("value", ""))
			if secret.is_empty(): return _failed("OpenAI did not issue a transcription session token.")
			_socket.start("wss://api.openai.com/v1/realtime?intent=transcription", [], ["realtime", "openai-insecure-api-key." + secret])
		else:
			_socket.start("wss://api.openai.com/v1/realtime?intent=transcription", ["Authorization: Bearer " + key])


static func transcription_config(model: String) -> Dictionary:
	return {"type": "transcription", "audio": {"input": {"format": {"type": "audio/pcm", "rate": 24000}, "transcription": {"model": model}, "turn_detection": null}}}


func push_pcm(pcm: PackedByteArray) -> void:
	if _done or _released: return
	_total_bytes += pcm.size()
	if _total_bytes > int(VoiceAudio.MAX_SECONDS * VoiceAudio.SAMPLE_RATE * 2): return _failed("Transmission exceeded 30 seconds. Use shorter radio turns.")
	_queue.append(pcm)
	_flush()


func finish() -> void:
	if _done: return
	_released = true
	_flush()


func cancel() -> void:
	_finish({"ok": false, "cancelled": true, "error": "Transmission cancelled."})


func _cartesia_opened() -> void:
	_ready = true
	_flush()


func _flush() -> void:
	if not _ready or _done: return
	for pcm in _queue:
		if _provider == "cartesia_openai": _socket.send_pcm(pcm)
		else: _socket.send_json({"type": "input_audio_buffer.append", "audio": Marshalls.raw_to_base64(pcm)})
	_queue.clear()
	if _released and not _sent_end:
		_sent_end = true
		_socket.send_json({"type": "finalize"} if _provider == "cartesia_openai" else {"type": "input_audio_buffer.commit"})


func _packet(event: Dictionary) -> void:
	if _done: return
	var type := str(event.get("type", ""))
	if type == "error": return _failed("Speech recognition rejected the request. Check the provider model and key permissions.")
	if _provider == "cartesia_openai":
		if type == "transcript" and bool(event.get("is_final", false)):
			_transcript += str(event.get("text", ""))
		elif type in ["flush_done", "done"] and _released:
			_finish_transcript()
	else:
		if type in ["session.created", "transcription_session.created"]:
			_socket.send_json({"type": "session.update", "session": transcription_config(_model)})
		elif type in ["session.updated", "transcription_session.updated"]:
			_ready = true
			_flush()
		elif type == "conversation.item.input_audio_transcription.completed":
			_transcript = str(event.get("transcript", ""))
			if _released: _finish_transcript()
		elif type == "conversation.item.input_audio_transcription.failed": _failed("Speech could not be transcribed. Please say again.")


func _finish_transcript() -> void:
	if _transcript.strip_edges().is_empty(): return _failed("No speech was recognized. Hold transmit while speaking, then release.")
	_finish({"ok": true, "transcript": _transcript.strip_edges(), "elapsed_ms": Time.get_ticks_msec() - _started, "audio_seconds": float(_total_bytes) / 48000.0})


func _failed(message: String) -> void:
	_finish({"ok": false, "error": message})


func _finish(result: Dictionary) -> void:
	if _done: return
	_done = true
	_queue.clear()
	if _socket != null: _socket.close()
	completed.emit(result)
