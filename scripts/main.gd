extends Node3D
## Greybox main: loads city, spawns arcade car + chase cam, HUD speed/time.

@export_dir var city_dir := "res://data/cities/tampa"  # scenes/synth.tscn overrides to the generative city

const PoliceDirectorScript := preload("res://scripts/police_director.gd")
const TrafficDirectorScript := preload("res://scripts/traffic_director.gd")
const BeerPickupsScript := preload("res://scripts/beer_pickups.gd")
const DrunkVisionScript := preload("res://scripts/drunk_vision.gd")
const TrickSystemScript := preload("res://scripts/trick_system.gd")
const IntroVideoScript := preload("res://scripts/intro_video.gd")
const TuningScript := preload("res://scripts/tuning.gd")
const ArtScript := preload("res://scripts/art.gd")
const UiSkin := preload("res://scripts/ui_skin.gd")
const MetaScript := preload("res://scripts/meta_state.gd")
const ShopUIScript := preload("res://scripts/shop_ui.gd")
const PauseMenuScript := preload("res://scripts/pause_menu.gd")
const AttractScript := preload("res://scripts/attract_screen.gd")
const GameSettingsScript := preload("res://scripts/game_settings.gd")
const PerkTreeScript := preload("res://scripts/perk_tree.gd")
const ModelLibScript := preload("res://scripts/model_lib.gd")
const Layers := preload("res://scripts/collision_layers.gd")
const CapstoneFX := preload("res://scripts/capstone_fx.gd")

# roguelike meta: wallet / owned perks / run stats, saved to user:// (Slice 2)
var meta: RefCounted

var tuning: Resource
var car: CarFlos
var _palm_cull_t := 0.0
const PALM_VIEW_R2 := 170.0 * 170.0  # metres^2; palms beyond this hide their GLB
var chase_cam: Camera3D
var hud: Label
var _rec_lamp: Label              # blinking REC on the HUD plate
var subs_label: Label
var commentary: Node
var CommentaryScript := preload("res://scripts/commentary.gd")
# commentary taxonomy state (decision 11)
const SPEED_MILESTONES_MPH := [100, 120, 140, 160]
var _milestone_i := 0
var _offroad_check := 0.0
var _offroad_for := 0.0
var _offroad_armed := true
var _boxin_armed := true
var police: Node3D
var traffic: Node3D
var city_world = null   # the loaded city (Node3D, city_loader.gd): untyped on
# purpose - the WRECKING BALL asks it which building a strike hit, and that is a
# dynamic call, not something main.gd should hard-depend on
var survived := 0.0
var caught := false
var _wrecked := false   # Slice 4: true once condition 0 triggers the death-slide
var box_timer := 0.0
var busted_t := 0.0
var _shot := false
var _shot_frames := 0
# decision 10: ONE damage scalar. Hidden second clock, no HUD bar —
# smoke/sparks/wobble are the gauge. Never repaired.
var condition := 100.0
var _prev_v := Vector3.ZERO
var _smoke: GPUParticles3D
var _sparks: GPUParticles3D

const Cabinet := preload("res://scripts/cabinet.gd")
var _card_nav := Cabinet.new()
var _card_buttons: Array[Button] = []

func _ready() -> void:
	Cabinet.install()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	_shot = "--shot" in OS.get_cmdline_user_args()
	_debug_on = OS.has_environment("COPSLOP_DEBUG")
	tuning = TuningScript.new()
	_engine0 = float(tuning.engine_force)  # pre-perk baseline (see _drive)
	meta = MetaScript.new()
	meta.load_save()
	# Probe/test seam: COPSLOP_CAPSTONE force-owns capstone perks at boot so a
	# probe can watch a capstone behavior without touching user://save.
	_force_capstones()
	# TEST MODE (owner request 2026-11-29, "until I say"): every perk +
	# capstone is owned at boot in interactive play. Runtime-only (never
	# saved). Off under COPSLOP_AUTO / COPSLOP_QUIET (the headless suites
	# assert their own perk flows) and with COPSLOP_ALLPERKS=0.
	_grant_test_perks()
	# Slice 3: owned perks mutate THIS tuning instance before the car exists, so
	# every downstream consumer (wheels, damage, spikes) sees the bought car.
	PerkTreeScript.apply(tuning, meta.perks)
	# ESC/P pause menu: boots with persisted settings applied (master volume).
	GameSettingsScript.apply_master(float(GameSettingsScript.load_all().get("master", 1.0)))
	# Intro clips are NO LONGER a run-start video. They are the capstone
	# easter egg: the first boot after a capstone perk is newly owned plays
	# one clip (all currently owned flags get marked seen at trigger time).
	# Clips are pre-converted with bake/convert_intro.sh (no runtime ffmpeg).
	# idle/attract: the game BOOTS on the attract title (owner call: idle
	# screen, no music) and also re-arms when the run-end card sits
	# untouched. The capstone easter egg waits for the first keypress —
	# gameplay start — instead of playing over the title.
	_last_input_msec = Time.get_ticks_msec()
	_attract_s = float(OS.get_environment("COPSLOP_ATTRACT_S")) \
		if OS.has_environment("COPSLOP_ATTRACT_S") else _attract_s
	if _allow_boot_attract() and not _session_live:
		# THE INTRO SCREEN STARTS A FRESH SESSION (owner call 2026-12-10):
		# whatever the last session bought is gone — wallet and power-ups
		# reset (records like best_survival / caps_seen stay). Only a real
		# launch lands here: RUN AGAIN / restart reloads carry _session_live
		# and go straight into the next run with the purchases intact.
		_reset_session()
		# BOOT TITLE ONLY (owner call): the playable game is not built at
		# all — no city, no car, no police, no HUD, no engine audio. The
		# first keypress runs _build_run() from _end_attract().
		_env_built = true
		ArtScript.build_environment(self, tuning)  # sky + ground behind the card
		_egg_pending = true
		_attract_boot = true
		_begin_attract(true)
	else:
		_build_run()
		_play_capstone_egg()
	var pause_menu: CanvasLayer = PauseMenuScript.new()
	pause_menu.name = "PauseLayer"
	add_child(pause_menu)
	pause_menu.meta = meta
	pause_menu.idle_seconds = _attract_s
	pause_menu.idle_expired.connect(_abandon_pause)

func _abandon_pause() -> void:
	_session_live = false
	get_tree().call_deferred("reload_current_scene")

## THE PLAYABLE GAME. Under the boot title this runs ONLY on the first
## keypress — until then there is no city, no car, no police, no HUD and no
## engine audio (owner call: the title is just the screen, not a live game
## behind it). Headless/AUTO/QUIET boots call this straight from _ready.
func _build_run() -> void:
	if not _env_built:
		_env_built = true
		ArtScript.build_environment(self, tuning)
	var loader := CityLoaderScript.new()
	loader.city_dir = city_dir
	loader.tuning = tuning
	add_child(loader)
	city_world = loader
	_spawn_car()
	ArtScript.attach_post(chase_cam, tuning)
	_spawn_police()
	_spawn_pickups()
	_build_hud()
	if not OS.has_environment("COPSLOP_QUIET"):
		_setup_engine_audio()
		_setup_chase_siren()

## COPSLOP_CAPSTONE="flight88,tornado" (or "all") -> own those capstones' perks
## for this process only (nothing is written to the save). Flag names are the
## `capstone` field on the tier-3 entries of perk_tree.CATEGORIES.
var _test_perks_on := false
## True from the first keypress on the intro title until the next intro/idle
## screen. Static: it survives reload_current_scene (RUN AGAIN, pause-menu
## restart) — the only reloads that must NOT bounce through the title and
## wipe what the player just bought in the shop.
static var _session_live := false

## Fresh session: no money, no power-ups, on disk too (so a crash/quit on the
## title can't resurrect them). Records (best_survival, caps_seen, runs) stay.
func _reset_session(fresh_tuning: bool = true) -> void:
	meta.wallet = 0
	meta.perks.clear()
	trick_score = 0
	cans = 0
	if _drunk != null:
		_set_intoxication(0.0)
	meta.save_now()
	_test_perks_on = false
	if fresh_tuning:
		tuning = TuningScript.new()  # perk mods were baked into the old instance
		_engine0 = float(tuning.engine_force)
	if _dbg_print:
		print("[session] reset: wallet 0, power-ups cleared")

func _grant_test_perks() -> void:
	# TEST MODE (everything owned) ended with the owner's 2026-12-10 call that
	# purchases reset at the intro/idle screen; opt back in with
	# COPSLOP_ALLPERKS=1.
	if _test_perks_on or OS.get_environment("COPSLOP_ALLPERKS") != "1":
		return
	if OS.has_environment("COPSLOP_AUTO") or OS.has_environment("COPSLOP_QUIET"):
		return
	for pid in PerkTreeScript.BY_ID:
		meta.perks[String(pid)] = true
	_test_perks_on = true
	if _dbg_print:
		print("[test-mode] all perks owned (COPSLOP_ALLPERKS=0 disables)")

func _allow_boot_attract() -> bool:
	# the title screen is an interactive-play feature: every headless probe
	# runs under COPSLOP_AUTO or COPSLOP_QUIET and must drive immediately;
	# COPSLOP_ATTRACT_BOOT=0 opts out for humans too
	return _attract_s > 0.0 \
		and not OS.has_environment("COPSLOP_AUTO") \
		and not OS.has_environment("COPSLOP_QUIET") \
		and OS.get_environment("COPSLOP_ATTRACT_BOOT") != "0"

func _force_capstones() -> void:
	if not OS.has_environment("COPSLOP_CAPSTONE"):
		return
	var raw := String(OS.get_environment("COPSLOP_CAPSTONE")).to_lower()
	var want := {}
	for f in raw.split(","):
		var flag := String(f).strip_edges()
		if flag != "":
			want[flag] = true
	for pid in PerkTreeScript.BY_ID:
		var perk: Dictionary = PerkTreeScript.BY_ID[pid]
		var capstone := String(perk.get("capstone", ""))
		if capstone != "" and (want.get("all", false) or want.has(capstone)):
			meta.perks[String(pid)] = true
			if _dbg_print:
				print("[capstone] forced ", pid)

## True when an owned perk carries this capstone behavior flag — the tier-3
## specials are behavior switches, not tuning mods (see perk_tree.gd).
func _owns_capstone(flag: String) -> bool:
	for pid in meta.perks:
		if not bool(meta.perks[pid]):
			continue
		var perk: Dictionary = PerkTreeScript.BY_ID.get(String(pid), {})
		if String(perk.get("capstone", "")) == flag:
			return true
	return false

## Intro video: freeze the world (cops, timers, everything) while the clip
## plays on top; resume gameplay and start the music when it ends/skips.
func _play_intro_video() -> void:
	if IntroVideoScript.clip_list().is_empty():
		return
	get_tree().paused = true
	var intro := IntroVideoScript.new()
	intro.name = "IntroVideo"
	intro.finished.connect(_intro_done)
	add_child(intro)
	if _debug_on:
		print("[intro] playing, world paused")

func _intro_done() -> void:
	get_tree().paused = false
	if _debug_on:
		print("[intro] done, gameplay starts")

var CityLoaderScript := preload("res://scripts/city_loader.gd")

## Tuning baselines captured BEFORE perk mods (Slice 3) so _drive can map
## perk boosts + condition sag onto Flos' power_scale / traction without
## hardcoding the authored constants.
var _engine0 := 1.0
var _traction0 := 100.0

# Flos physics (vendor/rvce, MIT): RigidBody3D + suspension raycasts + a
# GRIP/AIR/BARREL state machine — barrel rolls off the banked kickers are a
# real emergent behavior, not a scripted tween. Frame convention: the body
# drives toward local +X, so the -Z-forward GLB visual hangs off a -90 deg
# yaw and every fwd read uses basis.x (old -basis.z math retired).
# body origin -> wheel contact patch at rest; 0.81 with the stock 0.35 wheels,
# taller on the MONSTER TRUCK stance (see _spawn_car). Consumers that raycast
# for the road under the car (trick system) read this.
var _ride := 0.81
var _wheel_geo := {}          # spawn-time wheel radius / rest / half-track / centre drop
var _wheel_vis: Array = []    # the spinning wheel visuals (hidden while hover wheels fold)

func _spawn_car() -> void:
	# MONSTER TRUCK capstone: ONE stance switch drives the whole build — giant
	# wheels, longer spring travel, a taller chassis box hung at the SAME height
	# over the road, a lifted shell, and a matching spawn drop. Everything here
	# collapses to the stock numbers when the perk is not owned.
	var monster := _owns_capstone("monster_truck")
	var wr := 1.15 if monster else 0.35   # physics + visual wheel radius
	# rest stays SHORT-ish on purpose: ride height = wheel_c + wr must stay
	# under 1.85 m so the frozen wrecking-ball test's +1.5 m re-place never
	# spawns the chassis box buried in the asphalt (the solver launches the car)
	var rest := 0.4 if monster else 0.2   # SuspensionFlos rest length
	var tz := 1.05 if monster else 0.681  # half track: monster stands wide
	# 0.35 mount drop + the spring sagging ~0.09 under 1500 kg + the radius
	var wheel_c := 0.35 + rest - 0.09
	_ride = wheel_c + wr
	_wheel_geo = {"r": wr, "rest": rest, "tz": tz, "c": wheel_c}
	_wheel_vis.clear()
	car = CarFlos.new()
	car.mass = 1500.0
	# Forces do NOT wake a sleeping body in Godot — only impulses/contacts do.
	# Flos drives purely through continuous apply_force, so once the landed
	# car falls asleep it is dead in the water. The demo .tscn sets this too.
	car.can_sleep = false
	# Low CoM like before; Flos' state machine handles air/barrel rotation
	# itself, so no extra anti-flip damping.
	car.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	car.center_of_mass = Vector3(0.0, -0.4, 0.0)
	# keep the game's collision contract (demo scene had layer 0):
	# world=1, traffic/cops=2, ramming cops=4
	car.collision_layer = 1
	car.collision_mask = 1 | 2 | 4
	var pmat := PhysicsMaterial.new()
	pmat.friction = 0.2  # chassis drag is not the steering model; wheels are
	car.physics_material_override = pmat
	# Art pass: the greybox BoxMesh is replaced by the art team's player_car glb.
	# CollisionShape3D + contact monitor + smoke/sparks stay EXACTLY as before;
	# only the visual mesh changes. The baked wheel meshes are hidden because a
	# separate wheel visual is attached to each physics Wheel node below.
	var body := ModelLibScript.attach(car, "player_car",
		["wheel_fl", "wheel_rl", "wheel_fr", "wheel_rr"])
	if body != null:
		body.rotation.y = -PI / 2.0  # authored -Z forward -> body +X forward
		# wells land on the resting wheel centers (attach -0.35 + ~0.075 droop
		# with the short 0.16 rest length); -0.43 - 0.35 = -0.78 body offset.
		# monster truck: the shell climbs with the wheel centers (same well fit),
		# which is what lifts the body off the road.
		body.position = Vector3(
			0.0, -0.775 - (wheel_c - 0.46) + (0.5 if monster else 0.0), 0.0)
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.4, 0.9, 2.0)  # long axis on X now (Flos frame)
	if monster:
		# Tall box, hung so its underside still rides ~0.35 m over the road: the
		# chassis keeps contact with a cop car (no contact = no crush) but the
		# shove lands below the CoM, so traffic gets thrown instead of the car.
		box.size = Vector3(4.4, 1.7, 2.0)
		col.position = Vector3(0.0, 0.85 - (_ride - 0.35), 0.0)
	col.shape = box
	car.add_child(col)
	# impact damage source: new contacts (body_entered, the Godot-4 replacement
	# for 3.x contact_report) + delta-v across the physics step
	car.max_contacts_reported = 6
	car.contact_monitor = true
	car.body_entered.connect(_on_impact_body)
	_smoke = _make_smoke()
	car.add_child(_smoke)
	_sparks = _make_sparks()
	car.add_child(_sparks)
	# suspension mounts in Flos body frame (+X forward, +Z right): GLB well
	# x/z remapped to the rotated frame (well x=+-0.68 -> body z, well z=+-1.2
	# -> body x). Wheel bodies are force-driven sim nodes with NO
	# CollisionShape — contact resolution stays on the chassis box, exactly
	# like the addon's wheel.tscn (layer/mask 0 so they can't collide anyway).
	var chassis := ChassisFlos.new()
	chassis.name = "ChassisFlos"
	for cfg in [
		{"pos": Vector3( 1.266, -0.35, -tz), "steer": true,  "drive": false, "mirror": true},
		{"pos": Vector3( 1.266, -0.35,  tz), "steer": true,  "drive": false, "mirror": false},
		{"pos": Vector3(-1.199, -0.35, -tz), "steer": false, "drive": true,  "mirror": true},
		{"pos": Vector3(-1.199, -0.35,  tz), "steer": false, "drive": true,  "mirror": false},
	]:
		var s := SuspensionFlos.new()
		s.position = cfg["pos"]
		s.is_steer = cfg["steer"]
		s.is_drive = cfg["drive"]
		s.mirror_wheel = cfg["mirror"]
		s.wheel_radius = wr  # stock art is r=0.35; monster truck rolls on r=0.9
		var rc := RayCast3D.new()
		rc.name = "RayCast3D"  # SuspensionFlos @onready $RayCast3D
		rc.enabled = false  # sampled via force_raycast_update() (addon pattern)
		s.add_child(rc)
		var w := Wheel.new()
		w.name = "Wheel"  # SuspensionFlos @onready $Wheel
		# NOTE: Wheel is a VehicleWheel3D subclass (roguelike contract class
		# shape). It carries NO collision shape and lives outside any
		# VehicleBody3D, so the vehicle server never simulates it and its
		# hidden RigidBody props (can_sleep/collision_layer/mask) are both
		# unassignable and moot — Flos drives position/omega explicitly.
		# procedural/wheel.glb axle is local X; the spin basis rotates about
		# local Z — yaw -90 puts the disc axle on Z. Origin-at-ground:
		# position.y = -radius centers the disc on the spin axle.
		# rogue_loop_probe contract: the drivetrain baseline force is visible
		# on each wheel AT SPAWN (the probe samples engine_force on
		# node_added). Flos computes torque itself; this mirrors the
		# authored/perked baseline (tuning.engine_force carries the v8
		# x1.12 when owned) so the roguelike loop stays observable.
		w.engine_force = float(tuning.engine_force)
		# Native VehicleWheel3D.radius is read-only in 4.7 (wheel.gd rename note
		# says why); publish the effective radius as meta for probes/tests.
		w.set_meta("phys_radius", wr)
		var wvis := ModelLibScript.attach(w, "wheel")
		if wvis != null:
			wvis.name = "MeshInstance3D2"  # wheel.gd $-path
			_wheel_vis.append(wvis)
			wvis.rotation.y = -PI / 2.0
			wvis.position = Vector3(0.0, -wr, 0.0)  # glb origin is at the ground
		s.add_child(w)
		chassis.add_child(s)  # ChassisFlos._ready collects suspension children
	car.add_child(chassis)
	car.chassis = chassis  # @export field; the demo .tscn wires it via node_paths
	# engine + transmission: the addon's demo curve, geared to a ~240 km/h
	# ceiling (the old 145 mph taper equivalent). Condition/perk sag rides
	# on EngineFlos.power_scale in _drive — no magic base constants here.
	var eng := EngineFlos.new()
	var curve := Curve.new()
	# Godot 4 trap: add_point() clamps each Y to the CURRENT output bounds
	# ([0,1] by default) and domain — a curve built before raising them is
	# silently a flat line at 1.0 Nm. Set bounds FIRST, then add points.
	curve.min_domain = 0.0
	curve.max_domain = 8000.0
	curve.min_value = 0.0
	curve.max_value = 1000.0
	for pt in [Vector2(0.0, 88.9), Vector2(3071.7, 190.0),
			Vector2(6074.0, 240.8), Vector2(8000.0, 178.3)]:
		curve.add_point(pt)
	eng.torque_curve = curve
	car.engine = eng
	var trans := TransmissionFlos.new()
	var speeds: Array[float] = [-40.0, 60.0, 100.0, 140.0, 180.0, 215.0, 240.0]
	# engine perks raise TOP SPEED, not just pull (owner call 2026-11-29):
	# tuning.overrev stretches the TOP HALF of the box progressively — launch
	# gears keep their ratios (0-140 shifts unchanged), the fast gears get
	# taller, and the top-gear redline (the actual ceiling, Flos has no drag)
	# rises with the engine chain.
	var _n := speeds.size()
	for _i in range(1, _n):
		speeds[_i] *= lerpf(1.0, float(tuning.overrev),
			clampf(2.0 * float(_i) / float(_n - 1) - 1.0, 0.0, 1.0))
	trans.redline_speeds = speeds
	_sober_gears = speeds.duplicate()
	car.transmission = trans
	# $-path scaffolding the car script expects
	var pivots := Node3D.new()
	pivots.name = "Pivots"
	var fp := Node3D.new()
	fp.name = "FrontPivot"
	fp.position = Vector3(1.266, -0.525, 0.0)
	var rp := Node3D.new()
	rp.name = "RearPivot"
	rp.position = Vector3(-1.199, -0.525, 0.0)
	pivots.add_child(fp)
	pivots.add_child(rp)
	car.add_child(pivots)
	var gc := RayCast3D.new()
	gc.name = "GroundContact"
	gc.target_position = Vector3(0.0, -2.5, 0.0)
	car.add_child(gc)
	var bal := BallisticCalculator.new()
	bal.name = "BallisticCalculator"
	car.add_child(bal)
	for t_name in ["AirPostpone", "StraightSteer", "BrakeTap"]:
		var t := Timer.new()
		t.name = t_name
		t.one_shot = true
		car.add_child(t)
	# commit a barrel only with real roll rate at liftoff (demo default 0
	# fires BARREL state on any wobble — this is a chase game)
	car.barrel_min_velocity = 1.2
	# demo lateral default = the traction baseline _drive sags from
	_traction0 = float(car.lateral_traction)
	# spawn on the road-graph node nearest the bake origin, at street level
	add_child(car)
	# Flos parents input agents at the tree root. Retire each one with its
	# driver, or an unattended cabinet accumulates listeners on every retry.
	car.tree_exiting.connect(car.input_agent.queue_free)
	# stock stance: 1.2 - 0.81 = a 0.3 m drop onto the road; the monster stance
	# starts at the same height above the tarmac, so it does not sink in
	car.global_position = _spawn_pos() + Vector3.UP * (1.2 + (_ride - 0.81))
	# TORNADO capstone: the funnel hangs off the car (needs car in the tree)
	_setup_tornado()
	# FLIGHT88 capstone: hover-wheel rig + glow + thruster (hidden until airborne)
	_setup_flight_fx()
	# the demo .tscn wires timers in-editor; we build in code, so wire here.
	# AFTER add_child: these are @onready refs, null until the tree entry.
	car.air_postpone.timeout.connect(car._on_air_postpone_timeout)
	car.brake_tap.timeout.connect(car._on_brake_tap_timeout)
	car.straight_steer.timeout.connect(car._on_straight_steer_timeout)
	# chase cam
	var arm := SpringArm3D.new()
	arm.spring_length = 7.5
	arm.margin = 0.4
	chase_cam = Camera3D.new()
	chase_cam.current = true
	arm.add_child(chase_cam)
	add_child(arm)

