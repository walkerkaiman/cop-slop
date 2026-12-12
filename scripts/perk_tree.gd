extends RefCounted
## perk_tree: the ONE table of perk effects (Slice 3 — the real tree).
##
## 4 categories x 3 tiers (tier 3 = that branch's capstone). A perk is pure
## data: its `mods` are tuning mutations and apply() is the only place those
## mutations touch the car, so balance lives in one file and main.gd stays
## effect-free. A capstone carries NO mods: `capstone` is a behavior flag that
## main.gd reads for the physics spectacle, never a stat multiplier.
##
## mods shape (see .hermes/plans/roguelike/03-program-design.md):
##   {"param": value}      -> multiplicative  tuning.param *= value
##   {"param_add": value}  -> additive        tuning.param += value
## Every mod keys a param that actually exists on tuning.gd; unknown keys are
## skipped instead of inventing numbers.

# Ordered per category: tier 0 -> tier 1 -> tier 2, each chained by `prev`.
const CATEGORIES := {
	"engine": [
		{"id": "v8_swap", "name": "V8 SWAP", "desc": "+12% pull, +6% top speed",
			"cost": 150, "tier": 0, "prev": "", "mods": {"engine_force": 1.12, "overrev": 1.06}},
		{"id": "nitro_injection", "name": "NITRO INJECTION", "desc": "+12% more pull +6% top speed, stacks with the swap",
			"cost": 180, "tier": 1, "prev": "v8_swap", "mods": {"engine_force": 1.12, "overrev": 1.06}},
		{"id": "forged_internals", "name": "FORGED INTERNALS", "desc": "+25% pull, +10% top speed",
			"cost": 600, "tier": 2, "prev": "nitro_injection", "mods": {"engine_force": 1.25, "overrev": 1.10}},
		{"id": "flight_88", "name": "FLIGHT @ 88 MPH", "desc": "Take off at 88 mph. Up climbs, down dives, center cruises.",
			"cost": 1400, "tier": 3, "prev": "forged_internals", "capstone": "flight88", "mods": {}},
	],
	"handling": [
		{"id": "sport_tires", "name": "SPORT TIRES", "desc": "+15% grip, healthy or wrecked",
			"cost": 150, "tier": 0, "prev": "", "mods": {"grip_full": 1.15, "grip_wrecked": 1.15}},
		{"id": "race_suspension", "name": "RACE SUSPENSION", "desc": "+10% grip; the wobble starts lower",
			"cost": 320, "tier": 1, "prev": "sport_tires", "mods": {"grip_full": 1.1, "grip_wrecked": 1.1, "wobble_below": 0.7}},
		{"id": "all_wheel_drive", "name": "ALL-WHEEL DRIVE", "desc": "grip barely dies when the car does",
			"cost": 520, "tier": 2, "prev": "race_suspension", "mods": {"grip_full": 1.1, "grip_wrecked": 1.4}},
		{"id": "monster_truck", "name": "MONSTER TRUCK", "desc": "tractor tyres: the cop net is a speed bump",
			"cost": 1200, "tier": 3, "prev": "all_wheel_drive", "capstone": "monster_truck", "mods": {}},
	],
	"armor": [
		{"id": "reinforced_bumper", "name": "REINFORCED BUMPER", "desc": "crash condition -25%",
			"cost": 150, "tier": 0, "prev": "", "mods": {"impact_per_ms": 0.75}},
		{"id": "roll_cage", "name": "ROLL CAGE", "desc": "crash condition -20%, one hit costs -30% max",
			"cost": 300, "tier": 1, "prev": "reinforced_bumper", "mods": {"impact_per_ms": 0.8, "impact_hit_cap": 0.7}},
		{"id": "run_flats", "name": "RUN-FLATS", "desc": "spike strips cost a third of the condition",
			"cost": 640, "tier": 2, "prev": "roll_cage", "mods": {"spike_damage": 0.35}},
		{"id": "wrecking_ball", "name": "WRECKING BALL", "desc": "hit a wall at 30 and the wall takes the damage",
			"cost": 1600, "tier": 3, "prev": "run_flats", "capstone": "wrecking_ball", "mods": {}},
	],
	"getaway": [
		{"id": "loud_pipes", "name": "LOUD PIPES", "desc": "spike strips deploy 40% less often",
			"cost": 150, "tier": 0, "prev": "", "mods": {"spike_interval": 1.4}},
		{"id": "grease", "name": "GREASE", "desc": "fewer live strips, laid shorter",
			"cost": 340, "tier": 1, "prev": "loud_pipes", "mods": {"spike_max_active": 0.5, "spike_lead": 0.75}},
		{"id": "ghost_run", "name": "GHOST RUN", "desc": "one free escape: the first box-in of each run folds open instead of cuffing you",
			"cost": 800, "tier": 2, "prev": "grease", "mods": {"top_speed_floor": 1.2, "grip_wrecked": 1.15}},
		{"id": "tornado", "name": "TORNADO", "desc": "the car is the weather now: anything close gets yeeted",
			"cost": 1000, "tier": 3, "prev": "ghost_run", "capstone": "tornado", "mods": {}},
	],
}

## flattened id -> perk dict, built once at class load from CATEGORIES
static var BY_ID: Dictionary = _flatten()

static func _flatten() -> Dictionary:
	var out := {}
	for cat in CATEGORIES:
		for p in (CATEGORIES[cat] as Array):
			var pd: Dictionary = p
			out[String(pd["id"])] = pd
	return out

## Mutate a tuning instance by every owned perk's mods. Multiplicative for
## bare param keys, additive for "param_add" keys. Unknown params are skipped
## (a stale mod must never invent a tunable that tuning.gd does not own).
static func apply(tuning: Resource, owned: Dictionary) -> void:
	if tuning == null or owned.is_empty():
		return
	for id in owned:
		if not bool(owned[id]):
			continue
		var perk: Dictionary = BY_ID.get(String(id), {})
		var mods: Dictionary = perk.get("mods", {})
		for key in mods:
			var k := String(key)
			var additive := k.ends_with("_add")
			var param := k.substr(0, k.length() - 4) if additive else k
			if not _has_param(tuning, param):
				push_warning("perk_tree: %s mod targets unknown tuning param '%s'" % [id, param])
				continue
			var value := float(mods[key])
			var base: float = float(tuning.get(param))
			tuning.set(param, base + value if additive else base * value)

## Tier chain, independent of meta_state: a perk needs its `prev` owned.
static func tier_ok(id: String, owned: Dictionary) -> bool:
	var perk: Dictionary = BY_ID.get(id, {})
	if perk.is_empty():
		return false
	var prev := String(perk.get("prev", ""))
	return prev == "" or bool(owned.get(prev, false))

static func _has_param(tuning: Resource, param: String) -> bool:
	for pi in tuning.get_property_list():
		if String(pi["name"]) == param and int(pi["usage"]) & PROPERTY_USAGE_STORAGE:
			return true
	return false
