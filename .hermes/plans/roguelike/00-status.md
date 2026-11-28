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
(not yet written)

## Notes for a fresh session
- Existing design doc: .hermes/plans/design-v1.md (single-session chase is
  LOCKED there — this feature supersedes its session-end behavior; update
  it after Gate 1 approval)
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
