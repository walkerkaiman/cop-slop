extends Object
## Capstone VFX builders (static, no state but a few cached resources).
##
## Everything here is ALPHA-BLENDED and relies on art.gd's dashcam post quad
## drawing at render_priority MIN: before that fix the post quad repainted the
## pre-transparent screen copy over every blended object and all of this was
## invisible (the old tornado funnel was).
##
## Particle systems that need exact motion (the tornado helix) use a hand
## written `shader_type particles` program instead of ParticleProcessMaterial,
## so the orbit is deterministic and follows the emitter (local_coords).

static var _puff: Texture2D = null
static var _helix_shader: Shader = null
static var _funnel_shader: Shader = null

## Soft round sprite: white core fading to transparent at the rim.
static func puff_tex() -> Texture2D:
	if _puff != null:
		return _puff
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.35, Color(1, 1, 1, 0.75))
	g.add_point(0.7, Color(1, 1, 1, 0.22))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 64
	t.height = 64
	_puff = t
	return _puff

## Camera-facing particle sprite material (vertex colour = per-particle tint).
static func sprite_mat(color: Color, additive: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = puff_tex()
	m.albedo_color = color
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

static func _quad(size: float, mat: Material) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	q.material = mat
	return q

static func _box(size: float, mat: Material) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3.ONE * size
	b.material = mat
	return b

## Curve 0..1 over life, values in [0, vmax]. Bounds BEFORE add_point (Godot
## clamps points to the current bounds).
static func _curve_tex(points: Array, vmax: float = 1.0) -> CurveTexture:
	var c := Curve.new()
	c.min_value = 0.0
	c.max_value = vmax
	for p in points:
		c.add_point(p)
	var t := CurveTexture.new()
	t.curve = c
	return t

static func _ramp(stops: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array()
	g.colors = PackedColorArray()
	for s in stops:
		g.add_point(float(s[0]), s[1] as Color)
	var t := GradientTexture1D.new()
	t.gradient = g
	return t

## Free a one-shot node after `s` seconds (timer on the tree, instance-safe).
static func _free_after(n: Node, s: float) -> void:
	if n == null or not n.is_inside_tree():
		return
	var tm := n.get_tree().create_timer(s, false)
	tm.timeout.connect(func() -> void:
		if is_instance_valid(n):
			n.queue_free())

# ---------------------------------------------------------------- bursts ----

## Billowing dust cloud filling `size` (a collapsing building, a crash).
static func dust_burst(parent: Node, pos: Vector3, size: Vector3, color: Color,
		amount: int = 48, life: float = 3.4) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "DustBurst"
	p.amount = maxi(amount, 1)
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 0.8
	p.randomness = 0.4
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = size * 0.5
	pm.direction = Vector3.UP
	pm.spread = 80.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 9.0
	pm.gravity = Vector3(0.0, -0.6, 0.0)
	pm.damping_min = 2.0
	pm.damping_max = 4.0
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	var s0 := clampf(maxf(size.x, size.z) * 0.22, 2.5, 7.0)
	pm.scale_min = s0
	pm.scale_max = s0 * 1.9
	pm.scale_curve = _curve_tex([Vector2(0.0, 0.35), Vector2(0.4, 1.0), Vector2(1.0, 1.6)], 2.0)
	pm.color = color
	pm.color_ramp = _ramp([[0.0, Color(1, 1, 1, 0.0)], [0.08, Color(1, 1, 1, 0.85)],
		[0.55, Color(0.92, 0.92, 0.92, 0.55)], [1.0, Color(0.85, 0.85, 0.85, 0.0)]])
	p.process_material = pm
	p.draw_pass_1 = _quad(1.0, sprite_mat(Color.WHITE))
	p.visibility_aabb = AABB(-size - Vector3(15, 5, 15), size * 2.0 + Vector3(30, 40, 30))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	_free_after(p, life + 1.0)
	return p

## Hot sparks / glass glints thrown off an impact.
static func spark_burst(parent: Node, pos: Vector3, dir: Vector3, color: Color,
		amount: int = 40, speed: float = 12.0, size: float = 0.1) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "SparkBurst"
	p.amount = maxi(amount, 1)
	p.lifetime = 0.9
	p.one_shot = true
	p.explosiveness = 0.95
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.6
	pm.direction = dir.normalized() if dir.length_squared() > 0.001 else Vector3.UP
	pm.spread = 70.0
	pm.initial_velocity_min = speed * 0.4
	pm.initial_velocity_max = speed
	pm.gravity = Vector3(0.0, -16.0, 0.0)
	pm.angular_velocity_min = -720.0
	pm.angular_velocity_max = 720.0
	pm.scale_min = 0.6
	pm.scale_max = 1.4
	pm.scale_curve = _curve_tex([Vector2(0.0, 1.0), Vector2(1.0, 0.0)])
	p.process_material = pm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 4.0
	p.draw_pass_1 = _box(size, m)
	p.visibility_aabb = AABB(Vector3(-20, -10, -20), Vector3(40, 30, 40))
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	_free_after(p, 2.0)
	return p

## A light that pops and dies (impact flash, the 88 mph flash).
static func flash(parent: Node, pos: Vector3, color: Color, energy: float = 8.0,
		radius: float = 18.0, life: float = 0.45) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = radius
	l.shadow_enabled = false
	parent.add_child(l)
	l.global_position = pos
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, life).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_EXPO)
	tw.tween_callback(l.queue_free)
	return l

