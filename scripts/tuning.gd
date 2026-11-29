extends Resource
## Cop Slop tunables (decision 16: every physics/stage/damage number lives here)

# ---- stage ladder (decision 16b: time-keyed, but compressed — owner:
# it must feel ridiculous by ~2 minutes; old ladder peaked at 4 min) ----
@export var stages: Array = [
	{"t": 0.0,   "pursuers": 2, "cutters": 0, "spikes": false},
	{"t": 30.0,  "pursuers": 4, "cutters": 1, "spikes": false},
	{"t": 75.0,  "pursuers": 6, "cutters": 2, "spikes": true},
	{"t": 120.0, "pursuers": 8, "cutters": 3, "spikes": true},
]
@export var creep_period := 45.0   # density creep every 45 s after the last stage
@export var pursuer_max := 9
# Slice 5: cop-escalation scalar fed into director.scale_counts by the
# player's power_index (sum of owned perk costs / 100). 0.15 = +15% cops per
# full power point, matching the locked contract in tests/rogue_escalation_test.
@export var power_cop_scale := 0.15

# ---- fugitive car (Slice 3: MOVED OUT of main.gd's wheel hardcodes) ----
# base per-drive-wheel engine force; perk_tree multiplies it, main negates it
# for the -Z-forward Jolt sign convention.
@export var engine_force := 6200.0

# ---- run payout (Slice 2: the bail fund the end card pays) ----
@export var payout_per_sec := 2.0    # $ per second survived, floored to int

# ---- beer can pickups (risk/reward: greed pays, cops escalate sooner) ----
@export var can_count := 150           # cans scattered per run
@export var can_payout := 15           # $ per can banked at run end
@export var can_stage_boost := 0.12    # director stage-clock multiplier added per can
@export var can_scale := 4.5           # visual scale (4.5x = 55 cm can, readable at speed)
@export var can_trigger := 6.0         # pickup box half-extents (m)
@export var brew_drunk_at := 30        # brews collected = fully-drunk screen

# ---- trick system (Tony-Hawk-style air + spin scoring) ----
@export var ramp_count := 18          # launch ramps scattered on streets
@export var barrel_ramp_count := 6    # banked kickers that induce barrel rolls
@export var trick_air_min := 0.35      # s airborne before it counts as a trick

# ---- damage: ONE scalar, floor-clamped, never repaired (decision 10) ----
@export var impact_threshold := 5.0    # m/s delta-v before an impact counts
@export var impact_per_ms := 2.2       # condition lost per m/s of impact
@export var impact_hit_cap := 35.0     # one crash is never worse than this
@export var top_speed_floor := 0.5     # condition 0 = 50% top speed (drivable wreck)
@export var grip_full := 3.5
@export var grip_wrecked := 2.1
@export var wobble_below := 0.5        # condition fraction where wobble/pull starts
@export var cond_thresholds: Array = [75.0, 50.0, 25.0]  # commentary cue points

# ---- wreck fate (Slice 4) ----
@export var wreck_hold := 3.0          # s of the dead-engine death-slide before the run-end tail

