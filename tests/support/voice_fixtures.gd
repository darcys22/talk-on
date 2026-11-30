class_name VoiceFixtures
extends RefCounted
## Replace external device and network boundaries, keeping production orchestration.

class Device extends VoiceDevice:
	var played: Dictionary = {}
	var exported := ""
	func _ready() -> void:
		microphone_ready = true
		devices = [{"id": "fixture-microphone", "label": "Fixture microphone"}]
	func request_microphone(_id: String = "") -> void:
		microphone_ready = true
		event.emit({"type": "microphone_ready"})
	func begin_capture() -> bool:
		recording = true
		return true
	func end_capture() -> void: recording = false
	func play(id: String, pcm: PackedByteArray, gain: float) -> void:
		played[id] = {"pcm": pcm, "gain": gain}
		event.emit({"type": "playback_started", "id": id})
	func set_gain(id: String, gain: float) -> void:
		if played.has(id): played[id].gain = gain
	func stop(id: String) -> void: played.erase(id)
	func stop_all() -> void: played.clear()
	func finish(id: String) -> void:
		played.erase(id)
		event.emit({"type": "playback_finished", "id": id})
	func download(_name: String, json: String) -> void: exported = json
	func _process(_delta: float) -> void: pass
	func _exit_tree() -> void: pass

class Recognition extends VoiceRecognition:
	var pending_pcm := PackedByteArray()
	var auto_complete := true
	var stopped := false
	var provider_name := ""
	var transcript := "Anvil, grid zero eight three two six seven, heading one eight zero."
	func start(provider: String, _key: String, _model: String, _http: VoiceHttp) -> void: provider_name = provider
	func push_pcm(pcm: PackedByteArray) -> void: pending_pcm.append_array(pcm)
	func finish() -> void:
		if auto_complete: deliver.call_deferred()
	func cancel() -> void:
		if stopped: return
		stopped = true
		completed.emit({"ok": false, "cancelled": true})
	func deliver() -> void:
		if stopped: return
		stopped = true
		completed.emit({"ok": true, "transcript": transcript, "elapsed_ms": 40, "audio_seconds": float(pending_pcm.size()) / 48000.0})

class Http extends VoiceHttp:
	var calls: Array[Dictionary] = []
	var instruction := {"action": "order", "recipient": "Anvil", "grid": "083-267", "heading": 180, "needs_clarification": false, "clarification": ""}
	func send_json(url: String, _headers: PackedStringArray, body: Dictionary, _method: int = HTTPClient.METHOD_POST) -> Dictionary:
		calls.append({"url": url, "body": body.duplicate(true)})
		await get_tree().process_frame
		return {"ok": true, "status": 200, "json": {"status": "completed", "output": [{"type": "message", "content": [{"type": "output_text", "text": JSON.stringify(instruction)}]}], "usage": {"input_tokens": 100, "output_tokens": 25}}, "body": PackedByteArray()}

class DelayedTokenHttp extends VoiceHttp:
	signal respond(response: Dictionary)
	func send_json(_url: String, _headers: PackedStringArray, _body: Dictionary, _method: int = HTTPClient.METHOD_POST) -> Dictionary:
		return await respond

class TranscriptionHttp extends VoiceHttp:
	var server_url := ""
	var requested_urls: PackedStringArray = []
	func send(url: String, headers: PackedStringArray, body: PackedByteArray, method: int = HTTPClient.METHOD_POST) -> Dictionary:
		requested_urls.append(url)
		return await super.send(server_url, headers, body, method)

class TranscriptionReplyHttp extends Http:
	var reply := {}
	var requests := 0
	func send(_url: String, _headers: PackedStringArray, _body: PackedByteArray, _method: int = HTTPClient.METHOD_POST) -> Dictionary:
		requests += 1
		await get_tree().process_frame
		return {"ok": true, "json": reply}

