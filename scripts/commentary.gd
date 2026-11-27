extends Node
## Commentary system (decision 11): event-keyed line pools, TWO channels —
## hype chase-watch HOST and fake DISPATCH (dispatch doubles as escalation
## feedback). Lines + .ogg baked OFFLINE by the asset pipeline; game picks a
## random line per event. Zero runtime LLM for events. Live roast is step 7.
## Line pools live in data/commentary/<city>.json (city flavor externalized).
## Audio convention (filled by asset pipeline): data/commentary/audio/<city>/<event>.<n>.ogg
## n matches the line index in the json pool; absent => subtitle-only placeholder.

var lines := {}                 # event -> {"channel": "host"/"dispatch", "lines": [...]}
var city := "tampa"
var hud: Label                  # subtitle strip (null-safe)
var _now := 0.0
var _last_any := -999.0         # global gap gate
var _last_use := {}             # event -> sim time last used (per-event cooldown)
var _last_pick := {}            # event -> last line index (no immediate repeats)
var _audio_cache := {}
var _subs_left := 0.0
var _aud := []                  # rotating AudioStreamPlayers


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
	if hud != null:
		var tag := "DISPATCH" if channel == "dispatch" else "HOST"
		hud.text = "%s: %s" % [tag, line]
		_subs_left = 4.0
	_play_audio(event, idx)


func _play_audio(event: String, idx: int) -> void:
	var path := "res://data/commentary/audio/%s/%s.%d.ogg" % [city, event, idx]
	if not FileAccess.file_exists(path):
		return  # placeholder catalog: no baked audio yet
	var stream: AudioStream = _audio_cache.get(path)
	if stream == null:
		stream = load(path)
		_audio_cache[path] = stream
	if stream == null:
		return
	if _aud.is_empty():
		for i in 3:
			var p := AudioStreamPlayer.new()
			add_child(p)
			_aud.append(p)
	for p in _aud:
		if not p.playing:
			p.stream = stream
			p.play()
			return
