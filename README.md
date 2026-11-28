# Cop Slop

Arcade cop-chase roguelike: steal a car in Tampa, outrun the cops as long as
you can, and every run-over — **BUSTED** (boxed in) or **WRECKED** (condition
hits 0, 3 s death-slide) — pays a flat bailout into a permanent wallet. Spend
it on the Tree, a Skyrim-style perk shop: Engine / Handling / Armor / Getaway,
3 tiers each, buying a perk unlocks the next one in its category. Everything
you buy is permanent, and the cops escalate with your power
(`police_director.scale_counts`, `x(1 + 0.15 * power_index)`, capped), side.

> The single-session chase design in `.hermes/plans/design-v1.md` is
> SUPERSEDED by the roguelike loop (see `.hermes/plans/roguelike/`).

## Controls

- WASD / throttle-brake-steer, handbrake; mid-run R reseats the car (−4 condition)
- On the run-end card: **OPEN THE TREE** (shop) or **RUN AGAIN** / R (fresh run)
- GO RACING exits the shop and starts the next run with owned perks applied

## Meta save

`user://meta_save.json` (atomic tmp+rename on every run end and purchase):
`{wallet, perks:[ids], runs, best_survival, version}`. Missing or corrupt file
re-safely defaults. Wallet chip rides the HUD during runs; payout is
`int(survived * tuning.payout_per_sec)` (2.0/s to start).

## Tests / probes (headless)

```bash
# contract tests
COPSLOP_QUIET=1 tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . \
  --script res://tests/rogue_save_test.gd        # rogue_save_test PASS
# ...same for rogue_perk_test, rogue_wreck_test, rogue_escalation_test

# whole-loop probe: bust -> shop -> buy -> measurably faster reload,
# HUD wallet chip, R-gating through the wreck death-slide
COPSLOP_QUIET=1 tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . \
  --script res://tests/rogue_loop_probe.gd       # ROGUE_LOOP_PROBE PASS

# autopilot regression drive (bar: zero SCRIPT ERROR lines)
COPSLOP_AUTO=1 COPSLOP_QUIET=1 tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path .
```

Locked perk ids (test contract): `v8_swap, nitro_injection,
forged_internals, sport_tires, race_suspension, all_wheel_drive,
reinforced_bumper, roll_cage, run_flats, loud_pipes, grease, ghost_run`
(ghost_run is special-cased in main.gd — one free box-in escape).
