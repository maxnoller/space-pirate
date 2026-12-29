class_name GameInput
extends RefCounted
## Central definition of every input action and its default bindings.
##
## Actions are registered in code (not in project.godot) so the bindings live next to
## the code that documents them and can later be rebound and saved by a settings menu.
## Movement keys use physical keycodes (layout independent WASD), toggles use the key
## label so "Z" is the key printed Z on QWERTY and QWERTZ alike.

const THRUST_FORWARD := &"thrust_forward"
const THRUST_BACK := &"thrust_back"
const STRAFE_LEFT := &"strafe_left"
const STRAFE_RIGHT := &"strafe_right"
const THRUST_UP := &"thrust_up"
const THRUST_DOWN := &"thrust_down"
const ROLL_LEFT := &"roll_left"
const ROLL_RIGHT := &"roll_right"
const PITCH_UP := &"pitch_up"
const PITCH_DOWN := &"pitch_down"
const YAW_LEFT := &"yaw_left"
const YAW_RIGHT := &"yaw_right"
const BOOST := &"boost"
const FIRE := &"fire"
const FIRE_SECONDARY := &"fire_secondary"
const CYCLE_AIM_ASSIST := &"cycle_aim_assist"
const CYCLE_TARGET := &"cycle_target"
const FULL_STOP := &"full_stop"
const TOGGLE_FLIGHT_ASSIST := &"toggle_flight_assist"
const TOGGLE_CAMERA := &"toggle_camera"
const FREE_LOOK := &"free_look"
const ZOOM_IN := &"zoom_in"
const ZOOM_OUT := &"zoom_out"
const TOGGLE_MOUSE_CAPTURE := &"toggle_mouse_capture"
const TRAVEL_DRIVE := &"travel_drive"
const DOCK := &"dock"
const AUTOPILOT := &"autopilot"
const OPEN_MAP := &"open_map"
const OPEN_COMPANY := &"open_company"
const OPEN_MISSIONS := &"open_missions"
const TOGGLE_HELP := &"toggle_help"
const TOGGLE_PERF := &"toggle_perf"
const CYCLE_QUALITY := &"cycle_quality"


## Registers all actions that are not defined yet. Safe to call more than once.
static func register_defaults() -> void:
	_bind(THRUST_FORWARD, [_key(KEY_W), _axis(JOY_AXIS_LEFT_Y, -1.0)])
	_bind(THRUST_BACK, [_key(KEY_S), _axis(JOY_AXIS_LEFT_Y, 1.0)])
	_bind(STRAFE_LEFT, [_key(KEY_A), _axis(JOY_AXIS_LEFT_X, -1.0)])
	_bind(STRAFE_RIGHT, [_key(KEY_D), _axis(JOY_AXIS_LEFT_X, 1.0)])
	_bind(THRUST_UP, [_key(KEY_SPACE), _button(JOY_BUTTON_DPAD_UP)])
	_bind(THRUST_DOWN, [_key(KEY_CTRL), _button(JOY_BUTTON_DPAD_DOWN)])
	_bind(ROLL_LEFT, [_key(KEY_Q), _button(JOY_BUTTON_LEFT_SHOULDER)])
	_bind(ROLL_RIGHT, [_key(KEY_E), _button(JOY_BUTTON_RIGHT_SHOULDER)])
	# Mouse pitch/yaw goes through the virtual joystick in PlayerFlightInput.
	_bind(PITCH_UP, [_axis(JOY_AXIS_RIGHT_Y, -1.0)], 0.15)
	_bind(PITCH_DOWN, [_axis(JOY_AXIS_RIGHT_Y, 1.0)], 0.15)
	_bind(YAW_LEFT, [_axis(JOY_AXIS_RIGHT_X, -1.0)], 0.15)
	_bind(YAW_RIGHT, [_axis(JOY_AXIS_RIGHT_X, 1.0)], 0.15)
	_bind(BOOST, [_key(KEY_SHIFT), _button(JOY_BUTTON_A), _button(JOY_BUTTON_LEFT_STICK)])
	_bind(FIRE, [_mouse(MOUSE_BUTTON_LEFT), _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)], 0.3)
	_bind(FIRE_SECONDARY, [_mouse(MOUSE_BUTTON_RIGHT), _axis(JOY_AXIS_TRIGGER_LEFT, 1.0)], 0.3)
	_bind(CYCLE_AIM_ASSIST, [_key(KEY_G)])
	_bind(CYCLE_TARGET, [_key(KEY_T), _button(JOY_BUTTON_START)])
	_bind(FULL_STOP, [_key(KEY_X), _button(JOY_BUTTON_B)])
	_bind(TOGGLE_FLIGHT_ASSIST, [_key(KEY_Z, true), _button(JOY_BUTTON_Y)])
	_bind(TOGGLE_CAMERA, [_key(KEY_V), _button(JOY_BUTTON_X)])
	_bind(FREE_LOOK, [_key(KEY_C), _button(JOY_BUTTON_RIGHT_STICK)])
	_bind(ZOOM_IN, [_mouse(MOUSE_BUTTON_WHEEL_UP), _button(JOY_BUTTON_DPAD_RIGHT)])
	_bind(ZOOM_OUT, [_mouse(MOUSE_BUTTON_WHEEL_DOWN), _button(JOY_BUTTON_DPAD_LEFT)])
	_bind(TOGGLE_MOUSE_CAPTURE, [_key(KEY_ESCAPE, true)])
	_bind(TRAVEL_DRIVE, [_key(KEY_J)])
	_bind(DOCK, [_key(KEY_F)])
	_bind(AUTOPILOT, [_key(KEY_P, true)])
	# Share button on Xbox pads, touchpad click on PlayStation pads.
	_bind(OPEN_MAP, [_key(KEY_M, true), _button(JOY_BUTTON_MISC1), _button(JOY_BUTTON_TOUCHPAD)])
	_bind(OPEN_COMPANY, [_key(KEY_K, true)])
	_bind(OPEN_MISSIONS, [_key(KEY_L, true)])
	_bind(TOGGLE_HELP, [_key(KEY_F1, true), _button(JOY_BUTTON_BACK)])
	_bind(TOGGLE_PERF, [_key(KEY_F2, true)])
	_bind(CYCLE_QUALITY, [_key(KEY_F3, true)])


static func _bind(action: StringName, events: Array[InputEvent], deadzone: float = 0.2) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, deadzone)
	for ev in events:
		InputMap.action_add_event(action, ev)


static func _key(key: Key, by_label: bool = false) -> InputEventKey:
	var ev := InputEventKey.new()
	if by_label:
		ev.keycode = key
	else:
		ev.physical_keycode = key
	return ev


static func _axis(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	return ev


static func _button(button: JoyButton) -> InputEventJoypadButton:
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	return ev


static func _mouse(button: MouseButton) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	return ev
