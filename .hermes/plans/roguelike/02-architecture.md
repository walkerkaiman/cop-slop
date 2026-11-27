# Architecture: Roguelike loop + perk-tree shop

Repo: ~/Documents/Software-Repos/fugitive (seeded from cop-slop @859addf;
Mode B / share stack deliberately NOT carried).

## Fit
- `main.gd` — run lifecycle owner. Today: BUSTED card + R =
  reload_current_scene. Becomes: run-over states (BUSTED | WRECKED) →
  payout line → shop overlay → "GO RACING" = reload with perks applied.
- `tuning.gd` — every physics/stage number already lives here (decision 16).
  Perks never touch gameplay code: a modifier pass mutates a per-run COPY
  of tuning before the scene builds. Gameplay reads tuning as always.
- `police_director.gd` — stage ladder from `tuning.stages`; escalation
  scales with a power index (count+cost of owned perks), applied to the
  same stage tables.
- `commentary.gd` — one new event id: `run_end` (host line varies
  BUSTED vs WRECKED).

## New modules
- `scripts/meta_state.gd` — plain RefCounted (NO autoload; main.gd owns
  one instance). Wallet, owned-perk set, save/load JSON.
- `scripts/perk_tree.gd` — static definition of categories/tiers/costs
  + `apply(tuning, power_index)`; the ONLY place perk effects exist.
- `scripts/shop_ui.gd` — CanvasLayer Control: tree layout, buy clicks,
  wallet label, GO RACING button. Pure UI; talks to meta_state only.
- `scripts/run_end.gd` — replaces the BUSTED-card tail: builds the
  summary (survived, payout, wallet), shows SHOP / RUN AGAIN buttons.

## Data
- `user://meta_save.json`:
  {wallet:int, perks:[ids], runs:int, best_survival:float, version:1}
  written on every purchase and every run-end (atomic: tmp+rename).
- `payout = int(survived * tuning.payout_per_sec)` — flat, time only
  (owner decision); payout_per_sec starts at 2.0.
- No other stores, no endpoints.

## Flow (main path)
1. `_ready`: load meta_save → meta_state; copy tuning;
   `perk_tree.apply(tuning_copy, owned)`; pass copy to everything
   (car spawn, director, damage math all already take tuning).
2. Run: unchanged chase gameplay.
3a. box-in → `_bust()` → setpiece → summary card BUSTED.
3b. condition <= 0 → `_wreck()`: freeze drive, car dies (smoke, stall),
    3 s hold → summary card WRECKED (no arrest setpiece).
4. Summary: payout computed → wallet += payout → save. Buttons:
   OPEN THE TREE (opens shop_ui overlay, game paused) / RUN AGAIN.
5. Shop: buys = wallet -= cost; perk owned; `perk_tree.can_buy` enforces
   tier chain. GO RACING → reload_current_scene (fresh run, new tuning).
6. Escalation: power_index = sum of perk costs / 100; director stage
   pursuer caps + creep ceiling multiplied by (1 + 0.15 * power_index),
   capped by tuning.pursuer_max.

## External
None. Offline save file only. (Roast LLM at :8080 stays as-is, optional.)

## Screens map to
- run_end.gd ← mockups/run-end.html
- shop_ui.gd ← mockups/shop.html
