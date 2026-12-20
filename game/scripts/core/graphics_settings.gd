class_name GraphicsSettings
extends RefCounted
## Runtime graphics quality presets (Low / Medium / High) and VSync configuration.
## Default is HIGH so out-of-the-box visual quality matches or exceeds the baseline.
## Can be selected via CLI (`--quality=low|medium|high`, `--vsync=on|off|adaptive|mailbox`)
## or cycled at runtime with F3.

enum Quality { LOW, MEDIUM, HIGH }

const QUALITY_NAMES := ["LOW", "MEDIUM", "HIGH"]

var quality: Quality = Quality.HIGH


static func quality_from_args(default_quality: Quality = Quality.HIGH) -> Quality:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--quality="):
			match arg.trim_prefix("--quality=").to_lower():
				"low":
					return Quality.LOW
				"medium", "med":
					return Quality.MEDIUM
				"high":
					return Quality.HIGH
	return default_quality


static func apply_vsync_from_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--vsync="):
			match arg.trim_prefix("--vsync=").to_lower():
				"off", "disabled", "0":
					DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
				"on", "enabled", "fifo", "1":
					DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
				"adaptive", "2":
					DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ADAPTIVE)
				"mailbox", "3":
					DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_MAILBOX)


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


func cycle(viewport: Viewport, space_env: SpaceEnvironment, asteroids: AsteroidField, dust: SpaceDust) -> Quality:
	var next_q := ((int(quality) + 1) % 3) as Quality
	apply(next_q, viewport, space_env, asteroids, dust)
	return quality


func apply(new_quality: Quality, viewport: Viewport, space_env: SpaceEnvironment,
		asteroids: AsteroidField, dust: SpaceDust) -> void:
	quality = new_quality
	var is_headless := DisplayServer.get_name() == "headless"

	var env: Environment = space_env.world_environment.environment if (space_env != null and space_env.world_environment != null) else null
	var sun: DirectionalLight3D = space_env.sun if space_env != null else null

	match quality:
		Quality.LOW:
			if viewport != null:
				viewport.msaa_3d = Viewport.MSAA_DISABLED
				viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
				viewport.use_taa = false
			if not is_headless:
				RenderingServer.directional_shadow_atlas_set_size(1024, true)
				RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW)
				RenderingServer.environment_glow_set_use_bicubic_upscale(false)
			if sun != null:
				sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
				sun.directional_shadow_max_distance = 450.0
				sun.directional_shadow_blend_splits = false
				sun.directional_shadow_split_1 = 0.08
			if env != null:
				env.glow_enabled = true
				_set_glow_levels(env, [0.0, 0.5, 0.9, 0.7, 0.0, 0.0, 0.0])
				if env.sky != null:
					env.sky.radiance_size = Sky.RADIANCE_SIZE_128
			if asteroids != null:
				asteroids.apply_quality(7500.0, 2800.0, 700.0)
			if dust != null:
				dust.set_mote_count(700)

		Quality.MEDIUM:
			if viewport != null:
				viewport.msaa_3d = Viewport.MSAA_2X
				viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
				viewport.use_taa = false
			if not is_headless:
				RenderingServer.directional_shadow_atlas_set_size(2048, true)
				RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
				RenderingServer.environment_glow_set_use_bicubic_upscale(false)
			if sun != null:
				sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
				sun.directional_shadow_max_distance = 700.0
				sun.directional_shadow_blend_splits = true
				sun.directional_shadow_split_1 = 0.025
				sun.directional_shadow_split_2 = 0.09
				sun.directional_shadow_split_3 = 0.32
			if env != null:
				env.glow_enabled = true
				_set_glow_levels(env, [0.0, 0.4, 0.9, 1.0, 0.65, 0.0, 0.0])
				if env.sky != null:
					env.sky.radiance_size = Sky.RADIANCE_SIZE_256
			if asteroids != null:
				asteroids.apply_quality(10000.0, 3800.0, 950.0)
			if dust != null:
				dust.set_mote_count(1100)

		Quality.HIGH:
			if viewport != null:
				viewport.msaa_3d = Viewport.MSAA_4X
				viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
				viewport.use_taa = false
			if not is_headless:
				RenderingServer.directional_shadow_atlas_set_size(4096, true)
				RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
				RenderingServer.environment_glow_set_use_bicubic_upscale(true)
			if sun != null:
				sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
				sun.directional_shadow_max_distance = 900.0
				sun.directional_shadow_blend_splits = true
				sun.directional_shadow_split_1 = 0.02
				sun.directional_shadow_split_2 = 0.08
				sun.directional_shadow_split_3 = 0.3
			if env != null:
				env.glow_enabled = true
				_set_glow_levels(env, [0.0, 0.4, 0.9, 1.0, 0.7, 0.4, 0.2])
				if env.sky != null:
					env.sky.radiance_size = Sky.RADIANCE_SIZE_256
			if asteroids != null:
				asteroids.apply_quality(12000.0, 4800.0, 1200.0)
			if dust != null:
				dust.set_mote_count(1600)


static func _set_glow_levels(env: Environment, levels: Array[float]) -> void:
	for i in levels.size():
		env.set_glow_level(i, levels[i])