func _spawn_pos() -> Vector3:
	var g: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(city_dir + "/road_graph.json"))
	if g.is_empty():
		return Vector3.ZERO
	var best := Vector3.ZERO
	var best_d := 1e18
	for key in g["nodes"]:
		var n: Array = g["nodes"][key]
		if n[2] != 0.0:
			continue  # street level only
		var d := Vector2(n[0], n[1]).length()
		if d < best_d:
			best_d = d
			best = Vector3(n[0], n[2], n[1])
	return best

func _spawn_police() -> void:
	# test seam: steering/handling probes run the car alone on the graph
	if OS.has_environment("COPSLOP_NO_POLICE"):
		return
	police = PoliceDirectorScript.new()
	police.tuning = tuning
	add_child(police)
	# Slice 5: feed the director the player's meta power scalar so stage cop
	# counts escalate with owned perks. Default (0.0) preserved when absent.
	if not police.setup(car, city_dir, self, meta.power_index()):
		police = null
		return
	# traffic shares the graph cops built (decision 12), obstacles not enemies
	traffic = TrafficDirectorScript.new()
	traffic.tuning = tuning
	add_child(traffic)
	traffic.setup(car, police.graph)

# ---------- beer can pickups (risk/reward: greed pays, cops escalate sooner) ----------

var _pickups: Node3D = null
var cans := 0
var _dbg_print := OS.has_environment("COPSLOP_DEBUG")
var _drunk: CanvasLayer = null
var _drunk_level := 0.0
var _sober_gears: Array[float] = []
var _tricks: Node3D = null
var trick_score := 0
var _landing_grace := 0.0

func _spawn_pickups() -> void:
	# needs the road graph, which lives on the police director
	if police == null:
		return
	_pickups = BeerPickupsScript.new()
	_pickups.name = "BeerPickups"
	add_child(_pickups)
	_pickups.setup(police.graph, car, int(tuning.can_count),
		float(tuning.can_scale), float(tuning.can_trigger))
	_pickups.collected.connect(_on_can_collected)
	_drunk = DrunkVisionScript.new()
	_drunk.name = "DrunkLayer"
	add_child(_drunk)
	if OS.has_environment("COPSLOP_DRUNK_LEVEL"):
		_set_intoxication(float(OS.get_environment("COPSLOP_DRUNK_LEVEL")))
	# trick system: ramps + air/spin scoring (takeoff watch needs the wheels)
	_tricks = TrickSystemScript.new()
	_tricks.name = "Tricks"
	_tricks.boost_mps = tuning.ramp_boost_mps
	_tricks.boosted.connect(_ramp_call)
	add_child(_tricks)
	_tricks.setup(car, _ride + 0.8)  # stock: the original 1.6 m probe
	_tricks.scatter_ramps(police.graph,
		int(tuning.ramp_count) + int(tuning.barrel_ramp_count),
		int(tuning.barrel_ramp_count))
	_tricks.trick_scored.connect(_on_trick_scored)
	_tricks.landed_clean.connect(_on_clean_landing)
	# deterministic barrel-roll rig: a kicker dead ahead of spawn, full
	# throttle straight down the road — proves the Flos state machine
	# commits AIR -> BARREL off a banked lip.
	if OS.has_environment("COPSLOP_BARRELTEST"):
		var fwd := car.global_transform.basis.x
		print("[rig] car at ", car.global_position, " fwd ", fwd,
			" spawn_in_tree=", car.is_inside_tree())
		# road surface is y=0; the kicker mesh sits on its own origin, so
		# drop the spawn-offset y (car spawns 1.2 m up) to deck level
		var rig_pos := car.global_position + fwd * 28.0
		rig_pos.y = 0.0
		_tricks._add_barrel_ramp(rig_pos, fwd, 0)
		for n in _tricks.find_children("*", "*", true, false):
			print("[rig] kicker node: ", n.name, " type=", n.get_class(),
				" gpos=", n.global_position)
			for sub in n.find_children("*", "*", true, false):
				print("[rig]   child: ", sub.name, " type=", sub.get_class(),
					" gpos=", sub.global_position, " in_tree=", sub.is_inside_tree())

func _on_clean_landing() -> void:
	# a trick landing is not a crash: give the suspension a moment to
	# settle before impact damage starts counting again
	_landing_grace = 0.6

func _on_trick_scored(pts: int) -> void:
	trick_score += pts

func _ramp_call() -> void:
	if commentary != null and not caught:
		commentary.post("ramp")

func _set_intoxication(level: float) -> void:
	_drunk_level = clampf(level, 0.0, 1.0)
	_drunk.set_level(_drunk_level)
	# Always scale the purchased transmission, never the last pickup's result.
	var box: TransmissionFlos = car.transmission
	var last := _sober_gears.size() - 1
	for i in range(1, last + 1):
		var blend := clampf(2.0 * i / last - 1.0, 0.0, 1.0)
		box.redline_speeds[i] = _sober_gears[i] * (1.0 + blend * _drunk_level * tuning.brew_speed_bonus)
	box.gears.clear()
	box.calculate_gears(Lib.rpm_to_omega(car.engine.get_engine_redline()))

func _on_can_collected(n: int) -> void:
	if caught:
		return
	cans = n
	if _dbg_print:
		print("[brews] collected n=", n)
	police.boost_stage_clock(float(tuning.can_stage_boost))
	if _drunk != null:
		_set_intoxication(float(cans) / maxf(1.0, tuning.brew_drunk_at))
	if commentary != null:
		commentary.post("brew")

func _build_hud() -> void:
	UiSkin.install()
	var layer := CanvasLayer.new()
	layer.name = "HudLayer"
	# camera on-screen display: REC lamp + the readout strip on one dark plate
	var osd := PanelContainer.new()
	osd.name = "Osd"
	osd.position = Vector2(24, 20)
	osd.add_theme_stylebox_override("panel", UiSkin.plate())
	layer.add_child(osd)
	var strip := HBoxContainer.new()
	strip.add_theme_constant_override("separation", 14)
	osd.add_child(strip)
	_rec_lamp = Label.new()
	_rec_lamp.text = "● REC"
	_rec_lamp.add_theme_font_override("font", UiSkin.mono(700))
	_rec_lamp.add_theme_font_size_override("font_size", 20)
	_rec_lamp.add_theme_color_override("font_color", UiSkin.RED)
	strip.add_child(_rec_lamp)
	hud = Label.new()
	hud.add_theme_font_size_override("font_size", 20)
	strip.add_child(hud)
	# Dispatch only. Host audio has no subtitle or end-card text.
	subs_label = Label.new()
	subs_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	subs_label.offset_top = -82.0
	subs_label.offset_bottom = -34.0
	subs_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiSkin.over_scene(subs_label, 24)
	layer.add_child(subs_label)
	add_child(layer)
	commentary = CommentaryScript.new()
	commentary.name = "Commentary"
	add_child(commentary)
	commentary.load_city(city_dir)
	commentary.hud = subs_label
	commentary.post("race_start")

func _physics_process(dt: float) -> void:
	if car == null:
		return  # boot title: the playable game does not exist yet
	# attract runs in BOTH worlds: the idle demo on the run-end card (caught)
	# and the boot title screen (live) — tick it first so autopilot + idle
	# arming work in either
	_attract_tick(dt)
	if caught:
		_busted_update(dt)
		return
	_prev_v = car.linear_velocity  # contact_report fires after the step
	_wreck_watch(get_physics_process_delta_time())
	if _landing_grace > 0.0:
		_landing_grace -= get_physics_process_delta_time()
	if not _attract_on:
		survived += dt
	# palm distance-cull (perf_probe: the 420 planted palms were ~80% of
	# scene primitives). Bodies stay in the world for collisions (planted
	# palms are frozen); only the visuals beyond this radius switch off.
	_palm_cull_t -= dt
	if _palm_cull_t <= 0.0:
		_palm_cull_t = 0.5
		var cp := car.global_position
		for p in get_tree().get_nodes_in_group("palm"):
			var pn := p as Node3D
			pn.visible = pn.global_position.distance_squared_to(cp) < PALM_VIEW_R2
	if OS.has_environment("COPSLOP_DEBUG") and fmod(survived, 5.0) < dt:
		print("t=%.1f phys_frames=%d group_cops=%d traffic=%d cond=%.0f car_y=%.1f" % [survived, Engine.get_physics_frames(), get_tree().get_nodes_in_group("cops").size(), get_tree().get_nodes_in_group("carpool").size() - get_tree().get_nodes_in_group("cops").size(), condition, car.global_position.y])
	_update_damage_visuals()
	_commentary_checks(dt)
	_drive(dt)
	_check_recovery(dt)
	_chase_siren_update()
	_update_cam(dt)
	_check_box_in(dt)
	if OS.has_environment("COPSLOP_FPS") and _shot_frames % 300 == 0:
		print("[fps] %.0f fps draw_calls=%d prims=%dM" % [Engine.get_frames_per_second(),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000000.0])
	if _debug_on and OS.has_environment("COPSLOP_BUST_AT") and survived >= float(OS.get_environment("COPSLOP_BUST_AT")):
		_bust()  # setpiece probe hook
	if not caught:
		_update_hud()
	if _shot or OS.has_environment("COPSLOP_AUTO"):
		_shot_frames += 1
		if _shot_frames == 60 and not OS.has_environment("COPSLOP_SHOT_IDLE"):
			_auto_act("throttle", true)
		if OS.has_environment("COPSLOP_AUTO") and not OS.has_environment("COPSLOP_SHOT_IDLE"):
			_auto_drive(dt)
		var shot_frame := -1
		var shot_frames: Array = []
		if OS.has_environment("COPSLOP_SHOT_FRAMES"):
			for s in OS.get_environment("COPSLOP_SHOT_FRAMES").split(","):
				shot_frames.append(int(s))
		elif OS.has_environment("COPSLOP_SHOT_FRAME"):
			shot_frame = int(OS.get_environment("COPSLOP_SHOT_FRAME"))
		else:
			shot_frame = 200
		var capture := false
		var cap_path := "/tmp/cop_slop_shot.png"
		var cap_last := false
		if _shot and _shot_frames == shot_frame:
			capture = true
			cap_last = true
		if _shot and not shot_frames.is_empty() and _shot_frames in shot_frames:
			capture = true
			cap_path = "/tmp/cop_slop_shot_%d.png" % _shot_frames
			cap_last = _shot_frames == shot_frames.max()
		if capture:
			print("[shot] frame=%d car=%s" % [_shot_frames, str(car.global_position)])
			var img := get_viewport().get_texture().get_image()
			img.save_png(cap_path)
			if cap_last:
				get_tree().quit()

## Flos owns throttle/brake/steer: its PlayerAgent reads the InputMap actions
## directly, and the state machine turns brake taps into drifts/turnarounds
## and kicker-induced roll into committed barrel rolls. What stays here is
## the roguelike overlay (condition sag + engine perks) plus engine audio.
func _drive(dt: float) -> void:
	# condition degradation (decision 10): one curve sags top speed + grip;
	# top speed is floor-clamped at ~50% so a wreck stays drivable
	var c01 := condition / 100.0
	var speed_factor := lerpf(float(tuning.top_speed_floor), 1.0, c01)
	# perk boost was authored as a ratio on engine_force; carry that ratio
	# (times condition sag) onto the Flos torque curve
	car.engine.power_scale = (float(tuning.engine_force) / _engine0) * speed_factor * (1.0 + _drunk_level * tuning.brew_power_bonus)
	# grip tuning authored as slip ratios; map onto lateral traction the
	# same relative way
	car.lateral_traction = _traction0 * (lerpf(float(tuning.grip_wrecked),
		float(tuning.grip_full), c01) / float(tuning.grip_full))
	var fwd := car.global_transform.basis.x  # Flos frame: +X forward
	var speed_fwd := car.linear_velocity.dot(fwd)
	var throttle := Input.get_axis("brake", "throttle")
	_engine_tick(speed_fwd, throttle)
	# tier-3 capstones ride the same per-physics-frame car logic
	_flight88_tick(dt, speed_fwd)
	_tornado_tick(dt)

