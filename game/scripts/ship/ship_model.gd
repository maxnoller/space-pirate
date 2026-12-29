class_name ShipModel
extends Node3D
## Visual model of a ship.
##
## Loads the glb named in docs/asset-contract.md when it exists (imported resource, or
## parsed at runtime with GLTFDocument if the project hasn't been re-imported yet) and
## falls back to a primitive placeholder exposing the same node names otherwise.
## Gameplay code only talks to the named markers (Cockpit_Eye, Thruster_Main, ...).

signal model_loaded(is_placeholder: bool)

const TURRET_RANGE := 900.0

@export var force_placeholder: bool = false
@export var ship_class: StringName = &"marlin"
## Use the merged mesh every ship of the class shares (ShipHull) instead of an own copy of the
## model. Right for everything but the ship the player sits in.
@export var shared := false

var is_placeholder := true
var model_path: String:
	get:
		return ShipHull.model_path(ship_class)
var visual_root: Node3D
var cockpit_eye: Node3D
var thruster_main: Node3D
var gun_muzzle: Node3D
var canopy: Node3D

var _bounds := AABB()
var _hull_mesh: MeshInstance3D
var _loaded := true
var _engine_glow: Array[BaseMaterial3D] = []
var _engine_glow_energy := PackedFloat32Array()


