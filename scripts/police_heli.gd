extends Node3D
## Police helicopter — an element of the stage ladder (aviation escalation).
## It is a VISUAL pursuit element only: no collision shapes, no physics group,
## no damage, never a weapon (escalation stays count-based).
##
## Behaviour (see tests/rogue_heli_test.gd):
##   - spawns when the director's stage index reaches tuning.heli_stage
##   - tagged meta model_id = "police_helicopter", main rotor spinning
##   - cruises behind/above the car, then PERIODICALLY swoops close (< 12 m)
##     and pulls back out past the stand-off (> 20 m)
##   - never dives below tuning.heli_min_altitude (cleans the skyline, no
##     building hits; it flies over everything, no obstacle logic)
##   - on run-over (bust OR wreck => director.freeze_all sets _run_over) it
##     stops pursuing and climbs away, never re-closing on the car.
##
## Spawn hygiene: O(1) — spawned once, never respawned while alive. Default
## process mode (inherit) so get_tree().paused pauses it; only the fast rotor
## spin lives in _process for a true frame-rate RPM, everything else in
## _physics_process.

const ModelLibScript := preload("res://scripts/model_lib.gd")

var tuning: Resource          # scripts/tuning.gd instance (set by director)
var _run_over := false        # set on bust/wreck: stop pursuing
var _player: Node3D
var _rotor: Node3D = null     # rotor_main node (contains 'rotor')

## Phase machine: cruise -> dive -> hold -> pullout -> cruise ...
var _phase := "cruise"        # cruise | dive | hold | pullout
var _phase_t := 0.0
var _swoop_timer := 0.0
var _last_close := Vector3.ZERO

## Main-rotor visual spin: ~20 rad/s about its Y axle (manifest axis = y).
const OMEGA := 20.0
## Swoop cadence durations (s): dive in, brief close hold, arc back out.
const DIVE_T := 2.2
const HOLD_T := 0.8
const PULLOUT_T := 3.0
## Vertical climb rate once the run is over (m/s).
const CLIMB_SPEED := 14.0


## Called by the director AFTER add_child (so attach() can parent the model).
func prepare(car: Node3D) -> void:
	set_meta("model_id", "police_helicopter")
	_player = car
	var inst := ModelLibScript.attach(self, "police_helicopter")
	if inst != null:
		# The art rotor (rotor_main) is a MeshInstance3D; the test walks for a
		# Node3D named with 'rotor', so wrap it under a spin pivot Node3D that
		# holds the mesh — spinning the pivot spins the visual.
		var rmesh := _find_rotor_mesh(inst)
		if rmesh != null:
			var pivot := Node3D.new()
			pivot.name = "rotor"
			pivot.global_transform = rmesh.global_transform
			rmesh.reparent(pivot)
			add_child(pivot)
			_rotor = pivot
	if car != null:
		global_position = car.global_position + Vector3.UP * float(tuning.heli_altitude)
	_swoop_timer = float(tuning.heli_swoop_grace)


## Run-over hook (director.freeze_all): stop pursuing, climb straight up.
func set_run_over(v: bool) -> void:
	_run_over = v


## First MeshInstance3D descendant named with 'rotor' (the art rotor_main).
func _find_rotor_mesh(n: Node) -> Node:
	for c in n.get_children():
		if "rotor" in String(c.name).to_lower() and c is MeshInstance3D:
			return c
		var hit := _find_rotor_mesh(c)
		if hit != null:
			return hit
	return null

## Find the first Node3D descendant whose name contains 'rotor' (the pivot).
func _find_rotor(n: Node) -> Node3D:
	for c in n.get_children():
		if "rotor" in String(c.name).to_lower():
			return c as Node3D
		var hit := _find_rotor(c)
		if hit != null:
			return hit
	return null


func _process(dt: float) -> void:
	## Fast rotor spin only — keeps standard pausable behaviour (inherit mode).
	if _rotor != null:
		_rotor.rotation.y += OMEGA * dt


func _physics_process(dt: float) -> void:
	if _player == null or tuning == null:
		return
	_swoop_update(dt)
	var target: Vector3
	if _run_over:
		## Stop pursuing: hold horizontal footprint, climb away. Horizontal
		## distance to the car can only grow or hold — it never re-closes.
		target = Vector3(global_position.x, global_position.y + CLIMB_SPEED * dt, global_position.z)
	else:
		target = _compute_target()
	## Exponential tracking: a steering rate that reads as a pursuit (lag is good).
	var k := 1.0 - exp(-float(tuning.heli_steering) * dt)
	var p := global_position
	p.x += (target.x - p.x) * k
	p.z += (target.z - p.z) * k
	p.y += (target.y - p.y) * k
	global_position = p


## Cruise: hover at altitude, trailing behind the car by the stand-off lag.
func _cruise_target() -> Vector3:
	var fwd := -_player.global_basis.z
	var norm := Vector3(-fwd.x, 0.0, -fwd.z).normalized()
	if norm.length_squared() < 0.01:
		norm = Vector3(0.0, 0.0, -1.0)
	var tp := _player.global_position
	tp.x += norm.x * float(tuning.heli_follow_lag)
	tp.z += norm.z * float(tuning.heli_follow_lag)
	tp.y = _player.global_position.y + float(tuning.heli_altitude)
	return tp


func _compute_target() -> Vector3:
	match _phase:
		"dive":
			return Vector3(_player.global_position.x,
				_player.global_position.y + float(tuning.heli_swoop_altitude),
				_player.global_position.z)
		"hold":
			return _last_close
		"pullout":
			var fwd := -_player.global_basis.z
			var norm := Vector3(-fwd.x, 0.0, -fwd.z).normalized()
			if norm.length_squared() < 0.01:
				norm = Vector3(0.0, 0.0, -1.0)
			var tp := _player.global_position
			tp.x += norm.x * float(tuning.heli_pullout_dist)
			tp.z += norm.z * float(tuning.heli_pullout_dist)
			tp.y = _player.global_position.y + float(tuning.heli_altitude)
			return tp
		_:
			return _cruise_target()


## Advance the swoop cadence. Nominal period 10-14 s between successive passes.
func _swoop_update(dt: float) -> void:
	if _run_over:
		return
	_phase_t += dt
	match _phase:
		"cruise":
			if _swoop_timer <= 0.0:
				_phase = "dive"
				_phase_t = 0.0
			else:
				_swoop_timer -= dt
		"dive":
			if _phase_t >= DIVE_T:
				_phase = "hold"
				_phase_t = 0.0
				_last_close = Vector3(_player.global_position.x,
					_player.global_position.y + float(tuning.heli_swoop_altitude),
					_player.global_position.z)
		"hold":
			if _phase_t >= HOLD_T:
				_phase = "pullout"
				_phase_t = 0.0
		"pullout":
			if _phase_t >= PULLOUT_T:
				_phase = "cruise"
				_swoop_timer = float(tuning.heli_swoop_period)
