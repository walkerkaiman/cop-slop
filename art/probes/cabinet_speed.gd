extends SceneTree
func _init(): call_deferred("go")
func go():
	var main = load("res://scenes/synth.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	var tr = main.car.transmission
	var base: float = tr.get_max_speed_ms()
	var ratio: float = tr.gears.back()
	var pull: float = main.car.engine.power_scale
	var prev := base
	var ok := true
	for n in [1,15,30,60]:
		main._on_can_collected(n)
		await physics_frame
		var level: float = main._drunk._mat.get_shader_parameter("intensity")
		var v: float = tr.get_max_speed_ms()
		print("SPEED ",n," blur ",level," m/s ",v," pull ",main.car.engine.power_scale)
		ok = ok and is_equal_approx(v/base,1.0+level*0.35) and is_equal_approx(tr.gears.back()*v,ratio*base) and tr.gears.size()==7
		ok = ok and (v>prev if n<=30 else v==prev) and main.car.engine.power_scale>pull
		prev=v
	var triggers = main._tricks.find_children("*", "Area3D",true,false)
	var expected = main.tuning.ramp_count+main.tuning.barrel_ramp_count
	print("RAMPS ",triggers.size()," expected ",expected)
	ok = ok and triggers.size()==expected
	main._bust()
	main._begin_attract()
	ok = ok and not main._drunk.visible and is_equal_approx(main.car.transmission.get_max_speed_ms(),base)
	print("CABINET SPEED ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
