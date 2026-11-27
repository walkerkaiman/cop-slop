# Program Design: Roguelike loop + perk-tree shop

## Files
NEW
- `scripts/meta_state.gd` — wallet / owned perks / run stats + JSON save. No
  autoload; main.gd owns one instance (matches no-autoload project style).
- `scripts/perk_tree.gd` — static perk table (4 categories x 3 tiers) +
  `apply(tuning, owned)` + `power_index(owned)`. ONLY place perk effects live.
- `scripts/shop_ui.gd` — CanvasLayer tree screen per approved mockup; talks
  to meta_state only; emits `closed` on GO RACING.
- `scripts/run_end.gd` — end-of-run summary card (BUSTED | WRECKED variants)
  replacing the static "press R" sub-label.
- `tests/rogue_save_test.gd`, `tests/rogue_perk_test.gd`,
  `tests/rogue_wreck_test.gd`, `tests/rogue_escalation_test.gd` — headless.

CHANGED
- `scripts/main.gd` — _ready builds meta + tuned tuning; `_end_run(verdict)`
  shared tail; `_wreck()` new; `_bust()` rerouted through `_end_run`;
  restart input gated to summary/shop states.
- `scripts/police_director.gd` — `setup(...)` takes `power_index`; stage
  counts scaled/clamped in `_stage_now()`.
- `scripts/tuning.gd` — new block: vehicle params MOVED OUT of main.gd magic
  numbers (engine_force 6200 lives here now — decision-16 rule was already
  broken by them) + `payout_per_sec := 2.0`, `power_cop_scale := 0.15`,
  `wreck_hold := 3.0`.
- `scripts/roast.gd` — accepts `verdict` in stats ("BUSTED"|"WRECKED") so
  the live roast knows how you went out.

## Types & Signatures

meta_state.gd:
```gdscript
extends RefCounted
const SAVE_PATH := "user://meta_save.json"
var wallet := 0
var perks := {}            # perk_id -> true
var runs := 0
var best_survival := 0.0
func load_save() -> void           # missing/corrupt file -> defaults
func save_now() -> void            # tmp write + rename (atomic)
func owns(id: String) -> bool
func add_money(amount: int) -> void
func can_buy(perk: Dictionary) -> bool   # tier chain + wallet
func buy(perk: Dictionary) -> bool       # false if !can_buy
func power_index() -> float              # sum(cost of owned)/100.0
```

perk_tree.gd:
```gdscript
extends RefCounted
# one table; mods are pure tuning mutations: {"param": value} multiplicative,
# "param_add" key for additive.
const CATEGORIES := { "engine": {...}, "handling": {...}, "armor": {...},
                      "getaway": {...} }     # each: 3 ordered perk dicts
const BY_ID := {}                            # flattened id -> perk dict
func apply(tuning: Resource, owned: Dictionary) -> void
func tier_ok(id: String, owned: Dictionary) -> bool
```

shop_ui.gd:
```gdscript
extends CanvasLayer
signal closed
func open(meta: RefCounted) -> void   # (re)build columns/rows
func _buy(id: String) -> void         # meta.buy -> refresh row, wallet label
```

run_end.gd:
```gdscript
extends RefCounted
func show_card(layer: CanvasLayer, verdict: String, survived: float,
    payout: int, wallet: int, on_shop: Callable, on_again: Callable) -> void
```

main.gd (changed/added):
```gdscript
func _ready() -> void          # + meta load, PerkTreeScript.apply(...)
func _end_run(verdict: String) -> void
func _wreck() -> void          # condition 0: engine dies, wreck_hold coast, card
func _bust() -> void           # existing setpiece, then _end_run("BUSTED")
func _unhandled_input(e) -> void  # R works only when caught/shop-closed
```

apply_damage tail addition (main.gd):
```gdscript
if condition <= 0.0 and not caught and not _wrecked:
    _wreck()
```

