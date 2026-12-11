extends RigidBody3D
const ModelLibScript := preload("res://scripts/model_lib.gd")
const Layers := preload("res://scripts/collision_layers.gd")
## Road-locked pawn: drives A* waypoints with impulse steering (road-locked
## per design; comedic crashes are fine, falling off the world gets recycled).
## role "pursuer"/"cutter" = police (chase the player); role "traffic" =
## ordinary car obeying road-graph edge speed limits (decision 12 shares this
## exact pathfinding system with the cops).

var graph: RefCounted
var role := "pursuer"
var target_key := ""
var target_pos := Vector3.ZERO  # pursuers: raw predicted player point
var path: Array = []
var wp := 0
var hold := false        # cutter parked across the road
var dead := false        # director recycles
var speed_cap := 46.0
var stuck_limit := 5.0   # s of immobility before the director recycles us
var limit_factor := 0.0  # >0 (traffic): cap = graph edge speed limit * factor
var park_slot := 0       # pursuers: bearing ring around the target so two
						 # cops never queue behind each other into one wall
var _edge_speeds: PackedFloat32Array = []

var _resample := 0.0
var _stuck := 0.0
var _sink := 0.0
var _flash_t := 0.0
var _lamp_r: MeshInstance3D
var _lamp_b: MeshInstance3D
var _ko := 0.0           # >0: knocked out by a capstone (tornado/crush), s left

## Out of the chase: a tornado threw it or a monster truck flattened it. Drops
## out of the "cops" group at once (a wreck tumbling past the player must not
## count toward a box-in), lamps die, AI stops — the body keeps its physics so
## it lands where it was thrown — then it is recycled like any dead cop.
func knock_out(seconds: float) -> void:
	if dead:
		return
	if _ko <= 0.0 and is_in_group("cops"):
		remove_from_group("cops")
	_ko = maxf(_ko, seconds)
	angular_damp = 0.4  # let it tumble; the chase damping is a driving aid
	if _lamp_r:
		_lamp_r.visible = false
	if _lamp_b:
		_lamp_b.visible = false

func is_knocked_out() -> bool:
	return _ko > 0.0


func _ready() -> void:
	# Collision layers: 1 = world+player, 2 = cops, 4 = traffic. 64 = a building
	# the WRECKING BALL has just taken: the chase still eats it, the player does
	# not (scripts/collision_layers.gd).
	# Pursuers drive THROUGH civilian traffic (chase comedy + it kills the
	# wedge-death respawn loop that kept the box-in net from ever closing);
	# traffic cars never get shoved around by cops.
	if role == "traffic":
		collision_layer = Layers.TRAFFIC
		collision_mask = Layers.WORLD | Layers.TRAFFIC | Layers.OPEN_WALL
	else:
		collision_layer = Layers.COPS
		collision_mask = Layers.WORLD | Layers.COPS | Layers.OPEN_WALL
	add_to_group("carpool")  # cops + traffic share separation forces
	if role != "traffic":
		add_to_group("cops")  # box-in / HUD counts only this group
	mass = 1800.0
	continuous_cd = true
	can_sleep = false
	angular_damp = 2.0
	# Art pass: the greybox BoxMesh is replaced by an art team GLB. Traffic
	# cars get a random sedan/pickup/van; cops get an interceptor (or SUV ~30%).
	# The collision box shape below stays EXACTLY as before.
	var vis_id := "traffic_sedan"
	if role == "traffic":
		var _roll: Array = ["traffic_sedan", "traffic_pickup", "traffic_van"]
		vis_id = _roll[int(randf() * 3.0)]
	else:
		vis_id = "cop_suv" if randf() < 0.3 else "cop_interceptor"
	var mi := ModelLibScript.attach(self, vis_id)
	if mi != null:
		# model ground origin must sit on the box's support plane (the
		# collision box bottom is 0.45 under the body origin) so the wheels
		# touch the road instead of floating 0.45 m up.
		mi.position = Vector3(0.0, -0.45, 0.0)
	if mi == null:
		# fail soft to the greybox primitive
		var fallback := BoxMesh.new()
		fallback.size = Vector3(2.0, 0.9, 4.4)
		var fmi := MeshInstance3D.new()
		var mat := StandardMaterial3D.new()
		if role == "traffic":
			var g := randf() * 0.5 + 0.2
			mat.albedo_color = Color(g * 1.1, g, g * 0.9)
		else:
			mat.albedo_color = Color(0.92, 0.92, 0.95)
		fmi.mesh = fallback
		fmi.material_override = mat
		add_child(fmi)
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.0, 0.9, 4.4)
	col.shape = box
	add_child(col)
	if role == "traffic":
		return
	# Art pass: the cop sits inside the car — a cop_pawn driver model (scaled to
	# fit the cabin) replaces the empty cockpit. No collision shape, so physics
	# is untouched; this also keeps a tagged cop figure in the tree during normal
	# chase play (the setpiece reuses the same glb on foot later).
	var _driver := ModelLibScript.attach(self, "cop_pawn")
	if _driver != null:
		_driver.scale = Vector3.ONE * 0.5
		_driver.position = Vector3(-0.42, 0.34, 0.18)
		_driver.rotation.y = PI
	# Cop livery lives in the glb; the gameplay light source is kept: the two
	# emissive red/blue chase lamps sit on top of the cop visual.
	_lamp_r = _make_lamp(Color(1.0, 0.1, 0.1), Vector3(-0.45, 0.62, 0.0))
	_lamp_b = _make_lamp(Color(0.1, 0.3, 1.0), Vector3(0.45, 0.62, 0.0))


