extends SceneTree
## Test the imported assets, not just the source glTF.
func _init():
	var lib := "res://assets/models/"
	var assets = JSON.parse_string(FileAccess.get_file_as_string(lib+"manifest.json")).assets
	var tested := 0
	var failed := 0
	for key in assets:
		var item = assets[key]
		if item.get("pool", "") != "30a": continue
		var prev := 100000
		for tier in ["file", "far", "far2"]:
			var model = load(lib+item[tier]).instantiate()
			var meshes = model.find_children("*", "MeshInstance3D", true, false)
			var ok: bool = meshes.size() == 1
			var tris := 0
			for mi in meshes:
				var box: AABB = mi.get_aabb()
				var target := Vector3(item.size[0],item.size[1],item.size[2])
				ok = ok and box.size.distance_to(target)<0.05 and box.get_center().distance_to(Vector3.UP*target.y/2)<0.05
				ok = ok and mi.mesh.get_surface_count()==1
				for i in mi.mesh.get_surface_count():
					var mat = mi.get_active_material(i)
					ok = (ok and mat is StandardMaterial3D and mat.albedo_texture != null
						and mat.normal_enabled and mat.normal_texture != null
						and mat.metallic_texture != null and mat.roughness_texture != null
						and mat.vertex_color_use_as_albedo and not mat.vertex_color_is_srgb
						and mi.mesh.surface_get_arrays(i)[Mesh.ARRAY_COLOR] != null)
					tris += mi.mesh.surface_get_array_index_len(i)/3
			var expected = item.tris if tier=="file" else item[tier+"_tris"]
			ok = ok and tris == int(expected) and tris>0 and tris<prev
			prev=tris
			if not ok: failed+=1
			print("PASS " if ok else "FAIL ",key," ",tier," ",tris)
			model.free()
			tested+=1
	print("Coast: ",tested," checked, ",failed," failed")
	quit(1 if failed or tested!=15 else 0)
