class_name ShaderWarmup
extends Node
## Pre-bakes static procedural sky/planet textures once on the GPU, waits for async
## NoiseTexture2D uploads, and warms up all scene materials/shaders/MultiMesh/ImmediateMesh/UI
## pipelines behind a loading curtain so gameplay starts without first-frame or mid-flight hitches.

signal finished

const NEBULA_BAKE_SIZE := Vector2i(3072, 1536)

var is_done := false

var space_env: SpaceEnvironment
var sector_view: SectorView
var travel_effect: TravelEffect
var transition: Transition
var asteroids: AsteroidField
var ship: ShipController
var camera_rig: CameraRig
var hud: Hud
var combat_effects: CombatEffects
var projectiles: ProjectileSystem

var _curtain_layer: CanvasLayer
var _warmup_rig: Node3D
var _bake_viewports: Array[SubViewport] = []


func start() -> void:
	if DisplayServer.get_name() == "headless":
		is_done = true
		finished.emit()
		return
	_create_curtain()
	_run.call_deferred()


func _create_curtain() -> void:
	_curtain_layer = CanvasLayer.new()
	_curtain_layer.name = "WarmupCurtain"
	_curtain_layer.layer = 100
	var bg := ColorRect.new()
	bg.color = Color(0.0, 0.008, 0.016, 1.0)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_curtain_layer.add_child(bg)

	var label := Label.new()
	label.text = "INITIALIZING SYSTEMS..."
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_color_override("font_color", Color(0.55, 0.95, 1.0, 0.85))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_curtain_layer.add_child(label)
	add_child(_curtain_layer)


func _run() -> void:
	# 1. Kick off 1-shot GPU bakes for the static sky nebula and static planet surface.
	var nebula_vp: SubViewport = null
	var planet_vp: SubViewport = null
	if space_env != null:
		nebula_vp = _spawn_bake_viewport("NebulaBake", NEBULA_BAKE_SIZE, SpaceEnvironment.NEBULA_BAKE_SHADER,
			space_env.get_nebula_bake_parameters())
		if space_env.planet != null:
			planet_vp = _spawn_bake_viewport("PlanetBake", Vector2i(2048, 1024), Planet.BAKE_SHADER)

	# 2. Spawn tiny warmup geometry in front of the camera (hidden behind the loading curtain)
	#    for every unique material, MultiMesh variant, and ImmediateMesh trail material.
	_spawn_warmup_rig()
	if travel_effect != null:
		travel_effect._amount = 0.5
	if transition != null:
		transition._cover = 0.5

	# 3. Briefly enable UI overlays behind the opaque curtain so fonts and StyleBox pipelines compile.
	var help_was_visible := hud != null and hud.help != null and hud.help.visible
	var perf_was_visible := hud != null and hud.perf != null and hud.perf.visible
	if hud != null:
		if hud.help != null:
			hud.help.visible = true
		if hud.perf != null:
			hud.perf.visible = true

	# 4. Wait for NoiseTexture2D worker threads so asteroid textures upload before gameplay.
	if asteroids != null:
		for ntex in asteroids.get_noise_textures():
			if ntex != null and ntex.get_image() == null:
				await ntex.changed

	# 5. Render frames so GPU bakes complete and Vulkan caches all ubershaders & pipelines.
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw

	if nebula_vp != null:
		var nimg := nebula_vp.get_texture().get_image()
		if nimg != null and not nimg.is_empty():
			if nimg.get_format() == Image.FORMAT_RGBAF:
				nimg.convert(Image.FORMAT_RGBAH)
			space_env.set_baked_nebula(ImageTexture.create_from_image(nimg))
	if planet_vp != null and space_env != null and space_env.planet != null:
		var pimg := planet_vp.get_texture().get_image()
		if pimg != null and not pimg.is_empty():
			if pimg.get_format() == Image.FORMAT_RGBAF:
				pimg.convert(Image.FORMAT_RGBAH)
			space_env.planet.set_baked_surface(ImageTexture.create_from_image(pimg))

	# Free bake viewports immediately after copying their textures.
	for vp in _bake_viewports:
		if is_instance_valid(vp):
			vp.queue_free()
	_bake_viewports.clear()

	# Two more frames so the sky radiance cubemap updates with the baked nebula and
	# the baked planet_surface shader pipeline compiles while still behind the curtain.
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw

	# Restore UI overlay visibility and tear down temporary warmup objects.
	if hud != null:
		if hud.help != null:
			hud.help.visible = help_was_visible
		if hud.perf != null:
			hud.perf.visible = perf_was_visible
	if is_instance_valid(_warmup_rig):
		_warmup_rig.queue_free()
		_warmup_rig = null
	if is_instance_valid(_curtain_layer):
		_curtain_layer.queue_free()
		_curtain_layer = null

	is_done = true
	finished.emit()


func _spawn_bake_viewport(vp_name: String, tex_size: Vector2i, shader: Shader,
		parameters := {}) -> SubViewport:
	var vp := SubViewport.new()
	vp.name = vp_name
	vp.size = tex_size
	vp.use_hdr_2d = true
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER
	var rect := ColorRect.new()
	rect.size = Vector2(tex_size)
	var mat := ShaderMaterial.new()
	mat.shader = shader
	for key: String in parameters:
		mat.set_shader_parameter(key, parameters[key])
	rect.material = mat
	vp.add_child(rect)
	add_child(vp)
	_bake_viewports.append(vp)
	return vp


