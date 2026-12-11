extends Node3D
## Loads baked city data (roads.json / buildings.json / meta.json) into meshes
## + collision with art-pass materials (decision 12). City dir on the root.

const ArtScript := preload("res://scripts/art.gd")
const ModelLibScript := preload("res://scripts/model_lib.gd")

@export_dir var city_dir := "res://data/cities/tampa"
@export var tuning: Resource
## manifest "pool" tag of the building set placed on every ring
@export var building_pool := "30a"
## real-scale placement: allowed uniform scale around the authored metres,
## and the share of the lot side the building should fill (rest = yard)
const SCALE_BAND := Vector2(0.85, 1.15)
const LOT_FILL := 0.86

var _bgrid := {}  # building bbox index: cell_key -> [AABB, ...] for palm scatter
var _palm_scene: PackedScene   # shared preload for the palm glb scatter
var island_center := Vector2.ZERO  # island disc centre (x,z metres), set by _build_ground
var island_r := 0.0                # island disc radius (metres)

func _ready() -> void:
	var meta: Dictionary = _read_json(city_dir + "/meta.json")
	if meta.is_empty():
		push_error("missing meta.json in " + city_dir)
		return
	var roads: Array = _read_json(city_dir + "/roads.json")
	var buildings: Array = _read_json(city_dir + "/buildings.json")
	if roads == null or roads.is_empty():
		push_error("missing roads.json")
		return
	if buildings == null or buildings.is_empty():
		push_error("missing buildings.json")
		return
	_build_ground(meta, roads)
	_build_roads(roads)
	_build_buildings(buildings)
	_index_buildings(buildings)
	for bi2 in buildings.size():
		(buildings[bi2] as Dictionary)["i"] = bi2
	_scatter_rooftops(buildings, _model_rings)
	_scatter_props(roads, buildings)
	_scatter_palms(roads)

func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	return JSON.parse_string(f.get_as_text())

func _t(key: String, fallback: float) -> float:
	return float(tuning.get(key)) if tuning != null else fallback

# ---------- ground ----------

func _build_ground(meta: Dictionary, roads: Array) -> void:
	# ISLAND (owner call): land is a big disc fitted to the road extent,
	# ocean ring around it — no driving into infinity. Every scatter system
	# (palms/props/brews/ramps/cops) follows the road graph, so bounding the
	# land bounds the game. Ocean keeps a collision plane at sea level: a
	# car that leaves the beach "sinks", and the existing sunk-rescue
	# (y < 0.4 for 1.5 s in main.gd / cop_car.gd) reseats it on the nearest
	# road node — the ocean is a soft wall, not a death.
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for r in roads:
		for p in r["pts"]:
			mn = mn.min(Vector2(p[0], p[2]))
			mx = mx.max(Vector2(p[0], p[2]))
	island_center = (mn + mx) * 0.5
	var pad := 70.0  # shore distance past the outermost road (owner: keep it tight)
	island_r = ((mx - mn) * 0.5).length() + pad  # compat: farthest corner
	var c3 := Vector3(island_center.x, 0.0, island_center.y)
	var ext := (mx - mn) + Vector2(pad, pad) * 2.0

	# land slab, top face exactly y=0 (baked roads sit on it at +0.06),
	# a rectangle hugging the road bbox so the shore is CLOSE to the
	# outer blocks (a disc around a rectangular city leaves ~500 m of
	# dead ocean at each cardinal edge). ground_material is world-
	# triplanar so BoxMesh UVs don't matter.
	var li := MeshInstance3D.new()
	var land := BoxMesh.new()
	land.size = Vector3(ext.x, 1.2, ext.y)
	li.mesh = land
	li.material_override = ArtScript.ground_material()
	add_child(li)
	li.global_position = c3 + Vector3.UP * -0.6

	# land collision: solid box, top flush with y=0
	var body := StaticBody3D.new()
	body.set_meta("road", true)  # land slab: never a wrecking-ball candidate
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(ext.x, 3.0, ext.y)
	cs.shape = box
	body.add_child(cs)
	add_child(body)
	body.global_position = c3 + Vector3.UP * -1.5

	# sand band: wider slab under the land lip, top flush-ish, so the
	# visible strip is grass -> sand -> turquoise sea.
	var bi := MeshInstance3D.new()
	var skirt := BoxMesh.new()
	skirt.size = Vector3(ext.x + 44.0, 1.6, ext.y + 44.0)
	bi.mesh = skirt
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(0.74, 0.66, 0.47)
	bm.roughness = 0.95
	bi.material_override = bm
	add_child(bi)
	bi.global_position = c3 + Vector3.UP * -0.81  # skirt top ~ -0.01

	# ocean: huge opaque plane + infinite collision floor at sea level.
	# Florida-turquoise so it survives the humid-horizon fog wash — a navy
	# sea at 500 m+ distance grades straight into the haze colour and
	# vanishes. Low roughness mirrors the sky without a normal map.
	var sea := PlaneMesh.new()
	sea.size = Vector2(14000.0, 14000.0)
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.02, 0.27, 0.38)
	wm.metallic = 0.0
	wm.roughness = 0.06
	var si := MeshInstance3D.new()
	si.mesh = sea
	si.material_override = wm
	add_child(si)
	si.global_position = c3 + Vector3.UP * -0.30
	var wb := StaticBody3D.new()
	wb.set_meta("road", true)  # sea floor: never a wrecking-ball candidate
	var wcs := CollisionShape3D.new()
	wcs.shape = WorldBoundaryShape3D.new()
	wb.add_child(wcs)
	add_child(wb)
	wb.global_position = c3 + Vector3.UP * -0.30

# ---------- roads ----------

func _build_roads(roads: Array) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(ArtScript.road_material())
	for r in roads:
		var pts: PackedVector3Array = []
		for p in r["pts"]:
			pts.append(Vector3(p[0], p[1] + 0.06, p[2]))  # lift slightly above ground
		var hw: float = float(r["width"]) * 0.5
		# lane paint (art.road_material) reads UV = (metres off the centreline,
		# metres along) and UV2 = (half width, whole road length)
		var total := 0.0
		for i in range(pts.size() - 1):
			total += Vector2(pts[i + 1].x - pts[i].x, pts[i + 1].z - pts[i].z).length()
		var info := Vector2(hw, total)
		var run := 0.0
		for i in range(pts.size() - 1):
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[i + 1]
			var dir := (b - a)
			dir.y = 0
			if dir.length() < 0.01:
				continue
			var n := dir.normalized().cross(Vector3.UP) * hw
			var run_b := run + dir.length()
			var quad := [[a - n, -hw, run], [b - n, -hw, run_b], [a + n, hw, run],
				[a + n, hw, run], [b - n, -hw, run_b], [b + n, hw, run_b]]
			for v in quad:
				st.set_uv(Vector2(v[1], v[2]))
				st.set_uv2(info)
				st.add_vertex(v[0])
			run = run_b
	st.generate_normals()
	var arr := st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = arr
	add_child(mi)
	# creates a StaticBody3D sibling automatically — trimesh collision so
	# elevated roads are drivable
	mi.create_trimesh_collision()
	_tag_road_colliders(mi)
	# lane paint: the same mesh again, 2 cm up, drawing only the lines
	var paint := MeshInstance3D.new()
	paint.mesh = arr
	paint.material_override = ArtScript.road_paint_material()
	paint.position.y = 0.02
	paint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(paint)

# ---------- buildings (height-classified scan materials) ----------

## ---------- WRECKING BALL capstone support (main.gd drives this) ----------
## One entry per building RING (index into buildings.json), filled while the
## city is built: the box the strike has to stand in for, and the visual the
## proxy takes over. City collision is merged per block, so a struck collider
## cannot say which building it was - the ring index (hero bodies carry it as
## meta) or the impact point against these boxes does.
var _wreck_box: Array[AABB] = []
var _wreck_mid: Array[Vector3] = []
var _wreck_hero: Array[bool] = []
var _ring_shape: Dictionary = {}  # ring -> its CollisionShape3D in the chunk compound
var _wreck_node: Array = []       # tier-A: the one GLB node that IS the building
var _wreck_mmi: Array = []        # tier-B: the MultiMeshInstance3D batch it lives in
var _wreck_idx: Array[int] = []   # tier-B: its instance index in that batch
var _wreck_xf: Array[Transform3D] = []  # tier-B: its transform in that batch
var _wreck_out := {}              # ring -> transform it was drawn at, while flying


