extends SceneTree
## GHOST RUN contract test (roguelike design 03: 'Locked contract names') —
## ghost_run = ONE free box-in escape, special-cased in main.gd (the one perk
## that breaks the "all effects in perk_tree.gd" purity rule).
## Run: COPSLOP_QUIET=1 tools/Godot_v4.7.2-stable_linux.x86_64 --headless \
##        --path . --script res://tests/rogue_ghost_test.gd
## Expect: "ROGUE_GHOST_TEST PASS" + exit 0.

const MetaScript := preload("res://scripts/meta_state.gd")

var _fails := 0

func _initialize() -> void:
	# seed: ghost_run owned, nothing else (power of perks irrelevant here)
	var seed_f := FileAccess.open("user://meta_save.json", FileAccess.WRITE)
	seed_f.store_string("{\"wallet\":0,\"perks\":[\"ghost_run\"],\"runs\":0,\"best_survival\":0.0,\"version\":1}")
	seed_f = null

	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	var deadline := Time.get_ticks_msec() + 25000
	while main.get("car") == null and Time.get_ticks_msec() < deadline:
		await process_frame
	if main.get("car") == null:
		print("  FAIL car never spawned")
		_finish()
		return

	# first completed box-in: GHOST RUN must eat it — run NOT over
	main.call("_arrest")
	await _frames(5)
	_chk(bool(main.get("caught")) == false, "first arrest attempt -> ghost spent, run continues")
	_chk(is_zero_approx(float(main.get("box_timer"))), "box timer reset for the getaway")
	_chk(bool(main.get("_ghost_spent")) == true, "ghost flag consumed for this run")

	# second completed box-in: no ghost left -> BUSTED, run ends
	main.call("_arrest")
	await _frames(5)
	_chk(bool(main.get("caught")) == true, "second arrest attempt -> BUSTED, run over")

	# ghost does NOT carry across runs: fresh main, fresh save WITHOUT ghost
	seed_f = FileAccess.open("user://meta_save.json", FileAccess.WRITE)
	seed_f.store_string("{\"wallet\":0,\"perks\":[],\"runs\":1,\"best_survival\":1.0,\"version\":1}")
	seed_f = null
	var fresh = load("res://scenes/main.tscn").instantiate()
	# replacing the scene: swap by hand so reload helpers do not interfere
	root.remove_child(main)
	main.queue_free()
	root.add_child(fresh)
	current_scene = fresh
	deadline = Time.get_ticks_msec() + 25000
	while fresh.get("car") == null and Time.get_ticks_msec() < deadline:
		await process_frame
	if fresh.get("car") == null:
		print("  FAIL fresh main never spawned")
		_finish()
		return
	fresh.call("_arrest")
	await _frames(5)
	_chk(bool(fresh.get("caught")) == true, "no ghost owned -> arrest lands immediately")
	_finish()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _chk(ok: bool, label: String) -> void:
	print("  %s %s" % ["ok" if ok else "FAIL", label])
	if not ok:
		_fails += 1

func _finish() -> void:
	print("ROGUE_GHOST_TEST ", "PASS" if _fails == 0 else "FAIL(%d)" % _fails)
	quit(0 if _fails == 0 else 1)
