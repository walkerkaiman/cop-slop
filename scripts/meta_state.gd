extends RefCounted
## meta_state: wallet / owned perks / run stats + JSON save (Slice 2).
##
## main.gd owns exactly one instance (`meta`); no autoload (project style).
## Shape on disk: {"wallet":int,"perks":[ids],"runs":int,"best_survival":float,
## "version":1}. A missing OR corrupt file falls back to defaults (no crash).
## Slice 3 moves perk costs/effects into perk_tree.gd; same file, same seam.

const SAVE_PATH := "user://meta_save.json"
const SAVE_VERSION := 1

## Stand-in default costs for the locked perk ids, used ONLY by power_index()
## when a perk arrives from a save file (the save stores ids, not prices).
## Real prices live in perk_tree.BY_ID from Slice 3 on, so this table lists just
## the ids the Slice 2 shop carries.
const DEFAULT_COSTS := {
	"v8_swap": 150,
	"nitro_injection": 150,
}

## The one piece of meta state that has to outlive reload_current_scene() while
## perk effects are not yet applied through tuning: the wheel engine_force
## multiplier main applies at BOTH spawn and _drive. Slice 3 deletes this —
## perk_tree.apply(tuning, perks) will move tuning.engine_force instead of a
## process-static flag.
static var engine_mult := 1.0

var wallet: int = 0
var perks: Dictionary = {}  # perk_id -> true
var runs: int = 0
var best_survival: float = 0.0
# id -> cost actually paid (perk dicts seen in buy), for power_index()
var _costs: Dictionary = {}

func load_save() -> void:
	wallet = 0
	perks = {}
	runs = 0
	best_survival = 0.0
	_costs = {}
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if typeof(data) != TYPE_DICTIONARY:
		return  # corrupt/truncated save -> defaults
	var d: Dictionary = data
	wallet = int(d.get("wallet", 0))
	var owned: Variant = d.get("perks", [])
	if typeof(owned) == TYPE_ARRAY:
		for p in (owned as Array):
			var id := String(p)
			if id == "":
				continue
			perks[id] = true
			_costs[id] = int(DEFAULT_COSTS.get(id, 0))
	runs = int(d.get("runs", 0))
	best_survival = float(d.get("best_survival", 0.0))

## Atomic: write the tmp file, then rename over the real one, so a crash
## mid-write can never leave a half-written save behind.
func save_now() -> void:
	var payload := {
		"wallet": wallet,
		"perks": perks.keys(),
		"runs": runs,
		"best_survival": best_survival,
		"version": SAVE_VERSION,
	}
	var abs := ProjectSettings.globalize_path(SAVE_PATH)
	var tmp := abs + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("meta_state: cannot open %s for writing" % tmp)
		return
	f.store_string(JSON.stringify(payload))
	f = null  # close before the rename
	if FileAccess.file_exists(abs):
		DirAccess.remove_absolute(abs)
	DirAccess.rename_absolute(tmp, abs)

func owns(id: String) -> bool:
	return perks.has(id)

func add_money(amount: int) -> void:
	wallet += amount

## Tier chain (perk.prev must already be owned) + wallet + not already owned.
func can_buy(perk: Dictionary) -> bool:
	var id := String(perk.get("id", ""))
	if id == "" or owns(id):
		return false
	var prev := String(perk.get("prev", ""))
	if prev != "" and not owns(prev):
		return false
	return wallet >= int(perk.get("cost", 0))

func buy(perk: Dictionary) -> bool:
	if not can_buy(perk):
		return false
	var id := String(perk.get("id", ""))
	var cost := int(perk.get("cost", 0))
	wallet -= cost
	perks[id] = true
	_costs[id] = cost
	# Slice 1/2 hardcodes the effect of the shop's single buyable row (+12%
	# engine) because perk_tree.gd does not exist yet.
	if id == "nitro_injection":
		engine_mult = 1.12
	return true

## Escalation/power scalar the cop director scales pursuer counts by (Slice 5
## wires the call site): sum of owned perk costs / 100.
func power_index() -> float:
	var total := 0.0
	for id in perks:
		total += float(_costs.get(id, DEFAULT_COSTS.get(id, 0)))
	return total / 100.0

static func engine_multiplier() -> float:
	return engine_mult
