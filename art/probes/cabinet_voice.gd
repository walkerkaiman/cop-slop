extends SceneTree
func _init(): call_deferred("verify")
func verify():
	var c = preload("res://scripts/commentary.gd").new()
	root.add_child(c)
	c.hud = Label.new()
	c.add_child(c.hud)
	var count := 0
	var missing := 0
	for city in ["synth", "tampa"]:
		c.load_city(city)
		for event in c.lines:
			if c.lines[event].channel != "host": continue
			for i in c.lines[event].lines.size():
				var path := "res://data/commentary/audio/host/%s.%d.ogg" % [event, i]
				if ResourceLoader.exists(path) and load(path).get_length() > 0.6: count += 1
				else: missing += 1
	c.post("race_start")
	await process_frame
	var players = c.find_children("*", "AudioStreamPlayer", true, false)
	var ok: bool = missing == 0 and count > 0 and c.hud.text == "" and players.size() == 1 and players[0].playing
	c.post("bust", {}, true)
	ok = ok and c.hud.text == "" and "bust." in players[0].stream.resource_path
	c.post("stage_1", {}, true)
	ok = ok and c.hud.text.begins_with("DISPATCH:")
	print("VOICE ", "PASS" if ok else "FAIL", " paths=", count, " players=", players.size())
	quit(0 if ok else 1)
