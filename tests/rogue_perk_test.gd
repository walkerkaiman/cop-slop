extends SceneTree
## CONTRACT TEST (Slice 3 — perk_tree): tuning mutation + tier chain.
## Run: tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . \
##        --script res://tests/rogue_perk_test.gd
## Expect: "ROGUE_PERK_TEST PASS" + exit 0.

const PerkTreeScript := preload("res://scripts/perk_tree.gd")
const TuningScript := preload("res://scripts/tuning.gd")

var _fails := 0

func _init() -> void:
	# engine tier-0 perk (V8 SWAP) must be +12% on a real tuning param
	var base_engine: float = float(TuningScript.new().engine_force)
	_chk(base_engine > 0.0, "tuning has an engine_force param the tree can move")

	var owned := {}
	PerkTreeScript.apply(_tuning_after(owned), owned)  # empty owned -> no-op safe
	var t0 = TuningScript.new()
	PerkTreeScript.apply(t0, {"v8_swap": true})
	_chk(is_equal_approx(t0.engine_force, base_engine * 1.12), "v8_swap -> engine_force x1.12")

	# owner call 2026-11-29: speed perks must raise TOP SPEED too, via the
	# overrev gearing param — the whole engine chain stacks it multiplicatively
	_chk(is_equal_approx(float(t0.overrev), 1.06), "v8_swap -> overrev x1.06")
	var te = TuningScript.new()
	PerkTreeScript.apply(te, {"v8_swap": true, "nitro_injection": true, "forged_internals": true})
	_chk(is_equal_approx(float(te.overrev), 1.06 * 1.06 * 1.10), "engine chain stacks overrev")
	# non-engine perks must NOT touch gearing
	var th = TuningScript.new()
	PerkTreeScript.apply(th, {"sport_tires": true})
	_chk(is_equal_approx(float(th.overrev), 1.0), "handling perks leave overrev alone")

	# an armor perk must move a damage scalar, not engine
	var t1 = TuningScript.new()
	var before_impact: float = float(t1.impact_per_ms)
	PerkTreeScript.apply(t1, {"reinforced_bumper": true})
	_chk(t1.impact_per_ms < before_impact, "reinforced_bumper reduces impact_per_ms")

	# tier chain via perk_tree (independent of meta_state)
	var cats: Dictionary = PerkTreeScript.CATEGORIES
	_chk(cats.has("engine"), "engine category exists")
	_chk(PerkTreeScript.tier_ok("v8_swap", {}), "tier-0 chain_ok with nothing owned")
	var eng := cats["engine"] as Array
	_chk(eng.size() >= 2, "engine tree has a tier-1 perk")
	var tier1_id: String = eng[1]["id"]
	_chk(not PerkTreeScript.tier_ok(tier1_id, {}), "tier-1 needs its tier-0 parent")
	_chk(PerkTreeScript.tier_ok(tier1_id, {"v8_swap": true}), "tier-1 ok once parent owned")

	# BY_ID flattened lookup present for every category perk
	for cat in cats:
		for p in (cats[cat] as Array):
			_chk(PerkTreeScript.BY_ID.has(p["id"]), "BY_ID has %s" % p["id"])

	print("ROGUE_PERK_TEST ", "PASS" if _fails == 0 else "FAIL(%d)" % _fails)
	quit(0 if _fails == 0 else 1)

func _tuning_after(owned: Dictionary):
	var t = TuningScript.new()
	PerkTreeScript.apply(t, owned)
	return t

func _chk(ok: bool, label: String) -> void:
	print("  %s %s" % ["ok" if ok else "FAIL", label])
	if not ok:
		_fails += 1
