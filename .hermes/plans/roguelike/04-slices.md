# Slices: Roguelike loop + perk-tree shop

Vertical slices; each ends running + proven. Build in this order.

- [x] **Slice 1 — tracer bullet**: hardcoded wallet ($999) and one hardcoded
      owned perk; BUSTED card gains payout line + [OPEN THE TREE] [RUN
      AGAIN]; TREE opens a stub overlay with one buyable perk row; GO RACING
      reloads with engine_force +12% hardcoded. Whole loop visible end to
      end, everything stubbed. Proof: playtest window bust -> shop -> buy
      -> next run visibly faster (AUTO probe: top mph higher) + shop shot.
- [x] **Slice 2 — real wallet + save**: meta_state.gd (load/save atomic JSON,
      payout on run end, runs/best_survival). No stubs for money anymore.
      Proof: rogue_save_test green; two AUTO runs accumulate wallet in
      user:// save across process restarts.
- [x] **Slice 3 — real tree**: full 4x3 perk table + perk_tree.apply(tuning
      copy); magic numbers (engine_force etc.) move into tuning.gd; shop_ui
      rebuilt from mockup with tier-chain gating + wallet label. Proof:
      rogue_perk_test green; shop screenshot probe; AUTO run with two
      perks owned drives measurably faster/harder-gripped.
- [x] **Slice 4 — WRECKED fate**: condition 0 -> death-slide (wreck_hold) ->
      WRECKED card via same _end_run; roast learns verdict. Proof:
      rogue_wreck_test green (apply_damage(9999) -> [run] verdict=WRECKED,
      wallet saved).
- [x] **Slice 5 — cops scale**: director takes power_index, stage counts
      ceil-scaled + clamped; Ghost Run free-escape special case. Proof:
      rogue_escalation_test green; AUTO shot with high power_index shows
      more units at stage 0.
- [x] **Slice 6 — polish**: R-key gating, wallet chip on HUD during runs,
      buy sound blip, bust card sub-label uses real best_survival, save on
      every purchase, README + design-v1 note that chase loop superseded.
      Proof: desktop playtest by owner.

## Notes
- Slice 1 deliberately stubs meta_state/shop_ui but keeps the FINAL file
  names/locations so nothing gets thrown away later.
- Every slice commit = green: 4-arg headless suite + AUTO probe 0 errors.
