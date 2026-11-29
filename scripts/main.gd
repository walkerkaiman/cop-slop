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
const GameSettingsScript := preload("res://scripts/game_settings.gd")
const PerkTreeScript := preload("res://scripts/perk_tree.gd")
const ModelLibScript := preload("res://scripts/model_lib.gd")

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

func _ready() -> void:
	_shot = "--shot" in OS.get_cmdline_user_args()
	_debug_on = OS.has_environment("COPSLOP_DEBUG")
	tuning = TuningScript.new()
	_engine0 = float(tuning.engine_force)  # pre-perk baseline (see _drive)
	meta = MetaScript.new()
	meta.load_save()
	# Probe/test seam: COPSLOP_CAPSTONE force-owns capstone perks at boot so a
	# probe can watch a capstone behavior without touching user://save.
	_force_capstones()
	# Slice 3: owned perks mutate THIS tuning instance before the car exists, so
	# every downstream consumer (wheels, damage, spikes) sees the bought car.
	PerkTreeScript.apply(tuning, meta.perks)
	ArtScript.build_environment(self, tuning)
	var loader := CityLoaderScript.new()
	loader.city_dir = city_dir
	loader.tuning = tuning
	add_child(loader)
	_spawn_car()
	ArtScript.attach_post(chase_cam, tuning)
	_spawn_police()
	_spawn_pickups()
	_build_hud()
	# ESC/P pause menu: boots with persisted settings applied (master volume).
	GameSettingsScript.apply_master(float(GameSettingsScript.load_all().get("master", 1.0)))
	# intro video (owner-curated clips): plays BEFORE gameplay and music —
	# random clip, any key skips. Boot and every post-shop reload land here.
	# Clips are pre-converted with bake/convert_intro.sh (no runtime ffmpeg).
	if not _shot and not OS.has_environment("COPSLOP_AUTO") \
			and not OS.has_environment("COPSLOP_QUIET"):
		_play_intro_video()
	var pause_menu: CanvasLayer = PauseMenuScript.new()
	pause_menu.name = "PauseLayer"
	add_child(pause_menu)
	pause_menu.meta = meta
	if not OS.has_environment("COPSLOP_QUIET"):
		_setup_engine_audio()
		_setup_chase_siren()

## COPSLOP_CAPSTONE="flight88,tornado" (or "all") -> own those capstones' perks
## for this process only (nothing is written to the save). Flag names are the
## `capstone` field on the tier-3 entries of perk_tree.CATEGORIES.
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

func _spawn_car() -> void:
	# MONSTER TRUCK capstone: ONE stance switch drives the whole build — giant
	# wheels, longer spring travel, a taller chassis box hung at the SAME height
	# over the road, a lifted shell, and a matching spawn drop. Everything here
	# collapses to the stock numbers when the perk is not owned.
	var monster := _owns_capstone("monster_truck")
	var wr := 0.9 if monster else 0.35    # physics + visual wheel radius
	var rest := 0.55 if monster else 0.2  # SuspensionFlos rest length
	# 0.35 mount drop + the spring sagging ~0.09 under 1500 kg + the radius
	var wheel_c := 0.35 + rest - 0.09
	_ride = wheel_c + wr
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
		body.position = Vector3(0.0, -0.775 - (wheel_c - 0.46), 0.0)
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
		{"pos": Vector3( 1.266, -0.35, -0.681), "steer": true,  "drive": false, "mirror": true},
		{"pos": Vector3( 1.266, -0.35,  0.681), "steer": true,  "drive": false, "mirror": false},
		{"pos": Vector3(-1.199, -0.35, -0.681), "steer": false, "drive": true,  "mirror": true},
		{"pos": Vector3(-1.199, -0.35,  0.681), "steer": false, "drive": true,  "mirror": false},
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
	trans.redline_speeds = speeds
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
	# stock stance: 1.2 - 0.81 = a 0.3 m drop onto the road; the monster stance
	# starts at the same height above the tarmac, so it does not sink in
	car.global_position = _spawn_pos() + Vector3.UP * (1.2 + (_ride - 0.81))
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
		_drunk.set_level(clampf(float(OS.get_environment("COPSLOP_DRUNK_LEVEL")), 0.0, 1.0))
	# trick system: ramps + air/spin scoring (takeoff watch needs the wheels)
	_tricks = TrickSystemScript.new()
	_tricks.name = "Tricks"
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

func _on_can_collected(n: int) -> void:
	cans = n
	if _dbg_print:
		print("[brews] collected n=", n)
	police.boost_stage_clock(float(tuning.can_stage_boost))
	if _drunk != null:
		_drunk.set_level(float(cans) / float(tuning.brew_drunk_at))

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
	# commentary subtitle strip (decision 11); doubles as the audio-stand-in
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
	if caught:
		_busted_update(dt)
		return
	_prev_v = car.linear_velocity  # contact_report fires after the step
	if _landing_grace > 0.0:
		_landing_grace -= get_physics_process_delta_time()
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
		_bust()  # setpiece/roast probe hook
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
		if OS.has_environment("COPSLOP_CONE") and _shot_frames % 30 == 0:
			var fwd := car.global_basis.x
			var hits: Array = []
			for p in get_tree().get_nodes_in_group("palm"):
				var rel: Vector3 = (p as Node3D).global_position - car.global_position
				var along := rel.dot(fwd)
				if along > 15.0 and along < 80.0 and rel.cross(fwd).length() < 12.0:
					hits.append([int(along), int(rel.cross(fwd).length())])
			if not hits.is_empty():
				print("[cone] frame=%d palms=%s" % [_shot_frames, str(hits)])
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
			if _debug_on:
				var ps := get_tree().get_nodes_in_group("palm")
				var dmin := 1e9
				var np: Node = null
				for p in ps:
					var d := (p as Node3D).global_position.distance_to(car.global_position)
					if d < dmin:
						dmin = d
						np = p
				print("[dbg] palms=%d nearest=%.0f at=%s fwd=%s car=%s" % [ps.size(), dmin, str((np as Node3D).global_position), str(car.global_basis.x), str(car.global_position)])
			else:
				print("[shot] frame=%d car=%s" % [_shot_frames, str(car.global_position)])
			var img := get_viewport().get_texture().get_image()
			img.save_png(cap_path)
			if cap_last:
				get_tree().quit()

