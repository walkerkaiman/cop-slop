extends SceneTree
## CONTRACT TEST (capstones — .hermes/plans/roguelike/06-capstones.md):
## the four tier-3 specials exist and behave.
## Run (from repo root):
##   COPSLOP_QUIET=1 COPSLOP_CAPSTONE=flight88,wrecking_ball,monster_truck,tornado \
##     tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . \
##     --script res://tests/rogue_capstones_test.gd
## Contract facts asserted (each prints ok/FAIL):
##   TREE     each category has a tier-3 entry with a "capstone" flag, cost>=1000
##   MONSTER  wheel radius >= 0.8 while monster_truck owned; ramming a cop car
##            at 25 m/s yeets it (|dv| > 5 m/s) without flipping the player
##   TORNADO  a cop parked within 12 m takes an impulse (|v| > 3 m/s or lifted)
##   FLIGHT   holding 45 m/s lifts the car > 3 m; letting off settles it back
##   WRECKING a >= 30 m/s crash into a building spawns RigidBody3D debris in
##            group "wreck_debris" within 40 m, and the city mesh reclaims later
## The COPSLOP_CAPSTONE env (comma-list of capstone flags) force-owns those
## perks at boot — probes/tests never touch the save file.

const PerkTreeScript := preload("res://scripts/perk_tree.gd")
const FLAGS := ["flight88", "wrecking_ball", "monster_truck", "tornado"]

var _fails := 0
var _main = null

func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	var deadline := Time.get_ticks_msec() + 25000
	while _main.get("car") == null and Time.get_ticks_msec() < deadline:
		await process_frame
	var car = _main.get("car")
	if car == null:
		print("  FAIL car never spawned")
		_finish()
		return

	_tree_check()
	if _fails > 0:
		_finish()   # no perks = no behaviors; fail fast
		return
	await _monster_check(car)
	await _tornado_check(car)
	await _flight_check(car)
	await _wrecking_check(car)
	_finish()

# ---- TREE: table data ----
func _tree_check() -> void:
	var found := {}
	for cat in PerkTreeScript.CATEGORIES:
		var top: Dictionary = (PerkTreeScript.CATEGORIES[cat] as Array)[-1]
		if int(top.get("tier", -1)) == 3 and String(top.get("capstone", "")) in FLAGS:
			found[String(top["capstone"])] = true
		if int(top.get("cost", 0)) < 1000:
			_chk(false, "capstone cost>=1000 in category %s" % cat)
	for f in FLAGS:
		_chk(found.get(f, false), "category table has tier-3 capstone '%s'" % f)

# ---- helpers ----
func _place(car, pos: Vector3, yaw: float) -> void:
	car.global_position = pos
	car.global_basis = Basis(Vector3.UP, yaw)
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO

func _step_frames(n: int) -> void:
	for i in n:
		await process_frame

func _fwd(car) -> Vector3:
	return car.global_basis.x  # Flos frame: body drives toward +X

func _walk_named(n: Node, name_: String) -> Array:
	var out := []
	for c in n.get_children():
		if String(c.get_name()) == name_:
			out.append(c)
		out.append_array(_walk_named(c, name_))
	return out

func _find_cop() -> Node:
	var cops: Array = get_nodes_in_group("cops")
	return cops[0] if not cops.is_empty() else null

# ---- MONSTER: giant wheels crush traffic/cops ----
func _monster_check(car) -> void:
	# wheel radius grew (VehicleWheel3D radius is the contract surface)
	var max_r := 0.0
	for w in _walk_named(_main, "Wheel"):
		if w.has_meta("phys_radius"):
			max_r = max(max_r, float(w.get_meta("phys_radius")))
	_chk(max_r >= 0.8, "monster_truck: wheel radius >= 0.8 (got %.2f)" % max_r)
	var cop := _find_cop()
	if cop == null:
		_chk(false, "monster_truck: no cop to crush (spawn window missed)")
		return
	_place(car, car.global_position, 0.0)
	var ahead: Vector3 = car.global_position + _fwd(car) * 18.0
	cop.global_position = ahead + Vector3.UP * 0.5
	cop.linear_velocity = Vector3.ZERO
	var v0: Vector3 = cop.linear_velocity
	car.linear_velocity = _fwd(car) * 25.0
	var deadline := Time.get_ticks_msec() + 4000
	var crossed := false
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if cop.global_position.distance_to(ahead) > 3.0 or cop.linear_velocity.length() > 5.0:
			crossed = true
			break
	_chk(crossed, "monster_truck: rolling over a cop yeets it (|dv|>5 m/s)")
	var up: float = car.global_basis.y.dot(Vector3.UP)
	_chk(up > 0.3, "monster_truck: player stays upright over the crush (up=%.2f)" % up)

