extends Node3D
## Beer can pickups: tuning.can_count cans scattered on random road-graph
## nodes. Collecting one = payout bonus at run end (tuning.can_payout) AND
## faster police escalation; the same per-run level raises blur and speed.
##
## Can visual = procedural beer_can GLB, spun + bobbed so it reads at speed.

signal collected(count: int)

const ModelLibScript := preload("res://scripts/model_lib.gd")

var _sfx: AudioStreamPlayer

func _ready() -> void:
	var s: AudioStream = load("res://assets/audio/beer_can_open.mp3")
	if s != null:
		_sfx = AudioStreamPlayer.new()
		_sfx.stream = s
		_sfx.bus = "Master"
		_sfx.volume_db = 0.0  # owner: pickup needed to cut through engine+siren
		add_child(_sfx)

var _n := 0
var _cans: Array[Node3D] = []
var _player: Node3D = null
var _t := 0.0
var _vis_scale := 4.5
var _trigger := 6.0

func setup(graph: RefCounted, player: Node3D, count: int, vis_scale: float = 4.5, trigger_m: float = 6.0) -> void:
	_player = player
	_vis_scale = vis_scale
	_trigger = trigger_m
	# Never start a new run already drunk. Filter candidates once so even a
	# tiny map with no eligible street cannot spin forever in placement.
	var keys: Array = []
	for key in graph.nodes:
		var point: Vector3 = graph.nodes[key]
		if absf(point.y) <= 1.0 and point.distance_to(player.global_position) > trigger_m + 8.0:
			keys.append(key)
	if keys.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = int(graph.nodes.size()) * 7919
	var placed := 0
	while placed < count:
		var k: String = keys[rng.randi_range(0, keys.size() - 1)]
		var p: Vector3 = graph.nodes[k]  # (x, y=elev, z)
		var can := _make_can(rng)
		can.position = Vector3(p.x + rng.randf_range(-3.0, 3.0),
			p.y + 0.75,
			p.z + rng.randf_range(-3.0, 3.0))
		add_child(can)
		_cans.append(can)
		placed += 1
	print("[brews] placed ", placed)

func _make_can(rng: RandomNumberGenerator) -> Node3D:
	var holder := Node3D.new()
	var vis := ModelLibScript.attach(holder, "beer_can")
	if vis != null:
		vis.scale = Vector3.ONE * _vis_scale
		vis.rotation.y = rng.randf_range(0.0, TAU)
	var area := Area3D.new()
	# TALL box (suspension puts the chassis ~0.3 m up; a flat trigger misses
	# the body — same pitfall as the spike strips)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(_trigger, 3.0, _trigger)
	cs.shape = shape
	area.position.y = 1.0
	area.add_child(cs)
	area.body_entered.connect(_on_body.bind(holder))
	holder.add_child(area)
	holder.set_meta("taken", false)
	return holder

func _on_body(body: Node3D, holder: Node3D) -> void:
	if _player == null or body != _player:
		return
	if bool(holder.get_meta("taken")):
		return
	holder.set_meta("taken", true)
	holder.visible = false  # keep the node: cheap, and respawn runs reload the scene anyway
	_n += 1
	if _sfx != null and not _sfx.playing and OS.get_environment("COPSLOP_QUIET") == "":
		_sfx.play()  # PSHT — the can opens
	emit_signal("collected", _n)

func _process(dt: float) -> void:
	_t += dt
	for c in _cans:
		if not bool(c.get_meta("taken")):
			c.rotation.y += dt * 2.5
			c.position.y += sin(_t * 3.0 + c.position.x) * dt * 0.15
	if OS.has_environment("COPSLOP_DEBUG") and _player != null:
		_dbg_t += dt
		if _dbg_t > 5.0:
			_dbg_t = 0.0
			var best := INF
			for c in _cans:
				if not bool(c.get_meta("taken")):
					best = minf(best, c.position.distance_to(_player.global_position))
			print("[cans] nearest=", "%0.1f" % best, " taken=", _n)

var _dbg_t := 0.0
