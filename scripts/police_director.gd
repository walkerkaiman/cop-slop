extends Node3D
## Maintains cop counts and A* targets. Stage ladder (decision 9) is the ONLY
## difficulty driver: counts and spike events are keyed to elapsed time.

const RoadGraphScript := preload("res://scripts/road_graph.gd")
const CopScript := preload("res://scripts/cop_car.gd")
const SpikeScript := preload("res://scripts/spike_strip.gd")
const HeliScript := preload("res://scripts/police_heli.gd")
# Slice 5: cop-escalation scalar. Locked contract (tests/rogue_escalation_test)
# is ceil(base*(1+0.15*power_index)) clamped to [base, cap]; kept here as a
# class constant so the STATIC scale_counts() stays self-contained.
const POWER_COP_SCALE := 0.15

var tuning: Resource  # scripts/tuning.gd instance from main
var graph: RefCounted
var player: VehicleBody3D
## Slice 5: static cop-escalation count math (locked contract).
## ceil(base * (1 + POWER_COP_SCALE * power_index)), clamped to [base, cap].
static func scale_counts(base: int, power_index: float, cap: int) -> int:
	return clampi(ceili(base * (1.0 + POWER_COP_SCALE * power_index)), base, cap)

var sink: Node        # main: receives spike damage into the condition scalar
var cops: Array = []
var enabled := true
var _heli: Node3D = null   # police helicopter (aviation escalation, stage-gated)
var _target_tick := 0.0
var _dbg_t := 0.0
var _debug := false
var _elapsed := 0.0
var _stage_scale := 1.0   # COPSLOP_STAGE_TIME_SCALE: fast-forward the ladder for tests
var _stage_idx := -1
var _spike_tick := 0.0
var _spikes: Node3D
var _power_index := 0.0   # Slice 5: threaded in from main.gd (meta.power_index())


func setup(player_car: VehicleBody3D, city_dir: String, damage_sink: Node = null, power_index: float = 0.0) -> bool:
	player = player_car
	sink = damage_sink
	# Slice 5: the player's meta power scalar (sum of owned perk costs / 100).
	# Default 0.0 preserves slices 1-4 behaviour exactly (scale_counts(x,0,c)=x).
	_power_index = power_index
	_debug = OS.has_environment("COPSLOP_DEBUG")
	if OS.has_environment("COPSLOP_STAGE_TIME_SCALE"):
		_stage_scale = maxf(0.1, float(OS.get_environment("COPSLOP_STAGE_TIME_SCALE")))
	if OS.has_environment("COPSLOP_SPIKE_LEAD"):  # test hook: strip right in front
		tuning.spike_lead = maxf(5.0, float(OS.get_environment("COPSLOP_SPIKE_LEAD")))
	_spikes = Node3D.new()
	_spikes.name = "SpikeStrips"
	add_child(_spikes)
	graph = RoadGraphScript.new()
	if not graph.load_json(city_dir + "/road_graph.json"):
		push_error("police: missing road_graph.json in " + city_dir)
		return false
	return true


func freeze_all() -> void:
	enabled = false
	for c in cops:
		if is_instance_valid(c):
			c.freeze = true
	# bust/wreck ends the pursuit: tell the heli to stop chasing and climb off.
	if is_instance_valid(_heli):
		_heli.set_run_over(true)

## Spawn the police helicopter controller (O(1): never respawned while alive).
func _spawn_heli() -> void:
	var h := HeliScript.new()
	h.tuning = tuning
	add_child(h)
	h.prepare(player)   # meta tag + rotor lookup + initial hover above the car
	_heli = h


