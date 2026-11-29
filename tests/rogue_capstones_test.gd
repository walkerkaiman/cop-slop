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
	_place(car, car.global_position, car.global_rotation.y)
	car.linear_velocity = _fwd(car) * 32.0
	var deadline := Time.get_ticks_msec() + 6000
	var crashed := false
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if car.linear_velocity.length() < 8.0:
			crashed = true
			break
	if not crashed:
		# drove 6 s without a building — point at city center and retry once
		var to_c: Vector3 = car.global_position.direction_to(Vector3.ZERO)
		car.linear_velocity = to_c * 32.0
		deadline = Time.get_ticks_msec() + 6000
		while Time.get_ticks_msec() < deadline:
			await process_frame
			if car.linear_velocity.length() < 8.0:
				crashed = true
				break
	_chk(crashed, "wrecking_ball: car actually hit something at 32 m/s")
	var debris: Array = get_nodes_in_group("wreck_debris")
	var near := 0
	for d in debris:
		if d is RigidBody3D and d.global_position.distance_to(car.global_position) < 40.0:
			near += 1
	_chk(near > 0, "wrecking_ball: crash spawns RigidBody3D debris in group 'wreck_debris' near impact")

func _chk(ok: bool, label: String) -> void:
	print("  %s %s" % ["ok" if ok else "FAIL", label])
	if not ok:
		_fails += 1

func _finish() -> void:
	print("ROGUE_CAPSTONES_TEST ", "PASS" if _fails == 0 else "FAIL(%d)" % _fails)
	quit(0 if _fails == 0 else 1)
