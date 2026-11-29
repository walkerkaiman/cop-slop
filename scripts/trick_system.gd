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
	# wedge: 7 m long, 3.5 m wide, 1.6 m tall rise, on a static body
	var w := 3.5
	var l := 7.0
	var h := 1.6
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := Vector3.ZERO
	var top := Vector3(0, h, -l)          # rise toward -Z (forward when yawed)
	var p0 := base + Vector3(-w * 0.5, 0, 0)
	var p1 := base + Vector3(w * 0.5, 0, 0)
	var p2 := top + Vector3(w * 0.5, 0, 0)
	var p3 := top + Vector3(-w * 0.5, 0, 0)
	# slope quad — winding is CCW seen from the street (front) side;
	# Godot culls back-faces, wrong order = invisible ramp
	st.set_normal(Vector3(0, l, h).normalized())
	st.add_vertex(p0); st.add_vertex(p1); st.add_vertex(p2)
	st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p3)
	# back face (vertical quad at the tall end), normal -z
	var b0 := Vector3(-w * 0.5, 0, -l)
	var b1 := Vector3(w * 0.5, 0, -l)
	st.set_normal(Vector3(0, 0, -1))
	st.add_vertex(b0); st.add_vertex(p2); st.add_vertex(b1)
	st.add_vertex(b0); st.add_vertex(p3); st.add_vertex(p2)
	# side tris
	st.set_normal(Vector3(-1, 0, 0))
	st.add_vertex(p0); st.add_vertex(p3); st.add_vertex(b0)
	st.set_normal(Vector3(1, 0, 0))
	st.add_vertex(p1); st.add_vertex(b1); st.add_vertex(p2)
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.55, 0.1)
	mat.roughness = 0.7
	mesh.surface_set_material(0, mat)
	add_child(mi)
	# position + orient BEFORE baking collision: create_trimesh_collision
	# snapshots the transform into a StaticBody3D sibling
	mi.global_position = pos
	var yaw := atan2(fwd.x, fwd.z) + PI  # -Z-forward: face INTO traffic flow
	mi.rotation.y = yaw
	mi.create_trimesh_collision()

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
