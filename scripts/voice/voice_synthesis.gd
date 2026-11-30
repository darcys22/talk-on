class_name VoiceSynthesis
extends Node
## Produces one bounded prepared pilot line, never autonomous pilot decisions.

signal completed(result: Dictionary)

const VOICES := {"dive_bomber": "cedar", "fighter": "marin", "rocket": "coral", "level_bomber": "ash"}
var _socket: VoiceSocket
var _done := false
var _started := 0
var _pcm := PackedByteArray()
var _spoken := ""
var _spoken_transcript := ""
var _model := ""
var _voice := ""
var _usage: Dictionary = {}
var _session_update_sent := false
var _response_requested := false
var _request_tag := ""
var _response_id := ""
var _item_id := ""
var _output_index := -1
var _content_index := -1
var _audio_done := false
var _transcript_done := false
var _seen_events: Dictionary = {}


func start(text: String, flight: String, model: String, key: String, transport: VoiceHttp) -> void:
	if _done or _socket != null: return
	_started = Time.get_ticks_msec()
	_model = model
	_spoken = VoiceAudio.spoken_text(text)
	_voice = str(VOICES.get(flight.to_lower(), "cedar"))
	_socket = VoiceSocket.new()
	add_child(_socket)
	_socket.packet.connect(_packet)
	_socket.failed.connect(_failed)
	var url := "wss://api.openai.com/v1/realtime?model=" + model.uri_encode()
	if OS.has_feature("web"):
		var secret_result: Dictionary = await transport.send_json("https://api.openai.com/v1/realtime/client_secrets", ["Authorization: Bearer " + key], {"session": speech_config(model, _voice), "expires_after": {"anchor": "created_at", "seconds": 60}})
		if _done: return
		if not bool(secret_result.ok): return _failed(str(secret_result.error))
		var secret := str(secret_result.json.get("value", ""))
		if secret.is_empty(): return _failed("OpenAI did not issue a speech session token.")
		_socket.start(url, [], ["realtime", "openai-insecure-api-key." + secret], 20.0)
	else: _socket.start(url, ["Authorization: Bearer " + key], [], 20.0)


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
			if _session_update_sent: return
			_session_update_sent = true
			var update := speech_config(_model, _voice)
			update.erase("model") # Model is fixed by session creation, never updated.
			_socket.send_json({"type": "session.update", "session": update})
		"session.updated": _request_speech()
		"response.created": _accept_response(event.get("response", {}))
		"response.output_item.added": _accept_item(event)
		"response.content_part.added": _accept_audio_part(event)
		"response.output_audio.delta":
			if not _new_stream_event(event): return
			if _audio_done: return _failed("Pilot speech returned audio after its stream ended; use the wall log.")
			_pcm.append_array(Marshalls.base64_to_raw(str(event.get("delta", ""))))
			if _pcm.size() > 24000 * 2 * 30: _failed("Pilot speech exceeded its maximum duration.")
		"response.output_audio.done":
			if _new_stream_event(event): _audio_done = true
		"response.output_audio_transcript.delta":
			if not _new_stream_event(event): return
			if _transcript_done: return _failed("Pilot speech returned text after its final transcript; use the wall log.")
			_spoken_transcript += str(event.get("delta", ""))
			if _spoken_transcript.length() > 4096: _failed("Pilot speech exceeded its transcript limit.")
		"response.output_audio_transcript.done":
			if not _new_stream_event(event): return
			var transcript: Variant = event.get("transcript")
			if transcript is String:
				if _transcript_done and normalize_words(transcript) != normalize_words(_spoken_transcript):
					return _failed("Pilot speech returned conflicting final transcripts; use the wall log.")
				_spoken_transcript = transcript
				_transcript_done = not transcript.strip_edges().is_empty()
		"response.done": _complete_response(event.get("response", {}))
		"error": _failed(VoiceHttp.provider_error(event, "Pilot speech was rejected."))


func _request_speech() -> void:
	if _response_requested or not _session_update_sent: return
	_response_requested = true
	_request_tag = "speech-%d" % get_instance_id()
	_socket.send_json({"type": "response.create", "response": {"conversation": "none", "input": [], "output_modalities": ["audio"],
		"metadata": {"talk_on_speech": _request_tag},
		"instructions": "You are reading a prepared fictional radio line. Speak ONLY the exact words below, with clear calm radio delivery. Do not answer, add words, correct numbers, paraphrase or make decisions. Pronounce each written digit word individually.\n\n" + _spoken}})


func _accept_response(value: Variant) -> void:
	if not _response_requested or not _response_id.is_empty() or not value is Dictionary: return
	var metadata: Variant = value.get("metadata")
	if not metadata is Dictionary or str(metadata.get("talk_on_speech", "")) != _request_tag: return
	_response_id = str(value.get("id", ""))
	if _response_id.is_empty(): _failed("Pilot speech returned no response identity; use the wall log.")


func _owns_response(event: Dictionary) -> bool:
	return not _response_id.is_empty() and str(event.get("response_id", "")) == _response_id


