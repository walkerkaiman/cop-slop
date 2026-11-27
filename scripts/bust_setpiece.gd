extends Node3D
## BUSTED rip-out setpiece (decision 8): main freezes the world, this
## timeline plays ON TOP of the freeze — pawns walk by code, not physics, so
## the frozen cops/car stay dead still. GTA rip-out: pawns bail from the two
## nearest boxed-in cops -> driver door yank -> player on foot dragged to the
## sidewalk -> standing tableau (cops around, player cuffed). The BUSTED card,
## fade and roast are main's job; this node is world-side staging only.
## ONE skeleton cop rig (cop_pawn.gd) reused for every bust type. Crudest
## blocky placeholder until the asset model supplies the rigged pawn.

const CopPawnScript := preload("res://scripts/cop_pawn.gd")

var car: Node3D
var world: Node3D
var cops: Array = []          # frozen cop bodies we rip pawns out of
var pawns: Array = []         # {"pawn": pawn, "to": post, "phase": str}
var t := 0.0
var done := false
var _player_pawn: Node3D      # the player rendered ON FOOT (blocky stand-in)
var _drag_wait := -1.0        # countdown from yank to drag
var _dragging := false
var _drag_to := Vector3.ZERO
var _dbg_probe := false

func setup(p_car: Node3D, p_cops: Array, p_world: Node3D) -> void:
	car = p_car
	cops = p_cops
	world = p_world
	_dbg_probe = OS.has_environment("COPSLOP_DEBUG")

func _physics_process(dt: float) -> void:
	t += dt
	if not done and t >= 0.4 and pawns.is_empty():
		_rip_out()
	for pw in pawns:
		_step_pawn(pw, dt)
	# yank -> beat -> drag the foot-player to the sidewalk
	if _drag_wait > 0.0:
		_drag_wait -= dt
		if _drag_wait <= 0.0:
			_dragging = true
	if _dragging and _player_pawn != null:
		var to := _drag_to - _player_pawn.global_position
		to.y = 0.0
		if to.length() < 0.5:
			_finish_tableau()
		else:
			_player_pawn.global_position += to.normalized() * minf(1.2 * dt, to.length())
			_player_pawn.rotation.y = wrapf(atan2(-to.x, -to.z) + PI * 0.0, -PI, PI)
	# failsafe tableau if a pawn walked too far to arrive in time
	if not done and t >= 12.0:
		_finish_tableau()
	for pw in pawns:
		(pw["pawn"] as Node3D).advance(dt)

func _rip_out() -> void:
	var door := _door_pos()
	var i := 0
	for c in cops:
		if not (c is Node3D):
			continue
		var cop := c as Node3D
		var right := cop.global_transform.basis.x
		var spawn := cop.global_position + right * 1.4
		spawn.y = _ground_y()
		# cops that box in are <=15 m; if a forced/odd bust picks a far cop,
		# spawn the pawn just off-camera so the walk still reads
		if spawn.distance_to(door) > 28.0:
			var dir := (spawn - door).normalized()
			spawn = door + dir * 24.0
			spawn.y = _ground_y()
		var pawn: Node3D = CopPawnScript.new()
		world.add_child(pawn)
		pawn.global_position = spawn
		pawn.rotation.y = _yaw_toward(spawn, door)
		pawn.set_walk()
		# first cop works the driver door, the rest fan behind the car
		pawns.append({"pawn": pawn, "to": door if i == 0 else _behind_pos(), "phase": "walk"})
		i += 1
		if i >= 2:
			break
	print("[setpiece] ripped %d pawns t=%.1f" % [i, t])

func _door_pos() -> Vector3:
	var left := -car.global_transform.basis.x
	return car.global_position + left * 1.9 + Vector3.UP * 0.02

func _behind_pos() -> Vector3:
	var back := car.global_transform.basis.z
	return car.global_position + back * 4.0 + Vector3.UP * 0.02

## chassis center → street level: box half-height 0.45 + wheel drop ~0.35
func _ground_y() -> float:
	return car.global_position.y - 0.8

func _yaw_toward(from: Vector3, to: Vector3) -> float:
	var d := to - from
	return atan2(-d.x, -d.z)