class ModelAccessHttp extends VoiceHttp:
	var requests: Array[Dictionary] = []
	var unavailable_model := ""
	func send_json(url: String, _headers: PackedStringArray, _body: Dictionary, method: int = HTTPClient.METHOD_POST) -> Dictionary:
		requests.append({"url":url, "method":method})
		await get_tree().process_frame
		if not unavailable_model.is_empty() and url.ends_with("/" + unavailable_model):
			return {"ok":false,"error":VoiceHttp.provider_error({"code":"model_not_found","param":"model"},"Rejected.",404)}
		return {"ok":true,"json":{}}

class TranscriptionServer extends Node:
	var request_headers: PackedStringArray = []
	var request_body := PackedByteArray()
	var _listener := TCPServer.new()
	var _peer: StreamPeerTCP
	var _received := PackedByteArray()
	var _body_offset := -1
	var _body_length := 0
	var _answered := false
	func listen() -> Error: return _listener.listen(0, "127.0.0.1")
	func url() -> String: return "http://127.0.0.1:%d" % _listener.get_local_port()
	func respond(response: Dictionary, status: int = 200) -> void:
		var body := JSON.stringify(response).to_utf8_buffer()
		_peer.put_data(("HTTP/1.1 %d Test\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [status, body.size()]).to_utf8_buffer())
		_peer.put_data(body)
		_answered = true
	func _process(_delta: float) -> void:
		if _peer == null and _listener.is_connection_available(): _peer = _listener.take_connection()
		if _peer == null or _answered: return
		_peer.poll()
		var available := _peer.get_available_bytes()
		if available > 0: _received.append_array(_peer.get_data(available)[1])
		if _body_offset < 0:
			var header_end := _received.find(13)
			while header_end >= 0 and header_end + 3 < _received.size():
				if _received.slice(header_end, header_end + 4) == PackedByteArray([13,10,13,10]):
					request_headers = _received.slice(0, header_end).get_string_from_ascii().split("\r\n")
					_body_offset = header_end + 4
					for header in request_headers:
						if header.to_lower().begins_with("content-length:"): _body_length = header.get_slice(":",1).strip_edges().to_int()
					break
				header_end = _received.find(13, header_end + 1)
		if _body_offset >= 0 and _received.size() >= _body_offset + _body_length:
			request_body = _received.slice(_body_offset, _body_offset + _body_length)
	func _exit_tree() -> void:
		if _peer != null: _peer.disconnect_from_host()
		_listener.stop()

class SpeechServer extends Node:
	signal packet(event: Dictionary)
	var _listener := TCPServer.new()
	var _peer: WebSocketPeer
	var _opened := false
	func listen() -> Error: return _listener.listen(0, "127.0.0.1")
	func url() -> String: return "ws://127.0.0.1:%d" % _listener.get_local_port()
	func send(event: Dictionary) -> void: _peer.send_text(JSON.stringify(event))
	func _process(_delta: float) -> void:
		if _peer == null and _listener.is_connection_available():
			_peer = WebSocketPeer.new()
			_peer.accept_stream(_listener.take_connection())
		if _peer == null: return
		_peer.poll()
		if _peer.get_ready_state() != WebSocketPeer.STATE_OPEN: return
		if not _opened:
			_opened = true
			send({"type": "session.created"})
		while _peer.get_available_packet_count() > 0:
			var event: Variant = JSON.parse_string(_peer.get_packet().get_string_from_utf8())
			if event is Dictionary: packet.emit(event)
	func _exit_tree() -> void:
		if _peer != null: _peer.close()
		_listener.stop()

class Synthesis extends VoiceSynthesis:
	var stopped := false
	func start(_text: String, _flight: String, _config: Dictionary, _key: String, _http: VoiceHttp) -> void: deliver.call_deferred()
	func cancel() -> void:
		if stopped: return
		stopped = true
		completed.emit({"ok": false, "cancelled": true})
	func deliver() -> void:
		if stopped: return
		stopped = true
		completed.emit({"ok": true, "pcm": VoiceFixtures.tone(), "elapsed_ms": 20, "characters": 80})


static func tone() -> PackedByteArray:
	var pcm := PackedByteArray()
	pcm.resize(24000)
	for i in 12000: pcm.encode_s16(i * 2, int(sin(float(i) * TAU * 440.0 / 24000.0) * 8000.0))
	return pcm
