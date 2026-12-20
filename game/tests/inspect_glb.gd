extends SceneTree
## Dumps the ship glb's node tree, mesh bounds and materials (debug helper).
## godot-standard-4.6.2 --headless --path game -s res://tests/inspect_glb.gd

func _initialize() -> void:
	_go.call_deferred()

func _go() -> void:
	var ps := load("res://assets/ships/marlin/marlin.glb") as PackedScene
	var root := ps.instantiate() as Node3D
	get_root().add_child(root)
	_dump(root, 0)
	quit()

func _dump(n: Node, depth: int) -> void:
	var line := "  ".repeat(depth) + "%s (%s)" % [n.name, n.get_class()]
	if n is Node3D:
		var n3 := n as Node3D
		line += " pos=%s rot=%s scale=%s" % [n3.global_position.snapped(Vector3.ONE * 0.01), n3.global_rotation_degrees.snapped(Vector3.ONE * 0.1), n3.scale.snapped(Vector3.ONE * 0.01)]
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var aabb := mi.global_transform * mi.get_aabb()
		line += "\n" + "  ".repeat(depth + 1) + "aabb=%s..%s tris~%d" % [aabb.position.snapped(Vector3.ONE * 0.01), aabb.end.snapped(Vector3.ONE * 0.01), _tris(mi.mesh)]
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s)
			if mat is StandardMaterial3D:
				var sm := mat as StandardMaterial3D
				line += "\n" + "  ".repeat(depth + 1) + "mat %s albedo=%s transp=%d emission=%s x%.2f cull=%d" % [sm.resource_name, sm.albedo_color, sm.transparency, sm.emission if sm.emission_enabled else "off", sm.emission_energy_multiplier, sm.cull_mode]
	print(line)
	for c in n.get_children():
		_dump(c, depth + 1)

func _tris(m: Mesh) -> int:
	var t := 0
	for s in m.get_surface_count():
		var arr := m.surface_get_arrays(s)
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		t += idx.size() / 3 if idx.size() > 0 else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return t
