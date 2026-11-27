extends Node3D
## Traffic (decision 12): simple road-graph A* cars at/below speed limits.
## Obstacles, not enemies — they share the cop pathfinding system (same
## cop_car.gd with role="traffic", edge speed limits enforced) but never chase.

const CopScript := preload("res://scripts/cop_car.gd")

var graph: RefCounted
var player: VehicleBody3D
var tuning: Resource
var cars: Array = []
var enabled := true


func setup(player_car: VehicleBody3D, g: RefCounted) -> void:
	player = player_car
	graph = g


func freeze_all() -> void:
	enabled = false
	for c in cars:
		if is_instance_valid(c):
			c.freeze = true


func _physics_process(_dt: float) -> void:
	if not enabled or graph == null or player == null:
		return
	var i := cars.size() - 1
	while i >= 0:
		var c = cars[i]
		var gone: bool = not is_instance_valid(c) or c.dead
		if not gone:
			if c.global_position.distance_to(player.global_position) > float(tuning.traffic_despawn):
				gone = true
			elif not c.path.is_empty() and c.wp >= c.path.size() - 1:
				var end_k: String = c.path[c.path.size() - 1]
				if graph.pos(end_k).distance_to(c.global_position) < 15.0:
					gone = true  # reached its destination, done
		if gone:
			if is_instance_valid(c):
				c.queue_free()
			cars.remove_at(i)
		i -= 1
	var attempts := 0
	while cars.size() < int(tuning.traffic_count) and attempts < 6:
		attempts += 1
		_spawn()


func _spawn() -> void:
	var p := player.global_position
	var pk: String = graph.nearest(p, p.y)
	var comp := int(graph.comp_of.get(pk, -1))
	if comp < 0:
		return
	# spawn node on the player's component, mid-ring around them, same layer
	var spawn_k := ""
	var best_pen := 1e18
	for i in 60:
		var k: String = graph.random_key_in(comp)
		var n: Vector3 = graph.pos(k)
		var dx: float = n.x - p.x
		var dz: float = n.z - p.z
		var d := sqrt(dx * dx + dz * dz)
		if d < float(tuning.traffic_spawn_min) or d > float(tuning.traffic_spawn_max):
			continue
		var pen := absf(d - 0.5 * (float(tuning.traffic_spawn_min) + float(tuning.traffic_spawn_max)))
		if absf(n.y - p.y) > 3.0:
			pen += 1e5
		if pen < best_pen:
			best_pen = pen
			spawn_k = k
	if spawn_k == "":
		return
	# a driveable route 250-900 m long from the spawn node
	var path: Array = []
	var sp: Vector3 = graph.pos(spawn_k)
	for try in 4:
		var tk: String = graph.random_key_in(comp)
		var n: Vector3 = graph.pos(tk)
		var d := Vector2(n.x - sp.x, n.z - sp.z).length()
		if d < 250.0 or d > 900.0:
			continue
		var pt: Array = graph.astar(spawn_k, tk, 9000)
		if pt.size() >= 3:
			path = pt
			break
	if path.is_empty():
		return
	var c: RigidBody3D = CopScript.new()
	c.graph = graph
	c.role = "traffic"
	c.limit_factor = float(tuning.traffic_speed_factor)
	c.stuck_limit = 15.0
	c.path = path
	c.target_key = path[path.size() - 1]
	add_child(c)  # position must be set after entering the tree
	c.global_position = sp + Vector3.UP * 1.1
	var d0: Vector3 = graph.pos(path[1]) - graph.pos(path[0])
	c.rotation.y = atan2(-d0.x, -d0.z)
	cars.append(c)
