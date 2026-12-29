class_name CombatEffects
extends Node3D
## Pooled visual effects: spark streaks and glows (one MultiMesh each) and scorch decals.
## Purely cosmetic; nothing here allocates nodes during play.

const MAX_SPARKS := 512
const MAX_GLOWS := 128
const MAX_SCORCHES := 32
const STREAK_SHADER := preload("res://shaders/streak.gdshader")
const GLOW_SHADER := preload("res://shaders/glow_batch.gdshader")

var _spark_count := 0
var _spark_pos := PackedVector3Array()
var _spark_vel := PackedVector3Array()
var _spark_color := PackedColorArray()
var _spark_age := PackedFloat32Array()
var _spark_life := PackedFloat32Array()

var _glow_count := 0
var _glow_pos := PackedVector3Array()
var _glow_vel := PackedVector3Array()
var _glow_color := PackedColorArray()
var _glow_size := PackedFloat32Array()
var _glow_age := PackedFloat32Array()
var _glow_life := PackedFloat32Array()

var _spark_material: ShaderMaterial
var _glow_material: ShaderMaterial
var _spark_mm: MultiMesh
var _glow_mm: MultiMesh
var _scorches: Array[Decal] = []
var _next_scorch := 0


func _ready() -> void:
	process_priority = 10
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_spark_pos.resize(MAX_SPARKS)
	_spark_vel.resize(MAX_SPARKS)
	_spark_color.resize(MAX_SPARKS)
	_spark_age.resize(MAX_SPARKS)
	_spark_life.resize(MAX_SPARKS)
	_glow_pos.resize(MAX_GLOWS)
	_glow_vel.resize(MAX_GLOWS)
	_glow_color.resize(MAX_GLOWS)
	_glow_size.resize(MAX_GLOWS)
	_glow_age.resize(MAX_GLOWS)
	_glow_life.resize(MAX_GLOWS)
	_spark_material = ShaderMaterial.new()
	_spark_material.shader = STREAK_SHADER
	_glow_material = ShaderMaterial.new()
	_glow_material.shader = GLOW_SHADER
	_spark_mm = make_batch(self, "Sparks", _spark_material, MAX_SPARKS)
	_glow_mm = make_batch(self, "Glows", _glow_material, MAX_GLOWS)
	_build_scorches()


# --- Shared helpers ----------------------------------------------------------------------

