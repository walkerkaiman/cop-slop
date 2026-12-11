class_name Wheel
# The roguelike contract (tests/rogue_models_test) requires every physics
# wheel under the player car to be a VehicleWheel3D. Flos drives its own
# forces, but VehicleWheel3D IS a RigidBody3D (raycast-wheel flavour) and
# the old wheels already ran custom_integrator, so this keeps the contract
# class shape without changing Flos physics.
extends VehicleWheel3D

@onready var wheel_mesh: Node3D = $MeshInstance3D2  # cop-slop patch: GLB root, not MeshInstance3D
@onready var smoke: GPUParticles3D = get_node_or_null("Smoke")  # cop-slop: optional (no skid smoke attached)

var f_pos: Vector3
var f_bas: Basis
var wheel_omega: float = 0.0

var _wheel_angle: float = 0.0

func apply_radius(radius: float) -> void:  # renamed: set_radius collides with native VehicleWheel3D
	# cop-slop patch: our wheel.glb base disc radius is 0.42 (the addon's
	# stand-in was a 0.5-unit cylinder) — scale against the authored size.
	wheel_mesh.scale = Vector3.ONE * (radius / 0.42)

func set_mirror(mirror: bool) -> void:
	if not mirror: return
	wheel_mesh.scale.x *= -1
	wheel_mesh.scale.z *= -1

func set_pos(pos: Vector3) -> void:
	f_pos = pos

func set_bas(bas: Basis) -> void:
	f_bas = bas

func set_omega(omega: float) -> void:
	wheel_omega = omega

func _integrate_forces(state: PhysicsDirectBodyState3D):
	# too slow
	#state.transform.origin = f_pos
	var local_angular_velocity = Vector3(0.0, 0.0, wheel_omega)
	state.angular_velocity = f_bas * local_angular_velocity
	_wheel_angle += wheel_omega * state.step
	var rotated_basis = f_bas * Basis(Vector3.FORWARD, _wheel_angle)
	state.transform.basis = rotated_basis

func _physics_process(_delta: float) -> void:
	global_position = f_pos

func set_smoke_ratio(ratio: float) -> void:
	if smoke == null: return  # cop-slop patch: no skid smoke node attached
	smoke.amount_ratio = clamp(ratio, 0, 1) 
