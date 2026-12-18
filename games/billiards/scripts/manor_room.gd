class_name ManorRoom
extends Node3D
## The billiard room around the table: panelling, gothic windows, a log fire,
## and the brass lamp that lights the cloth.
##
## Only scenery and light live here. The floor and wall COLLIDERS stay in
## main.gd, so nothing in this file can change how a ball rolls.
##
## Built for the Compatibility renderer (the game ships to the web), which sets
## the rules: few shadowed lights (the three lamp shades), wall lights kept short
## enough that no surface is reached by more than eight, and no screen-space or
## volumetric effects. The lamp's haze and the flames are small shaders instead,
## and the balls reflect a painted sky (see _reflection_sky) instead of a probe.

const HALF_X := 10.5
const BACK_Z := -8.5
const FRONT_Z := 9.5
const HEIGHT := 7.6
const DADO := 2.3                       ## height of the wainscot
const LAMP_Y := 4.35
const TEX := "res://assets/textures/room/"

const LAMP_COLOR := Color(1.0, 0.86, 0.66)
const FLAME_COLOR := Color(1.0, 0.58, 0.27)
const MOON_COLOR := Color(0.50, 0.64, 1.0)

var environment: Environment
var lamp: Node3D
var _flickers: Array = []                ## [light, energy, phase, depth]
var _time := 0.0
var _mats := {}


func _ready() -> void:
	name = "ManorRoom"
	_build_environment()
	_build_shell()
	_build_windows()
	_build_fireplace()
	_build_walls_furniture()
	_build_lamp()


func _process(delta: float) -> void:
	_time += delta
	for f in _flickers:
		var p: float = f[2]
		var n := sin(_time * 8.3 + p) * 0.45 + sin(_time * 19.1 + p * 1.7) * 0.25 + sin(_time * 2.9 + p * 0.6) * 0.30
		(f[0] as Light3D).light_energy = f[1] * (1.0 + n * f[3])


## The lamp hangs between a high camera and the table, so it steps aside for one.
func frame_for(camera: Camera3D) -> void:
	if lamp != null:
		lamp.visible = camera.global_position.y < LAMP_Y - 0.55


# ------------------------------------------------------------- environment ---
func _build_environment() -> void:
	environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.006, 0.006, 0.010)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.50, 0.46, 0.56)
	environment.ambient_light_energy = 0.95
	environment.sky = _reflection_sky()
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_exposure = 1.15
	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.0
	environment.adjustment_saturation = 1.05
	environment.glow_enabled = true
	environment.glow_intensity = 0.55
	environment.glow_bloom = 0.04
	environment.glow_hdr_threshold = 1.25
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)


