class_name WingGunMounts
extends RefCounted
## Builds a slim gun pod under each wing, just inboard of the tip fin, and returns the muzzle
## markers (left, right). Parented to the wings so they follow future wing folding.

## Muzzle offset from the wingtip nav light, for the right wing (mirrored for the left).
const TIP_OFFSET := Vector3(-0.42, -0.2, 0.0)


static func attach(model: ShipModel) -> Array[Node3D]:
	var muzzles: Array[Node3D] = []
	var aabb := model.compute_local_aabb()
	for side: float in [-1.0, 1.0]:
		var suffix := "L" if side < 0.0 else "R"
		var pos := Vector3(aabb.end.x * 0.92, 0.0, -1.6)
		var light := model.find_marker("NavLight_" + suffix)
		if light != null:
			pos = model.marker_local_position(light)
			pos.x = absf(pos.x)
		pos += TIP_OFFSET
		pos.x *= side
		var wing := model.find_marker("Wing_" + suffix)
		var pod := _build_pod()
		pod.name = "WingGun_" + suffix
		(wing if wing != null else model as Node3D).add_child(pod)
		pod.global_transform = model.global_transform * Transform3D(Basis.IDENTITY, pos)
		var muzzle := Marker3D.new()
		muzzle.name = "WingGun_Muzzle_" + suffix
		muzzle.position = Vector3(0.0, 0.0, -1.0)
		pod.add_child(muzzle)
		muzzles.append(muzzle)
	return muzzles


## Origin at the front of the housing; the barrel sticks out 1 m ahead (-Z).
static func _build_pod() -> Node3D:
	var metal := StandardMaterial3D.new()
	metal.resource_name = "WingGun_Metal"
	metal.albedo_color = Color(0.13, 0.135, 0.145)
	metal.metallic = 0.75
	metal.roughness = 0.42
	var pod := Node3D.new()
	var housing := CapsuleMesh.new()
	housing.radius = 0.12
	housing.height = 1.3
	housing.radial_segments = 16
	housing.rings = 4
	_add(pod, housing, metal, 0.45)
	_add(pod, _tube(0.045, 0.85), metal, -0.5)
	_add(pod, _tube(0.07, 0.34), metal, -0.27)  # cooling jacket
	_add(pod, _tube(0.065, 0.13), metal, -0.93)  # muzzle brake
	var pylon := BoxMesh.new()
	pylon.size = Vector3(0.05, 0.24, 0.62)
	_add(pod, pylon, metal, 0.5, false).position.y = 0.15
	return pod


static func _tube(radius: float, length: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = length
	mesh.radial_segments = 12
	mesh.rings = 1
	return mesh


static func _add(pod: Node3D, mesh: Mesh, material: Material, z: float, lengthwise: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.position.z = z
	if lengthwise:
		mi.rotation.x = PI * 0.5
	pod.add_child(mi)
	return mi
