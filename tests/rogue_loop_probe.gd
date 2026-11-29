extends SceneTree
## SLICE 1 PROBE (tracer bullet, roguelike loop) — run from repo root:
##   COPSLOP_QUIET=1 tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . \
##     --script res://tests/rogue_loop_probe.gd
## Expect: "ROGUE_LOOP_PROBE PASS" + exit 0.
## Proves the whole loop end to end:
##   bust -> BUSTED card gains a payout line + [OPEN POWER-UPS] [RUN AGAIN]
##   -> TREE opens the shop overlay (wallet $999, one owned row, one buy row)
##   -> buying the perk -> GO RACING reloads with engine_force +12%.
## Slice 2 note: the wallet is REAL now, so the probe seeds user://meta_save.json
## with wallet 999 + v8_swap owned instead of relying on hardcoded stub values.

var _fails := 0
var _spawns: Array = []  # per spawn burst: max |wheel engine_force|

func _initialize() -> void:
	node_added.connect(_on_node_added)

	# real-wallet era: seed a known save so the probe is deterministic
	var seed := FileAccess.open("user://meta_save.json", FileAccess.WRITE)
	seed.store_string("{\"wallet\":999,\"perks\":[\"v8_swap\"],\"runs\":0,\"best_survival\":0.0,\"version\":1}")
	seed = null

	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	await _wait_car(main)
	var base := _take_spawn()
	_chk(base > 0.0, "baseline spawn |engine_force| recorded (%.0f)" % base)

	main.call("_bust")
	await _frames(10)

	var layer: Node = main.get_node_or_null("BustLayer")
	_chk(layer != null, "BustLayer exists after bust")
	var texts := _texts(layer)
	_chk(_has(texts, RegEx.create_from_string("\\$\\s*\\d+")),
		"card shows a payout line ($NNN)")
	var tree_btn := _find_button(layer, "OPEN POWER-UPS")
	var again_btn := _find_button(layer, "RUN AGAIN")
	_chk(tree_btn != null, "card has [OPEN POWER-UPS] button")
	_chk(again_btn != null, "card has [RUN AGAIN] button")

	# no shop overlay before it is asked for
	_chk(main.get_node_or_null("ShopLayer") == null, "shop not open before [OPEN POWER-UPS]")
	if tree_btn != null:
		tree_btn.emit_signal("pressed")
		await _frames(10)
	var shop: Node = main.get_node_or_null("ShopLayer")
	_chk(shop != null, "[OPEN POWER-UPS] opens ShopLayer overlay")
	var shop_texts := _texts(shop) if shop != null else []
	_chk(_has(shop_texts, RegEx.create_from_string("999")),
		"shop shows hardcoded wallet $999")
	_chk(_has(shop_texts, RegEx.create_from_string("OWNED")),
		"shop shows the hardcoded-owned perk row")
	var buy_btn := _find_button(shop, "BUY") if shop != null else null
	_chk(buy_btn != null, "shop has one buyable perk row")
	if buy_btn != null:
		buy_btn.emit_signal("pressed")
		await _frames(10)
		var after_texts := _texts(shop)
		_chk(not _has(after_texts, RegEx.create_from_string("\\b999\\b")) or
			_has(after_texts, RegEx.create_from_string("\\b(0|[1-8][0-9]{2})\\b")),
			"buy visibly debits the wallet label")

	var go_btn := _find_button(shop, "GO RACING") if shop != null else null
	_chk(go_btn != null, "shop has [GO RACING] button")
	if go_btn != null:
		go_btn.emit_signal("pressed")
		# wait out the reload: current_scene swaps to a fresh main
		var old = main
		var deadline := Time.get_ticks_msec() + 20000
		while Time.get_ticks_msec() < deadline:
			await process_frame
			if current_scene != null and current_scene != old and current_scene.get("car") != null:
				break
		var fresh = current_scene
		_chk(fresh != null and fresh != old and fresh.get("car") != null,
			"GO RACING reloads the run")
		var boosted := _take_spawn()
		_chk(is_equal_approx(boosted, base * 1.12),
			"next run spawn |engine_force| = base x1.12 (%.0f vs %.0f)" % [boosted, base * 1.12])

		# ---- slice 6 polish, exercised on the fresh run ----
		await _wait_car(fresh)
		await _frames(5)
		# wallet chip on the live HUD
		var hud: Label = fresh.get("hud")
		_chk(hud != null and ("wallet" in hud.text.to_lower()) and
			RegEx.create_from_string("wallet \\$\\d+").search(hud.text) != null,
			"HUD shows a wallet chip with a live total (%s)" % (hud.text if hud != null else "<no hud>"))
		# mid-run R = reseat (condition penalty), NOT a reload
		var cond_before: float = float(fresh.get("condition"))
		_send_restart()
		await _frames(5)
		_chk(is_equal_approx(float(fresh.get("condition")), cond_before - 4.0),
			"mid-run R reseats (condition -4), no reload")
		# WRECK the fresh run; R during the death-slide must NOT reload
		fresh.call("apply_damage", 9999.0, "probe")
		await _frames(5)
		_send_restart()
		var still := Time.get_ticks_msec() + 800
		var no_reload := true
		while Time.get_ticks_msec() < still:
			await process_frame
			if current_scene != fresh:
				no_reload = false
				break
		_chk(no_reload, "R during the wreck death-slide does NOT reload")
		# card arrives; sub-label carries best_survival
		var deadline2 := Time.get_ticks_msec() + 15000
		while Time.get_ticks_msec() < deadline2 and not bool(fresh.get("run_over_card")):
			await process_frame
		_chk(bool(fresh.get("run_over_card")), "WRECKED run-end card arrives (run_over_card)")
		var sub2 := _texts(fresh.get_node_or_null("BustLayer"))
		_chk(_has(sub2, RegEx.create_from_string("best[ _][0-9]")),
			"card sub-label shows real best_survival (%s)" % str(sub2))
		# R on the card = reload
		var wrecked_run = current_scene
		_send_restart()
		var dl3 := Time.get_ticks_msec() + 20000
		var reloaded := false
		while Time.get_ticks_msec() < dl3:
			await process_frame
			if current_scene != null and current_scene != wrecked_run and current_scene.get("car") != null:
				reloaded = true
				break
		_chk(reloaded, "R on the run-end card reloads the run")

	# ---- pause menu (ESC / P): pause + system/save/settings ----
	await _frames(30)
	var running = current_scene
	if running != null and running.get("car") != null:
		_send_pause()
		await _frames(5)
		var pmenu: Node = running.get_node_or_null("PauseLayer")
		_chk(pmenu != null, "ESC opens the pause menu (PauseLayer)")
		_chk(paused, "game is paused while the menu is open")
		var ptexts := _texts(pmenu)
		_chk(_has(ptexts, RegEx.create_from_string("SAVE")), "pause menu has SAVE")
		_chk(_has(ptexts, RegEx.create_from_string("SETTINGS|MASTER")), "pause menu has SETTINGS")
		_chk(_has(ptexts, RegEx.create_from_string("RESUME|PROBLEM|RESTART|QUIT")), "pause menu has system actions")
		# settings: master volume change persists to user://settings.json
		if pmenu != null and pmenu.has_method("_set_master_volume"):
			pmenu.call("_set_master_volume", 0.5)
			var want_db: float = linear_to_db(0.5)
			_chk(absf(AudioServer.get_bus_volume_db(0) - want_db) < 0.01,
				"master volume applied to the Master bus")
			_chk(FileAccess.file_exists("user://settings.json"),
				"settings persisted to user://settings.json")
			var stxt := FileAccess.get_file_as_string("user://settings.json")
			_chk("0.5" in stxt, "settings file carries 0.5")
			# fresh main reloads the setting
			AudioServer.set_bus_volume_db(0, 0.0)
			_send_pause()  # close the menu
			await _frames(5)
			_chk(not paused, "ESC closes the menu and unpauses")
			var fresh3 = load("res://scenes/main.tscn").instantiate()
			var old3 = current_scene
			root.remove_child(old3)
			old3.queue_free()
			root.add_child(fresh3)
			current_scene = fresh3
			await _wait_car(fresh3)
			_chk(absf(AudioServer.get_bus_volume_db(0) - want_db) < 0.01,
				"boot restores persisted master volume")
			# P key toggles independently of ESC
			_send_pause_key(PAU_P)
			await _frames(5)
			_chk(paused, "P key pauses")
			_send_pause_key(PAU_ESC)
			await _frames(5)
			_chk(not paused, "ESC key unpauses")

	print("ROGUE_LOOP_PROBE ", "PASS" if _fails == 0 else "FAIL(%d)" % _fails)
	quit(0 if _fails == 0 else 1)