## What polished things see. Never drawn as a background; it only feeds
## reflections, and it is what puts three lamp shades and a cool strip of window
## on every ball.
func _reflection_sky() -> Sky:
	var shader := Shader.new()
	shader.code = """
shader_type sky;
float box(vec2 p, vec2 c, vec2 h, float soft) {
	vec2 d = abs(p - c) - h;
	return 1.0 - smoothstep(0.0, soft, max(d.x, d.y));
}
void sky() {
	vec3 d = EYEDIR;
	vec3 col = mix(vec3(0.030, 0.016, 0.010), vec3(0.020, 0.014, 0.014), clamp(d.y * 2.0, 0.0, 1.0));
	col = mix(col, vec3(0.018, 0.040, 0.030), smoothstep(0.05, -0.4, d.y));
	if (d.y > 0.05) {
		vec2 p = d.xz / d.y;
		for (int i = -1; i <= 1; i++) {
			col += vec3(1.0, 0.84, 0.60) * 7.0 * box(p, vec2(float(i) * 0.62, 0.0), vec2(0.17, 0.17), 0.07);
		}
	}
	if (d.z < -0.2) {
		vec2 p = d.xy / -d.z;
		for (int i = -1; i <= 1; i++) {
			col += vec3(0.34, 0.50, 0.95) * 0.9 * box(p, vec2(float(i) * 0.62, 0.36), vec2(0.12, 0.26), 0.05);
		}
	}
	if (d.x > 0.2) {
		col += vec3(1.0, 0.45, 0.15) * 1.6 * box(d.zy / d.x, vec2(0.0, -0.02), vec2(0.12, 0.07), 0.08);
	}
	COLOR = col;
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	var sky := Sky.new()
	sky.sky_material = material
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	return sky


# --------------------------------------------------------------- materials ---
func _tex(file: String) -> Texture2D:
	return load(TEX + file + ".png") as Texture2D


func _plain(key: String, color: Color, roughness: float, metallic := 0.0) -> StandardMaterial3D:
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = roughness
		m.metallic = metallic
		_mats[key] = m
	return _mats[key]


func _textured(file: String, roughness: float, tiling: Vector2, tint := Color.WHITE) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = _tex(file)
	m.albedo_color = tint
	m.roughness = roughness
	m.uv1_scale = Vector3(tiling.x, tiling.y, 1.0)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if ResourceLoader.exists(TEX + file + "_n.png"):
		m.normal_enabled = true
		m.normal_texture = _tex(file + "_n")
	return m


func _brass() -> StandardMaterial3D:
	return _plain("brass", Color(0.62, 0.42, 0.17), 0.28, 0.9)


func _dark_wood() -> StandardMaterial3D:
	return _plain("dark_wood", Color(0.115, 0.045, 0.026), 0.42)


func _glow(key: String, color: Color, energy: float) -> StandardMaterial3D:
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(color.r * energy, color.g * energy, color.b * energy)
		_mats[key] = m
	return _mats[key]


# ---------------------------------------------------------------- geometry ---
func _mesh(mesh: Mesh, material: Material, at: Vector3, parent: Node3D = self) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = at
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return node


func _box(size: Vector3, at: Vector3, material: Material, parent: Node3D = self) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _mesh(mesh, material, at, parent)


func _rod(radius: float, height: float, at: Vector3, material: Material, parent: Node3D = self, top := -1.0, sides := 16) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = radius if top < 0.0 else top
	mesh.height = height
	mesh.radial_segments = sides
	mesh.rings = 1
	return _mesh(mesh, material, at, parent)


## A flat card facing its parent's +Z. Walls are cards, so a camera outside the
## room sees straight through them instead of being blocked.
func _card(size: Vector2, at: Vector3, material: Material, parent: Node3D = self) -> MeshInstance3D:
	var mesh := QuadMesh.new()
	mesh.size = size
	return _mesh(mesh, material, at, parent)


## A frame of reference for one wall: origin at floor level, +Z into the room.
func _wall(at: Vector3, yaw: float) -> Node3D:
	var node := Node3D.new()
	node.position = at
	node.rotation.y = yaw
	add_child(node)
	return node


func _shell_wall(wall: Node3D, width: float) -> void:
	# split into bays so no one mesh is reached by more lights than the renderer allows
	var bays := maxi(1, int(round(width / 4.6)))
	var bay := width / bays
	for i in bays:
		var x := -width * 0.5 + bay * (i + 0.5)
		_card(Vector2(bay, HEIGHT - DADO), Vector3(x, (HEIGHT + DADO) * 0.5, 0.0),
			_textured("wallpaper", 0.82, Vector2(bay / 1.9, (HEIGHT - DADO) / 2.85)), wall)
		var count := maxi(1, int(round(bay / 1.55)))
		_card(Vector2(bay, DADO), Vector3(x, DADO * 0.5, 0.012),
			_textured("panel", 0.38, Vector2(count, 1.0)), wall)
	_box(Vector3(width, 0.30, 0.10), Vector3(0.0, 0.15, 0.05), _dark_wood(), wall)
	_box(Vector3(width, 0.10, 0.13), Vector3(0.0, DADO, 0.06), _dark_wood(), wall)
	_box(Vector3(width, 0.035, 0.15), Vector3(0.0, DADO + 0.06, 0.07), _brass(), wall)
	_box(Vector3(width, 0.34, 0.26), Vector3(0.0, HEIGHT - 0.17, 0.12), _dark_wood(), wall)
	_box(Vector3(width, 0.05, 0.30), Vector3(0.0, HEIGHT - 0.37, 0.14), _brass(), wall)


func _build_shell() -> void:
	var depth := FRONT_Z - BACK_Z
	var middle := (FRONT_Z + BACK_Z) * 0.5
	# the floor goes down in slabs for the same eight-light reason
	for ix in 3:
		for iz in 2:
			var size := Vector2(HALF_X * 2.0 / 3.0, depth / 2.0)
			var floor_card := _card(size, Vector3(-HALF_X + size.x * (ix + 0.5), 0.004, BACK_Z + size.y * (iz + 0.5)),
				_textured("parquet", 0.34, size / 3.5))
			floor_card.rotation.x = -PI * 0.5
	var rug := _card(Vector2(13.2, 8.8), Vector3(0.0, 0.016, 0.0), _textured("rug", 0.96, Vector2.ONE, Color(1.25, 1.2, 1.15)))
	rug.rotation.x = -PI * 0.5

	_shell_wall(_wall(Vector3(0.0, 0.0, BACK_Z), 0.0), HALF_X * 2.0)
	_shell_wall(_wall(Vector3(0.0, 0.0, FRONT_Z), PI), HALF_X * 2.0)
	_shell_wall(_wall(Vector3(-HALF_X, 0.0, middle), PI * 0.5), depth)
	_shell_wall(_wall(Vector3(HALF_X, 0.0, middle), -PI * 0.5), depth)

	# coffered ceiling, also one-sided: the overhead view looks down through it
	var ceiling := _card(Vector2(HALF_X * 2.0, depth), Vector3(0.0, HEIGHT, middle), _textured("panel", 0.55, Vector2(9, 8), Color(0.55, 0.5, 0.5)))
	ceiling.rotation.x = PI * 0.5


# ----------------------------------------------------------------- windows ---
func _build_windows() -> void:
	var wall := _wall(Vector3(0.0, 0.0, BACK_Z), 0.0)
	var glass := StandardMaterial3D.new()
	glass.albedo_texture = _tex("window")
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	glass.roughness = 0.6
	glass.emission_enabled = true
	glass.emission_texture = _tex("window_e")
	glass.emission_energy_multiplier = 2.6
	var velvet := _plain("velvet", Color(0.215, 0.018, 0.030), 0.92)
	var drape := _curtain_mesh(1.15, 5.9)
	for x in [-6.2, 0.0, 6.2]:
		_card(Vector2(2.75, 5.5), Vector3(x, 3.85, 0.03), glass, wall)
		_box(Vector3(3.0, 0.16, 0.34), Vector3(x, 1.06, 0.14), _plain("stone", Color(0.16, 0.16, 0.18), 0.85), wall)
		for side in [-1.0, 1.0]:
			_mesh(drape, velvet, Vector3(x + side * 1.82, 3.35, 0.24), wall)
			_box(Vector3(0.95, 0.07, 0.08), Vector3(x + side * 1.82, 2.35, 0.38), _plain("gold_cord", Color(0.50, 0.33, 0.12), 0.5, 0.4), wall)
		var rail := _rod(0.045, 5.0, Vector3(x, 6.42, 0.30), _brass(), wall)
		rail.rotation.z = PI * 0.5
	# moonlight from the side windows, laid across the floor behind the table
	for x in [-6.2, 6.2]:
		var moon := SpotLight3D.new()
		moon.light_color = MOON_COLOR
		moon.light_energy = 7.0
		moon.spot_range = 9.5
		moon.spot_angle = 34.0
		moon.spot_angle_attenuation = 0.7
		moon.light_specular = 0.6
		moon.position = Vector3(x, 5.8, BACK_Z + 0.5)
		add_child(moon)
		moon.look_at(Vector3(x * 0.82, 0.0, BACK_Z + 4.4))


## Velvet hung in folds: gathered at the tie-back, full at the hem.
func _curtain_mesh(width: float, height: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var columns := 56
	var rows := 18
	for r in rows + 1:
		var v := float(r) / rows
		var gather := 1.0 - 0.34 * exp(-pow((v - 0.67) / 0.17, 2.0))
		for c in columns + 1:
			var u := float(c) / columns
			var fold := sin(u * TAU * 6.0 + sin(v * 3.0) * 0.4) * lerpf(0.055, 0.095, v)
			st.set_uv(Vector2(u, v))
			st.add_vertex(Vector3((u - 0.5) * width * gather, (0.5 - v) * height, fold))
	for r in rows:
		for c in columns:
			var i := r * (columns + 1) + c
			for k in [i, i + 1, i + columns + 1, i + 1, i + columns + 2, i + columns + 1]:
				st.add_index(k)
	st.generate_normals()
	return st.commit()


# --------------------------------------------------------------- fireplace ---
func _build_fireplace() -> void:
	var wall := _wall(Vector3(HALF_X, 0.0, 0.0), -PI * 0.5)
	var marble := _plain("marble", Color(0.085, 0.080, 0.092), 0.24)
	var soot := _plain("soot", Color(0.010, 0.008, 0.008), 1.0)
	_box(Vector3(3.6, 0.12, 1.2), Vector3(0.0, 0.06, 0.60), marble, wall)
	for side in [-1.0, 1.0]:
		_box(Vector3(0.62, 2.05, 0.62), Vector3(side * 1.35, 1.10, 0.31), marble, wall)
		_box(Vector3(0.76, 0.16, 0.74), Vector3(side * 1.35, 0.20, 0.35), marble, wall)
		_box(Vector3(0.40, 1.35, 0.05), Vector3(side * 1.35, 1.12, 0.64), _dark_wood(), wall)
	_box(Vector3(3.32, 0.46, 0.62), Vector3(0.0, 2.22, 0.31), marble, wall)
	_box(Vector3(3.80, 0.14, 0.88), Vector3(0.0, 2.52, 0.42), _dark_wood(), wall)
	_box(Vector3(3.66, 0.05, 0.80), Vector3(0.0, 2.42, 0.40), _brass(), wall)
	_card(Vector2(2.1, 1.95), Vector3(0.0, 1.05, 0.06), soot, wall)
	var logs := _plain("log", Color(0.055, 0.028, 0.016), 0.95)
	for spec in [[-0.22, 0.24, 0.34, 0.10], [0.20, 0.24, 0.44, -0.14], [0.0, 0.44, 0.38, 0.22]]:
		var log_mesh := _rod(0.105, 1.15, Vector3(spec[0], spec[1], spec[2]), logs, wall, 0.09, 10)
		log_mesh.rotation = Vector3(0.0, spec[3], PI * 0.5)
	for x in [-0.45, 0.0, 0.45]:
		_rod(0.02, 0.5, Vector3(x, 0.32, 0.62), _brass(), wall)
	_box(Vector3(1.25, 0.05, 0.34), Vector3(0.0, 0.14, 0.40), _glow("ember", Color(1.0, 0.26, 0.05), 1.7), wall)
	_card(Vector2(1.65, 1.35), Vector3(0.0, 0.88, 0.30), _flame_material(1.0, 0.0), wall)
	_card(Vector2(1.15, 0.95), Vector3(0.05, 0.68, 0.46), _flame_material(1.0, 4.0), wall)

	var fire := OmniLight3D.new()
	fire.light_color = Color(1.0, 0.47, 0.17)
	fire.light_energy = 8.0
	fire.omni_range = 8.5
	fire.omni_attenuation = 1.3
	fire.light_specular = 0.45
	fire.position = Vector3(0.0, 1.0, 1.15)
	wall.add_child(fire)
	_flickers.append([fire, fire.light_energy, 0.0, 0.17])

	_picture(wall, "painting_1", Vector2(2.7, 1.9), Vector3(0.0, 4.15, 0.06))
	for x in [-1.55, 1.55]:
		_candle(wall, Vector3(x, 2.59, 0.45), 0.34)
	_rod(0.20, 0.10, Vector3(0.0, 2.64, 0.42), _dark_wood(), wall)
	_rod(0.02, 0.36, Vector3(0.0, 2.82, 0.42), _brass(), wall)


## Upright, turning only about Y so a flame never lies down for a high camera.
func _flame_material(wide: float, seed_value: float) -> ShaderMaterial:
	var key := "flame%s_%s" % [wide, seed_value]
	if _mats.has(key):
		return _mats[key]
	if not _mats.has("flame_shader"):
		var shader := Shader.new()
		shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform float wide = 1.0;      // 1 = a hearth fire, 0 = one candle
uniform float seed = 0.0;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void vertex() {
	vec3 to_cam = normalize(vec3(INV_VIEW_MATRIX[3].x - MODEL_MATRIX[3].x, 0.0, INV_VIEW_MATRIX[3].z - MODEL_MATRIX[3].z));
	vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), to_cam));
	mat4 m = mat4(vec4(side, 0.0), vec4(0.0, 1.0, 0.0, 0.0), vec4(to_cam, 0.0), MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = VIEW_MATRIX * m;
}
void fragment() {
	float h = 1.0 - UV.y;
	float x = (UV.x - 0.5) * 2.0;
	float t = TIME * mix(1.1, 1.5, wide) + seed;
	float a;
	if (wide > 0.5) {
		float n = noise(vec2(x * 3.2 + seed, h * 2.6 - t * 1.7)) * 0.62 + noise(vec2(x * 7.5, h * 6.0 - t * 3.0)) * 0.38;
		float reach = (1.0 - x * x) * (0.60 + 0.40 * noise(vec2(x * 2.4 + seed, t * 0.8)));
		a = smoothstep(0.0, 0.34, reach - h * 1.02 + (n - 0.5) * 0.75) * smoothstep(1.0, 0.72, abs(x));
		a *= smoothstep(0.0, 0.06, h) * smoothstep(1.0, 0.85, h);
	} else {
		x += (noise(vec2(t * 2.2, 1.0)) - 0.5) * 0.5 * h * h;
		float w = 0.93 * pow(max(h, 0.0), 0.42) * pow(max(1.0 - h, 0.0), 0.75);
		a = smoothstep(0.0, 0.22, w - abs(x));
	}
	vec3 hot = mix(vec3(1.0, 0.82, 0.46), vec3(1.0, 0.30, 0.05), clamp(h * 1.15 + (1.0 - a) * 0.5, 0.0, 1.0));
	ALBEDO = hot * a * mix(3.2, 1.5, wide);
	ALPHA = a;
}
"""
		_mats["flame_shader"] = shader
	var m := ShaderMaterial.new()
	m.shader = _mats["flame_shader"]
	m.set_shader_parameter("wide", wide)
	m.set_shader_parameter("seed", seed_value)
	_mats[key] = m
	return m


