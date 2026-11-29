extends SceneTree
## Throwaway visual probe: park the car inland facing the sea, screenshot the
## beach + ocean + horizon from the chase cam. Run under xvfb:
##   xvfb-run -a tools/Godot* --path . -s res://tests/_island_shot.gd
var _frames := 0
var _scene: Node

func _init() -> void:
	var s: Node = load("res://scenes/synth.tscn").instantiate()
	get_root().add_child(s)
	_scene = s

func _find_car(n: Node) -> Node:
	if n is RigidBody3D and n.mass > 1000.0:
		return n
	for c in n.get_children():
		var r := _find_car(c)
		if r != null:
			return r
	return null

func _process(_d: float) -> bool:
	_frames += 1
	if _frames == 150:
		# island extent straight from the baked roads (same rule as city_loader)
		var f := FileAccess.open("res://data/cities/synth/roads.json", FileAccess.READ)
		var roads: Array = JSON.parse_string(f.get_as_text())
		var c := Vector2(1e9, 1e9)
		var d := Vector2(-1e9, -1e9)
		for r in roads:
			for p in r["pts"]:
				c = c.min(Vector2(p[0], p[2]))
				d = d.max(Vector2(p[0], p[2]))
		var ctr := (c + d) * 0.5
		var car := _find_car(_scene)
		if car == null:
			print("ISLAND_SHOT FAIL no car")
			quit(1)
			return true
		# park 140 m short of the east shore (land pad is 70 past the roads),
		# facing due east (out to sea): -basis.z = +X
		car.global_position = Vector3(d.x - 70.0, car.global_position.y, ctr.y)
		car.global_basis = Basis(Vector3.UP, atan2(-1.0, 0.0))
	if _frames == 240:
		var img := get_root().get_texture().get_image()
		var out_path := OS.get_environment("ISLAND_SHOT_PATH")
		if out_path == "":
			out_path = "/tmp/island_shot.png"
		img.save_png(out_path)
		print("ISLAND_SHOT saved ", out_path)
		quit(0)
		return true
	return false