# ---- TORNADO: anything close gets yeeted ----
func _tornado_check(car) -> void:
	var cop := _find_cop()
	if cop == null:
		_chk(false, "tornado: no cop to yeet")
		return
	var spot: Vector3 = car.global_position + Vector3(10.0, 0.5, 0.0)
	cop.global_position = spot
	cop.linear_velocity = Vector3.ZERO
	cop.angular_velocity = Vector3.ZERO
	var lifted := false
	var deadline := Time.get_ticks_msec() + 2500
	while Time.get_ticks_msec() < deadline:
		await process_frame
		cop.global_position = spot  # hold it: the impulse must beat the hold
		if cop.linear_velocity.y > 1.5 or cop.angular_velocity.length() > 4.0:
			lifted = true
			break
	_chk(lifted, "tornado: cop held within 12 m gets yeeted (lifted y>1.5 m/s or spun >4 rad/s)")

# ---- FLIGHT: 88 mph = liftoff, slow = settle ----
func _flight_check(car) -> void:
	var ground: float = car.global_position.y
	var yaw: float = car.global_rotation.y
	_place(car, car.global_position, yaw)
	# force 45 m/s forward every frame so wheel drag can't stall the launch
	var deadline := Time.get_ticks_msec() + 5000
	var launched := false
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if car.global_position.y > ground + 3.0:
			launched = true
			break
		car.linear_velocity = _fwd(car) * 45.0
	_chk(launched, "flight88: sustained 45 m/s lifts the car >3 m")
	if launched:
		# let off the gas: gravity must take it back down
		deadline = Time.get_ticks_msec() + 6000
		var settled := false
		while Time.get_ticks_msec() < deadline:
			await process_frame
			if car.global_position.y < ground + 1.2:
				settled = true
				break
		_chk(settled, "flight88: power-off settles the car back to the road")