func _candle(parent: Node3D, at: Vector3, height: float) -> void:
	_rod(0.085, 0.03, at + Vector3(0.0, 0.015, 0.0), _brass(), parent, 0.06, 12)
	var wax := _plain("wax", Color(0.86, 0.76, 0.58), 0.55)
	wax.emission_enabled = true
	wax.emission = Color(0.85, 0.42, 0.15)
	wax.emission_energy_multiplier = 0.30
	_rod(0.036, height, at + Vector3(0.0, height * 0.5 + 0.03, 0.0), wax, parent, 0.032, 10)
	_card(Vector2(0.095, 0.21), at + Vector3(0.0, height + 0.125, 0.0), _flame_material(0.0, fmod(absf(at.x * 7.3 + at.z * 3.1), 9.0)), parent)


# ------------------------------------------------- pictures, sconces, shelves ---
func _picture(wall: Node3D, file: String, size: Vector2, at: Vector3) -> void:
	var gilt := _plain("gilt", Color(0.50, 0.33, 0.12), 0.38, 0.75)
	_box(Vector3(size.x + 0.36, size.y + 0.36, 0.05), at, gilt, wall)
	for s in [-1.0, 1.0]:
		_box(Vector3(size.x + 0.42, 0.11, 0.12), at + Vector3(0.0, s * (size.y * 0.5 + 0.12), 0.05), gilt, wall)
		_box(Vector3(0.11, size.y + 0.42, 0.12), at + Vector3(s * (size.x * 0.5 + 0.12), 0.0, 0.05), gilt, wall)
	var canvas := _textured(file, 0.35, Vector2.ONE, Color(1.6, 1.6, 1.6))
	canvas.emission_enabled = true           # enough to read the picture in a dark corner
	canvas.emission_texture = canvas.albedo_texture
	canvas.emission_energy_multiplier = 0.40
	_card(size, at + Vector3(0.0, 0.0, 0.035), canvas, wall)


