extends CanvasLayer
## Attract (idle demo) screen: the game-over card left untouched for
## COPSLOP_ATTRACT_S seconds puts the streets back to work on their own —
## main.gd respawns the car clean, empties the roads and drives it with the
## SAME COPSLOP_AUTO autopilot, while this layer shows the title card and a
## blinking PRESS ANY KEY. It is pure UI: main.gd owns engagement, the driving
## and the "any key exits" rule (and the run never sees it — it arms only while
## the card is up). One look with everything else: UiSkin.

const UiSkin := preload("res://scripts/ui_skin.gd")

var _blink: Label
var _t := 0.0

func _ready() -> void:
	# over the run-end card, under nothing (the intro video's 100 stays on top)
	layer = 80
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("attract_screen")
	UiSkin.install()
	# same two scrim bands as the card, so the demo reads as one screen
	add_child(UiSkin.scrim(true, 340.0))
	add_child(UiSkin.scrim(false, 340.0, 0.88))

	var big := Label.new()
	big.text = "COP SLOP"
	big.set_anchors_preset(Control.PRESET_TOP_WIDE)
	big.offset_top = 34.0
	big.offset_bottom = 236.0
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiSkin.heading(big, 172, UiSkin.AMBER, true)
	add_child(big)

	var tag := Label.new()
	tag.text = "the streets, on autopilot"
	tag.set_anchors_preset(Control.PRESET_TOP_WIDE)
	tag.offset_top = 236.0
	tag.offset_bottom = 280.0
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiSkin.over_scene(tag, 22, UiSkin.MUTED, 700)
	add_child(tag)

	_blink = Label.new()
	_blink.text = "PRESS ANY KEY"
	_blink.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_blink.offset_top = -150.0
	_blink.offset_bottom = -96.0
	_blink.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiSkin.heading(_blink, 56, UiSkin.TEXT, true)
	add_child(_blink)

func _process(dt: float) -> void:
	_t += dt
	# old cabinet blink: on, then a beat off
	_blink.visible = fmod(_t, 1.1) < 0.68