func _physics_process(dt: float) -> void:
	if not enabled or graph == null or player == null:
		return
	_elapsed += dt * _stage_scale
	# recycle dead/wedged cops
	var i := cops.size() - 1
	while i >= 0:
		var c = cops[i]
		if not is_instance_valid(c):
			cops.remove_at(i)
		elif c.dead:
			c.queue_free()
			cops.remove_at(i)
		i -= 1
	var stage := _stage_now()
	if stage["idx"] != _stage_idx:
		_stage_idx = int(stage["idx"])
		# stage transitions are commentary cue points (decision 9/11)
		print("[event] stage=%d t=%.0f pursuers=%d cutters=%d spikes=%s" % [
			_stage_idx, float(tuning.stages[_stage_idx]["t"]),
			int(stage["pursuers"]), int(stage["cutters"]), bool(stage["spikes"]),
		])
		if _stage_idx > 0 and sink != null and sink.get("commentary") != null:
			sink.commentary.post("stage_%d" % _stage_idx, {}, true)
		# aviation escalation: spawn the heli ONCE on the transition into its stage
		if int(stage["idx"]) >= int(tuning.heli_stage) and _heli == null:
			_spawn_heli()
	var tries := 0
	while _alive("pursuer") < int(stage["pursuers"]) and tries < 4:
		tries += 1
		_spawn("pursuer")
	tries = 0
	while _alive("cutter") < int(stage["cutters"]) and tries < 4:
		tries += 1
		_spawn("cutter")
	# spike strips: scripted phase event on the player's road (decision 6)
	if bool(stage["spikes"]):
		_spike_tick -= dt
		var pv := Vector2(player.linear_velocity.x, player.linear_velocity.z).length()
		if _spike_tick <= 0.0 and pv >= float(tuning.spike_min_speed):
			_spike_tick = float(tuning.spike_interval)
			_spawn_spike()
	_target_tick -= dt
	if _target_tick <= 0.0:
		_target_tick = 1.0
		_assign_targets()
	if _debug:
		_dbg_t -= dt
		if _dbg_t <= 0.0:
			_dbg_t = 5.0
			var msg := "cops:"
			for c in cops:
				if not is_instance_valid(c):
					continue
				var cc: RigidBody3D = c
				var d: float = cc.global_position.distance_to(player.global_position)
				msg += " [%s d=%.0f v=%.1f path=%d wp=%d stuck=%.0f y=%.1f]" % [
					cc.role, d, cc.linear_velocity.length(), cc.path.size(), cc.wp, cc._stuck, cc.global_position.y,
				]
			msg += " | spike_tick=%.1f pv=%.1f active=%d" % [
				_spike_tick, player.linear_velocity.length(), _spikes.get_child_count(),
			]
			print(msg)


func _alive(role: String) -> int:
	var n := 0
	for c in cops:
		if is_instance_valid(c) and not c.dead and c.role == role:
			n += 1
	return n


func _spawn(role: String) -> void:
	var k := _spawn_key()
	if k == "":
		return
	var c: RigidBody3D = CopScript.new()
	c.graph = graph
	c.role = role
	c.target_key = k
	c.path = [k]
	c.speed_cap = 78.0 if role == "pursuer" else 52.0
	c.park_slot = cops.size()  # spread the box: each cop takes its own bearing
	# measured AUTO peak ~72 m/s on straights; a net that cannot close is
	# not a net. Corner/traffic navigation is what keeps the chase honest,
	# not a top speed the player can simply drive away from.
	add_child(c)  # position must be set after entering the tree
	c.global_position = graph.pos(k) + Vector3.UP * 1.1
	c.rotation.y = randf() * TAU
	cops.append(c)


## Random graph node 200-500 m from the player ON THE PLAYER'S CONNECTED
## COMPONENT (the bake has 85 islands), biased toward ~320 m, same layer.
func _spawn_key() -> String:
	var best := ""
	var best_pen := 1e18
	var p := player.global_position
	var pk: String = graph.nearest(p, p.y)
	var comp := int(graph.comp_of.get(pk, -1))
	for i in 160:
		var k: String = graph.random_key_in(comp)
		var n: Vector3 = graph.pos(k)
		var dx: float = n.x - p.x
		var dz: float = n.z - p.z
		var d := sqrt(dx * dx + dz * dz)
		if d < 200.0 or d > 500.0:
			continue
		var pen := absf(d - 320.0)
		if absf(n.y - p.y) > 3.0:
			pen += 1e5
		if pen < best_pen:
			best_pen = pen
			best = k
	return best


func _assign_targets() -> void:
	var pz := player.global_position.y
	for c in cops:
		if not is_instance_valid(c) or c.dead:
			continue
		if c.role == "pursuer":
			# A* toward PREDICTED position (pos + vel * ~1.5 s), never disengage
			var pred := player.global_position + player.linear_velocity * 1.5
			c.target_key = graph.nearest(pred, pz)
			c.target_pos = pred  # raw point for the last-hop creep
		else:
			c.target_key = _cutter_key(pz)


## Cutter target: a junction ~80 m + 6 s of lead ahead on the player's
## projected road path — they park across it (PIT / shut-down setup).
func _cutter_key(pz: float) -> String:
	var pk: String = graph.nearest(player.global_position, pz)
	if pk == "":
		return ""
	var vel := player.linear_velocity
	var lead := 80.0 + Vector2(vel.x, vel.z).length() * 6.0
	var tk: String = graph.nearest(player.global_position + vel * 4.0, pz)
	var p: Array = graph.astar(pk, tk, 6000)
	if p.size() < 2:
		return tk
	var acc := 0.0
	for i in range(1, p.size()):
		acc += graph.pos(p[i]).distance_to(graph.pos(p[i - 1]))
		if acc >= lead:
			return p[i]
	return p[p.size() - 1]



## Stage ladder (decision 9): time-keyed counts; density creeps every
## creep_period s once the last stage is reached. No wanted levels, ever.
## Slice 5: counts are scaled by the player's power_index via scale_counts,
## still clamped to tuning.pursuer_max.
## beer-can pickups add +tuning.can_stage_boost to the stage clock per can:
## the more you grab, the sooner the ladder escalates (greed = risk).
func boost_stage_clock(add: float) -> void:
	if add > 0.0:
		_stage_scale += add