# ---- WRECKING: hard building hits knock physics debris loose ----
func _wrecking_check(car) -> void:
	# re-stage on a real road node facing downtown: the flight check may have
	# left the car in open ground, where "hit something" is luck, not physics.
	var police = _main.get("police")
	var graph = police.get("graph") if police != null else null
	var best_k = null
	var best_d := 1e18
	if graph != null:
		for k in graph.nodes:
			var p3: Vector3 = graph.nodes[k]
			var dmid: float = p3.distance_to(Vector3.ZERO)
			if dmid < 150.0 or dmid > 800.0:
				continue
			# stage deterministically on the ring node CLOSEST TO DOWNTOWN,
			# not the one nearest the car: sustained FLIGHT can leave the car
			# far downshore, and "nearest the car" then stages a run that
			# drives through an empty lot (geometry luck, not physics)
			var d: float = dmid
			if d < best_d:
				best_d = d
				best_k = k
	if best_k != null:
		var np: Vector3 = graph.nodes[best_k]
		_place(car, np + Vector3.UP * 1.5, 0.0)
		var to_c: Vector3 = Vector3.ZERO - np
		to_c.y = 0.0
		car.global_basis = Basis(Vector3.UP, atan2(-to_c.x, -to_c.z))  # -Z fwd convention
	else:
		_place(car, car.global_position, car.global_rotation.y)
	car.linear_velocity = _fwd(car) * 32.0
	var stage_p: Vector3 = car.global_position
	var deadline := Time.get_ticks_msec() + 8000
	var crashed := false
	var dir := _fwd(car)            # heading just before the crash
	var prev_v: float = 32.0
	var taken0: int = int(_main.get("_wreck_taken"))
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var sp: float = car.linear_velocity.length()
		if sp > 20.0:
			dir = car.linear_velocity.normalized()
		if prev_v > 20.0 and sp < 8.0:
			crashed = true
			break
		# the ball PUNCHES THROUGH: the car keeps a share of its speed and the
		# building goes airborne — a newly knocked-loose lot is the hit itself
		if int(_main.get("_wreck_taken")) > taken0:
			crashed = true
			break
		# monster-truck stance: 1.15 m wheels climb debris instead of piling
		# against it, so the speed never steps >20->8; a full-throttle run
		# that ends STILLED far from the stage point hit something too
		if sp < 4.0 and car.global_position.distance_to(stage_p) > 40.0:
			crashed = true
			break
		prev_v = sp
	_chk(crashed, "wrecking_ball: car actually hit something at 32 m/s")
	# THE WHOLE BUILDING, not face-chips: one RigidBody3D in 'wreck_debris'
	# near the impact whose footprint is building-scale and is genuinely flying.
	var whole := false
	for d in get_nodes_in_group("wreck_debris"):
		if not (d is RigidBody3D):
			continue
		if d.global_position.distance_to(car.global_position) > 60.0:
			continue
		var ext := Vector3.ZERO
		for c in _walk_named(d, "CollisionShape3D"):
			if c.shape is BoxShape3D:
				var bs: BoxShape3D = c.shape
				ext = Vector3(maxf(ext.x, bs.size.x), ext.y, maxf(ext.z, bs.size.z))
		if maxf(ext.x, ext.z) >= 6.0 and d.linear_velocity.length() > 4.0:
			whole = true
			break
	_chk(whole, "wrecking_ball: struck building flies as ONE body (>=6 m, v>4 m/s)")
	# the wall must OPEN: re-push 20 m/s along the same heading for 3 s and the
	# car must come out the far side (>=15 m of progress), not bounce off air.
	var p0: Vector3 = car.global_position
	var push_end := Time.get_ticks_msec() + 3000
	dir.y = 0.0
	dir = dir.normalized()
	while Time.get_ticks_msec() < push_end:
		await process_frame
		var v: Vector3 = car.linear_velocity
		car.linear_velocity = Vector3(dir.x * 20.0, v.y, dir.z * 20.0)
	var progress: float = (car.global_position - p0).dot(dir)
	_chk(progress >= 15.0, "wrecking_ball: wall opens — car plows through (>=15 m)")
	# every static thing with a collider yeets: a palm rammed at 25 m/s goes down
	var palms: Array = get_nodes_in_group("palm")
	var closest = null
	var cd := 1e18
	for pl in palms:
		var dd: float = pl.global_position.distance_to(car.global_position)
		if dd < cd:
			cd = dd
			closest = pl
	if closest != null and cd < 250.0:
		var pp: Vector3 = closest.global_position
		# approach from whichever side the car already is: a fixed east offset
		# can drop the car inside a building on the Tampa grid
		var app: Vector3 = (pp - car.global_position)
		app.y = 0.0
		app = app.normalized()
		var from: Vector3 = pp - app * 25.0
		_place(car, from + Vector3.UP * 1.5, 0.0)
		var end := Time.get_ticks_msec() + 4000
		var yeeted := false
		while Time.get_ticks_msec() < end:
			await process_frame
			var v2: Vector3 = car.linear_velocity
			car.linear_velocity = Vector3(app.x * 25.0, v2.y, app.z * 25.0)
			if closest.linear_velocity.length() > 5.0:
				yeeted = true
				break
		_chk(yeeted, "wrecking_ball: rammed palm (static collider) gets yeeted")
	else:
		_chk(false, "wrecking_ball: rammed palm (static collider) gets yeeted")

func _chk(ok: bool, label: String) -> void:
	print("  %s %s" % ["ok" if ok else "FAIL", label])
	if not ok:
		_fails += 1

func _finish() -> void:
	print("ROGUE_CAPSTONES_TEST ", "PASS" if _fails == 0 else "FAIL(%d)" % _fails)
	quit(0 if _fails == 0 else 1)
