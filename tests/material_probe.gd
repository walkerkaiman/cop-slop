extends SceneTree
## Close-up material probe: renders scan_material() cubes at 3 m with the
## art.gd environment, saves /tmp/cop_slop_mat.png. Run:
##   xvfb-run tools/Godot* --path . --script tests/material_probe.gd

const ArtScript := preload("res://scripts/art.gd")
const TuningScript := preload("res://scripts/tuning.gd")

func _initialize() -> void:
	var root_node := Node3D.new()
	root.add_child(root_node)
	var tuning: Resource = TuningScript.new()
	ArtScript.build_environment(root_node, tuning)
	var specs := [
		["brick_wall_09", 2.5, Color(1, 1, 1), Vector3(-9, 2, 0)],
		["concrete_floor_02", 4.0, Color(0.9, 0.86, 0.78), Vector3(-3, 2, 0)],
		["FACADE", 0.0, Color(1, 1, 1), Vector3(3, 2, 0)],
		["FACADE_UV", 0.0, Color(1, 1, 1), Vector3(9, 2, 0)],
		["FACADE_TP1", 0.0, Color(1, 1, 1), Vector3(15, 2, 0)],
	]
	for s in specs:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(4, 6, 4)
		mi.mesh = bm
		if String(s[0]) == "FACADE":
			mi.material_override = ArtScript.facade_material()
		elif String(s[0]) == "FACADE_UV":
			var fm := ArtScript.facade_material()
			fm.uv1_world_triplanar = false  # real BoxMesh UVs: 0..1 per face
			fm.uv1_scale = Vector3.ONE      # whole tile per face
			mi.material_override = fm
		elif String(s[0]) == "FACADE_TP1":
			var fm2 := ArtScript.facade_material()
			fm2.uv1_scale = Vector3.ONE * 0.8  # 1.25 m tiles: dense window grid
			mi.material_override = fm2
		else:
			mi.material_override = ArtScript.scan_material(String(s[0]), float(s[1]), s[2])
		mi.position = s[3]
		var mm: StandardMaterial3D = mi.material_override
		print("cube ", s[0], " albedo=", mm.albedo_texture.resource_path if mm.albedo_texture != null else "NULL", " uv1_scale=", mm.uv1_scale)
		root_node.add_child(mi)
	# ground slab so triplanar reads on a horizontal too
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	g.mesh = pm
	g.material_override = ArtScript.scan_material("sand_01", 4.0, Color(0.85, 0.8, 0.68))
	root_node.add_child(g)
	var cam := Camera3D.new()
	cam.position = Vector3(3, 2.5, 26.0)
	cam.look_at_from_position(Vector3(3, 2.5, 26.0), Vector3(3, 2, 0))
	cam.current = true
	root_node.add_child(cam)
	await process_frame
	for i in 10:
		await process_frame
	var img := root.get_texture().get_image()
	img.save_png("/tmp/cop_slop_mat.png")
	print("PROBE_SAVED")
	quit()
