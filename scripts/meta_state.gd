extends RefCounted
## meta_state: wallet / owned perks / run stats + JSON save.
##
## SLICE 1 STUB: the money and the one owned perk are hardcoded so the whole
## loop (bust -> shop -> buy -> faster run) is testable end to end. Slice 2
## replaces the hardcoded vars with load_save()/save_now() + a real run payout;
## Slice 3 moves perk effects into perk_tree.gd. Same file, same seam.
## main.gd owns exactly one instance (`meta`); no autoload (project style).

const SAVE_PATH := "user://meta_save.json"

## The one piece of meta state that has to outlive reload_current_scene() while
## there is still no save file: the wheel engine_force multiplier main applies
## at BOTH spawn and _drive. Slice 3 deletes this — perk_tree.apply(tuning,
## perks) will move tuning.engine_force instead of a process-static flag.
static var engine_mult := 1.0

var wallet := 999
var perks := {"v8_swap": true}  # hardcoded owned perk (Slice 2 loads this)

func owns(id: String) -> bool:
	return perks.has(id)

func add_money(amount: int) -> void:
	wallet += amount

func can_buy(perk: Dictionary) -> bool:
	var id: String = String(perk.get("id", ""))
	if id == "" or owns(id):
		return false
	return wallet >= int(perk.get("cost", 0))

func buy(perk: Dictionary) -> bool:
	if not can_buy(perk):
		return false
	wallet -= int(perk.get("cost", 0))
	var id: String = String(perk.get("id", ""))
	perks[id] = true
	# Slice 1 hardcodes the effect of the shop's single buyable row (+12%
	# engine) because perk_tree.gd does not exist yet.
	if id == "nitro_injection":
		engine_mult = 1.12
	return true

static func engine_multiplier() -> float:
	return engine_mult
