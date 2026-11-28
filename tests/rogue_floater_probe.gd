extends SceneTree
# diagnostic: hunt for building instances (individual or MultiMesh) that sit
# unnaturally high above the ground plane — the "floating grey boxes" bug

func _init() -> void:
	var fail := false
	await process_frame
	var scene: Node = (root.get_node_or_null("Main") as Node)
	if scene == null:
		var ps: PackedScene = load("res://scenes/main.tscn")
		scene = ps.instantiate()
		root.add_child(scene)
	await process_frame
	await process_frame
	await process_frame
	var hi: Array = []
	for n in scene.find_children("*", "Node3D", true, false):
		var tag: String = String(n.get_meta("model_id", ""))
		if not (tag.begins_with("ck_") or tag.begins_with("building_")):
			continue
		var gp: Vector3 = (n as Node3D).global_position
		if gp.y > 25.0:
			hi.append("%s y=%.1f scale=%s" % [tag, gp.y, str((n as Node3D).scale)])
	print("[diag] high building instances: %d" % hi.size())
	for h2 in hi.slice(0, 10):
		print("   ", h2)
	# also check multimesh transforms for extreme heights
	for n in scene.find_children("*", "MultiMeshInstance3D", true, false):
		var tag2: String = String(n.get_meta("model_id", ""))
		if not tag2.begins_with("ck_"):
			continue
		var mm: MultiMesh = (n as MultiMeshInstance3D).multimesh
		var worst := -1e9
		var count_hi := 0
		for i in mm.instance_count:
			var xf: Transform3D = mm.get_instance_transform(i)
			if xf.origin.y > 25.0:
				count_hi += 1
			worst = maxf(worst, xf.origin.y)
		print("[diag] %s inst=%d high>25m=%d worst_y=%.1f origin=%.1f" % [
			tag2, mm.instance_count, count_hi, worst, (n as Node3D).global_position.y])
	quit(0 if not fail else 1)
