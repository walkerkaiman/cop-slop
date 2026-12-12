extends SceneTree
## Full-price engine branch, actual stick events. No repeated velocity forcing.
## Use isolated XDG_DATA_HOME; the save here belongs to this probe.
const Perks = preload("res://scripts/perk_tree.gd")
var game
var body: RigidBody3D
var seconds := 0
var failures := 0
var out := OS.get_environment("FLIGHT_FRAMES")

func _init(): call_deferred("go")
func stick(axis: JoyAxis, v: float):
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = v
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func check(ok: bool, label: String):
	print("FLY ","ok " if ok else "FAIL ",label)
	if not ok: failures+=1

func fly(frames: int):
	for i in frames:
		await physics_frame
		seconds+=1
		if seconds%60==0:
			print("FLY t=",seconds/60," pos=",body.global_position.round()," v=",body.linear_velocity.round()," on=",game._flight_on," bank=",snappedf(body.global_basis.z.y,0.01)," nose=",snappedf(body.global_basis.x.y,0.01))
		if not out.is_empty() and seconds%2==0:
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(out.path_join("%04d.png"%(seconds/2)))

func go():
	if OS.get_environment("COPSLOP_FLIGHT_PROBE")!="1":
		push_error("Use an isolated save directory and COPSLOP_FLIGHT_PROBE=1")
		quit(2);return
	var meta=preload("res://scripts/meta_state.gd").new()
	meta.wallet=10000
	for perk in Perks.CATEGORIES.engine: check(meta.buy(perk),perk.id)
	meta.save_now()
	game=load("res://scenes/synth.tscn").instantiate()
	root.add_child(game)
	current_scene=game
	body=game.car
	body.global_position=Vector3(100,1.2,-117)
	body.global_basis=Basis.IDENTITY
	await fly(30)
	stick(JOY_AXIS_LEFT_Y,-1.0)
	for i in 600:
		await fly(1)
		if game._flight_on: break
	check(game._flight_on,"takeoff on stick alone")
	if not game._flight_on: quit(1);return
	await fly(150)
	check(body.global_position.y>24,"clear roofs promptly")
	var wings := body.get_node_or_null("Airframe") as Node3D
	check(wings!=null and wings.visible and wings.scale.z>0.97,"wings deployed")
	var y0:=body.global_position.y
	stick(JOY_AXIS_LEFT_Y,0)
	await fly(90)
	var trim:=body.global_position.y
	if OS.has_environment("FLIGHT_LAND"):
		await fly(570)
		check(game._flight_on and absf(body.global_position.y-trim)<1.0,"sustained hands-off cruise")
		stick(JOY_AXIS_LEFT_Y,1)
		for i in 300:
			await fly(1)
			if not game._flight_on: break
		await fly(32)
		check(not game._flight_on and body.is_physics_processing() and is_equal_approx(body.gravity_scale,1.0),"road controller restored")
		check(not wings.visible and body.global_position.y<2.0 and game.condition>99,"clean landing with wheels down")
		stick(JOY_AXIS_LEFT_Y,-1)
		await fly(140)
		check(game._flight_on and wings.visible,"take off again after landing")
		print("FLIGHT_LAND ","PASS" if failures==0 else "FAIL")
		quit(0 if failures==0 else 1);return
	stick(JOY_AXIS_LEFT_X,1)
	await fly(108)
	check(game._flight_on and body.global_basis.z.y < -0.34 and body.linear_velocity.z>15,"right bank and turn")
	check(absf(body.global_position.y-trim)<1.8 and trim>=y0-1,"stick centered vertically holds altitude")
	check(body.global_basis.x.dot(body.linear_velocity.normalized())>0.987,"velocity follows nose")
	stick(JOY_AXIS_LEFT_X,0)
	stick(JOY_AXIS_LEFT_Y,-1)
	await fly(50)
	check(body.global_position.y>trim+7 and body.global_basis.x.y>0.16,"nose up climb")
	stick(JOY_AXIS_LEFT_Y,1)
	await fly(92)
	check(body.linear_velocity.y < -8 and body.global_basis.x.y < -0.12,"nose down dive")
	stick(JOY_AXIS_LEFT_Y,0)
	await fly(75)
	check(game._flight_on and absf(body.linear_velocity.y)<1.0,"pull out and level")
	print("FLIGHT_STICK ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
