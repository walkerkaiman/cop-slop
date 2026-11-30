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
var _scene_id := 0  # last seen current_scene instance id -> detect new levels
var _started := false  # music starts when the DRIVING starts, not at launch

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # keep playing under any pause
	_player = AudioStreamPlayer.new()
	_player.bus = "Master"
	add_child(_player)
	_load_playlist()
	# NO autoplay here: _process starts the first track once the intro
	# video finishes (or right away when no intro plays).

func _load_playlist() -> void:
	var files := PackedStringArray()
	# PCK builds can't be directory-scanned (DirAccess lists nothing inside
	# an export package): the manifest committed next to the songs is the
	# source of truth; the directory scan stays as an editor-mode fallback.
	var mf: Variant = load(PLAYLIST_DIR + "/playlist.json")
	if mf is JSON and (mf as JSON).data is Array:
		for x in (mf as JSON).data:
			files.append(String(x))
	elif FileAccess.file_exists(PLAYLIST_DIR + "/playlist.json"):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PLAYLIST_DIR + "/playlist.json"))
		if parsed is Array:
			for x in parsed:
				files.append(String(x))
	else:
		var dir := DirAccess.open(PLAYLIST_DIR)
		if dir == null:
			push_warning("music: no playlist dir " + PLAYLIST_DIR)
			return
		var all_files := dir.get_files()
		for x in all_files:
			if x.get_extension().to_lower() in ["mp3", "ogg", "wav"] and not x.begins_with("."):
				files.append(x)
	files.sort()  # stable playlist order = filename order
	for fn in files:
		var s: AudioStream = load(PLAYLIST_DIR + "/" + fn)
		if s != null:
			_streams.append(s)
	print("[music] playlist loaded: ", _streams.size(), " tracks")

func _pick_random() -> void:
	# random song for the new level, never the one that just played
	if _streams.size() < 2:
		return
	var next := _stream_idx
	while next == _stream_idx:
		next = randi_range(0, _streams.size() - 1)
	_stream_idx = next
	_play_current()

func _play_current() -> void:
	if _streams.is_empty():
		return
	_player.stream = _streams[_stream_idx]
	_player.volume_db = FULL_DB if not _ducked else DUCK_DB
	_player.play()

func _process(_dt: float) -> void:
	if _streams.is_empty():
		return
	# NEW LEVEL = new current_scene instance: start a random song
	var scene := get_tree().current_scene
	if scene != null and scene.get_instance_id() != _scene_id:
		var first := _scene_id == 0
		_scene_id = scene.get_instance_id()
		if not first:  # boot keeps the startup track; every run shuffles
			_pick_random()
	# intro video owns the pre-roll: hold the music until the clip ends —
	# the first track starts when the driving starts, not at launch
	var intro_live := not get_tree().get_nodes_in_group("intro_video").is_empty()
	# the idle/attract title owns the audio too: the game starts SILENT and
	# the first keypress (which ends attract) also starts the playlist
	# scanned from ROOT, not current_scene: headless SceneTree probes add
	# main directly under root and must see the same silence
	var attract_live := get_tree().root.find_child("Attract", true, false) != null
	if intro_live or attract_live:
		_player.stream_paused = true
		return
	if not _started:
		_started = true
		_play_current()
	_player.stream_paused = false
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
