extends CanvasLayer
## Cabinet marquee. Boot has no live world; idle still runs the chase underneath.
const UiSkin := preload("res://scripts/ui_skin.gd")

func _ready() -> void:
	layer = 80
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("attract_screen")
	UiSkin.install()
	UiSkin.cover(self)
	# Ink behind the controls keeps them legible over the tire smoke.
	var fade := GradientTexture2D.new()
	fade.gradient = Gradient.new()
	fade.gradient.colors = PackedColorArray([Color(0.01,0.02,0.07,0.94), Color(0.01,0.02,0.07,0)])
	fade.fill_from = Vector2(0,1)
	fade.fill_to = Vector2(0,0.7)
	var shadow := TextureRect.new()
	shadow.texture = fade
	shadow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shadow)
	for i in 3:
		var stripe := UiSkin.block(self, Rect2(85+i*20,96,13,26),[UiSkin.CORAL,UiSkin.SUN,UiSkin.MINT][i])
		stripe.rotation_degrees = 15
	UiSkin.print_label(self,"30A  /  GULF COAST",Rect2(160,86,380,44),23,UiSkin.PAPER)
	var face := FontVariation.new()
	face.base_font = UiSkin.display()
	face.variation_transform = Transform2D(Vector2(1,0.14),Vector2.DOWN,Vector2.ZERO)
	face.spacing_glyph = -7
	for offset in [13, 0]:
		for i in 2:
			var ink: Color = [UiSkin.PAPER,UiSkin.CORAL][i] if offset==0 else Color("682d33")
			var text := UiSkin.print_label(self,["COP","SLOP"][i],Rect2(89-i*26,64+i*193+offset,570,250),248,ink)
			text.add_theme_font_override("font", face)
			text.add_theme_constant_override("outline_size", 7)
			text.add_theme_color_override("font_outline_color",ink)
	UiSkin.print_label(self,"HIT THE RAMPS.  LOSE THE COPS.",Rect2(76,557,580,44),19,UiSkin.PAPER)
	var start := UiSkin.block(self,Rect2(76,654,465,92),UiSkin.SUN)
	var ring := Panel.new()
	ring.position = Vector2(26,20)
	ring.size = Vector2(52,52)
	ring.add_theme_stylebox_override("panel", UiSkin.box(UiSkin.NAVY,UiSkin.NAVY,0,26,0,0))
	start.add_child(ring)
	var dot := Panel.new()
	dot.position = Vector2(11,11)
	dot.size = Vector2(30,30)
	dot.add_theme_stylebox_override("panel",UiSkin.box(UiSkin.SUN,UiSkin.SUN,0,15,0,0))
	ring.add_child(dot)
	UiSkin.print_label(start,"PRESS BUTTON TO PLAY",Rect2(98,0,360,90),36,UiSkin.NAVY,true)
	var pulse := create_tween().set_loops().set_trans(Tween.TRANS_SINE)
	pulse.tween_property(dot,"modulate:a",0.37,0.68)
	pulse.tween_property(dot,"modulate:a",1.0,0.68)
	UiSkin.block(self,Rect2(76,801,1448,2),Color(UiSkin.PAPER,0.4))
	UiSkin.print_label(self,"↑ GAS   ↓ BRAKE   ← → STEER   BUTTON: PAUSE",Rect2(76,815,740,46),21,UiSkin.PAPER)
	var tip := UiSkin.print_label(self,"BREWS   /   MORE SPEED, MORE BLUR",Rect2(850,815,674,46),21,UiSkin.SUN)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
