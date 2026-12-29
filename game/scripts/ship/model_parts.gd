class_name ModelParts
extends RefCounted
## Reads the node conventions of docs/asset-contract.md: turns the convex Col_* meshes of a model
## into collision shapes (built once per file, shared by every copy) and removes them from view.

class Part:
	var shape: ConvexPolygonShape3D
	## Place relative to `carrier`.
	var xf := Transform3D.IDENTITY
	## Name of the Spin_* node this part turns with, or "" for the model itself.
	var carrier := ""


static var _cache: Dictionary[String, Array] = {}


## Collision parts of the model, freeing its Col_* nodes. `root` must not be in the tree yet.
static func take_collision(root: Node3D, path: String) -> Array:
	var known := _cache.has(path)
	var parts: Array[Part] = []
	_walk(root, Transform3D.IDENTITY, "", parts, known)
	if not known:
		_cache[path] = parts
	return _cache[path]


static func _walk(node: Node, xf: Transform3D, carrier: String, parts: Array[Part], known: bool) -> void:
	for child in node.get_children():
		var n := child as Node3D
		if n == null:
			continue
		if n.name.begins_with("Col_"):
			var mi := n as MeshInstance3D
			if not known and mi != null and mi.mesh != null:
				var part := Part.new()
				part.shape = ConvexPolygonShape3D.new()
				part.shape.points = _points(mi.mesh)
				part.xf = xf * n.transform
				part.carrier = carrier
				parts.append(part)
			node.remove_child(n)
			n.free()
		elif n.name.begins_with("Spin_"):
			_walk(n, Transform3D.IDENTITY, String(n.name), parts, known)
		else:
			_walk(n, xf * n.transform, carrier, parts, known)


static func _points(mesh: Mesh) -> PackedVector3Array:
	var unique := {}
	for v in mesh.get_faces():
		unique[v.snappedf(0.001)] = true
	return PackedVector3Array(unique.keys())


static func add_shapes(body: CollisionObject3D, parts: Array, carrier := "") -> void:
	for part: Part in parts:
		if part.carrier != carrier:
			continue
		var node := CollisionShape3D.new()
		node.shape = part.shape
		node.transform = part.xf
		body.add_child(node)


## Largest distance of any solid point from the model's origin.
static func reach(root: Node3D, parts: Array) -> float:
	var out := 0.0
	for part: Part in parts:
		var xf := part.xf
		if not part.carrier.is_empty():
			var spin := root.find_child(part.carrier, true, false) as Node3D
			while spin != null and spin != root:
				xf = spin.transform * xf
				spin = spin.get_parent() as Node3D
		for point in part.shape.points:
			out = maxf(out, (xf * point).length())
	return out


## A number the modeller attached to a node (glTF extra), or `fallback`.
static func extra(node: Node, key: String, fallback: float) -> float:
	var extras: Variant = node.get_meta(&"extras", {})
	return float((extras as Dictionary).get(key, fallback)) if extras is Dictionary else fallback