# ---------- capstone: FLIGHT88 (88 mph = the car BECOMES a plane) ----------
## Past tuning.flight_launch_mps on the road the car takes off and flies for
## real: gravity goes to ZERO (gravity_scale) and the driving controls map to
## flight controls - throttle = climb + thrust, brake = dive, steer = airborne
## yaw, and the nose points where it is going (basis written from heading +
## climb angle every frame, no barrel physics in flight). Flight is SUSTAINED:
## no timer, no one-shot impulse. It ends on a stall (speed under
## flight_stall_mps - drag eats the airspeed the moment throttle comes off),
## on the handbrake (engine cut — note: while FLYING the brake pedal dives,
## it no longer quits flight), or on touchdown, after which full gravity
## plus a short downward pull walks the car back to the road, where a clean
## wheels-first touchdown buys a damage grace.
var _flight_on := false       # levitation latched (launch -> hold -> settle)
var _flight_t := 0.0          # s of levitation this launch
var _flight_cool := 0.0       # s before the next liftoff is allowed
var _flight_lifted := false   # this launch has actually left the road
var _flight_in_air := false   # previous-frame Flos air flag (landing edge)
var _flight_air_t := 0.0      # s of real air time this launch (landing watch)
var _flight_ground_y := 0.0   # last road height seen (flight ceiling reference)
var _flight_drop_t := 0.0     # s of downward pull left after a flight ends
var _flight_yaw := 0.0        # airborne heading, steered by the driver
var _attract_boot := false    # attract is the boot title, not an idle demo
var _env_built := false       # sky/ground built once (title can pre-build it)
var _egg_pending := false     # capstone egg deferred until the title exits


func _flight88_tick(dt: float, speed_fwd: float) -> void:
	if not _owns_capstone("flight88"):
		return  # stock car: gravity is gravity
	_flight_cool = maxf(0.0, _flight_cool - dt)
	var gc: RayCast3D = car.ground_contact
	if gc != null and gc.is_colliding():
		_flight_ground_y = gc.get_collision_point().y
	var air := bool(car.in_air)
	var height := car.global_position.y - _flight_ground_y - _ride
	_flight_h = height
	_flight_fx_tick(dt)
	var upright := car.global_transform.basis.y.dot(Vector3.UP) > 0.6
	if _flight_on and _flight_lifted and not air and _flight_in_air:
		# TOUCHDOWN. Wheels-first and upright = a GRACE landing: the perk must not
		# charge condition for the flight it just handed you. Same gate the trick
		# system uses for ramp landings (trick_system.gd landed_clean ->
		# _landing_grace, consumed by _on_impact_body), just held open longer
		# because a levitator comes down faster than a kerb hop.
		if upright:
			_landing_grace = maxf(_landing_grace, float(tuning.flight_landing_grace))
			if _dbg_print:
				print("[flight88] touchdown from %.1f m, damage grace %.1f s"
					% [height, float(tuning.flight_landing_grace)])
		else:
			_landing_grace = 0.0  # roof-first: that is a crash, not a landing
		_end_flight(float(tuning.flight_relaunch_delay), "touchdown")
		_flight_in_air = air
		return
	if _flight_on and air:
		_flight_air_t += dt
		# the wheels leaving the tarmac for one frame is not flight; count real
		# air time before the touchdown rule (and its damage grace) can arm
		if _flight_air_t > 0.2 and height > 0.5:
			_flight_lifted = true
	_flight_in_air = air
	# THRUST CUT. The funnel has let go: pull it down for a beat so a launch ends on
	# the road inside a second instead of drifting down out of frame on its real
	# weight. It stops the moment the wheels are back on the tarmac (and it never
	# fires below the ride height, so it cannot push the car through the road).
	if _flight_drop_t > 0.0:
		_flight_drop_t -= dt
		if height > 0.4:
			car.apply_central_force(Vector3.DOWN * float(tuning.flight_drop_g)
				* car.mass * float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)))
	if not _flight_on:
		# LIFTOFF: 88 mph AND wheels on the road. The grounded gate is what makes
		# this a takeoff rather than perpetual hovering: stall out, land, and the
		# car has to build the speed back up to leave the ground again.
		if _flight_cool <= 0.0 and not air and not _flight_braked() \
				and speed_fwd > float(tuning.flight_launch_mps):
			_flight_on = true
			_flight_t = 0.0
			_flight_lifted = false
			_flight_air_t = 0.0
			_flight_yaw = car.global_rotation.y
			_flight_climbout = true
			car.apply_central_impulse(Vector3.UP * float(tuning.flight_kick_mps) * car.mass)
			_flight_takeoff_fx()
			if _dbg_print:
				print("[flight88] takeoff at %.1f m/s" % speed_fwd)
		return
	# FLYING (plane mode) -----------------------------------------------------
	_flight_t += dt
	if Input.get_action_strength("handbrake") > 0.05:
		_end_flight(0.4, "handbrake engine cut")
		return
	if speed_fwd < float(tuning.flight_stall_mps):
		# wings stop flying: full gravity back on, short pull finishes the drop
		_end_flight(0.4, "stalled at %.0f m/s" % speed_fwd)
		return
	if _flight_t > 0.5 and not air and height < 0.3:
		# WHEELS DOWN: a plane that is sitting on the ground is not flying.
		# The air->ground touchdown edge covers real landings; this also
		# catches teleport-style re-staging (probes) where the air flag never
		# toggled, so a landed car can never hover on with flight latched.
		_end_flight(0.4, "wheels down")
		return
	var grav := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	car.gravity_scale = 0.0  # a plane does not fall; the wings hold it up
	var thr := Input.get_action_strength("throttle")
	var brk := Input.get_action_strength("brake")
	# heading: the stick yaws the plane (rate scales with airspeed); the input
	# is ramped like the road steering so a keyboard tap banks, not snaps
	var steer_in := Input.get_axis("steer_left", "steer_right")
	_flight_steer = move_toward(_flight_steer, steer_in, 2.5 * dt)
	var spd_f := clampf(speed_fwd / float(tuning.flight_launch_mps), 0.2, 1.5)
	_flight_yaw -= _flight_steer * float(tuning.flight_yaw_rate) * spd_f * dt
	# climb / dive / glide: throttle pulls up, brake pushes down, hands-off the
	# plane sinks — and sinks harder as the airspeed bleeds (lift ~ v^2), so
	# letting go of the gas is how you land. Ceiling keeps you off the spires.
	var sink := float(tuning.flight_glide_mps) * clampf(
		pow(float(tuning.flight_launch_mps) / maxf(speed_fwd, 1.0), 2.0), 1.0, 3.0)
	# CLIMB-OUT: off the road the plane rotates and climbs to cruise height on
	# its own (88 mph is the takeoff, not a hop); after that, hands-off sinks
	if _flight_climbout and (height >= float(tuning.flight_cruise_m) or brk > 0.05):
		_flight_climbout = false
	var idle_vy := float(tuning.flight_climb_base) * 1.6 if _flight_climbout else -sink
	var want_vy := (thr * (float(tuning.flight_climb_base) + float(tuning.flight_climb_mps)) * spd_f
		- brk * float(tuning.flight_dive_mps) * spd_f
		+ (1.0 - thr) * (1.0 - brk) * idle_vy)
	if height > float(tuning.flight_max_lift):
		want_vy = minf(want_vy, 0.0)
	# landing flare: close to the road a descent is eased so touchdown is a
	# kiss on the wheels, not a slam (the clean-landing grace still applies)
	var flare := float(tuning.flight_flare_m)
	if height < flare and want_vy < 0.0:
		want_vy = maxf(want_vy, -lerpf(1.2, absf(want_vy), clampf(height / flare, 0.0, 1.0)))
	var vy := car.linear_velocity.y
	var vy_step := clampf(want_vy - vy, -float(tuning.flight_climb_rate) * dt,
		float(tuning.flight_climb_rate) * dt)
	car.linear_velocity += Vector3.UP * vy_step
	# WINGS: the airspeed swings onto the nose. Without this the nose yawed and
	# the car crabbed on in its old direction — a car pointing one way while
	# sliding another reads as broken, not as flying.
	var v := car.linear_velocity
	var hv := Vector3(v.x, 0.0, v.z)
	var hsp := hv.length()
	if hsp > 1.0:
		var head := Vector3(cos(_flight_yaw), 0.0, -sin(_flight_yaw))  # Flos +X
		var dirv := (hv / hsp).slerp(head, 1.0 - exp(-float(tuning.flight_align) * dt)).normalized()
		car.linear_velocity = Vector3(dirv.x * hsp, v.y, dirv.z * hsp)
	# thrust holds airspeed on the throttle; drag eats it otherwise — THAT is
	# what ends a flight, not a timer: off the gas the plane slows, sinks
	# harder, and finally stalls
	if thr > 0.05:
		car.apply_central_force(car.global_transform.basis.x
			* float(tuning.flight_thrust_g) * car.mass * grav * thr)
	car.apply_central_force(-car.linear_velocity
		* speed_fwd * float(tuning.flight_drag))
	# PLANE ATTITUDE: nose on heading + climb angle, banked into the turn; the
	# bank and pitch wash out near the road so the touchdown is wheels-first
	var low := clampf((height - 0.5) / 3.0, 0.0, 1.0)
	var pitch := clampf(atan2(car.linear_velocity.y, maxf(speed_fwd, 1.0)), -0.4, 0.4)
	if pitch < 0.0:
		pitch *= lerpf(0.3, 1.0, low)  # nose comes up for the touchdown
	var roll := _flight_steer * float(tuning.flight_bank) * low
	car.global_basis = Basis(Vector3.UP, _flight_yaw) \
		* Basis(Vector3(0.0, 0.0, 1.0), pitch) * Basis(Vector3(1.0, 0.0, 0.0), roll)
	car.angular_velocity = Vector3.ZERO

# ---- FLIGHT88 visuals: 88 mph flash + fire tracks, hover-wheel fold, glow ----
var _hover_rig: Node3D = null
var _hover_pivots: Array = []     # [pivot, side sign, rest position]
var _hover_glow: Array = []       # glow discs under the folded wheels
var _hover_light: OmniLight3D = null
var _thrusters: Array = []
var _hover_k := 0.0               # 0 = road wheels, 1 = folded hover pads
var _flight_steer := 0.0          # ramped airborne stick
var _flight_h := 0.0              # clearance over the last road seen (m)
var _flight_climbout := false     # just took off: climbing to cruise on its own
const HOVER_BLUE := Color(0.35, 0.75, 1.0)

func _setup_flight_fx() -> void:
	if not _owns_capstone("flight88") or car == null:
		return
	if _hover_rig != null and is_instance_valid(_hover_rig) and _hover_rig.get_parent() == car:
		return
	_hover_pivots.clear()
	_hover_glow.clear()
	_hover_k = 0.0
	var wr := float(_wheel_geo.get("r", 0.35))
	var tz := float(_wheel_geo.get("tz", 0.681))
	var drop := 0.35 + float(_wheel_geo.get("rest", 0.2)) * 0.9
	var rig := Node3D.new()
	rig.name = "HoverRig"
	rig.visible = false
	car.add_child(rig)
	_hover_rig = rig
	for mount in [Vector3(1.266, 0.0, -tz), Vector3(1.266, 0.0, tz),
			Vector3(-1.199, 0.0, -tz), Vector3(-1.199, 0.0, tz)]:
		var side := -1.0 if mount.z < 0.0 else 1.0
		var pivot := Node3D.new()
		var rest_p := Vector3(mount.x, -drop, mount.z)
		pivot.position = rest_p
		rig.add_child(pivot)
		var wv := ModelLibScript.attach(pivot, "wheel")
		if wv != null:
			wv.rotation.y = -PI / 2.0
			wv.scale = Vector3.ONE * (wr / 0.42)  # wheel.glb is authored at r=0.42
			wv.position = Vector3(0.0, -wr, 0.0)
		_hover_pivots.append([pivot, side, rest_p])
		var g := CapstoneFX.glow_disc(wr * 1.9, HOVER_BLUE)
		g.position = rest_p + Vector3(0.0, -wr * 0.4, 0.0)
		rig.add_child(g)
		_hover_glow.append(g)
	var l := OmniLight3D.new()
	l.light_color = HOVER_BLUE
	l.omni_range = 7.0
	l.light_energy = 0.0
	l.position = Vector3(0.0, -drop - 0.4, 0.0)
	rig.add_child(l)
	_hover_light = l
	_thrusters.clear()
	for tzp in [-0.55, 0.55]:
		var th := CapstoneFX.thruster_trail(Color(0.3, 0.6, 1.0, 0.7))
		th.position = Vector3(-2.3, -0.2, tzp)
		car.add_child(th)
		_thrusters.append(th)

## Per frame: fold the wheels flat while flying (and back down to land).
func _flight_fx_tick(dt: float) -> void:
	if _hover_rig == null or not is_instance_valid(_hover_rig):
		return
	# fold once really airborne; drop the wheels early on the approach (2.5 m)
	var want := 1.0 if (_flight_on and _flight_lifted and _flight_h > 2.5) else 0.0
	_hover_k = move_toward(_hover_k, want, (2.2 if want > _hover_k else 3.0) * dt)
	var k := smoothstep(0.0, 1.0, _hover_k)
	var on := k > 0.01
	_hover_rig.visible = on
	for wv in _wheel_vis:
		if is_instance_valid(wv):
			(wv as Node3D).visible = not on
	for e in _hover_pivots:
		var pivot := e[0] as Node3D
		var side := float(e[1])
		var rest_p: Vector3 = e[2]
		# axle (car Z) rotates to vertical: tread out, hub down — the hover pad
		pivot.rotation = Vector3(side * k * PI * 0.5, 0.0, 0.0)
		pivot.position = rest_p + Vector3(0.0, 0.15 * k, -side * 0.12 * k)
	var t := survived
	for i in _hover_glow.size():
		var g := _hover_glow[i] as MeshInstance3D
		g.visible = k > 0.3
		g.scale = Vector3.ONE * (0.8 + 0.25 * sin(t * 23.0 + i * 1.7)) * k
	if _hover_light != null:
		_hover_light.light_energy = k * (2.2 + 0.6 * sin(t * 31.0))
	for th in _thrusters:
		if is_instance_valid(th):
			(th as GPUParticles3D).emitting = k > 0.5 and Input.get_action_strength("throttle") > 0.05

## 88 MPH: a blue-white flash, an electric burst and two lines of fire burnt
## into the road where the wheels just were.
func _flight_takeoff_fx() -> void:
	var p := car.global_position
	var fwd := car.global_basis.x
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 0.01 else Vector3.FORWARD
	var right := car.global_basis.z
	CapstoneFX.flash(self, p + Vector3.UP * 0.5, Color(0.7, 0.85, 1.0), 12.0, 24.0, 0.5)
	CapstoneFX.spark_burst(self, p, Vector3.UP, Color(0.55, 0.85, 1.0), 60, 16.0, 0.08)
	var tz := float(_wheel_geo.get("tz", 0.681))
	var ground := p + Vector3.DOWN * (_ride - 0.05)
	for sgn in [-1.0, 1.0]:
		CapstoneFX.fire_trail(self, ground + right * tz * sgn, fwd, 36.0, 2.6)
	_shake(0.3)

## Levitation over: gravity back to normal, a short downward pull to finish the
## descent, and a beat before the funnel can grab the car again.
func _end_flight(cooldown: float, reason: String = "") -> void:
	_flight_on = false
	_flight_steer = 0.0
	_flight_lifted = false
	_flight_cool = maxf(_flight_cool, cooldown)
	_flight_drop_t = float(tuning.flight_drop_s)
	car.gravity_scale = 1.0
	if _dbg_print and reason != "":
		print("[flight88] flight over: ", reason)

func _flight_braked() -> bool:
	return Input.get_action_strength("brake") > 0.05 \
			or Input.get_action_strength("handbrake") > 0.05


# ---------- capstone: TORNADO (everything close gets yeeted) ----------
## The car is the eye of a tornado. An Area3D (cops + traffic layers only — an
## 18 m sphere overlapping every building tanks the physics step) feeds a
## VORTEX FIELD, not a one-shot pop: every caught body is steered (forces, per
## physics frame, in the FUNNEL frame = relative to the car so it keeps up at
## 150 mph) onto an orbit around the eye, lifted toward the ceiling while it
## spins up a tumble, held for tornado_hold_s, then THROWN off the funnel
## tangentially + outward + up. A thrown cop is knocked out of the chase
## (cop_car.knock_out) and gets tornado_cooldown before it can be caught again,
## so a parked cop is juggled at most, never perma-pinned. Wrecking-ball
## debris (pooled bodies, layer 1) is swept by distance off the pool lists.
## Visual: CapstoneFX.tornado_rig (noise-streaked shader funnel shells, helix
## debris, wall dust, ground skirt), top-level so it never rolls with the car,
## leaning its top back against the direction of travel.
var _tornado_area: Area3D = null
var _tornado_rig: Node3D = null
var _tornado_caught := {}   # body -> s it has been orbiting

const TORNADO_GROUPS := ["cops", "carpool", "wreck_debris", "debris", "wreck_chunk"]

func _setup_tornado() -> void:
	if (_tornado_area != null and is_instance_valid(_tornado_area)) or not _owns_capstone("tornado"):
		return
	var r := float(tuning.tornado_radius)
	var a := Area3D.new()
	a.name = "TornadoArea"
	a.collision_layer = 1
	a.collision_mask = Layers.COPS | Layers.TRAFFIC
	a.monitoring = true
	a.monitorable = false
	var sh := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = r
	sh.shape = sph
	a.add_child(sh)
	car.add_child(a)
	_tornado_area = a
	_tornado_rig = CapstoneFX.tornado_rig(r)
	_tornado_rig.top_level = true  # follows the car's position, not its roll
	car.add_child(_tornado_rig)
	_tornado_place(0.0)

