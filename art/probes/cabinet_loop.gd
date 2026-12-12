extends SceneTree
## Use isolated XDG_DATA_HOME and the Dummy driver. Intentionally boots through the title.
var errors := 0
var dest := OS.get_environment("CAB_SHOTS")
func _init():
	OS.unset_environment("COPSLOP_QUIET")
	call_deferred("go")

func check(ok: bool, what: String):
	if not ok: errors += 1
	print("CAB ","ok " if ok else "FAIL ",what)

func snap(label: String):
	if dest.is_empty(): return
	for i in 8: await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(dest.path_join(label+".png"))==OK,label)

func press(index := JOY_BUTTON_A):
	for down in [true,false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = index
		ev.pressed = down
		Input.parse_input_event(ev)
		await process_frame
	await process_frame

func tilt(axis: JoyAxis, value: float):
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	Input.parse_input_event(ev)
	await process_frame

func step(axis: JoyAxis, value: float):
	await tilt(axis,value)
	await tilt(axis,0)

func selected():
	var btn := root.gui_get_focus_owner()
	return btn.text if btn is Button else ""

func go():
	var main = load("res://scenes/synth.tscn").instantiate()
	root.add_child(main)
	current_scene=main
	await process_frame
	await snap("title")
	await tilt(JOY_AXIS_LEFT_X,0.13)
	check(main.car==null and main._attract_on,"no drift start")
	await press()
	check(main.car!=null and not main._attract_on,"button starts game")
	if main.car==null: quit(1);return
	main._play_intro_video()
	await process_frame
	check(paused,"bonus video started")
	await press()
	check(not paused and not main.has_node("IntroVideo"),"skip video with cabinet button")
	await tilt(JOY_AXIS_LEFT_Y,-1)
	check(Input.is_action_pressed("throttle"),"stick throttle")
	for i in 4: await physics_frame
	check(main.car.input_agent.get_strength(Lib.InputType.THROTTLE)>0.9,"drive throttle reached Flos")
	await tilt(JOY_AXIS_LEFT_Y,0)
	await tilt(JOY_AXIS_LEFT_X,-1)
	for i in 4: await physics_frame
	check(main.car.input_agent.get_strength(Lib.InputType.STEER)<-0.9,"steer reached Flos")
	await tilt(JOY_AXIS_LEFT_X,0)
	await press()
	check(paused and selected()=="RESUME","pause on button")
	await snap("pause")
	await step(JOY_AXIS_LEFT_Y,1)
	check(selected()=="SAVE","navigate pause")
	await step(JOY_AXIS_LEFT_Y,1)
	await step(JOY_AXIS_LEFT_Y,1)
	var slider = root.gui_get_focus_owner()
	check(slider is HSlider,"volume reachable")
	if slider is HSlider:
		var level = slider.value
		await step(JOY_AXIS_LEFT_X,-1)
		check(slider.value<level,"stick changes volume")
		await step(JOY_AXIS_LEFT_X,1)
		await press()
	await press()
	check(not paused,"resume")
	if paused: quit(1);return
	main.meta.wallet=999
	main._on_can_collected(15)
	main._bust()
	await process_frame
	await snap("bust")
	check("POWER-UPS" in selected(),"card starts focused")
	await step(JOY_AXIS_LEFT_X,1)
	check(selected()=="RUN AGAIN","card run again")
	await press(JOY_BUTTON_DPAD_LEFT)
	await press()
	var shop=main.get_node_or_null("ShopLayer")
	check(shop!=null and "BUY" in selected(),"open shop on first engine perk")
	if shop==null: quit(1);return
	await snap("shop")
	var visited := {}
	var fits := true
	for x in 4:
		for y in 4:
			var owner := root.gui_get_focus_owner()
			if owner!=null: visited[owner.name]=true
			fits = fits and shop._detail.get_rect().end.x<shop._go.position.x and shop._note.get_rect().end.x<shop._go.position.x
			await step(JOY_AXIS_LEFT_Y,1)
		await step(JOY_AXIS_LEFT_Y,1)
		await step(JOY_AXIS_LEFT_X,1)
	check(visited.size()==16,"all sixteen cards reachable")
	check(fits,"footer stays clear of race button")
	var wallet: int=main.meta.wallet
	await press()
	check(main.meta.owns("v8_swap") and main.meta.wallet==wallet-150,"buy once")
	await tilt(JOY_AXIS_LEFT_X,0.81)
	await tilt(JOY_AXIS_LEFT_X,0.97)
	await tilt(JOY_AXIS_LEFT_X,0)
	await step(JOY_AXIS_LEFT_Y,1)
	check("LOCKED" in selected(),"stick detent, locked perk accessible")
	await press()
	check(main.meta.wallet==wallet-150,"no locked purchase")
	await snap("locked")
	await press(JOY_BUTTON_DPAD_LEFT)
	check("BUY" in selected(),"next tier unlock")
	await snap("owned")
	for i in 3: await step(JOY_AXIS_LEFT_Y,1)
	check("GO RACING" in selected(),"exit reachable")
	await snap("race")
	await press()
	for i in 20:
		await process_frame
		if current_scene!=null and current_scene!=main: break
	var fresh=current_scene
	check(fresh!=null and fresh!=main and fresh.car!=null and fresh.cans==0 and not fresh._drunk.visible and is_equal_approx(fresh.car.transmission.redline_speeds.back(),240.0*1.06),"retry sober, purchased ratio kept")
	if fresh!=null and fresh!=main:
		fresh._bust()
		fresh._begin_attract()
		await process_frame
		await snap("idle")
		await press()
		for i in 15: await process_frame
		check(current_scene!=null and current_scene!=fresh and current_scene.car!=null and not current_scene.caught and current_scene.meta.wallet==0,"idle button starts clean chase")
	var agents := 0
	for child in root.get_children():
		if child is PlayerAgent: agents += 1
	check(agents==1,"only current driver reads the stick, agents="+str(agents))
	if errors==0:
		current_scene.get_node("PauseLayer").idle_seconds=0.2
		await press()
		check(paused,"paused before idle")
		await create_timer(0.5,true).timeout
		for i in 5: await process_frame
		check(not paused and current_scene!=null and current_scene._attract_on,"abandoned pause returns to marquee")
	print("CABINET LOOP ","PASS" if errors==0 else "FAIL", " errors=",errors)
	quit(0 if errors==0 else 1)
