extends SceneTree
## Headless probe: road_graph load + A* sanity/timing (run with --script).

func _init() -> void:
	var g = preload("res://scripts/road_graph.gd").new()
	var ok: bool = g.load_json("res://data/cities/tampa/road_graph.json")
	print("load ok: ", ok, "  nodes: ", g.nodes.size())
	var fails := 0
	var total := 0
	var t0 := Time.get_ticks_msec()
	for i in 12:
		var a: String = g.random_key()
		var b: String = g.random_key()
		var p: Array = g.astar(a, b)
		if p.is_empty():
			fails += 1
		else:
			total += p.size()
			assert(p[0] == a and p[p.size() - 1] == b)
	var ms := Time.get_ticks_msec() - t0
	print("12 far A* runs: fails=", fails, " avg_path=", total / max(1, 12 - fails), " total_ms=", ms)
	# same-component random pairs must ALWAYS find a path (directed one-way
	# dead-ends are the only expected miss)
	var comps := {}
	for k in g.comp_of:
		comps[g.comp_of[k]] = true
	var comp_ids := comps.keys()
	print("components: ", comp_ids.size())
	fails = 0
	t0 = Time.get_ticks_msec()
	var big: int = -1
	var big_n := 0
	for c in comp_ids:
		if g._comp_keys[c].size() > big_n:
			big_n = g._comp_keys[c].size()
			big = c
	for i in 30:
		var a3: String = g.random_key_in(big)
		var b3: String = g.random_key_in(big)
		if g.astar(a3, b3).is_empty():
			fails += 1
	print("30 in-component A* runs (comp size ", big_n, "): fails=", fails, " ms=", Time.get_ticks_msec() - t0)
	# local runs should be fast
	t0 = Time.get_ticks_msec()
	var a2: String = g.random_key()
	var near: String = g.nearest(g.pos(a2) + Vector3(300, 0, 300))
	var p2: Array = g.astar(a2, near)
	print("local A*: path=", p2.size(), " ms=", Time.get_ticks_msec() - t0)
	quit()
