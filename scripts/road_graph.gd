extends RefCounted
## Baked OSM road graph + A* with travel-time cost (decision 6: no navmesh).
## Node keys are the bake's spatial keys; values are world Vector3 (x, up, z).

var nodes := {}          # key -> Vector3
var adj := {}            # key -> Array[ {to: String, cost: float, speed: float} ]
var _keys: PackedStringArray = []
var _pts: PackedVector3Array = []
var max_speed := 12.0
# weakly-connected component ids: the Tampa graph has 85 components (two big
# islands + parking-lot crumbs); spawn/target selection must be component-aware
var comp_of := {}        # key -> int
var _comp_keys := {}     # comp id -> PackedStringArray
var _weak := {}          # key -> Array[String] undirected adjacency (comp BFS)


func load_json(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var g: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if g == null or not (g is Dictionary):
		return false
	nodes.clear()
	adj.clear()
	_keys.clear()
	_pts.clear()
	for key in g["nodes"]:
		var n: Array = g["nodes"][key]
		var p := Vector3(n[0], n[2], n[1])  # bake stores (x, depth, elevation)
		nodes[key] = p
		adj[key] = []
		_keys.append(key)
		_pts.append(p)
	for e in g["edges"]:
		var pair: Array = e[0]
		var attr: Dictionary = e[1]
		var a: String = pair[0]
		var b: String = pair[1]
		if not adj.has(a) or not adj.has(b):
			continue
		var spd := float(attr.get("speed_ms", 11.2))
		if spd < 2.0:
			spd = 11.2
		var ln := float(attr.get("len", 50.0))
		var cost := ln / spd
		adj[a].append({"to": b, "cost": cost, "speed": spd})
		if not bool(attr.get("one_way", false)):
			adj[b].append({"to": a, "cost": cost, "speed": spd})
		if not _weak.has(a):
			_weak[a] = []
		if not _weak.has(b):
			_weak[b] = []
		_weak[a].append(b)
		_weak[b].append(a)
		if spd > max_speed:
			max_speed = spd
	_build_components()
	return true


func _build_components() -> void:
	comp_of.clear()
	_comp_keys.clear()
	var cid := 0
	for start in nodes:
		if comp_of.has(start):
			continue
		var stack: Array = [start]
		var bucket := PackedStringArray()
		while not stack.is_empty():
			var k: String = stack.pop_back()
			if comp_of.has(k):
				continue
			comp_of[k] = cid
			bucket.append(k)
			for nk: String in _weak.get(k, []):
				if not comp_of.has(nk):
					stack.append(nk)
		_comp_keys[cid] = bucket
		cid += 1


func random_key_in(comp: int) -> String:
	var bucket: PackedStringArray = _comp_keys.get(comp, PackedStringArray())
	if bucket.is_empty():
		return ""
	return bucket[randi() % bucket.size()]


func pos(key: String) -> Vector3:
	return nodes.get(key, Vector3.ZERO)


func random_key() -> String:
	if _keys.is_empty():
		return ""
	return _keys[randi() % _keys.size()]


## Nearest graph node to pos; z_pref strongly prefers same elevation layer
## (bridges/tunnels). z_pref = 1e9 disables the layer bias.
func nearest(p: Vector3, z_pref: float = 1e9) -> String:
	var best := ""
	var bd := 1e18
	for i in _pts.size():
		var n: Vector3 = _pts[i]
		var dx: float = n.x - p.x
		var dz: float = n.z - p.z
		var d: float = dx * dx + dz * dz
		if z_pref < 1e8 and absf(n.y - z_pref) > 2.5:
			d += 4.0e6
		if d < bd:
			bd = d
			best = _keys[i]
	return best


## A* over travel time. Returns array of node keys [from..to] or [].
func astar(from_k: String, to_k: String, iter_cap: int = 12000) -> Array:
	if from_k == "" or to_k == "" or not nodes.has(from_k) or not nodes.has(to_k):
		return []
	if from_k == to_k:
		return [from_k]
	var goal: Vector3 = nodes[to_k]
	var gscore := {from_k: 0.0}
	var came := {}
	var closed := {}
	var heap: Array = []  # flat [cost, key, ...] min-heap
	_hpush(heap, _heur(nodes[from_k], goal), from_k)
	var iters := 0
	while not heap.is_empty():
		iters += 1
		if iters > iter_cap:
			return []
		var top := _hpop(heap)
		var cur_k: String = top[1]
		if closed.has(cur_k):
			continue
		if cur_k == to_k:
			var out: Array = [cur_k]
			while came.has(cur_k):
				cur_k = came[cur_k]
				out.push_front(cur_k)
			return out
		closed[cur_k] = true
		var cg: float = gscore[cur_k]
		for e in adj[cur_k]:
			var nk: String = e["to"]
			if closed.has(nk):
				continue
			var ng: float = cg + float(e["cost"])
			if ng < float(gscore.get(nk, 1e18)):
				gscore[nk] = ng
				came[nk] = cur_k
				_hpush(heap, ng + _heur(nodes[nk], goal), nk)
	return []


func _heur(p: Vector3, goal: Vector3) -> float:
	var dx := p.x - goal.x
	var dz := p.z - goal.z
	return sqrt(dx * dx + dz * dz) / max_speed


static func _hpush(heap: Array, cost: float, key: String) -> void:
	heap.append(cost)
	heap.append(key)
	var i := (heap.size() / 2) - 1
	while i > 0:
		var p := (i - 1) / 2
		if float(heap[p * 2]) <= float(heap[i * 2]):
			break
		var pc: float = heap[p * 2]
		var pk: String = heap[p * 2 + 1]
		heap[p * 2] = heap[i * 2]
		heap[p * 2 + 1] = heap[i * 2 + 1]
		heap[i * 2] = pc
		heap[i * 2 + 1] = pk
		i = p


static func _hpop(heap: Array) -> Array:
	var n := heap.size() / 2
	var top := [heap[0], heap[1]]
	var lc: float = heap[(n - 1) * 2]
	var lk: String = heap[(n - 1) * 2 + 1]
	heap.resize((n - 1) * 2)
	if heap.is_empty():
		return top
	heap[0] = lc
	heap[1] = lk
	var i := 0
	var m := heap.size() / 2
	while true:
		var l := i * 2 + 1
		var r := i * 2 + 2
		var s := i
		if l < m and float(heap[l * 2]) < float(heap[s * 2]):
			s = l
		if r < m and float(heap[r * 2]) < float(heap[s * 2]):
			s = r
		if s == i:
			break
		var sc: float = heap[s * 2]
		var sk: String = heap[s * 2 + 1]
		heap[s * 2] = heap[i * 2]
		heap[s * 2 + 1] = heap[i * 2 + 1]
		heap[i * 2] = sc
		heap[i * 2 + 1] = sk
		i = s
	return top