func _make_lamp(c: Color, p: Vector3) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = Vector3(0.5, 0.18, 0.4)
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.position = p
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	mat.emission_enabled = true
	mat.emission = c
	mat.emission_energy_multiplier = 3.0
	mi.material_override = mat
	add_child(mi)
	return mi


func _park_point() -> Vector3:
	# per-slot bearing on a 7 m ring around the predicted target point
	var ang := float(park_slot % 4) * (PI / 2.0) + float(park_slot / 4) * 0.9
	return target_pos + Vector3(cos(ang), 0.0, sin(ang)) * 7.0


func _physics_process(dt: float) -> void:
	if dead:
		return
	if _ko > 0.0:
		_ko -= dt
		if _ko <= 0.0:
			dead = true  # director recycles it next tick
		return
	_flash_t += dt
	var on := fmod(_flash_t, 0.9) < 0.45
	if _lamp_r:
		_lamp_r.visible = on
	if _lamp_b:
		_lamp_b.visible = not on
	if graph == null:
		return
	if global_position.y < -8.0:
		dead = true
		return
	# greybox Tampa has sidewalk dips that swallow cars (y drifts 0.6 -> 0.45,
	# traction dies). A sunk pursuer re-seats on the nearest road node after a
	# beat — visible "back on the road" hop beats dying and respawning 300 m out.
	if role == "pursuer" and global_position.y < 0.5:
		_sink += dt
		if _sink > 2.0:
			_sink = 0.0
			var rk: String = graph.nearest(global_position, global_position.y + 1.0)
			var rp: Vector3 = graph.pos(rk)
			global_position = Vector3(rp.x, 1.2, rp.z)
			linear_velocity = Vector3.ZERO
			angular_velocity = Vector3.ZERO
	else:
		_sink = 0.0
	_resample -= dt
	if _resample <= 0.0:
		_resample = 1.6 + randf() * 0.6
		_replan()
	# stuck watchdog (crashes are comedy; permanent wedging is not)
	var spd := Vector2(linear_velocity.x, linear_velocity.z).length()
	if spd < 1.0 and not hold:
		if role == "pursuer" and target_pos != Vector3.ZERO \
				and global_position.distance_to(target_pos) < 30.0 \
				and get_contact_count() > 0:
			_stuck = 0.0  # a cop parked at the box IS the box — watchdog off
			# zero contacts in that pocket = SUNK off the road mesh (sidewalk
			# dip); hopping just buries it deeper — let the watchdog recycle.
		else:
			_stuck += dt
			if _stuck > stuck_limit:
				if OS.has_environment("COPSLOP_DEBUG"):
					var nk: String = graph.nearest(global_position, global_position.y)
					var nd := global_position.distance_to(graph.pos(nk))
					print("[cop] DIED role=%s d=%.0f pos=(%.0f,%.0f,%.0f) nearest_node=%.1f_m" % [
						role, global_position.distance_to(target_pos),
						global_position.x, global_position.y, global_position.z, nd])
				dead = true
				return
	else:
		_stuck = 0.0
	# Direct aim at the raw target point, used in two cases: inside 25 m
	# (last hop — nodes sit street-center while the player sits ~20 m off,
	# A* alone never closes the box radius) and whenever the A* path is
	# spent (a cop that stops dead gets eaten by the stuck watchdog and
	# respawned 320 m away: the net could never thicken). Waypoint aiming
	# also advances past nodes the cop is already standing on.
	var near := role == "pursuer" and target_pos != Vector3.ZERO \
			and global_position.distance_to(target_pos) < 40.0
	if not path.is_empty():
		# skip passed waypoints
		while wp < path.size() - 1:
			var p: Vector3 = graph.pos(path[wp])
			var dx: float = global_position.x - p.x
			var dz: float = global_position.z - p.z
			if sqrt(dx * dx + dz * dz) < 10.0:
				wp += 1
			else:
				break
	var path_used := false
	var dir: Vector3
	if not near and not path.is_empty():
		var look_i := wp + 1
		while look_i < path.size() \
				and global_position.distance_to(graph.pos(path[look_i])) < 1.5:
			look_i += 1
		if look_i < path.size():
			var to: Vector3 = graph.pos(path[look_i]) - global_position
			to.y = 0.0
			dir = to.normalized()
			path_used = true
	if not path_used:
		if role != "pursuer" or target_pos == Vector3.ZERO:
			return
		if near:
			var to_p := _park_point() - global_position
			to_p.y = 0.0
			if to_p.length() < 1.0:
				return
			dir = to_p.normalized()
		else:
			# path spent but still far: crawling cross-block rams buildings
			# (watchdog autopsy: dead pursuers stand 19-35 m off any node).
			if path.is_empty():
				# A* gave up. A 1.5 km cross-map query on a 14k-node graph blows
				# the iteration cap, and re-planning every frame on a result that
				# cannot change costs ~50 ms per cop: nine pursuers took the fixed
				# step from 60 Hz to ~3 Hz (watchdog autopsy: the whole chase runs in
				# slow motion the moment the player outruns the graph). Back off and
				# keep driving on what we have.
				_resample = 1.6 + randf() * 0.6
				return
			_resample = 0.0
			if path.size() < 2:
				# cop node == target node: same road segment — going
				# straight at the player IS staying on the road
				var same: Vector3 = target_pos - global_position
				same.y = 0.0
				if same.length() < 1.0:
					return
				dir = same.normalized()
			else:
				var last: Vector3 = graph.pos(path[path.size() - 1])
				var to_l := last - global_position
				to_l.y = 0.0
				if to_l.length() < 1.0:
					return
				dir = to_l.normalized()
	var cap := speed_cap
	if limit_factor > 0.0 and not _edge_speeds.is_empty():
		# obey the road-graph speed limit on the current edge (traffic)
		var idx := clampi(wp, 0, _edge_speeds.size() - 1)
		cap = minf(cap, _edge_speeds[idx] * limit_factor)
	if near:
		cap = minf(cap, 9.0)  # arrive under control: box in, not ram
		# park INSIDE the box (15 m radius in main.gd): hold on <10 m,
		# release only past 16 m so parked cops always count for box-in.
		# aim at a per-slot bearing on a 7 m ring — one cop at the player's
		# nose and one wedged behind it is ONE cop, not a box.
		var d_t := global_position.distance_to(_park_point())
		if d_t < 5.0:
			hold = true
		elif d_t > 9.0:
			hold = false
	if OS.has_environment("COPSLOP_DEBUG") and Engine.get_physics_frames() % 240 == 0:
		print("[cop] role=%s d=%.1f direct=%s spd=%.1f wp=%d/%d hold=%s stuck=%.1f" % [
			role, global_position.distance_to(target_pos), str(not path_used),
			sqrt(linear_velocity.x * linear_velocity.x + linear_velocity.z * linear_velocity.z),
			wp, path.size(), str(hold), _stuck])
	var desired := dir * (0.0 if hold else cap)
	var v := linear_velocity
	var err := desired - Vector3(v.x, 0.0, v.y)
	# separation: steering-level push against clusters (decision 6);
	# cops AND traffic push each other, the player is not in this group
	for o in get_tree().get_nodes_in_group("carpool"):
		if o == self or not (o is RigidBody3D):
			continue
		if role != "traffic" and str(o.get("role")) == "traffic":
			continue  # cops bore through civilians: no push, on collision OR separation
		var d := global_position - (o as RigidBody3D).global_position
		var dl := Vector2(d.x, d.z).length()
		if dl < 9.0 and dl > 0.01:
			err += (Vector3(d.x, 0.0, d.z) / dl) * (9.0 - dl) * 1.5
	# clamp accel, impulse-drive
	var max_dv := 18.0 * dt
	if err.length() > max_dv:
		err = err.normalized() * max_dv
	apply_impulse(err * mass)
	# yaw follows the drive direction
	var want_yaw := atan2(-dir.x, -dir.z)
	var cur_yaw := global_transform.basis.get_euler().y
	var yaw_err := wrapf(want_yaw - cur_yaw, -PI, PI)
	angular_velocity = Vector3(0.0, clampf(yaw_err * 3.0, -2.4, 2.4), 0.0)


func _replan() -> void:
	if target_key == "" or graph == null:
		return
	var from_k: String = graph.nearest(global_position, global_position.y)
	path = graph.astar(from_k, target_key, 9000)
	wp = 0
	if limit_factor > 0.0:
		_build_edge_speeds()
	if role == "cutter":
		hold = graph.nodes.has(target_key) \
			and (graph.pos(target_key) as Vector3).distance_to(global_position) < 28.0


## Parallel array of the posted speed (m/s) for each path segment.
func _build_edge_speeds() -> void:
	_edge_speeds.resize(maxi(path.size() - 1, 0))
	for i in path.size() - 1:
		var spd := 11.2
		for e in graph.adj.get(path[i], []):
			if e["to"] == path[i + 1]:
				spd = float(e["speed"])
				break
		_edge_speeds[i] = spd