## The real meshes of all ship classes, tiny: pipelines depend on the vertex format too.
func _add_ship_hulls() -> void:
	var i := 0
	for ship_class: StringName in GameData.SHIP_CLASSES:
		var mi := MeshInstance3D.new()
		mi.mesh = ShipHull.of(ship_class).mesh
		mi.scale = Vector3.ONE * 0.01
		mi.position = Vector3(i * 0.3 - 0.6, 0.6, 0.0)
		_warmup_rig.add_child(mi)
		i += 1


## A whole station, tiny: its materials are shared by all the others.
func _add_model(path: String) -> void:
	var model := ShipModel.load_model(path)
	if model == null:
		return
	ModelParts.take_collision(model, path)
	model.scale = Vector3.ONE * 0.0004
	model.position = Vector3(0.6, -0.5, 0.0)
	_warmup_rig.add_child(model)


func _spawn_warmup_rig() -> void:
	if camera_rig == null or camera_rig.camera == null:
		return
	_warmup_rig = Node3D.new()
	_warmup_rig.name = "WarmupRig"
	_warmup_rig.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	# Place right in front of the active camera so every material is inside the frustum
	# (visually occluded by the fullscreen loading curtain).
	_warmup_rig.position = Vector3(0.0, 0.0, -3.0)
	camera_rig.camera.add_child(_warmup_rig)

	var mats: Array[Material] = []
	if ship != null and ship.model != null:
		for m in ship.model.get_warmup_materials():
			if m not in mats:
				mats.append(m)
	mats.append(JumpGate.get_portal_material())
	if sector_view != null:
		_add_ship_hulls()
		_add_model("res://assets/stations/trade_hub.glb")
		_add_model("res://assets/stations/solar_plant.glb")
	if space_env != null and space_env.planet != null:
		for m in space_env.planet.get_warmup_materials():
			if m not in mats:
				mats.append(m)

	mats.append_array(TargetDrone.get_warmup_materials())
	if ship != null and ship.weapon != null:
		mats.append(ship.weapon.get_flash_material())
	if ship != null and ship.heavy_weapon != null:
		mats.append(ship.heavy_weapon.get_flash_material())

	var quad := QuadMesh.new()
	quad.size = Vector2(0.15, 0.15)
	for i in mats.size():
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.material_override = mats[i]
		mi.position = Vector3((i % 6 - 2.5) * 0.2, (i / 6 - 1.0) * 0.2, 0.0)
		_warmup_rig.add_child(mi)

	# Asteroid material: warm both single MeshInstance and MultiMesh variants.
	if asteroids != null and asteroids.get_material() != null:
		var amat := asteroids.get_material()
		var ami := MeshInstance3D.new()
		ami.mesh = quad
		ami.material_override = amat
		ami.position = Vector3(0.0, -0.5, 0.0)
		_warmup_rig.add_child(ami)

		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = quad
		mm.instance_count = 1
		mm.set_instance_transform(0, Transform3D.IDENTITY)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = amat
		mmi.position = Vector3(0.2, -0.5, 0.0)
		_warmup_rig.add_child(mmi)

	# Tracers, sparks and glows: MultiMesh with per-instance colors (empty until the first shot).
	var batch_mats: Array[Material] = []
	if combat_effects != null:
		batch_mats.append_array(combat_effects.get_batch_materials())
	if sector_view != null:
		batch_mats.append_array(sector_view.glows.get_batch_materials())
	if projectiles != null:
		batch_mats.append(projectiles.get_material())
	if ship != null:
		for node in ship.find_children("*", "RcsJets", true, false):
			batch_mats.append((node as RcsJets).get_material())
	for bmat in batch_mats:
		var batch := CombatEffects.make_batch(_warmup_rig, "BatchWarmup", bmat, 1)
		batch.set_instance_transform(0, Transform3D(Basis.from_scale(Vector3.ONE * 0.1), Vector3.ZERO))
		batch.set_instance_color(0, Color.WHITE)
		batch.visible_instance_count = 1

	# ExhaustTrail ImmediateMesh additive vertex-color material (otherwise not drawn until moving).
	if ship != null:
		for node in ship.find_children("*", "ExhaustTrail", true, false):
			var trail := node as ExhaustTrail
			var tmat := trail.get_trail_material()
			if tmat != null:
				var imesh := ImmediateMesh.new()
				imesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, tmat)
				imesh.surface_set_color(Color(0.2, 0.4, 0.8, 1.0))
				imesh.surface_set_uv(Vector2.ZERO)
				imesh.surface_add_vertex(Vector3(-0.05, -0.05, 0.0))
				imesh.surface_set_color(Color(0.2, 0.4, 0.8, 1.0))
				imesh.surface_set_uv(Vector2.ZERO)
				imesh.surface_add_vertex(Vector3(0.05, -0.05, 0.0))
				imesh.surface_set_color(Color(0.2, 0.4, 0.8, 1.0))
				imesh.surface_set_uv(Vector2.ZERO)
				imesh.surface_add_vertex(Vector3(-0.05, 0.05, 0.0))
				imesh.surface_set_color(Color(0.2, 0.4, 0.8, 1.0))
				imesh.surface_set_uv(Vector2.ZERO)
				imesh.surface_add_vertex(Vector3(0.05, 0.05, 0.0))
				imesh.surface_end()
				var tmi := MeshInstance3D.new()
				tmi.mesh = imesh
				tmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				tmi.position = Vector3(-0.2, -0.5, 0.0)
				_warmup_rig.add_child(tmi)
				break