## Stand the funnel on the road under the car, top leaning back with speed.
func _tornado_place(dt: float) -> void:
	if _tornado_rig == null or car == null:
		return
	var v := car.linear_velocity
	v.y = 0.0
	var sp := v.length()
	var basis := Basis.IDENTITY
	if sp > 1.0:
		var lean := clampf(sp * 0.006, 0.0, 0.3)
		basis = Basis((v / sp).cross(Vector3.UP).normalized(), lean)
	var cur := _tornado_rig.global_basis.orthonormalized()
	var k := 1.0 - exp(-3.0 * dt) if dt > 0.0 else 1.0
	_tornado_rig.global_transform = Transform3D(cur.slerp(basis, k),
		car.global_position + Vector3.DOWN * _ride)

func _tornado_tick(dt: float) -> void:
	if _tornado_area == null:
		return
	_tornado_place(dt)
	var now := survived  # the run clock is the cooldown clock (no wall-time drift)
	var bodies: Array = _tornado_area.get_overlapping_bodies()
	var r := float(tuning.tornado_radius)
	var r2 := r * r
	for pool in [_wreck_pool, _chunk_pool]:
		for d in pool:
			# a whole building is too heavy for the funnel (and one swirling
			# into the car would stop it dead): rubble chunks only
			if is_instance_valid(d) and not (d as RigidBody3D).freeze \
					and (d as RigidBody3D).mass < 5000.0 \
					and (d as Node3D).global_position.distance_squared_to(car.global_position) < r2:
				bodies.append(d)
	var seen := {}
	for b in bodies:
		if b == car or not (b is RigidBody3D):
			continue
		var rb := b as RigidBody3D
		var hit := false
		for g in TORNADO_GROUPS:
			if rb.is_in_group(g):
				hit = true
				break
		if not hit or rb.freeze or rb.is_queued_for_deletion():
			continue
		if now < float(rb.get_meta("tornado_cool", -1.0)):
			continue  # thrown recently: let it fly
		seen[rb] = true
		_tornado_pull(rb, dt, now)
	# whatever left the funnel stops being "caught"
	for k in _tornado_caught.keys():
		if not seen.has(k):
			_tornado_caught.erase(k)

## One body, one physics step of vortex: steer its funnel-frame velocity onto
## the orbit (swirl + eye pull + lift), spin it up, and throw it at the top.
func _tornado_pull(rb: RigidBody3D, dt: float, now: float) -> void:
	var grav := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	var r := float(tuning.tornado_radius)
	var rel := rb.global_position - car.global_position
	var flat := Vector3(rel.x, 0.0, rel.z)
	var d := flat.length()
	var n := flat / d if d > 0.2 else car.global_basis.z
	var tang := Vector3.UP.cross(n)
	var f := 1.0 - smoothstep(r * 0.7, r, d)  # full grip inside 70% of the radius
	var t_in := float(_tornado_caught.get(rb, 0.0)) + dt
	_tornado_caught[rb] = t_in
	if t_in <= dt and rb.has_method("knock_out"):
		rb.call("knock_out", float(tuning.tornado_ko_s))  # caught = out of the chase
	var m := maxf(rb.mass, 1.0)
	var vrel := rb.linear_velocity - car.linear_velocity
	var ceiling := float(tuning.tornado_ceiling_m)
	if t_in >= float(tuning.tornado_hold_s) or rel.y > ceiling * 1.2:
		# THROW: off the funnel along the orbit, out and up — relative to the
		# car, so a thrown cop leaves the chase instead of trailing it
		var ej := float(tuning.tornado_eject_mps)
		var want := car.linear_velocity * 0.6 + tang * ej \
			+ n * ej * float(tuning.tornado_push_mps) * 0.12 + Vector3.UP * ej * 0.3
		rb.apply_central_impulse((want - rb.linear_velocity) * m)
		rb.set_meta("tornado_cool", now + float(tuning.tornado_cooldown))
		rb.set_meta("tornado_hit", now)
		_tornado_caught.erase(rb)
		if _owns_capstone("wrecking_ball"):
			# the combo: the funnel throws, the wrecking ball bills the landing
			_wreck_yeet[rb] = {"t": float(tuning.wreck_yeet_s), "v": want.length()}
		_shake(0.15)
		if _dbg_print:
			print("[tornado] threw %s from %.1f m up at %.0f m/s" % [rb.name, rel.y, want.length()])
		return
	# orbit: tangential swirl + spring onto the eye radius (both fade at the rim)
	var pull := clampf((float(tuning.tornado_eye_m) - d) * 1.6, -14.0, 6.0)
	var want_h := tang * float(tuning.tornado_swirl_mps) * f + n * pull * f
	var acc := (want_h - Vector3(vrel.x, 0.0, vrel.z)) * float(tuning.tornado_grip) * f
	# lift: climb at tornado_lift_mps toward the ceiling, gravity cancelled
	# in proportion to the grip so the rim lets things drop again
	var climb := float(tuning.tornado_lift_mps) * (1.0 - clampf(rel.y / ceiling, 0.0, 1.0))
	acc.y = (climb * f - vrel.y) * 2.5 + grav * f
	rb.apply_central_force(acc * m)
	# tumble: spin up about a slanted axis (torque, so Jolt keeps it honest)
	var spin_axis := (n + Vector3.UP * 0.4).normalized()
	var want_w := float(tuning.tornado_spin_rads) * f
	var w_now := rb.angular_velocity.dot(spin_axis)
	if w_now < want_w:
		rb.apply_torque(spin_axis * (want_w - w_now) * 3.0 * m * 2.0)
	if _dbg_print and t_in <= dt:
		print("[tornado] caught ", rb.name, " at ", snappedf(d, 0.1), " m")

## Headless/debug autopilot: follows the road graph ahead of the car. Used by
## COPSLOP_AUTO runs and visual shots so probes see REAL chase driving
## (spikes crossed, cops boxing in) instead of a wall-scraper.
var _auto_path: Array = []
var _auto_tick := 0.0
# idle/attract demo (game-over card left untouched -> streets drive themselves)
var _attract = null        # Attract CanvasLayer while the demo runs
var _attract_on := false
var _attract_s := 60.0     # wall-clock s of zero input on the card, then demo
var _last_input_msec := 0  # Time.get_ticks_msec() of the newest input event

## Autopilot/shot input: PlayerAgent (Flos) only sees _input EVENTS, and
## Input.action_press just mutates singleton state — so drive the InputMap
## through parsed InputEventAction, which updates BOTH.
func _auto_act(action: String, pressed: bool) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = pressed
	e.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(e)

func _auto_drive(dt: float) -> void:
	if police == null:
		return
	var g: RefCounted = police.graph
	_auto_tick -= dt
	var fwd := car.global_transform.basis.x
	if _auto_tick <= 0.0 or _auto_path.is_empty():
		_auto_tick = 0.7
		var p := car.global_position
		var a: String = g.nearest(p, p.y)
		var b: String = g.nearest(p + fwd * 400.0, p.y)
		_auto_path = g.astar(a, b, 6000)
	if _auto_path.size() < 2:
		return
	# waypoint a couple of nodes ahead (or ~120 m down, whichever is further)
	var wi := 1
	var acc := 0.0
	while wi < _auto_path.size() - 1 and acc < 120.0:
		acc += g.pos(_auto_path[wi]).distance_to(g.pos(_auto_path[wi - 1]))
		wi += 1
	var tgt: Vector3 = g.pos(_auto_path[wi])
	var want := tgt - car.global_position
	want.y = 0.0
	if want.length() < 1.0:
		return
	var err := want.normalized().cross(fwd).y  # + = target left of heading
	if err > 0.08:
		_auto_act("steer_left", true)
		_auto_act("steer_right", false)
	elif err < -0.08:
		_auto_act("steer_right", true)
		_auto_act("steer_left", false)
	else:
		_auto_act("steer_left", false)
		_auto_act("steer_right", false)
	# ease off into hard corners
	if absf(err) > 0.9:
		_auto_act("brake", true)
	else:
		_auto_act("brake", false)
	# a desperate driver slams the brakes when the net closes (2+ cops in
	# 35 m), AND stops for a cutter blocking the road ahead — both are what
	# a human does, and both must happen ON THE ROAD or the box never forms.
	var closing := 0
	var blocker_ahead := false
	var fwd_now := car.global_transform.basis.x
	for c in get_tree().get_nodes_in_group("cops"):
		if not (c is Node3D):
			continue
		var off := (c as Node3D).global_position - car.global_position
		if car.global_position.distance_to((c as Node3D).global_position) < 35.0:
			closing += 1
		if str((c as Node3D).get("role")) == "cutter" \
				and off.length() < 320.0 and off.normalized().dot(fwd_now) > 0.5:
			blocker_ahead = true  # 320 m = stop distance from ~70 m/s IN LANE
	if closing >= 2 or blocker_ahead:
		_auto_act("throttle", false)
		_auto_act("brake", true)
	# the autopilot models a human chase ~45 m/s, not a speedrunner: a probe
	# that outruns every cop measures nothing about the box-in mechanics.
	var v_now := car.linear_velocity.length()
	if v_now > 45.0:
		_auto_act("throttle", false)
	elif v_now < 42.0 and closing < 2 and not blocker_ahead:
		_auto_act("throttle", true)


func _update_cam(_dt: float) -> void:
	var arm := chase_cam.get_parent() as SpringArm3D
	# position tracks rigidly — a lagging lerp puts the car out of frame at
	# high speed (verified at 162 mph); only the yaw is smoothed
	arm.global_position = car.global_position + Vector3.UP * 1.6
	# yaw follows car heading, smoothed (Flos frame: +X forward, so the
	# arm's -Z hang point needs body yaw minus 90 deg)
	var yaw := car.global_rotation.y - PI / 2.0
	var cur := arm.rotation.y
	var diff := wrapf(yaw - cur, -PI, PI)
	arm.rotation.y = cur + diff * (1.0 - exp(-4.0 * _dt))
	# impact shake: trauma^2 drives a lens offset (never the arm position, which
	# must stay rigid on the car), decaying ~1.6/s
	_trauma = maxf(0.0, _trauma - 1.6 * _dt)
	var amp := _trauma * _trauma
	var tt := Time.get_ticks_msec() * 0.001
	chase_cam.h_offset = amp * 0.7 * sin(tt * 47.0) * cos(tt * 13.0)
	chase_cam.v_offset = amp * 0.5 * sin(tt * 39.0 + 1.3)

## Camera trauma 0..1 (stacks, capped): building hits, crushes, throws.
var _trauma := 0.0
func _shake(amount: float) -> void:
	_trauma = minf(1.0, _trauma + amount)

func _update_hud() -> void:
	var mph := car.linear_velocity.length() * 2.23694
	stats["seconds"] = survived
	stats["top_mph"] = maxf(float(stats["top_mph"]), mph)
	var m := int(survived) / 60
	var s := int(survived) % 60
	var cops_n := get_tree().get_nodes_in_group("cops").size()
	var txt := "%d mph    %d:%02d    coppers: %d" % [mph, m, s, cops_n]
	txt = txt + "    wallet $%d" % int(meta.wallet) if meta != null else txt
	if cans > 0:
		txt += "    brews: %d  +%d%% SPD" % [cans, roundi(_drunk_level * tuning.brew_speed_bonus * 100)]
	if trick_score > 0:
		txt += "    tricks: %d" % trick_score
	if box_timer > 0.0:
		txt += "    BOXED %d%%" % int(box_timer / BOX_IN_SECONDS * 100.0)
	hud.text = txt
	# the strip goes red while the box-in clock is running; REC blinks once a second
	hud.add_theme_color_override("font_color", UiSkin.RED if box_timer > 0.0 else UiSkin.TEXT)
	if _rec_lamp != null:
		_rec_lamp.modulate.a = 1.0 if fmod(survived, 1.0) < 0.6 else 0.25

# ---------- condition damage (decision 10: ONE scalar, floor-clamped) ----------

## Single entry point for all damage (crash impacts + spike strips).
func apply_damage(amount: float, source: String) -> void:
	if caught or amount <= 0.0:
		return
	var before := condition
	condition = maxf(0.0, condition - amount)
	if source == "spikes":
		stats["spike_hits"] = int(stats["spike_hits"]) + 1
	else:
		stats["crashes"] = int(stats["crashes"]) + 1
	if _debug_on:
		print("[dmg] %s -%.1f -> %.0f" % [source, amount, condition])
	# condition thresholds are commentary cue points (decision 11)
	for th in tuning.cond_thresholds:
		if before > float(th) and condition <= float(th):
			print("[event] cond_below=%d" % int(th))
			if commentary != null:
				commentary.post("cond_%d" % int(th), {}, true)
	if commentary != null:
		if source == "spikes":
			commentary.post("spike_hit", {}, true)
		elif amount >= 20.0:
			commentary.post("big_crash")
	# Slice 4: condition 0 ends the run. A total loss stalls the engine and
	# coasts a death-slide (wreck_hold s) before sharing the run-end tail.
	if condition <= 0.0 and not caught and not _wrecked:
		_wreck()


var _debug_on := false


## Impact damage: delta-v across the physics step when a NEW body contact
## begins. Scraperubbing stays under the threshold; real crashes cost condition.
func _on_impact_body(body: Node) -> void:
	if caught:
		return
	if _landing_grace > 0.0:
		return  # trick landing settle: ramps reward you, they don't wreck you
	var v := car.linear_velocity
	var dv := Vector2(_prev_v.x - v.x, _prev_v.z - v.z).length()
	# capstone hook FIRST: a building hit at wreck threshold is worth reacting to
	# even when it is too soft to cost condition — and when the WRECKING BALL
	# takes the hit (the building/prop goes), the wall takes the damage, not you.
	if _monster_crush(body):
		return  # the truck rolled over it: the cop takes the damage
	if _wrecking_tick(body, dv):
		return
	var over := dv - float(tuning.impact_threshold)
	if over <= 0.0:
		return
	if commentary != null and dv >= 10.0 and body is Node3D and (body as Node3D).is_in_group("cops"):
		commentary.post("pit_attempt", {}, true)  # cop-initiated hard hit = PIT
	apply_damage(minf(over * float(tuning.impact_per_ms), float(tuning.impact_hit_cap)), "impact")


## ---------- capstone: MONSTER TRUCK crush ----------
## A cop/traffic car the truck hits with real closing speed is FLATTENED: its
## visual squashes to a pancake, its collision box drops to a kerb-height ramp
## (the giant wheels roll up and over it), it is knocked out of the chase, and
## the truck bucks over the wreck. No condition cost: that is the perk.
func _monster_crush(body: Node) -> bool:
	if not _owns_capstone("monster_truck") or car == null:
		return false
	if not (body is RigidBody3D) or not body.has_method("knock_out"):
		return false
	var rb := body as RigidBody3D
	if bool(rb.get_meta("crushed", false)):
		return true  # already a pancake: rolling over it is free
	var close := (Vector3(_prev_v.x, 0.0, _prev_v.z) - Vector3(rb.linear_velocity.x, 0.0, rb.linear_velocity.z)).length()
	if close < 6.0:
		return false
	rb.set_meta("crushed", true)
	rb.call("knock_out", float(tuning.tornado_ko_s) + 4.0)
	var dir := _wreck_dir()
	# shove it down and ahead (the tyres climb, the cop is pressed into the road)
	rb.apply_central_impulse((dir * minf(close * 0.45, 12.0) + Vector3.DOWN * 3.0) * rb.mass)
	for c in rb.get_children():
		if c is CollisionShape3D:
			var cs := c as CollisionShape3D
			if cs.shape is BoxShape3D:
				var bs := (cs.shape as BoxShape3D).duplicate() as BoxShape3D
				bs.size = Vector3(bs.size.x, 0.4, bs.size.z)
				cs.shape = bs
				cs.position = cs.position + Vector3(0.0, -0.25, 0.0)
		elif c is Node3D:
			var n := c as Node3D
			var tw := n.create_tween().set_parallel(true)
			tw.tween_property(n, "scale", n.scale * Vector3(1.12, 0.3, 1.08), 0.12) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.tween_property(n, "position:y", n.position.y * 0.3 - 0.18, 0.12)
	var at := rb.global_position + Vector3.UP * 0.6
	CapstoneFX.spark_burst(self, at, Vector3.UP, Color(1.0, 0.6, 0.15), 40, 12.0)
	CapstoneFX.spark_burst(self, at, dir + Vector3.UP, Color(0.75, 0.9, 1.0), 26, 9.0, 0.14)
	CapstoneFX.dust_burst(self, at, Vector3(3.0, 0.6, 4.0), WRECK_DUST, 12, 1.6)
	# the truck bucks over the wreck
	car.apply_central_impulse(Vector3.UP * 1.6 * car.mass)
	_landing_grace = maxf(_landing_grace, 0.4)
	_shake(0.35)
	if _dbg_print:
		print("[monster] crushed %s at %.1f m/s" % [rb.name, close])
	return true