func _sconce(wall: Node3D, at: Vector3) -> void:
	_box(Vector3(0.16, 0.55, 0.05), at + Vector3(0.0, -0.10, 0.03), _brass(), wall)
	for side in [-1.0, 1.0]:
		var arm := _rod(0.016, 0.30, at + Vector3(side * 0.11, -0.12, 0.13), _brass(), wall, -1.0, 8)
		arm.rotation.z = side * 1.05
		_candle(wall, at + Vector3(side * 0.22, -0.05, 0.16), 0.20)
	var light := OmniLight3D.new()
	light.light_color = FLAME_COLOR
	light.light_energy = 4.6
	light.omni_range = 5.2
	light.omni_attenuation = 1.15
	light.light_specular = 0.35
	light.position = at + Vector3(0.0, 0.30, 0.50)
	wall.add_child(light)
	_flickers.append([light, light.light_energy, at.x * 5.0 + wall.position.x, 0.09])


func _build_walls_furniture() -> void:
	# the fireplace wall, which is what the player faces at the break
	var east := _wall(Vector3(HALF_X, 0.0, 0.0), -PI * 0.5)
	for x in [-3.0, 3.0]:
		_sconce(east, Vector3(x, 3.55, 0.0))
	_bookcase(east, Vector3(-5.6, 0.0, 0.0), 31)
	_bookcase(east, Vector3(5.6, 0.0, 0.0), 47)
	# between the windows
	var north := _wall(Vector3(0.0, 0.0, BACK_Z), 0.0)
	for x in [-3.1, 3.1]:
		_sconce(north, Vector3(x, 3.55, 0.0))
	# the cue rack and two pictures face the fire
	var west := _wall(Vector3(-HALF_X, 0.0, 0.0), PI * 0.5)
	_cue_rack(west, Vector3(0.0, 0.0, 0.0))
	_picture(west, "painting_2", Vector2(2.2, 1.54), Vector3(-4.6, 4.2, 0.05))
	_picture(west, "painting_3", Vector2(1.5, 1.93), Vector3(4.6, 4.2, 0.05))
	for x in [-2.3, 2.3]:
		_sconce(west, Vector3(x, 3.55, 0.0))


