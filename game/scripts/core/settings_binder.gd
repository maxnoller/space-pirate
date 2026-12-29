class_name SettingsBinder
extends Node
## Pushes the player's settings into the objects of a 3D scene and keeps them up to date. Consumers
## stay simple: they have a property, and this is the one place that knows which setting feeds it.
## Leave out what the scene does not have. Call refresh() after replacing one of the objects.

var graphics_settings: GraphicsSettings
var space_env: SpaceEnvironment
var asteroids: AsteroidField
var dust: SpaceDust
var ship: ShipController
var camera_rig: CameraRig
var flight_input: PlayerFlightInput
var hud: Hud
var aim_assist: AimAssist
var travel_effect: TravelEffect
var transition: Transition

## The scene's own values are what 100 % means.
var _base: Dictionary[StringName, float] = {}
var _rumble: GamepadRumble


func _ready() -> void:
	if graphics_settings == null:
		graphics_settings = GraphicsSettings.new()
	if camera_rig != null:
		for property: StringName in [&"head_accel_offset", &"head_rotation_lag", &"tp_accel_pull", &"boost_shake", &"engine_shake", &"jolt_shake", &"travel_fov_gain",
				&"speed_fov_gain", &"free_look_sensitivity"]:
			_base[property] = camera_rig.get(property)
	_add_rumble()
	refresh()
	Settings.value_changed.connect(_on_setting_changed)


## The player changed ships: the vibration follows, and flight assist starts as chosen.
func set_ship(new_ship: ShipController) -> void:
	ship = new_ship
	if _rumble != null:
		_rumble.queue_free()
	_add_rumble()
	ship.flight_assist = Settings.get_value(&"gameplay/flight_assist")


func _add_rumble() -> void:
	if ship == null:
		return
	_rumble = GamepadRumble.new()
	_rumble.ship = ship
	add_child(_rumble)


## Choices that only matter when a game begins.
func apply_start_choices() -> void:
	if ship != null:
		ship.flight_assist = Settings.get_value(&"gameplay/flight_assist")
	if camera_rig != null:
		var cockpit: bool = Settings.get_value(&"gameplay/camera") == &"cockpit"
		camera_rig.set_mode(CameraRig.Mode.FIRST_PERSON if cockpit else CameraRig.Mode.THIRD_PERSON, true)


func refresh() -> void:
	_apply_graphics()
	_apply_picture()
	_apply_camera()
	_apply_controls()
	_apply_hud()
	_apply_aim_assist()


func _on_setting_changed(key: StringName, _value: Variant) -> void:
	if key == &"accessibility/reduced_motion":
		_apply_camera()
	elif key == &"accessibility/color_vision":
		_apply_hud()
	elif key == &"gameplay/aim_assist":
		_apply_aim_assist()
	elif key.begins_with("graphics/"):
		_apply_graphics()
	elif key.begins_with("display/"):
		_apply_picture()
		_apply_camera()
	elif key.begins_with("gameplay/"):
		_apply_camera()
		_apply_hud()
	elif key.begins_with("controls/"):
		_apply_controls()
		if key == &"controls/bindings":
			_apply_hud()


func _apply_graphics() -> void:
	graphics_settings.apply_options(Settings.graphics_options(), get_viewport(), space_env, asteroids, dust)


func _apply_picture() -> void:
	if space_env != null and space_env.world_environment != null:
		space_env.world_environment.environment.adjustment_brightness = Settings.get_value(&"display/brightness") / 100.0


func _apply_camera() -> void:
	var still := 0.0 if Settings.get_value(&"accessibility/reduced_motion") else 0.01
	var speed_effect: float = Settings.get_value(&"gameplay/speed_effect") * still
	if travel_effect != null:
		travel_effect.strength = speed_effect
	if transition != null:
		transition.calm = still == 0.0
	if camera_rig == null:
		return
	camera_rig.fp_fov = Settings.get_value(&"display/fov_cockpit")
	camera_rig.tp_fov = Settings.get_value(&"display/fov_chase")
	var head: float = Settings.get_value(&"gameplay/head_motion") * still
	var shake: float = Settings.get_value(&"gameplay/camera_shake") * still
	camera_rig.head_accel_offset = _base[&"head_accel_offset"] * head
	camera_rig.head_rotation_lag = _base[&"head_rotation_lag"] * head
	camera_rig.tp_accel_pull = _base[&"tp_accel_pull"] * head
	camera_rig.boost_shake = _base[&"boost_shake"] * shake
	camera_rig.engine_shake = _base[&"engine_shake"] * shake
	camera_rig.jolt_shake = _base[&"jolt_shake"] * shake
	camera_rig.speed_fov_gain = _base[&"speed_fov_gain"] * speed_effect
	camera_rig.travel_fov_gain = _base[&"travel_fov_gain"] * speed_effect


func _apply_controls() -> void:
	if camera_rig != null:
		camera_rig.free_look_sensitivity = _base[&"free_look_sensitivity"] * Settings.get_value(&"controls/look_sensitivity") / 100.0
	if flight_input == null:
		return
	flight_input.mouse_sensitivity = Settings.get_value(&"controls/mouse_sensitivity") / 100.0
	flight_input.stick_radius_fraction = Settings.get_value(&"controls/stick_size") / 100.0
	flight_input.stick_deadzone = Settings.get_value(&"controls/mouse_deadzone") / 100.0
	flight_input.stick_curve = Settings.get_value(&"controls/mouse_curve")
	flight_input.pad_curve = Settings.get_value(&"controls/pad_curve")
	flight_input.mouse_direction = _direction(&"controls/mouse_invert_yaw", &"controls/mouse_invert_pitch")
	flight_input.pad_direction = _direction(&"controls/pad_invert_yaw", &"controls/pad_invert_pitch")


static func _direction(invert_yaw: StringName, invert_pitch: StringName) -> Vector2:
	return Vector2(-1.0 if Settings.get_value(invert_yaw) else 1.0, -1.0 if Settings.get_value(invert_pitch) else 1.0)


func _apply_hud() -> void:
	if hud == null or hud.overlay == null:
		return
	hud.set_look(Settings.get_value(&"gameplay/hud_scale") / 100.0, Settings.get_value(&"gameplay/hud_opacity") / 100.0)
	hud.overlay.use_signal_colors(UiTheme.color_vision)
	hud.overlay.refresh_texts()


func _apply_aim_assist() -> void:
	if aim_assist != null:
		aim_assist.level = [&"off", &"low", &"high"].find(Settings.get_value(&"gameplay/aim_assist")) as AimAssist.Level
