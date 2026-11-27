extends SceneTree
## CONTRACT TEST (Slice 2 — meta_state): wallet/perks/stats save-load.
## Run: tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . \
##        --script res://tests/rogue_save_test.gd
## Expect: "ROGUE_SAVE_TEST PASS" + exit 0.

const MetaScript := preload("res://scripts/meta_state.gd")

var _fails := 0

func _init() -> void:
	var save_abs := ProjectSettings.globalize_path("user://meta_save.json")
	if FileAccess.file_exists(save_abs):
		DirAccess.remove_absolute(save_abs)

	var m = MetaScript.new()
	m.load_save()
	_chk(m.wallet == 0 and m.perks.is_empty() and m.runs == 0, "fresh file -> defaults")

	m.add_money(200)
	m.save_now()
	var m2 = MetaScript.new()
	m2.load_save()
	_chk(m2.wallet == 200, "wallet persists across instances")

	var perk := {"id": "v8_swap", "cost": 150, "cat": "engine", "tier": 0, "prev": ""}
	_chk(m2.can_buy(perk) and not m2.owns(perk.id), "tier-0 perk affordable -> can_buy")
	m2.buy(perk)
	_chk(m2.owns("v8_swap") and m2.wallet == 50, "buy debits wallet and marks owned")
	m2.buy(perk)
	_chk(m2.wallet == 50, "second buy of owned perk is a no-op")

	var tier1 := {"id": "nitro", "cost": 10, "cat": "engine", "tier": 1, "prev": "v8_swap"}
	_chk(m2.can_buy(tier1), "tier-1 allowed once prev perk owned")
	var tier2 := {"id": "forged", "cost": 10, "cat": "engine", "tier": 2, "prev": "nitro"}
	_chk(not m2.can_buy(tier2), "tier-2 blocked when prev not owned")

	m2.runs = 3
	m2.best_survival = 42.5
	m2.save_now()
	var m3 = MetaScript.new()
	m3.load_save()
	_chk(m3.runs == 3 and is_equal_approx(m3.best_survival, 42.5), "runs/best_survival persist")

	var pw := FileAccess.open("user://meta_save.json", FileAccess.WRITE)
	pw.store_string("{not json")
	pw = null
	var m4 = MetaScript.new()
	m4.load_save()
	_chk(m4.wallet == 0 and m4.perks.is_empty(), "corrupt save -> defaults, no crash")
	_chk(not m4.can_buy(tier1), "tier-1 blocked when prev not owned")

	print("ROGUE_SAVE_TEST ", "PASS" if _fails == 0 else "FAIL(%d)" % _fails)
	quit(0 if _fails == 0 else 1)

func _chk(ok: bool, label: String) -> void:
	print("  %s %s" % ["ok" if ok else "FAIL", label])
	if not ok:
		_fails += 1
