extends SceneTree
## Proves a sun preset against its HDRI:  godot --path . --script res://art/probes/sun_probe.gd -- <hdri_key> <out_dir>
## sun.png   camera aimed where the preset says the sun is -> centre must be the blown-out disc
## pole.png  top-down on a pole: north (-Z) is up; the shadow must point away from the sun heading
const ArtScript := preload("res://scripts/art.gd")

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var key: String = args[0]
	var out: String = args[1]
	var tuning: Resource = load("res://scripts/tuning.gd").new()
	tuning.hdri = key
	tuning.fog_density = 0.0
	var world := Node3D.new()
	root.add_child(world)
	ArtScript.build_environment(world, tuning)
	var sun: DirectionalLight3D = null
	for c in world.get_children():
		if c is DirectionalLight3D:
			sun = c
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 60)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.5, 0.5, 0.5)
	ground.material_override = gm
	world.add_child(ground)
	var pole := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.6, 6.0, 0.6)
	pole.mesh = bm
	pole.position = Vector3(0, 3, 0)
	world.add_child(pole)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.current = true
	var to_sun := sun.global_basis.z          # light travels along -Z, so +Z points at the sun
	cam.position = Vector3(0, 8, 0)
	cam.look_at(cam.position + to_sun, Vector3.UP)
	cam.fov = 40.0
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png(out + "/sun.png")
	cam.fov = 60.0
	cam.position = Vector3(0, 40, 0)
	cam.rotation_degrees = Vector3(-90, 0, 0)   # top-down, screen-up = -Z
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png(out + "/pole.png")
	print("[sunprobe] to_sun=", to_sun)
	quit()
