extends SceneTree
## Verify the boost physics on both orientations and both banked meshes.
var hit_count := 0
var errors := 0
class Driver extends RigidBody3D:
	func _physics_process(_dt: float): pass

func _init(): call_deferred("go")
func go():
	var car := Driver.new()
	var collision := CollisionShape3D.new()
	collision.shape = SphereShape3D.new()
	collision.shape.radius = 0.35
	car.add_child(collision)
	car.mass = 1300
	car.gravity_scale = 0
	car.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	car.linear_damp = 0
	car.collision_mask = 0
	car.collision_layer = 1
	root.add_child(car)
	var tricks = preload("res://scripts/trick_system.gd").new()
	root.add_child(tricks)
	tricks.boost_mps = preload("res://scripts/tuning.gd").new().ramp_boost_mps
	tricks.setup(car)
	tricks.boosted.connect(func(): hit_count += 1)
	var speed := 22.0
	for variant in 3:
		var origin := Vector3(70*variant,0,60)
		var dir := Vector3.FORWARD.rotated(Vector3.UP, variant*1.42)
		if variant == 0: tricks._add_ramp(origin,dir)
		else: tricks._add_barrel_ramp(origin,dir,variant-1)
		for way in [1,-1]:
			var before := hit_count
			car.global_position = origin-dir*way*12.0+Vector3.UP*1.65
			car.linear_velocity = dir*way*speed
			for frame in 65: await physics_frame
			var delta: float = car.linear_velocity.dot(dir)*way - speed
			var expected: float = tricks.boost_mps if way==1 else 0.0
			var ok := absf(delta-expected)<0.1 and hit_count-before == (1 if way==1 else 0)
			if not ok: errors+=1
			print("RAMP ",variant," way=",way," kicks=",hit_count-before," delta=",delta," ok=",ok)
	print("RAMPS ","PASS" if errors==0 else "FAIL")
	quit(0 if errors==0 else 1)