func _bookcase(wall: Node3D, at: Vector3, seed_value: int) -> void:
	var w := 2.7
	var h := 4.6
	var d := 0.55
	_box(Vector3(w, h, 0.05), at + Vector3(0.0, h * 0.5, 0.05), _plain("case_back", Color(0.035, 0.016, 0.010), 0.8), wall)
	for side in [-1.0, 1.0]:
		_box(Vector3(0.12, h, d), at + Vector3(side * w * 0.5, h * 0.5, d * 0.5), _dark_wood(), wall)
	_box(Vector3(w + 0.36, 0.20, d + 0.16), at + Vector3(0.0, h, d * 0.5), _dark_wood(), wall)
	var books := MultiMesh.new()
	books.transform_format = MultiMesh.TRANSFORM_3D
	books.use_colors = true
	var unit := BoxMesh.new()
	unit.size = Vector3.ONE
	books.mesh = unit
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var leather: Array[Color] = [Color(0.20, 0.040, 0.030), Color(0.045, 0.085, 0.060), Color(0.050, 0.055, 0.110), Color(0.17, 0.095, 0.040), Color(0.075, 0.045, 0.035), Color(0.24, 0.19, 0.12)]
	var spots: Array[Transform3D] = []
	for row in 6:
		var y := 0.35 + row * 0.70
		_box(Vector3(w, 0.05, d - 0.05), at + Vector3(0.0, y, d * 0.5), _dark_wood(), wall)
		var x := -w * 0.5 + 0.10
		while x < w * 0.5 - 0.16:
			var thick := rng.randf_range(0.045, 0.105)
			var tall := rng.randf_range(0.38, 0.58)
			if rng.randf() < 0.05:
				x += rng.randf_range(0.10, 0.28)           # somebody has borrowed one
				continue
			var place := Basis.from_euler(Vector3(0.0, 0.0, rng.randf_range(-0.03, 0.03))) * Basis.from_scale(Vector3(thick * 0.94, tall, 0.34))
			spots.append(Transform3D(place, Vector3(x + thick * 0.5, y + 0.03 + tall * 0.5, d * 0.5 - rng.randf_range(0.0, 0.05))))
			x += thick
	books.instance_count = spots.size()
	for i in spots.size():
		books.set_instance_transform(i, spots[i])
		books.set_instance_color(i, leather[rng.randi() % leather.size()] * rng.randf_range(0.7, 1.35))
	var node := MultiMeshInstance3D.new()
	node.multimesh = books
	node.position = at
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var cover := StandardMaterial3D.new()
	cover.vertex_color_use_as_albedo = true
	cover.vertex_color_is_srgb = false
	cover.roughness = 0.55
	node.material_override = cover
	wall.add_child(node)


