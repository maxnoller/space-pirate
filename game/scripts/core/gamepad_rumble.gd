class_name GamepadRumble
extends Node
## Feeds the gamepad motors from what happens to the player's ship. Silent while the player uses
## the mouse, so a pad lying on the desk does not rattle.

var ship: ShipController

var _boost_time := 0.0


func _ready() -> void:
	if ship.weapon != null:
		ship.weapon.fired.connect(func(_power: float) -> void: pulse(0.22, 0.0, 0.06))
	if ship.heavy_weapon != null:
		ship.heavy_weapon.fired.connect(func(power: float) -> void: pulse(0.5, 0.8 * power, 0.22))
	ship.collided.connect(func(_body: Node, speed: float) -> void:
		var hit := clampf(speed / 80.0, 0.2, 1.0)
		pulse(hit, hit, 0.3))


func _physics_process(delta: float) -> void:
	if not ship.is_boosting:
		_boost_time = 0.0
		return
	if _boost_time <= 0.0:
		_boost_time = 0.2
		pulse(0.0, 0.18, 0.25)
	_boost_time -= delta


## weak = the fast motor, strong = the heavy one, both 0..1.
static func pulse(weak: float, strong: float, seconds: float, force := false) -> void:
	var strength: float = Settings.get_value(&"controls/vibration") / 100.0
	if strength <= 0.0 or not (force or UiRuntime.using_gamepad):
		return
	for pad in Input.get_connected_joypads():
		Input.start_joy_vibration(pad, weak * strength, strong * strength, seconds)
