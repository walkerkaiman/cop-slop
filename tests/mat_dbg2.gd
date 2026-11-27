extends SceneTree
func _initialize() -> void:
	var t: Texture2D = load("res://assets/textures/facade_mid-diff.jpg")
	var img := t.get_image()
	img.decompress()
	print("sz=", img.get_size())
	var dark := 0
	var sampled := 0
	var y := 0
	while y < img.get_height():
		var x := 0
		while x < img.get_width():
			var c := img.get_pixel(x, y)
			if c.r < 0.3 and c.g < 0.3 and c.b < 0.3:
				dark += 1
			sampled += 1
			x += 4
		y += 4
	print("sampled=", sampled, " dark=", dark)
	quit()
