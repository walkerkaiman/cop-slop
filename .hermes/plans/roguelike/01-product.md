# Product: Roguelike loop + perk-tree shop

## Problem
Every chase is the same car against the same cops. After you get cuffed
(or your car totals), there is no reason to press R again — nothing was
earned, nothing grew, next run feels identical. The game has no "why
am I playing again."

## The loop
1. **Run** — steal a stock car, run from Tampa PD as long as you can.
2. **Run over** — BUSTED (box-in arrest) or WRECKED (car condition hits 0).
3. **Cash out** — a flat payout from how long you lasted, added to your
   wallet. Wallet survives between runs; a bad run still pays.
4. **The tree** — spend cash on a Skyrim-style perk tree: categories of
   upgrades, each a chain of levels. Buying a perk unlocks the next one
   in that category. Everything you own carries into every future run.
5. **Run again** — cops escalate with your power so the tree never
   out-muscles the game permanently.

## Success metric
Median survival time grows from run 1 to run 5 in a fresh 5-run session,
and at least one perk is bought by run 3. (Tracked from the run log the
game already prints.)

## Announcement
Cop Slop now plays as a roguelike. Every chase ends in handcuffs or a
wreck — and every end pays cash that grows a permanent skill tree:
Engine, Handling, Armor, and Getaway branches you unlock level by level,
Skyrim-style. Ten minutes in, you're not driving the stolen Civic anymore
— you're driving something meaner. The department upgrades too.
How long can you stay free?

## Screens
- mockups/run-end.html — end-of-run card (BUSTED / WRECKED), payout line,
  wallet total, two buttons: SHOP / RUN AGAIN
- mockups/shop.html — the perk tree: 4 category columns, 3 perk levels
  each, owned/permanent styling, locked/dimmed next-tier, "go racing"
  exit button

## Deliberately NOT in scope
- Per-run draft cards / resets (owner chose permanent progression)
- New cities, difficulty modes, or unlocks gated by bosses
- Anything touching Mode B (THE INTERVIEW)
