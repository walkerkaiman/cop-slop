extends SceneTree
# Decisive test: SurfaceTool wall quad (same construction as city_loader walls,
# world-space verts, triplanar material via set_material) vs BoxMesh with the
# identical material. If the box shows windows and the wall does not, the bug
# is in the SurfaceTool mesh path.

const ArtScript := preload("res://scripts/art.gd")
const TuningScript := preload("res://scripts/tuning.gd")

func _initialize() -> void:
	var root_node := Node3D.new()
	root.add_child(root_node)
	var tuning: Resource = TuningScript.new()
	ArtScript.build_environment(root_node, tuning)
	# wait a frame for env
	await process_frame
	# Wall quad pair facing +Z at world x 0..12, y 0..12, z=0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var fm: StandardMaterial3D = ArtScript.facade_material()
	if OS.has_environment("COPSLOP_RED"):
		fm = StandardMaterial3D.new()
		fm.albedo_color = Color(1, 0, 0)
		fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if OS.has_environment("COPSLOP_UNLIT"):
		fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fm.normal_enabled = false
		fm.roughness_texture = null
	st.set_material(fm)
	var a := Vector3(-6, 0, 0)
	var b := Vector3(6, 0, 0)
	if OS.has_environment("COPSLOP_NOUV"):
		st.add_vertex(a); st.add_vertex(b); st.add_vertex(a + Vector3.UP * 12)
		st.add_vertex(a + Vector3.UP * 12); st.add_vertex(b); st.add_vertex(b + Vector3.UP * 12)
	else:
		st.set_uv(Vector2(0, 0)); st.add_vertex(a)
		st.set_uv(Vector2(12, 0)); st.add_vertex(b)
		st.set_uv(Vector2(0, 12)); st.add_vertex(a + Vector3.UP * 12)
		st.set_uv(Vector2(0, 12)); st.add_vertex(a + Vector3.UP * 12)
		st.set_uv(Vector2(12, 0)); st.add_vertex(b)
		st.set_uv(Vector2(12, 12)); st.add_vertex(b + Vector3.UP * 12)
		# back face: keeps the AABB non-degenerate (harmless, also lets the
		# wall survive any depth-based culling in headless llvmpipe runs)
		var back := -Vector3(0, 0, 0.2)
		st.set_uv(Vector2(0, 0)); st.add_vertex(a + back)
		st.set_uv(Vector2(0, 12)); st.add_vertex(a + back + Vector3.UP * 12)
		st.set_uv(Vector2(12, 0)); st.add_vertex(b + back)
		st.set_uv(Vector2(0, 12)); st.add_vertex(a + back + Vector3.UP * 12)
		st.set_uv(Vector2(12, 12)); st.add_vertex(b + back + Vector3.UP * 12)
		st.set_uv(Vector2(12, 0)); st.add_vertex(b + back)
	st.generate_normals()
	if OS.has_environment("COPSLOP_BOXWALL"):
		var bwm := BoxMesh.new()
		bwm.size = Vector3(12, 12, 0.4)
		var bmi := MeshInstance3D.new()
		bmi.mesh = bwm
		bmi.position = Vector3(0, 6, -0.2)
		var rm := StandardMaterial3D.new()
		rm.albedo_color = Color(1, 0, 0)
		rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bmi.material_override = rm
		root_node.add_child(bmi)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var arr := mi.mesh.surface_get_arrays(0)
	print("WALLDBG aabb=", mi.mesh.get_aabb(), " has_idx=", arr[Mesh.ARRAY_INDEX] != null, " nverts=", arr[Mesh.ARRAY_VERTEX].size())
	root_node.add_child(mi)
	# Box with same material, in front of the wall so both are visible
	var bm := BoxMesh.new()
	bm.size = Vector3(6, 6, 1)
	var box := MeshInstance3D.new()
	box.mesh = bm
	var bmat: StandardMaterial3D = ArtScript.facade_material()
	if OS.has_environment("COPSLOP_BLUE"):
		bmat.albedo_color = Color(0, 0, 1)
		bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bmat.albedo_texture = null
	box.material_override = bmat
	box.position = Vector3(6, 6, 6)
	root_node.add_child(box)
	var cam := Camera3D.new()
	cam.position = Vector3(6, 6, 19)
	cam.look_at_from_position(Vector3(6, 6, 19), Vector3(6, 6, 0))
	cam.current = true
	root_node.add_child(cam)
	for i in 20:
		await process_frame
	var img := root.get_texture().get_image()
	img.save_png("/tmp/cop_slop_walltest.png")
	print("WALLTEST_SAVED")
	quit()
