extends SceneTree
## SLICE 1 PROBE (tracer bullet, roguelike loop) — run from repo root:
##   COPSLOP_QUIET=1 tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . \
##     --script res://tests/rogue_loop_probe.gd
## Expect: "ROGUE_LOOP_PROBE PASS" + exit 0.
## Proves the whole loop end to end:
##   bust -> BUSTED card gains a payout line + [OPEN THE TREE] [RUN AGAIN]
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
	var tree_btn := _find_button(layer, "OPEN THE TREE")
	var again_btn := _find_button(layer, "RUN AGAIN")
	_chk(tree_btn != null, "card has [OPEN THE TREE] button")
	_chk(again_btn != null, "card has [RUN AGAIN] button")

	# no shop overlay before it is asked for
	_chk(main.get_node_or_null("ShopLayer") == null, "shop not open before [OPEN THE TREE]")
	if tree_btn != null:
		tree_btn.emit_signal("pressed")
		await _frames(10)
	var shop: Node = main.get_node_or_null("ShopLayer")
	_chk(shop != null, "[OPEN THE TREE] opens ShopLayer overlay")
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

	print("ROGUE_LOOP_PROBE ", "PASS" if _fails == 0 else "FAIL(%d)" % _fails)
	quit(0 if _fails == 0 else 1)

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
