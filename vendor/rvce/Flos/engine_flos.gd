class_name EngineFlos
extends Node

@export var torque_curve: Curve
@export var min_rpm: int = 1000

# cop-slop patch: runtime multiplier (condition damage + engine perks scale
# it; 1.0 = the authored curve unmodified)
var power_scale: float = 1.0

func get_engine_redline() -> float:
	return torque_curve.max_domain

func get_power_at_omega(omega: float, throttle: float) -> float:
	if Lib.omega_to_rpm(omega) > torque_curve.max_domain: return 0
	if Lib.omega_to_rpm(omega) < min_rpm: omega = Lib.rpm_to_omega(min_rpm)
	return omega * torque_curve.sample(Lib.omega_to_rpm(omega)) * throttle * power_scale

func get_torque_at_omega(omega: float, throttle: float) -> float:
	if Lib.omega_to_rpm(omega) > torque_curve.max_domain: return 0
	if Lib.omega_to_rpm(omega) < min_rpm: omega = Lib.rpm_to_omega(min_rpm)
	return torque_curve.sample(Lib.omega_to_rpm(omega)) * throttle * power_scale