## ---------- capstone: WRECKING BALL (tier-3: the WHOLE building comes down) ----------
## Budget approach (06-capstones.md) kept: the city stays static and only a
## POOL of RigidBody3D proxies ever goes dynamic. A hard hit (or the car bearing
## into a facade at speed) takes the WHOLE building:
##
##  - its solid goes: model buildings each own ONE box in their chunk's static
##    compound (city_loader col_boxes, meta ring), so exactly that lot's box is
##    disabled — for everybody, the building is no longer there. Procedural
##    tail walls (merged trimesh, no box of their own) fall back to the
##    collision-layer swap (bit 64: gone for the driver only, for a window).
##  - a proxy body the size of the lot (>= 6 m) stands up carrying the
##    building's own art (hero GLB reparented / tier-B MultiMesh instance
##    blanked and handed over) and is thrown along the car's heading with a
##    tumble. It is a 6-90 t body: cops it lands on are knocked out.
##  - the impact SELLS it: shatter chunks (pooled small bodies wearing the
##    building's own material), a billowing dust cloud, glints, camera shake,
##    and the car loses speed (wreck_hit_keep) — but NO condition damage: the
##    wall takes the damage, that is the perk.
##  - the wreck STAYS: a proxy that comes to rest freezes where it lies as
##    rubble (driving into it again re-kicks it). The building only stands back
##    up once the car is wreck_range_m away (out of sight), or when the pool
##    needs the body for a new hit — then the farthest wreck is recycled.
##
## Small end of the same rule: palms (frozen RigidBody3D, no contacts of their
## own) and small static props are yeeted on contact. Ground, ocean and roads
## are tagged and never move.
const WreckChunkCount := 26
var _wreck_pool: Array = []   # building proxies; built on first use, never at boot
var _wreck_active := {}       # proxy -> {"ring","wall","vis","key","age","still","rest","air"}
var _chunk_pool: Array = []   # shatter chunks
var _chunk_active := {}       # chunk -> s left
var _wreck_hold := {}         # key (ring / collider / palm) -> s before it may move again
var _wreck_open := {}         # fallback: collider opened for the driver -> {"layer","mask","t"}
var _wreck_prev_sp := 0.0     # horizontal speed last physics step
var _wreck_rearm_t := 0.0     # s until the next building may be knocked loose
var _wreck_yeet := {}         # body the tornado threw -> {"t": s left, "v": peak speed}
var _wreck_mat_cache := {}    # building material -> triplanar chunk material
var _wreck_taken := 0         # buildings knocked loose this run (probe/test counter)
const WRECK_AWAY := Vector3(0.0, -200.0, 0.0)  # parked bodies: nothing drives here
const WRECK_OPEN_LAYER := Layers.OPEN_WALL
const WRECK_DUST := Color(0.74, 0.69, 0.61)
const WRECK_PALETTE := [Color(0.93, 0.9, 0.84), Color(0.86, 0.72, 0.66),
	Color(0.62, 0.78, 0.76), Color(0.55, 0.53, 0.5), Color(0.8, 0.77, 0.7)]

## body_entered hook. Returns true when the wrecking ball ABSORBED the hit (a
## building or prop took it) — the caller then skips condition damage.
func _wrecking_tick(body: Node, dv: float) -> bool:
	if not _owns_capstone("wrecking_ball") or car == null:
		return false
	if _wreck_yeet_prop(body):
		return true
	if body is RigidBody3D and _wreck_active.has(body):
		# rammed the rubble of a building it already took: shove it again
		var sp := Vector2(_prev_v.x, _prev_v.z).length()
		if sp > 8.0:
			_wreck_rekick(body as RigidBody3D, _wreck_dir())
			return true
		return false
	if body is StaticBody3D and not bool(body.get_meta("building", false)) \
			and not bool(body.get_meta("road", false)):
		return _wreck_prop_swap(body as CollisionObject3D)
	if not bool(body.get_meta("building", false)):
		return false
	var pre := Vector2(_prev_v.x, _prev_v.z).length()
	if dv < float(tuning.wreck_hit_dv) and pre < float(tuning.wreck_roll_mps):
		return false  # a scrape, not a hit
	return _wreck_hit_near(car.global_position, float(tuning.wreck_reach_m), true)

## Find the building the car is hitting (nearest box face, biased to the way
## it is driving) and take it. `impact` = the car really struck it (speed cost).
func _wreck_hit_near(at: Vector3, reach: float, impact: bool) -> bool:
	var hit := _wreck_find(at, reach, _wreck_dir())
	if hit.is_empty():
		return false
	return _wreck_take(int(hit["ring"]), hit["body"] as CollisionObject3D,
		_wreck_dir(), at, impact)

## Nearest building solid around `at`: {"ring", "body", "d"} ({} when none).
## Uses the query's SHAPE index (intersect_shape results carry no contact
## point): a model building's box names its ring directly; a merged procedural
## wall falls back to the city's nearest-ring lookup.
func _wreck_find(at: Vector3, reach: float, dir: Vector3) -> Dictionary:
	var space := get_world_3d().direct_space_state
	if space == null:
		return {}
	var q := PhysicsShapeQueryParameters3D.new()
	var sph := SphereShape3D.new()
	sph.radius = maxf(reach, 1.0)
	q.shape = sph
	q.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * 0.8)
	q.collision_mask = Layers.WORLD
	q.collide_with_bodies = true
	q.collide_with_areas = false
	if car != null:
		q.exclude = [car.get_rid()]
	var best := {}
	var best_d := 1e9
	for h in space.intersect_shape(q, 32):
		var col: Object = h.get("collider")
		if col == null or not (col is CollisionObject3D) \
				or not bool((col as Node).get_meta("building", false)):
			continue
		var ring := -1
		var d := 1e9
		if city_world != null:
			ring = int(city_world.ring_of_shape(col, int(h.get("shape", -1))))
		if ring >= 0:
			var box: AABB = city_world.wreck_box(ring)
			if not box.has_volume():
				continue
			# distance to the box surface, minus a bias for the box AHEAD
			var c := box.get_center()
			var closest := Vector3(clampf(at.x, box.position.x, box.end.x), at.y,
				clampf(at.z, box.position.z, box.end.z))
			var to := c - at
			to.y = 0.0
			d = closest.distance_to(Vector3(at.x, at.y, at.z)) \
				- (to.normalized().dot(dir) * 3.0 if to.length_squared() > 0.01 else 0.0)
		else:
			ring = _wreck_ring_for(col as CollisionObject3D, at)
			d = reach  # procedural wall: only if nothing better is in range
		if _wreck_proxy_for(ring, col as CollisionObject3D) != null:
			continue  # that one is already down
		if float(_wreck_hold.get(ring if ring >= 0 else col, 0.0)) > 0.0:
			continue
		if d < best_d:
			best_d = d
			best = {"ring": ring, "body": col, "d": d}
	return best

## A palm (planted RigidBody3D, freeze=true) or any other frozen prop reports
## NOTHING when it is rammed, because a frozen body has no contacts of its own:
## the car's body_entered is the collision. Hand the momentum over as one
## impulse — the tree comes out of the ground instead of wobbling against it.
func _wreck_yeet_prop(body: Node) -> bool:
	if car == null or not (body is RigidBody3D):
		return false
	var rb := body as RigidBody3D
	if rb.is_queued_for_deletion() or bool(rb.get_meta("road", false)):
		return false
	if not (rb.is_in_group("palm") or bool(rb.get_meta("prop", false))):
		return false
	if float(_wreck_hold.get(rb, 0.0)) > 0.0:
		return false  # this one is already on the ground, thanks
	if car.linear_velocity.length() < float(tuning.wreck_prop_min_mps) \
			and Vector2(_prev_v.x, _prev_v.z).length() < float(tuning.wreck_prop_min_mps):
		return false
	var dir := _wreck_dir()
	if rb.freeze:
		rb.freeze = false  # planted -> loose: Jolt re-adds it as a dynamic body
	# dv * mass, applied above its base so it topples rather than slides
	rb.apply_impulse(dir * float(tuning.wreck_yeet_mps) * maxf(rb.mass, 1.0),
			Vector3(0.0, 1.5, 0.0))
	rb.angular_velocity += Vector3(dir.z, 0.4, -dir.x) * 2.5
	rb.add_collision_exception_with(car)  # it is going down, not stopping you
	var cv := car.linear_velocity
	if Vector2(_prev_v.x, _prev_v.z).length() > Vector2(cv.x, cv.z).length():
		car.linear_velocity = Vector3(_prev_v.x * 0.85, cv.y, _prev_v.z * 0.85)
	_wreck_hold[rb] = float(tuning.wreck_repeat_s)
	CapstoneFX.dust_burst(self, rb.global_position + Vector3.UP * 0.5,
		Vector3(1.5, 0.5, 1.5), WRECK_DUST, 10, 1.8)
	_shake(0.12)
	if _dbg_print:
		print("[wreck] yeeted %s at %s" % [str(body.name), str(rb.global_position)])
	return true

## A prop that is a plain StaticBody3D (a bin, a sign, a shelter): measure its own
## box, hand its collision to a proxy the same size and throw it. Anything bigger
## than wreck_prop_max_m is city infrastructure and stays put.
func _wreck_prop_swap(wall: CollisionObject3D) -> bool:
	if wall == null or float(_wreck_hold.get(wall, 0.0)) > 0.0:
		return false
	var box := _collider_box(wall)
	if not box.has_volume() or box.get_longest_axis_size() > float(tuning.wreck_prop_max_m):
		return false
	_wreck_open_wall(wall)
	var kg := clampf(box.get_volume() * 250.0, 25.0, 4000.0)
	return _wreck_launch(box, _wreck_dir(), wall, -1, kg, wall)

## Per-physics-frame upkeep + the triggers body_entered cannot see:
## 1. a hard deceleration in ONE step (a car already pressed to a wall opens no
##    NEW contact, so body_entered misses most real crashes);
## 2. the car bearing into a facade at speed: the box ahead is about to be hit
##    this frame or the next — take it now, so the car punches THROUGH instead
##    of the solver stopping it dead a frame before the hook runs;
## 3. whatever the tornado is carrying (see _wreck_yeets) — the capstones
##    combo, funnel throws a cop, wrecking ball bills the wall it lands on.
func _wreck_watch(dt: float) -> void:
	# first, and whether or not the perk is still owned: a wall opened for the
	# driver must never be left open by a run ending mid-collapse
	_wreck_close_walls(dt)
	_tick_chunks(dt)
	if not _owns_capstone("wrecking_ball"):
		if not _wreck_active.is_empty():
			_reclaim_wreckage(dt)
		return
	_wreck_rearm_t -= dt
	if not _wreck_hold.is_empty():
		for k in _wreck_hold.keys():
			var left := float(_wreck_hold[k]) - dt
			if left <= 0.0:
				_wreck_hold.erase(k)
			else:
				_wreck_hold[k] = left
	var sp := Vector2(car.linear_velocity.x, car.linear_velocity.z).length()
	if _wreck_prev_sp - sp >= float(tuning.wreck_step_dv) and _wreck_prev_sp >= float(tuning.wreck_hit_dv):
		_wreck_hit_near(car.global_position, float(tuning.wreck_open_reach_m), true)
	_wreck_prev_sp = sp
	if sp >= float(tuning.wreck_roll_mps) and _wreck_rearm_t <= 0.0:
		var dir := _wreck_dir()
		# the nose is 2.2 m ahead of the body origin; look one step-and-a-bit
		# past it (a 60 m/s car covers 1 m per physics frame)
		var probe := car.global_position + dir * (2.6 + sp * 0.04)
		var hit := _wreck_find(probe, 1.8, dir)
		if not hit.is_empty() and float(hit["d"]) < 1.2:
			if _wreck_take(int(hit["ring"]), hit["body"] as CollisionObject3D, dir, probe, true):
				_wreck_rearm_t = float(tuning.wreck_rearm_s) * 0.35
	_wreck_yeets(dt)
	if not _wreck_active.is_empty():
		_reclaim_wreckage(dt)

## Fallback window on a merged wall opened via the layer swap: when it is up the
## layer goes back and the wall is a wall for the player again.
func _wreck_close_walls(dt: float) -> void:
	if _wreck_open.is_empty():
		return
	for w in _wreck_open.keys():
		var st: Dictionary = _wreck_open[w]
		st["t"] = float(st["t"]) - dt
		var wall := w as CollisionObject3D
		var live := wall != null and is_instance_valid(wall)
		if float(st["t"]) > 0.0 and live:
			continue
		_wreck_open.erase(w)
		if not live:
			continue
		wall.collision_layer = int(st["layer"])
		wall.collision_mask = int(st["mask"])

## The GETAWAY combo, billed: a body the funnel threw is watched for the length
## of its flight; the moment it ARRIVES somewhere hard (speed drop), the
## building it arrived against comes down.
func _wreck_yeets(dt: float) -> void:
	if _wreck_yeet.is_empty():
		return
	var done: Array = []
	for b in _wreck_yeet.keys():
		var st: Dictionary = _wreck_yeet[b]
		st["t"] = float(st["t"]) - dt
		var body := b as RigidBody3D
		if body == null or not is_instance_valid(body) or not body.is_inside_tree() \
				or body.is_queued_for_deletion() or float(st["t"]) <= 0.0:
			done.append(b)
			continue
		var sp := body.linear_velocity.length()
		if float(st["v"]) - sp < float(tuning.wreck_yeet_dv):
			st["v"] = maxf(float(st["v"]), sp)
			continue
		var dir := body.linear_velocity
		dir.y = 0.0
		if dir.length_squared() < 0.01:
			dir = body.global_position - car.global_position
			dir.y = 0.0
		dir = dir.normalized() if dir.length_squared() > 0.01 else _wreck_dir()
		var hit := _wreck_find(body.global_position, float(tuning.wreck_yeet_reach_m), dir)
		if not hit.is_empty():
			_wreck_take(int(hit["ring"]), hit["body"] as CollisionObject3D, dir,
				body.global_position, false)
		done.append(b)
	for b in done:
		_wreck_yeet.erase(b)

## Nearest ring to a point via the city's spatial lookup (procedural walls).
func _wreck_ring_for(wall: CollisionObject3D, at: Vector3) -> int:
	if wall == null or not is_instance_valid(wall):
		return -1
	if wall.has_meta("ring"):
		return int(wall.get_meta("ring"))
	return int(city_world.wreck_ring_at(at)) if city_world != null else -1

## The way the car is driving into its own crash (ground plane only).
func _wreck_dir() -> Vector3:
	var dir := car.linear_velocity
	dir.y = 0.0
	if dir.length_squared() < 4.0:
		dir = Vector3(_prev_v.x, 0.0, _prev_v.z)  # stopped dead by the hit itself
	if dir.length_squared() < 0.01:
		dir = car.global_basis.x  # Flos frame: +X forward
		dir.y = 0.0
	return dir.normalized()

## TAKE THE BUILDING: solid off, proxy up with the building's art, thrown;
## shatter + dust + shake; the car pays speed, not condition.
func _wreck_take(ring: int, hit: CollisionObject3D, dir: Vector3, at: Vector3,
		impact: bool) -> bool:
	if hit == null and ring < 0:
		return false
	var key: Variant = ring if ring >= 0 else hit
	if float(_wreck_hold.get(key, 0.0)) > 0.0 or _wreck_proxy_for(ring, hit) != null:
		return false
	var box: AABB = city_world.wreck_box(ring) if (ring >= 0 and city_world != null) else AABB()
	if not box.has_volume():
		box = _collider_box(hit)
	if not box.has_volume():
		return false
	# the footprint goes as ONE body; 6 m across is the floor (a strip narrower
	# than that is a face chip off a wall, the effect this replaced)
	var size := Vector3(maxf(box.size.x, 6.0), maxf(box.size.y, 2.0), maxf(box.size.z, 6.0))
	var proxy := AABB(box.get_center() - size * 0.5, size)
	# mass off the volume, not off concrete: a shell around empty floors
	var kg := clampf(size.x * size.y * size.z * float(tuning.wreck_proxy_density),
			float(tuning.wreck_proxy_min_kg), float(tuning.wreck_proxy_max_kg))
	# the building's solid goes for everyone; a merged wall without its own box
	# opens for the driver only (layer swap window)
	var own_solid: bool = ring >= 0 and city_world != null and bool(city_world.wreck_set_solid(ring, false))
	if not own_solid and hit != null:
		_wreck_open_wall(hit, true)
	var pre_v := Vector3(_prev_v.x, 0.0, _prev_v.z)
	var speed := maxf(pre_v.length(), Vector2(car.linear_velocity.x, car.linear_velocity.z).length())
	var mat := _wreck_launch(proxy, dir, hit, ring, kg, key, speed)
	if not mat:
		if own_solid:
			city_world.wreck_set_solid(ring, true)
		return false
	_wreck_taken += 1
	# --- the hit, sold ---
	var face := Vector3(clampf(at.x, box.position.x, box.end.x), box.position.y + 1.2,
		clampf(at.z, box.position.z, box.end.z))
	var st: Dictionary = _wreck_active.get(_wreck_proxy_for(ring, hit), {})
	_wreck_shatter(box, face, dir, speed, st.get("vis") as Node3D)
	CapstoneFX.dust_burst(self, Vector3(box.get_center().x, box.position.y + 1.0, box.get_center().z),
		Vector3(box.size.x, 2.0, box.size.z), WRECK_DUST,
		int(clampf(box.size.x * box.size.z / 12.0, 16.0, 36.0)), 2.6)
	if bool(st.get("collapse", false)):
		# the demolition cloud: rolls out low from the footprint as it drops
		CapstoneFX.dust_burst(self, Vector3(box.get_center().x, box.position.y + box.size.y * 0.35,
			box.get_center().z), Vector3(box.size.x * 0.9, box.size.y * 0.6, box.size.z * 0.9),
			WRECK_DUST, 30, 3.4)
	CapstoneFX.spark_burst(self, face, -dir + Vector3.UP * 0.6, Color(0.85, 0.95, 1.0), 36, 14.0, 0.12)
	if impact:
		# a building is heavy: the car punches through but pays for it in speed
		var keep := float(tuning.wreck_hit_keep)
		var v := car.linear_velocity
		var hv := pre_v * keep if pre_v.length() > Vector2(v.x, v.z).length() else Vector3(v.x, 0.0, v.z) * keep
		car.linear_velocity = Vector3(hv.x, v.y, hv.z)
		_landing_grace = maxf(_landing_grace, 0.25)  # the wall took the damage
		_shake(0.6)
	else:
		_shake(clampf(30.0 / maxf(at.distance_to(car.global_position), 1.0), 0.1, 0.5))
	if commentary != null:
		commentary.post("big_crash", {}, true)
	if _dbg_print:
		print("[wreck] t=%.1f building ring=%d %s m loose at %s v=%.1f active=%d solid_off=%s" % [
			survived, ring, str(proxy.size), str(box.get_center()), speed,
			_wreck_active.size(), str(own_solid)])
	return true

