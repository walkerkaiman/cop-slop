extends CanvasLayer
## Intro video: plays a random curated clip centered on a black screen
## before gameplay (and the music) starts — context for WHY you're running.
## Tree is paused while it plays; any key/click skips. Reads the manifest
## assets/video/intros/intros.json (DirAccess can't scan PCKs).

signal finished

const VIDEO_DIR := "res://assets/video/intros"
var _player: VideoStreamPlayer
var _done := false

## Startup maintenance: convert any non-Theora clips the owner dropped in the
## intros folder into .ogv (Godot only plays Ogg Theora), then refresh the
## manifest. No-op when nothing to convert; silently skipped in exported
## builds (files live inside the PCK — DirAccess sees nothing, and the
## shipped build carries pre-converted clips).
static func sync_convert() -> void:
	var dir := DirAccess.open(VIDEO_DIR)
	if dir == null:
		return
	var raw_exts := ["mp4", "webm", "mov", "mkv", "avi", "m4v"]
	var converted: Array[String] = []
	for f in dir.get_files():
		var ext := f.get_extension().to_lower()
		if ext in raw_exts:
			var stem := f.get_basename()
			var src := ProjectSettings.globalize_path(VIDEO_DIR + "/" + f)
			var dst := ProjectSettings.globalize_path(VIDEO_DIR + "/" + stem + ".ogv")
			var out: Array = []
			var rc := OS.execute("ffmpeg", ["-y", "-loglevel", "error", "-i", src,
				"-q:v", "7", "-q:a", "4", "-vf", "scale=1280:-2", dst], out)
			# validate the conversion (a truncated source converts to junk):
			# ffprobe must see a theora video stream, else delete and skip
			var probe: Array = []
			var prc := OS.execute("ffprobe", ["-v", "error", "-select_streams", "v",
				"-show_entries", "stream=codec_name", "-of", "csv=p=0", dst], probe)
			var codec := "" if probe.is_empty() else String(probe[0]).strip_edges()
			if rc == 0 and prc == 0 and codec.contains("theora"):
				converted.append(f)
				print("[intro] converted ", f, " -> ", stem + ".ogv")
			else:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(VIDEO_DIR + "/" + stem + ".ogv"))
				push_warning("[intro] bad source " + f + " (no theora stream after convert) — skipped")
	# ALWAYS reconcile the manifest (prune entries whose files are gone,
	# add .ogv files that exist): a stale manifest silently skips the intro
	var ogvs: Array = []
	for f in dir.get_files():
		if f.get_extension().to_lower() == "ogv":
			ogvs.append(f)
	ogvs.sort()
	var mf_path := VIDEO_DIR + "/intros.json"
	var current: Array = []
	var mfile := FileAccess.open(mf_path, FileAccess.READ)
	if mfile != null:
		var parsed: Variant = JSON.parse_string(mfile.get_as_text())
		mfile = null
		if parsed is Array:
			current = parsed
	if current.size() != ogvs.size() or String(JSON.stringify(current)) != String(JSON.stringify(ogvs)):
		var w := FileAccess.open(mf_path, FileAccess.WRITE)
		if w != null:
			w.store_string(JSON.stringify(ogvs))
			w = null
		print("[intro] manifest reconciled: ", ogvs.size(), " clips")
	# invalidate the resource cache for the manifest so clip_list re-reads it
	ResourceLoader.load(mf_path, "", ResourceLoader.CACHE_MODE_IGNORE)

static func clip_list() -> Array:
	# manifest is the source of truth (works in editor AND exported PCKs)
	var out: Array = []
	var mf: Variant = load(VIDEO_DIR + "/intros.json")
	if mf is JSON and (mf as JSON).data is Array:
		for x in (mf as JSON).data:
			out.append(String(x))
	return out

func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("intro_video")
	var clips: Array = clip_list()
	clips.shuffle()  # random context clip each run
	var stream: VideoStream = null
	for c in clips:
		var s: Variant = load(VIDEO_DIR + "/" + String(c))
		if s is VideoStream:
			stream = s
			break
	if stream == null:
		_emit_done()
		return
	# black plate behind the video (letterboxing reads as cinema)
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	_player = VideoStreamPlayer.new()
	_player.stream = stream
	# centered 16:9 stage box; expand=true letterboxes the clip inside it
	# (VideoStream has no size query in 4.7 — the player handles aspect)
	var vp := get_viewport().get_visible_rect().size
	var box := Vector2(minf(vp.x, vp.y * (16.0 / 9.0)) * 0.92, vp.y * 0.92)
	_player.position = (vp - box) * 0.5
	_player.size = box
	_player.expand = true
	_player.autoplay = true
	_player.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_player)
	var hint := Label.new()
	hint.text = "press any key to skip"
	hint.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	hint.modulate = Color(1, 1, 1, 0.45)
	hint.add_theme_font_size_override("font_size", 16)
	add_child(hint)
	_player.finished.connect(_emit_done)
	# fail-safe: a corrupt/unplayable stream never fires `finished` — the
	# world would stay paused forever. Watchdog clears the intro instead.
	_deadline = Time.get_ticks_msec() + 2000
	set_process(true)

var _deadline := 0

func _process(_dt: float) -> void:
	if _done:
		return
	if _player != null and not _player.is_playing() \
			and Time.get_ticks_msec() > _deadline:
		push_warning("[intro] clip never started — skipping")
		_emit_done()

func _unhandled_input(event: InputEvent) -> void:
	if _done:
		return
	if event is InputEventKey or event is InputEventMouseButton:
		_emit_done()

func _emit_done() -> void:
	if _done:
		return
	_done = true
	emit_signal("finished")
	queue_free()
