# Status: Roguelike loop + perk-tree shop

- Gate 1 — Product: APPROVED 2026-11-27 (tweak: lives in NEW repo
  ~/Documents/Software-Repos/cop-slop — seeded from old cop-slop @859addf as
  "fugitive", then renamed INTO cop-slop 2026-11-27; the old cop-slop repo
  incl. Mode B (THE INTERVIEW) was DELETED unpushed by owner order, no
  archive)
- Gate 2 — Architecture: APPROVED 2026-11-27
- Gate 3 — Program Design: APPROVED 2026-11-27
- Gate 4 — Slice plan: APPROVED 2026-11-27 (owner: implementation delegated
  to another agent; Hermes holds spec+tests per standing convention)

## Handoff for the implementing agent
- RED contract tests exist (verified failing on the right seams 2026-11-27):
  tests/rogue_save_test.gd (Slice 2), rogue_perk_test.gd (Slice 3),
  rogue_wreck_test.gd (Slice 4), rogue_escalation_test.gd (Slice 5).
- Run: tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . \
      --script res://tests/<name>.gd   (wreck test needs COPSLOP_QUIET=1)
- RULE: do not modify any file in tests/. Contract names/numbers are locked
  in 03-program-design.md "Locked contract names".
- Regression bar every slice: existing AUTO shot probe 0 error lines;
  tests for COMPLETED slices all PASS; not-yet-built slice tests may only
  fail as preload/parse errors on their missing seam (never assertion FAIL).

## Decisions locked by owner (2026-11-27, pre-gate)
- PERMANENT upgrades: purchases stack forever across runs (lite meta-progression)
- Money = flat end-of-run payout keyed to survival time ONLY
- Run ends on arrest OR wrecked car (condition hits 0)
- Shop = Skyrim-style tree: categories with tiered perks; a perk unlocks
  the next level in its category when bought

## Slices
(fully written in 04-slices.md — ALL IMPLEMENTED + VERIFIED 2026-11-27;
see 04-slices.md checkboxes and commit history e5dbf19..320b606)

- Slice 1-6 + Ghost Run + WRECKED + escalation: DONE. All contract tests
  green (rogue_save / rogue_perk / rogue_wreck / rogue_escalation /
  rogue_ghost / rogue_loop_probe 35 assertions) + AUTO headless regression
  0 SCRIPT ERROR.
- Asset integration (2026-11-27, commits 2bfc104/778211b/320b606): art team
  GLBs wired via scripts/model_lib.gd (manifest-driven, meta model_id tags,
  contract test tests/rogue_models_test.gd). Vehicles (player/cop/traffic,
  wheels on physics nodes), cop_pawn, spike strip, palms, 24 props,
  36 buildings (landmark-rings pass, capped 380, box collision, category
  stand-in materials until the paint pass). CC0 chase siren in
  assets/audio (CREDITS.md).

## Remaining gates (out of Hermes' hands)
- Owner desktop playtest (slice-6 proof gate): bust -> shop -> buy ->
  next run visibly faster; watch FPS with 380 building models live.
- Art agent: per-building paint (building GLBs carry category stand-in
  materials now), 4 items finished AFTER the promotion (live check next
  run: church/fire_station/school/water_tower all promoted 36/36).
- police_helicopter asset exists but has NO gameplay contract in this plan
  (escalation is count-based) — do not wire it without an owner gate.

## Notes for a fresh session
- Parse JSON failed ERROR at save-test corrupt-file branch is EXPECTED
  (the test writes '{not json' on purpose); the boot path never prints it.
- Pause menu (ESC/P) + settings live in scripts/pause_menu.gd +
  game_settings.gd (user://settings.json) — added post-plan at owner ask.
- Commentary pool: 66+130 original GTA-toned lines in
  data/commentary/tampa.json (owner-directed, commit 2ece989).
- Repo plans live in .hermes/plans/ (NOT docs/plans/)
- Mode B "THE INTERVIEW" is a separate product; untouched by this feature

## Art assets (2026-11-27)
- 24 game-ready GLBs in assets/models/ (+ manifest.json): 7 vehicles, 2 rigged
  pawns, 10 props, 5 procedural. Pipeline + how to redo one: art/README.md.
- Vehicles are segmented (wheels, driver door on its hinge, bumpers, cop
  lamps, helicopter rotor). Pawns sit on the Universal Animation Library
  skeleton (CC0) with 14 clips each mapped to the bust/wreck events: cop =
  idle, walk, jog, sprint, aim, door_open, yank, shove, escort, cuff_kneel,
  radio, talk, idle_arms_folded, drive; perp = idle, drive, hit, knockback,
  collapse, get_up, dragged, cuffed, deny, plead, stagger, walk, sit_curb, dance.
- NOT wired into the game yet: scripts still build box placeholders
  (main.gd car, cop_car.gd, cop_pawn.gd, spike strip, rooftop/palm scatter).
  Wiring notes: origins are at ground centre; wheel positions and radius are
  per vehicle in the manifest and differ from main.gd's VehicleWheel3D numbers
  (0.42, +-0.9/+-1.4); pawns face -Z through a turned root node.