## Stand the proxy up AS the building: its box, its mass, its art, thrown the way
## the car was going with an end-over-end tumble.
func _wreck_launch(box: AABB, dir: Vector3, wall: CollisionObject3D, ring: int,
		kg: float, key: Variant, speed: float = -1.0) -> bool:
	if car == null:
		return false
	_build_wreck_pool()
	var rb: RigidBody3D = _take_wreck_chunk(key)
	if rb == null:
		return false
	var cs := rb.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cs == null:
		return false
	var sh := BoxShape3D.new()  # fresh per launch: shared shapes across bodies are illegal
	sh.size = box.size
	cs.shape = sh
	var mesh := rb.get_node_or_null("BoxMesh") as MeshInstance3D
	if mesh != null:
		var bm := BoxMesh.new()
		bm.size = box.size
		mesh.mesh = bm
	rb.mass = kg
	rb.freeze = false
	rb.set_global_transform(Transform3D(Basis.IDENTITY, box.get_center()))
	if speed < 0.0:
		speed = car.linear_velocity.length()
	var kick := clampf(speed * float(tuning.wreck_launch_x),
			float(tuning.wreck_launch_min_mps), float(tuning.wreck_launch_max_mps))
	# up and off the line the car is driving: a building skating down the lane
	# ahead is a wall the driver runs into again; one that heaves up and
	# tumbles to the side is a spectacle the chase drives past
	# It goes to the side it already stands on (never across the car's line),
	# and slower than the car hit it: a building the car drives UNDER fills
	# the chase camera with its underside for a second.
	var lat := Vector3.UP.cross(dir).normalized()
	var off := box.get_center() - car.global_position
	var sgn := signf(off.dot(lat))
	if absf(off.dot(lat)) < 1.0:
		sgn = 1.0 if randf() < 0.5 else -1.0
	var side := lat * sgn
	# SMALL lots get YEETED (up, out, tumbling); BIG ones are knocked OVER —
	# a 20 m block heaved into the air is a slab over the camera, a 20 m block
	# toppling onto its side next to the road is the shot
	var big := clampf((box.get_longest_axis_size() - 9.0) / 10.0, 0.0, 1.0)
	var fly := (dir * 0.45 + side * 0.7).normalized()
	var span := maxf(box.get_longest_axis_size() * 0.15, 1.0)
	var collapse := big >= 0.5
	if collapse:
		# DEMOLITION: a big lot comes straight DOWN into its own dust cloud,
		# leaning away from the car — never up and over the chase camera (a
		# heaved or toppled 20 m block put its underside across the whole frame
		# for two seconds). It sinks through the street (world off its mask),
		# still crushing any cop/traffic under it, and settles as a rubble
		# stump (see _reclaim_wreckage).
		# bit 64 + chase-only mask: the street can't hold it up (either side
		# naming the other pairs a contact), cops still eat it, the driver
		# drives through the dust where it stood
		rb.collision_layer = WRECK_OPEN_LAYER
		rb.collision_mask = Layers.VEHICLES
		rb.linear_velocity = Vector3.DOWN * 5.5 + side * 1.6 + dir * 1.2
		rb.angular_velocity = Vector3.UP.cross(side).normalized() * 0.32 \
			+ Vector3.UP.cross(dir).normalized() * 0.12
	else:
		rb.collision_layer = Layers.WORLD
		rb.collision_mask = Layers.WORLD | Layers.VEHICLES
		rb.linear_velocity = dir * kick * 0.45 + side * kick * 0.7 \
			+ Vector3.UP * float(tuning.wreck_launch_up_mps)
		# spin: the top LEADS the way it is going (omega = up x heading)
		rb.angular_velocity = (Vector3.UP.cross(fly).normalized() + Vector3.UP * 0.25 * sgn) * (2.4 / span)
	rb.reset_physics_interpolation()
	# the driver punches THROUGH the lot it just took: no contact with its own
	# wreck until that comes to rest (then ramming the rubble re-kicks it)
	rb.add_collision_exception_with(car)
	var vis: Node3D = null
	if ring >= 0 and city_world != null:
		vis = city_world.wreck_claim_visual(ring)
	if vis != null:
		var slot := rb.get_node_or_null("VisualSlot") as Node3D
		if slot == null:
			vis = null
		else:
			var gt: Transform3D = vis.global_transform if vis.is_inside_tree() else vis.transform
			slot.add_child(vis)
			vis.global_transform = gt
			for gi in [vis] + vis.find_children("*", "GeometryInstance3D", true, false):
				if gi is GeometryInstance3D:
					(gi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if mesh != null:
		# the building's art flies; the concrete box shrinks to its FOUNDATION
		# slab (a toppling GLB shows its open underside otherwise)
		mesh.visible = true
		if vis != null:
			var slab := BoxMesh.new()
			slab.size = Vector3(box.size.x * 0.97, 0.7, box.size.z * 0.97)
			mesh.mesh = slab
			mesh.position = Vector3(0.0, -box.size.y * 0.5 + 0.3, 0.0)
		else:
			mesh.position = Vector3.ZERO
	if mesh != null and collapse:
		mesh.visible = vis == null  # the slab would only show underground
	_wreck_active[rb] = {"ring": ring, "wall": wall, "vis": vis, "key": key,
		"age": 0.0, "still": 0.0, "rest": false, "air": 0.0, "landed": false,
		"collapse": collapse, "base_y": box.position.y, "h": box.size.y}
	_wreck_hold[key] = float(tuning.wreck_repeat_s)
	return true

## Is the car inside (or within 2.5 m of) this proxy's box? Dropping the
## car/wreck exception while they overlap makes the solver spit the car out.
func _wreck_overlaps_car(rb: RigidBody3D) -> bool:
	var cs := rb.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cs == null or not (cs.shape is BoxShape3D):
		return false
	var half := (cs.shape as BoxShape3D).size * 0.5 + Vector3.ONE * 2.5
	var lp := rb.global_transform.affine_inverse() * car.global_position
	return absf(lp.x) < half.x and absf(lp.y) < half.y and absf(lp.z) < half.z

## The building is already down and the car rams it again: hand over momentum.
func _wreck_rekick(rb: RigidBody3D, dir: Vector3) -> void:
	if rb == null or not is_instance_valid(rb) or car == null:
		return
	var st: Dictionary = _wreck_active.get(rb, {})
	rb.freeze = false
	var sp := maxf(car.linear_velocity.length(), Vector2(_prev_v.x, _prev_v.z).length())
	var kick := clampf(sp * float(tuning.wreck_launch_x),
			float(tuning.wreck_launch_min_mps), float(tuning.wreck_launch_max_mps))
	var v := rb.linear_velocity * 0.4 + dir * kick * 0.8
	rb.linear_velocity = Vector3(v.x, maxf(v.y, float(tuning.wreck_launch_up_mps)), v.z)
	rb.angular_velocity += Vector3(dir.z, 0.5, -dir.x) * 1.5
	rb.add_collision_exception_with(car)
	if not st.is_empty():
		st["age"] = 0.0
		st["solid_car"] = false
		st["still"] = 0.0
		st["rest"] = false
		st["landed"] = false
		st["air"] = 0.0
	CapstoneFX.dust_burst(self, rb.global_position, Vector3(4, 2, 4), WRECK_DUST, 20, 2.6)
	_shake(0.35)
	var keep := float(tuning.wreck_hit_keep)
	var cv := car.linear_velocity
	car.linear_velocity = Vector3(_prev_v.x * keep, cv.y, _prev_v.z * keep)

## The proxy currently standing in for this building (null: still standing).
func _wreck_proxy_for(ring: int, wall: CollisionObject3D) -> RigidBody3D:
	if _wreck_active.is_empty():
		return null
	for rb in _wreck_active.keys():
		var st: Dictionary = _wreck_active[rb]
		if ring >= 0:
			if int(st.get("ring", -1)) == ring:
				return rb as RigidBody3D
		elif st.get("wall") == wall:
			return rb as RigidBody3D
	return null

## Fallback for merged walls with no box of their own: move the collider to bit
## 64 for the window — solid for the chase, gone for the driver.
func _wreck_open_wall(wall: CollisionObject3D, force: bool = false) -> void:
	if wall == null or not is_instance_valid(wall) or _wreck_open.has(wall):
		return
	if car == null or (not force and not _wreck_touching(wall)):
		return
	_wreck_open[wall] = {"layer": wall.collision_layer, "mask": wall.collision_mask,
		"t": float(tuning.wreck_open_s)}
	wall.collision_layer = WRECK_OPEN_LAYER
	wall.collision_mask = Layers.VEHICLES  # the chase still eats it

## Is the car within wreck_open_reach_m of THIS collider's actual geometry?
func _wreck_touching(wall: CollisionObject3D) -> bool:
	var space := get_world_3d().direct_space_state
	if space == null or car == null or wall == null:
		return false
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = SphereShape3D.new()
	q.shape.radius = maxf(float(tuning.wreck_open_reach_m), 1.0)
	q.transform = Transform3D(Basis.IDENTITY, car.global_position + Vector3.UP * 0.8)
	q.collision_mask = Layers.WORLD
	q.collide_with_bodies = true
	q.collide_with_areas = false
	q.exclude = [car.get_rid()]
	for h in space.intersect_shape(q, 16):
		if h.get("collider") == wall:
			return true
	return false

## Union of a collider's PRIMITIVE shapes in world space (props). Trimesh/convex
## shapes are skipped: a merged block reports a cell-sized box.
func _collider_box(obj: CollisionObject3D) -> AABB:
	if obj == null or not is_instance_valid(obj):
		return AABB()
	var out := AABB()
	var first := true
	for n in (obj as Node).find_children("*", "CollisionShape3D", true, false):
		var s: CollisionShape3D = n as CollisionShape3D
		if s == null or s.shape == null or s.disabled:
			continue
		var local := AABB()
		if s.shape is BoxShape3D:
			var b := s.shape as BoxShape3D
			local = AABB(-b.size * 0.5, b.size)
		elif s.shape is SphereShape3D:
			var r: float = (s.shape as SphereShape3D).radius
			local = AABB(Vector3(-r, -r, -r), Vector3(r * 2.0, r * 2.0, r * 2.0))
		elif s.shape is CylinderShape3D:
			var c := s.shape as CylinderShape3D
			local = AABB(Vector3(-c.radius, -c.height * 0.5, -c.radius),
				Vector3(c.radius * 2.0, c.height, c.radius * 2.0))
		elif s.shape is CapsuleShape3D:
			var cap := s.shape as CapsuleShape3D
			local = AABB(Vector3(-cap.radius, -cap.height * 0.5, -cap.radius),
				Vector3(cap.radius * 2.0, cap.height, cap.radius * 2.0))
		else:
			continue
		if not local.has_volume():
			continue
		var a: AABB = s.global_transform * local
		out = a if first else out.merge(a)
		first = false
	return AABB() if first else out

## Pool built lazily on the first hard hit: a stock run never allocates a body.
func _build_wreck_pool() -> void:
	if not _wreck_pool.is_empty():
		return
	var cap := int(clampf(float(tuning.wreck_pool), 2.0, 8.0))
	for i in cap:
		var rb := RigidBody3D.new()
		rb.name = "WreckBuilding%d" % i
		# world layer: a flying building shoves the car and the chase (mask 2/4)
		rb.collision_layer = Layers.WORLD
		rb.collision_mask = Layers.WORLD | Layers.VEHICLES
		rb.max_contacts_reported = 4
		rb.contact_monitor = true
		rb.mass = 30000.0
		rb.angular_damp = 0.15
		var cs := CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		rb.add_child(cs)
		var mi := MeshInstance3D.new()
		mi.name = "BoxMesh"
		var bm := BoxMesh.new()
		bm.size = Vector3.ONE
		mi.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.52, 0.49, 0.45)  # rubble concrete
		mat.roughness = 0.92
		mi.material_override = mat
		rb.add_child(mi)
		var slot := Node3D.new()
		slot.name = "VisualSlot"
		rb.add_child(slot)
		add_child(rb)
		rb.add_to_group("wreck_debris")
		rb.body_entered.connect(_on_wreck_contact.bind(rb))
		_park_wreck_chunk(rb)
		_wreck_pool.append(rb)

## A flying building lands on something: cops/traffic under it are done; the
## first ground contact after real air time throws up a dust cloud.
func _on_wreck_contact(other: Node, rb: RigidBody3D) -> void:
	var st: Dictionary = _wreck_active.get(rb, {})
	if st.is_empty():
		return
	if other != null and other.has_method("knock_out") and rb.linear_velocity.length() > 3.0:
		other.call("knock_out", float(tuning.tornado_ko_s))
		if other is RigidBody3D:
			(other as RigidBody3D).apply_central_impulse(
				(rb.linear_velocity * 0.5 + Vector3.UP * 5.0) * (other as RigidBody3D).mass)
		CapstoneFX.spark_burst(self, (other as Node3D).global_position + Vector3.UP,
			Vector3.UP, Color(1.0, 0.65, 0.2), 30, 10.0)
		return
	if not bool(st.get("landed", false)) and float(st.get("air", 0.0)) > 0.35:
		st["landed"] = true
		var p := rb.global_position
		CapstoneFX.dust_burst(self, Vector3(p.x, p.y - 1.0, p.z), Vector3(6, 1.5, 6),
			WRECK_DUST, 26, 3.0)
		_shake(clampf(40.0 / maxf(p.distance_to(car.global_position), 1.0), 0.05, 0.45))

## A free proxy if one is idle; otherwise recycle the wreck FARTHEST from the
## car (resting rubble first) — never the one already standing in for this lot.
func _take_wreck_chunk(keep: Variant) -> RigidBody3D:
	var pick: RigidBody3D = null
	var pick_score := -INF
	for rb in _wreck_pool:
		if not _wreck_active.has(rb):
			return rb as RigidBody3D
		var st: Dictionary = _wreck_active[rb]
		if st.get("key") == keep:
			continue
		var score: float = (rb as Node3D).global_position.distance_to(car.global_position) \
			+ (200.0 if bool(st.get("rest", false)) else 0.0)
		if score > pick_score:
			pick_score = score
			pick = rb as RigidBody3D
	if pick == null:
		return null
	_park_wreck_chunk(pick)
	_wreck_active.erase(pick)
	return pick

## Settle, freeze, and (only far from the car) give the building back.
func _reclaim_wreckage(dt: float) -> void:
	if _wreck_active.is_empty():
		return
	var done: Array = []
	var range2 := float(tuning.wreck_range_m) * float(tuning.wreck_range_m)
	for rb in _wreck_active.keys():
		var st: Dictionary = _wreck_active[rb]
		var body := rb as RigidBody3D
		st["age"] = float(st["age"]) + dt
		var away: float = body.global_position.distance_squared_to(car.global_position)
		if not bool(st["rest"]) and bool(st.get("collapse", false)):
			# sinking: crumple the art a little on the way down, settle as a
			# stump once ~80% of it is below the street
			var h := float(st["h"])
			var sunk := clampf((float(st["base_y"]) + h * 0.5 - body.global_position.y) / (h * 0.8), 0.0, 1.0)
			var slot := body.get_node_or_null("VisualSlot") as Node3D
			if slot != null:
				slot.scale = Vector3(1.0 + 0.08 * sunk, 1.0 - 0.35 * sunk, 1.0 + 0.08 * sunk)
			if sunk >= 1.0 or float(st["age"]) > 4.0:
				st["rest"] = true
				body.freeze = true
				body.linear_velocity = Vector3.ZERO
				body.angular_velocity = Vector3.ZERO
				CapstoneFX.dust_burst(self, Vector3(body.global_position.x, float(st["base_y"]) + 0.8,
					body.global_position.z), Vector3(h, 1.0, h), WRECK_DUST, 18, 2.2)
		elif not bool(st["rest"]):
			if body.get_contact_count() == 0:
				st["air"] = float(st["air"]) + dt
			# the car punched through the lot; once the wreck is clear of it
			# the building is solid again (drive into it = re-kick)
			if float(st["age"]) > 0.6 and not bool(st.get("solid_car", false)) \
					and not _wreck_overlaps_car(body):
				st["solid_car"] = true
				body.remove_collision_exception_with(car)
			if body.linear_velocity.length() < 0.8 and body.angular_velocity.length() < 0.6:
				st["still"] = float(st["still"]) + dt
			else:
				st["still"] = 0.0
			# came to rest (or tumbled long enough): it is RUBBLE now. Frozen
			# where it lies, solid for the car again (ram it: it re-kicks).
			if float(st["still"]) > 0.8 or float(st["age"]) > float(tuning.wreck_hold_s):
				st["rest"] = true
				body.freeze = true
				body.remove_collision_exception_with(car)
			elif body.global_position.y < -20.0:
				st["rest"] = true  # fell off the island: park it below
		# the building stands back up only when the car is far away
		if away > range2:
			done.append(rb)
	for rb in done:
		_park_wreck_chunk(rb)
		_wreck_active.erase(rb)

## Give the building back (solid + art), park the proxy frozen with no footprint.
func _park_wreck_chunk(rb: RigidBody3D) -> void:
	if rb == null or not is_instance_valid(rb):
		return
	var st: Dictionary = _wreck_active.get(rb, {})
	var ring := int(st.get("ring", -1))
	if st.has("key"):
		_wreck_hold.erase(st["key"])
	if city_world != null and ring >= 0:
		city_world.wreck_restore_visual(ring, st.get("vis") as Node3D)
		city_world.wreck_set_solid(ring, true)
	var slot := rb.get_node_or_null("VisualSlot") as Node3D
	if slot != null:
		for c in slot.get_children():
			if c.get_parent() != null:
				c.get_parent().remove_child(c)
			c.queue_free()
	if car != null:
		rb.remove_collision_exception_with(car)
	rb.linear_velocity = Vector3.ZERO
	rb.angular_velocity = Vector3.ZERO
	rb.collision_layer = Layers.WORLD
	rb.collision_mask = Layers.WORLD | Layers.VEHICLES
	if slot != null:
		slot.scale = Vector3.ONE
	var cs := rb.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cs != null:
		var sh := BoxShape3D.new()
		sh.size = Vector3.ONE * 1e-3  # parked: no footprint at all
		cs.shape = sh
	var mesh := rb.get_node_or_null("BoxMesh") as MeshInstance3D
	if mesh != null:
		mesh.visible = false
	rb.freeze = true
	rb.set_global_transform(Transform3D(Basis.IDENTITY, WRECK_AWAY))
	rb.reset_physics_interpolation()

