class_name VoiceVault
extends RefCounted
## Desktop encrypted app-data. The random device key is local, never in exports.
## Browser storage uses the non-exportable Web Crypto key in local_voice.js.

var path := "user://voice"
var last_error := ""


func _init(storage_path: String = "user://voice") -> void:
	path = storage_path


func load_credentials() -> Dictionary:
	last_error = ""
	if not FileAccess.file_exists(path + ".credentials"): return {}
	if not FileAccess.file_exists(path + ".device"):
		last_error = "The local voice encryption key is missing. Re-enter the API key."
		return {}
	var key := FileAccess.get_file_as_bytes(path + ".device")
	if key.size() != 32:
		last_error = "The local voice encryption key is damaged. Re-enter the API key."
		return {}
	var file := FileAccess.open_encrypted(path + ".credentials", FileAccess.READ, key)
	key.fill(0)
	if file == null:
		last_error = "Saved voice credentials could not be read. Re-enter them."
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary: return {}
	var credentials := _credentials_only(parsed)
	if parsed != credentials: save_credentials(credentials)
	return credentials


func save_credentials(credentials: Dictionary) -> bool:
	last_error = ""
	var key: PackedByteArray
	if FileAccess.file_exists(path + ".device"): key = FileAccess.get_file_as_bytes(path + ".device")
	if key.size() != 32:
		key = Crypto.new().generate_random_bytes(32)
		var device := FileAccess.open(path + ".device", FileAccess.WRITE)
		if device == null: return _failed()
		device.store_buffer(key)
		device.close()
		_private_file(path + ".device")
	var file := FileAccess.open_encrypted(path + ".credentials", FileAccess.WRITE, key)
	key.fill(0)
	if file == null: return _failed()
	file.store_string(JSON.stringify(_credentials_only(credentials)))
	file.close()
	_private_file(path + ".credentials")
	return true


func forget() -> void:
	for suffix in [".credentials", ".device"]:
		if FileAccess.file_exists(path + suffix): DirAccess.remove_absolute(ProjectSettings.globalize_path(path + suffix))


func _private_file(file_path: String) -> void:
	if OS.get_name() != "Windows": FileAccess.set_unix_permissions(file_path, FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER)


func _credentials_only(credentials: Dictionary) -> Dictionary:
	var value: Variant = credentials.get("openai", "")
	return {"openai": value if value is String else ""}


func _failed() -> bool:
	last_error = "The voice key works for this session but could not be saved on this device."
	return false
