extends SceneTree
## Monster-truck side-lock: no keyboard on the cabinet, so the game must self-right.
const Main = preload("res://scripts/main.gd")
const Perks = preload("res://scripts/perk_tree.gd")
var failures := 0
func _init(): call_deferred("go")
func check(ok: bool, label: String):
	print("SIDE ", "ok " if ok else "FAIL ", label)
	if not ok: failures += 1
func upright(c) -> bool: return c.global_basis.y.y > 0.85
func go():
	var meta = preload("res://scripts/meta_state.gd").new()
	meta.load_save()
	meta.wallet = 99999
	for category in Perks.CATEGORIES:
		for perk in Perks.CATEGORIES[category]: meta.buy(perk)
	meta.save_now()
	Main._session_live = true
	var game = load("res://scenes/synth.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	await physics_frame
	var car = game.car
	check(game._owns_capstone("monster_truck"), "monster truck stance on")
	for i in 120: await physics_frame
	for roll in [PI * 0.5, -PI * 0.5, PI]:
		var at = car.global_position
		car.global_basis = Basis(Vector3.RIGHT, roll) * Basis(Vector3.UP, car.global_rotation.y)
		car.global_position = at + Vector3.UP * 0.4
		car.linear_velocity = Vector3.ZERO
		car.angular_velocity = Vector3.ZERO
		var t := 0
		var ok := false
		for i in 60 * 6:
			await physics_frame
			t += 1
			if upright(car) and car.linear_velocity.length() < 4.0 and t > 20:
				ok = true
				break
		check(ok, "recovers from roll %d deg within 6 s (t=%.1f s, y.y=%.2f, y=%.2f)" % [roundi(rad_to_deg(roll)), t / 60.0, car.global_basis.y.y, car.global_position.y])
	var cond0: float = game.condition
	print("SIDE condition ", cond0)
	check(not game.caught, "run not ended by recovery")
	print("SIDE_LOCK ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