# --- shatter chunks: the impact face bursting into the street ---

func _build_chunk_pool() -> void:
	if not _chunk_pool.is_empty():
		return
	for i in WreckChunkCount:
		var rb := RigidBody3D.new()
		rb.name = "WreckChunk%d" % i
		rb.collision_layer = Layers.WORLD
		rb.collision_mask = Layers.WORLD | Layers.VEHICLES
		rb.continuous_cd = true
		var cs := CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		cs.shape = BoxShape3D.new()
		rb.add_child(cs)
		var mi := MeshInstance3D.new()
		mi.name = "Mesh"
		mi.mesh = BoxMesh.new()
		rb.add_child(mi)
		add_child(rb)
		rb.add_to_group("wreck_chunk")
		rb.freeze = true
		rb.global_position = WRECK_AWAY
		_chunk_pool.append(rb)

## Chunk material: the struck building's own surface, triplanar so a 1 m box
## shows a believable patch of facade; palette stucco when there is none.
func _chunk_material(vis: Node3D) -> Material:
	var src: Material = null
	if vis != null:
		var mis: Array = [vis] if vis is MeshInstance3D else []
		mis.append_array(vis.find_children("*", "MeshInstance3D", true, false))
		for n in mis:
			var mi := n as MeshInstance3D
			if mi == null or mi.mesh == null:
				continue
			src = mi.material_override
			if src == null and mi.mesh.get_surface_count() > 0:
				src = mi.mesh.surface_get_material(0)
			if src != null:
				break
	if src is StandardMaterial3D:
		if not _wreck_mat_cache.has(src):
			var m := (src as StandardMaterial3D).duplicate() as StandardMaterial3D
			m.uv1_triplanar = true
			m.uv1_world_triplanar = false
			m.uv1_scale = Vector3.ONE * 0.35
			_wreck_mat_cache[src] = m
		return _wreck_mat_cache[src]
	var pm := StandardMaterial3D.new()
	pm.albedo_color = WRECK_PALETTE[randi() % WRECK_PALETTE.size()]
	pm.roughness = 0.9
	return pm

func _wreck_shatter(box: AABB, face: Vector3, dir: Vector3, speed: float, vis: Node3D) -> void:
	_build_chunk_pool()
	var n := int(clampf(box.size.x * box.size.z * box.size.y / 120.0, 8.0, 16.0))
	var mat := _chunk_material(vis)
	var side := Vector3.UP.cross(dir).normalized()
	var used := 0
	# reuse idle chunks first, then the oldest live ones
	var order: Array = _chunk_pool.duplicate()
	order.sort_custom(func(x, y): return float(_chunk_active.get(x, -1.0)) < float(_chunk_active.get(y, -1.0)))
	for rb in order:
		if used >= n:
			break
		var body := rb as RigidBody3D
		var s := randf_range(0.45, 1.6)
		var dims := Vector3(s * randf_range(0.7, 1.4), s * randf_range(0.4, 1.0), s * randf_range(0.7, 1.4))
		var cs := body.get_node("CollisionShape3D") as CollisionShape3D
		var sh := BoxShape3D.new()
		sh.size = dims
		cs.shape = sh
		var mi := body.get_node("Mesh") as MeshInstance3D
		var bm := BoxMesh.new()
		bm.size = dims
		mi.mesh = bm
		mi.material_override = mat if randf() < 0.75 else _chunk_material(null)
		mi.scale = Vector3.ONE
		body.mass = clampf(dims.x * dims.y * dims.z * 450.0, 30.0, 900.0)
		var spot := face + side * randf_range(-box.size.x, box.size.x) * 0.35 \
			+ Vector3.UP * randf_range(0.0, minf(box.size.y, 10.0))
		body.freeze = false
		body.global_transform = Transform3D(Basis.from_euler(Vector3(randf() * TAU, randf() * TAU, randf() * TAU)), spot)
		body.reset_physics_interpolation()
		var v := dir * speed * randf_range(0.55, 1.15) + side * randf_range(-7.0, 7.0) \
			+ Vector3.UP * randf_range(3.0, 11.0)
		body.linear_velocity = v
		body.angular_velocity = Vector3(randf_range(-9, 9), randf_range(-9, 9), randf_range(-9, 9))
		body.add_collision_exception_with(car)
		_chunk_active[body] = randf_range(5.0, 7.5)
		used += 1

func _tick_chunks(dt: float) -> void:
	if _chunk_active.is_empty():
		return
	var done: Array = []
	for rb in _chunk_active.keys():
		var body := rb as RigidBody3D
		var left := float(_chunk_active[rb]) - dt
		_chunk_active[rb] = left
		if left < 4.6 and car != null:
			body.remove_collision_exception_with(car)  # clear of the car: solid again
		var mi := body.get_node("Mesh") as MeshInstance3D
		if left < 0.5:
			mi.scale = Vector3.ONE * maxf(left / 0.5, 0.01)  # crumble away
		if left <= 0.0 or body.global_position.y < -20.0:
			done.append(rb)
	for rb in done:
		_chunk_active.erase(rb)
		var body := rb as RigidBody3D
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		body.freeze = true
		body.global_position = WRECK_AWAY

## Visual gauge instead of a HUD bar: light smoke -> heavy smoke -> sparks.
func _update_damage_visuals() -> void:
	var c01 := condition / 100.0
	if c01 >= 0.95:
		_smoke.emitting = false  # amount=0 is illegal; toggle emitting instead
	else:
		_smoke.emitting = true
		_smoke.amount = int(lerpf(8.0, 140.0, 1.0 - c01))
	_sparks.visible = c01 < 0.3


func _make_smoke() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 8  # min legal; _update_damage_visuals toggles emitting
	p.emitting = false
	p.lifetime = 1.8
	p.preprocess = 0.6
	var proc := ParticleProcessMaterial.new()
	proc.direction = Vector3(0.0, 1.0, 0.0)
	proc.spread = 25.0
	proc.initial_velocity_min = 1.2
	proc.initial_velocity_max = 3.0
	proc.gravity = Vector3.ZERO
	p.process_material = proc
	var bm := BoxMesh.new()
	bm.size = Vector3(0.3, 0.3, 0.3)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.25, 0.25, 0.27)
	mat.emission_enabled = true
	mat.emission = Color(0.18, 0.18, 0.2)
	bm.material = mat
	p.draw_pass_1 = bm
	p.position = Vector3(1.6, 0.55, 0.0)  # under the hood: Flos frame +X forward
	p.visibility_aabb = AABB(Vector3(-6, -3, -6), Vector3(12, 12, 12))
	return p


func _make_sparks() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 26
	p.lifetime = 0.5
	var proc := ParticleProcessMaterial.new()
	proc.direction = Vector3(0.0, 0.6, 1.0)
	proc.spread = 60.0
	proc.initial_velocity_min = 4.0
	proc.initial_velocity_max = 9.0
	proc.gravity = Vector3(0.0, -18.0, 0.0)
	p.process_material = proc
	var bm := BoxMesh.new()
	bm.size = Vector3(0.09, 0.09, 0.09)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.6, 0.1)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.55, 0.05)
	mat.emission_energy_multiplier = 4.0
	bm.material = mat
	p.draw_pass_1 = bm
	p.position = Vector3(1.0, 0.0, 0.0)  # front underside (Flos +X fwd)
	p.visible = false
	return p


# ---------- box-in timer (decision 7: the ONE bust condition) ----------

const BOX_IN_RADIUS := 15.0
const BOX_IN_SPEED_MPH := 15.0
const BOX_IN_SECONDS := 3.0

## Commentary taxonomy emitters owned by the player side: speed milestones
## and the off-road asymmetry (player may leave the road; cops may not).
func _commentary_checks(dt: float) -> void:
	if commentary == null:
		return
	var mph := car.linear_velocity.length() * 2.23694
	if _milestone_i < SPEED_MILESTONES_MPH.size() and mph >= float(SPEED_MILESTONES_MPH[_milestone_i]):
		commentary.post("speed_%d" % SPEED_MILESTONES_MPH[_milestone_i], {}, true)
		_milestone_i += 1
	_offroad_check -= dt
	if _offroad_check > 0.0 or police == null:
		return
	_offroad_check = 0.5
	var g: RefCounted = police.graph
	var nk: String = g.nearest(car.global_position, car.global_position.y)
	var d: float = g.pos(nk).distance_to(car.global_position)
	if d > float(tuning.offroad_dist):
		_offroad_for += 0.5
		if _offroad_for >= 2.0 and _offroad_armed:
			_offroad_armed = false
			commentary.post("offroad")
	else:
		_offroad_for = 0.0
		_offroad_armed = true


func _check_box_in(dt: float) -> void:
	var n := 0
	var r2 := BOX_IN_RADIUS * BOX_IN_RADIUS
	for c in get_tree().get_nodes_in_group("cops"):
		if not (c is Node3D):
			continue
		var d := car.global_position - (c as Node3D).global_position
		if d.x * d.x + d.z * d.z < r2:
			n += 1
	var mph := car.linear_velocity.length() * 2.23694
	if n >= 2 and mph < BOX_IN_SPEED_MPH:
		box_timer += dt
		if box_timer >= 0.7 and _boxin_armed:
			_boxin_armed = false
			commentary.post("boxin_close")
		if box_timer >= BOX_IN_SECONDS:
			_arrest()
	else:
		# breaking speed or escaping the box bleeds the timer (comeback mechanic)
		box_timer = maxf(0.0, box_timer - dt * 1.5)
		if box_timer <= 0.0:
			_boxin_armed = true

var _ghost_spent := false  # slice 5b: GHOST RUN = one free box-in escape per run

## Arrest decision point: GHOST RUN (locked contract, design 03) is the one
## perk main.gd special-cases — the first completed box-in folds open instead
## of ending the run. Second box-in (or no ghost owned) goes straight to _bust.
func _arrest() -> void:
	if meta != null and meta.owns("ghost_run") and not _ghost_spent:
		_ghost_spent = true
		box_timer = 0.0
		_boxin_armed = false
		print("[ghost] GHOST RUN spent — the box folded open")
		return
	_bust()

## Wreck fate (Slice 4): condition 0 stalls the engine. The car COASTS a
## wreck_hold-second death-slide on the existing drivable-wreck params (the
## wheels are settled, low wreck-grip is already live), then shares the run-end
## tail with the bust path — same payout, save and card. No new art,
## setpiece or arrest audio: the smoke hook already exists, the card/overlay
## are reused, and caught=true gates the HUD off exactly like the bust path.
func _wreck() -> void:
	_wrecked = true
	# ANY run-over sets caught (the run-over contract). This stops fresh drive
	# input and hides the live HUD, mirroring the bust path.
	caught = true
	if commentary != null:
		commentary.post("wrecked", {"seconds": int(survived)}, true)  # host call: WRECKED flavor
	busted_t = 0.0
	box_timer = 0.0
	# it COASTS — never freeze the body; park Flos' force machinery so the
	# slide dies on momentum + damping rather than lingering thrust.
	car.set_physics_process(false)
	car.linear_damp = 1.5
	car.angular_damp = 3.0
	if police:
		police.freeze_all()
	if traffic:
		traffic.freeze_all()
	if _eng_player != null:
		_eng_player.volume_db = -40.0   # engine stalled, car is a dead weight
	# hold the death-slide for wreck_hold seconds, then share the tail.
	await get_tree().create_timer(float(tuning.wreck_hold)).timeout
	_end_run("WRECKED")
	if OS.has_environment("COPSLOP_DEBUG"):
		print("WRECKED at t=%.1fs" % survived)

func _bust() -> void:
	print("[bust] fired survived=", survived)
	caught = true
	stats["bust_mph"] = car.linear_velocity.length() * 2.23694
	stats["cops"] = get_tree().get_nodes_in_group("cops").size()
	if commentary != null:
		commentary.post("bust", {"seconds": int(survived)}, true)
	busted_t = 0.0
	box_timer = 0.0
	car.freeze = true
	if police:
		police.freeze_all()
	if traffic:
		traffic.freeze_all()
	_play_siren()
	if _eng_player != null:
		_eng_player.volume_db = -40.0  # car is impounded; engine off
	if _siren_pl != null:
		_siren_pl.stop()  # chase wail gives way to the bust wail
	_end_run("BUSTED")  # payout + stats + save, then the card
	_rip_out_setpiece()
	if OS.has_environment("COPSLOP_DEBUG"):
		print("BUSTED at t=%.1fs" % survived)

# ---------- step 7: rip-out setpiece + broadcast ----------

const BustSetpieceScript := preload("res://scripts/bust_setpiece.gd")

# Run statistics
var stats := {"seconds": 0.0, "top_mph": 0.0, "bust_mph": 0.0, "condition": 100.0,
	"spike_hits": 0, "crashes": 0, "cops": 0}
var _bust_fade: ColorRect
var _bust_frames := 0

func _rip_out_setpiece() -> void:
	# pawns come out of the two nearest boxed-in cop cars (decision 8)
	var near: Array = []
	near.append_array(get_tree().get_nodes_in_group("cops"))
	near.sort_custom(func(a, b): return car.global_position.distance_squared_to(a.global_position) < car.global_position.distance_squared_to(b.global_position))
	var setpiece: Node3D = BustSetpieceScript.new()
	add_child(setpiece)
	setpiece.setup(car, near.slice(0, 2), self)

func _bust_overlay() -> void:
	var layer := get_node("BustLayer") as CanvasLayer
	_bust_fade = ColorRect.new()
	_bust_fade.color = Color(0, 0, 0, 0)
	_bust_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_bust_fade)
	_bust_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.move_child(_bust_fade, 0)  # fade UNDER the title card

func _busted_update(dt: float) -> void:
	if busted_t == 0.0:
		print("[bust] setpiece starting; group_cops=", get_tree().get_nodes_in_group("cops").size())
	# world frozen; cam dollies in + slow orbit, scene fades behind the card
	busted_t += dt
	var arm := chase_cam.get_parent() as SpringArm3D
	if arm != null:
		var k := clampf(busted_t / 2.5, 0.0, 1.0)
		arm.spring_length = lerpf(7.5, 5.5, k)
		arm.rotation.x = lerpf(arm.rotation.x, -0.35, 1.0 - exp(-2.0 * dt))
		# one arc onto the driver side to frame the rip-out tableau, then hold
		# (an endless orbit lands the camera at random angles vs the staging)
		if busted_t < 3.2:
			var want := car.global_rotation.y
			arm.rotation.y += wrapf(want - arm.rotation.y, -PI, PI) * (1.0 - exp(-1.6 * dt))
	if _bust_fade != null:
		_bust_fade.color.a = 0.38 * clampf(busted_t / 2.5, 0.0, 1.0)
	# shot hook for POST-bust frames (the setpiece): pre-bust _shot_frames
	# froze at bust, so count a second clock here — fixes the "planned shot
	# frame never fires after a bust" hang from the old gotcha.
	_bust_frames += 1
	if _shot:
		var bf := 210
		if OS.has_environment("COPSLOP_SHOT_BUST_FRAME"):
			bf = int(OS.get_environment("COPSLOP_SHOT_BUST_FRAME"))
		if _bust_frames == bf:
			var img := get_viewport().get_texture().get_image()
			img.save_png("/tmp/cop_slop_shot.png")
			get_tree().quit()

func _exit_tree() -> void:
	if OS.has_environment("COPSLOP_DEBUG"):
		print("[dbg] main exiting at survived=%.1f phys=%d proc=%d caught=%s" % [survived, Engine.get_physics_frames(), Engine.get_process_frames(), caught])

# ---------- run-over tail (Slice 2) ----------

var _last_payout := 0

## Every run-over ends here: bank the bail fund, tick the run stats, persist,
## then show the end card. Slice 4 routes _wreck() through here too.
func _end_run(verdict: String) -> void:
	caught = true
	stats["verdict"] = verdict
	var payout := int(survived * float(tuning.payout_per_sec))
	# beer can bonus: greed pays — brews collected are worth can_payout each
	var can_bonus := cans * int(tuning.can_payout)
	payout += can_bonus
	# trick points: air + spins score like Tony Hawk, banked at run end
	payout += trick_score
	_last_payout = payout
	meta.add_money(payout)
	meta.runs += 1
	meta.best_survival = maxf(meta.best_survival, survived)
	meta.save_now()
	# top_mph is the perk diagnostic readout: the same AUTO drive line with a
	# different save should measure a different car. Slice 4 prints for WRECKED
	# too (the wreck probe runs without COPSLOP_DEBUG), so this is unconditional.
	print("[run] verdict=%s payout=%d (+%d brews +%d tricks) wallet=%d runs=%d best_survival=%.1f top_mph=%.1f" % [verdict, payout, can_bonus, trick_score, meta.wallet, meta.runs, meta.best_survival, float(stats["top_mph"])])
	_show_busted_card(verdict)
	_last_input_msec = Time.get_ticks_msec()
	run_over_card = true  # slice 6: R is dead until the card is up

var run_over_card := false  # slice 6: R restarts ONLY once the end card is up

