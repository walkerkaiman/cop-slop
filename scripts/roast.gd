extends Node
## Live LLM roast (decision 11 EXCEPTION: the one runtime LLM call in the
## game). At bust, run stats -> local llama.cpp chat endpoint -> deadpan
## chase-watch roast read over the BUSTED card via edge-tts. Zero timing
## pressure: card is already up, roast lands when it lands. Falls back to a
## template roast when no LLM/audio endpoint answers (invariant: bust card
## always completes).
## Endpoint SSOT: COPSLOP_LLM_URL (default local :8080). COPSLOP_NO_LLM=1
## forces the template path for deterministic probes.

signal done(text)

var endpoint := "http://127.0.0.1:8080/v1/chat/completions"
var tts_voice := "en-US-GuyNeural"
var label: Label                    # where the roast text lands (null-safe)
var city := "tampa"
var _http: HTTPRequest
var _audio: AudioStreamMP3
var _tts_file := ""
var _tts_poll := 0.0
var _tts_deadline := 0.0
var _delivered := false
var run_stats := {}

func _ready() -> void:
	if OS.has_environment("COPSLOP_LLM_URL"):
		endpoint = OS.get_environment("COPSLOP_LLM_URL")

func run(stats: Dictionary) -> void:
	run_stats = stats.duplicate()
	if OS.has_environment("COPSLOP_NO_LLM"):
		_deliver(_fallback(stats))
		return
	_http = HTTPRequest.new()
	_http.timeout = 45.0  # reasoner model: give it room, then template-fallback
	add_child(_http)
	_http.request_completed.connect(_on_llm_done)
	var sys := "You are the deadpan host of a Florida chase-watch show. The " \
		+ "suspect's run just ended in arrest. Write ONE roast line for the " \
		+ "end card: 1-2 sentences, max 30 words, lowercase, dry Midwest " \
		+ "deadpan, no quotes, no lead-ins, mention the most pathetic detail " \
		+ "in the stats."
	var user := "city=%s survived=%d:%02d top_speed=%d mph speed_at_bust=%d mph " \
		% [city, int(stats["seconds"]) / 60, int(stats["seconds"]) % 60, \
			int(stats["top_mph"]), int(stats["bust_mph"])] \
		+ "vehicle_condition=%d/100 spike_strip_hits=%d hard_crashes=%d " \
		% [int(stats["condition"]), int(stats["spike_hits"]), int(stats["crashes"])] \
		+ "cops_at_bust=%d outcome=%s" % [int(stats["cops"]), stats.get("verdict", "BUSTED")]
	var body := {
		"model": "local",  # llama.cpp :8080 serves whatever is loaded
		"messages": [{"role": "system", "content": sys}, {"role": "user", "content": user}],
		"temperature": 0.85,
		# NO max_tokens: :8080 serves a reasoner whose thinking lands in
		# reasoning_content; capping tokens truncates it and content=null.
	}
	var err := _http.request(endpoint, ["Content-Type: application/json"], \
		HTTPClient.METHOD_POST, JSON.stringify(body))
	print("[roast] POST %s err=%s" % [endpoint, error_string(err)])
	if err != OK:
		_deliver(_fallback(stats))

func _on_llm_done(result: int, code: int, _h: PackedStringArray, data: PackedByteArray) -> void:
	print("[roast] http result=%d code=%d bytes=%d" % [result, code, data.size()])
	var text := ""
	if code == 200:
		var j: Variant = JSON.parse_string(data.get_string_from_utf8())
		if typeof(j) == TYPE_DICTIONARY:
			var choices: Array = j.get("choices", [])
			if not choices.is_empty():
				var msg: Dictionary = choices[0].get("message", {})
				text = str(msg.get("content", "")).strip_edges()
				if text == "null":
					text = ""
				# reasoning models sometimes emit <think>..</think> inline
				if text.contains("</think>"):
					text = text.split("</think>")[-1].strip_edges()
	if text.is_empty() or text.length() < 8:
		_deliver(_fallback(run_stats))
	else:
		_deliver(text)

func _deliver(text: String) -> void:
	if _delivered:
		return
	_delivered = true
	text = text.replace("\"", "")
	print("[roast] %s" % text)
	if label != null:
		label.text = text
	_start_tts(text)
	done.emit(text)

func _fallback(s: Dictionary) -> String:
	var mm := int(s["seconds"]) / 60
	var ss := int(s["seconds"]) % 60
	var pool := [
		"%d minutes %02d on the run, tops %d mph, caught doing %d. the {city} budget for this is going back to the pool." % [mm, ss, int(s["top_mph"]), int(s["bust_mph"])],
		"vehicle left at %d out of 100. he called that a chase. dispatch called it a wrap." % int(s["condition"]),
		"%d hard crashes, %d spike strips, zero Getaways. respect the effort, not the arithmetic." % [int(s["crashes"]), int(s["spike_hits"])],
		"outran %d cop cars for %d:%02d then lost to a curb. that's the whole story." % [int(s["cops"]), mm, ss],
		"%s: tops %d mph, one lucky night in {city}." % [str(s.get("verdict", "BUSTED")).to_upper(), int(s["top_mph"])],
	]
	var line: String = pool[randi() % pool.size()]
	return line.replace("{city}", city.capitalize())

# edge-tts: fire-and-forget OS.execute (non-blocking), poll for the mp3,
# then play it over the card. Missing/blocked binary => text-only, fine.
func _start_tts(text: String) -> void:
	if OS.has_environment("COPSLOP_QUIET"):
		return  # headless/shot probes: roast lands as text only, no speakers
	_tts_file = "user://roast.mp3"
	if FileAccess.file_exists(_tts_file):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_tts_file))
	# create_process = fire-and-forget (Godot 4.7: OS.execute is blocking-only)
	var pid := OS.create_process("edge-tts", ["--voice", tts_voice, "--rate", "+12%", "--text", text, "--write-media", ProjectSettings.globalize_path(_tts_file)])
	if pid == -1:
		push_warning("roast: edge-tts not launchable, text-only")
		return
	_tts_deadline = 25.0

func _process(dt: float) -> void:
	if _tts_deadline <= 0.0:
		return
	_tts_deadline -= dt
	if not FileAccess.file_exists(_tts_file):
		if _tts_deadline <= 0.0:
			push_warning("roast: edge-tts produced no audio, text-only")
		return
	var stream: AudioStreamMP3 = load(_tts_file)
	_tts_deadline = 0.0
	if stream == null:
		return
	var pl := AudioStreamPlayer.new()
	pl.stream = stream
	add_child(pl)
	pl.play()
