class_name StarField
extends MeshInstance3D
## The stars: a fixed catalogue with a realistic brightness distribution (each step fainter has
## many more stars), denser towards the galactic plane. One draw call, no per-frame CPU work.

const STAR_SHADER := preload("res://shaders/stars.gdshader")

@export var count := 8000
@export var seed := 41
## Share of the stars that crowd towards the galactic plane.
@export var galactic_share := 0.68
## Peak brightness of the faintest and the brightest star (linear light).
@export var faintest := 0.032
@export var brightest := 3.0
## Star count grows by brightness^-slope. Higher = fewer bright stars.
@export var slope := 1.35

var galaxy_normal := Vector3.UP
var sun_direction := Vector3.UP

var _mat: ShaderMaterial


func _ready() -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	mesh = _build_mesh()
	_mat = ShaderMaterial.new()
	_mat.shader = STAR_SHADER
	_mat.render_priority = Material.RENDER_PRIORITY_MIN  # behind every other transparent surface
	_mat.set_shader_parameter("sun_direction", sun_direction.normalized())
	material_override = _mat


func set_nebula_map(tex: Texture2D) -> void:
	_mat.set_shader_parameter("nebula_map", tex)


func _build_mesh() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var normal := galaxy_normal.normalized()
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var custom := PackedFloat32Array()
	var indices := PackedInt32Array()
	for i in count:
		var dir := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		if rng.randf() < galactic_share:
			dir = dir.slide(normal).normalized() + normal * rng.randfn(0.0, 0.16)
			dir = dir.normalized()
		var flux := minf(faintest * pow(maxf(rng.randf(), 1e-6), -1.0 / slope), brightest)
		var tint := _star_color(rng.randf())
		# Above a certain brightness a star also grows a little, as on film.
		var size := 1.0 + 0.45 * clampf(log(maxf(flux, 1e-6) / 0.5) / log(10.0), 0.0, 1.0)
		for c in 4:
			verts.append(dir)
			uvs.append(Vector2(c & 1, c >> 1))
			custom.append_array([tint.r * flux, tint.g * flux, tint.b * flux, size])
		var b := i * 4
		indices.append_array([b, b + 1, b + 2, b + 2, b + 1, b + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_CUSTOM0] = custom
	arrays[Mesh.ARRAY_INDEX] = indices
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
		Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	# Vertices are directions that the shader places at infinity: never cull.
	am.custom_aabb = AABB(Vector3.ONE * -1.0e6, Vector3.ONE * 2.0e6)
	return am


## Subtle color temperatures, from warm orange giants to blue-white stars (linear light).
func _star_color(t: float) -> Color:
	if t < 0.14:
		return Color(1.0, 0.68, 0.42)
	if t < 0.36:
		return Color(1.0, 0.86, 0.70)
	if t < 0.68:
		return Color(1.0, 0.97, 0.94)
	return Color(0.72, 0.84, 1.0)