func _stage_now() -> Dictionary:
	var t := _elapsed
	var idx := 0
	for i in tuning.stages.size():
		if t >= float(tuning.stages[i]["t"]):
			idx = i
	# Slice 5: every stage count escalates with the player's power_index via
	# scale_counts, still clamped by tuning.pursuer_max (the cap). power_index=0
	# is a no-op, so slices 1-4 output is byte-for-byte identical.
	var base_p := int(tuning.stages[idx]["pursuers"])
	var base_c := int(tuning.stages[idx]["cutters"])
	var pursuers := scale_counts(base_p, _power_index, tuning.pursuer_max)
	var cutters := scale_counts(base_c, _power_index, tuning.pursuer_max)
	if idx == tuning.stages.size() - 1:
		# density creep: add whole creep periods on top of the scaled base,
		# still capped at pursuer_max (identical clamp as scale_counts).
		var extra := int((t - float(tuning.stages[idx]["t"])) / float(tuning.creep_period))
		pursuers = mini(int(tuning.pursuer_max), pursuers + extra)
	var out := {
		"idx": idx,
		"pursuers": pursuers,
		"cutters": cutters,
		"spikes": bool(tuning.stages[idx]["spikes"]),
	}
	return out


## Lay a strip across the player's projected route `spike_lead` m down the
## A* path — same projected-path trick cutters use, but for a scripted event.
## Interpolates along segments: long highway edges are single-segment paths.
func _spawn_spike() -> void:
	if _spikes.get_child_count() >= int(tuning.spike_max_active):
		return
	var pz := player.global_position.y
	# aim far down the projected heading so the route always exceeds spike_lead
	var pv := player.linear_velocity.length()
	var aim_dir: Vector3 = player.linear_velocity
	if pv < 5.0:
		aim_dir = -car_forward_hint()
	aim_dir.y = 0.0
	if aim_dir.length_squared() < 0.1:
		return
	var pk: String = graph.nearest(player.global_position, pz)
	var tk: String = graph.nearest(player.global_position + aim_dir.normalized() * 400.0, pz)
	var p: Array = graph.astar(pk, tk, 6000)
	if p.size() < 2:
		if _debug:
			print("[dbg] spike skip: path=%d pv=%.1f" % [p.size(), pv])
		return
	var lead := float(tuning.spike_lead)
	var acc := 0.0
	var i := 1
	while i < p.size():
		var pa: Vector3 = graph.pos(p[i - 1])
		var pb: Vector3 = graph.pos(p[i])
		var seg := pb - pa
		seg.y = 0.0
		var seglen := seg.length()
		if seglen > 0.5 and acc + seglen >= lead:
			var t := (lead - acc) / seglen
			_place_strip(pa.lerp(pb, t), seg.normalized())
			return
		acc += seglen
		i += 1
	# whole route shorter than the lead distance: place at the far end anyway
	var last_pos: Vector3 = graph.pos(p[p.size() - 1])
	var prev_pos: Vector3 = graph.pos(p[p.size() - 2])
	var tail := last_pos - prev_pos
	tail.y = 0.0
	if tail.length() > 0.5:
		_place_strip(last_pos, tail.normalized())


## Slow player fallback: use the car node's nose direction.
func car_forward_hint() -> Vector3:
	return -player.global_transform.basis.z


func _place_strip(at: Vector3, dir: Vector3) -> void:
	if dir == Vector3.ZERO:
		return  # degenerate orientation, skip
	var strip: Area3D = SpikeScript.new()
	strip.player = player
	strip.sink = sink
	strip.tuning = tuning
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(float(tuning.strip_width), 3.0, 1.8)  # tall volume: catches the chassis regardless of suspension height
	cs.shape = shape
	strip.add_child(cs)
	# greybox look: dark strip + red/white ticks across the lanes
	var w := float(tuning.strip_width)
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w, 0.06, 1.5)
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.1, 0.1, 0.1)
	base.mesh = bm
	base.material_override = bmat
	strip.add_child(base)
	for ti in 6:
		var tick := MeshInstance3D.new()
		var tm := BoxMesh.new()
		tm.size = Vector3(0.7, 0.1, 1.5)
		var tmi := MeshInstance3D.new()
		tmi.mesh = tm
		tmi.position = Vector3(-w * 0.5 + 0.8 + ti * (w - 1.6) / 5.0, 0.05, 0.0)
		var tmat := StandardMaterial3D.new()
		tmat.albedo_color = Color(0.9, 0.15, 0.1) if ti % 2 == 0 else Color(0.92, 0.92, 0.92)
		tmi.material_override = tmat
		strip.add_child(tmi)
	_spikes.add_child(strip)
	strip.global_position = at + Vector3.UP * 0.1
	strip.rotation.y = atan2(-dir.x, -dir.z)
	if _debug:
		print("[event] spike_placed at ", strip.global_position)
