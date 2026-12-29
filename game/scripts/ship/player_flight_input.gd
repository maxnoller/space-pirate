class_name PlayerFlightInput
extends Node
## Turns player input (keyboard, mouse virtual joystick, gamepad) into the ship's ShipCommand.
##
## Mouse = virtual joystick: mouse motion moves a cursor away from the screen center; the
## offset (beyond a deadzone, with a response curve) sets the pitch/yaw rate. The cursor
## stays where you leave it, like Star Citizen / X4 mouse flight.
## A `scripted` mode lets the capture director (or a future autopilot) drive the same path.

@export var ship_path: NodePath
@export_range(0.0, 0.5) var stick_deadzone: float = 0.06
## Radius of the virtual stick as a fraction of the viewport height.
@export var stick_radius_fraction: float = 0.28
## >1 gives finer control near the center.
@export var stick_curve: float = 1.5
## Factor on mouse motion before it moves the virtual stick.
@export var mouse_sensitivity: float = 1.0
## -1 inverts an axis (x = turn, y = pitch).
@export var mouse_direction := Vector2.ONE
@export var pad_direction := Vector2.ONE
## >1 gives finer control near the center of the gamepad stick.
@export var pad_curve: float = 1.0
## Digital roll keys ramp in/out instead of snapping (fraction of full roll per second).
## Avoids jerky roll starts/stops, a big motion-sickness trigger.
@export var roll_ramp_up: float = 2.5
@export var roll_ramp_down: float = 5.0

var ship: ShipController
## Virtual stick position, unit disc, screen orientation (x right, y down).
var virtual_stick := Vector2.ZERO

## False while docked, dead or in a screen: the ship gets neutral commands.
var enabled := true

var scripted := false
var scripted_translation := Vector3.ZERO
var scripted_stick := Vector2.ZERO
var scripted_roll := 0.0
var scripted_boost := false
var scripted_fire := false
var scripted_fire_secondary := false
## Set by the click that captures the mouse, so that click doesn't also shoot.
var _fire_blocked := false
var _roll_smoothed := 0.0


func _ready() -> void:
	process_physics_priority = -10  # fill the command before the ship reads it
	ship = get_node_or_null(ship_path) as ShipController


func get_stick_radius_px() -> float:
	return get_viewport().get_visible_rect().size.y * stick_radius_fraction


func is_mouse_captured() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


## After a menu: fly on, but do not shoot with the click that closed it.
func resume_control() -> void:
	virtual_stick = Vector2.ZERO
	_fire_blocked = true
	GameInput.release_latches()
	set_mouse_captured(true)


func set_mouse_captured(captured: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE


func is_free_looking() -> bool:
	return enabled and not scripted and GameInput.is_held(GameInput.FREE_LOOK)


func _unhandled_input(event: InputEvent) -> void:
	if scripted or ship == null or not enabled:
		return
	GameInput.update_latches(event)
	if event is InputEventMouseMotion:
		if is_mouse_captured() and not is_free_looking():
			var motion := (event as InputEventMouseMotion).relative
			virtual_stick = (virtual_stick + motion * mouse_direction * mouse_sensitivity / get_stick_radius_px()).limit_length(1.0)
		return
	if event.is_action_pressed(GameInput.TOGGLE_FLIGHT_ASSIST):
		ship.toggle_flight_assist()
	elif event.is_action_pressed(GameInput.FULL_STOP):
		ship.request_full_stop()
	elif event.is_action_pressed(GameInput.TOGGLE_MOUSE_CAPTURE):
		set_mouse_captured(not is_mouse_captured())
		virtual_stick = Vector2.ZERO
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and not is_mouse_captured():
			set_mouse_captured(true)
			_fire_blocked = true
			virtual_stick = Vector2.ZERO


func _physics_process(delta: float) -> void:
	if ship == null:
		return
	var cmd := ship.command
	if not enabled:
		cmd.reset()
		virtual_stick = Vector2.ZERO
		_roll_smoothed = 0.0
		_fire_blocked = true
		return
	var roll := 0.0
	if scripted:
		cmd.translation = scripted_translation
		virtual_stick = scripted_stick.limit_length(1.0)
		roll = scripted_roll
		cmd.boost = scripted_boost
		cmd.fire = scripted_fire
		cmd.fire_secondary = scripted_fire_secondary
	else:
		cmd.translation = Vector3(
			Input.get_axis(GameInput.STRAFE_LEFT, GameInput.STRAFE_RIGHT),
			Input.get_axis(GameInput.THRUST_DOWN, GameInput.THRUST_UP),
			Input.get_axis(GameInput.THRUST_BACK, GameInput.THRUST_FORWARD))
		var roll_input := Input.get_axis(GameInput.ROLL_LEFT, GameInput.ROLL_RIGHT)
		var ramping_up := absf(roll_input) > absf(_roll_smoothed) and signf(roll_input) == signf(_roll_smoothed) \
				or is_zero_approx(_roll_smoothed)
		var rate := roll_ramp_up if ramping_up else roll_ramp_down
		_roll_smoothed = move_toward(_roll_smoothed, roll_input, rate * delta)
		roll = _roll_smoothed
		if ship.boost_locked:
			GameInput.release_latch(GameInput.BOOST)  # the tank ran dry
		cmd.boost = GameInput.is_held(GameInput.BOOST)
		var trigger := Input.is_action_pressed(GameInput.FIRE)
		if not trigger:
			_fire_blocked = false
		var stray_click := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not is_mouse_captured()
		cmd.fire_secondary = Input.is_action_pressed(GameInput.FIRE_SECONDARY) \
			and (is_mouse_captured() or not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT))
		cmd.fire = trigger and not _fire_blocked and not stray_click
		if not is_mouse_captured():
			virtual_stick = virtual_stick.move_toward(Vector2.ZERO, delta * 3.0)

	var steer := shaped_stick(virtual_stick)
	var pad := Vector2(
		Input.get_axis(GameInput.YAW_LEFT, GameInput.YAW_RIGHT),
		Input.get_axis(GameInput.PITCH_DOWN, GameInput.PITCH_UP))
	pad = pad.sign() * Vector2(pow(absf(pad.x), pad_curve), pow(absf(pad.y), pad_curve)) * pad_direction
	if is_free_looking():
		steer = Vector2.ZERO
		pad = Vector2.ZERO  # the right stick drives the free-look camera instead
	cmd.rotation = Vector3(
		clampf(-steer.y + pad.y, -1.0, 1.0),
		clampf(steer.x + pad.x, -1.0, 1.0),
		roll)


## Applies deadzone and response curve. Returns a vector in the unit disc.
func shaped_stick(stick: Vector2) -> Vector2:
	var r := stick.length()
	if r <= stick_deadzone:
		return Vector2.ZERO
	var k := pow((r - stick_deadzone) / (1.0 - stick_deadzone), stick_curve)
	return stick / r * k
