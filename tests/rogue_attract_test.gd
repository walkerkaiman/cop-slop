extends SceneTree
## CONTRACT TEST: idle/attract screen.
## When the game-over card is up and nobody touches anything for
## COPSLOP_ATTRACT_S seconds, an ATTRACT demo engages: an "Attract" node,
## the player car on autopilot (driving), and any key exits back to the card.
## A LIVE run is never hijacked by attract mode.
## Run: COPSLOP_QUIET=1 COPSLOP_ATTRACT_S=0.5 \
##   tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . \
##     --script res://tests/rogue_attract_test.gd
## Expect: "ROGUE_ATTRACT_TEST PASS" + exit 0.

var _fails := 0
var _main = null

func _init() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	var deadline := Time.get_ticks_msec() + 25000
	while _main.get("car") == null and Time.get_ticks_msec() < deadline:
		await process_frame
	if _main.get("car") == null:
		print("  FAIL car never spawned")
		_finish()
		return

	# A: live run, idle past the threshold -> attract must NOT engage
	await _idle(2.0)
	_chk(root.find_child("Attract", true, false) == null,
		"attract never hijacks a live run")

	# B: game over + idle -> attract engages. Plant fake progression first:
	# attract must reset the game state, and the demo car must be a fresh
	# STOCK respawn (no capstone stance from the run that just died).
	var meta = _main.get("meta")
	meta.perks["monster_truck"] = true
	meta.wallet = 500
	_main.call("_bust")
	await _frames(10)
	await _idle(2.0)
	var attract := root.find_child("Attract", true, false)
	_chk(attract != null, "idle game-over card -> Attract screen engages")
	if attract == null:
		_finish()
		return

	# B2: state reset + stock demo respawn
	_chk(int(meta.wallet) == 0, "attract resets the wallet")
	_chk((meta.perks as Dictionary).is_empty(), "attract clears power-ups")
	_chk(float(_main.get("_ride")) < 1.0,
		"attract demo car is stock stance (ride height < 1 m)")
	_chk(float(_main.get("_attract_s")) < 5.0,
		"COPSLOP_ATTRACT_S env override honored (default is 60 s)")

	# C: the attract demo drives the car (autopilot)
	await _idle(1.5)
	var car = _main.get("car")
	var moving := car != null and car is RigidBody3D \
		and (car as RigidBody3D).linear_velocity.length() > 1.0
	_chk(moving, "attract demo: car is driving (|v| > 1 m/s)")

	# D: any key exits attract back to the game-over card
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.keycode = KEY_SPACE
	Input.parse_input_event(ev)
	await _frames(15)
	_chk(root.find_child("Attract", true, false) == null,
		"any key exits the attract screen")
	_chk(bool(_main.get("caught")),
		"exiting attract returns to the game-over card (still caught)")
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
		print("ROGUE_ATTRACT_TEST PASS")
		quit(0)
	else:
		print("ROGUE_ATTRACT_TEST FAIL(%d)" % _fails)
		quit(1)
