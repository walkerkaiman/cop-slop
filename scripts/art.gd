extends Object
## Art pass (decision 12: material-realistic "footage"). CC0 scans from Poly
## Haven (1k jpg: diff/nor_gl/rough), world-triplanar UVs so tiled scans read
## seamlessly across extruded OSM geometry. HDRI sky + haze + dashcam post.

const TEX_DIR := "res://assets/textures/"
const HDRI_DIR := "res://assets/hdri/"

# One look per HDRI. tilt/yaw are MEASURED off the picture
# (art/probes/hdri_sun.py, proven by art/probes/sun_check.sh) so shadows fall away
# from the sun the player can see; the rest is graded by eye per sky.
#   energy/color  the key light        ambient  how much sky fills the shade
#   fog           haze colour at the horizon     exposure  tonemap exposure
const SUN := {
	"kloofendal_48d_partly_cloudy_puresky": {"energy": 2.4, "tilt": -47.9, "yaw": -34.3, "color": Color(1.0, 0.95, 0.86),
		"ambient": 0.75, "fog": Color(0.74, 0.81, 0.92), "exposure": 1.0},
	"kloofendal_28d_misty_puresky":         {"energy": 0.9, "tilt": -28.5, "yaw": 10.9, "color": Color(0.9, 0.92, 0.96),
		"ambient": 0.9, "fog": Color(0.8, 0.81, 0.83), "exposure": 0.9},
	"the_sky_is_on_fire":                   {"energy": 1.3, "tilt": -6.0, "yaw": -56.8, "color": Color(1.0, 0.6, 0.34),
		"ambient": 0.9, "fog": Color(0.86, 0.6, 0.48), "exposure": 1.0},
}
const SHADOW_REACH_M := 240.0   # far enough that the street ahead is shadowed at chase speed

static func scan_material(name: String, tile_m: float, tint := Color(1, 1, 1)) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(TEX_DIR + name + "-diff.jpg")
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.normal_enabled = true
	m.normal_texture = load(TEX_DIR + name + "-nor_gl.jpg")
	m.roughness_texture = load(TEX_DIR + name + "-rough.jpg")
	m.roughness = 1.0
	m.albedo_color = tint
	# world-space triplanar: seamless tiling over baked extrusions, no UV bake
	m.uv1_world_triplanar = true
	m.uv1_triplanar_sharpness = 0.6
	m.uv1_scale = Vector3.ONE / tile_m
	return m

static func facade_material() -> StandardMaterial3D:
	# design 12: window grid pre-baked into a 5 m composite albedo/rough.
	# Godot 4.7 quirks (verified via tests/wall_probe.gd + detail_probe.gd):
	# the detail layer ignores triplanar, AND world-triplanar on vertical
	# faces freezes the U axis (Z-facing walls sample a constant texel
	# column). Facade quads therefore carry REAL meter-space UVs baked by
	# city_loader (u = perimeter distance, v = world height) and triplanar
	# stays off. Roads/ground keep triplanar (Y-axis projection is fine).
	var m := scan_material("facade_mid", 5.0)
	m.uv1_world_triplanar = false
	return m

static func glass_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.14, 0.17, 0.2)
	m.metallic = 0.7
	m.metallic_specular = 0.6
	m.roughness = 0.22
	return m

