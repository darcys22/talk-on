class_name VoiceHttp
extends Node
## Finite cancellable requests. Error text never includes headers, keys or URLs.

class Job extends RefCounted:
	signal completed(response: Dictionary)
	var request: HTTPRequest
	var active := true

const ERROR_HINTS := {
	"invalid_api_key": "Voice service rejected the API key. Check Voice Settings.",
	"insufficient_permissions": "Voice service denied access to this operation. Check the API key's permissions.",
	"permission_denied": "Voice service denied access to this operation. Check the API key's permissions.",
	"model_not_found": "The selected voice model is unavailable to this account.",
	"insufficient_quota": "Voice service quota is exhausted. Check the provider account.",
	"credit_balance_exhausted": "API credits are exhausted. Check the provider account's credit balance.",
	"organization_spend_limit_exceeded": "The organization API spend limit has been reached. Check the provider account's limits.",
	"project_spend_limit_exceeded": "The project API spend limit has been reached. Check the provider account's limits.",
	"organization_usage_limit_exceeded": "The organization API usage limit has been reached. Check the provider account's limits.",
	"rate_limit_exceeded": "Voice service rate limit reached. Wait before trying again.",
	"slow_down": "Requests are arriving too quickly. Wait before trying again.",
	"quota_exceeded": "Voice service quota is exhausted. Check the provider account.",
	"concurrency_limited": "Too many concurrent voice requests. Wait for current transmissions to finish.",
	"voice_model_mismatch": "The selected voice does not support this speech model.",
	"voice_not_found": "The selected pilot voice is unavailable.",
	"language_not_supported": "The selected speech language is unsupported.",
	"file_too_large": "The recording exceeds the provider's upload limit.",
	"unsupported_audio_format": "The provider rejected the recording's audio format.",
	"plan_upgrade_required": "This voice feature is unavailable on the provider account's plan.",
	"unknown_parameter": "Voice service rejected an unsupported request field.",
	"invalid_value": "Voice service rejected a request field's value.",
	"missing_required_parameter": "Voice service requires a missing request field.",
	"unsupported_value": "Voice service does not support a request field's value.",
	"input_audio_buffer_commit_empty": "Voice service received too little audio. Hold transmit while speaking.",
	"session_expired": "The voice session expired. Start a new transmission.",
	"token_expired": "The voice connection token expired. Start a new transmission."
}
const ERROR_TYPES := ["invalid_request_error", "authentication_error", "permission_error", "rate_limit_error", "server_error", "insufficient_quota"]
const ERROR_FIELDS := ["model", "file", "language", "response_format", "stream", "audio", "input_audio_buffer",
	"session", "session.type", "session.model", "session.audio", "session.audio.input", "session.audio.input.format",
	"session.audio.input.transcription", "session.audio.input.transcription.model", "session.audio.input.turn_detection",
	"session.audio.output", "session.audio.output.voice", "session.output_modalities", "response", "response.model",
	"response.output_modalities", "response.instructions", "response.input", "expires_after", "text.format",
	"text.format.schema", "reasoning.effort", "max_output_tokens", "input", "instructions"]

var _next_id := 0
var _jobs: Dictionary = {}


static func provider_error(details: Variant, fallback: String, status: int = 0) -> String:
	# Provider messages can echo request audio, transcripts, URLs or credentials.
	# Only known protocol identifiers are suitable for the HUD and evaluation log.
	var error: Dictionary = details if details is Dictionary else {}
	if error.get("error") is Dictionary: error = error.error
	var code := str(error.get("code", error.get("error_code", "")))
	var kind := str(error.get("type", ""))
	var field := str(error.get("param", ""))
	var tags := PackedStringArray()
	var classification := code if ERROR_HINTS.has(code) else kind
	# Cartesia errors are top-level objects; OpenAI uses an error envelope.
	# Quota can also be identified by type when there is no recognized code.
	if status == 0 and (error.get("status_code") is int or error.get("status_code") is float):
		var reported := int(error.status_code)
		if reported >= 100 and reported <= 599: status = reported
	if ERROR_HINTS.has(classification) or classification in ERROR_TYPES: tags.append(classification)
	if field in ERROR_FIELDS: tags.append(field)
	if status > 0: tags.append("HTTP %d" % status)
	var message := str(ERROR_HINTS.get(classification, fallback))
	return message if tags.is_empty() else message + " [" + "; ".join(tags) + "]"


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
			400, 404: error = "Voice service rejected the request."
			_: error = "Voice service is unavailable or timed out. Try again."
	var is_json := false
	for header in headers:
		if header.to_lower().begins_with("content-type:") and header.to_lower().contains("json"): is_json = true
	var parsed: Variant = null
	if is_json:
		var parser := JSON.new()
		if parser.parse(body.get_string_from_utf8()) == OK: parsed = parser.data
	if not ok:
		error = provider_error(parsed, error, code)
	_finish(id, {"ok": ok, "status": code, "error": error, "json": parsed if ok and parsed is Dictionary else {}, "body": body if ok else PackedByteArray()})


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
