extends Object
## One look for every screen: the HUD, the run-end card, the shop, the pause
## menu. The game is "footage", so the UI is a camera's on-screen display:
## monospace readouts on dark plates, one loud condensed face for verdicts, and
## colour that means something (red = act / danger, green = yours, amber = money
## you are being paid, grey = not yet).
##
## install() restyles Godot's default theme once, so plain Label/Button/HSlider
## nodes anywhere pick the look up without each screen repeating it.

const FONT_DIR := "res://assets/fonts/"

const INK := Color(0.035, 0.04, 0.055)
const TEXT := Color(0.95, 0.95, 0.92)
const MUTED := Color(0.68, 0.7, 0.74)
const DIM := Color(0.42, 0.44, 0.48)
const RED := Color(0.94, 0.17, 0.13)
const ORANGE := Color(0.95, 0.55, 0.2)
const AMBER := Color(1.0, 0.78, 0.26)
const GREEN := Color(0.49, 0.99, 0.6)
const LINE := Color(0.32, 0.34, 0.38)

static var _installed := false
static var _fonts := {}

## Readout face (JetBrains Mono, variable weight).
static func mono(weight: int = 500) -> Font:
	var key := "mono%d" % weight
	if not _fonts.has(key):
		var fv := FontVariation.new()
		fv.base_font = load(FONT_DIR + "JetBrainsMono.ttf")
		fv.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
		_fonts[key] = fv
	return _fonts[key]

## Verdict / heading face (Barlow Condensed Bold), tracked out a little.
static func display() -> Font:
	if not _fonts.has("display"):
		var fv := FontVariation.new()
		fv.base_font = load(FONT_DIR + "BarlowCondensed-Bold.ttf")
		fv.spacing_glyph = 2
		_fonts["display"] = fv
	return _fonts["display"]

static func box(fill: Color, border: Color, border_w: int = 1, radius: int = 6, pad_x: float = 16.0, pad_y: float = 9.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb

## Dark backing for text that sits over the 3D scene.
static func plate(alpha: float = 0.72) -> StyleBoxFlat:
	return box(Color(INK, alpha), Color(1, 1, 1, 0.08))

static func install() -> void:
	if _installed:
		return
	_installed = true
	var th := ThemeDB.get_default_theme()
	th.default_font = mono()
	th.default_font_size = 18
	th.set_color("font_color", "Label", TEXT)
	th.set_stylebox("normal", "Button", box(Color(INK, 0.86), LINE))
	th.set_stylebox("hover", "Button", box(Color(0.12, 0.13, 0.16, 0.95), TEXT))
	th.set_stylebox("pressed", "Button", box(Color(0.2, 0.21, 0.25, 1.0), TEXT))
	th.set_stylebox("disabled", "Button", box(Color(INK, 0.5), Color(LINE, 0.5)))
	th.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), AMBER, 2))
	th.set_color("font_color", "Button", TEXT)
	th.set_color("font_hover_color", "Button", Color(1, 1, 1))
	th.set_color("font_pressed_color", "Button", Color(1, 1, 1))
	th.set_color("font_focus_color", "Button", Color(1, 1, 1))
	th.set_color("font_disabled_color", "Button", MUTED)
	th.set_font("font", "Button", mono(700))
	var track := box(Color(1, 1, 1, 0.16), Color(0, 0, 0, 0), 0, 3, 0.0, 3.0)
	th.set_stylebox("slider", "HSlider", track)
	var fill := box(TEXT, Color(0, 0, 0, 0), 0, 3, 0.0, 3.0)
	th.set_stylebox("grabber_area", "HSlider", fill)
	th.set_stylebox("grabber_area_highlight", "HSlider", fill)

## Text over live footage: outlined so it survives any background.
static func over_scene(label: Label, size: int, color: Color = TEXT, weight: int = 500) -> void:
	label.add_theme_font_override("font", mono(weight))
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	label.add_theme_constant_override("outline_size", maxi(4, size / 4))

## Big condensed heading (BUSTED, PAUSED, POWER-UPS).
static func heading(label: Label, size: int, color: Color = TEXT, outlined: bool = false) -> void:
	label.add_theme_font_override("font", display())
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	if outlined:
		label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.92))
		label.add_theme_constant_override("outline_size", maxi(6, size / 9))

## The one button per screen that moves the player forward.
static func primary(button: Button) -> void:
	button.add_theme_stylebox_override("normal", box(RED, RED))
	button.add_theme_stylebox_override("hover", box(RED.lightened(0.18), Color(1, 1, 1)))
	button.add_theme_stylebox_override("pressed", box(RED.darkened(0.2), Color(1, 1, 1)))
	button.add_theme_color_override("font_color", Color(1, 1, 1))

## Black band fading into the footage, behind text at the top or bottom edge,
## so the middle of the frame stays clear for what is happening in the scene.
static func scrim(at_top: bool, height: float, strength: float = 0.78) -> TextureRect:
	var grad := Gradient.new()
	grad.set_color(0, Color(0, 0, 0, strength))
	grad.set_color(1, Color(0, 0, 0, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 8
	tex.height = 128
	tex.fill_from = Vector2(0, 0.0 if at_top else 1.0)
	tex.fill_to = Vector2(0, 1.0 if at_top else 0.0)
	var r := TextureRect.new()
	r.texture = tex
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.set_anchors_preset(Control.PRESET_TOP_WIDE if at_top else Control.PRESET_BOTTOM_WIDE)
	if at_top:
		r.offset_bottom = height
	else:
		r.offset_top = -height
	return r

# Cabinet screens: screen-print inks shared with the sunset key art.
const PAPER := Color("fff0ce")
const SUN := Color("ffcb51")
const CORAL := Color("ff6045")
const MINT := Color("71e6ce")
const NAVY := Color("090f20")
const COVER := preload("res://assets/ui/gulf_run.webp")

static func cabinet_focus() -> StyleBoxFlat:
	var focus := box(Color.TRANSPARENT, SUN, 5, 7, 0, 0)
	focus.set_expand_margin_all(5)
	return focus

static func print_label(parent: Node, value: String, rect: Rect2, px: int, ink: Color, condensed := false) -> Label:
	var label := Label.new()
	label.text = value
	label.position = rect.position
	label.size = rect.size
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", display() if condensed else mono(700))
	label.add_theme_font_size_override("font_size", px)
	label.add_theme_color_override("font_color", ink)
	parent.add_child(label)
	return label

static func block(parent: Node, rect: Rect2, ink: Color) -> ColorRect:
	var bar := ColorRect.new()
	bar.position = rect.position
	bar.size = rect.size
	bar.color = ink
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bar)
	return bar

static func cover(parent: Node) -> TextureRect:
	var image := TextureRect.new()
	image.texture = COVER
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(image)
	return image