func _build_buildings(buildings: Array) -> void:
	# stucco single-story (< 4.5 m), windowed scan (4.5..25 m — includes
	# two-story shops: Tampa median height is 5 m, so the LOW class dominates
	# street view and MUST carry windows or the city reads as empty boxes),
	# glass curtain (>= 25 m)
	var mats := [
		ArtScript.scan_material("concrete_floor_02", 4.0, Color(0.9, 0.86, 0.78)),  # < 4.5 m
		ArtScript.facade_material(),                                               # 4.5..25 m
		ArtScript.glass_material(),                                                # >= 25 m
	]
	# roofs get their own surface (per 150 m chunk below): flat concrete,
	# never facade windows (the triplanar detail layer would paint windows
	# on the roof plane)
	# ---- buildings model pass: landmark rings get art-team GLBs ----
	# classify first (area x height), cap the instance count, THEN split the
	# ring loop: landmark rings skip the merged extrusion and get a model +
	# box collision instead. Deterministic pick (seeded rng) so the city is
	# reproducible run to run.
	# 2026-12-10: building pool = the three Mesh Studio/TRELLIS.2 GLBs
	# (bungalow / gas_station / office_midrise), replacing the Kenney CityKit
	# tiles (8470591) on every ring. Real-world-authored assets: fit by ring
	# FOOTPRINT, keep the building's own proportions (no vertical stretch).
	# 2026-12-10 (v2): the pool is DATA — every manifest building whose
	# "pool" tag equals `building_pool` (default "30a": the Santa Rosa Beach
	# set from art/gen/assets.json). New buildings join by tag, no code edit.
	var bldr_entries: Dictionary = {}
	for id in ModelLibScript.ids_by_prefix("building_"):
		var be: Dictionary = ModelLibScript.entry(id)
		if String(be.get("pool", "")) == building_pool:
			bldr_entries[id] = be
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	var _fits: Array = []  # [ {id, fit_m, hm, hx, hz} ] from the building pool
	for id in bldr_entries:
		var e: Dictionary = bldr_entries[id]
		var f: Variant = e.get("fit")
		if f is Dictionary and float((f as Dictionary).get("m", 0.0)) > 0.0:
			_fits.append({"id": id, "fit_m": float((f as Dictionary)["m"]),
				"hm": float(e.get("height_m", 0.0)),
				"hx": float((e.get("size", [1.0, 1.0, 1.0]) as Array)[0]),
				"hz": float((e.get("size", [1.0, 1.0, 1.0]) as Array)[2]),
				"weight": float(e.get("weight", 1.0))})
	# ring w/l must be available for footprint-based fits
	var ring_wl: Dictionary = {}  # classified idx -> [w, l]
	var classed: Array = []
	for bi in buildings.size():
		var b: Dictionary = buildings[bi]
		var mn := Vector2(INF, INF)
		var mx := Vector2(-INF, -INF)
		for p in b["ring"]:
			mn = Vector2(minf(mn.x, p[0]), minf(mn.y, p[1]))
			mx = Vector2(maxf(mx.x, p[0]), maxf(mx.y, p[1]))
		var area := (mx.x - mn.x) * (mx.y - mn.y)
		var h: float = float(b["height"])
		var score := area * maxf(h, 1.0)
		classed.append({"i": bi, "area": area, "h": h, "mn": mn, "mx": mx, "cx": (mn.x + mx.x) * 0.5, "cz": (mn.y + mx.y) * 0.5, "score": score,
			"w": maxf(mx.x - mn.x, 0.5), "l": maxf(mx.y - mn.y, 0.5)})
	classed.sort_custom(func(a, b): return a["score"] > b["score"])
	const HERO_CAP := 1200     # tier A: individual instances (per-instance mesh LOD), shadows
	# 2026-12-10: the 30A set ships undecimated ~190k-tri masters. A MultiMesh
	# picks ONE LOD for its whole batch AABB (= nearest point -> LOD0), so tier-B
	# buildings drew at full detail: 25M prims/frame. 1200 covers the whole synth
	# city as individuals; only OSM-size cities (Tampa) still spill into tier B.
	const TIER_B_CAP := 30400  # tier B: everything else -> MultiMesh per (type, 600 m cell)
	var model_rings: Dictionary = {}  # ring index -> {id, cx, cz, mn, mx, h, hero, score, sxz, sy}
	var used := 0
	for c in classed:
		if used >= HERO_CAP + TIER_B_CAP:
			break
		if c["area"] < 12.0:
			break  # sorted desc: tiny sheds stay procedural
		if _fits.is_empty():
			break
		# Real-world-authored buildings at REAL SCALE: each asset is authored
		# in metres, so the fit `s` is clamped to a narrow band around 1.0
		# (SCALE_BAND) — a 9 m cottage never balloons into a 40 m slab. The
		# lot is building + yard: the wanted scale fills LOT_FILL of the lot
		# side, and types whose real size lands nearest that win the lot
		# (log distance, so too-big and too-small count the same).
		var w: float = float(c["w"])
		var l: float = float(c["l"])
		var ranked: Array = []
		for f in _fits:
			var s_raw: float = minf(w / maxf(float(f["hx"]), 0.1), l / maxf(float(f["hz"]), 0.1))
			var s_want: float = s_raw * LOT_FILL
			var s: float = clampf(s_want, SCALE_BAND.x, SCALE_BAND.y)
			ranked.append({"id": f["id"], "s": s, "want": s_want, "weight": f["weight"],
				"d": 10.0 * absf(log(maxf(s_want, 0.01)))})
		ranked.sort_custom(func(a, b): return a["d"] < b["d"])
		# types that would need shrinking past SCALE_BAND to fit spill over
		# the lot into the neighbours/street: drop them while any type fits
		var fitting: Array = ranked.filter(func(r): return float(r["want"]) >= SCALE_BAND.x)
		if not fitting.is_empty():
			ranked = fitting
		# weighted sample over the 8 nearest fits: peaked on the best fit but
		# keeps the whole catalog in rotation for city variety
		var pool: Array = ranked.slice(0, mini(8, ranked.size()))
		var weights: PackedFloat64Array = PackedFloat64Array()
		var wsum := 0.0
		for r in pool:
			# fit peak x the type's manifest "weight" (rarer landmarks, e.g. the beach bar)
			var wgt := float(r["weight"]) / pow(1.0 + float(r["d"]), 3.0)
			weights.append(wgt)
			wsum += wgt
		var pick_r := rng.randf() * wsum
		var idx := 0
		for i2 in pool.size():
			pick_r -= weights[i2]
			if pick_r <= 0.0:
				idx = i2
				break
		var p: Dictionary = pool[idx]
		model_rings[int(c["i"])] = {"id": p["id"], "cx": c["cx"], "cz": c["cz"],
			"mn": c["mn"], "mx": c["mx"], "h": c["h"], "hero": used < HERO_CAP,
			"score": c["score"], "sxz": float(p["s"]), "sy": float(p["s"]),
			"rot": _ring_yaw(buildings[int(c["i"])], int(c["i"]), used < HERO_CAP)}
		_model_rings[int(c["i"])] = model_rings[int(c["i"])]
		used += 1
	var _mat_dbg_counts := [0, 0, 0]
	# ---- 150 m chunks: frustum-cullable city geometry (meta city_chunk) ----
	const CHUNK := 150.0
	var col_boxes: Dictionary = {}   # chunk -> [[ring, AABB]] (model rings' solids)
	var chunk_key := func(cx: float, cz: float) -> String:
		return "%d|%d" % [int(floor(cx / CHUNK)), int(floor(cz / CHUNK))]
	for bi in buildings.size():
		var b: Dictionary = buildings[bi]
		var is_model: bool = model_rings.has(bi)
		var h: float = float(b["height"])
		var ring: PackedVector3Array = []
		var center := Vector3.ZERO
		for v in buildings[bi]["ring"]:
			center += Vector3(v[0], 0, v[1])
		center /= float(buildings[bi]["ring"].size())
		var ckey: String = chunk_key.call(center.x, center.z)
		var ccol: String = chunk_key.call(center.x / 2.5, center.z / 2.5) + "|col"
		for p in b["ring"]:
			ring.append(Vector3(p[0], float(b["base"]), p[1]))
		var n := ring.size()
		if n < 3:
			continue
		# collision pass: model rings get an HIDDEN collision-only extrusion
		# (the GLB replaces their visible walls; the chase still needs solids);
		# the few procedural-tail rings keep VISIBLE walls with collision below
		if is_model:
			# COLLIDER = the VISIBLE GLB's actual mesh bounds, not the ring:
			# kit tiles sit inset inside their footprint, so ring extrusions
			# left invisible aprons past the model. Measure each tile's mesh
			# AABB once, scale/rotate per placement — ONE BoxShape3D per
			# building inside a per-chunk static compound (see below): a box
			# names its building (meta ring) and can be switched off alone,
			# which is what lets the WRECKING BALL take exactly one lot.
			var m: Dictionary = model_rings[bi]
			var box := _model_world_box(m, bi, float(b["base"]))
			if box.has_volume():
				if not col_boxes.has(ckey):
					col_boxes[ckey] = []
				(col_boxes[ckey] as Array).append([bi, box])
			continue
		if OS.get_environment("COPSLOP_MAT_DBG") != "":
			_mat_dbg_counts[0 if h < 4.5 else (1 if h < 25.0 else 2)] += 1
		var ci := 0 if h < 4.5 else (1 if h < 25.0 else 2)
		# per-ring triangle soup (walls + roof), kept so the chunk can be
		# rebuilt WITHOUT one building when the wrecking ball takes it
		var wv := PackedVector3Array()
		var wu := PackedVector2Array()
		var d := 0.0  # perimeter distance in m -> U axis (real UVs; triplanar is off for facades)
		for i in range(n):
			var a: Vector3 = ring[i]
			var c: Vector3 = ring[(i + 1) % n]
			var el := Vector2(a.x - c.x, a.z - c.z).length()
			# wall quad with meter-space UVs: u = perimeter distance,
			# v = world height (floor lines align city-wide at base ~0)
			wu.append(Vector2(d, a.y)); wv.append(a)
			wu.append(Vector2(d + el, c.y)); wv.append(c)
			wu.append(Vector2(d, a.y + h)); wv.append(a + Vector3.UP * h)
			wu.append(Vector2(d, a.y + h)); wv.append(a + Vector3.UP * h)
			wu.append(Vector2(d + el, c.y)); wv.append(c)
			wu.append(Vector2(d + el, c.y + h)); wv.append(c + Vector3.UP * h)
			d += el
		# crude top fan (works well enough for convex-ish footprints)
		var center2 := center
		center2.y = float(b["base"]) + h
		var rv := PackedVector3Array()
		var ru := PackedVector2Array()
		for i in range(n):
			ru.append(Vector2(center2.x, center2.z)); rv.append(center2)
			ru.append(Vector2(ring[i].x, ring[i].z)); rv.append(ring[i] + Vector3.UP * h)
			ru.append(Vector2(ring[(i + 1) % n].x, ring[(i + 1) % n].z)); rv.append(ring[(i + 1) % n] + Vector3.UP * h)
		_proc_rings[bi] = {"ck": ckey, "ci": ci, "wv": wv, "wu": wu, "rv": rv, "ru": ru}
		if not _proc_chunks.has(ckey):
			_proc_chunks[ckey] = {"rings": [], "nodes": []}
		(_proc_chunks[ckey]["rings"] as Array).append(bi)
	if OS.get_environment("COPSLOP_MAT_DBG") != "":
		print("MATDBG stucco=", _mat_dbg_counts[0], " facade=", _mat_dbg_counts[1], " glass=", _mat_dbg_counts[2])
	_proc_mats = [mats[0], mats[1], mats[2],
		ArtScript.scan_material("concrete_floor_02", 6.0, Color(0.45, 0.45, 0.47))]
	for ck in _proc_chunks:
		_build_proc_chunk(ck)
	# collision-only solids: every model building keeps a solid footprint (the
	# GLB replaces the visible walls, not the chase's solid world). One static
	# body per chunk, one box per building: cheaper than the old per-chunk
	# trimesh for the solver, and a struck building's box can be disabled on
	# its own (wreck_set_solid) without opening its neighbours.
	for ckey_c in col_boxes:
		var sb := StaticBody3D.new()
		sb.name = "Solids_" + String(ckey_c).replace("|", "_")
		sb.collision_layer = 1
		sb.set_meta("building", true)
		for e in (col_boxes[ckey_c] as Array):
			var bx: AABB = e[1]
			var cs := CollisionShape3D.new()
			var shape := BoxShape3D.new()
			shape.size = bx.size
			cs.shape = shape
			cs.position = bx.get_center()
			cs.set_meta("ring", int(e[0]))
			sb.add_child(cs)
			_ring_shape[int(e[0])] = cs
		add_child(sb)
	# ---- place building GLBs: tier A heroes (individual), tier B (MultiMesh
	# per type x 600 m cell), + runtime occluders for the big ones ----
	# Occluder strategy: ONE OccluderInstance3D with an ArrayOccluder3D whose
	# triangles are the big buildings' footprint boxes (BoxOccluder3D is a
	# Resource, not a Node, so boxes get packed into the triangle soup).
	var occ := OccluderInstance3D.new()
	occ.name = "CityOccluders"
	var occ_tris := PackedVector3Array()
	var occ_idx := PackedInt32Array()
	var occ_budget := 1500
	var occ_sorted: Array = model_rings.values()
	occ_sorted.sort_custom(func(a, b): return float(a["score"]) > float(b["score"]))
	var occ_keys := {}
	for m in occ_sorted:
		if occ_keys.size() >= occ_budget:
			break
		occ_keys[model_rings.find_key(m)] = true
	var mm_groups: Dictionary = {}  # "type|cellx|cellz" -> {type, transforms}
	var heroes_placed := 0
	_wreck_box.resize(buildings.size())
	_wreck_mid.resize(buildings.size())
	_wreck_hero.resize(buildings.size())
	_wreck_node.resize(buildings.size())
	_wreck_mmi.resize(buildings.size())
	_wreck_idx.resize(buildings.size())
	_wreck_idx.fill(-1)
	_wreck_xf.resize(buildings.size())
	for k in model_rings:
		var m: Dictionary = model_rings[k]
		var w: float = float(m["mx"].x) - float(m["mn"].x)
		var l: float = float(m["mx"].y) - float(m["mn"].y)
		var cx: float = float(m["cx"])
		var cz: float = float(m["cz"])
		var base: float = float(buildings[k]["base"])
		var hgt: float = float(m["h"])
		# occluder: an indexed box (4 walls + roof) INSIDE the placed model's
		# real footprint/height — porches, eaves and awnings stick out past it
		# and open ground floors (manifest "occluder": {"y0": frac}, e.g. the
		# stilt house) start above the gap, so nothing visible gets culled
		if occ_keys.has(k):
			_occluder_box(occ_tris, occ_idx, m, base)
		if bool(m["hero"]):
			var inst: Node3D = ModelLibScript.attach(self, String(m["id"]))
			if inst == null:
				continue
			# precomputed footprint-uniform fit (building pool) from the pick
			# stage (uniform scale, no stretch); no per-instance AABB pass needed
			inst.scale = Vector3(float(m["sxz"]), float(m["sy"]), float(m["sxz"]))
			inst.position = Vector3(cx, base, cz)
			inst.rotation.y = deg_to_rad(float(m["rot"]))  # front faces the street
			_attach_far(inst, String(m["id"]))
			# art paint pass bakes real materials into the glbs -- only use the
			# category stand-in when a model ships unpainted
			if not _painted(inst):
				var mat: Material = mats[0] if hgt < 4.5 else (mats[1] if hgt < 25.0 else mats[2])
				for mi in inst.find_children("*", "MeshInstance3D", true, false):
					(mi as MeshInstance3D).material_override = mat
			# solid = this ring's box in the chunk compound (collision pass above)
			_wreck_hero[k] = true
			_wreck_node[k] = inst
			heroes_placed += 1
		else:
			# tier B: batch into a MultiMesh keyed type + 600 m cell. One
			# MMI per key frustum-culls as a block; no shadows (cost).
			var cell: int = int(floor(cx / 600.0)) * 4096 + int(floor(cz / 600.0))
			var gkey := String(m["id"]) + "|" + str(cell)
			if not mm_groups.has(gkey):
				mm_groups[gkey] = {"id": String(m["id"]), "xf": [], "keys": [], "hsum": 0.0}
			# orientation: 90-degree steps (seeded off the ring index), keep
			# the footprint within the ring bbox by using min-side scale
			var rot_y := float(m["rot"])
			# scale fitted at pick time (footprint-uniform, uniform scale)
			var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)).scaled(Vector3(float(m["sxz"]), float(m["sy"]), float(m["sxz"]))),
				Vector3(cx, base, cz))
			mm_groups[gkey]["xf"].append(xf)
			mm_groups[gkey]["keys"].append(int(k))
			mm_groups[gkey]["hsum"] += hgt
	for gkey in mm_groups:
		var g: Dictionary = mm_groups[gkey]
		var n: int = (g["xf"] as Array).size()
		if n <= 0:
			continue
		if OS.has_environment("COPSLOP_DEBUG"):
			print("[bldg] tierB group %s n=%d" % [gkey, n])
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _type_mesh(String(g["id"]))
		mm.instance_count = n
		for i in n:
			mm.set_instance_transform(i, g["xf"][i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.set_meta("model_id", g["id"])
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var avg_h: float = float(g["hsum"]) / float(n)
		# stand-in material ONLY for unpainted type meshes — an override here
		# used to paint over every tier-B building's baked PBR textures
		var tm: ArrayMesh = mm.mesh
		if tm.get_surface_count() == 0 or tm.surface_get_material(0) == null:
			mmi.material_override = mats[0] if avg_h < 4.5 else (mats[1] if avg_h < 25.0 else mats[2])
		add_child(mmi)
		# remember WHERE each of these buildings lives in the batch, so a strike
		# can blank its instance and carry the mesh away (wreck_claim_visual)
		var keys: Array = g["keys"]
		for i in n:
			var kk: int = int(keys[i])
			if kk < 0 or kk >= _wreck_mmi.size():
				continue
			_wreck_mmi[kk] = mmi
			_wreck_idx[kk] = i
			_wreck_xf[kk] = g["xf"][i]
	var mm_sum := 0
	for gkey in mm_groups:
		mm_sum += (mm_groups[gkey]["xf"] as Array).size()
	if OS.has_environment("COPSLOP_DEBUG"):
		print("[bldg] individuals=%d tierB groups=%d instances=%d occluders=%d" % [heroes_placed, mm_groups.size(), mm_sum, occ_keys.size()])
	if not occ_idx.is_empty():
		# ArrayOccluder3D needs BOTH arrays — vertices alone = zero triangles
		# (the pre-2026-12-11 occluder culled nothing)
		var arr_occ := ArrayOccluder3D.new()
		arr_occ.set_arrays(occ_tris, occ_idx)
		occ.occluder = arr_occ
		add_child(occ)

## Occluder walls must sit INSIDE what is drawn or the culler hides things
## you can see (through porches, over sloped roofs, past fenced yards). The 30A
## GLBs include their whole lot, so the box comes from the mesh-measured core
## in the manifest ("occluder", art/gen/occluder_hint.py, model-local metres);
## models without one fall back to an inset, eave-height share of the size.
const OCC_INSET := 0.5
const OCC_TOP := 0.6
const _BOX_FACES := [[0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7], [4, 5, 6, 7]]

func _occluder_box(verts: PackedVector3Array, idx: PackedInt32Array, m: Dictionary, base: float) -> void:
	var e: Dictionary = ModelLibScript.entry(String(m["id"]))
	var size: Array = e.get("size", [])
	if size.size() < 3:
		return
	var s: float = float(m["sxz"])
	var sy: float = float(m["sy"])
	var box: Dictionary = e.get("occluder", {})
	if box.is_empty():
		var hx: float = float(size[0]) * 0.5 * OCC_INSET
		var hz: float = float(size[2]) * 0.5 * OCC_INSET
		box = {"x0": -hx, "x1": hx, "z0": -hz, "z1": hz, "y0": 0.0, "y1": float(size[1]) * OCC_TOP}
	var y0: float = base + float(box["y0"]) * sy
	var y1: float = base + float(box["y1"]) * sy
	if y1 - y0 < 1.0:
		return
	var b := Basis(Vector3.UP, deg_to_rad(float(m["rot"])))
	var c := Vector3(float(m["cx"]), 0.0, float(m["cz"]))
	var x0: float = float(box["x0"]) * s
	var x1: float = float(box["x1"]) * s
	var z0: float = float(box["z0"]) * s
	var z1: float = float(box["z1"]) * s
	var v0 := verts.size()
	for y: float in [y0, y1]:
		for corner: Vector2 in [Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)]:
			verts.append(c + b * Vector3(corner.x, 0.0, corner.y) + Vector3(0.0, y, 0.0))
	for f: Array in _BOX_FACES:
		idx.append_array(PackedInt32Array([v0 + f[0], v0 + f[1], v0 + f[2], v0 + f[0], v0 + f[2], v0 + f[3]]))

## Merged single-surface mesh for a building type (cached) — MultiMesh needs
## one Mesh; the GLB scenes carry several child MeshInstances.
var _type_mesh_cache := {}

## A GLB is "painted" when the art team's baked materials are present.
static func _painted(inst: Node3D) -> bool:
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var mat := (mi as MeshInstance3D).mesh.surface_get_material(0) if \
			(mi as MeshInstance3D).mesh.get_surface_count() > 0 else null
		if mat != null:
			return true
	return false

## Distance proxy (manifest "far", art/gen/far_lod + blender/far_proxy.py)
## for undecimated masters: their UVs are too fragmented for Godot's import
## LODs to drop below ~40k tris, so each hero building carries a ~25k proxy
## child shown only past FAR_LOD_M. Hard switch (no fade): fading draws in the
## transparent pass, which the dashcam post quad never shows.
const FAR_LOD_M := 80.0    # master -> "far" proxy (~25k)
const FAR2_LOD_M := 150.0  # "far" -> "far2" proxy (~11-15k): ~50 px tall here
var _far_cache := {}

func _far_scene(id: String, tier: String = "far") -> PackedScene:
	var ck := id + "|" + tier
	if _far_cache.has(ck):
		return _far_cache[ck]
	var ps: PackedScene = null
	var rel := String(ModelLibScript.entry(id).get(tier, ""))
	if rel != "":
		var r := ResourceLoader.load("res://assets/models/" + rel)
		if r is PackedScene:
			ps = r
	_far_cache[ck] = ps
	return ps

func _set_range(root: Node, begin: float, end: float, shadow: bool) -> void:
	for g in root.find_children("*", "GeometryInstance3D", true, false):
		var gi := g as GeometryInstance3D
		gi.visibility_range_begin = begin
		gi.visibility_range_begin_margin = 4.0 if begin > 0.0 else 0.0
		gi.visibility_range_end = end
		gi.visibility_range_end_margin = 4.0 if end > 0.0 else 0.0
		# past 80 m a building's shadow is a few pixels of the far cascades,
		# but every cascade re-draws each caster — proxies don't cast
		if not shadow:
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _attach_far(inst: Node3D, id: String) -> void:
	if OS.has_environment("COPSLOP_NO_FAR_LOD"):  # A/B probe switch
		_set_range(inst, 0.0, ArtScript.draw_dist(), true)
		return
	var far := _far_scene(id, "far")
	var draw := ArtScript.draw_dist()
	if far == null:
		_set_range(inst, 0.0, draw, true)  # no proxies: just the draw distance
		return
	var far2 := _far_scene(id, "far2")
	# near: the full master draws colour only; its shadow comes from a
	# shadow-only copy of the 25k proxy (same silhouette, ~1/8 the tris in
	# each of the 4 cascades)
	_set_range(inst, 0.0, FAR_LOD_M, false)
	var fs: Node3D = far.instantiate()
	fs.name = "shadow_lod"
	inst.add_child(fs)
	_set_range(fs, 0.0, FAR_LOD_M, true)
	for g in fs.find_children("*", "GeometryInstance3D", true, false):
		(g as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	# mid: the proxy itself, still casting (art.gd SHADOW_REACH_M is 240 m)
	var f1: Node3D = far.instantiate()
	f1.name = "far_lod"
	inst.add_child(f1)
	_set_range(f1, FAR_LOD_M, FAR2_LOD_M if far2 != null else draw, true)
	if far2 != null:
		var f2: Node3D = far2.instantiate()
		f2.name = "far2_lod"
		inst.add_child(f2)
		_set_range(f2, FAR2_LOD_M, draw, false)

func _type_mesh(id: String) -> ArrayMesh:
	if _type_mesh_cache.has(id):
		return _type_mesh_cache[id]
	# tier-B batches are the far-away bulk: build them from the proxy if any
	var src: PackedScene = _far_scene(id, "far2")
	if src == null:
		src = _far_scene(id, "far")
	if src == null:
		src = ModelLibScript.scene(id)
	var inst: Node3D = src.instantiate()
	# fast path: one mesh node with no offset (Mesh Studio game copies) —
	# share the imported mesh itself so tier-B keeps the importer's LODs
	var mis: Array = inst.find_children("*", "MeshInstance3D", true, false)
	if mis.size() == 1 and _relative_xform(inst, mis[0]).is_equal_approx(Transform3D.IDENTITY) \
			and (mis[0] as MeshInstance3D).mesh is ArrayMesh:
		var shared: ArrayMesh = (mis[0] as MeshInstance3D).mesh
		_type_mesh_cache[id] = shared
		inst.free()
		return shared
	# merge per MATERIAL — kit buildings carry several (walls, roof, glass)
	# and flattening them to one surface wouldlose the look
	var by_mat: Dictionary = {}  # material -> SurfaceTool
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			var mat: Material = (mi as MeshInstance3D).get_active_material(s)
			var key: Variant = mat if mat != null else "__none"
			if not by_mat.has(key):
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				if mat != null:
					st.set_material(mat)
				by_mat[key] = st
			(by_mat[key] as SurfaceTool).append_from(mesh, s, _relative_xform(inst, mi))
	var arr := ArrayMesh.new()
	for key in by_mat:
		var sub: ArrayMesh = (by_mat[key] as SurfaceTool).commit()
		if sub == null:
			continue
		arr.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sub.surface_get_arrays(0))
		if key is Material:
			arr.surface_set_material(arr.get_surface_count() - 1, key)
	_type_mesh_cache[id] = arr
	inst.free()
	return arr

func _relative_xform(root: Node3D, n: Node3D) -> Transform3D:
	var xf := n.transform
	var p: Node = n.get_parent()
	while p != null and p != root and p is Node3D:
		xf = (p as Node3D).transform * xf
		p = p.get_parent()
	return xf

## Union AABB of every MeshInstance3D under root (instance space).
func _combined_aabb(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var a: AABB = (mi as MeshInstance3D).get_aabb()
		var xf: Transform3D = (mi as Node3D).transform
		a = xf * a
		out = a if first else out.merge(a)
		first = false
	return out

# ---------- building bbox grid (palm/collision queries) ----------

func _index_buildings(buildings: Array) -> void:
	var cell := 48.0
	for bi in buildings.size():
		var b: Dictionary = buildings[bi]
		var mn := Vector3(INF, INF, INF)
		var mx := Vector3(-INF, -INF, -INF)
		for p in b["ring"]:
			mn = mn.min(Vector3(p[0], 0.0, p[1]))
			mx = mx.max(Vector3(p[0], 0.0, p[1]))
		# what a wrecking-ball proxy has to stand in for: the VISIBLE model's box
		# where there is one (that is the box the chase drives into), otherwise
		# the ring footprint. Horizontal floor of 6 m is applied by the caller:
		# anything that thin is a face chip, not a building.
		var base := float(b["base"])
		var box: AABB
		if _model_rings.has(bi):
			box = _model_world_box(_model_rings[bi], bi, base)
		else:
			box = AABB(Vector3(mn.x, base, mn.z),
				Vector3(mx.x - mn.x, float(b["height"]), mx.z - mn.z))
		if box.has_volume():
			_wreck_box[bi] = box
			_wreck_mid[bi] = box.get_center()
		mn -= Vector3(1.6, 0, 1.6)  # setback so palms clear facades
		mx += Vector3(1.6, 0, 1.6)
		for cx in range(int(mn.x / cell), int(mx.x / cell) + 1):
			for cz in range(int(mn.z / cell), int(mx.z / cell) + 1):
				var k := cx * 100003 + cz
				if not _bgrid.has(k):
					_bgrid[k] = []
				_bgrid[k].append([mn, mx, bi])

## ---- procedural (extruded) buildings: per-chunk meshes + one trimesh body,
## rebuilt from the kept per-ring soups when a ring is taken or given back ----
var _proc_rings: Dictionary = {}   # ring -> {ck, ci, wv, wu, rv, ru}
var _proc_chunks: Dictionary = {}  # chunk -> {"rings": [ring], "nodes": [Node]}
var _proc_gone: Dictionary = {}    # ring -> true while the wrecking ball has it
var _proc_mats: Array = []         # stucco, facade, glass, roof
var _proc_dirty: Dictionary = {}   # chunks waiting for a deferred rebuild

static func _flat_mesh(v: PackedVector3Array, uv: PackedVector2Array, mat: Material,
		into: ArrayMesh = null) -> ArrayMesh:
	var nrm := PackedVector3Array()
	nrm.resize(v.size())
	var i := 0
	while i + 2 < v.size():
		# Plane(a,b,c).normal = SurfaceTool.generate_normals' convention
		var nn := Plane(v[i], v[i + 1], v[i + 2]).normal
		nrm[i] = nn
		nrm[i + 1] = nn
		nrm[i + 2] = nn
		i += 3
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_TEX_UV] = uv
	var m := into if into != null else ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(m.get_surface_count() - 1, mat)
	return m

## (Re)build one chunk's visible walls/roof + its trimesh solid, skipping any
## ring the wrecking ball currently has.
func _build_proc_chunk(ck: String) -> void:
	_proc_dirty.erase(ck)
	var st: Dictionary = _proc_chunks.get(ck, {})
	if st.is_empty():
		return
	for nd in (st["nodes"] as Array):
		if is_instance_valid(nd):
			(nd as Node).get_parent().remove_child(nd)
			(nd as Node).queue_free()
	var nodes: Array = []
	var wv: Array = [PackedVector3Array(), PackedVector3Array(), PackedVector3Array()]
	var wu: Array = [PackedVector2Array(), PackedVector2Array(), PackedVector2Array()]
	var rv := PackedVector3Array()
	var ru := PackedVector2Array()
	for r in (st["rings"] as Array):
		if _proc_gone.has(r):
			continue
		var e: Dictionary = _proc_rings[r]
		var ci := int(e["ci"])
		(wv[ci] as PackedVector3Array).append_array(e["wv"])
		(wu[ci] as PackedVector2Array).append_array(e["wu"])
		rv.append_array(e["rv"])
		ru.append_array(e["ru"])
	var faces := PackedVector3Array()
	for ci in 3:
		if (wv[ci] as PackedVector3Array).is_empty():
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = _flat_mesh(wv[ci], wu[ci], _proc_mats[ci])
		mi.set_meta("city_chunk", ck + "|" + str(ci))
		add_child(mi)
		nodes.append(mi)
		faces.append_array(wv[ci])
	if not rv.is_empty():
		var rmi := MeshInstance3D.new()
		rmi.mesh = _flat_mesh(rv, ru, _proc_mats[3])
		rmi.set_meta("city_chunk", ck + "|roof")
		add_child(rmi)
		nodes.append(rmi)
		faces.append_array(rv)
	if not faces.is_empty():
		var sb := StaticBody3D.new()
		sb.collision_layer = 1
		sb.set_meta("building", true)
		sb.set_meta("proc_chunk", ck)
		var cs := CollisionShape3D.new()
		var cps := ConcavePolygonShape3D.new()
		cps.set_faces(faces)
		cs.shape = cps
		sb.add_child(cs)
		add_child(sb)
		nodes.append(sb)
	st["nodes"] = nodes

## One procedural ring as its own mesh (walls + roof), world-space vertices.
func _proc_ring_mesh(i: int) -> MeshInstance3D:
	var e: Dictionary = _proc_rings[i]
	var m := _flat_mesh(e["wv"], e["wu"], _proc_mats[int(e["ci"])])
	_flat_mesh(e["rv"], e["ru"], _proc_mats[3], m)
	var mi := MeshInstance3D.new()
	mi.name = "WreckVisual"
	mi.mesh = m
	return mi

## Ring index a query hit names: the CollisionShape3D under (body, shape) carries
## meta "ring" for every model building (-1: not a model building's solid).
func ring_of_shape(body: Object, shape_idx: int) -> int:
	if body == null or not (body is CollisionObject3D) or shape_idx < 0:
		return -1
	var co := body as CollisionObject3D
	var owner_id := co.shape_find_owner(shape_idx)
	var o: Object = co.shape_owner_get_owner(owner_id)
	if o != null and o is Node and (o as Node).has_meta("ring"):
		return int((o as Node).get_meta("ring"))
	return -1

## Switch one building's solid on/off (wrecking ball: the lot is airborne).
## Returns false when the ring has no box of its own (procedural tail walls).
func wreck_set_solid(i: int, solid: bool) -> bool:
	if _proc_rings.has(i):
		# extruded building: its walls + roof leave the chunk (mesh AND solid).
		# The trimesh can't lose one building in place, so the chunk body goes
		# dark THIS step (layer 0 — nothing in it collides for one frame) and
		# the chunk is rebuilt without the ring right after the physics flush.
		var ck := String(_proc_rings[i]["ck"])
		if solid == (not _proc_gone.has(i)):
			return true
		if solid:
			_proc_gone.erase(i)
		else:
			_proc_gone[i] = true
			for nd in (_proc_chunks[ck]["nodes"] as Array):
				if nd is StaticBody3D and is_instance_valid(nd):
					(nd as StaticBody3D).collision_layer = 0
		if not _proc_dirty.has(ck):
			_proc_dirty[ck] = true
			_build_proc_chunk.call_deferred(ck)
		return true
	var cs: CollisionShape3D = _ring_shape.get(i) as CollisionShape3D
	if cs == null or not is_instance_valid(cs):
		return false
	cs.set_deferred("disabled", not solid)
	return true

func has_solid(i: int) -> bool:
	return _ring_shape.has(i) or _proc_rings.has(i)

## Ring index of the building nearest a world point (-1 if none within max_d).
## A struck collider is usually a per-block MERGED trimesh shared by dozens of
## buildings, so the collider cannot name the building; the impact point can.
func wreck_ring_at(at: Vector3, max_d: float = 45.0) -> int:
	var cx := int(floor(at.x / 48.0))
	var cz := int(floor(at.z / 48.0))
	var best := -1
	var best_d := max_d
	for ix in range(cx - 1, cx + 2):
		for iz in range(cz - 1, cz + 2):
			for bb in (_bgrid.get(ix * 100003 + iz, []) as Array):
				var i := int(bb[2])
				if i < 0 or i >= _wreck_box.size() or not _wreck_box[i].has_volume():
					continue
				if _proc_gone.has(i):
					continue  # already flying: name the building still standing
				var d := _wreck_box[i].get_center().distance_to(at)
				if _wreck_box[i].has_point(at):
					d *= 0.25  # the car is IN this footprint: it is the one
				if d < best_d:
					best_d = d
					best = i
	return best

## World AABB a ring's collision covers (empty AABB when unknown).
func wreck_box(i: int) -> AABB:
	if i < 0 or i >= _wreck_box.size():
		return AABB()
	return _wreck_box[i]

## Hand the struck building's VISUAL to the wreck proxy, so what flies is the
## building and not a box shaped like it. Tier-A heroes are one GLB node: it is
## reparented. Tier-B live in a per-cell MultiMesh: their instance is blanked
## (zero basis) and a MeshInstance3D of the same mesh is handed over. Baked
## merged buildings have nothing to detach: the proxy flies as plain concrete.
func wreck_claim_visual(i: int) -> Node3D:
	if _proc_rings.has(i):
		# its walls already left the chunk (wreck_set_solid); fly a copy
		return _proc_ring_mesh(i) if _proc_gone.has(i) else null
	if i < 0 or i >= _wreck_node.size():
		return null
	if bool(_wreck_hero[i]):
		var n: Node3D = _wreck_node[i] as Node3D
		if n == null or not is_instance_valid(n) or n.get_parent() == null:
			return null
		_wreck_out[i] = n.global_transform
		_wreck_node[i] = null
		n.get_parent().remove_child(n)
		return n
	var mmi: MultiMeshInstance3D = _wreck_mmi[i] as MultiMeshInstance3D
	if mmi == null or not is_instance_valid(mmi) or mmi.multimesh == null:
		return null
	var idx := int(_wreck_idx[i])
	if idx < 0 or idx >= mmi.multimesh.instance_count:
		return null
	var mi := MeshInstance3D.new()
	mi.name = "WreckVisual"
	mi.mesh = mmi.multimesh.mesh
	mi.material_override = mmi.material_override
	mi.transform = _wreck_xf[i]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.multimesh.set_instance_transform(idx, Transform3D())  # zero basis: gone
	return mi

## Put the visual back when the proxy goes to the pool (the building stands).
func wreck_restore_visual(i: int, vis: Node3D) -> void:
	if _proc_rings.has(i):
		# the chunk rebuild (wreck_set_solid true) puts the walls back
		if vis != null and is_instance_valid(vis):
			if vis.get_parent() != null:
				vis.get_parent().remove_child(vis)
			vis.queue_free()
		return
	if i < 0 or i >= _wreck_node.size() or vis == null or not is_instance_valid(vis):
		return
	if bool(_wreck_hero[i]):
		if is_instance_valid(_wreck_node[i]):
			return  # something else already stands there
		add_child(vis)
		if _wreck_out.has(i):
			(vis as Node3D).global_transform = _wreck_out[i]
		_wreck_node[i] = vis
		_wreck_out.erase(i)
		return
	var mmi: MultiMeshInstance3D = _wreck_mmi[i] as MultiMeshInstance3D
	if mmi != null and is_instance_valid(mmi) and mmi.multimesh != null \
		and int(_wreck_idx[i]) >= 0 and int(_wreck_idx[i]) < mmi.multimesh.instance_count:
		mmi.multimesh.set_instance_transform(int(_wreck_idx[i]), _wreck_xf[i])
	if vis.get_parent() != null:
		vis.get_parent().remove_child(vis)
	vis.queue_free()

func _blocked(p: Vector3) -> bool:
	var k := int(p.x / 48.0) * 100003 + int(p.z / 48.0)
	var boxes: Array = _bgrid.get(k, [])
	for bb in boxes:
		if p.x > bb[0].x and p.x < bb[1].x and p.z > bb[0].z and p.z < bb[1].z:
			return true
	return false

# ---------- rooftop scatter (decision 12: highest-yield trick for chase cam) ----------

## kit-model rings (keyed by ring index) — their visual height comes from the
## kit tile fit, so ring-data roof scatter must skip them
var _model_rings: Dictionary = {}

## Measured local mesh AABB per tile id (collision matches visible geometry).
var _tile_aabb: Dictionary = {}

func _measure_tile(id: String) -> AABB:
	if _tile_aabb.has(id):
		return _tile_aabb[id]
	var probe := Node3D.new()
	add_child(probe)
	var inst := ModelLibScript.attach(probe, id)
	var aabb := AABB()
	var first := true
	if inst != null:
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			var mm := mi as MeshInstance3D
			if mm.mesh == null:
				continue
			# accumulated local transform from the mesh up to (excluding) probe
			var xf := mm.transform
			var p: Node = mm.get_parent()
			while p != null and p != probe:
				xf = (p as Node3D).transform * xf
				p = p.get_parent()
			var a := xf * mm.mesh.get_aabb()
			if first:
				aabb = a
				first = false
			else:
				aabb = aabb.merge(a)
	inst.queue_free()
	probe.queue_free()
	_tile_aabb[id] = aabb
	if aabb.has_volume():
		print("[collider] tile %s mesh %s" % [id, aabb])
	return aabb

## World-space AABB of the visible model for ring entry m: tile mesh bounds
## scaled (sxz, sy, sxz), rotated by the tierB 90-degree step, at the ring.
## create_trimesh_collision() hands back nothing, so find the body it just made
## (it lands as a child of the mesh instance) and mark it: the wrecking-ball
## capstone needs to tell a building hit from a palm/prop hit without walking
## the tree in the middle of a crash.
static func _tag_building_colliders(host: Node) -> void:
	for c in host.get_children():
		if c is StaticBody3D and not c.has_meta("building"):
			c.set_meta("building", true)


## Same for the road trimesh: the WRECKING BALL yeets anything it hits hard, and
## the ground, the sea and the road network must never be candidates.
static func _tag_road_colliders(host: Node) -> void:
	for c in host.get_children():
		if c is StaticBody3D and not c.has_meta("road"):
			c.set_meta("road", true)


## Placement yaw (degrees, 90-degree steps) for ring k: the city data's
## optional per-ring "yaw" (gen_city faces each lot's front at its street),
## else the legacy default — heroes unrotated, tier-B seeded off the index.
static func _ring_yaw(b: Dictionary, k: int, hero: bool) -> float:
	if b.has("yaw"):
		return float(b["yaw"])
	return 0.0 if hero else float(90 * ((k * 7) % 4))


func _model_world_box(m: Dictionary, k: int, base: float) -> AABB:
	var local: AABB = _measure_tile(String(m["id"]))
	var sxz := float(m["sxz"])
	var sy := float(m["sy"])
	var lo := Vector3(local.position.x * sxz, local.position.y * sy, local.position.z * sxz)
	var hi := Vector3(local.end.x * sxz, local.end.y * sy, local.end.z * sxz)
	if true:
		# placements rotate in 90-degree steps about Y (m.rot): the box stays
		# axis-aligned, but which XZ corner is which changes — min/max the
		# four rotated corners instead of hand-mapping signs
		var rot := float(m.get("rot", 0.0))
		if rot != 0.0:
			var r := Basis(Vector3.UP, deg_to_rad(rot))
			var pts := [
				r * Vector3(lo.x, 0.0, lo.z),
				r * Vector3(hi.x, 0.0, lo.z),
				r * Vector3(hi.x, 0.0, hi.z),
				r * Vector3(lo.x, 0.0, hi.z),
			]
			lo = Vector3(pts[0].x, lo.y, pts[0].z)
			hi = Vector3(pts[0].x, hi.y, pts[0].z)
			for p in pts:
				lo = Vector3(minf(lo.x, p.x), lo.y, minf(lo.z, p.z))
				hi = Vector3(maxf(hi.x, p.x), hi.y, maxf(hi.z, p.z))
	var cx := float(m["cx"])
	var cz := float(m["cz"])
	var origin := Vector3(cx + lo.x, base + lo.y, cz + lo.z)
	return AABB(origin, hi - lo)

func _scatter_rooftops(buildings: Array, skip: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261127
	var box_xform := Transform3D()
	var mm := MultiMeshInstance3D.new()
	var mmm := MultiMesh.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.6, 0.9, 1.2)
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.42, 0.44, 0.46)
	metal.metallic = 0.4
	metal.roughness = 0.6
	bm.material = metal
	mmm.mesh = bm
	mmm.transform_format = MultiMesh.TRANSFORM_3D
	mmm.instance_count = 0
	var xf: Array[Transform3D] = []
	# bias to buildings within 900 m of the chase spawn first (chase mostly
	# roams the near grid; distant props rarely land in frame)
	var near_list: Array = []
	var far_list: Array = []
	for b in buildings:
		var r0: Array = b["ring"]
		if r0.is_empty():
			continue
		var c0 := Vector3(r0[0][0], 0.0, r0[0][1])
		if c0.length() < 900.0:
			near_list.append(b)
		else:
			far_list.append(b)
	for b in (near_list + far_list):
		if skip.has(int(b["i"])):
			continue  # kit-model ring: its roof height differs from the ring data
		var h := float(b["height"])
		if h < 6.0:
			continue
		var ring: PackedVector3Array = []
		for p in b["ring"]:
			ring.append(Vector3(p[0], h + float(b["base"]), p[1]))
		if ring.size() < 4:
			continue
		var c := Vector3.ZERO
		for v in ring:
			c += v
		c /= ring.size()
		var nprops := 1 + rng.randi() % 3
		var idx := ring.size()
		var start := rng.randi() % idx
		for j in range(nprops):
			var v: Vector3 = ring[(start + j * maxi(1, idx / nprops)) % idx]
			var p := v.lerp(c, 0.18)  # pulled in from the parapet edge
			var sc := 0.7 + rng.randf() * 0.9
			box_xform = Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * sc), p)
			xf.append(box_xform)
			if xf.size() >= 2500:
				break
		if xf.size() >= 2500:
			break
	mm.multimesh = mmm
	add_child(mm)
	mm.multimesh.instance_count = xf.size()
	for i in range(xf.size()):
		mm.multimesh.set_instance_transform(i, xf[i])

