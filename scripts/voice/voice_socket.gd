class_name VoiceSocket
extends Node
## Small finite JSON/binary WebSocket transport shared by both speech providers.

signal opened
signal packet(data: Dictionary)
signal failed(message: String)

var _socket := WebSocketPeer.new()
var _started := false
var _connected := false
var _closed := false
var _deadline := 0


func _init() -> void:
	# Token requests can yield for many frames after this node enters the tree.
	# There is no connection or deadline to poll until start is called.
	set_process(false)


func start(url: String, headers: PackedStringArray = [], protocols: PackedStringArray = [], seconds: float = 45.0) -> void:
	if _started or _closed: return
	_started = true
	_socket.handshake_headers = headers
	_socket.supported_protocols = protocols
	_socket.inbound_buffer_size = 4 * 1024 * 1024
	_socket.outbound_buffer_size = 4 * 1024 * 1024
	_deadline = Time.get_ticks_msec() + int(seconds * 1000)
	var error := _socket.connect_to_url(url)
	set_process(true)
	if error != OK: _fail.call_deferred("Could not start the speech stream.")


func send_json(value: Dictionary) -> void:
	if not _closed and _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_socket.send_text(JSON.stringify(value))


func send_pcm(value: PackedByteArray) -> void:
	if not _closed and _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_socket.put_packet(value)


func close() -> void:
	_closed = true
	_socket.close()
	set_process(false)


func _process(_delta: float) -> void:
	if not _started or _closed: return
	_socket.poll()
	var state := _socket.get_ready_state()
	if Time.get_ticks_msec() > _deadline:
		_fail("Speech stream timed out.")
		return
	if state == WebSocketPeer.STATE_OPEN:
		if not _connected:
			_connected = true
			opened.emit()
		while _socket.get_available_packet_count() > 0:
			var bytes := _socket.get_packet()
			var value: Variant = JSON.parse_string(bytes.get_string_from_utf8())
			if value is Dictionary: packet.emit(value)
	elif state == WebSocketPeer.STATE_CLOSED:
		_fail("Speech stream disconnected. Check your key, model access and network.")


func _fail(message: String) -> void:
	if _closed: return
	close()
	failed.emit(message)


func _exit_tree() -> void:
	close()