## Flos owns throttle/brake/steer: its PlayerAgent reads the InputMap actions
## directly, and the state machine turns brake taps into drifts/turnarounds
## and kicker-induced roll into committed barrel rolls. What stays here is
## the roguelike overlay (condition sag + engine perks) plus engine audio.
func _drive(_dt: float) -> void:
	# condition degradation (decision 10): one curve sags top speed + grip;
	# top speed is floor-clamped at ~50% so a wreck stays drivable
	var c01 := condition / 100.0
	var speed_factor := lerpf(float(tuning.top_speed_floor), 1.0, c01)
	# perk boost was authored as a ratio on engine_force; carry that ratio
	# (times condition sag) onto the Flos torque curve
	car.engine.power_scale = (float(tuning.engine_force) / _engine0) * speed_factor
	# grip tuning authored as slip ratios; map onto lateral traction the
	# same relative way
	car.lateral_traction = _traction0 * (lerpf(float(tuning.grip_wrecked),
		float(tuning.grip_full), c01) / float(tuning.grip_full))
	var fwd := car.global_transform.basis.x  # Flos frame: +X forward
	var speed_fwd := car.linear_velocity.dot(fwd)
	var throttle := Input.get_axis("brake", "throttle")
	_engine_tick(speed_fwd, throttle)

## Headless/debug autopilot: follows the road graph ahead of the car. Used by
## COPSLOP_AUTO runs and visual shots so probes see REAL chase driving
## (spikes crossed, cops boxing in) instead of a wall-scraper.
var _auto_path: Array = []
var _auto_tick := 0.0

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
		txt += "    brews: %d" % cans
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
	var over := dv - float(tuning.impact_threshold)
	if over <= 0.0:
		return
	if commentary != null and dv >= 10.0 and body is Node3D and (body as Node3D).is_in_group("cops"):
		commentary.post("pit_attempt", {}, true)  # cop-initiated hard hit = PIT
	apply_damage(minf(over * float(tuning.impact_per_ms), float(tuning.impact_hit_cap)), "impact")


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
	p.position = Vector3(0.0, 0.5, 2.2)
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
	p.position = Vector3(0.0, 0.1, 2.0)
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
## tail with the bust path — same payout, save, card and roast. No new art,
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
	if roast == null:
		roast = RoastScript.new()
		roast.city = city_dir.trim_suffix("/").get_file()
		add_child(roast)
	roast.label = _bust_roast_label
	roast.run(stats)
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
	if roast == null:
		# start roast immediately; it lands over the card whenever it lands
		roast = RoastScript.new()
		roast.city = city_dir.trim_suffix("/").get_file()
		add_child(roast)
	roast.label = _bust_roast_label
	roast.run(stats)
	if OS.has_environment("COPSLOP_DEBUG"):
		print("BUSTED at t=%.1fs" % survived)

# ---------- step 7: rip-out setpiece + live roast ----------

const BustSetpieceScript := preload("res://scripts/bust_setpiece.gd")
const RoastScript := preload("res://scripts/roast.gd")

# run stats feeding the live roast (decision 11 exception)
var stats := {"seconds": 0.0, "top_mph": 0.0, "bust_mph": 0.0, "condition": 100.0,
	"spike_hits": 0, "crashes": 0, "cops": 0}
var roast: Node
var _bust_roast_label: Label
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
	_bust_roast_label = Label.new()
	_bust_roast_label.text = ""
	_bust_roast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bust_roast_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_bust_roast_label.offset_left = 140.0
	_bust_roast_label.offset_right = -140.0
	_bust_roast_label.offset_top = -262.0
	_bust_roast_label.offset_bottom = -166.0
	_bust_roast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bust_roast_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	UiSkin.over_scene(_bust_roast_label, 24, Color(0.97, 0.93, 0.78))
	layer.add_child(_bust_roast_label)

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
	stats["verdict"] = verdict  # Slice 4: handed to the live roast; tolerant of absence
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
	run_over_card = true  # slice 6: R is dead until the card is up

var run_over_card := false  # slice 6: R restarts ONLY once the end card is up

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
	# The card lives in two bands, top (verdict + payout) and bottom (roast,
	# buttons, stats), each on a scrim; the middle stays clear for the setpiece.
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
	sub.text = "survived %d:%02d    best %d:%02d    press R to run it back" % [m, s, bm, bs]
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
	row.add_child(_card_button("RUN AGAIN", _run_again))
	_bust_overlay()

## Card buttons share one skin; the probe (and a mouse) just need `pressed`.
func _card_button(txt: String, fn: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = Vector2(320.0, 60.0)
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
	shop.name = "ShopLayer"
	add_child(shop)
	shop.connect("closed", _run_again)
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