const PAU_ESC := 4194305
const PAU_P := 80

func _send_pause() -> void:
	var ev := InputEventAction.new()
	ev.action = "pause_menu"
	ev.pressed = true
	Input.parse_input_event(ev)

func _send_pause_key(code: int) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.pressed = true
	Input.parse_input_event(ev)

func _send_restart() -> void:
	var ev := InputEventAction.new()
	ev.action = "restart"
	ev.pressed = true
	Input.parse_input_event(ev)

func _on_node_added(n: Node) -> void:
	if n is VehicleWheel3D:
		_spawns.append(absf((n as VehicleWheel3D).engine_force))

## Snap the max wheel force seen since the last _take_spawn, then reset.
func _take_spawn() -> float:
	var m := 0.0
	for v in _spawns:
		m = maxf(m, v)
	_spawns.clear()
	return m

func _wait_car(main: Node) -> void:
	var deadline := Time.get_ticks_msec() + 25000
	while main.get("car") == null and Time.get_ticks_msec() < deadline:
		await process_frame

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _texts(root_node: Node) -> Array:
	var out: Array = []
	if root_node == null:
		return out
	for n in root_node.find_children("*", "Label", true, false):
		out.append((n as Label).text)
	for n in root_node.find_children("*", "Button", true, false):
		out.append((n as Button).text)
	return out

func _has(texts: Array, rx: RegEx) -> bool:
	for t in texts:
		if rx.search(str(t)) != null:
			return true
	return false

func _find_button(root_node: Node, needle: String) -> Button:
	if root_node == null:
		return null
	for n in root_node.find_children("*", "Button", true, false):
		if needle in str((n as Button).text):
			return n
	return null

func _chk(ok: bool, label: String) -> void:
	print("  %s %s" % ["ok" if ok else "FAIL", label])
	if not ok:
		_fails += 1
