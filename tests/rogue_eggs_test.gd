extends SceneTree
## CONTRACT TEST: intro clips are capstone UNLOCK easter eggs, not run-start videos.
## Intro must NOT play at run start any more; it plays once, the first boot
## after a capstone perk is newly owned (and never again for that capstone).
## Run (NO COPSLOP_QUIET on purpose — the easter egg must be live here):
##   tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . \
##     --script res://tests/rogue_eggs_test.gd
## Expect: "ROGUE_EGGS_TEST PASS" + exit 0.

const PerkTreeScript := preload("res://scripts/perk_tree.gd")

var _fails := 0
var _main = null

func _init() -> void:
	# boot attract + test-mode all-perks are interactive-play features and
	# this suite runs WITHOUT COPSLOP_QUIET — opt out explicitly
	OS.set_environment("COPSLOP_ATTRACT_BOOT", "0")
	OS.set_environment("COPSLOP_ALLPERKS", "0")
	# find a real tier-3 capstone perk id from the tree itself
	var cap_id := ""
	for pid in PerkTreeScript.BY_ID:
		if String(PerkTreeScript.BY_ID[pid].get("capstone", "")) == "monster_truck":
			cap_id = String(pid)
			break
	_chk(cap_id != "", "tree has a monster_truck capstone perk")

	var save_abs := ProjectSettings.globalize_path("user://meta_save.json")
	_wipe(save_abs)

	# ---- phase 1: fresh save, no capstones -> NO intro at run start ----
	await _boot()
	if _main == null:
		print("  FAIL car never spawned (phase 1)")
		_finish()
		return
	await _frames(10)
	_chk(root.find_child("IntroVideo", true, false) == null,
		"no capstone owned -> no intro at run start")
	await _unmake()

	# ---- phase 2: capstone owned, never seen -> easter-egg intro plays ----
	var payload := {
		"wallet": 1000, "perks": [cap_id], "runs": 3,
		"best_survival": 60.0, "version": 1,
	}
	var f := FileAccess.open(save_abs, FileAccess.WRITE)
	f.store_string(JSON.stringify(payload))
	f = null
	await _boot()
	if _main == null:
		print("  FAIL car never spawned (phase 2)")
		_finish()
		return
	await _frames(15)
	var intro := root.find_child("IntroVideo", true, false)
	_chk(intro != null,
		"first play after capstone unlock -> intro easter egg plays")
	# the seen-marker must be persisted at trigger time (reload proves it)
	await _frames(10)
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(save_abs))
	var seen_ok := false
	if typeof(saved) == TYPE_DICTIONARY:
		var seen: Variant = (saved as Dictionary).get("caps_seen", [])
		if typeof(seen) == TYPE_ARRAY:
			seen_ok = (seen as Array).has("monster_truck")
	_chk(seen_ok, "easter egg records the capstone flag in caps_seen (save)")
	# tear the intro down so the tree unpauses
	if intro != null:
		paused = false
		intro.queue_free()
	await _unmake()

	# ---- phase 3: same save (flag seen) -> never replays ----
	await _boot()
	if _main == null:
		print("  FAIL car never spawned (phase 3)")
		_finish()
		return
	await _frames(15)
	_chk(root.find_child("IntroVideo", true, false) == null,
		"already-seen capstone -> intro never replays")
	var intro3 := root.find_child("IntroVideo", true, false)
	if intro3 != null:
		paused = false
		intro3.queue_free()
	await _unmake()
	_finish()

func _wipe(abs_path: String) -> void:
	if FileAccess.file_exists(abs_path):
		DirAccess.remove_absolute(abs_path)

func _boot() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	var deadline := Time.get_ticks_msec() + 25000
	while is_instance_valid(_main) and _main.get("car") == null \
			and Time.get_ticks_msec() < deadline:
		await process_frame

func _unmake() -> void:
	if is_instance_valid(_main):
		_main.queue_free()
	await _frames(5)

func _frames(n: int) -> void:
	for _i in n:
		await process_frame

func _chk(ok: bool, label: String) -> void:
	if ok:
		print("  ok ", label)
	else:
		_fails += 1
		print("  FAIL ", label)

func _finish() -> void:
	if _fails == 0:
		print("ROGUE_EGGS_TEST PASS")
		quit(0)
	else:
		print("ROGUE_EGGS_TEST FAIL(%d)" % _fails)
		quit(1)
