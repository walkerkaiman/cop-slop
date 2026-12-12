extends SceneTree
## Render the 30A kit with the game's sky, scale and sun. Output directory in BLDG_SHOT_DIR.
const LIB := "res://assets/models/"
const Art = preload("res://scripts/art.gd")
var stage := Node3D.new()
var cam := Camera3D.new()

func _init():
	call_deferred("shoot")

func shoot():
	root.add_child(stage)
	Art.build_environment(stage, load("res://scripts/tuning.gd").new())
	var floor_mesh := MeshInstance3D.new()
	var slab := PlaneMesh.new()
	slab.size = Vector2(300, 300)
	slab.material = Art.scan_material("concrete_floor_02", 5.0, Color(0.78, 0.74, 0.66))
	floor_mesh.mesh = slab
	floor_mesh.position.y = -0.012
	stage.add_child(floor_mesh)
	stage.add_child(cam)
	cam.fov = 32
	root.msaa_3d = Viewport.MSAA_4X
	var assets = JSON.parse_string(FileAccess.get_file_as_string(LIB+"manifest.json")).assets
	for id in assets:
		var item = assets[id]
		if item.get("pool", "") != "30a": continue
		var tier := OS.get_environment("COAST_TIER")
		var house = load(LIB+item.get(tier,item.file)).instantiate()
		stage.add_child(house)
		var h: float = item.size[1]
		var radius: float = maxf(h*2.33, item.size[0]*1.32) + item.size[2]*0.22
		if item.size[2] > h * 1.9: radius *= 1.21
		for angle in [0, 1, 2, 3, 4]:
			var view := Vector3(-0.44,0.15,-0.9).normalized()
			if angle == 1: view = Vector3(0.16,-0.065,-1).normalized()
			if angle == 2: view = Vector3(0.64,0.22,-0.8).normalized()
			if angle == 4: view = Vector3(0.43,0.12,0.9).normalized()
			house.rotation_degrees.y = [0,0,180,90,180][angle]
			var target := Vector3.UP*h*0.435
			cam.position = target + view*radius
			cam.look_at(target)
			for i in range(7): await process_frame
			await RenderingServer.frame_post_draw
			var path := OS.get_environment("BLDG_SHOT_DIR").path_join("%s-%d.png" % [id.trim_prefix("building_"),angle])
			if root.get_texture().get_image().save_png(path) != OK:
				push_error("Could not save shot: " + path)
				quit(1)
				return
			print("shot ",path)
		house.queue_free()
		await process_frame
	quit()
