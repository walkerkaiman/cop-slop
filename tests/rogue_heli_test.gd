extends SceneTree
## HELICOPTER contract (police escalation pass) — the art team's
## police_helicopter.glb is an element of the stage ladder:
##   - spawns when the director reaches stage >= tuning.heli_stage
##   - tagged meta model_id = "police_helicopter", rotor spinning
##   - follows the player from above and PERIODICALLY SWOOPS close
##   - when the run is over (caught) it stops pursuing (no more swoops)
## Run: COPSLOP_QUIET=1 tools/Godot_v4.7.2-stable_linux.x86_64 --headless \
##        --path . --script res://tests/rogue_heli_test.gd
## Expect: "ROGUE_HELI_TEST PASS" + exit 0. (Stage ladder is fast-forwarded
## via COPSLOP_STAGE_TIME_SCALE so stage 2 lands in a few seconds.)

var _fails := 0

func _initialize() -> void:
	OS.set_environment("COPSLOP_STAGE_TIME_SCALE", "40")
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var deadline := Time.get_ticks_msec() + 25000
	while main.get("car") == null and Time.get_ticks_msec() < deadline:
		await process_frame
	if main.get("car") == null:
		print("  FAIL car never spawned")
		_finish()
		return
	var car: Node3D = main.get("car")

	# heli must arrive on its own once the ladder hits the heli stage
	var heli: Node3D = null
	deadline = Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < deadline and heli == null:
		await process_frame
		heli = tree_heli(main)
	_chk(heli != null, "heli spawns when the stage ladder reaches heli_stage")

	# rotor actually spins
	var rotor: Node3D = find_rotor(heli)
	_chk(rotor != null, "heli has a rotor node")
	if rotor != null:
		var a0: Vector3 = rotor.global_rotation
		var t := Time.get_ticks_msec() + 900
		while Time.get_ticks_msec() < t:
			await process_frame
		var moved: float = (rotor.global_rotation - a0).length()
		_chk(moved > 0.3, "rotor spins (delta %.2f rad)" % moved)

	# pursuit physics: follows from above AND swoops close at least once
	var min_d := 1e9
	var max_d := 0.0
	deadline = Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < deadline and heli != null and is_instance_valid(heli):
		await process_frame
		if heli == null or not is_instance_valid(heli):
			break
		var d: float = fxy(car, heli)
		min_d = minf(min_d, d)
		max_d = maxf(max_d, d)
	_chk(min_d < 12.0, "heli swoops close to the car (min horizontal %.1f m)" % min_d)
	_chk(max_d > 20.0, "heli pulls back out to a follow distance (max horizontal %.1f m)" % max_d)
	# pursuit happens IN THE AIR above the car
	if heli != null and is_instance_valid(heli):
		_chk(heli.global_position.y > car.global_position.y + 8.0,
			"heli fights from above (y delta %.1f m)" % (heli.global_position.y - car.global_position.y))

	# run-over contract: bust ends the pursuit, no more swoops
	main.call("_bust")
	await _sec(1.5)
	if heli != null and is_instance_valid(heli):
		_chk(bool(heli.get("_run_over")) == true, "bust sets the heli's run-over state")
		var grew := true
		var nd := fxy(car, heli)
		var t2 := Time.get_ticks_msec() + 4000
		while Time.get_ticks_msec() < t2:
			await process_frame
			if heli == null or not is_instance_valid(heli):
				break
			var d2: float = fxy(car, heli)
			if d2 < nd - 3.0:  # it must never re-close on the car
				grew = false
			nd = maxf(nd, d2)
		_chk(grew, "after the bust the heli never re-swoops")
	else:
		_chk(heli == null or not is_instance_valid(heli), "heli despawns on run-over (also acceptable)")

	_finish()

func fxy(car: Node3D, heli: Node3D) -> float:
	var a: Vector3 = car.global_position
	var b: Vector3 = heli.global_position
	return Vector2(b.x - a.x, b.z - a.z).length()

func tree_heli(main: Node) -> Node3D:
	for n in main.find_children("*", "Node3D", true, false):
		if n.get_meta("model_id", "") == "police_helicopter":
			return n
	return null

func find_rotor(heli: Node3D) -> Node3D:
	if heli == null:
		return null
	for c in heli.find_children("*", "Node3D", true, false):
		if "rotor" in String(c.name).to_lower():
			return c
	return null

func _sec(s: float) -> void:
	var t := Time.get_ticks_msec() + int(s * 1000.0)
	while Time.get_ticks_msec() < t:
		await process_frame

func _chk(ok: bool, label: String) -> void:
	print("  %s %s" % ["ok" if ok else "FAIL", label])
	if not ok:
		_fails += 1

func _finish() -> void:
	print("ROGUE_HELI_TEST ", "PASS" if _fails == 0 else "FAIL(%d)" % _fails)
	quit(0 if _fails == 0 else 1)
