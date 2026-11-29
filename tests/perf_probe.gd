extends SceneTree
## perf_probe: sample Performance monitors while the REAL game city
## (synth.tscn) runs under the autopilot. Prints once a second.
## usage: COPSLOP_AUTO=1 xvfb-run ./tools/Godot... --path . -s res://tests/perf_probe.gd

var _frames := 0
var _perf
var _found := []

func _initialize() -> void:
	randomize()
	_perf = Engine.get_singleton("Performance")
	for pair in [
		["fps", Performance.TIME_FPS],
		["process_ms", Performance.TIME_PROCESS],
		["physics_ms", Performance.TIME_PHYSICS_PROCESS],
		["objs/frame", Performance.RENDER_TOTAL_OBJECTS_IN_FRAME],
		["prims/frame", Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME],
		["draws/frame", Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME],
		["vram_MB", Performance.RENDER_VIDEO_MEM_USED],
		["nodes", Performance.OBJECT_NODE_COUNT],
		["orphans", Performance.OBJECT_ORPHAN_NODE_COUNT],
		["phys_active", Performance.PHYSICS_3D_ACTIVE_OBJECTS],
		["phys_pairs", Performance.PHYSICS_3D_COLLISION_PAIRS],
		["pipe_compiles", Performance.PIPELINE_COMPILATIONS_DRAW],
	]:
		_found.append(pair)
	var ps: PackedScene = load("res://scenes/synth.tscn")
	var s := ps.instantiate()
	get_root().add_child(s)
	current_scene = s

func _process(_d: float) -> bool:
	_frames += 1
	if _frames % 120 == 0 and _perf != null:
		var out := "frame %d |" % _frames
		for pair in _found:
			out += " %s=%.1f" % [pair[0], _perf.get_monitor(pair[1])]
		print(out)
	return _frames >= 1200
