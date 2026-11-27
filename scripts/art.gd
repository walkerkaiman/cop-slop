extends Object
## Art pass (decision 12: material-realistic "footage"). CC0 scans from Poly
## Haven (1k jpg: diff/nor_gl/rough), world-triplanar UVs so tiled scans read
## seamlessly across extruded OSM geometry. HDRI sky + haze + dashcam post.

const TEX_DIR := "res://assets/textures/"
const HDRI_DIR := "res://assets/hdri/"

# sun presets keyed by HDRI (energy, deg tilt, warm color) — placeholder until
# the asset model bakes matched sun/sky pairs
const SUN := {
	"kloofendal_48d_partly_cloudy_puresky": {"energy": 1.25, "tilt": -40.0, "yaw": -35.0, "color": Color(1.0, 0.96, 0.9)},
	"kloofendal_28d_misty_puresky":         {"energy": 0.65, "tilt": -55.0, "yaw": -20.0, "color": Color(0.85, 0.88, 0.95)},
	"the_sky_is_on_fire":                   {"energy": 0.9,  "tilt": -12.0, "yaw": 155.0, "color": Color(1.0, 0.62, 0.35)},
}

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
	sun.light_angular_distance = 2.0  # soft chase-flicker-free shadows
	sun.light_indirect_energy = 0.45  # crisp ground shadows
	sun.shadow_blur = 1.5
	parent.add_child(sun)

	var env := Environment.new()
	var sky := Sky.new()
	var psm := PanoramaSkyMaterial.new()
	psm.panorama = load(HDRI_DIR + key + "_1k.hdr")
	sky.sky_material = psm
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.5
	# "footage" grade: AgX rolls highlights into white like bodycam sensors
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 0.86
	# hazy Florida horizon
	env.fog_enabled = true
	env.fog_light_color = Color(0.82, 0.84, 0.86)
	env.fog_density = float(tuning.fog_density)
	env.fog_sky_affect = 0.0  # otherwise exponential fog paints over the whole sky
	env.fog_sun_scatter = 0.15
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_bloom = 0.15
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
uniform float grain_amt = 0.05;
uniform float chroma_amt = 0.0018;
uniform float vig_amt = 0.38;
void fragment() {
	vec2 uvc = SCREEN_UV;
	vec2 dir = uvc - 0.5;
	float r2 = dot(dir, dir);
	vec2 off = dir * chroma_amt * (0.4 + r2 * 2.5);
	vec3 c = texture(screen_tex, uvc).rgb;
	c.r = texture(screen_tex, uvc + off).r;
	c.b = texture(screen_tex, uvc - off).b;
	c *= 1.0 - vig_amt * r2 * 2.4;
	c = clamp((c - 0.015) / 0.985, 0.0, 1.0);   // lifted footage blacks
	float lum = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(lum), c, 0.93);
	vec2 gp = floor(uvc * VIEWPORT_SIZE) + vec2(TIME * 37.0, TIME * 19.0);
	float n = fract(sin(dot(gp, vec2(12.9898, 78.233))) * 43758.5453);
	c += (n - 0.5) * grain_amt;
	ALBEDO = c;
	ALPHA = 1.0;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("grain_amt", float(tuning.grain))
	mat.set_shader_parameter("chroma_amt", float(tuning.chroma))
	mat.set_shader_parameter("vig_amt", float(tuning.vignette))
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