## Two-metre-wide line of flames along the road (the 88 mph fire tracks).
## `dir` = travel direction; the strip runs `length` m BEHIND `pos`.
static func fire_trail(parent: Node, pos: Vector3, dir: Vector3, length: float = 14.0,
		burn: float = 1.8) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "FireTrail"
	p.amount = 140
	p.lifetime = 0.7
	p.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.18, 0.05, length * 0.5)
	pm.direction = Vector3.UP
	pm.spread = 12.0
	pm.initial_velocity_min = 1.0
	pm.initial_velocity_max = 2.8
	pm.gravity = Vector3(0.0, 1.5, 0.0)
	pm.scale_min = 0.7
	pm.scale_max = 1.5
	pm.scale_curve = _curve_tex([Vector2(0.0, 0.6), Vector2(0.3, 1.0), Vector2(1.0, 0.15)])
	pm.color_ramp = _ramp([[0.0, Color(1.0, 0.95, 0.7, 1.0)], [0.25, Color(1.0, 0.6, 0.15, 0.9)],
		[0.7, Color(0.8, 0.18, 0.04, 0.5)], [1.0, Color(0.2, 0.05, 0.02, 0.0)]])
	p.process_material = pm
	p.draw_pass_1 = _quad(1.0, sprite_mat(Color.WHITE, true))
	p.visibility_aabb = AABB(Vector3(-4, -2, -length), Vector3(8, 8, length * 2.0))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	var d := Vector3(dir.x, 0.0, dir.z)
	d = d.normalized() if d.length_squared() > 0.001 else Vector3.FORWARD
	# local -Z of the emitter points along travel; the box centre sits half a
	# strip behind the wheel
	p.global_transform = Transform3D(Basis.looking_at(d, Vector3.UP), pos - d * (length * 0.5))
	p.emitting = true
	var tm := p.get_tree().create_timer(burn, false)
	tm.timeout.connect(func() -> void:
		if is_instance_valid(p):
			p.emitting = false)
	_free_after(p, burn + 1.2)
	return p

# ------------------------------------------------------------- tornado ----

static func _helix() -> Shader:
	if _helix_shader != null:
		return _helix_shader
	var s := Shader.new()
	s.code = """
shader_type particles;
// Helix orbit around the emitter's local +Y axis. Deterministic per particle:
// CUSTOM = (start angle, radial jitter, size seed, age).
uniform float r_bottom = 2.0;
uniform float r_top = 12.0;
uniform float height = 26.0;
uniform float spin = 3.0;
uniform float rise_pow = 1.0;
uniform float jitter = 0.35;
uniform float size_min = 0.2;
uniform float size_max = 0.6;
uniform float grow = 1.0;
uniform float tumble = 0.0;
uniform float alpha = 1.0;
uniform float shrink_fade = 0.0;
uniform vec4 tint : source_color = vec4(1.0);

float h1(uint x) {
	x ^= x >> 16u; x *= 0x7feb352du; x ^= x >> 15u; x *= 0x846ca68bu; x ^= x >> 16u;
	return float(x) * (1.0 / 4294967295.0);
}

void start() {
	uint s = NUMBER * 747796405u + RANDOM_SEED * 2891336453u + INDEX * 1181783497u;
	CUSTOM = vec4(h1(s) * 6.2831853, h1(s + 1u), h1(s + 2u), 0.0);
	VELOCITY = vec3(0.0);
}

void process() {
	CUSTOM.w += DELTA;
	float a = clamp(CUSTOM.w / LIFETIME, 0.0, 1.0);
	float r = mix(r_bottom, r_top, pow(a, rise_pow)) * (1.0 - jitter + 2.0 * jitter * CUSTOM.y);
	float ang = CUSTOM.x + spin * CUSTOM.w * mix(1.5, 0.7, a);
	vec3 p = vec3(cos(ang) * r, a * height, sin(ang) * r);
	float fade = smoothstep(0.0, 0.12, a) * (1.0 - smoothstep(0.72, 1.0, a));
	float sz = mix(size_min, size_max, CUSTOM.z) * mix(1.0, grow, a);
	sz *= mix(1.0, fade, shrink_fade);
	float rt = CUSTOM.w * tumble * (0.5 + CUSTOM.y);
	mat3 rx = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, cos(rt), sin(rt)), vec3(0.0, -sin(rt), cos(rt)));
	mat3 ry = mat3(vec3(cos(rt * 0.7), 0.0, -sin(rt * 0.7)), vec3(0.0, 1.0, 0.0), vec3(sin(rt * 0.7), 0.0, cos(rt * 0.7)));
	mat3 b = ry * rx * sz;
	TRANSFORM = mat4(vec4(b[0], 0.0), vec4(b[1], 0.0), vec4(b[2], 0.0), vec4(p, 1.0));
	COLOR = vec4(tint.rgb * (0.75 + 0.5 * CUSTOM.z), tint.a * alpha * mix(fade, 1.0, shrink_fade));
}
"""
	_helix_shader = s
	return s

