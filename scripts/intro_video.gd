extends CanvasLayer
## Intro video: plays a random curated clip centered on a black screen
## before gameplay (and the music) starts — context for WHY you're running.
## Tree is paused while it plays; any key/click skips. Reads the manifest
## assets/video/intros/intros.json (DirAccess can't scan PCKs).

signal finished

const VIDEO_DIR := "res://assets/video/intros"
var _player: VideoStreamPlayer
var _done := false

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
	hint.text = "PRESS BUTTON TO SKIP"
	hint.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	hint.offset_left = -290
	hint.offset_top = -56
	hint.offset_right = -28
	hint.offset_bottom = -14
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.modulate = Color(1, 1, 1, 0.85)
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
	if (event.is_pressed() and (event is InputEventKey or event is InputEventMouseButton)) \
			or preload("res://scripts/cabinet.gd").confirm(event):
		get_viewport().set_input_as_handled()
		_emit_done()

func _emit_done() -> void:
	if _done:
		return
	_done = true
	emit_signal("finished")
	queue_free()