func _cue_rack(wall: Node3D, at: Vector3) -> void:
	_box(Vector3(2.5, 3.0, 0.10), at + Vector3(0.0, 3.15, 0.06), _textured("panel", 0.36, Vector2.ONE), wall)
	for y in [1.95, 3.95]:
		_box(Vector3(2.3, 0.12, 0.26), at + Vector3(0.0, y, 0.20), _dark_wood(), wall)
	var maple := _plain("maple", Color(0.58, 0.40, 0.21), 0.30)
	var butt := _plain("ebony", Color(0.030, 0.018, 0.020), 0.22)
	for i in 7:
		var x := -0.9 + i * 0.30
		_rod(0.044, 1.15, at + Vector3(x, 2.58, 0.22), butt, wall, 0.034, 10)
		_rod(0.034, 1.35, at + Vector3(x, 3.83, 0.22), maple, wall, 0.018, 10)
		_rod(0.046, 0.04, at + Vector3(x, 2.35, 0.22), _brass(), wall, 0.044, 10)


# -------------------------------------------------------------------- lamp ---
func _build_lamp() -> void:
	lamp = Node3D.new()
	lamp.name = "TableLamp"
	add_child(lamp)
	var bar := _rod(0.045, 5.6, Vector3(0.0, LAMP_Y + 0.62, 0.0), _brass(), lamp)
	bar.rotation.z = PI * 0.5
	for x in [-1.9, 1.9]:
		_rod(0.018, HEIGHT - LAMP_Y - 0.62, Vector3(x, (HEIGHT + LAMP_Y + 0.62) * 0.5, 0.0), _brass(), lamp, -1.0, 8)
	for x in [-2.8, 2.8]:
		var finial := SphereMesh.new()
		finial.radius = 0.085
		finial.height = 0.17
		_mesh(finial, _brass(), Vector3(x, LAMP_Y + 0.62, 0.0), lamp)
	var shade := _plain("shade", Color(0.05, 0.22, 0.15), 0.22)
	var lining := StandardMaterial3D.new()         # the lit inside of the glass
	lining.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lining.albedo_color = Color(1.9, 1.45, 0.92)
	lining.cull_mode = BaseMaterial3D.CULL_FRONT
	for x in [-2.35, 0.0, 2.35]:
		_rod(0.05, 0.24, Vector3(x, LAMP_Y + 0.50, 0.0), _brass(), lamp)
		for material: Material in [shade, lining]:
			var cone := _rod(0.62, 0.40, Vector3(x, LAMP_Y + 0.20, 0.0), material, lamp, 0.15, 40)
			(cone.mesh as CylinderMesh).cap_bottom = false
		var ring := TorusMesh.new()
		ring.inner_radius = 0.605
		ring.outer_radius = 0.645
		_mesh(ring, _brass(), Vector3(x, LAMP_Y, 0.0), lamp)
		var bulb := SphereMesh.new()
		bulb.radius = 0.11
		bulb.height = 0.22
		_mesh(bulb, _glow("bulb", Color(1.0, 0.84, 0.58), 4.0), Vector3(x, LAMP_Y + 0.12, 0.0), lamp)
		_mesh(_beam_mesh(), _beam_material(), Vector3(x, LAMP_Y - 1.65, 0.0), lamp)

		# the lights themselves stay put when the fitting is hidden
		var light := SpotLight3D.new()
		light.light_color = LAMP_COLOR
		light.light_energy = 3.3
		light.spot_range = 7.0
		light.spot_angle = 56.0
		light.spot_angle_attenuation = 0.85
		light.spot_attenuation = 0.9
		light.light_specular = 0.35
		light.shadow_enabled = true
		light.shadow_bias = 0.03
		light.shadow_normal_bias = 1.0
		light.shadow_blur = 1.6
		light.position = Vector3(x, LAMP_Y + 0.10, 0.0)
		light.rotation.x = -PI * 0.5
		add_child(light)
	# light scattered off the cloth: lifts the rails and the near wainscot
	var bounce := OmniLight3D.new()
	bounce.light_color = Color(1.0, 0.84, 0.64)
	bounce.light_energy = 2.6
	bounce.omni_range = 13.0
	bounce.light_specular = 0.0
	bounce.position = Vector3(0.0, 2.3, 0.0)
	add_child(bounce)


func _beam_mesh() -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.60
	mesh.bottom_radius = 2.0
	mesh.height = 3.3
	mesh.radial_segments = 40
	mesh.rings = 1
	mesh.cap_top = false
	mesh.cap_bottom = false
	return mesh


## Haze under each shade, standing in for volumetric fog.
func _beam_material() -> ShaderMaterial:
	if not _mats.has("beam"):
		var shader := Shader.new()
		shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never, shadows_disabled;
varying float down;
void vertex() { down = 0.5 - VERTEX.y / 3.3; }
void fragment() {
	float facing = pow(clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.2);
	ALBEDO = vec3(1.0, 0.80, 0.52) * facing * pow(1.0 - clamp(down, 0.0, 1.0), 1.6) * 0.060;
}
"""
		var m := ShaderMaterial.new()
		m.shader = shader
		_mats["beam"] = m
	return _mats["beam"]
