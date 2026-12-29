class_name AsteroidDebris
extends Node3D
## Stone chips and dust for rock impacts, plus the sounds of breaking rock.
##
## Chips and puffs are written into a ring of MultiMesh instances once and animated on the GPU, so
## there is no per-frame script cost however many are in the air. Sparks and glows go into the shared
## CombatEffects batches.

const MAX_BITS := 900
const MAX_PUFFS := 160
const SOUND_DIR := "res://assets/audio/rocks/"
const VOICES := 6

## Sound name -> number of recorded variations.
const SOUNDS := {&"crack": 3, &"split": 2, &"burst": 3, &"crumble": 3, &"collect": 1}

var _now := 0.0
var _bits: MultiMesh
var _puffs: MultiMesh
var _bits_node: MultiMeshInstance3D
var _puffs_node: MultiMeshInstance3D
var _bits_material := ShaderMaterial.new()
var _puff_material := ShaderMaterial.new()
var _next_bit := 0
var _next_puff := 0
var _bits_until := 0.0
var _puffs_until := 0.0
var _voices: Array[AudioStreamPlayer3D] = []
var _next_voice := 0
var _streams: Dictionary[StringName, AudioStream] = {}


func setup(noise: Texture2D) -> void:
	_bits_material.shader = preload("res://shaders/asteroid_bits.gdshader")
	_puff_material.shader = preload("res://shaders/asteroid_dust.gdshader")
	_puff_material.set_shader_parameter(&"puff_noise", noise)


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_bits_node = _make_batch("Bits", _bits_material, _make_bit_mesh(), MAX_BITS)
	_puffs_node = _make_batch("Dust", _puff_material, QuadMesh.new(), MAX_PUFFS)
	_bits = _bits_node.multimesh
	_puffs = _puffs_node.multimesh
	for sound: StringName in SOUNDS:
		var set_ := AudioStreamRandomizer.new()
		set_.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
		set_.random_pitch = 1.08
		for i: int in SOUNDS[sound]:
			var path := "%s%s_%d.wav" % [SOUND_DIR, sound, i + 1]
			if ResourceLoader.exists(path):
				set_.add_stream(-1, load(path) as AudioStream)
		_streams[sound] = set_
	for i in VOICES:
		var voice := AudioStreamPlayer3D.new()
		voice.bus = CombatAudio.BUS  # falls back to Master until CombatAudio adds the bus
		voice.unit_size = 110.0
		voice.max_distance = 4000.0
		voice.attenuation_filter_cutoff_hz = 20500.0
		add_child(voice)
		_voices.append(voice)


func get_batch_materials() -> Array[Material]:
	return [_bits_material, _puff_material]


func _make_batch(batch_name: String, material: Material, mesh: Mesh, capacity: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = capacity
	for i in capacity:
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3.ZERO))
		mm.set_instance_color(i, Color(0.0, 0.0, 0.0, 0.0))
		mm.set_instance_custom_data(i, Color(0.0, 0.0, 0.0, -1000.0))
	var node := MultiMeshInstance3D.new()
	node.name = batch_name
	node.multimesh = mm
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.custom_aabb = AABB(Vector3.ONE * -50000.0, Vector3.ONE * 100000.0)
	node.visible = false
	add_child(node)
	return node


## A jagged 20-sided stone with hard edges.
static func _make_bit_mesh() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var verts := PackedVector3Array()
	var faces := PackedInt32Array()
	RockMeshGenerator._icosphere(0, verts, faces)
	for i in verts.size():
		verts[i] *= Vector3(0.6, 0.4, 0.5) * rng.randf_range(0.65, 1.25)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0, faces.size(), 3):
		var a := verts[faces[i]]
		var b := verts[faces[i + 1]]
		var c := verts[faces[i + 2]]
		var n := (b - a).cross(c - a).normalized()
		if n.dot(a + b + c) > 0.0:
			var t := b
			b = c
			c = t
		else:
			n = -n
		for v: Vector3 in [a, b, c]:
			st.set_normal(n)
			st.add_vertex(v)
	return st.commit()


func _process(delta: float) -> void:
	_now += delta
	_bits_node.visible = _now < _bits_until
	_puffs_node.visible = _now < _puffs_until
	if _bits_node.visible:
		_bits_material.set_shader_parameter(&"now", _now)
	if _puffs_node.visible:
		_puff_material.set_shader_parameter(&"now", _now)


func is_active() -> bool:
	return _now < maxf(_bits_until, _puffs_until)


## Stone chips thrown around `normal`. `spread` 0 = narrow jet, 1 = half sphere, 2 = all around.
func chips(point: Vector3, normal: Vector3, base_velocity: Vector3, count: int, size: float, speed: float,
		spread: float, scatter: float = 0.0, ore: float = 0.0) -> void:
	for i in count:
		var dir := (normal + CombatEffects._random_unit() * spread).normalized()
		var k := randf()
		var life := randf_range(1.2, 3.4)
		var s := size * lerpf(0.25, 1.0, k * k * k)
		var basis := Basis(CombatEffects._random_unit(), randf() * TAU).scaled(Vector3.ONE * s)
		_bits.set_instance_transform(_next_bit, Transform3D(basis, point + CombatEffects._random_unit() * scatter * randf()))
		# Small chips fly fastest.
		var v := base_velocity + dir * speed * randf_range(0.25, 1.0) * lerpf(1.3, 0.5, k)
		_bits.set_instance_custom_data(_next_bit, Color(v.x, v.y, v.z, _now))
		_bits.set_instance_color(_next_bit, Color(life, randf_range(-9.0, 9.0), randf_range(0.6, 1.25), 1.0 if randf() < ore else 0.0))
		_next_bit = (_next_bit + 1) % MAX_BITS
		_bits_until = maxf(_bits_until, _now + life)


func dust(point: Vector3, velocity: Vector3, size: float, life: float, opacity: float) -> void:
	_puffs.set_instance_transform(_next_puff, Transform3D(Basis.from_scale(Vector3.ONE * size), point))
	_puffs.set_instance_custom_data(_next_puff, Color(velocity.x, velocity.y, velocity.z, _now))
	_puffs.set_instance_color(_next_puff, Color(life, opacity, randf_range(0.8, 1.1), randf()))
	_next_puff = (_next_puff + 1) % MAX_PUFFS
	_puffs_until = maxf(_puffs_until, _now + life)


func play(sound: StringName, point: Vector3, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var voice := _voices[_next_voice]
	_next_voice = (_next_voice + 1) % _voices.size()
	voice.stream = _streams[sound]
	voice.volume_db = volume_db
	voice.pitch_scale = pitch
	voice.global_position = point
	voice.play()
