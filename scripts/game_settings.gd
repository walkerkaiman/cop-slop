extends RefCounted
## game_settings: user://settings.json — master volume (+ future toggles).
## Static helpers so main._ready can apply settings at boot without the
## anything open. (No settings screen yet; edit the file by hand.)

const SAVE_PATH := "user://settings.json"

static func load_all() -> Dictionary:
	if FileAccess.file_exists(SAVE_PATH):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
		if typeof(data) == TYPE_DICTIONARY:
			return {master = float(data.get("master", 1.0))}
	return {master = 1.0}

static func apply_master(v: float) -> void:
	v = clampf(v, 0.0, 1.0)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(v, 0.0001)))
	AudioServer.set_bus_mute(0, v <= 0.001)

static func save_all(d: Dictionary) -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f = null
