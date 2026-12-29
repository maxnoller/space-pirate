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
var opening := 125.0
var radius := 240.0
var beacons: Array[Node3D] = []
var beacon_colors := PackedColorArray()

static var _portal_material: ShaderMaterial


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
	if visual != null:
		var parts := ModelParts.take_collision(visual, MODEL)
		radius = ModelParts.reach(visual, parts)
		var body := StaticBody3D.new()
		body.name = "Ring"
		ModelParts.add_shapes(body, parts)
		visual.add_child(body)
		add_child(visual)
		var centre := visual.find_child("Gate_Portal", true, false)
		if centre != null:
			opening = ModelParts.extra(centre, "radius", opening)
		for node in visual.find_children("Light_*", "Node3D", true, false):
			beacons.append(node as Node3D)
			beacon_colors.append(WorldStation.BEACON_COLORS.get((node.get_meta(&"extras", {}) as Dictionary).get("color"), Color.WHITE))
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
