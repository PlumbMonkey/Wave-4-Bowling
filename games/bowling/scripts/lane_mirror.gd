class_name LaneMirror
extends Node
## The shine on the oiled lanes for the web renderer, which has no SSR.
##
## A second camera, mirrored through the floor, draws the hall's bright things
## (windows, arches, flames, pins, the ball) into a half-size picture, and an
## additive overlay on the lanes shows it back. Only what is on MIRROR_LAYER is
## drawn, so the cost is a handful of meshes rather than the whole room again.

const MIRROR_LAYER := 1 << 9
const FLOORS := ["BWL_Lanes", "BWL_Approach"]
const SHINE := {"BWL_Lanes": 1.0, "BWL_Approach": 0.55}
## things worth reflecting that do not glow by themselves
const EXTRAS := ["BWL_SetPins", "BWL_SetPinStripes", "BWL_MaskingGilt", "BWL_Banners", "BWL_Columns"]

var _view: SubViewport
var _cam: Camera3D


static func create(parent: Node, art: Node) -> LaneMirror:
	var mirror := LaneMirror.new()
	mirror.name = "LaneMirror"
	parent.add_child(mirror)
	mirror._build(art)
	return mirror


func _build(art: Node) -> void:
	_view = SubViewport.new()
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.msaa_3d = Viewport.MSAA_DISABLED
	_view.positional_shadow_atlas_size = 0
	add_child(_view)
	_cam = Camera3D.new()
	_cam.cull_mask = MIRROR_LAYER
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.4, 0.36, 0.5)
	env.ambient_light_energy = 0.4
	_cam.environment = env
	_view.add_child(_cam)
	_cam.current = true

	for mi: MeshInstance3D in art.find_children("*", "MeshInstance3D", true, false):
		if FLOORS.has(String(mi.name)):
			mi.material_overlay = _shine(SHINE[String(mi.name)])
		elif EXTRAS.has(String(mi.name)) or _glows(mi):
			show_in_mirror(mi)


## Anything lit from within, unless it lies flat in the floor itself.
func _glows(mi: MeshInstance3D) -> bool:
	if mi.mesh == null or mi.get_aabb().end.y < 0.15 and not String(mi.name).begins_with("BWL_Rack"):
		return false
	for i in mi.mesh.get_surface_count():
		var m := mi.mesh.surface_get_material(i) as StandardMaterial3D
		if m != null and m.emission_enabled:
			return true
	return false


## Add a node's meshes (a pin, the ball) to what the lanes reflect.
static func show_in_mirror(node: Node) -> void:
	if node is VisualInstance3D and not node is Light3D:
		(node as VisualInstance3D).layers |= MIRROR_LAYER
	for child in node.get_children():
		show_in_mirror(child)


func _process(_delta: float) -> void:
	var eye := get_viewport().get_camera_3d()
	if eye == null or _view == null:
		return
	var size := Vector2i(get_viewport().get_visible_rect().size)
	if get_window() != null:
		size = get_window().size
	size = (size / 2).clamp(Vector2i(64, 64), Vector2i(960, 600))
	if _view.size != size:
		_view.size = size
	# Reflect through y = 0, then flip x so the picture keeps its handedness; the
	# overlay flips it back when it samples.
	var t := eye.global_transform
	var flip := Basis.from_scale(Vector3(1.0, -1.0, 1.0))
	_cam.global_transform = Transform3D(flip * t.basis * Basis.from_scale(Vector3(-1.0, 1.0, 1.0)),
		Vector3(t.origin.x, -t.origin.y, t.origin.z))
	_cam.fov = eye.fov
	_cam.keep_aspect = eye.keep_aspect
	_cam.near = eye.near
	_cam.far = eye.far


func _shine(amount: float) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled;
uniform sampler2D mirror : source_color, filter_linear, repeat_disable;
uniform float amount = 1.0;
varying vec3 world;
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 uv = vec2(1.0 - SCREEN_UV.x, SCREEN_UV.y);
	// the boards are oiled, not glass: smear the picture along the view
	vec3 sum = vec3(0.0);
	float total = 0.0;
	for (int i = -5; i <= 5; i++) {
		float k = float(i) / 5.0;
		float w = exp(-k * k * 2.2);
		float ripple = sin(world.x * 161.0 + float(i)) * 0.0012;
		sum += texture(mirror, uv + vec2(ripple, k * 0.020)).rgb * w;
		total += w;
	}
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = 0.05 + 0.95 * pow(1.0 - facing, 4.0);
	ALBEDO = sum / total * fresnel * amount;
}
"""
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("mirror", _view.get_texture())
	m.set_shader_parameter("amount", amount)
	return m