static func _funnel() -> Shader:
	if _funnel_shader != null:
		return _funnel_shader
	var s := Shader.new()
	s.code = """
shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 col_bottom : source_color = vec4(0.30, 0.27, 0.23, 1.0);
uniform vec4 col_top : source_color = vec4(0.66, 0.64, 0.62, 1.0);
uniform float density = 0.8;
uniform float swirl = 0.55;
uniform float rise = 0.35;
uniform float sway = 1.6;
uniform float height = 26.0;
uniform float period = 6.0;
uniform float slant = 2.0;
varying float vh;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
// value noise periodic in x with period `per` (wraps cleanly around the cone seam)
float vnoise(vec2 p, float per) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float x0 = mod(i.x, per);
	float x1 = mod(i.x + 1.0, per);
	float a = hash(vec2(x0, i.y));
	float b = hash(vec2(x1, i.y));
	float c = hash(vec2(x0, i.y + 1.0));
	float d = hash(vec2(x1, i.y + 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
float fbm(vec2 p, float per) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		s += a * vnoise(p, per);
		p *= 2.0;
		per *= 2.0;
		a *= 0.5;
	}
	return s;
}
void vertex() {
	vh = clamp(VERTEX.y / height + 0.5, 0.0, 1.0);
	VERTEX.x += sin(vh * 3.2 + TIME * 1.1) * sway * vh + sin(vh * 7.0 - TIME * 2.3) * 0.35 * vh;
	VERTEX.z += cos(vh * 2.7 + TIME * 0.9) * sway * 0.6 * vh;
}
void fragment() {
	float x = UV.x * period + vh * slant - TIME * swirl * period;
	float y = vh * 5.0 - TIME * rise;
	float n = fbm(vec2(x, y), period);
	float streak = fbm(vec2(x * 1.0, vh * 1.2 - TIME * rise * 0.5), period);
	float rim = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	float vol = mix(0.35, 1.0, pow(rim, 0.7));
	// thin at the foot (the car lives in the eye: keep it readable) and near
	// the lens (a wall 3 m from the camera would blank the screen)
	float fade = smoothstep(0.0, 0.28, vh) * (1.0 - smoothstep(0.82, 1.0, vh));
	fade *= smoothstep(5.0, 14.0, length(VERTEX));
	float a = clamp((n * 0.6 + streak * 0.6 - 0.3) * 2.0, 0.0, 1.0);
	ALBEDO = mix(col_bottom.rgb, col_top.rgb, vh) * (0.65 + 0.7 * n);
	ALPHA = a * vol * density * fade;
}
"""
	_funnel_shader = s
	return s

static func _helix_particles(name_: String, amount: int, life: float, params: Dictionary,
		draw: Mesh) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = name_
	p.amount = maxi(amount, 1)
	p.lifetime = life
	p.preprocess = life
	p.local_coords = true
	var sm := ShaderMaterial.new()
	sm.shader = _helix()
	for k in params:
		sm.set_shader_parameter(k, params[k])
	p.process_material = sm
	p.draw_pass_1 = draw
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p

