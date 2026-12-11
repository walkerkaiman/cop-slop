extends SceneTree
## Building probe (throwaway). Two modes on the REAL synth city:
##  shots (default): 4 street-level views + 1 raised view at the junction
##    nearest the centre -> BLDG_SHOT_DIR/bldg_shot_<i>.png (+ prims/draws).
##  BLDG_PERF=1: a repeatable perf route — chase-cam poses (game camera
##    defaults, 3.5 m up, 7.5 m behind, looking down the street) at
##    BLDG_PERF_N (default 8) junctions spread over the city x 4 headings;
##    prints per-view prims and a summary line:
##      BLDG_PERF summary views=32 prims_med=.. prims_p90=.. draws_med=..
##  BLDG_NO_SHADOW=1 disables sun shadows (isolates the cascade cost).
##  BLDG_LOD_PX=<px> overrides the viewport mesh_lod_threshold (A/B).
## run: COPSLOP_QUIET=1 xvfb-run -a -s "-screen 0 1600x900x24" tools/Godot* \
##        --path . -s res://tests/_bldg_shot.gd
var _frames := 0
var _scene: Node
var _cam: Camera3D
var _views: Array = []  # [pos, look_at]
var _shot := 0
var _perf := false
var _prims: Array = []
var _draws: Array = []
var _gpu: Array = []  # ms, RenderingServer measured viewport GPU time
var _cpu: Array = []  # ms, render-thread CPU (culling, LOD, draw-list build)
const SETTLE := 12  # frames per perf view before sampling (LOD/occlusion settle)

func _init() -> void:
	_perf = OS.get_environment("BLDG_PERF") == "1"
	var s: Node = load("res://scenes/synth.tscn").instantiate()
	get_root().add_child(s)
	_scene = s

func _junctions() -> Array:
	var f := FileAccess.open("res://data/cities/synth/road_graph.json", FileAccess.READ)
	var g: Dictionary = JSON.parse_string(f.get_as_text())
	var pts: Array = []
	for k in g["nodes"]:
		var p: Array = g["nodes"][k]
		if float(p[2]) == 0.0:
			pts.append(Vector2(float(p[0]), float(p[1])))
	return pts

func _setup() -> void:
	var pts := _junctions()
	var lo := Vector2(1e9, 1e9)
	var hi := Vector2(-1e9, -1e9)
	for v: Vector2 in pts:
		lo = lo.min(v)
		hi = hi.max(v)
	var mid := (lo + hi) * 0.5
	var dirs := [Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1)]
	_cam = Camera3D.new()
	if _perf:
		# N junctions on an even grid over the city bbox (nearest real node)
		var n := int(OS.get_environment("BLDG_PERF_N")) if OS.has_environment("BLDG_PERF_N") else 8
		var cols := int(ceil(sqrt(float(n))))
		var rows := int(ceil(float(n) / float(cols)))
		for r in rows:
			for c in cols:
				var want := lo + (hi - lo) * Vector2((c + 0.5) / cols, (r + 0.5) / rows)
				pts.sort_custom(func(a, b): return a.distance_to(want) < b.distance_to(want))
				var j: Vector2 = pts[0]
				for d: Vector2 in dirs:
					var eye := Vector3(j.x - d.x * 7.5, 3.5, j.y - d.y * 7.5)
					var at := Vector3(j.x + d.x * 40.0, 1.0, j.y + d.y * 40.0)
					_views.append([eye, at])
		# camera left at Godot defaults, like main.gd's chase_cam
	else:
		pts.sort_custom(func(a, b): return a.distance_to(mid) < b.distance_to(mid))
		var j: Vector2 = pts[0]
		# four street-level views from just off the junction, one per heading,
		# plus one raised 3/4 view over a block
		for d: Vector2 in dirs:
			var eye := Vector3(j.x + d.x * 6.0, 2.2, j.y + d.y * 6.0)
			var at := Vector3(j.x + d.x * 80.0 + d.y * 14.0, 4.0, j.y + d.y * 80.0 - d.x * 14.0)
			_views.append([eye, at])
		_views.append([Vector3(j.x - 30.0, 38.0, j.y - 30.0), Vector3(j.x + 50.0, 0.0, j.y + 40.0)])
		_cam.fov = 62.0
		_cam.far = 2000.0
	if OS.has_environment("BLDG_LOD_PX"):  # A/B: viewport mesh LOD threshold
		get_root().mesh_lod_threshold = float(OS.get_environment("BLDG_LOD_PX"))
	if OS.get_environment("BLDG_NO_SHADOW") == "1":
		for l in get_root().find_children("*", "DirectionalLight3D", true, false):
			(l as DirectionalLight3D).shadow_enabled = false
	get_root().add_child(_cam)
	RenderingServer.viewport_set_measure_render_time(get_root().get_viewport_rid(), true)

func _process(_d: float) -> bool:
	_frames += 1
	if _frames == 150:
		_setup()
	if _cam == null:
		return false
	if _shot < _views.size():
		var v: Array = _views[_shot]
		_cam.global_position = v[0]
		_cam.look_at(v[1], Vector3.UP)
		_cam.current = true
		var per := SETTLE if _perf else 40
		if _frames >= 200 + _shot * per and (_frames - 200) % per == per - 1:
			var prims := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
			var draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
			var gpu := RenderingServer.viewport_get_measured_render_time_gpu(get_root().get_viewport_rid())
			_prims.append(prims)
			_draws.append(draws)
			var cpu := RenderingServer.viewport_get_measured_render_time_cpu(get_root().get_viewport_rid()) \
				+ RenderingServer.get_frame_setup_time_cpu()
			_gpu.append(gpu)
			_cpu.append(cpu)
			if _perf:
				print("BLDG_PERF view %d prims=%d draws=%d gpu_ms=%.2f cpu_ms=%.2f" % [_shot, prims, draws, gpu, cpu])
			else:
				var img := get_root().get_texture().get_image()
				var dir := OS.get_environment("BLDG_SHOT_DIR")
				if dir == "":
					dir = "/tmp"
				var path := "%s/bldg_shot_%d.png" % [dir, _shot]
				img.save_png(path)
				print("BLDG_SHOT saved ", path, " prims=", prims, " draws=", draws,
					" fps=", Performance.get_monitor(Performance.TIME_FPS))
			_shot += 1
	if _shot >= _views.size():
		if _perf:
			var p := _prims.duplicate()
			p.sort()
			var dr := _draws.duplicate()
			dr.sort()
			var gp := _gpu.duplicate()
			gp.sort()
			var cp := _cpu.duplicate()
			cp.sort()
			print("BLDG_PERF summary views=%d prims_med=%d prims_p90=%d prims_max=%d draws_med=%d gpu_ms_med=%.2f gpu_ms_p90=%.2f cpu_ms_med=%.2f cpu_ms_p90=%.2f" % [
				p.size(), p[p.size() / 2], p[int(p.size() * 0.9)], p[-1], dr[dr.size() / 2],
				gp[gp.size() / 2], gp[int(gp.size() * 0.9)], cp[cp.size() / 2], cp[int(cp.size() * 0.9)]])
		quit(0)
		return true
	return false
