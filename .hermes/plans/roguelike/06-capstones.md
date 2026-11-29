# Capstone perks: tier-3 specials (owner-directed 2026-11-28)

Owner decision: each perk category gets a TIER 3 capstone with a SPECIAL
ABILITY (not another stat multiplier). These are the locked four:

## ENGINE: FLIGHT @ 88 MPH
- Above 88 mph the car lifts off and flies: engine force steers, gravity
  slims down; the lift is a movie-reference launch.
- Below ~50 mph (or when the driver brakes) it settles back to the road.
- Landings must use the trick system's clean-landing grace (no impact
  damage for upright wheels-first touchdowns).
- Build: lift mode in main.gd _drive keyed on speed_fwd > 39.3 m/s +
  perk flag; camera already tracks rigidly.

## ARMOR: WRECKING BALL
- Buildings take physics hits and get knocked around.
- Budget approach (do NOT convert the whole city): a hit building swaps
  its merged mesh chunk for a dynamic RigidBody debris proxy (small pool,
  reused across the map); untouched buildings stay static/merged.
- Hard hits from the player (or yeeted cops — see GETAWAY) trigger the
  swap; debris despawns when out of range and the static mesh returns.

## HANDLING: MONSTER TRUCK
- The car just has GIGANTIC wheels: massive wheel radius/scale, raised
  suspension, drives OVER cop cars, traffic, and curbs; crushes what it
  rolls over.
- Build: wheel visual + VehicleWheel3D radius/rest_length from a perk
  flag; collision box raised; crush = contact damage to cop cars
  (they already take delta-v).

## GETAWAY: TORNADO (always-on)
- NOT a button. A radius parented to the car that YEETS anything that
  gets close: cops, traffic, debris.
- Radial impulse + spin on any physics body entering the radius
  (Area3D on the car, like the brew trigger but applying impulses).
- TORNADO VISUAL around the car: a rotating particle column / mesh shell
  sized to the radius, visible when the perk is owned.
- Tuning: radius (~15-25 m), impulse strength, cooldown or knock-out
  duration so a parked cop can't perma-yeet.

## Shop wiring
- CATEGORIES gains a 4th tier entry per category; mods carry flags
  (e.g. "capstone": "flight88") consumed by main.gd, not just multipliers.
- Costs: endgame prices (1000-2000) — these are the "you won the shop"
  purchases. Session-scoped per the UX loop doc (05).
- Capstones COMBO by design: fly over the chase, land, tornado yeets
  cops into a building, wrecking-ball physics finishes it.

## Verification
- RED contract tests per capstone (tests/ are off-limits to the
  implementer's editor? no — implementer owns impl; tests per standing
  convention): flight lifts above 39.3 m/s, tornado impulse applied to a
  cop body entering radius, monster wheels over a cop car, building swap
  on hard hit.
- AUTO probe must stay 0 SCRIPT ERROR with all four flags force-enabled
  (env hooks COPSLOP_CAPSTONE=flight88,tornado,monster,wrecking).