static func build_environment(parent: Node, tuning: Resource) -> void:
	var key := String(tuning.hdri)
	var s: Dictionary = SUN.get(key, SUN["kloofendal_48d_partly_cloudy_puresky"])
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(float(s.tilt), float(s.yaw), 0.0)
	sun.light_energy = float(s.energy)
	sun.light_color = s.color
	sun.shadow_enabled = true
	# hard Florida sun: a tight penumbra, four cascades out past the next block
	sun.light_angular_distance = 0.6
	sun.shadow_blur = 1.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = SHADOW_REACH_M
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_fade_start = 0.85
	parent.add_child(sun)
	RenderingServer.directional_shadow_atlas_set_size(8192, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)

	var env := Environment.new()
	var sky := Sky.new()
	var psm := PanoramaSkyMaterial.new()
	psm.panorama = load(HDRI_DIR + key + "_1k.hdr")
	sky.sky_material = psm
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = float(s.ambient)
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	# contact shading: grounds cars, palms and building bases the flat sky fill lifts off the street
	env.ssao_enabled = true
	env.ssao_radius = 2.5
	env.ssao_intensity = 2.2
	env.ssao_power = 1.6
	env.ssao_light_affect = 0.2
	# "footage" grade: AgX rolls highlights into white like bodycam sensors
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = float(s.exposure)
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.12
	env.adjustment_saturation = 1.0
	# humid horizon: distance takes the sky's own colour, brighter toward the sun
	env.fog_enabled = true
	env.fog_light_color = s.fog
	env.fog_density = float(tuning.fog_density)
	env.fog_aerial_perspective = 0.6
	env.fog_sky_affect = 0.0  # otherwise exponential fog paints over the whole sky
	env.fog_sun_scatter = 0.3
	env.glow_enabled = true
	env.glow_intensity = 0.4
	env.glow_bloom = 0.1
	env.set("glow_levels/1", 0.4)
	env.set("glow_levels/2", 0.3)
	env.set("glow_levels/3", 0.2)
	env.set("glow_levels/4", 0.15)
	var we := WorldEnvironment.new()
	we.environment = env
	parent.add_child(we)

# Dashcam post: chromatic aberration + grain + vignette on a camera-parented
# quad sampling the screen (transparent queue -> runs after all opaque draws).
static func attach_post(camera: Camera3D, tuning: Resource) -> void:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode blend_mix, unshaded, depth_draw_never, shadows_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float grain_amt = 0.03;
uniform float chroma_amt = 0.0018;
uniform float vig_amt = 0.38;
uniform float barrel_amt = 0.03;
void fragment() {
	vec2 dir = SCREEN_UV - 0.5;
	float r2 = dot(dir, dir);
	// wide dashcam lens: pull the corners in a touch (centre untouched, edges stay on screen)
	vec2 uvc = 0.5 + dir * (1.0 - barrel_amt * (0.5 - r2) * 2.0);
	vec2 off = dir * chroma_amt * (0.4 + r2 * 2.5);
	vec3 c = texture(screen_tex, uvc).rgb;
	c.r = texture(screen_tex, uvc + off).r;
	c.b = texture(screen_tex, uvc - off).b;
	c *= 1.0 - vig_amt * r2 * 2.4;
	c = clamp((c - 0.015) / 0.985, 0.0, 1.0);   // lifted footage blacks
	float lum = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(lum), c, 0.96);
	// sensor noise lives in the shadows; sunlit surfaces stay clean
	vec2 gp = floor(uvc * VIEWPORT_SIZE) + vec2(TIME * 37.0, TIME * 19.0);
	float n = fract(sin(dot(gp, vec2(12.9898, 78.233))) * 43758.5453);
	c += (n - 0.5) * grain_amt * (1.35 - lum);
	ALBEDO = c;
	ALPHA = 1.0;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("grain_amt", float(tuning.grain))
	mat.set_shader_parameter("chroma_amt", float(tuning.chroma))
	mat.set_shader_parameter("vig_amt", float(tuning.vignette))
	mat.set_shader_parameter("barrel_amt", float(tuning.barrel))
	var d := 0.9
	var h := 2.0 * d * tan(deg_to_rad(float(camera.fov) * 0.5))
	var w := h * 1.85  # covers 16:9 up to ~1.9 aspect; widgets/HUD sit on top
	var quad := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(w, h)
	quad.mesh = pm
	quad.material_override = mat
	quad.position = Vector3(0, 0, -d)
	quad.rotation_degrees = Vector3(90, 0, 0)  # PlaneMesh is XZ; face it at the camera
	camera.add_child(quad)