func _lerp_yaw(from: float, to: float, w: float) -> float:
	return from + wrapf(to - from, -PI, PI) * clampf(w, 0.0, 1.0)

func _step_pawn(pw: Dictionary, dt: float) -> void:
	if String(pw["phase"]) == "done":
		return
	var pawn: Node3D = pw["pawn"]
	var to: Vector3 = pw["to"]
	var to2 := to - pawn.global_position
	to2.y = 0.0
	if _dbg_probe and not pw.has("lastdbg"):
		pw["lastdbg"] = 0.0
	if _dbg_probe:
		pw["lastdbg"] = float(pw["lastdbg"]) - dt
		if float(pw["lastdbg"]) <= 0.0:
			pw["lastdbg"] = 2.0
			print("[setpiece dbg] phase=%s dist=%.1f pos_y=%.1f" % [String(pw["phase"]), to2.length(), pawn.global_position.y])
	if to2.length() >= 0.9:
		var step := minf(pawn.speed * dt, to2.length())
		pawn.global_position += to2.normalized() * step
		pawn.rotation.y = _lerp_yaw(pawn.rotation.y, _yaw_toward(pawn.global_position, to), dt * 6.0)
		return
	pawn.end_walk()
	pawn.rotation.y = _lerp_yaw(pawn.rotation.y, _yaw_toward(pawn.global_position, car.global_position), dt * 4.0)
	match String(pw["phase"]):
		"walk":
			pw["phase"] = "beat"
			pw["beat"] = 0.5
		"beat":
			pw["beat"] = float(pw["beat"]) - dt
			if float(pw["beat"]) <= 0.0:
				_arrive(pw)
		_:
			pass

func _arrive(pw: Dictionary) -> void:
	pw["phase"] = "done"  # once per pawn; animation state lives on the pawn
	var pawn: Node3D = pw["pawn"]
	if pw["to"].distance_to(_door_pos()) < 1.0:
		pawn.start_yank()
		_spawn_foot_player()
		_drag_wait = 1.5   # let the two arm pumps finish before the drag
		_drag_to = pawn.global_position + (pawn.global_position - _door_pos()).normalized() * 2.4
		print("[setpiece] door yank t=%.1f" % t)
	else:
		pass  # fan cop settles standing at post

func _spawn_foot_player() -> void:
	if _player_pawn != null:
		return
	var p := Node3D.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.7, 0.45, 0.3)
	var torso := MeshInstance3D.new()
	var tb := BoxMesh.new()
	tb.size = Vector3(0.5, 0.6, 0.28)
	torso.mesh = tb
	torso.material_override = mat
	torso.position = Vector3(0, 1.0, 0)
	p.add_child(torso)
	var head := MeshInstance3D.new()
	var hs := SphereMesh.new()
	hs.radius = 0.14
	hs.height = 0.28
	head.mesh = hs
	head.material_override = mat
	head.position = Vector3(0, 1.5, 0)
	p.add_child(head)
	for sx in [0.25, -0.25]:
		var lg := MeshInstance3D.new()
		var lb := BoxMesh.new()
		lb.size = Vector3(0.15, 0.7, 0.16)
		lg.mesh = lb
		lg.material_override = mat
		lg.position = Vector3(sx, 0.35, 0)
		p.add_child(lg)
	world.add_child(p)
	p.global_position = _door_pos() + Vector3(0.4, 0.0, 0.0)
	p.global_position.y = _ground_y()
	_player_pawn = p
	print("[setpiece] player on foot t=%.1f" % t)

func _finish_tableau() -> void:
	if done:
		return
	done = true
	if _player_pawn != null:
		_player_pawn.global_position = _drag_to if _drag_to != Vector3.ZERO else _door_pos() + Vector3(2.2, 0.0, 0.0)
		_player_pawn.global_position.y = _ground_y()
		for pw in pawns:
			var pawn: Node3D = pw["pawn"]
			pawn.rotation.y = _yaw_toward(pawn.global_position, _player_pawn.global_position)
	print("[setpiece] tableau set t=%.1f pawns=%d" % [t, pawns.size()])