# ---- capstone: FLIGHT88 (tier-3 speed special, 88 mph = off the road) ----
# Additive knobs only: with the perk unowned none of these are read.
@export var flight_launch_mps := 39.3    # 88 mph forward = liftoff trigger
@export var flight_hold_mps := 30.0      # first cut point while airborne
@export var flight_settle_mps := 22.0    # below this the slimming stops for good
@export var flight_gravity_scale := 0.25 # gravity while levitating (slimmed)
@export var flight_lift_g := 9.0         # levitation thrust, in g of lift
@export var flight_max_climb := 3.5      # m/s climb cap: a hover, not a mortar
@export var flight_kick_mps := 4.0       # initial upward kick on liftoff (m/s)
@export var flight_drag := 2.5           # air drag while levitating (power-off stall)
"""
@param flight_air_max_s s of thrust a single launch gets before the funnel quits.
@param flight_max_lift m of clearance the funnel will fight for before it quits.
The launch is a bounded hop, not a flight to the county line: whichever cap hits
first ends it. Both are kept low on purpose - the city roofs sit at 7-16 m and a
car that drifts up into that band stops being a chase car - and the time cap is
also what ends a launch the throttle is still holding, so the car comes back down
under the player instead of staying up there.
@example flight_air_max_s = 2.2
@example flight_max_lift = 4.0
"""
@export var flight_air_max_s := 2.2      # one launch lasts at most this long
@export var flight_max_lift := 4.0       # m of clearance before the thrust quits
@export var flight_landing_grace := 1.0  # s of no impact damage after touchdown
@export var flight_relaunch_delay := 1.5 # s on the ground before it lifts again
"""
@param flight_drop_g extra g of downward pull once the thrust cuts: the funnel
 drops what it was holding, so the car comes back to the road instead of
 floating there on its real weight.
@param flight_drop_s s of that downward pull after a launch ends.
@example flight_drop_g = 1.6
@example flight_drop_s = 2.5
"""
@export var flight_drop_g := 1.6
@export var flight_drop_s := 2.5

# ---- capstone: TORNADO (tier-3 chaos special: everything close gets yeeted) ----
@export var tornado_radius := 18.0       # funnel area radius (m)
@export var tornado_lift_mps := 7.0      # upward yeet dv (m/s)
@export var tornado_push_mps := 5.0      # radial outward yeet dv (m/s)
@export var tornado_spin_rads := 8.0     # target tumble rate (rad/s)
@export var tornado_cooldown := 3.0      # s before the same body gets hit again

# ---- capstone: WRECKING BALL (tier-3: hard hits knock buildings loose) ----
# Additive knobs only: with the perk unowned none of these are read.
@export var wreck_hit_dv := 8.0      # m/s of car delta-v before a building hit counts
"""
@param wreck_step_dv the m/s the car may lose in a SINGLE physics step before the
wrecking ball treats that step as an impact. The window check alone reacts half a
second late, which is exactly when the car is still inside the wall.
@example wreck_step_dv = 2.0
"""
@export var wreck_step_dv := 2.0     # m/s lost in one physics step = an impact
@export var wreck_pool := 6          # debris bodies, reused map-wide (never per building)
"""
@param wreck_chunks how many pool bodies get stood up at one collapsing building:
2-4 stacked slabs approximating the footprint, shoved the way the car was going.
@param wreck_dv_mps shove speed given to those slabs (m/s, impact direction).
@example wreck_chunks = 3
@example wreck_dv_mps = 6.0
"""
@export var wreck_chunks := 3
@export var wreck_dv_mps := 6.0
"""
@param wreck_reach_m how far from the car a wall can still be billed to it. The
Tampa grid puts facades 12-20 m off the centreline and whole stretches of the
outlier roads have no building within 60 m, so a tight radius means the swap
almost never fires on the streets the perk was bought for, and a radius that is
too wide starts on buildings that were never near the crash.
@example wreck_reach_m = 22.0
"""
@export var wreck_reach_m := 22.0
"""
@param wreck_roll_mps the speed at which the ball starts taking the wall you are
bearing down on, before the nose gets there. Streets put their facades 15-20 m
off the centreline, so waiting for a perpendicular hit means the perk almost
never reads as owned while you are doing something worth owning it for.
@example wreck_roll_mps = 18.0
"""
@export var wreck_roll_mps := 18.0
"""
@param wreck_rearm_s shortest gap between two buildings being knocked loose, so
a straight fast run through a block costs one facade, not every facade in it.
@example wreck_rearm_s = 1.0
"""
@export var wreck_rearm_s := 1.0
"""
@param wreck_repeat_s how soon the SAME facade can be taken again. The pile out
front of the car is what stops it, so a face that has been driven past has to be
breakable again inside the same run: reusing the swap's own timeout here means a
second pass down the same street finds every building it already hit immune.
@example wreck_repeat_s = 6.0
"""
@export var wreck_repeat_s := 6.0
"""
@param wreck_chunk_kg mass of a base-sized chunk. Light rubble gets swept aside
by a car at 30 m/s; the pile has to answer the car, which is the swap's point.
@example wreck_chunk_kg = 2400.0
"""
@export var wreck_chunk_kg := 2400.0
"""
@param wreck_range_m debris further than this from the car goes back to the pool
(so the proxy never sits across the map) and the static chunk stands again.
@example wreck_range_m = 150.0
"""
@export var wreck_range_m := 150.0
"""
@param wreck_yeet_s how long a body the tornado has thrown stays on the wrecking
ball's watch list: long enough for one hop across a lane, short enough that a
cop tumbling down a block later cannot credit a crash to that throw.
@example wreck_yeet_s = 2.5
"""
@export var wreck_yeet_s := 2.5
"""
@param wreck_yeet_dv m/s a thrown body has to lose to count as having ARRIVED at
something: the capstones combo the plan spells out is tornado yeets a cop into a
building and the wrecking ball finishing it.
@example wreck_yeet_dv = 4.0
"""
@export var wreck_yeet_dv := 4.0
"""
@param wreck_yeet_reach_m how close a building has to be to the thrown body for
that building to be the one it hit.
@example wreck_yeet_reach_m = 5.0
"""
@export var wreck_yeet_reach_m := 5.0
"""
@param wreck_hold_s how long a knocked building stays dynamic. The slabs are
reclaimed when they have all come to rest (or after this timeout), whichever
comes first, and the static building goes back up.
@example wreck_hold_s = 20.0
"""
@export var wreck_hold_s := 20.0

