extends SceneTree
## CONTRACT TEST: the game BOOTS on the idle/attract title ONLY — silent,
## and with the playable game NOT BUILT AT ALL (no car, no city, no police,
## no HUD) until the player presses a key. The keypress builds the run and
## starts it (attract gone, car present, clock fresh, music unlocked).
## Run (NO COPSLOP_QUIET on purpose — the boot title is quiet-gated):
##   tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . \
##     --script res://tests/rogue_bootattract_test.gd
## Expect: "ROGUE_BOOTATTRACT_TEST PASS" + exit 0.

var _fails := 0
var _main = null

func _init() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)

	# A: the title owns the screen, and there is NO playable game yet
	await _idle(2.5)
	_chk(root.find_child("Attract", true, false) != null,
		"game boots on the attract title screen")
	_chk(bool(_main.get("_attract_on")), "boot attract is engaged")
	_chk(_main.get("car") == null,
		"no car exists while the title owns the screen")
	_chk(_main.get("police") == null,
		"no police director exists behind the title")
	_chk(root.find_child("HudLayer", true, false) == null,
		"no HUD behind the title (just the screen)")
	_chk(float(_main.get("survived")) < 1.0,
		"run clock stays frozen while the title owns the screen")
	# music: the autoload must not have started a track under the title
	var music = root.get_node_or_null("Music")
	_chk(music == null or not bool(music.get("_started")),
		"no music on the idle screen")

	# B: any key BUILDS and starts the run
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.keycode = KEY_SPACE
	Input.parse_input_event(ev)
	var deadline := Time.get_ticks_msec() + 25000
	while _main.get("car") == null and Time.get_ticks_msec() < deadline:
		await process_frame
	_chk(_main.get("car") != null,
		"the keypress loads the playable game (car now exists)")
	_chk(root.find_child("Attract", true, false) == null,
		"any key clears the title and starts the run")
	_chk(not bool(_main.get("caught")), "the game is live after the title exits")
	# C: the built game is playable — drive it and see motion
	_main._auto_act("throttle", true)
	await _frames(60)
	var car = _main.get("car")
	_chk((car as RigidBody3D).linear_velocity.length() > 1.0,
		"the built game actually drives")
	_finish()

func _idle(secs: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(secs * 1000.0):
		await process_frame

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
		print("ROGUE_BOOTATTRACT_TEST PASS")
		quit(0)
	else:
		print("ROGUE_BOOTATTRACT_TEST FAIL(%d)" % _fails)
		quit(1)
