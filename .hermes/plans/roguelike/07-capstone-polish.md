# Capstone polish pass (owner ask 2026-12-10: "ultimate powerups aren't really
working well — improve them with visual effects, well designed physics and looks")

Spec 06-capstones.md stays the source of truth for WHAT each capstone is; this
pass is HOW they feel.

## Diagnosis (rendered AUTO probes on the free 3090, all four owned)
- ROOT VFX BUG: the dashcam post quad (art.gd attach_post) is a transparent
  draw sampling the pre-transparent screen copy — it painted over EVERY
  alpha-blended object. The tornado funnel (alpha) was literally invisible; the
  damage smoke too. Fix: post quad render_priority = MIN so FX draw after it.
- TORNADO: one flat translucent cylinder (invisible, see above) + a one-shot
  impulse "pop". No swirl, no debris, no read as weather.
- WRECKING BALL: (a) `_wreck_wall_near/_ahead` read `position` from
  intersect_shape results, which never carry one -> both always null (bearing-
  down trigger + tornado combo never fired); (b) proxy reclaimed 1.5 s after it
  comes to rest -> the building POPS BACK standing; (c) merged per-chunk trimesh
  collider re-closes after 4.5 s while the building visual is still away ->
  invisible wall; (d) one big box flying, no dust/debris/shake.
- FLIGHT88: nose yaws but velocity does not follow (car crabs sideways); no
  bank; hands-off climbs forever (power-off never settles: capstone contract
  FAIL); zero VFX for an 88 mph movie reference.
- MONSTER TRUCK: crush is just a box shove; cops keep chasing after being
  driven over.

## Changes
1. art.gd post quad render_priority MIN.
2. scripts/capstone_fx.gd: FX builders (soft puff texture, tornado rig with
   funnel shader shells + helix debris/dust particle shaders, dust burst, spark
   burst, flash light, fire trail, hover rig, thruster trail, crush FX).
3. TORNADO = vortex force field: per-body acceleration toward a target
   funnel-frame velocity (tangential swirl + eye-radius pull + lift), capture
   timer, then EJECT (tangential+outward+up) and knock-out. Funnel leans
   against travel, top-level (not rolling with the car).
4. WRECKING BALL: model-building colliders become per-chunk StaticBody3D
   compounds of one BoxShape3D per ring (shape meta ring) -> a hit names its
   building exactly and disables JUST that shape; rubble rests frozen in the
   street; the building returns only when the car is far away. Hit costs the
   car speed (wreck_hit_keep), shatter chunks + dust + camera shake.
5. FLIGHT88: velocity aligns to heading, bank roll, hands-off glide, landing
   flare; BTTF hover-wheel fold, blue hover glow, thruster trail, takeoff flash
   + twin fire trails.
6. MONSTER TRUCK: crush = flatten cop visual, sparks, knock-out (out of the
   box-in count), truck bump.
7. cop_car.gd knock_out(seconds): leaves "cops" group, lamps off, AI off, then
   dead (director recycles).