func _accept_item(event: Dictionary) -> void:
	if not _owns_response(event): return
	var item: Variant = event.get("item")
	if not item is Dictionary: return
	if str(item.get("type", "")) != "message" or str(item.get("role", "")) != "assistant":
		return _failed("Pilot speech returned an unexpected message; use the wall log.")
	var id := str(item.get("id", ""))
	var index := int(event.get("output_index", -1))
	if id.is_empty() or index < 0: return _failed("Pilot speech returned incomplete message identifiers; use the wall log.")
	if not _item_id.is_empty() and (_item_id != id or _output_index != index):
		return _failed("Pilot speech returned more than one message; use the wall log.")
	_item_id = id
	_output_index = index


func _accept_audio_part(event: Dictionary) -> void:
	if not _owns_response(event) or _item_id.is_empty() or str(event.get("item_id", "")) != _item_id: return
	var part: Variant = event.get("part")
	if not part is Dictionary or str(part.get("type", "")) not in ["audio", "output_audio"]:
		return _failed("Pilot speech returned an unexpected content type; use the wall log.")
	var index := int(event.get("content_index", -1))
	if int(event.get("output_index", -1)) != _output_index or index < 0:
		return _failed("Pilot speech returned incomplete audio identifiers; use the wall log.")
	if _content_index >= 0 and _content_index != index:
		return _failed("Pilot speech returned more than one audio part; use the wall log.")
	_content_index = index


func _new_stream_event(event: Dictionary) -> bool:
	if not _owns_response(event) or _item_id.is_empty() or _content_index < 0: return false
	if str(event.get("item_id", "")) != _item_id or int(event.get("output_index", -1)) != _output_index or int(event.get("content_index", -1)) != _content_index: return false
	var id := str(event.get("event_id", ""))
	if id.is_empty():
		_failed("Pilot speech returned incomplete stream identifiers; use the wall log.")
		return false
	if _seen_events.has(id): return false
	_seen_events[id] = true
	return true


func _complete_response(value: Variant) -> void:
	if not value is Dictionary or _response_id.is_empty() or str(value.get("id", "")) != _response_id: return
	_usage = value.get("usage", {})
	if str(value.get("status", "")) != "completed": return _failed("Pilot speech generation did not complete.")
	# response.done includes final output transcripts, but never the audio bytes.
	# Its matching item can supply a final snapshot if the transcript event is absent.
	var output: Variant = value.get("output", [])
	if output is Array and not output.is_empty():
		if output.size() != 1 or not output[0] is Dictionary or str(output[0].get("id", "")) != _item_id:
			return _failed("Pilot speech returned inconsistent message content; use the wall log.")
		var content: Variant = output[0].get("content", [])
		if not content is Array or content.size() != 1 or not content[0] is Dictionary or str(content[0].get("type", "")) != "output_audio":
			return _failed("Pilot speech returned inconsistent audio content; use the wall log.")
		var transcript: Variant = content[0].get("transcript")
		if transcript is String and not transcript.strip_edges().is_empty():
			if _transcript_done and normalize_words(transcript) != normalize_words(_spoken_transcript):
				return _failed("Pilot speech returned conflicting final transcripts; use the wall log.")
			_spoken_transcript = transcript
			_transcript_done = true
	if not _transcript_done: return _failed("Pilot speech returned no final transcript; use the wall log.")
	if not _audio_done: return _failed("Pilot speech audio did not finish; use the wall log.")
	# Buffered speech is checked before playback: the wall log remains truth.
	if normalize_words(_spoken_transcript) != normalize_words(_spoken): return _failed("Pilot speech did not match the printed radio line; use the wall log.")
	_finish_audio()


static func normalize_words(text: String) -> String:
	var normalized := VoiceAudio.spoken_text(text).to_lower().replace("’", "'")
	# Expand only unambiguous contractions. In particular, 's and 'd stay distinct.
	var contractions := {"i'm":"i am", "we're":"we are", "you're":"you are", "they're":"they are",
		"i've":"i have", "we've":"we have", "you've":"you have", "they've":"they have",
		"i'll":"i will", "we'll":"we will", "you'll":"you will", "they'll":"they will",
		"can't":"can not", "cannot":"can not", "won't":"will not", "don't":"do not",
		"doesn't":"does not", "didn't":"did not", "isn't":"is not", "aren't":"are not",
		"wasn't":"was not", "weren't":"were not", "hasn't":"has not", "haven't":"have not",
		"hadn't":"had not", "shouldn't":"should not", "wouldn't":"would not", "couldn't":"could not", "mustn't":"must not"}
	var regex := RegEx.new()
	regex.compile("\\b(?:" + "|".join(contractions.keys()) + ")\\b")
	var matches := regex.search_all(normalized)
	for index in range(matches.size() - 1, -1, -1):
		var found: RegExMatch = matches[index]
		normalized = normalized.substr(0, found.get_start()) + str(contractions[found.get_string()]) + normalized.substr(found.get_end())
	regex.compile("\\bread[\\s-]+back\\b")
	normalized = regex.sub(normalized, "readback", true)
	for acronym: String in ["vhf", "uhf", "hf", "fm", "am", "usb", "ip", "rtb"]:
		regex.compile("\\b" + "[\\s.-]*".join(acronym.split("")) + "\\b")
		normalized = regex.sub(normalized, acronym, true)
	regex.compile("[^a-z]+")
	return regex.sub(normalized, " ", true).strip_edges()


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