## The whole tornado: two noise-streaked funnel shells, debris on a helix,
## dust puffs in the funnel wall and a dust skirt churning at its foot.
## Origin = ground under the car; caller keeps it top-level and leans it.
static func tornado_rig(radius: float, height: float = 28.0) -> Node3D:
	var rig := Node3D.new()
	rig.name = "TornadoRig"
	var shells := [
		{"top": radius * 0.62, "bot": radius * 0.10, "swirl": 0.45, "dens": 0.75,
			"cb": Color(0.34, 0.31, 0.27), "ct": Color(0.70, 0.68, 0.66)},
		{"top": radius * 0.40, "bot": radius * 0.06, "swirl": 0.8, "dens": 0.9,
			"cb": Color(0.24, 0.22, 0.19), "ct": Color(0.50, 0.48, 0.46)},
	]
	var i := 0
	for sh in shells:
		var mi := MeshInstance3D.new()
		mi.name = "Funnel%d" % i
		var cyl := CylinderMesh.new()
		cyl.top_radius = float(sh["top"])
		cyl.bottom_radius = float(sh["bot"])
		cyl.height = height
		cyl.radial_segments = 40
		cyl.rings = 28
		cyl.cap_top = false
		cyl.cap_bottom = false
		mi.mesh = cyl
		var m := ShaderMaterial.new()
		m.shader = _funnel()
		m.set_shader_parameter("height", height)
		m.set_shader_parameter("swirl", float(sh["swirl"]))
		m.set_shader_parameter("density", float(sh["dens"]))
		m.set_shader_parameter("col_bottom", sh["cb"])
		m.set_shader_parameter("col_top", sh["ct"])
		m.set_shader_parameter("period", 6.0 + float(i) * 2.0)
		m.render_priority = i  # inner shell sorts after the outer one
		mi.material_override = m
		mi.position = Vector3(0.0, height * 0.5, 0.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.custom_aabb = AABB(Vector3(-radius * 1.5, -height, -radius * 1.5),
			Vector3(radius * 3.0, height * 2.0, radius * 3.0))
		rig.add_child(mi)
		i += 1
	# debris: chunky lit boxes riding the helix (shrink out at the top)
	var dm := StandardMaterial3D.new()
	dm.vertex_color_use_as_albedo = true
	dm.albedo_color = Color(0.42, 0.36, 0.3)
	dm.roughness = 0.95
	var debris := _helix_particles("Debris", 110, 3.2, {
		"r_bottom": radius * 0.25, "r_top": radius * 0.85, "height": height * 0.9,
		"spin": 4.2, "rise_pow": 0.8, "jitter": 0.3, "size_min": 0.18, "size_max": 0.75,
		"grow": 1.0, "tumble": 6.0, "shrink_fade": 1.0, "tint": Color(1, 1, 1, 1)},
		_box(1.0, dm))
	rig.add_child(debris)
	# dust puffs riding the wall: big soft sprites, the funnel's body
	var wall := _helix_particles("WallDust", 80, 3.6, {
		"r_bottom": radius * 0.12, "r_top": radius * 0.6, "height": height,
		"spin": 3.0, "rise_pow": 1.0, "jitter": 0.18, "size_min": 2.5, "size_max": 5.5,
		"grow": 2.2, "alpha": 0.55, "tint": Color(0.58, 0.54, 0.49, 1.0)},
		_quad(1.0, sprite_mat(Color.WHITE)))
	rig.add_child(wall)
	# skirt: the debris cloud the funnel kicks up where it touches down
	var skirt := _helix_particles("Skirt", 60, 2.4, {
		"r_bottom": radius * 0.25, "r_top": radius * 1.0, "height": 3.5,
		"spin": 2.4, "rise_pow": 0.6, "jitter": 0.3, "size_min": 3.0, "size_max": 6.5,
		"grow": 1.8, "alpha": 0.6, "tint": Color(0.52, 0.47, 0.40, 1.0)},
		_quad(1.0, sprite_mat(Color.WHITE)))
	rig.add_child(skirt)
	for n in [debris, wall, skirt]:
		(n as GPUParticles3D).visibility_aabb = AABB(Vector3(-radius * 2.0, -4.0, -radius * 2.0),
			Vector3(radius * 4.0, height + 12.0, radius * 4.0))
	return rig

# -------------------------------------------------------------- flight ----

## Flat additive glow disc (hover pad under a folded wheel).
static func glow_disc(radius: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(radius * 2.0, radius * 2.0)
	q.orientation = PlaneMesh.FACE_Y
	mi.mesh = q
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = puff_tex()
	m.albedo_color = color
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

## Exhaust streak left in world space behind a flying car (blue core -> haze).
static func thruster_trail(color: Color) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "ThrusterTrail"
	p.amount = 90
	p.lifetime = 0.55
	p.local_coords = false
	p.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.18
	pm.direction = Vector3(-1.0, 0.0, 0.0)  # Flos frame: +X forward, exhaust aft
	pm.spread = 6.0
	pm.initial_velocity_min = 4.0
	pm.initial_velocity_max = 7.0
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.5
	pm.scale_max = 0.9
	pm.scale_curve = _curve_tex([Vector2(0.0, 1.0), Vector2(1.0, 0.25)])
	pm.color_ramp = _ramp([[0.0, Color(1.0, 1.0, 1.0, 1.0)], [0.2, color],
		[1.0, Color(color.r, color.g, color.b, 0.0)]])
	p.process_material = pm
	p.draw_pass_1 = _quad(1.0, sprite_mat(Color.WHITE, true))
	p.visibility_aabb = AABB(Vector3(-60, -20, -60), Vector3(120, 40, 120))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p
