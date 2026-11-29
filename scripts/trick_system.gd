extends Node3D
## Trick system: Tony-Hawk-style scoring for air + spins.
##
## - Scatters tuning.ramp_count launch ramps on random road-graph edges,
##   aligned with traffic direction so you hit them at speed.
## - Watches the player car: takeoff when no wheel is in contact, landing
##   when one touches again. Integrates angular velocity while airborne.
## - On a clean landing: name the trick (spin size + random flavor name),
##   award points, pop a big center-screen callout that fades.

signal trick_scored(points: int)
signal landed_clean  # wheels-first upright landing — not a crash

const ModelLibScript := preload("res://scripts/model_lib.gd")

const SPIN_NAMES := {
	0: "HOPPY BOI", 1: "SWAMP THING", 2: "GATOR ROLL",
	3: "SUNBURN", 4: "FLORIDA SPECIAL", 5: "RETENTION POND RIPPER",
	6: "NO-SEE-UM", 7: "PAPERWORK DELAY",
}

var car: VehicleBody3D = null
var _wheels: Array = []
var _airborne := false
var _air_t := 0.0
var _spin_deg := 0.0
var _label: Label = null
var _pop_t := 0.0
var score := 0
var rng := RandomNumberGenerator.new()

func setup(p_car: VehicleBody3D, wheels: Array) -> void:
	car = p_car
	_wheels = wheels

func scatter_ramps(graph: RefCounted, count: int) -> void:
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
		_add_ramp(pos, dir)
		placed += 1
	print("[ramps] placed ", placed)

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
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).create_trimesh_collision()

func _process(dt: float) -> void:
	if car == null or _wheels.is_empty():
		return
	var grounded := false
	for w in _wheels:
		if (w as VehicleWheel3D).is_in_contact():
			grounded = true
			break
	if grounded:
		if _airborne:
			_land()
		_airborne = false
		_air_t = 0.0
		_spin_deg = 0.0
	else:
		if not _airborne:
			_airborne = true
			_air_t = 0.0
			_spin_deg = 0.0
		_air_t += dt
		_spin_deg += rad_to_deg(car.angular_velocity.length()) * dt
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
	var flips := int(_spin_deg / 360.0)
	var base := int(_spin_deg * 2.0) + int(_air_t * 60.0)
	var pts := base * (1 + flips)  # full rotations multiply
	var flavor: String = SPIN_NAMES[rng.randi_range(0, SPIN_NAMES.size() - 1)]
	var name_txt := flavor
	if flips >= 1:
		name_txt = "%d%s %s" % [flips * 360, "°" if flips == 1 else "°s", flavor]
	elif int(_spin_deg) > 90:
		name_txt = "%d° %s" % [int(_spin_deg), flavor]
	score += pts
	emit_signal("trick_scored", pts)
	print("[trick] %s +%d (air %.1fs spin %.0fdeg)" % [name_txt, pts, _air_t, _spin_deg])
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
		get_tree().root.add_child.call_deferred(layer)
		layer.add_child(_label)
	_label.text = "%s   +%d" % [name_txt.to_upper(), pts]
	_label.visible = true
	_label.modulate.a = 1.0
	_pop_t = 1.8
