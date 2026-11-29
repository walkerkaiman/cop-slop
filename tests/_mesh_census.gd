extends SceneTree
## mesh_census: walk the running synth city and total triangles per node.
var _frames := 0
func _initialize() -> void:
	randomize()
	var ps: PackedScene = load("res://scenes/synth.tscn")
	var s := ps.instantiate()
	get_root().add_child(s)
	current_scene = s

func _process(_d: float) -> bool:
	_frames += 1
	if _frames == 240:
		var rows := []
		var stack: Array = [current_scene]
		var grand := 0
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			for c in n.get_children():
				stack.append(c)
			if n is MeshInstance3D:
				var m: Mesh = n.mesh
				if m == null:
					continue
				var t := 0
				for i in m.get_surface_count():
					var arr := m.surface_get_arrays(i)
					var idx: Variant = arr[Mesh.ARRAY_INDEX] if Mesh.ARRAY_INDEX < arr.size() else null
					if idx != null:
						t += (idx as PackedInt32Array).size() / 3
					else:
						t += (arr[ArrayMesh.ARRAY_INDEX] if false else 0)
				grand += t
				rows.append([t, String(n.name), n.get_path() as String])
		rows.sort_custom(func(a, b): return int(a[0]) > int(b[0]))
		print("CENSUS total=%d" % grand)
		var agg := {}
		for r in rows:
			var key := String(r[1]).trim_suffix("3D")
			for k2 in agg.keys():
				pass
			agg[String(r[1]).left(14)] = int(agg.get(String(r[1]).left(14), 0)) + int(r[0])
		var top := []
		for k in agg:
			top.append([agg[k], k])
		top.sort_custom(func(a, b): return int(a[0]) > int(b[0]))
		for i in mini(14, top.size()):
			print("  %10d  %s" % [int(top[i][0]), String(top[i][1])])
		quit()
	return _frames > 400