## The title does not respond to analog drift. A cabinet press on the idle
## demo starts a new game directly, not the previous player's result card.
func _cabinet_activity() -> void:
	_last_input_msec = Time.get_ticks_msec()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventJoypadButton or Cabinet.active(event):
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	if Cabinet.active(event): _last_input_msec = Time.get_ticks_msec()
	if _attract_on:
		if event is InputEventAction: return  # demo autopilot
		get_viewport().set_input_as_handled()
		var start: bool = event is InputEventJoypadButton or (event is InputEventKey and event.keycode != KEY_SPACE)
		if not _attract_boot and start and Cabinet.confirm(event):
			_stop_demo_input()
			_session_live = true
			_run_again()
			return
		if Cabinet.confirm(event) or (Cabinet.active(event) and (event is InputEventKey or event is InputEventMouseButton)):
			_end_attract()
		return
	if not run_over_card or get_node_or_null("ShopLayer") != null: return
	if event is InputEventMouse or event.is_action_pressed("restart"): return
	get_viewport().set_input_as_handled()
	var move := _card_nav.read_move(event)
	var index := _card_buttons.find(get_viewport().gui_get_focus_owner())
	if move != Vector2i.ZERO:
		_card_buttons[posmod(maxi(index,0)+move.x+move.y, _card_buttons.size())].grab_focus()
	elif Cabinet.confirm(event):
		_card_buttons[maxi(index,0)].pressed.emit()

## Capstone-UNLOCK easter egg: first boot after a capstone perk is newly
## owned plays one intro clip (same machinery, same skip rules as before),
## and EVERY currently owned capstone flag is marked seen right away, so a
## reload or a re-buy can never re-trigger the same egg.
func _play_capstone_egg() -> void:
	if _shot or OS.has_environment("COPSLOP_AUTO") \
			or OS.has_environment("COPSLOP_QUIET"):
		return
	var fresh := false
	for pid in meta.perks:
		if not bool(meta.perks[pid]):
			continue
		var flag := String(PerkTreeScript.BY_ID.get(String(pid), {}).get("capstone", ""))
		if flag != "" and not meta.caps_seen.has(flag):
			fresh = true
			break
	if not fresh:
		return
	for pid in meta.perks:
		if not bool(meta.perks[pid]):
			continue
		var flag2 := String(PerkTreeScript.BY_ID.get(String(pid), {}).get("capstone", ""))
		if flag2 != "" and not meta.caps_seen.has(flag2):
			meta.caps_seen.append(flag2)
	meta.save_now()  # mark seen BEFORE the clip: an exit mid-clip stays seen
	if _debug_on:
		print("[egg] capstone unlock -> intro easter egg")
	_play_intro_video()


## Attract demo tick, run from the caught branch: arm after the idle
## threshold, then keep the demo driving with the SAME autopilot that
## COPSLOP_AUTO uses. Never arms mid-run, never under COPSLOP_AUTO.
func _attract_tick(dt: float) -> void:
	if not _attract_on:
		if _attract_s <= 0.0 or OS.has_environment("COPSLOP_AUTO") \
				or not run_over_card:
			return
		if Time.get_ticks_msec() - _last_input_msec >= int(_attract_s * 1000.0):
			_begin_attract()
		return
	# _drive() is behind the caught gate, so the demo must drive the engine
	# itself: full throttle on the same _engine_tick curve the player uses.
	_auto_act("throttle", true)
	var fwd := car.global_transform.basis.x
	_engine_tick(car.linear_velocity.dot(fwd), 1.0)
	_auto_drive(dt)


func _begin_attract(boot := false) -> void:
	if boot:
		# the boot title: nothing is built yet, so there is nothing to
		# clear, reseat or autopilot — the card IS the screen
		_attract = AttractScript.new()
		_attract.name = "Attract"
		add_child(_attract)
		_attract_on = true
		return
	var shop := get_node_or_null("ShopLayer")
	if shop != null: shop.queue_free()
	var card := get_node_or_null("BustLayer") as CanvasLayer
	if card != null: card.visible = false
	if commentary != null:
		commentary.queue_free()
		commentary = null
	# the arrest setpiece is mid-animation holding cop refs: park it BEFORE
	# the streets are cleared or its _physics_process trips over freed pawns
	for c in get_children():
		if c is BustSetpieceScript:
			c.set_process(false)
			c.set_physics_process(false)
	# empty streets for the demo: the chase is over, the roads stay open
	for n in get_tree().get_nodes_in_group("cops"):
		(n as Node).queue_free()
	for n in get_tree().get_nodes_in_group("carpool"):
		(n as Node).queue_free()
	if police != null:
		police.set_process(false)
		police.set_physics_process(false)
	if traffic != null:
		traffic.set_process(false)
		traffic.set_physics_process(false)
	if boot:
		# booting ON the title: state is already fresh and the spawned car
		# is the player's own loadout — nothing to reset or respawn
		pass
	else:
		# full game-state reset: the demo is a fresh session, not the run
		# that just died — wallet, power-ups and the run's trick score are
		# gone (caps_seen + best_survival are records and stay)
		# live nodes (police/traffic/HUD) hold the current tuning: keep it for
		# the demo; the next run reloads the scene with a fresh one
		_reset_session(false)
		_session_live = false  # leaving the demo goes through the title again
		# respawn a STOCK demo car: the bust car carries the player's
		# capstone stance (giant monster wheels etc), which a fresh run
		# would never show
		if car != null and is_instance_valid(car):
			car.queue_free()
		_spawn_car()
		_tricks.setup(car, _ride + 0.8)  # takeoff probe lives on the body
	# car back pristine: reseat on a road node (zeroes motion), full condition
	_reseat_car()
	condition = 100.0
	# the bust/wreck parked Flos' force machinery, froze the body and added
	# death-slide damping — undo all of it so the demo actually drives
	car.set_physics_process(true)
	car.freeze = false  # the bust freezes the world; the demo unfreezes it
	car.linear_damp = 0.01
	car.angular_damp = 0.01
	_auto_path.clear()
	_attract = AttractScript.new()
	_attract.name = "Attract"
	add_child(_attract)
	_attract_on = true
	if _debug_on:
		print("[attract] engaged after idle card")


func _stop_demo_input() -> void:
	for action in ["throttle", "brake", "steer_left", "steer_right"]:
		_auto_act(action, false)

func _end_attract() -> void:
	_attract_on = false
	if not _attract_boot and has_node("BustLayer"):
		get_node("BustLayer").visible = true
		_card_buttons[1].grab_focus()
	if _attract_boot:
		# the title was the boot screen: the first keypress BUILDS and
		# STARTS the run (city, car, police, HUD, audio all appear now)
		_attract_boot = false
		_session_live = true  # RUN AGAIN reloads now skip the title
		_build_run()
		survived = 0.0
		if _egg_pending:
			_egg_pending = false
			_play_capstone_egg()
	_stop_demo_input()
	if _attract != null and is_instance_valid(_attract):
		_attract.queue_free()
	_attract = null
	_last_input_msec = Time.get_ticks_msec()
	if _debug_on:
		print("[attract] exited on input")


func _unhandled_input(event: InputEvent) -> void:
	if caught and event.is_action_pressed("restart"):
		if run_over_card:
			get_tree().reload_current_scene()  # R on the BUSTED/WRECKED card
		# during the wreck death-slide (caught, no card yet) R waits: no reload
	elif not caught and event.is_action_pressed("restart"):
		_reseat_car()  # mid-run R = drop back onto the nearest road node

func _show_busted_card(verdict: String = "BUSTED") -> void:
	var layer := get_node_or_null("BustLayer") as CanvasLayer
	if layer == null:
		layer = CanvasLayer.new()
		layer.name = "BustLayer"
		add_child(layer)
	# Slice 4: WRECKED gets a distinct title + dull-orange instead of red.
	var big_title := "BUSTED"
	var big_color := UiSkin.RED
	if verdict == "WRECKED":
		big_title = "WRECKED"
		big_color = UiSkin.ORANGE
	# The card lives in two bands, top (verdict + payout) and bottom
	# (buttons, stats), each on a scrim; the middle stays clear for the setpiece.
	layer.add_child(UiSkin.scrim(true, 330.0))
	layer.add_child(UiSkin.scrim(false, 340.0, 0.88))
	var big := Label.new()
	big.text = big_title
	big.set_anchors_preset(Control.PRESET_TOP_WIDE)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	big.offset_top = 28.0
	big.offset_bottom = 200.0
	UiSkin.heading(big, 150, big_color, true)
	layer.add_child(big)
	hud.text = ""  # strip the live HUD off the end card
	var osd := get_node_or_null("HudLayer/Osd") as Control
	if osd != null:
		osd.visible = false
	var m := int(survived) / 60
	var s := int(survived) % 60
	var bm := int(meta.best_survival) / 60
	var bs := int(meta.best_survival) % 60
	var sub := Label.new()
	sub.text = "survived %d:%02d    best %d:%02d    STICK: select    BUTTON: confirm" % [m, s, bm, bs]
	sub.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	sub.offset_top = -66.0
	sub.offset_bottom = -30.0
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiSkin.over_scene(sub, 20, UiSkin.MUTED)
	layer.add_child(sub)
	# Slice 1: the run-end card earns a payout line and stops being a dead end
	# — [OPEN POWER-UPS] spends it, [RUN AGAIN] is the old press-R behaviour.
	var pay := Label.new()
	pay.text = "bail fund    +$%d" % _last_payout
	pay.set_anchors_preset(Control.PRESET_TOP_WIDE)
	pay.offset_top = 196.0
	pay.offset_bottom = 244.0
	pay.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiSkin.over_scene(pay, 30, UiSkin.AMBER, 700)
	layer.add_child(pay)
	var btns := CenterContainer.new()
	btns.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	btns.offset_top = -150.0
	btns.offset_bottom = -90.0
	layer.add_child(btns)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 28)
	btns.add_child(row)
	var tree_btn := _card_button("OPEN POWER-UPS", _open_shop)
	UiSkin.primary(tree_btn)
	row.add_child(tree_btn)
	# slice-3 proof hook: COPSLOP_SHOT_SHOP auto-opens the tree and lets
	# shop_ui save the frame to /tmp/cop_slop_shop.png (bounded, dev-only).
	if OS.has_environment("COPSLOP_SHOT_SHOP"):
		get_tree().create_timer(1.5).timeout.connect(_open_shop)
	var again := _card_button("RUN AGAIN", _run_again)
	row.add_child(again)
	_card_buttons = [tree_btn, again]
	tree_btn.grab_focus()
	_bust_overlay()

## Card buttons share one skin; the probe (and a mouse) just need `pressed`.
func _card_button(txt: String, fn: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = Vector2(350.0, 68.0)
	b.add_theme_stylebox_override("focus", UiSkin.cabinet_focus())
	b.add_theme_font_size_override("font_size", 24)
	b.pressed.connect(fn)
	return b

func _run_again() -> void:
	# deferred: we are inside a Button press on BustLayer, which dies in the reload
	get_tree().call_deferred("reload_current_scene")

## [OPEN POWER-UPS] -> the perk shop overlay, built once per bust.
func _open_shop() -> void:
	if get_node_or_null("ShopLayer") != null:
		return
	# slice-3 polish: the end card is done talking — hide it so nothing bleeds
	# through the shop's dim layer (city stays as the backdrop, not the card).
	var bust_layer := get_node_or_null("BustLayer") as CanvasLayer
	if bust_layer != null:
		bust_layer.visible = false
	if hud != null:
		hud.visible = false  # commentary subs too — the shop owns the screen
	if subs_label != null:
		subs_label.visible = false
	var shop = ShopUIScript.new()
	shop.layer = 50
	shop.name = "ShopLayer"
	add_child(shop)
	shop.connect("closed", _run_again)
	shop.activity.connect(_cabinet_activity)
	shop.call("open", meta)

# ---------- playtest fixes 2026-11-27: crash recovery + live audio ----------

var _reseat_t := 0.0

## Upside-down or sunk cars are unrecoverable in arcade land: after 1.5 s
#  of that state, drop the car back upright on the nearest graph node.
func _check_recovery(dt: float) -> void:
	var flipped := car.global_transform.basis.y.y < -0.2
	var sunk := car.global_position.y < 0.4
	if flipped or sunk:
		_reseat_t += dt
		if _reseat_t > 1.5:
			_reseat_car()
	else:
		_reseat_t = 0.0

func _reseat_car() -> void:
	_reseat_t = 0.0
	var pos := car.global_position
	var yaw := car.global_rotation.y
	if police != null:
		var g: RefCounted = police.graph
		var nk: String = g.nearest(pos, pos.y)
		if nk != "":
			var np: Vector3 = g.pos(nk)
			var best_d := 1e18
			for key in g.nodes:
				if key == nk:
					continue
				var d: float = g.pos(key).distance_to(np)
				if d > 8.0 and d < best_d:
					best_d = d
					var dirv: Vector3 = g.pos(key) - np
					dirv.y = 0.0
					if dirv.length_squared() > 0.01:
						yaw = atan2(-dirv.z, dirv.x)  # +basis.x faces dirv
			car.global_position = np + Vector3.UP * 1.2
	car.global_rotation = Vector3(0.0, yaw, 0.0)
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	condition = maxf(0.0, condition - 4.0)  # arcade reseat penalty

var _eng_pb: AudioStreamGeneratorPlayback = null
var _eng_player: AudioStreamPlayer = null
var _eng_phase := 0.0

func _setup_engine_audio() -> void:
	var s := AudioStreamGenerator.new()
	s.mix_rate = 22050.0
	s.buffer_length = 0.15
	var pl := AudioStreamPlayer.new()
	pl.stream = s
	pl.volume_db = -9.0
	add_child(pl)
	pl.play()
	_eng_player = pl
	_eng_pb = pl.get_stream_playback() as AudioStreamGeneratorPlayback

## Motor-y hum: fundamental tracks speed (RPM proxy) + 2nd/3rd harmonics.
func _engine_tick(speed_fwd: float, throttle: float) -> void:
	if _eng_pb == null:
		return
	var freq := 46.0 + absf(speed_fwd) * 3.4 + (16.0 if throttle > 0.05 else 0.0)
	var avail := _eng_pb.get_frames_available()
	if avail <= 0:
		return
	var cap := mini(avail, 1600)
	for i in cap:
		_eng_phase = fmod(_eng_phase + freq / 22050.0, 1.0)
		var v := sin(_eng_phase * TAU) * 0.5 + sin(_eng_phase * 2.0 * TAU) * 0.22 + sin(_eng_phase * 3.0 * TAU) * 0.09
		var s := clampf(v, -1.0, 1.0)
		_eng_pb.push_frame(Vector2(s, s))

var _siren_pl: AudioStreamPlayer = null

func _synth_siren_wav(dur: float) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * dur)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in n:
		var t := float(i) / rate
		var f := lerpf(480.0, 1100.0, absf(sin(t * PI * 1.1)))
		var s := sin(TAU * f * t) * 0.5 + sin(TAU * f * 1.5 * t) * 0.2
		bytes.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = bytes
	return stream

## Chase wail: always looping, volume rides nearest-cop distance so the
## siren swells as the net closes in.
## Real chase siren (CC0, assets/audio/siren_wail.ogg — see CREDITS.md),
## seamless 37.8 s loop; the synth wail stays as the fallback when the file
## is absent. Distance ducking in _chase_siren_update works with either.
func _setup_chase_siren() -> void:
	var stream: AudioStream = null
	if ResourceLoader.exists("res://assets/audio/siren_wail.ogg"):
		stream = load("res://assets/audio/siren_wail.ogg")
		if stream is AudioStreamOggVorbis:
			(stream as AudioStreamOggVorbis).loop = true
	if stream == null:
		stream = _synth_siren_wav(2.0)
		(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
		(stream as AudioStreamWAV).loop_begin = 0
		(stream as AudioStreamWAV).loop_end = (stream as AudioStreamWAV).data.size() / 2
	_siren_pl = AudioStreamPlayer.new()
	_siren_pl.stream = stream
	_siren_pl.volume_db = -60.0
	add_child(_siren_pl)
	_siren_pl.play()

func _chase_siren_update() -> void:
	if _siren_pl == null:
		return
	var dmin := 1e18
	for c in get_tree().get_nodes_in_group("cops"):
		var cb := c as Node3D
		if cb == null:
			continue
		dmin = minf(dmin, cb.global_position.distance_to(car.global_position))
	if dmin > 90.0:
		_siren_pl.volume_db = -60.0
	else:
		_siren_pl.volume_db = lerpf(-2.0, -24.0, clampf((dmin - 12.0) / 78.0, 0.0, 1.0))

## Bust wail (arrest sting): the real CC0 siren as a ~7 s one-shot when the
## asset is present, synth placeholder otherwise. COPSLOP_QUIET suppresses.
func _play_siren() -> void:
	if OS.has_environment("COPSLOP_QUIET"):
		return
	var siren_pl := AudioStreamPlayer.new()
	if ResourceLoader.exists("res://assets/audio/siren_wail.ogg"):
		siren_pl.stream = load("res://assets/audio/siren_wail.ogg")
		siren_pl.volume_db = -6.0
		add_child(siren_pl)
		siren_pl.play()
		get_tree().create_timer(7.0).timeout.connect(func():
			siren_pl.stop()
			siren_pl.queue_free())
		return
	var rate := 22050
	var dur := 4.0
	var n := int(rate * dur)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in n:
		var t := float(i) / rate
		var f := lerpf(480.0, 1100.0, absf(sin(t * PI * 1.1)))
		var s := sin(TAU * f * t) * 0.5 + sin(TAU * f * 1.5 * t) * 0.2
		var env := minf(1.0, t * 4.0) * minf(1.0, (dur - t) * 2.0)
		bytes.encode_s16(i * 2, int(clampf(s * env, -1.0, 1.0) * 32000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = bytes
	var pl := AudioStreamPlayer.new()
	pl.stream = stream
	add_child(pl)
	pl.play()
