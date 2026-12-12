extends Node3D
## Trick system: Tony-Hawk-style scoring for air + spins.
##
## - Scatters tuning.ramp_count launch ramps on random road-graph edges,
##   aligned with traffic direction so you hit them at speed.
## - Watches the player car: takeoff when no wheel is in contact, landing
##   when one touches again. Integrates angular velocity while airborne.
## - On a clean landing: name the trick (spin size + random flavor name),
##   award points, pop a big center-screen callout that fades.

signal boosted
var boost_mps := 0.0
var _boost_lock := 0.0

signal trick_scored(points: int)
signal landed_clean  # wheels-first upright landing — not a crash

const ModelLibScript := preload("res://scripts/model_lib.gd")

const SPIN_NAMES := {
	0: "HOPPY BOI", 1: "SWAMP THING", 2: "GATOR ROLL",
	3: "SUNBURN", 4: "FLORIDA SPECIAL", 5: "RETENTION POND RIPPER",
	6: "NO-SEE-UM", 7: "PAPERWORK DELAY",
}

# barrel rolls (roll about the travel axis — the banked kickers' whole point)
const BARREL_NAMES := {
	1: "SWAMP SCREW", 2: "BOIL BRAWLER", 3: "KEY WEST KEGGER",
}

var car: RigidBody3D = null
var _probe: RayCast3D = null  # ground probe: Flos wheels are sim-only nodes
var _airborne := false
var _air_t := 0.0
var _spin_deg := 0.0
var _roll_deg := 0.0
var _label: Label = null
var _pop_t := 0.0
var score := 0
var rng := RandomNumberGenerator.new()

## ground_len: how far below the body origin the road sits when the car is
## settled (stock stance = 1.6; taller stances must lengthen the probe or the
## trick system reads every frame as airborne).
func setup(p_car: RigidBody3D, ground_len: float = 1.6) -> void:
	car = p_car
	if not is_instance_valid(_probe) or _probe.get_parent() != car:
		_probe = RayCast3D.new()
		_probe.target_position = Vector3.DOWN * ground_len  # wheel sag + suspension max
		_probe.collision_mask = 1  # world layer only
		_probe.enabled = false
		car.add_child(_probe)

func scatter_ramps(graph: RefCounted, count: int, barrel_count: int = 0) -> void:
	var keys: Array = graph.nodes.keys()
	if keys.is_empty():
		return
	rng.seed = 4242
	var placed := 0
	var tries := 0
	while placed < count and tries < count * 20:
		tries += 1
		# REAL graph edges only (adjacency), so ramps sit on actual streets
		var k: String = keys[rng.randi_range(0, keys.size() - 1)]
		var nbrs: Array = graph.adj.get(k, [])
		if nbrs.is_empty():
			continue
		var e: Dictionary = nbrs[rng.randi_range(0, nbrs.size() - 1)]
		var a: Vector3 = graph.nodes[k]
		var b: Vector3 = graph.nodes[String(e["to"])]
		var dir := b - a
		var len := dir.length()
		if len < 60.0 or len > 400.0:
			continue  # mid-block placement on a real street stretch
		dir /= len
		var t := rng.randf_range(0.3, 0.7)
		var pos := a + dir * (len * t)
		pos.y = maxf(a.y, b.y)
		if placed >= count - barrel_count:
			_add_barrel_ramp(pos, dir, placed % 2)
		else:
			_add_ramp(pos, dir)
		placed += 1
	print("[ramps] placed ", placed, " (", barrel_count, " barrel kickers)")

func _add_ramp(pos: Vector3, fwd: Vector3) -> void:
	# skateboard kicker from the art pipeline (assets/models/procedural/ramp.glb,
	# 62 tris, correct winding — the inline GDScript wedge kept ending up
	# back-face culled). Trimesh collider baked from the mesh, like buildings.
	var inst := ModelLibScript.attach(self, "ramp")
	if inst == null:
		push_warning("ramp model missing from manifest — no ramp placed")
		return
	inst.global_position = pos
	# deck rises toward local -Z; yaw so the LOW end (+Z) faces the incoming
	# car: -Z points ALONG travel, car enters at the shallow lip and launches
	inst.rotation.y = atan2(-fwd.x, -fwd.z)
	_boost_zone(inst, -1.0)
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).create_trimesh_collision()

func _add_barrel_ramp(pos: Vector3, fwd: Vector3, variant: int) -> void:
	# Banked barrel kicker (RVCE prop, MIT-vendored): Flos commits the
	# barrel roll off the lip.
	var inst := ModelLibScript.attach(self,
		"barrel_ramp_b" if variant == 1 else "barrel_ramp_a")
	if inst == null:
		push_warning("barrel ramp model missing from manifest — not placed")
		return
	print("[rig] attached: ", inst.name, " parent=", inst.get_parent().name)
	inst.global_position = pos
	# GLB profile (measured): flat entry lip runs z=-3..0, banked bowl rises
	# to 3.34 m toward z=+3 — the car must travel along local +Z. The RVCE
	# demo props are the same transform (rotated so +Z faces traffic) times
	# a 1.5 scale.
	inst.rotation.y = atan2(fwd.x, fwd.z)  # local +Z faces fwd
	inst.scale = Vector3(1.5, 1.5, 1.5)
	_boost_zone(inst, 1.0)
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).create_trimesh_collision()

