extends Node
## Playlist music: plays every track in assets/audio/playlist/ in order,
## looping forever, surviving scene reloads (autoload). Ducks while the
## player is not driving: shop (ShopLayer), bust card (BustLayer),
## pause menu (PauseLayer) — audio keeps playing, just quieter.

const PLAYLIST_DIR := "res://assets/audio/playlist"
const FULL_DB := 0.0          # driving volume
const DUCK_DB := 0.0          # owner call: no ducking — music stays full everywhere
const DUCK_S := 0.6           # fade seconds

var _player: AudioStreamPlayer
var _stream_idx := 0
var _streams: Array[AudioStream] = []
var _ducked := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # keep playing under any pause
	_player = AudioStreamPlayer.new()
	_player.bus = "Master"
	add_child(_player)
	_load_playlist()
	if not _streams.is_empty():
		_play_current()

func _load_playlist() -> void:
	var dir := DirAccess.open(PLAYLIST_DIR)
	if dir == null:
		push_warning("music: no playlist dir " + PLAYLIST_DIR)
		return
	var all_files := dir.get_files()
	var files := PackedStringArray()
	for x in all_files:
		if x.get_extension().to_lower() in ["mp3", "ogg", "wav"] and not x.begins_with("."):
			files.append(x)
	files.sort()  # stable playlist order = filename order
	for fn in files:
		var s: AudioStream = load(PLAYLIST_DIR + "/" + fn)
		if s != null:
			_streams.append(s)
	print("[music] playlist loaded: ", _streams.size(), " tracks")

func _play_current() -> void:
	if _streams.is_empty():
		return
	_player.stream = _streams[_stream_idx]
	_player.volume_db = FULL_DB if not _ducked else DUCK_DB
	_player.play()

func _process(_dt: float) -> void:
	if _streams.is_empty():
		return
	# track finished -> next (wrap = playlist loop)
	if not _player.playing:
		_stream_idx = (_stream_idx + 1) % _streams.size()
		_play_current()
	# duck while an "not driving" overlay owns the screen
	var overlay := get_tree().current_scene
	var want_duck := false
	if overlay != null:
		for layer in ["ShopLayer", "BustLayer", "PauseLayer"]:
			if overlay.get_node_or_null(layer) != null:
				want_duck = true
				break
	if want_duck != _ducked:
		_ducked = want_duck
		var to := DUCK_DB if _ducked else FULL_DB
		var tw := create_tween()
		tw.tween_property(_player, "volume_db", to, DUCK_S)