# ---------- street + sidewalk + rooftop props (art pass, COSMETIC) ----------
## Sparse scatter along the existing road graph. No collisions on these props in
## this pass — they are pure visual fill. Total instances kept well under ~250;
## shared preloaded scenes are instantiated repeatedly.
var _prop_preloads: Dictionary = {}
const PROP_DRAW_M := 250.0

func _prop_scene(id: String) -> PackedScene:
	if not _prop_preloads.has(id):
		_prop_preloads[id] = ModelLibScript.scene(id)
	return _prop_preloads[id] as PackedScene

func _spawn_prop(id: String, pos: Vector3) -> bool:
	var sc := _prop_scene(id)
	if sc == null:
		return false
	var m: Node3D = sc.instantiate()
	if m == null:
		return false
	add_child(m)
	m.set_meta("model_id", id)
	m.global_position = pos
	# street furniture is a few px past PROP_DRAW_M: stop drawing it there
	_set_range(m, 0.0, minf(PROP_DRAW_M, ArtScript.draw_dist()), true)
	return true

func _scatter_props(roads: Array, buildings: Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4917
	var total := 0

	# street_light + traffic_signal along major-road edges, alternating type and
	# side, ~90 m apart. Budgeted so it never starves the sidewalk/roof passes.
	total += _scatter_along(roads, rng, ["street_light", "traffic_signal"],
		90.0, 48.0, 1.8)

	# low-density sidewalk props: fire_hydrant/dumpster/traffic_cone/jersey_barrier/
	# stop_sign, ~130 m apart, off the curb line (jersey barriers sit on the road).
	var _sidewalk: Array = ["fire_hydrant", "dumpster", "traffic_cone",
		"jersey_barrier", "stop_sign"]
	total += _scatter_along(roads, rng, _sidewalk, 130.0, 55.0, 2.0)

	# rooftop plant: NONE — owner call. The kit GLB rooflines don't match the
	# ring data cleanly (hvac/water tanks floated, then the vents did too),
	# and the buildings' own rooftop detail reads fine on its own.
	var _roof: Array = []
	var near_list: Array = []
	if _roof.is_empty():
		return  # nothing left to place on roofs
	for b in buildings:
		var r0: Array = b["ring"]
		if r0.is_empty():
			continue
		var c0 := Vector3(r0[0][0], 0.0, r0[0][1])
		if c0.length() < 900.0:
			near_list.append(b)
	for b in near_list:
		if total >= 250:
			return
		var h: float = float(b["height"])
		# kit-model buildings: use the MEASURED mesh top, not the ring height
		# (the visible GLB roof is where the prop has to sit)
		if _model_rings.has(int(b["i"])):
			h = _model_world_box(_model_rings[int(b["i"])], int(b["i"]), float(b["base"])).end.y
		if h < 8.0:
			continue
		var ring: PackedVector3Array = []
		for p in b["ring"]:
			ring.append(Vector3(p[0], h + float(b["base"]), p[1]))
		if ring.size() < 4:
			continue
		var c := Vector3.ZERO
		for v in ring:
			c += v
		c /= ring.size()
		var nprops := 1 + rng.randi() % 2
		var idx := ring.size()
		var start := rng.randi() % idx
		for j in range(nprops):
			if total >= 250:
				return
			var v: Vector3 = ring[(start + j * maxi(1, idx / nprops)) % idx]
			var p := v.lerp(c, 0.25)
			var rid: String = _roof[int(rng.randi() % _roof.size())]
			if _spawn_prop(rid, p + Vector3.UP * (0.3 + rng.randf() * 0.4)):
				total += 1

	if OS.has_environment("COPSLOP_DEBUG"):
		print("[art] props street+sidewalk+roof total=", total)

## Spawn up to `budget` instances of the given prop kinds along major-road edges,
## spacing them ~`spacing` m apart and dropping them `off` metres off the curb.
## Returns how many were placed. Self-limiting (never exits the caller), so each
## category in _scatter_props runs even after an earlier one fills its budget.
func _scatter_along(roads: Array, rng: RandomNumberGenerator, kinds: Array,
		spacing: float, budget: float, off: float) -> int:
	var added := 0
	for r in roads:
		if float(added) >= budget:
			break
		var cls := String(r["cls"])
		if cls not in ["primary", "secondary", "motorway", "trunk", "tertiary"]:
			continue
		var pts: PackedVector3Array = []
		for p in r["pts"]:
			pts.append(Vector3(p[0], 0.0, p[2]))
		var hw := float(r["width"]) * 0.5
		for i in range(pts.size() - 1):
			if float(added) >= budget:
				break
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[i + 1]
			var seg := (b - a)
			var L := seg.length()
			if L < spacing * 0.5:
				continue
			seg = seg.normalized()
			var side := seg.cross(Vector3.UP)
			var nsteps := int(L / spacing)
			for s in range(1, nsteps + 1):
				if float(added) >= budget:
					break
				var t := float(s) * spacing + rng.randf() * spacing * 0.4
				if t >= L:
					break
				var pid: String = kinds[int(rng.randi() % kinds.size())]
				# jersey barriers hug the road; the rest step onto the sidewalk
				var side_off := (off - 1.2) if pid == "jersey_barrier" else off
				if _spawn_prop(pid, a + seg * t + side * side_off):
					added += 1
	return added

# ---------- destructible palms (decision 12: median-climp comedy) ----------

func _palm_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# trunk: 8-sided tapered cylinder, slight lean
	var trunk := StandardMaterial3D.new()
	trunk.albedo_color = Color(0.35, 0.26, 0.18)
	trunk.roughness = 0.9
	st.set_material(trunk)
	var h := 4.6
	var segs := 6
	for s in range(segs):
		var y0 := h * float(s) / segs
		var y1 := h * float(s + 1) / segs
		var r0 := lerpf(0.22, 0.11, float(s) / segs)
		var r1 := lerpf(0.22, 0.11, float(s + 1) / segs)
		var lean0 := 0.25 * pow(float(s) / segs, 2.0)
		var lean1 := 0.25 * pow(float(s + 1) / segs, 2.0)
		for i in range(8):
			var a0 := TAU * float(i) / 8.0
			var a1 := TAU * float(i + 1) / 8.0
			var p00 := Vector3(cos(a0) * r0, y0, sin(a0) * r0) + Vector3(lean0, 0, 0)
			var p01 := Vector3(cos(a1) * r0, y0, sin(a1) * r0) + Vector3(lean0, 0, 0)
			var p10 := Vector3(cos(a0) * r1, y1, sin(a0) * r1) + Vector3(lean1, 0, 0)
			var p11 := Vector3(cos(a1) * r1, y1, sin(a1) * r1) + Vector3(lean1, 0, 0)
			st.add_vertex(p00); st.add_vertex(p10); st.add_vertex(p01)
			st.add_vertex(p01); st.add_vertex(p10); st.add_vertex(p11)
	st.generate_normals()
	var am := ArrayMesh.new()
	st.commit(am)
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	# fronds: 7 drooping blades from the crown
	var frond := StandardMaterial3D.new()
	frond.albedo_color = Color(0.13, 0.3, 0.1)
	frond.roughness = 0.75
	frond.cull_mode = StandardMaterial3D.CULL_DISABLED
	st2.set_material(frond)
	var top := Vector3(0.25, h, 0)
	for f in range(7):
		var ang := TAU * float(f) / 7.0 + 0.4
		var d := Vector3(cos(ang), 0.0, sin(ang))
		var w := Vector3(-sin(ang), 0.0, cos(ang)) * 0.16
		var tip := top + d * 2.1 + Vector3.UP * 0.35 + Vector3.DOWN * 0.95
		var midp := top + d * 1.05 + Vector3.UP * 0.5
		st2.add_vertex(top - w * 0.4); st2.add_vertex(midp - w); st2.add_vertex(midp + w)
		st2.add_vertex(top - w * 0.4); st2.add_vertex(midp + w); st2.add_vertex(top + w * 0.4)
		st2.add_vertex(midp - w); st2.add_vertex(tip - w * 0.2); st2.add_vertex(tip + w * 0.2)
		st2.add_vertex(midp - w); st2.add_vertex(tip + w * 0.2); st2.add_vertex(midp + w)
	st2.generate_normals()
	st2.commit(am)
	return am

func _scatter_palms(roads: Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 770313
	# candidates: wide-road edges + motorway medians
	var cand: Array[Vector3] = []
	for r in roads:
		var cls := String(r["cls"])
		if cls not in ["primary", "secondary", "motorway", "trunk", "tertiary"]:
			continue
		var pts: PackedVector3Array = []
		for p in r["pts"]:
			pts.append(Vector3(p[0], 0.0, p[2]))
		var hw := float(r["width"]) * 0.5
		var acc := rng.randf() * 18.0
		for i in range(pts.size() - 1):
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[i + 1]
			var seg := b - a
			var L := seg.length()
			if L < 4.0:
				continue
			seg = seg.normalized()
			var side := seg.cross(Vector3.UP) * (hw + 2.2)
			var t := fmod(acc, L)
			while t < L:
				var p := a + seg * t
				if cls == "motorway" and rng.randf() < 0.5:
					p = a + seg * t + seg.cross(Vector3.UP) * 0.8  # median
				cand.append(p)
				t += 16.0 + rng.randf() * 10.0
			acc = t - L
	if cand.is_empty():
		return
	# deterministic shuffle; bias ~half the budget to within 900 m of the
	# chase spawn (bake origin) so the opening chase actually drives past palms
	var near: Array[Vector3] = []
	var far: Array[Vector3] = []
	for p in cand:
		if p.length() < 900.0:
			near.append(p)
		else:
			far.append(p)
	# Art pass: the procedural palm ArrayMesh is replaced by prop/palm_tree.glb.
	# Group, destructibility and collision (CylinderShape3D) stay identical. A
	# single preloaded scene is instantiated per palm (bounded to `limit`).
	if _palm_scene == null:
		_palm_scene = ModelLibScript.scene("palm_tree")
	var shape := CylinderShape3D.new()
	shape.radius = 0.2
	shape.height = 4.6
	var placed := 0
	var limit := int(_t("palms_max", 420.0))
	# interleave: shuffle both, take up to half the budget from near-spawn first
	var picks: Array[Vector3] = []
	for arr in [near, far]:
		for i in range(arr.size() - 1, 0, -1):
			var j := rng.randi() % (i + 1)
			var tmp: Vector3 = arr[i]; arr[i] = arr[j]; arr[j] = tmp
	for i in range(maxi(near.size(), far.size())):
		if i < near.size() and picks.size() < limit / 2:
			picks.append(near[i])
		elif i < far.size():
			picks.append(far[i])
		if picks.size() >= limit:
			break
	for p in picks:
		if placed >= limit:
			break
		if _blocked(p):
			continue
		var rb := RigidBody3D.new()
		rb.mass = 90.0
		rb.freeze = true          # planted; unfreezes on a real hit
		rb.can_sleep = true
		rb.contact_monitor = true
		rb.max_contacts_reported = 4
		rb.add_to_group("palm")
		if _palm_scene != null:
			var pvis: Node3D = _palm_scene.instantiate()
			if pvis != null:
				pvis.set_meta("model_id", "palm_tree")
			rb.add_child(pvis)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.position = Vector3(0, 2.3, 0)
		rb.add_child(cs)
		rb.body_entered.connect(func(b: Node3D) -> void:
			# linear_velocity, not "velocity": RigidBody3D has no velocity property,
			# and an invalid index here threw on EVERY palm hit - which is why none
			# of them came off their roots. Now a hard hit plants it on the ground.
			var v: Vector3 = (b as RigidBody3D).linear_velocity if b is RigidBody3D else Vector3.ZERO
			if v.length() > 7.0 and rb.freeze:
				rb.freeze = false  # climp: the palm goes down mid-chase
		)
		add_child(rb)
		rb.global_position = p
		rb.rotate_y(rng.randf() * TAU)
		var s := 0.85 + rng.randf() * 0.4
		rb.scale = Vector3.ONE * s
		placed += 1
	if OS.has_environment("COPSLOP_DEBUG"):
		print("[art] palms cand=%d placed=%d" % [cand.size(), placed])
		var cnt := 0
		for ch in get_children():
			if ch is RigidBody3D and cnt < 8:
				print("[art] palm at ", ch.global_position)
				cnt += 1
