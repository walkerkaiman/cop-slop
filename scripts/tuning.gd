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
