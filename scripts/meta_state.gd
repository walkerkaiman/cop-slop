extends RefCounted
## meta_state: wallet / owned perks / run stats + JSON save (Slice 2).
##
## main.gd owns exactly one instance (`meta`); no autoload (project style).
## Shape on disk: {"wallet":int,"perks":[ids],"runs":int,"best_survival":float,
## "version":1,"caps_seen":[capstone flags]}. A missing OR corrupt file falls
## back to defaults (no crash), and so does a save written before caps_seen —
## the easter-egg marker is read tolerantly, never assumed.
## Slice 3 moves perk costs/effects into perk_tree.gd; same file, same seam.

const SAVE_PATH := "user://meta_save.json"
const SAVE_VERSION := 1

const PerkTreeScript := preload("res://scripts/perk_tree.gd")

## Prices for ids arriving from a save file (the save stores ids, not prices).
## Slice 3: the real prices live in perk_tree.BY_ID; this is only a lookup for
## ids the tree does not know (a hand-edited save), which cost 0 power.
static func _cost_of(id: String) -> int:
	var perk: Dictionary = PerkTreeScript.BY_ID.get(id, {})
	return int(perk.get("cost", 0))

var wallet: int = 0
var perks: Dictionary = {}  # perk_id -> true
var runs: int = 0
var best_survival: float = 0.0
## Capstone behavior flags the player has ALREADY seen the intro easter egg for
## (see main._play_capstone_egg). Flags, not perk ids: one egg per capstone.
var caps_seen: Array = []
# id -> cost actually paid (perk dicts seen in buy), for power_index()
var _costs: Dictionary = {}

func load_save() -> void:
	wallet = 0
	perks = {}
	runs = 0
	best_survival = 0.0
	caps_seen = []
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
			_costs[id] = _cost_of(id)
	runs = int(d.get("runs", 0))
	best_survival = float(d.get("best_survival", 0.0))
	# tolerant of absence: every save from before the easter eggs has no key
	var seen: Variant = d.get("caps_seen", [])
	if typeof(seen) == TYPE_ARRAY:
		for s in (seen as Array):
			var flag := String(s)
			if flag != "" and not caps_seen.has(flag):
				caps_seen.append(flag)

## Atomic: write the tmp file, then rename over the real one, so a crash
## mid-write can never leave a half-written save behind.
func save_now() -> void:
	var payload := {
		"wallet": wallet,
		"perks": perks.keys(),
		"runs": runs,
		"best_survival": best_survival,
		"caps_seen": caps_seen,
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
	# Slice 3: no effect code here. main._ready re-applies the whole tree to a
	# fresh tuning (and save_now() in the shop) carries the purchase across the
	# GO RACING reload.
	return true

## Escalation/power scalar the cop director scales pursuer counts by (Slice 5
## wires the call site): sum of owned perk costs / 100.
func power_index() -> float:
	var total := 0.0
	for id in perks:
		total += float(_costs.get(id, _cost_of(id)))
	return total / 100.0
