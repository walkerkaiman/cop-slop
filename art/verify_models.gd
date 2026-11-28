extends SceneTree
## Asset-pipeline check: every GLB in assets/models/manifest.json loads in
## Godot and matches what the manifest promises (size, part nodes, wheels, door hinge,
## clips, bones, textures).
##   tools/Godot* --headless --path . --script res://art/verify_models.gd

const MODELS := "res://assets/models/"
const SIZE_TOLERANCE := 0.03   # fraction; skinned bounds come from the rest pose

func _init() -> void:
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MODELS + "manifest.json"))
	var assets: Dictionary = manifest["assets"]
	var failed := 0
	for id in assets:
		var entry: Dictionary = assets[id]
		var problems := _check(str(id), entry)
		if problems.is_empty():
			print("ok   %s" % id)
		else:
			failed += 1
			print("FAIL %s: %s" % [id, ", ".join(problems)])
	print("%d assets, %d failed" % [assets.size(), failed])
	quit(1 if failed > 0 else 0)

func _check(id: String, entry: Dictionary) -> PackedStringArray:
	var problems := PackedStringArray()
	var packed := load(MODELS + str(entry["file"])) as PackedScene
	if packed == null:
		return PackedStringArray(["does not load"])
	var root := packed.instantiate()
	var meshes: Array[MeshInstance3D] = []
	_collect(root, meshes)
	if meshes.is_empty():
		problems.append("no meshes")
	var box := AABB()
	var first := true
	var textured := false
	for mi in meshes:
		var b: AABB = _to_root(mi, root) * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if mat == null:
				problems.append("%s surface %d has no material" % [mi.name, s])
			elif mat.albedo_texture != null:
				textured = true
	var want: Array = entry["size"]
	var got := [box.size.x, box.end.y, box.size.z]
	for i in 3:
		if absf(got[i] - float(want[i])) > maxf(float(want[i]) * SIZE_TOLERANCE, 0.02):
			problems.append("size %s != manifest %s" % [got, want])
			break
	if absf(box.position.y) > 0.03:
		problems.append("origin not on the ground (min y %.3f)" % box.position.y)
	if entry["group"] in ["vehicle", "character", "prop", "building"] and not textured:
		problems.append("no albedo texture")
	if entry.has("wheels"):
		for wheel in entry["wheels"]["nodes"]:
			var node := root.find_child(str(wheel), true, false) as Node3D
			var at: Array = entry["wheels"]["nodes"][wheel]
			if node == null:
				problems.append("missing node %s" % wheel)
			elif node.position.distance_to(Vector3(at[0], at[1], at[2])) > 0.01:
				problems.append("%s at %s, manifest %s" % [wheel, node.position, at])
	for part in entry.get("nodes", []):
		if root.find_child(str(part), true, false) == null and root.name != str(part):
			problems.append("missing node %s" % part)
	if entry.has("door"):
		var door := root.find_child(str(entry["door"]["node"]), true, false) as Node3D
		var hinge: Array = entry["door"]["hinge"]
		if door == null or door.position.distance_to(Vector3(hinge[0], hinge[1], hinge[2])) > 0.01:
			problems.append("door hinge off manifest")
	if entry.has("clips"):
		var player := root.find_child("AnimationPlayer", true, false) as AnimationPlayer
		var skeleton := root.find_child("Skeleton3D", true, false) as Skeleton3D
		if player == null or skeleton == null:
			problems.append("no AnimationPlayer/Skeleton3D")
		else:
			for clip in entry["clips"]:
				if not player.has_animation(str(clip)):
					problems.append("missing clip %s (has %s)" % [clip, player.get_animation_list()])
				elif player.get_animation(str(clip)).get_track_count() == 0:
					problems.append("clip %s has no tracks" % clip)
			for bone in entry["bones"]:
				if skeleton.find_bone(str(bone)) < 0:
					problems.append("missing bone %s" % bone)
	root.free()
	return problems

func _collect(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node)
	for child in node.get_children():
		_collect(child, out)

func _to_root(node: Node3D, root: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != root:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	if root is Node3D:
		xf = (root as Node3D).transform * xf
	return xf
