extends SceneTree
## Detail-layer diagnostic: which blend/mask/uv combo actually renders.

const ArtScript := preload("res://scripts/art.gd")
const TuningScript := preload("res://scripts/tuning.gd")

func _mk(blend: int, uv_layer: int, with_mask: bool) -> StandardMaterial3D:
	var m := ArtScript.scan_material("brick_wall_09", 2.5)
	var win: Texture2D = load("res://assets/textures/windows_mid.png")
	m.detail_enabled = true
	m.detail_albedo = win
	m.detail_blend_mode = blend
	m.detail_uv_layer = uv_layer
	if with_mask:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color(1, 1, 1, 1))
		m.detail_mask = ImageTexture.create_from_image(img)
	m.uv2_world_triplanar = true
	m.uv2_triplanar_sharpness = 0.6
	m.uv2_scale = Vector3(1.0 / 4.0, 1.0 / 3.2, 1.0 / 4.0)
	return m

func _initialize() -> void:
	var root_node := Node3D.new()
	root.add_child(root_node)
	var tuning: Resource = TuningScript.new()
	ArtScript.build_environment(root_node, tuning)
	var labels := ["REF no-detail", "A uv2 mix nomask", "B uv2 mul mask", "C uv1 mul mask"]
	var mats: Array = [ArtScript.scan_material("brick_wall_09", 2.5), _mk(0, 1, false), _mk(3, 1, true), _mk(3, 0, true)]
	var xs := [-9.0, -3.0, 3.0, 9.0]
	for i in 4:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(4, 6, 4)
		mi.mesh = bm
		if mats[i] != null:
			mi.material_override = mats[i]
		mi.position = Vector3(xs[i], 2, 0)
		root_node.add_child(mi)
		print(labels[i], " at x=", xs[i])
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	g.mesh = pm
	g.material_override = ArtScript.scan_material("sand_01", 4.0, Color(0.85, 0.8, 0.68))
	root_node.add_child(g)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 3.0, 13.0)
	cam.look_at_from_position(Vector3(0, 3.0, 13.0), Vector3(0, 2, 0))
	cam.current = true
	root_node.add_child(cam)
	await process_frame
	for i in 10:
		await process_frame
	var img := root.get_texture().get_image()
	img.save_png("/tmp/cop_slop_detail.png")
	print("PROBE_SAVED")
	quit()
