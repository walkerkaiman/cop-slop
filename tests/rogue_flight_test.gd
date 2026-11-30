extends SceneTree
## CONTRACT TEST: FLIGHT88 is sustained airplane physics, not an impulse.
## Past 88 mph the car takes off and STAYS flying (no timer cut), steers its
## heading in the air, and only drops when the airspeed decays through the
## stall floor (off the throttle).
## Run: COPSLOP_QUIET=1 COPSLOP_CAPSTONE=flight88 \
##   tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . \
##     --script res://tests/rogue_flight_test.gd
## Expect: "ROGUE_FLIGHT_TEST PASS" + exit 0.

var _fails := 0
var _main = null

func _init() -> void:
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

	var ground: float = car.global_position.y

	# ---- 1. takeoff: forced 40 m/s on the road -> climbs past 3 m ----
	_hold(car, true)
	deadline = Time.get_ticks_msec() + 6000
	var flying := false
	while Time.get_ticks_msec() < deadline:
		await process_frame
		_force_40(car)
		if car.global_position.y > ground + 3.0 and bool(_main.get("_flight_on")):
			flying = true
			break
	_chk(flying, "flight88: takeoff past 88 mph, climbs >3 m")
	if not flying:
		_finish()
		return

	# ---- 2. SUSTAINED: airspeed held, throttle in -> still flying at t=12s,
	# still climbing, gravity cancelled (the old funnel died at 2.2 s) ----
	Input.action_press("throttle")
	var t0 := Time.get_ticks_msec()
	var h8 := 0.0
	var h12 := 0.0
	while Time.get_ticks_msec() - t0 < 12000:
		await process_frame
		_force_40(car)
		var el := (Time.get_ticks_msec() - t0) / 1000.0
		if el >= 8.0 and h8 == 0.0:
			h8 = car.global_position.y - ground
		if el >= 12.0:
			h12 = car.global_position.y - ground
	Input.action_release("throttle")
	_chk(bool(_main.get("_flight_on")),
		"flight88: still flying 12 s after takeoff (no timer cut)")
	_chk(h8 > 15.0 and h12 >= h8 - 1.0 and h12 > 40.0,
		"flight88: sustained flight under throttle (h8=%.1f h12=%.1f)" % [h8, h12])
	_chk(absf(float(car.gravity_scale)) < 0.01,
		"flight88: gravity cancelled in flight (plane, not ballistic)")

	# ---- 3. airborne steering: the wheel yaws the plane's heading ----
	var yaw0: float = (car as RigidBody3D).global_rotation.y
	Input.action_press("steer_right")
	var dead := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < dead:
		await process_frame
		_force_40(car)
	Input.action_release("steer_right")
	var dyaw := absf(wrapf(car.global_rotation.y - yaw0, -PI, PI))
	_chk(dyaw > 0.5, "flight88: steer turns the plane airborne (%.2f rad)" % dyaw)

	# ---- 4. engine-out: stop forcing speed -> drag stalls it -> settles ----
	dead = Time.get_ticks_msec() + 12000
	var settled := false
	while Time.get_ticks_msec() < dead:
		await process_frame
		if car.global_position.y < ground + 1.2:
			settled = true
			break
	_chk(settled, "flight88: off the throttle it stalls and settles (<=12 s)")
	_chk(not bool(_main.get("_flight_on")), "flight88: flight ended on the ground")
	_finish()

func _force_40(car) -> void:
	car.linear_velocity = (car as RigidBody3D).global_transform.basis.x * 40.0

func _hold(car, _on: bool) -> void:
	pass  # speed is forced directly; no input needed for the takeoff leg

func _chk(ok: bool, label: String) -> void:
	if ok:
		print("  ok ", label)
	else:
		_fails += 1
		print("  FAIL ", label)

func _finish() -> void:
	if _fails == 0:
		print("ROGUE_FLIGHT_TEST PASS")
		quit(0)
	else:
		print("ROGUE_FLIGHT_TEST FAIL(%d)" % _fails)
		quit(1)
