extends Node3D
## Game entry point: registers input, applies graphics/vsync settings, warms up shaders
## and baked textures behind a loading curtain, and starts capture mode if requested
## (`-- --capture=<dir>`).

@onready var space_env: SpaceEnvironment = $SpaceEnvironment
@onready var station: SpaceStation = $Station
@onready var asteroids: AsteroidField = $AsteroidField
@onready var ship: ShipController = $PlayerShip
@onready var flight_input: PlayerFlightInput = $PlayerInput
@onready var camera_rig: CameraRig = $CameraRig
@onready var space_dust: SpaceDust = $SpaceDust
@onready var hud: Hud = $HUD

var graphics_settings := GraphicsSettings.new()
var warmup: ShaderWarmup
var _capture_dir := ""


func _enter_tree() -> void:
	GameInput.register_defaults()
	if "--placeholder-ship" in OS.get_cmdline_user_args():
		($PlayerShip/Model as ShipModel).force_placeholder = true


func _ready() -> void:
	GraphicsSettings.apply_vsync_from_args()
	var initial_q := GraphicsSettings.quality_from_args(GraphicsSettings.Quality.HIGH)
	graphics_settings.apply(initial_q, get_viewport(), space_env, asteroids, space_dust)
	hud.perf.graphics_settings = graphics_settings

	_capture_dir = _capture_dir_from_args()
	if not _capture_dir.is_empty():
		# CaptureDirector configures scripted input and vsync right away so no mouse capture happens.
		var director := CaptureDirector.new()
		director.name = "CaptureDirector"
		director.output_dir = _capture_dir
		director.ship = ship
		director.flight_input = flight_input
		director.camera_rig = camera_rig
		director.hud = hud
		director.graphics_settings = graphics_settings
		warmup = _create_warmup()
		director.warmup = warmup
		add_child(director)
		warmup.start()
		return

	warmup = _create_warmup()
	warmup.finished.connect(_on_warmup_finished, CONNECT_ONE_SHOT)
	warmup.start()


func _create_warmup() -> ShaderWarmup:
	var w := ShaderWarmup.new()
	w.name = "ShaderWarmup"
	w.space_env = space_env
	w.station = station
	w.asteroids = asteroids
	w.ship = ship
	w.camera_rig = camera_rig
	w.hud = hud
	add_child(w)
	return w


func _on_warmup_finished() -> void:
	flight_input.set_mouse_captured(true)
	hud.perf.reset_history()
	hud.overlay.toast("F1 CONTROLS  ·  F2 PERF  ·  F3 QUALITY")


func _unhandled_input(event: InputEvent) -> void:
	if not _capture_dir.is_empty():
		return
	if event.is_action_pressed(GameInput.CYCLE_QUALITY):
		graphics_settings.cycle(get_viewport(), space_env, asteroids, space_dust)
		hud.overlay.toast("QUALITY: " + graphics_settings.get_quality_name())


static func _capture_dir_from_args() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			var dir := arg.trim_prefix("--capture=")
			if dir.is_relative_path():
				dir = OS.get_environment("PWD").path_join(dir)
			return dir
		if arg == "--capture":
			return OS.get_environment("PWD").path_join("captures")
	return ""
