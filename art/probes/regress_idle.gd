extends SceneTree
## Walk-away timer: an abandoned run (or shop) must fall back to the title.
const Main = preload("res://scripts/main.gd")
var failures := 0
func _init(): call_deferred("go")
func check(ok: bool, label: String):
	print("IDLE ", "ok " if ok else "FAIL ", label)
	if not ok: failures += 1
func boot() -> Node:
	Main._session_live = true
	var game = load("res://scenes/synth.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	for i in 10: await process_frame
	game.get_node("PauseLayer").idle_seconds = 0.6
	return game
func wait(sec: float) -> void:
	await create_timer(sec, true, false, true).timeout
	await process_frame
func go():
	OS.unset_environment("COPSLOP_AUTO")
	var meta = preload("res://scripts/meta_state.gd").new()
	meta.load_save()
	meta.wallet = 500
	meta.save_now()
	# A. abandoned mid-run
	var game = await boot()
	check(game.car != null and not game.caught, "mid-run, car live")
	await wait(1.6)
	check(current_scene != game and current_scene._attract_boot, "abandoned run returns to the title")
	check(current_scene.meta.wallet == 0, "walk-away wipes the session")
	# B. a held stick is not idle
	game = await boot()
	Input.action_press("throttle")
	await wait(1.6)
	check(current_scene == game, "held throttle keeps the run alive")
	Input.action_release("throttle")
	# C. the shop is abandoned too
	game._bust()
	await process_frame
	game.meta.wallet = 500
	game._open_shop()
	await process_frame
	game.get_node("PauseLayer").idle_seconds = 0.6
	check(game.get_node_or_null("ShopLayer") != null, "shop open")
	await wait(1.6)
	check(current_scene != game and current_scene._attract_boot and not paused, "abandoned shop returns to the title")
	print("IDLE_RESET ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
