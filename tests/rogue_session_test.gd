extends SceneTree
## CONTRACT TEST (owner call 2026-12-10): reaching the intro/idle screen starts
## a FRESH session — purchased power-ups and the wallet are reset — while the
## reloads INSIDE a session (RUN AGAIN / restart) keep what was just bought.
## Run (NO COPSLOP_QUIET: the boot title is quiet-gated):
##   COPSLOP_NO_LLM=1 tools/Godot_v4.7.2-stable_linux.x86_64 --headless \
##     --path . --script res://tests/rogue_session_test.gd
## The user's real save is backed up first and restored at the end.

const MetaScript := preload("res://scripts/meta_state.gd")
const MainScript := preload("res://scripts/main.gd")
const SAVE := "user://meta_save.json"

var _fails := 0
var _backup := ""
var _had_save := false

func _init() -> void:
	_had_save = FileAccess.file_exists(SAVE)
	if _had_save:
		_backup = FileAccess.get_file_as_string(SAVE)
	# a previous session bought things
	var m0 = MetaScript.new()
	m0.load_save()
	m0.wallet = 500
	m0.perks = {"v8_swap": true, "monster_truck": true}
	m0.save_now()

	# A: a launch lands on the intro title -> fresh session, on disk too
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(20)
	_chk(bool(main.get("_attract_on")), "launch boots on the intro title")
	var meta = main.get("meta")
	_chk((meta.perks as Dictionary).is_empty(), "intro title clears purchased power-ups")
	_chk(int(meta.wallet) == 0, "intro title clears the wallet")
	var disk = MetaScript.new()
	disk.load_save()
	_chk((disk.perks as Dictionary).is_empty() and int(disk.wallet) == 0,
		"the reset is saved (a quit on the title can't resurrect it)")
	_chk(not bool(main.get("_test_perks_on")), "no test-mode grant of every perk")

	# B: the first key starts the session; a purchase then RUN AGAIN keeps it
	main.call("_end_attract")
	await _frames(10)
	_chk(bool(MainScript._session_live), "first key starts a live session")
	meta.perks["v8_swap"] = true
	meta.wallet = 120
	meta.save_now()
	main.queue_free()
	await _frames(5)
	var again = load("res://scenes/main.tscn").instantiate()
	root.add_child(again)
	await _frames(20)
	_chk(not bool(again.get("_attract_on")) and again.get("car") != null,
		"RUN AGAIN reload skips the title and drives")
	_chk(bool((again.get("meta").perks as Dictionary).get("v8_swap", false)),
		"purchases survive RUN AGAIN inside the session")

	# C: the idle screen resets the session again
	again.set("caught", true)
	again.call("_begin_attract")
	await _frames(5)
	_chk((again.get("meta").perks as Dictionary).is_empty()
		and int(again.get("meta").wallet) == 0, "idle screen clears power-ups + wallet")
	_chk(not bool(MainScript._session_live), "idle screen ends the session")
	_finish()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _chk(ok: bool, label: String) -> void:
	print("  %s %s" % ["ok" if ok else "FAIL", label])
	if not ok:
		_fails += 1

func _finish() -> void:
	if _had_save:
		var f := FileAccess.open(SAVE, FileAccess.WRITE)
		f.store_string(_backup)
		f.close()
	print("ROGUE_SESSION_TEST ", "PASS" if _fails == 0 else "FAIL(%d)" % _fails)
	quit(0 if _fails == 0 else 1)