func _ready() -> void:
	if shared:
		_build_shared()
		return
	var root: Node3D = null
	if not force_placeholder:
		root = ShipHull.load_scene(ship_class)
	is_placeholder = root == null
	if root == null:
		root = PlaceholderShipBuilder.build()
	visual_root = root
	add_child(root)
	_strip_cameras_and_lights(root)

	var aabb := compute_local_aabb()
	_bounds = aabb
	cockpit_eye = _find_or_create("Cockpit_Eye",
		Vector3(0.0, aabb.end.y - aabb.size.y * 0.25, aabb.position.z + aabb.size.z * 0.35))
	thruster_main = _find_or_create("Thruster_Main", Vector3(0.0, aabb.get_center().y, aabb.end.z))
	gun_muzzle = _find_or_create("Gun_Muzzle", Vector3(0.0, aabb.position.y * 0.5, aabb.position.z))
	canopy = find_marker("Canopy")
	if canopy is GeometryInstance3D:
		# Glass shouldn't cast an opaque shadow over the cockpit.
		(canopy as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mi in _mesh_instances(visual_root):
		_fix_glass(mi)
		_collect_engine_glow(mi)
	_report(aabb)
	model_loaded.emit(is_placeholder)


func _build_shared() -> void:
	var hull := ShipHull.of(ship_class)
	is_placeholder = hull.is_placeholder
	_bounds = hull.bounds
	visual_root = Node3D.new()
	visual_root.name = "SharedHull"
	add_child(visual_root)
	_hull_mesh = MeshInstance3D.new()
	_hull_mesh.name = "Hull"
	_hull_mesh.mesh = hull.mesh
	visual_root.add_child(_hull_mesh)
	if not hull.turrets.is_empty():
		_build_turrets(hull)
	for marker_name in hull.markers:
		var marker := Marker3D.new()
		marker.name = marker_name
		marker.transform = hull.markers[marker_name]
		visual_root.add_child(marker)
	cockpit_eye = _find_or_create("Cockpit_Eye", Vector3(0.0, _bounds.end.y, _bounds.position.z * 0.5))
	thruster_main = _find_or_create("Thruster_Main", Vector3(0.0, _bounds.get_center().y, _bounds.end.z))
	gun_muzzle = _find_or_create("Gun_Muzzle", Vector3(0.0, _bounds.position.y * 0.5, _bounds.position.z))
	model_loaded.emit(is_placeholder)


## Up close the turrets are separate meshes that turn; far away they are part of the hull.
func _build_turrets(hull: ShipHull) -> void:
	_hull_mesh.visibility_range_begin = TURRET_RANGE
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = hull.body_mesh
	body.visibility_range_end = TURRET_RANGE
	visual_root.add_child(body)
	for turret in hull.turrets:
		var base := MeshInstance3D.new()
		base.name = turret.label
		base.mesh = turret.mesh
		base.transform = turret.xf
		base.visibility_range_end = TURRET_RANGE
		visual_root.add_child(base)
		var barrel := MeshInstance3D.new()
		barrel.name = turret.barrel_label
		barrel.mesh = turret.barrel_mesh
		barrel.transform = turret.barrel_xf
		barrel.visibility_range_end = TURRET_RANGE
		base.add_child(barrel)
		for muzzle_name in turret.muzzles:
			var muzzle := Marker3D.new()
			muzzle.name = muzzle_name
			muzzle.transform = turret.muzzles[muzzle_name]
			barrel.add_child(muzzle)


## Freighters show their containers, miners their ore, only while something is in the hold.
func set_loaded(loaded: bool) -> void:
	if loaded == _loaded:
		return
	_loaded = loaded
	if _hull_mesh != null:
		var hull := ShipHull.of(ship_class)
		_hull_mesh.mesh = hull.mesh if loaded else hull.empty_mesh
	elif visual_root != null:
		for node in visual_root.find_children("Cargo_*", "Node3D", true, false):
			(node as Node3D).visible = loaded


## Bounds of the hull in ship space, measured once at load.
func get_bounds() -> AABB:
	return _bounds


## Every Gun_Muzzle, Gun_Muzzle_2, ... for the primary guns, or only the first one.
func get_gun_muzzles(nose_only := false) -> Array[Node3D]:
	var out: Array[Node3D] = []
	if not nose_only and visual_root != null:
		for node in visual_root.find_children("Gun_Muzzle*", "Node3D", true, false):
			out.append(node as Node3D)
	if out.is_empty():
		out.append(gun_muzzle)
	return out


## Imported alpha-blended materials ("alpha + depth pre-pass", sometimes with alpha
## to coverage) put a screen-door pattern over everything seen through the canopy from
## inside. Replace them with a plain alpha-blended glass that keeps the authored tint.
func _fix_glass(mi: MeshInstance3D) -> void:
	for i in mi.mesh.get_surface_count():
		var mat := mi.get_active_material(i) as BaseMaterial3D
		if mat == null or mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
			continue
		mi.set_surface_override_material(i, make_glass(mat))


static func make_glass(mat: BaseMaterial3D) -> StandardMaterial3D:
	var glass := StandardMaterial3D.new()
	glass.resource_name = mat.resource_name
	# Keep the authored tint and opacity, but darken the diffuse part so sunlight makes
	# the glass reflective instead of milky.
	var tint := mat.albedo_color
	glass.albedo_color = Color(tint.r * 0.3, tint.g * 0.3, tint.b * 0.3, tint.a)
	glass.disable_receive_shadows = true  # avoids shadow acne on the curved glass
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass.metallic = 0.0
	glass.roughness = 0.05
	glass.metallic_specular = 0.6
	return glass


## Gives this ship its own copy of the nozzle glow so it can follow the throttle.
func _collect_engine_glow(mi: MeshInstance3D) -> void:
	for i in mi.mesh.get_surface_count():
		var mat := mi.get_active_material(i) as BaseMaterial3D
		if mat == null or not mat.resource_name.begins_with("Engine_Glow"):
			continue
		var own := mat.duplicate() as BaseMaterial3D
		mi.set_surface_override_material(i, own)
		_engine_glow.append(own)
		_engine_glow_energy.append(own.emission_energy_multiplier)


## 1 = as authored.
func set_engine_glow(level: float) -> void:
	for i in _engine_glow.size():
		_engine_glow[i].emission_energy_multiplier = _engine_glow_energy[i] * level


func find_marker(marker_name: String) -> Node3D:
	if visual_root == null:
		return null
	if visual_root.name == marker_name:
		return visual_root
	return visual_root.find_child(marker_name, true, false) as Node3D


## Bounding box of all meshes, in this node's local space (= ship space). Effects that live in
## world space (`top_level`, like the exhaust trail) are not part of the hull.
func compute_local_aabb() -> AABB:
	var inv := global_transform.affine_inverse()
	var result := AABB()
	var first := true
	for mi in _mesh_instances(self):
		if _is_detached(mi):
			continue
		var box: AABB = (inv * mi.global_transform) * mi.get_aabb()
		if first:
			result = box
			first = false
		else:
			result = result.merge(box)
	if first:
		return AABB(Vector3(-4.0, -1.0, -5.0), Vector3(8.0, 2.0, 10.0))
	return result


## Position of a marker in ship space.
func marker_local_position(marker: Node3D) -> Vector3:
	return global_transform.affine_inverse() * marker.global_position


static func load_model(path: String) -> Node3D:
	if path.is_empty():
		return null
	if ResourceLoader.exists(path):
		var res: Resource = load(path)
		if res is PackedScene:
			var inst := (res as PackedScene).instantiate()
			if inst is Node3D:
				return inst as Node3D
			if inst != null:
				inst.free()
	if FileAccess.file_exists(path):
		# Present on disk but not imported (fresh checkout without an editor import):
		# parse the glTF at runtime instead.
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		var err := doc.append_from_file(ProjectSettings.globalize_path(path), state)
		if err == OK:
			var scene := doc.generate_scene(state)
			if scene is Node3D:
				print("[ShipModel] loaded %s at runtime via GLTFDocument (run --import to cache it)" % path)
				return scene as Node3D
		push_warning("[ShipModel] failed to load %s (error %d), using placeholder" % [path, err])
	return null


func _find_or_create(marker_name: String, fallback_position: Vector3) -> Node3D:
	var node := find_marker(marker_name)
	if node != null:
		return node
	if not is_placeholder:
		push_warning("[ShipModel] '%s' missing in %s, using an estimated position" % [marker_name, model_path])
	var marker := Marker3D.new()
	marker.name = marker_name
	marker.position = fallback_position
	add_child(marker)
	return marker


func _strip_cameras_and_lights(root: Node) -> void:
	# Blender exports may carry cameras, lights or trimesh colliders; the game provides its own
	# lightweight convex/compound proxy collision in ShipController.
	for child in root.find_children("*", "Camera3D", true, false):
		child.queue_free()
	for child in root.find_children("*", "Light3D", true, false):
		child.queue_free()
	for child in root.find_children("*", "CollisionObject3D", true, false):
		child.queue_free()
	for child in root.find_children("*", "CollisionShape3D", true, false):
		child.queue_free()


func get_warmup_materials() -> Array[Material]:
	var mats: Array[Material] = []
	if visual_root == null:
		return mats
	for mi in _mesh_instances(visual_root):
		if mi.material_override != null and mi.material_override not in mats:
			mats.append(mi.material_override)
		for i in mi.mesh.get_surface_count():
			var m := mi.get_active_material(i)
			if m != null and m not in mats:
				mats.append(m)
	return mats


func _is_detached(node: Node3D) -> bool:
	var at: Node = node
	while at != null and at != self:
		if at is Node3D and (at as Node3D).top_level:
			return true
		at = at.get_parent()
	return false


func _mesh_instances(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi.mesh != null and mi.visible:
			out.append(mi)
	return out


func _report(aabb: AABB) -> void:
	var source := "placeholder" if is_placeholder else model_path
	var eye := marker_local_position(cockpit_eye)
	var muzzle := marker_local_position(gun_muzzle)
	var thruster := marker_local_position(thruster_main)
	print("[ShipModel] source=%s size=(%.2f x %.2f x %.2f) m aabb_z=[%.2f, %.2f]" % [
		source, aabb.size.x, aabb.size.y, aabb.size.z, aabb.position.z, aabb.end.z])
	print("[ShipModel] Cockpit_Eye=%s Gun_Muzzle=%s Thruster_Main=%s Canopy=%s" % [
		eye, muzzle, thruster, "yes" if canopy != null else "no"])
	if muzzle.z > thruster.z:
		push_warning("[ShipModel] Gun_Muzzle is behind Thruster_Main: model seems to face +Z instead of -Z")
	if not aabb.grow(0.05).has_point(eye):
		push_warning("[ShipModel] Cockpit_Eye lies outside the model bounds")