## One MultiMesh of camera-facing quads with per-instance (HDR) colors, never frustum culled.
static func make_batch(parent: Node3D, batch_name: String, material: Material, capacity: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = QuadMesh.new()
	mm.instance_count = capacity
	mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.name = batch_name
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.custom_aabb = AABB(Vector3.ONE * -50000.0, Vector3.ONE * 100000.0)
	parent.add_child(mmi)
	return mm


## Encodes a streak for streak.gdshader: basis.x length = width, basis.y = full axis.
static func streak_transform(center: Vector3, axis: Vector3, width: float) -> Transform3D:
	var side := axis.cross(Vector3.UP if absf(axis.normalized().y) < 0.9 else Vector3.RIGHT).normalized()
	return Transform3D(Basis(side * width, axis, side.cross(axis).normalized()), center)


func get_batch_materials() -> Array[Material]:
	return [_spark_material, _glow_material]


# --- Effects -----------------------------------------------------------------------------

func impact(point: Vector3, normal: Vector3, velocity: Vector3, color: Color) -> void:
	add_glow(point + normal * 0.2, velocity, color * 3.0, 3.0, 0.12)
	for i in 9:
		var dir := (normal + _random_unit() * 0.9).normalized()
		add_spark(point, velocity + dir * randf_range(15.0, 60.0), color * 4.0, randf_range(0.15, 0.45))


## A hit that a shield swallowed: a cool, soft flash and a few sparks sliding off.
func shield_impact(point: Vector3, normal: Vector3, velocity: Vector3) -> void:
	add_glow(point + normal * 0.4, velocity, Color(0.35, 0.7, 1.0) * 2.4, 5.5, 0.22)
	for i in 4:
		var dir := (normal * 0.4 + _random_unit()).normalized()
		add_spark(point, velocity + dir * randf_range(12.0, 40.0), Color(0.4, 0.75, 1.0) * 3.0, randf_range(0.12, 0.3))


func plasma_burst(point: Vector3, normal: Vector3, velocity: Vector3, color: Color, power: float) -> void:
	var p := point + normal * 0.5
	add_glow(p, velocity, Color(0.85, 1.0, 0.95) * 6.0, 26.0 * power, 0.16)
	add_glow(p, velocity, color * 2.6, 34.0 * power, 0.55)
	for i in 4:
		add_glow(p + _random_unit() * 2.0, velocity + _random_unit() * 9.0, color * 1.4,
			randf_range(9.0, 15.0) * power, randf_range(0.4, 0.9))
	for i in int(36 * power):
		var dir := (normal + _random_unit()).normalized()
		add_spark(p, velocity + dir * randf_range(25.0, 110.0), color.lerp(Color.WHITE, 0.3) * 4.0, randf_range(0.25, 0.8))


## `size` 1 = a drone; about hull length / 10 for ships.
func explosion(point: Vector3, velocity: Vector3, size := 1.0) -> void:
	add_glow(point, velocity, Color(1.0, 0.9, 0.75) * 7.0, 42.0 * size, 0.22 * sqrt(size))
	for i in 7:
		var tint := Color(1.0, randf_range(0.3, 0.55), 0.12) * randf_range(1.0, 2.2)
		add_glow(point + _random_unit() * 3.5 * size, velocity + _random_unit() * randf_range(3.0, 12.0) * size,
			tint * 1.6, randf_range(13.0, 24.0) * size, randf_range(0.6, 1.4) * sqrt(size))
	for i in 70:
		add_spark(point, velocity + _random_unit() * randf_range(20.0, 120.0) * sqrt(size),
			Color(1.0, randf_range(0.45, 0.8), 0.25) * 4.0, randf_range(0.4, 1.4) * sqrt(size))


func scorch(point: Vector3, normal: Vector3, size: float = 1.0) -> void:
	var decal := _scorches[_next_scorch]
	_next_scorch = (_next_scorch + 1) % _scorches.size()
	var side := normal.cross(Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT).normalized()
	var basis := Basis(side, normal, side.cross(normal)).rotated(normal, randf() * TAU)
	decal.global_transform = Transform3D(basis, point)
	decal.size = Vector3(2.4, 1.6, 2.4) * size
	decal.visible = true


## Forgets everything on screen, e.g. when the sector around it is replaced.
func clear() -> void:
	_spark_count = 0
	_glow_count = 0
	for decal in _scorches:
		decal.visible = false


func add_spark(pos: Vector3, vel: Vector3, color: Color, life: float) -> void:
	if _spark_count >= MAX_SPARKS:
		return
	var i := _spark_count
	_spark_count += 1
	_spark_pos[i] = pos
	_spark_vel[i] = vel
	_spark_color[i] = color
	_spark_age[i] = 0.0
	_spark_life[i] = life


func add_glow(pos: Vector3, vel: Vector3, color: Color, size: float, life: float) -> void:
	if _glow_count >= MAX_GLOWS:
		return
	var i := _glow_count
	_glow_count += 1
	_glow_pos[i] = pos
	_glow_vel[i] = vel
	_glow_color[i] = color * Settings.flash_scale
	_glow_size[i] = size
	_glow_age[i] = 0.0
	_glow_life[i] = life


func get_active_count() -> int:
	return _spark_count + _glow_count


func _process(delta: float) -> void:
	_update_sparks(delta)
	_update_glows(delta)


func _update_sparks(delta: float) -> void:
	var i := 0
	while i < _spark_count:
		_spark_age[i] += delta
		if _spark_age[i] >= _spark_life[i]:
			_spark_count -= 1
			var last := _spark_count
			_spark_pos[i] = _spark_pos[last]
			_spark_vel[i] = _spark_vel[last]
			_spark_color[i] = _spark_color[last]
			_spark_age[i] = _spark_age[last]
			_spark_life[i] = _spark_life[last]
			continue
		_spark_pos[i] += _spark_vel[i] * delta
		var k := 1.0 - _spark_age[i] / _spark_life[i]
		var axis := _spark_vel[i] * 0.025
		if axis.length_squared() < 0.0001:
			axis = Vector3.UP * 0.01
		_spark_mm.set_instance_transform(i, streak_transform(_spark_pos[i], axis, 0.07))
		_spark_mm.set_instance_color(i, Color(_spark_color[i] * k, 1.0))
		i += 1
	_spark_mm.visible_instance_count = _spark_count


func _update_glows(delta: float) -> void:
	var i := 0
	while i < _glow_count:
		_glow_age[i] += delta
		if _glow_age[i] >= _glow_life[i]:
			_glow_count -= 1
			var last := _glow_count
			_glow_pos[i] = _glow_pos[last]
			_glow_vel[i] = _glow_vel[last]
			_glow_color[i] = _glow_color[last]
			_glow_size[i] = _glow_size[last]
			_glow_age[i] = _glow_age[last]
			_glow_life[i] = _glow_life[last]
			continue
		_glow_pos[i] += _glow_vel[i] * delta
		var t := _glow_age[i] / _glow_life[i]
		var size := _glow_size[i] * (0.5 + 0.5 * sqrt(t))
		_glow_mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * size), _glow_pos[i]))
		_glow_mm.set_instance_color(i, Color(_glow_color[i] * ((1.0 - t) * (1.0 - t)), 1.0))
		i += 1
	_glow_mm.visible_instance_count = _glow_count


static func _random_unit() -> Vector3:
	var z := randf_range(-1.0, 1.0)
	var a := randf() * TAU
	var r := sqrt(1.0 - z * z)
	return Vector3(r * cos(a), r * sin(a), z)


func _build_scorches() -> void:
	var size := 64
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.09
	for y in size:
		for x in size:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(Vector2.ONE * size * 0.5) / (size * 0.5)
			var a := 1.0 - smoothstep(0.15, 0.95, d + noise.get_noise_2d(x, y) * 0.45)
			a *= 1.0 - smoothstep(0.85, 1.0, d)
			img.set_pixel(x, y, Color(0.02, 0.018, 0.016, a * 0.92))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	for i in MAX_SCORCHES:
		var decal := Decal.new()
		decal.texture_albedo = tex
		decal.size = Vector3(2.4, 1.6, 2.4)
		decal.distance_fade_enabled = true
		decal.distance_fade_begin = 500.0
		decal.distance_fade_length = 150.0
		decal.visible = false
		add_child(decal)
		_scorches.append(decal)
