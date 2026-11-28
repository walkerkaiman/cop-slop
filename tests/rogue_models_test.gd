extends SceneTree
## MODEL INTEGRATION contract (roguelike asset pass) — the consumer scripts
## must attach the art team's GLBs (assets/models/manifest.json) as visuals
## and tag every attached root with meta "model_id" = <manifest id>. Physics
## and gameplay code must not change shape: wheels stay VehicleWheel3D, cars
## stay collidable, palms stay in the "palm" group.
## Run: COPSLOP_QUIET=1 tools/Godot_v4.7.2-stable_linux.x86_64 --headless \
##        --path . --script res://tests/rogue_models_test.gd
## Expect: "ROGUE_MODELS_TEST PASS" + exit 0.

const TuningScript := preload("res://scripts/tuning.gd")
const SpikeScript := preload("res://scripts/spike_strip.gd")

var _fails := 0

func _initialize() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var deadline := Time.get_ticks_msec() + 25000
	while main.get("car") == null and Time.get_ticks_msec() < deadline:
		await process_frame
	if main.get("car") == null:
		print("  FAIL car never spawned")
		_finish()
		return

	# let cops + traffic + palms + props spawn
	deadline = Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if _count_ids(main, ["traffic_sedan", "traffic_pickup", "traffic_van"]) > 0 \
			and _count_ids(main, ["dumpster", "fire_hydrant", "traffic_cone",
				"jersey_barrier", "street_light", "traffic_signal", "stop_sign",
				"water_tank", "hvac_unit", "roof_vent"]) >= 3:
			break

	var ids := _collect_ids(main)
	_chk("player_car" in ids, "player car uses player_car.glb (got %s)" % _short(ids))
	var cop_ids: Array = ["cop_interceptor", "cop_suv"].filter(
		func(i): return i in ids)
	_chk(not cop_ids.is_empty(), "cop cars use interceptor/SUV glbs (got %s)" % _short(ids))
	var traffic_ids: Array = ["traffic_sedan", "traffic_pickup", "traffic_van"].filter(
		func(i): return i in ids)
	_chk(not traffic_ids.is_empty(), "traffic uses sedan/pickup/van glbs (got %s)" % _short(ids))
	_chk("palm_tree" in ids, "palms use palm_tree.glb")
	_chk(_count_ids(main, ["dumpster", "fire_hydrant", "traffic_cone",
		"jersey_barrier", "street_light", "traffic_signal", "stop_sign",
		"water_tank", "hvac_unit", "roof_vent"]) >= 3, "city props scattered (>=3 kinds)")
	_chk("wheel" in ids, "wheel meshes attached to the physics wheels")
	_chk("cop_pawn" in ids, "cop pawns use cop_pawn.glb (badge/cop inside the cars or setpiece)")

	# spike strip attaches its procedural visual on _ready
	var strip: Area3D = SpikeScript.new()
	strip.tuning = TuningScript.new()
	root.add_child(strip)
	await process_frame
	await process_frame
	var strip_tagged := _has_id(strip, "spike_strip")
	_chk(strip_tagged, "spike strip uses spike_strip.glb")
	strip.queue_free()

	# player wheel: every VehicleWheel3D carries a wheel-mesh child
	var wheels_ok := 0
	for w in main.get("car").find_children("*", "VehicleWheel3D", true, false):
		if _has_id(w, "wheel"):
			wheels_ok += 1
	_chk(wheels_ok >= 4, "all 4 physics wheels carry wheel visuals (got %d)" % wheels_ok)

	# --- buildings pass: hero rings carry building_<name>.glb instances; tier
	# B covers the rest via per-type MultiMeshes. Coverage = individual hero
	# nodes + summed MultiMesh instance_count (per-instance truth).
	var b_ids: Array = []
	var mm_instances := 0
	var individuals := 0
	var distinct := {}
	for n in main.find_children("*", "Node3D", true, false):
		var tag: String = String(n.get_meta("model_id", ""))
		if not tag.begins_with("building_") and not tag.begins_with("ck_"):
			continue
		distinct[tag] = true
		if n is MultiMeshInstance3D:
			var n_i := (n as MultiMeshInstance3D).multimesh.instance_count
			mm_instances += n_i
			b_ids.append(tag + "#%d" % n_i)
		else:
			individuals += 1
			b_ids.append(tag)
	var ring_total := 0
	var buildings_json: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/cities/tampa/buildings.json"))
	if buildings_json is Array:
		ring_total = (buildings_json as Array).size()
	var covered: int = individuals + mm_instances
	print("  [probe] individuals=%d mm_instances=%d distinct=%d ring_total=%d" % [individuals, mm_instances, distinct.size(), ring_total])
	_chk(distinct.size() >= 15,
		"city uses >=15 distinct building glbs (got %d)" % distinct.size())
	_chk(covered >= 25000,
		"building model coverage >= 25000 rings (covered %d of %d)" % [covered, ring_total])
	_chk(covered <= ring_total, "coverage is a full replacement, no phantom instances")
	_chk(distinct.size() <= 36, "building types bounded by the manifest (36)")

	# --- culling: nothing renders whole-city or through-occluders ---
	# 1) the procedural city mesh must be CHUNKED (many small MeshInstance3D
	#    with per-chunk trimesh collision), not one whole-city mesh
	var chunk_mis := 0
	for mi in main.find_children("*", "MeshInstance3D", true, false):
		if mi.get_meta("city_chunk", "") != "":
			chunk_mis += 1
	_chk(chunk_mis >= 16, "procedural city chunks for frustum culling (got %d)" % chunk_mis)
	# 2) runtime occluders: OccluderInstance3D with an ArrayOccluder3D whose
	#    triangle pairs cover the big buildings
	var occ: OccluderInstance3D = null
	for o in main.find_children("*", "OccluderInstance3D", true, false):
		occ = o
		break
	_chk(occ != null, "city bakes an OccluderInstance3D")
	var boxes := 0
	if occ != null and occ.occluder is ArrayOccluder3D:
		# 12 vertices (4 street-facing triangles) per building "box"
		boxes = int((occ.occluder as ArrayOccluder3D).vertices.size() / 12.0)
	_chk(boxes >= 300, "occluder set covers the big buildings (got %d boxes)" % boxes)

	_finish()

func _finish() -> void:
	print("ROGUE_MODELS_TEST ", "PASS" if _fails == 0 else "FAIL(%d)" % _fails)
	quit(0 if _fails == 0 else 1)

func _chk(ok: bool, label: String) -> void:
	print("  %s %s" % ["ok" if ok else "FAIL", label])
	if not ok:
		_fails += 1

func _has_id(n: Node, id: String) -> bool:
	if n == null:
		return false
	if n.get_meta("model_id", "") == id:
		return true
	for c in n.get_children():
		if _has_id(c, id):
			return true
	return false

func _ids_under(n: Node, out: Array) -> void:
	if n == null:
		return
	var tag = n.get_meta("model_id", "")
	if tag != "":
		out.append(String(tag))
	for c in n.get_children():
		_ids_under(c, out)

func _collect_ids(main: Node) -> Array:
	var out: Array = []
	_ids_under(main, out)
	return out

func _count_ids(main: Node, wanted: Array) -> int:
	var out: Array = []
	_ids_under(main, out)
	var c := 0
	for id in wanted:
		if id in out:
			c += 1
	return c

func _short(ids: Array) -> String:
	var uniq := {}
	for i in ids:
		uniq[i] = true
	return str(uniq.keys().slice(0, 8))
