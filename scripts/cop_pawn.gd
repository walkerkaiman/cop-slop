extends Node3D
## ONE skeleton cop rig (decision 8) — crudest blocky placeholder pawn; the
## asset model later swaps the mesh/animation under this same node contract:
##   set_walk(target), end_walk(), start_yank(), plus signals-free phase state.
## Bust setpiece drives every copy of this one rig; no bespoke choreography.

var walking := false
var speed := 2.2
var yank_t := -1.0          # >=0 while the yank animation plays
var _phase := 0.0

var _leg_l: MeshInstance3D
var _leg_r: MeshInstance3D
var _arm_l: MeshInstance3D
var _arm_r: MeshInstance3D
var _body: Node3D

func _ready() -> void:
	var navy := StandardMaterial3D.new()
	navy.albedo_color = Color(0.1, 0.12, 0.22)
	var tan := StandardMaterial3D.new()
	tan.albedo_color = Color(0.75, 0.6, 0.45)
	_body = Node3D.new()
	add_child(_body)
	# torso + head
	var torso := MeshInstance3D.new()
	var tb := BoxMesh.new()
	tb.size = Vector3(0.55, 0.65, 0.3)
	torso.mesh = tb
	torso.material_override = navy
	torso.position = Vector3(0, 1.05, 0)
	_body.add_child(torso)
	var head := MeshInstance3D.new()
	var hs := SphereMesh.new()
	hs.radius = 0.15
	hs.height = 0.3
	head.mesh = hs
	head.material_override = tan
	head.position = Vector3(0, 1.55, 0)
	_body.add_child(head)
	# limbs pivot from their top so they can swing
	_leg_l = _limb(Vector3(0.14, 0.72, 0), Vector3(0.16, 0.72, 0.18), navy)
	_leg_r = _limb(Vector3(-0.14, 0.72, 0), Vector3(0.16, 0.72, 0.18), navy)
	_arm_l = _limb(Vector3(0.36, 1.32, 0), Vector3(0.13, 0.6, 0.13), navy)
	_arm_r = _limb(Vector3(-0.36, 1.32, 0), Vector3(0.13, 0.6, 0.13), navy)

func _limb(pos: Vector3, size: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var pivot := Node3D.new()
	pivot.position = pos
	_body.add_child(pivot)
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = mat
	mi.position = Vector3(0, -size.y * 0.5, 0)
	pivot.add_child(mi)
	return mi

func set_walk() -> void:
	walking = true

func end_walk() -> void:
	walking = false
	_leg_l.rotation.x = 0.0
	_leg_r.rotation.x = 0.0

func start_yank() -> void:
	yank_t = 0.0

func advance(dt: float) -> void:
	_phase += dt * 7.0
	if walking:
		_leg_l.rotation.x = sin(_phase) * 0.6
		_leg_r.rotation.x = -sin(_phase) * 0.6
		_arm_l.rotation.x = -sin(_phase) * 0.45
		_arm_r.rotation.x = sin(_phase) * 0.45
		_body.position.y = absf(sin(_phase)) * 0.05
	elif yank_t >= 0.0:
		# two hard arm pumps toward the car door, then arms settle
		yank_t += dt
		var k := minf(yank_t / 1.2, 1.0)
		var pump := -1.4 * absf(sin(yank_t * PI * 2.0)) * (1.0 - k)
		_arm_l.rotation.x = pump
		_arm_r.rotation.x = pump
		if k >= 1.0:
			yank_t = -1.0
			_arm_l.rotation.x = 0.0
			_arm_r.rotation.x = 0.0
