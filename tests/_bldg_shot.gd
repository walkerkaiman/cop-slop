extends SceneTree
## Throwaway visual probe: street-level look at the building pool. Parks a
## free camera on a residential street near the city centre, looking down the
## block, and saves N shots at different headings. Run under xvfb (QUIET):
##   COPSLOP_QUIET=1 xvfb-run -a tools/Godot* --path . -s res://tests/_bldg_shot.gd
## env BLDG_SHOT_DIR (default /tmp) -> bldg_shot_<i>.png
var _frames := 0
var _scene: Node
var _cam: Camera3D
var _views: Array = []  # [pos, look_at]
var _shot := 0

func _init() -> void:
	var s: Node = load("res://scenes/synth.tscn").instantiate()
	get_root().add_child(s)
	_scene = s

func _process(_d: float) -> bool:
	_frames += 1
	if _frames == 150:
		# a junction near the centre, straight from the baked graph
		var f := FileAccess.open("res://data/cities/synth/road_graph.json", FileAccess.READ)
		var g: Dictionary = JSON.parse_string(f.get_as_text())
		var pts: Array = []
		var lo := Vector2(1e9, 1e9)
		var hi := Vector2(-1e9, -1e9)
		for k in g["nodes"]:
			var p: Array = g["nodes"][k]
			var v := Vector2(float(p[0]), float(p[1]))
			pts.append(v)
			lo = lo.min(v)
			hi = hi.max(v)
		var mid := (lo + hi) * 0.5
		pts.sort_custom(func(a, b): return a.distance_to(mid) < b.distance_to(mid))
		var j: Vector2 = pts[0]
		# four street-level views from just off the junction, one per heading,
		# plus one raised 3/4 view over a block
		for dir in [Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1)]:
			var eye := Vector3(j.x + dir.x * 6.0, 2.2, j.y + dir.y * 6.0)
			var at := Vector3(j.x + dir.x * 80.0 + dir.y * 14.0, 4.0, j.y + dir.y * 80.0 - dir.x * 14.0)
			_views.append([eye, at])
		_views.append([Vector3(j.x - 30.0, 38.0, j.y - 30.0), Vector3(j.x + 50.0, 0.0, j.y + 40.0)])
		_cam = Camera3D.new()
		_cam.fov = 62.0
		_cam.far = 2000.0
		get_root().add_child(_cam)
	if _cam != null and _shot < _views.size():
		var v: Array = _views[_shot]
		_cam.global_position = v[0]
		_cam.look_at(v[1], Vector3.UP)
		_cam.current = true
		if _frames >= 200 + _shot * 40 and (_frames - 200) % 40 == 39:
			var img := get_root().get_texture().get_image()
			var d := OS.get_environment("BLDG_SHOT_DIR")
			if d == "":
				d = "/tmp"
			var path := "%s/bldg_shot_%d.png" % [d, _shot]
			img.save_png(path)
			print("BLDG_SHOT saved ", path, " prims=", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
				" draws=", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				" fps=", Performance.get_monitor(Performance.TIME_FPS))
			_shot += 1
	if _cam != null and _shot >= _views.size():
		quit(0)
		return true
	return false
