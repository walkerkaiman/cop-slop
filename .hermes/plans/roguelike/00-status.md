# Status: Roguelike loop + perk-tree shop

- Gate 1 — Product: APPROVED 2026-11-27 (tweak: lives in NEW repo
  ~/Documents/Software-Repos/fugitive, seeded from cop-slop @859addf)
- Gate 2 — Architecture: in progress (02-architecture.md written, awaiting approval)
- Gate 3 — Program Design: pending
- Gate 4 — Slice plan: pending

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
