class_name GraphicsSettings
extends RefCounted
## Turns the graphics options into engine calls. Presets are plain sets of options, so the settings
## menu, F3 and `--quality=low|medium|high` all end up in apply_options(). VSync has its own flag,
## `--vsync=on|off|adaptive|mailbox`.

enum Quality { LOW, MEDIUM, HIGH, CUSTOM }

const QUALITY_NAMES := ["LOW", "MEDIUM", "HIGH", "CUSTOM"]
const PRESET_IDS: Array[StringName] = [&"low", &"medium", &"high", &"custom"]

## High is the default: out-of-the-box visual quality must match or exceed the baseline.
const PRESETS := {
	&"low": {&"graphics/msaa": &"off", &"graphics/post_aa": &"fxaa", &"graphics/shadows": &"low", &"graphics/glow": &"low",
		&"graphics/reflections": &"low", &"graphics/model_detail": &"low", &"graphics/asteroid_distance": &"low",
		&"graphics/asteroid_detail": &"low", &"graphics/dust": &"low", &"graphics/anisotropic": &"2x"},
	&"medium": {&"graphics/msaa": &"2x", &"graphics/post_aa": &"fxaa", &"graphics/shadows": &"medium", &"graphics/glow": &"medium",
		&"graphics/reflections": &"medium", &"graphics/model_detail": &"medium", &"graphics/asteroid_distance": &"medium",
		&"graphics/asteroid_detail": &"medium", &"graphics/dust": &"medium", &"graphics/anisotropic": &"4x"},
	&"high": {&"graphics/msaa": &"4x", &"graphics/post_aa": &"off", &"graphics/shadows": &"high", &"graphics/glow": &"high",
		&"graphics/reflections": &"medium", &"graphics/model_detail": &"high", &"graphics/asteroid_distance": &"high",
		&"graphics/asteroid_detail": &"high", &"graphics/dust": &"high", &"graphics/anisotropic": &"4x"},
}

const VSYNC_MODES := {&"off": DisplayServer.VSYNC_DISABLED, &"on": DisplayServer.VSYNC_ENABLED,
	&"adaptive": DisplayServer.VSYNC_ADAPTIVE, &"mailbox": DisplayServer.VSYNC_MAILBOX}

const _MSAA := {&"off": Viewport.MSAA_DISABLED, &"2x": Viewport.MSAA_2X, &"4x": Viewport.MSAA_4X, &"8x": Viewport.MSAA_8X}
const _POST_AA := {&"off": Viewport.SCREEN_SPACE_AA_DISABLED, &"fxaa": Viewport.SCREEN_SPACE_AA_FXAA, &"smaa": Viewport.SCREEN_SPACE_AA_SMAA}
const _ANISOTROPIC := {&"off": Viewport.ANISOTROPY_DISABLED, &"2x": Viewport.ANISOTROPY_2X, &"4x": Viewport.ANISOTROPY_4X,
	&"8x": Viewport.ANISOTROPY_8X, &"16x": Viewport.ANISOTROPY_16X}
const _RADIANCE := {&"low": Sky.RADIANCE_SIZE_128, &"medium": Sky.RADIANCE_SIZE_256, &"high": Sky.RADIANCE_SIZE_512}
const _GLOW_LEVELS := {
	&"low": [0.0, 0.5, 0.9, 0.7, 0.0, 0.0, 0.0],
	&"medium": [0.0, 0.4, 0.9, 1.0, 0.65, 0.0, 0.0],
	&"high": [0.0, 0.4, 0.9, 1.0, 0.7, 0.4, 0.2],
}
## Pixels of error a mesh may show before it switches to a more detailed shape.
const _LOD_THRESHOLD := {&"low": 4.0, &"medium": 2.0, &"high": 1.0}
const _ASTEROID_RANGE := {&"low": 7500.0, &"medium": 10000.0, &"high": 12000.0, &"ultra": 18000.0}
## [far belt, near rocks]: distance up to which the detailed mesh is used.
const _ASTEROID_LOD := {&"low": [2800.0, 700.0], &"medium": [3800.0, 950.0], &"high": [4800.0, 1200.0], &"ultra": [7500.0, 2000.0]}
const _DUST := {&"off": 0, &"low": 700, &"medium": 1100, &"high": 1600}

var quality: Quality = Quality.HIGH


## "" without a valid --quality argument.
static func preset_from_args() -> StringName:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--quality="):
			match arg.trim_prefix("--quality=").to_lower():
				"low":
					return &"low"
				"medium", "med":
					return &"medium"
				"high":
					return &"high"
	return &""


