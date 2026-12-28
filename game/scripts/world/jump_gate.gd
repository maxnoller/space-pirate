class_name JumpGate
extends Node3D
## A gate to another sector: a ring you fly through. Its -Z looks at the middle of the sector,
## which is also the way arriving ships leave it.

const MODEL := "res://assets/stations/gate.glb"
const PORTAL_SHADER := preload("res://shaders/gate_portal.gdshader")
const ARRIVAL_DISTANCE := 320.0

var to_sector := -1
var sector_name := ""
## Radius of the opening and of the whole ring.
var opening := 105.0
var radius := 150.0

static var _portal_material: ShaderMaterial
static var _shape: ConcavePolygonShape3D


static func create(gate: Dictionary, target_name: String) -> JumpGate:
	var node := JumpGate.new()
	node.to_sector = gate.to
	node.sector_name = target_name
	node.name = "Gate_%d" % int(gate.to)
	node.transform = gate_transform(gate.pos)
	return node


static func gate_transform(pos: Vector3) -> Transform3D:
	var inward := Vector3(-pos.x, 0.0, -pos.z)
	if inward.length_squared() < 1.0:
		inward = Vector3.FORWARD
	return Transform3D(Basis.looking_at(inward), pos)


static func get_portal_material() -> ShaderMaterial:
	if _portal_material == null:
		_portal_material = ShaderMaterial.new()
		_portal_material.shader = PORTAL_SHADER
	return _portal_material


## Where a ship appears that comes through the gate at `gate_pos`, nose away from it.
static func arrival_transform(gate_pos: Vector3, lane := 0.0) -> Transform3D:
	var xf := gate_transform(gate_pos)
	return Transform3D(xf.basis, xf * Vector3(lane, 0.0, -ARRIVAL_DISTANCE))


func _ready() -> void:
	var visual := ShipModel.load_model(MODEL)
	var with_portal := true
	if visual != null:
		add_child(visual)
		with_portal = visual.find_children("*Portal*", "", true, false).is_empty()
		_measure(visual)
		if visual.find_children("*", "CollisionObject3D", true, false).is_empty():
			_add_collision(visual)
	else:
		_build_placeholder()
	if with_portal:
		var portal := MeshInstance3D.new()
		portal.name = "Portal"
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE * opening * 2.0
		portal.mesh = quad
		portal.material_override = get_portal_material()
		portal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(portal)


## Did something move through the opening between two positions?
func is_crossed(from: Vector3, to: Vector3) -> bool:
	var inverse := global_transform.affine_inverse()
	var a := inverse * from
	var b := inverse * to
	if signf(a.z) == signf(b.z) or is_equal_approx(a.z, b.z):
		return false
	var at := a.lerp(b, a.z / (a.z - b.z))
	return Vector2(at.x, at.y).length() < opening


## The opening is the empty middle of the model: the smallest distance of any vertex to the axis.
func _measure(visual: Node3D) -> void:
	var inner := INF
	var outer := 0.0
	var faces := PackedVector3Array()
	WorldStation._collect_faces(visual, Transform3D.IDENTITY, faces)
	for v in faces:
		var d := Vector2(v.x, v.y).length()
		inner = minf(inner, d)
		outer = maxf(outer, v.length())
	if outer > 0.0:
		radius = outer
		opening = inner if inner > outer * 0.3 else outer * 0.7


func _add_collision(visual: Node3D) -> void:
	if _shape == null:
		var faces := PackedVector3Array()
		WorldStation._collect_faces(visual, Transform3D.IDENTITY, faces)
		_shape = ConcavePolygonShape3D.new()
		_shape.backface_collision = true
		_shape.set_faces(faces)
	_add_body(_shape, Transform3D.IDENTITY, null)


func _add_body(shape: Shape3D, xf: Transform3D, body: StaticBody3D) -> StaticBody3D:
	if body == null:
		body = StaticBody3D.new()
		body.name = "Ring"
		add_child(body)
	var node := CollisionShape3D.new()
	node.shape = shape
	node.transform = xf
	body.add_child(node)
	return body


func _build_placeholder() -> void:
	var tools := {}
	var mats := StationBuilder.materials()
	var ring := TorusMesh.new()
	ring.inner_radius = 108.0
	ring.outer_radius = 126.0
	ring.rings = 72
	ring.ring_segments = 10
	var upright := Basis(Vector3.RIGHT, PI * 0.5)
	_append(tools, ring, "hull", Transform3D(upright, Vector3.ZERO))
	var lamp := TorusMesh.new()
	lamp.inner_radius = 106.4
	lamp.outer_radius = 108.6
	lamp.rings = 72
	lamp.ring_segments = 6
	_append(tools, lamp, "cyan", Transform3D(upright, Vector3.ZERO))
	var body: StaticBody3D = null
	for i in 24:
		var turn := Basis(Vector3.BACK, i * TAU / 24.0)
		var shape := BoxShape3D.new()
		shape.size = Vector3(18.0, 32.0, 16.0)
		body = _add_body(shape, Transform3D(turn, turn * Vector3(117.0, 0, 0)), body)
		if i % 4 == 0:
			var block := BoxMesh.new()
			block.size = Vector3(34.0, 30.0, 34.0)
			_append(tools, block, "dark", Transform3D(turn, turn * Vector3(124.0, 0, 0)))
			var fin := BoxMesh.new()
			fin.size = Vector3(26.0, 6.0, 52.0)
			_append(tools, fin, "white", Transform3D(turn, turn * Vector3(134.0, 0, 0)))
			var light := BoxMesh.new()
			light.size = Vector3(2.0, 18.0, 36.0)
			_append(tools, light, "amber", Transform3D(turn, turn * Vector3(107.6, 0, 0)))
	var mesh: ArrayMesh = null
	for key: String in tools:
		var tool := tools[key] as SurfaceTool
		tool.set_material(mats[key])
		mesh = tool.commit(mesh)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	add_child(mi)


static func _append(tools: Dictionary, mesh: Mesh, material: String, xf: Transform3D) -> void:
	if not tools.has(material):
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		tools[material] = tool
	(tools[material] as SurfaceTool).append_from(mesh, 0, xf)
