extends CanvasLayer
## Drunk vision: full-screen canvas shader whose intensity tracks brews
## collected this run. Wobble warp + double vision + pulsing vignette —
## the HUD "brews" counter made physical: the screen IS the BAC meter.

const BREW_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float intensity : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 uv = SCREEN_UV;
	float amt = intensity;
	// wobble: slow sinusoidal warp of the whole screen
	uv.x += sin(uv.y * 9.0 + TIME * 1.7) * 0.005 * amt;
	uv.y += cos(uv.x * 7.0 + TIME * 1.3) * 0.005 * amt;
	vec3 col = texture(screen_tex, uv).rgb;
	// double vision: blend in a drifting offset copy
	vec2 off = vec2(0.01 + 0.03 * amt, 0.004) * amt * sin(TIME * 0.9);
	vec3 dbl = texture(screen_tex, uv + off).rgb;
	col = mix(col, (col + dbl) * 0.5, clamp(amt * 0.8, 0.0, 0.8));
	// pulsing vignette: the room closes in as you drink
	vec2 c = uv - 0.5;
	float v = smoothstep(0.85, 0.35 - 0.25 * amt, length(c * vec2(1.0, 1.15)));
	col *= mix(1.0, 0.5 + 0.5 * v, amt);
	COLOR = vec4(col, 1.0);
}
"""

var _rect: ColorRect
var _mat: ShaderMaterial

func _ready() -> void:
	layer = 0  # BELOW the UI layers (default 1): the shader's screen texture
	# only ever contains the 3D world, so HUD/shop/card text stays crisp
	# while the world wobbles
	var shader := Shader.new()
	shader.set_code(BREW_SHADER)
	_mat = ShaderMaterial.new()
	_mat.shader = shader
	_rect = ColorRect.new()
	_rect.material = _mat
	_rect.color = Color(1, 1, 1, 0)  # the shader supplies every pixel
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE  # never eat clicks
	add_child(_rect)
	visible = false

func set_level(level01: float) -> void:
	var amt: float = clampf(level01, 0.0, 1.0)
	_mat.set_shader_parameter("intensity", amt)
	visible = amt > 0.005
