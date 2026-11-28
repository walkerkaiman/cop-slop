extends Node
## Model library (roguelike art pass): static helpers over the art team's
## GLB manifest (res://assets/models/manifest.json). Every consumer that
## attaches a visual MUST tag the attached root with meta "model_id" = <id>
## so the scene tree stays self-documenting and the test can walk it.
##
## Fail soft: if the manifest or a specific GLB is missing, helpers return
## null (with ONE warning) and the primitive visuals keep working — no crash,
## headless or otherwise. Scene loading relies on Godot's ResourceLoader cache,
## so repeated instantiate() calls share one imported scene.

const MANIFEST := "res://assets/models/manifest.json"


static func _manifest_dict() -> Dictionary:
	var assets: Dictionary = {}
	if not FileAccess.file_exists(MANIFEST):
		return assets
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	if parsed is Dictionary and (parsed as Dictionary).has("assets"):
		assets = (parsed as Dictionary)["assets"] as Dictionary
	return assets

## True when the manifest knows this id.
static func has(id: String) -> bool:
	return _manifest_dict().has(id)

## All ids whose manifest entry carries the given group.
static func entry(id: String) -> Dictionary:
	var e: Variant = _manifest_dict().get(id)
	return e if e is Dictionary else {}

## Every manifest id starting with `prefix` (building_* etc.).
static func ids_by_prefix(prefix: String) -> Array:
	var out: Array = []
	for id in _manifest_dict():
		if String(id).begins_with(prefix):
			out.append(id)
	return out

## Load (ResourceLoader-cached) PackedScene for an id, or null if missing/broken.
static func scene(id: String) -> PackedScene:
	var assets := _manifest_dict()
	if not assets.has(id):
		return null
	var entry: Variant = assets.get(id)
	var rel: String = ""
	if entry is Dictionary:
		rel = String((entry as Dictionary).get("file", ""))
	if rel.is_empty():
		return null
	var res := ResourceLoader.load("res://assets/models/" + rel)
	if res is PackedScene:
		return res as PackedScene
	return null

## Attach the model for `id` under `parent`, tag its root with model_id, and
## optionally hide named child meshes (e.g. baked wheel meshes that a separate
## VehicleWheel3D visual now owns). Returns the attached Node3D, or null on
## failure (caller falls back to primitives).
static func attach(parent: Node, id: String, hide_nodes: Array = []) -> Node3D:
	if parent == null:
		return null
	var sc := scene(id)
	if sc == null:
		if not has(id):
			push_warning("model_lib: manifest has no '%s'" % id)
		else:
			push_warning("model_lib: no usable model for '%s'" % id)
		return null
	var inst: Node3D = sc.instantiate()
	if inst == null:
		push_warning("model_lib: instantiate failed for '%s'" % id)
		return null
	parent.add_child(inst)
	inst.set_meta("model_id", id)
	for name in hide_nodes:
		_hide_mesh_under(inst, String(name))
	_close_doors(inst, id)
	return inst

## The art team bakes vehicle doors PRE-OPENED (door.open_deg in the
## manifest); game visuals want them shut. Zeroing the door node's rotation
## returns the mesh to its closed pose around the hinge.
static func _close_doors(inst: Node3D, id: String) -> void:
	var entry: Variant = _manifest_dict().get(id)
	if not (entry is Dictionary):
		return
	var door: Variant = (entry as Dictionary).get("door")
	if not (door is Dictionary):
		return
	var node_name := String((door as Dictionary).get("node", ""))
	if node_name.is_empty():
		return
	var n := _find(inst, node_name)
	if n is Node3D:
		(n as Node3D).rotation = Vector3.ZERO

## Hide a named child's meshes (and its mesh descendants) — used to suppress
## baked wheel meshes that a separate VehicleWheel3D visual replaces.
static func _hide_mesh_under(root: Node, name: String) -> void:
	if root == null or name.is_empty():
		return
	var target := _find(root, name)
	if target == null:
		return
	_disable_meshes(target)

static func _find(node: Node, name: String) -> Node:
	for c in node.get_children():
		if c.name == name:
			return c
		var hit := _find(c, name)
		if hit != null:
			return hit
	return null

static func _disable_meshes(node: Node) -> void:
	if node is MeshInstance3D:
		node.visible = false
	for c in node.get_children():
		_disable_meshes(c)
