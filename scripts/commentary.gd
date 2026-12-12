extends Node
## Written and rendered offline. Only dispatch has a subtitle channel.
var lines := {}                 # event -> {"channel": "host"/"dispatch", "lines": [...]}
var city := "tampa"
var hud: Label                  # subtitle strip (null-safe)
var _now := 0.0
var _last_any := -999.0         # global gap gate
var _last_use := {}             # event -> sim time last used (per-event cooldown)
static var _last_pick := {}  # avoid repeating the same opener across restarts
var _subs_left := 0.0
var _voice: AudioStreamPlayer

func load_city(dir: String) -> void:
	city = dir.trim_suffix("/").get_file()
	var path := "res://data/commentary/%s.json" % city
	if not FileAccess.file_exists(path):
		push_warning("commentary: no catalog at " + path)
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY:
		push_warning("commentary: bad catalog json")
		return
	lines = data.get("events", {})


func _process(dt: float) -> void:
	_now += dt
	if _subs_left > 0.0:
		_subs_left -= dt
		if _subs_left <= 0.0 and hud != null:
			hud.text = ""


## Post a taxonomy event. `ctx` tokens fill {placeholders} in lines.
## Priority events punch through the global gap gate.
func post(event: String, ctx: Dictionary = {}, priority := false) -> void:
	var pool: Variant = lines.get(event)
	if typeof(pool) != TYPE_DICTIONARY:
		return
	var arr: Array = pool.get("lines", [])
	if arr.is_empty():
		return
	var host: bool = pool.get("channel") == "host"
	var ending := event in ["bust", "wrecked"]
	if host and not ending and _voice != null and _voice.playing:
		return  # don't step on the punchline
	# pacing: one line at a time, but big beats always talk
	if not priority and _now - _last_any < 6.0:
		return
	# per-event cooldown: don't spam the same joke (speed milestones excepted
	# since each fires once anyway)
	if _now - float(_last_use.get(event, -999.0)) < 25.0:
		return
	var idx := randi() % arr.size()
	if arr.size() > 1 and idx == int(_last_pick.get(event, -1)):
		idx = (idx + 1) % arr.size()
	_last_pick[event] = idx
	_last_use[event] = _now
	_last_any = _now
	var line: String = String(arr[idx])
	line = line.replace("{city}", city.capitalize())
	for k in ctx:
		line = line.replace("{" + str(k) + "}", str(ctx[k]))
	var channel := String(pool.get("channel", "dispatch"))
	print("[say %s] %s" % [channel, line])
	if host:
		if ending and hud != null:
			hud.text = ""
		_play_audio(event, idx)
	elif hud != null:
		hud.text = "DISPATCH: " + line
		_subs_left = 4.0

func _play_audio(event: String, idx: int) -> void:
	if OS.has_environment("COPSLOP_QUIET"):
		return
	var path := "res://data/commentary/audio/host/%s.%d.ogg" % [event, idx]
	if not ResourceLoader.exists(path):
		push_warning("Missing host take: " + path)
		return
	if _voice == null:
		_voice = AudioStreamPlayer.new()
		add_child(_voice)
	_voice.stream = load(path)
	_voice.play()