## "" without a valid --vsync argument.
static func vsync_from_args() -> StringName:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--vsync="):
			match arg.trim_prefix("--vsync=").to_lower():
				"off", "disabled", "0":
					return &"off"
				"on", "enabled", "fifo", "1":
					return &"on"
				"adaptive", "2":
					return &"adaptive"
				"mailbox", "3":
					return &"mailbox"
	return &""


static func vsync_mode_name() -> String:
	match DisplayServer.window_get_vsync_mode():
		DisplayServer.VSYNC_DISABLED:
			return "OFF"
		DisplayServer.VSYNC_ENABLED:
			return "FIFO"
		DisplayServer.VSYNC_ADAPTIVE:
			return "ADAPTIVE"
		DisplayServer.VSYNC_MAILBOX:
			return "MAILBOX"
	return "UNKNOWN"


func get_quality_name() -> String:
	return QUALITY_NAMES[quality]


## Low, Medium, High, Low... Custom goes on to Low.
static func next_preset(id: StringName) -> StringName:
	return PRESET_IDS[(PRESET_IDS.find(id) + 1) % 3] if id != &"custom" else &"low"


## The preset these options add up to, or &"custom".
static func matching_preset(options: Dictionary) -> StringName:
	for id: StringName in PRESETS:
		if PRESETS[id].keys().all(func(key: StringName) -> bool: return options.get(key) == PRESETS[id][key]):
			return id
	return &"custom"


func apply(new_quality: Quality, viewport: Viewport, space_env: SpaceEnvironment,
		asteroids: AsteroidField, dust: SpaceDust) -> void:
	apply_options(PRESETS[PRESET_IDS[new_quality]], viewport, space_env, asteroids, dust)


## `options`: every key of a preset. Objects that do not exist in the scene may be null.
func apply_options(options: Dictionary, viewport: Viewport, space_env: SpaceEnvironment,
		asteroids: AsteroidField, dust: SpaceDust) -> void:
	quality = PRESET_IDS.find(matching_preset(options)) as Quality
	if viewport != null:
		viewport.msaa_3d = _MSAA[options[&"graphics/msaa"]]
		viewport.screen_space_aa = _POST_AA[options[&"graphics/post_aa"]]
		viewport.use_taa = false
		viewport.mesh_lod_threshold = _LOD_THRESHOLD[options[&"graphics/model_detail"]]
		viewport.anisotropic_filtering_level = _ANISOTROPIC[options[&"graphics/anisotropic"]]
	if space_env != null:
		_apply_shadows(options[&"graphics/shadows"], space_env.sun)
		if space_env.world_environment != null:
			_apply_sky(options, space_env.world_environment.environment)
	if asteroids != null:
		var lod: Array = _ASTEROID_LOD[options[&"graphics/asteroid_detail"]]
		asteroids.apply_quality(_ASTEROID_RANGE[options[&"graphics/asteroid_distance"]], lod[0], lod[1])
	if dust != null:
		dust.set_mote_count(_DUST[options[&"graphics/dust"]])


static func _apply_shadows(level: StringName, sun: DirectionalLight3D) -> void:
	var headless := DisplayServer.get_name() == "headless"
	if sun != null:
		sun.shadow_enabled = level != &"off"
	match level:
		&"low":
			if not headless:
				RenderingServer.directional_shadow_atlas_set_size(1024, true)
				RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW)
			if sun != null:
				sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
				sun.directional_shadow_max_distance = 450.0
				sun.directional_shadow_blend_splits = false
				sun.directional_shadow_split_1 = 0.08
		&"medium":
			if not headless:
				RenderingServer.directional_shadow_atlas_set_size(2048, true)
				RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
			if sun != null:
				sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
				sun.directional_shadow_max_distance = 700.0
				sun.directional_shadow_blend_splits = true
				sun.directional_shadow_split_1 = 0.025
				sun.directional_shadow_split_2 = 0.09
				sun.directional_shadow_split_3 = 0.32
		&"high":
			if not headless:
				RenderingServer.directional_shadow_atlas_set_size(4096, true)
				RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
			if sun != null:
				sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
				sun.directional_shadow_max_distance = 900.0
				sun.directional_shadow_blend_splits = true
				sun.directional_shadow_split_1 = 0.02
				sun.directional_shadow_split_2 = 0.08
				sun.directional_shadow_split_3 = 0.3


static func _apply_sky(options: Dictionary, env: Environment) -> void:
	var glow: StringName = options[&"graphics/glow"]
	env.glow_enabled = glow != &"off"
	if env.glow_enabled:
		var levels: Array = _GLOW_LEVELS[glow]
		for i in levels.size():
			env.set_glow_level(i, levels[i])
		if DisplayServer.get_name() != "headless":
			RenderingServer.environment_glow_set_use_bicubic_upscale(glow == &"high")
	if env.sky != null:
		env.sky.radiance_size = _RADIANCE[options[&"graphics/reflections"]]