police_director.gd:
```gdscript
func setup(player_car, city_dir, damage_sink = null, power_index := 0.0) -> bool
func _stage_now() -> Dictionary   # counts = ceil(base*(1+scale*power_index)),
                                  # still clamped by tuning.pursuer_max
```

## Call Stack
1. boot: `main._ready` -> `meta.load_save` -> `tuning = Tuning.new()` ->
   `PerkTree.apply(tuning, meta.perks)` -> city/car/police (director gets
   `meta.power_index()`).
2. arrest: `_check_box_in` -> `_bust` (setpiece, roast) ->
   `_end_run("BUSTED")` -> payout -> `meta.add_money/save_now` ->
   `RunEnd.show_card(BUSTED, [TREE] [AGAIN])`.
3. wreck: contact -> `apply_damage` -> condition 0 -> `_wreck` (stall, smoke,
   coast `wreck_hold` s, no setpiece) -> `_end_run("WRECKED")` -> same card.
4. shop: [TREE] -> `ShopUI.open(meta)` + `get_tree().paused = true` ->
   `_buy` clicks -> GO RACING -> `closed` -> `reload_current_scene()`.
5. every run-over also: `meta.runs += 1`, `best_survival = maxf(...)`, save.

## Test Plan
- `rogue_save_test` — fresh save = defaults; buy -> save -> reload -> wallet/
  perks survive; corrupt JSON -> defaults (no crash). Assert on printed
  `[savetest] ok` lines.
- `rogue_perk_test` — `apply` with engine t1 moves engine_force 6200->6944;
  `tier_ok` rejects t2 without t1, accepts after; buying t1+t3 costs sum.
- `rogue_wreck_test` — headless AUTO run, `apply_damage(9999)`:
  asserts printed `[run] verdict=WRECKED payout=<int> wallet=<int>` and
  wallet increased after save reload.
- `rogue_escalation_test` — director with power_index 3.0: stage-0 pursuers
  2 -> ceil(2*1.45)=3; clamp honored at pursuer_max.
- Existing AUTO shot probe stays green (no regression in gameplay path).

## Locked contract names (frozen by tests/rogue_*.gd — RED now, must be GREEN)
- Perk ids (BY_ID keys): `v8_swap`, `nitro_injection`, `forged_internals`,
  `sport_tires`, `race_suspension`, `all_wheel_drive`, `reinforced_bumper`,
  `roll_cage`, `run_flats`, `loud_pipes`, `grease`, `ghost_run`.
  v8_swap mods = {"engine_force": 1.12}; reinforced_bumper lowers
  tuning.impact_per_ms.
- `perk_tree.gd` members are STATIC: `CATEGORIES`, `BY_ID`,
  `apply(tuning, owned)`, `tier_ok(id, owned)`.
- Perk dict shape: {id, name, desc, cost, tier, prev, mods}.
- `police_director.gd` gets STATIC `scale_counts(base:int, power_index:float,
  cap:int) -> int` = clampi(ceil(base*(1+0.15*power_index)), base, cap);
  _stage_now() uses it.
- main.gd exposes `meta` (meta_state instance); ANY run-over (bust or
  wreck) sets `caught = true` and increments meta.runs + saves.

## Least Confident Decisions
1. **Wreck at 0 kills decision 10's "drivable wreck"** — condition 0 used to
   mean a permanently-slower car. Now it ends the run. Compromise kept: the
   drivable-wreck params govern a 3 s death-slide before the card. If you
   want zero-at-0 survivable again, say so — it's one branch.
2. **Ghost Run (one free escape) can't be a tuning number** — it's the one
   perk main.gd must special-case (`meta.owns("ghost_run")` in box-in
   check). Breaks the "all effects in perk_tree.gd" purity for exactly one
   perk; cheaper than building an ability system.
3. **Cop escalation formula** (ceil counts x (1+0.15*power_index), power =
   cost/100) is balance-blind; first real playtest session decides.
4. **Shop is a paused overlay on the frozen scene**, not a separate scene —
   cheaper, keeps the city as backdrop behind the tree; costs memory we
   already hold anyway.
