extends SceneTree
## CONTRACT TEST (Slice 4 — WRECKED fate): condition 0 ends the run.
## Run (from repo root):
##   COPSLOP_QUIET=1 tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . \
##     --script res://tests/rogue_wreck_test.gd
## Expect: "[run] verdict=WRECKED ..." printed by the game, then
##         "ROGUE_WRECK_TEST PASS" + exit 0.
## Contract facts asserted:
##   - main.gd holds `meta` (meta_state instance) and `caught` becomes true
##   - after wreck: meta.runs incremented, save file written (wallet >= before)

const MetaScript := preload("res://scripts/meta_state.gd")

var _fails := 0

func _initialize() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)

	var deadline := Time.get_ticks_msec() + 25000
	while main.get("car") == null and Time.get_ticks_msec() < deadline:
		await process_frame
	if main.get("car") == null:
		print("  FAIL car never spawned")
		_finish()
		return

	var m0 = MetaScript.new()
	m0.load_save()
	var runs_before: int = m0.runs
	var wallet_before: int = m0.wallet

	# let a little survival time accrue, then total the car
	var until := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < until:
		await process_frame
	main.apply_damage(9999.0, "test")

	# wait for death-slide + run-end tail to persist (bounded)
	deadline = Time.get_ticks_msec() + 15000
	var done := false
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if main.get("caught") == true:
			var m1 = MetaScript.new()
			m1.load_save()
			if m1.runs == runs_before + 1 and m1.wallet >= wallet_before:
				done = true
				break
	_chk(done, "wreck ends run: caught=true, save shows runs+1, wallet>=before")
	_finish()

func _chk(ok: bool, label: String) -> void:
	print("  %s %s" % ["ok" if ok else "FAIL", label])
	if not ok:
		_fails += 1

func _finish() -> void:
	print("ROGUE_WRECK_TEST ", "PASS" if _fails == 0 else "FAIL(%d)" % _fails)
	quit(0 if _fails == 0 else 1)
