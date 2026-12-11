extends SceneTree
## Capstone showcase probe (rendered, xvfb): stages ONE capstone in the synth
## city and saves a frame sequence so the effect can be judged by eye.
##   SHOW=tornado|flight|wreck|monster  OUT=<dir>  [EVERY=6] [COUNT=24]
## Run with COPSLOP_QUIET=1 COPSLOP_NO_LLM=1 COPSLOP_CAPSTONE=<flag>.
var _main = null
var _f := 0
var _stage_f := -1
var _shots := 0
var _show := "tornado"
var _out := "/tmp/cs_show"
var _every := 6
var _count := 24
var _graph = null
var _cops: Array = []

func _init() -> void:
	_show = OS.get_environment("SHOW") if OS.has_environment("SHOW") else "tornado"
	_out = OS.get_environment("OUT") if OS.has_environment("OUT") else _out
	_every = int(OS.get_environment("EVERY")) if OS.has_environment("EVERY") else 6
	_count = int(OS.get_environment("COUNT")) if OS.has_environment("COUNT") else 24
	DirAccess.make_dir_recursive_absolute(_out)
	_main = load("res://scenes/synth.tscn").instantiate()
	root.add_child(_main)
	process_frame.connect(_tick)

func _yaw_for(dir: Vector3) -> float:
	return atan2(-dir.z, dir.x)  # Flos frame: body +X forward

func _place(car: RigidBody3D, pos: Vector3, dir: Vector3, speed: float) -> void:
	car.global_position = pos
	car.global_basis = Basis(Vector3.UP, _yaw_for(dir))
	car.linear_velocity = dir * speed
	car.angular_velocity = Vector3.ZERO

## Longest straight run in the graph: [start, dir, length]
func _long_edge() -> Array:
	var best := []
	var best_l := 0.0
	for k in _graph.adj:
		var a: Vector3 = _graph.nodes[k]
		for e in _graph.adj[k]:
			var kb = e["to"]
			if not _graph.nodes.has(kb):
				continue
			var b: Vector3 = _graph.nodes[kb]
			var l := Vector2(b.x - a.x, b.z - a.z).length()
			if l > best_l and absf(a.y) < 0.5 and absf(b.y) < 0.5:
				best_l = l
				var d := b - a
				d.y = 0.0
				best = [a, d.normalized(), l]
	return best

func _stage() -> void:
	var car: RigidBody3D = _main.get("car")
	var police = _main.get("police")
	_graph = police.get("graph") if police != null else null
	var e := _long_edge()
	var dir: Vector3 = e[1]
	# 40 m down the edge: clear of the junction props (palms at the corners)
	var start: Vector3 = e[0] + dir * 40.0 + Vector3.UP * 1.3
	print("[show] %s edge len=%.0f" % [_show, float(e[2])])
	match _show:
		"tornado":
			_place(car, start, dir, 22.0)
			_main.call("_auto_act", "throttle", true)
			var cops: Array = get_nodes_in_group("carpool")
			var i := 0
			for c in cops:
				if i >= 5:
					break
				var off := dir * (14.0 + 6.0 * i) + Vector3.UP.cross(dir) * (4.0 if i % 2 == 0 else -4.0)
				(c as RigidBody3D).global_position = start + off + Vector3.UP * 0.2
				(c as RigidBody3D).linear_velocity = dir * 8.0
				i += 1
		"flight":
			_place(car, start, dir, 41.0)
			_main.call("_auto_act", "throttle", true)
		"monster":
			_place(car, start, dir, 24.0)
			_main.call("_auto_act", "throttle", true)
			var cops2: Array = get_nodes_in_group("cops")
			for j in mini(2, cops2.size()):
				var c2 := cops2[j] as RigidBody3D
				c2.set_physics_process(false)  # parked across the lane, AI off
				c2.global_position = start + dir * (20.0 + 10.0 * j) + Vector3.UP * 0.3
				c2.global_basis = Basis(Vector3.UP, atan2(dir.x, dir.z) + PI / 2.0)
				c2.linear_velocity = Vector3.ZERO
		"wreck":
			# aim at the nearest building box off the start node
			var cw = _main.get("city_world")
			var best_c := Vector3.ZERO
			var best_d := 1e9
			for r in (cw.get("_ring_shape") as Dictionary).keys():
				var bx: AABB = cw.wreck_box(r)
				var dd := bx.get_center().distance_to(start)
				if dd > 35.0 and dd < best_d:
					best_d = dd
					best_c = bx.get_center()
			var to := best_c - start
			to.y = 0.0
			var d2 := to.normalized()
			var p0 := best_c - d2 * 38.0
			p0.y = start.y
			_place(car, p0, d2, 32.0)
			_main.call("_auto_act", "throttle", true)
			print("[show] target building at %s (%.0f m)" % [str(best_c), best_d])

func _tick() -> void:
	_f += 1
	var car = _main.get("car")
	if car == null:
		return
	if _stage_f < 0 and _f > 90:
		_stage()
		_stage_f = _f
		return
	if _stage_f < 0:
		return
	var since := _f - _stage_f
	if _show == "flight" and since > 200 and since < 206:
		_main.call("_auto_act", "throttle", false)  # let go: glide in to land
	if _show == "flight" and since < 200:
		var v: Vector3 = car.linear_velocity
		if v.length() < 44.0 and not bool(_main.get("_flight_on")):
			car.linear_velocity = car.global_basis.x * 44.0
		if since > 60 and since < 160:
			_main.call("_auto_act", "steer_right", since < 110)
	if since % _every == 0 and _shots < _count:
		var img := root.get_texture().get_image()
		img.save_png("%s/f_%04d.png" % [_out, since])
		_shots += 1
		print("[show] shot %d f=%d pos=%s v=%.1f" % [_shots, since, str(car.global_position), car.linear_velocity.length()])
	if _shots >= _count:
		quit(0)