# Anchor at the entry lip, not the ramp origin. The two models face opposite
# ways, and the banked kickers have their own scale and off-centre geometry.
func _boost_zone(inst: Node3D, travel: float) -> void:
	var bounds := AABB()
	for mi: MeshInstance3D in inst.find_children("*", "MeshInstance3D", true, false):
		var box: AABB = inst.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		bounds = box if not bounds.has_volume() else bounds.merge(box)
	var dir := inst.global_basis.z.normalized() * travel
	var lip := bounds.get_center()
	lip.z -= travel * bounds.size.z * 0.5
	lip.y = bounds.position.y
	var area := Area3D.new()
	area.collision_layer = 0
	area.collision_mask = 1
	add_child(area)
	area.global_position = inst.to_global(lip) + Vector3.UP * 1.45 + dir * 0.85
	area.rotation.y = inst.rotation.y
	var shape := BoxShape3D.new()
	shape.size = Vector3(bounds.size.x * inst.scale.x, 3.2, 2.4)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	area.add_child(cs)
	area.body_entered.connect(_on_ramp.bind(dir))

func _on_ramp(body: Node3D, dir: Vector3) -> void:
	if body != car or _boost_lock > 0.0 or car.freeze or not car.is_physics_processing():
		return
	if car.linear_velocity.dot(dir) < 1.0:
		return
	_boost_lock = 0.35
	car.apply_central_impulse(dir * car.mass * boost_mps)
	boosted.emit()
	_pop("RAMP BOOST", 0)

func _process(dt: float) -> void:
	_boost_lock = maxf(0.0, _boost_lock - dt)
	if car == null or _probe == null:
		return
	_probe.force_raycast_update()
	var grounded := _probe.is_colliding()
	if grounded:
		if _airborne:
			_land()
		_airborne = false
		_air_t = 0.0
		_spin_deg = 0.0
		_roll_deg = 0.0
	else:
		var fwd := car.global_transform.basis.x  # Flos frame: +X forward
		var axis := fwd
		axis.y = 0.0
		if axis.length_squared() < 0.01:
			axis = Vector3.FORWARD
		else:
			axis = axis.normalized()
		if not _airborne:
			_airborne = true
			_air_t = 0.0
			_spin_deg = 0.0
			_roll_deg = 0.0
		_air_t += dt
		_spin_deg += rad_to_deg(absf(car.angular_velocity.y)) * dt
		_roll_deg += rad_to_deg(car.angular_velocity.dot(axis)) * dt
	# trick callout fade
	if _pop_t > 0.0 and _label != null:
		_pop_t -= dt
		_label.modulate.a = clampf(_pop_t / 0.6, 0.0, 1.0)
		if _pop_t <= 0.0:
			_label.visible = false

func _land() -> void:
	if _air_t < 0.35:
		return  # curb hops aren't tricks
	if car.global_transform.basis.y.y < 0.2:
		return  # landed on roof/side: no style points for crashing
	# UPRIGHT wheels-first landing: tell the game this is not a crash
	# (ramp landings shouldn't cost condition the way wall hits do)
	emit_signal("landed_clean")
	# barrel rolls count about the travel axis; spins about the world Y.
	# 300+ degrees of roll = one committed rotation (Flos barrels finish
	# clean 360s, so the 60-degree slack only catches aborted half-kicks).
	var rolls := int(absf(_roll_deg) / 300.0)
	var flips := int(_spin_deg / 360.0)
	var deg_max := maxf(absf(_roll_deg), _spin_deg)
	var base := int(deg_max * 2.0) + int(_air_t * 60.0)
	var pts := base * (1 + maxi(rolls, flips))  # full rotations multiply
	var name_txt := ""
	if rolls >= 1:
		var lvl := clampi(rolls, 1, BARREL_NAMES.size())
		name_txt = BARREL_NAMES[lvl]
		if rolls >= 2:
			name_txt += " x%d" % rolls
	else:
		var flavor: String = SPIN_NAMES[rng.randi_range(0, SPIN_NAMES.size() - 1)]
		name_txt = flavor
		if flips >= 1:
			name_txt = "%d%s %s" % [flips * 360, "°" if flips == 1 else "°s", flavor]
		elif int(_spin_deg) > 90:
			name_txt = "%d° %s" % [int(_spin_deg), flavor]
	score += pts
	emit_signal("trick_scored", pts)
	print("[trick] %s +%d (air %.1fs spin %.0f roll %.0f)" % [name_txt, pts, _air_t, _spin_deg, _roll_deg])
	_pop(name_txt, pts)

func _pop(name_txt: String, pts: int) -> void:
	if _label == null:
		_label = Label.new()
		_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		_label.offset_left = -400.0
		_label.offset_right = 400.0
		_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label.add_theme_font_size_override("font_size", 42)
		_label.add_theme_font_override("font", preload("res://scripts/ui_skin.gd").mono(700))
		_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.1))
		var layer := CanvasLayer.new()
		layer.layer = 45
		add_child.call_deferred(layer)
		layer.add_child(_label)
	_label.text = "%s   +%d" % [name_txt.to_upper(), pts] if pts > 0 else name_txt
	_label.visible = true
	_label.modulate.a = 1.0
	_pop_t = 1.8
