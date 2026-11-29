class_name VoiceHttp
extends Node
## Finite cancellable requests. Error text never includes headers, keys or URLs.

class Job extends RefCounted:
	signal completed(response: Dictionary)
	var request: HTTPRequest
	var active := true

var _next_id := 0
var _jobs: Dictionary = {}


func send_json(url: String, headers: PackedStringArray, body: Dictionary, method: int = HTTPClient.METHOD_POST) -> Dictionary:
	var all_headers := headers.duplicate()
	all_headers.append("Content-Type: application/json")
	return await send(url, all_headers, JSON.stringify(body).to_utf8_buffer() if method != HTTPClient.METHOD_GET else PackedByteArray(), method)


func send(url: String, headers: PackedStringArray, body: PackedByteArray, method: int = HTTPClient.METHOD_POST) -> Dictionary:
	var job := Job.new()
	job.request = HTTPRequest.new()
	job.request.timeout = 20.0
	job.request.body_size_limit = 8 * 1024 * 1024
	add_child(job.request)
	_next_id += 1
	var id := _next_id
	_jobs[id] = job
	job.request.request_completed.connect(_received.bind(id))
	var error := job.request.request_raw(url, headers, method, body)
	if error != OK: _finish.call_deferred(id, {"ok": false, "status": 0, "error": "Could not start the voice connection."})
	return await job.completed


func cancel_all() -> void:
	for id: int in _jobs.keys(): _finish(id, {"ok": false, "status": 0, "error": "Voice request cancelled.", "cancelled": true})


func _received(result: int, code: int, headers: PackedStringArray, body: PackedByteArray, id: int) -> void:
	var ok := result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300
	var error := ""
	if not ok:
		match code:
			401, 403: error = "Voice service rejected this API key or its permissions. Check Voice Settings."
			429: error = "Voice service quota or rate limit reached. Check the provider account."
			400, 404: error = "Voice model or request was rejected. Check the model settings and account access."
			_: error = "Voice service is unavailable or timed out. Try again."
	var is_json := false
	for header in headers:
		if header.to_lower().begins_with("content-type:") and header.to_lower().contains("json"): is_json = true
	var parsed: Variant = null
	if ok and is_json:
		var parser := JSON.new()
		if parser.parse(body.get_string_from_utf8()) == OK: parsed = parser.data
	_finish(id, {"ok": ok, "status": code, "error": error, "json": parsed if parsed is Dictionary else {}, "body": body if ok else PackedByteArray()})


func _finish(id: int, result: Dictionary) -> void:
	if not _jobs.has(id): return
	var job: Job = _jobs[id]
	_jobs.erase(id)
	job.active = false
	job.request.cancel_request()
	job.request.queue_free()
	job.completed.emit(result)


func _exit_tree() -> void:
	cancel_all()
