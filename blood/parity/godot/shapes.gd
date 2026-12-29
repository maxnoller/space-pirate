extends "reference.gd"
## Every model's named nodes, solid parts and size as Godot reads them, in the format of `shapes.write`.
## `bake` makes the same file from the models themselves. The models are read here and not taken from the
## project's imported ones: the importer turns nodes called `.._Wheel` into parts of a car, and the trade
## hub loses its wheel.

const MODELS: Array[String] = [
	"ships/marlin/marlin", "ships/mule/mule", "ships/burrow/burrow", "ships/jackal/jackal", "ships/warden/warden",
	"stations/factory", "stations/farm", "stations/refinery", "stations/shipyard", "stations/solar_plant",
	"stations/trade_hub", "stations/gate",
]

var nodes: Array[Node3D] = []
var parts: Array[MeshInstance3D] = []
var bounds := AABB()


func _initialize() -> void:
	out = FileAccess.open(OS.get_environment("PARITY_DIR").path_join("shapes.bin"), FileAccess.WRITE)
	out.store_32(0x53504853)
	out.store_32(MODELS.size())
	for path in MODELS:
		var document := GLTFDocument.new()
		var state := GLTFState.new()
		document.append_from_file(ProjectSettings.globalize_path("res://assets/%s.glb" % path), state)
		var root := document.generate_scene(state) as Node3D
		nodes.clear()
		parts.clear()
		bounds = AABB()
		_walk(root, Transform3D.IDENTITY)
		_text(path.get_file())
		put_vec3(bounds.position)
		put_vec3(bounds.end)
		out.store_32(nodes.size())
		for node in nodes:
			_text(node.name)
			out.store_32(nodes.find(node.get_parent()) & 0xffffffff)
			put_vec3(node.position)
			var turn := node.basis.get_rotation_quaternion()
			for part: float in [turn.x, turn.y, turn.z, turn.w]:
				put_f32(part)
			put_f32(ModelParts.extra(node, "radius", 0.0))
			_text(str((node.get_meta(&"extras", {}) as Dictionary).get("color", "")))
		out.store_32(parts.size())
		for part in parts:
			var points := ModelParts._points(part.mesh)
			out.store_32(nodes.find(part.get_parent()) & 0xffffffff)
			out.store_32(points.size())
			for point in points:
				put_vec3(part.transform * point)
		root.free()
	close()


func _walk(parent: Node3D, xf: Transform3D) -> void:
	for child in parent.get_children():
		var node := child as Node3D
		if node.name.begins_with("Col_"):
			parts.append(node)
			continue
		nodes.append(node)
		var mesh := node as MeshInstance3D
		if mesh != null and node.name != &"Cockpit":
			for i in mesh.mesh.get_surface_count():
				for point: Vector3 in mesh.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
					point = xf * node.transform * point
					bounds = AABB(point, Vector3.ZERO) if bounds == AABB() else bounds.expand(point)
		_walk(node, xf * node.transform)


func _text(text: String) -> void:
	var bytes := text.to_utf8_buffer()
	out.store_32(bytes.size())
	out.store_buffer(bytes)
