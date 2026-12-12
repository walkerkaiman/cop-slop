extends SceneTree
const Main = preload("res://scripts/main.gd")
const Perks = preload("res://scripts/perk_tree.gd")
var failures := 0
func _init(): call_deferred("go")
func check(ok: bool, label: String):
	print("EGG ", "ok " if ok else "FAIL ", label)
	if not ok: failures += 1
func buy_all() -> void:
	var meta = preload("res://scripts/meta_state.gd").new()
	meta.load_save()
	meta.wallet = 99999
	for category in Perks.CATEGORIES:
		for perk in Perks.CATEGORIES[category]: meta.buy(perk)
	meta.save_now()
func boot(live: bool):
	Main._session_live = live
	var game = load("res://scenes/synth.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	for i in 20: await process_frame
	return game
func go():
	OS.unset_environment("COPSLOP_QUIET")
	# purchase 1: shop -> GO RACING reload
	buy_all()
	var g1 = await boot(true)
	check(g1.get_node_or_null("IntroVideo") != null and paused, "first unlock clip plays")
	g1.get_node("IntroVideo")._emit_done()
	await process_frame
	check(not paused, "clip finishes, game resumes")
	# same session reload: purchases kept, no repeat
	g1.queue_free()
	await process_frame
	var g2 = await boot(true)
	check(g2.get_node_or_null("IntroVideo") == null, "RUN AGAIN in the same session: no repeat")
	# session ends at the title, a NEW session buys again: clip returns
	g2.queue_free()
	await process_frame
	var g3 = await boot(false)
	check(g3._attract_boot and g3.meta.perks.is_empty() and g3.meta.caps_seen.is_empty(), "title wipes perks and unlock record")
	g3.queue_free()
	await process_frame
	buy_all()
	var g4 = await boot(true)
	check(g4.get_node_or_null("IntroVideo") != null and paused, "second session unlock clip plays again")
	print("EGGS ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