# ---- spike strips (decision 6: scripted phase event, not AI) ----
@export var spike_interval := 26.0     # s between strip deployments (stage 3+)
@export var spike_lead := 160.0        # m ahead on the player's projected path
@export var spike_min_speed := 10.0    # m/s; no strips for a stopped player
@export var spike_max_active := 2
@export var strip_lifetime := 30.0
@export var strip_width := 13.0
@export var spike_damage := 38.0       # feeds the same scalar

# ---- commentary taxonomy thresholds (decision 11) ----
@export var offroad_dist := 16.0       # m from nearest road node => off-road event

# ---- traffic (decision 12: obstacles sharing the cop pathfinding system) ----
@export var traffic_count := 24
@export var traffic_spawn_min := 150.0
@export var traffic_spawn_max := 650.0
@export var traffic_despawn := 1400.0
@export var traffic_speed_factor := 0.9  # fraction of the graph edge speed limit

# ---- police helicopter (aviation escalation element, stage-gated) ----
## Stage INDEX at which aviation arrives. Kept as a tunable so the director
## keys heli spawning off the time-keyed ladder exactly like cop counts.
@export var heli_stage := 2            # stage index aviation arrives (stage 2 sings 'aviation is up')
@export var heli_altitude := 28.0      # follow/cruise hover altitude above the car (m)
@export var heli_min_altitude := 8.0   # never dive below this (cleans the skyline, no building hits)
@export var heli_swoop_altitude := 14.0  # altitude during the close pass, above the car (m)
@export var heli_follow_lag := 14.0    # horizontal stand-off behind the car in cruise (m)
@export var heli_pullout_dist := 26.0  # horizontal distance after pulling out of a swoop (m)
@export var heli_swoop_grace := 4.0    # s before the first swoop after spawn
@export var heli_swoop_period := 10.0  # s between successive swoops (nominal 10-14)
@export var heli_steering := 3.0       # horizontal tracking rate toward targets (1/s, exponential)
@export var heli_max_speed := 34.0     # max horizontal m/s during a pass

# ---- art pass (decision 12: material-realistic "footage" look) ----
@export var hdri := "kloofendal_48d_partly_cloudy_puresky"  # assets/hdri key
@export var fog_density := 0.0012
@export var grain := 0.02         # dashcam sensor grain (strongest in shadow)
@export var barrel := 0.03        # wide-lens barrel distortion
@export var chroma := 0.0018      # lens chromatic aberration
@export var vignette := 0.38
@export var palms_max := 420      # destructible palm scatter budget
