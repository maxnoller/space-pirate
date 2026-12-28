class_name WeaponStats
extends Resource
## Tunable characteristics of one weapon (saved as a .tres per weapon).

@export var display_name: String = "Unnamed"

@export_group("Charge")
## 0 = automatic fire while the trigger is held. Above 0 = hold to charge, release to fire;
## this is the seconds to a full charge, and damage scales with the charge.
@export var charge_time: float = 0.0
## Releasing below this charge fraction cancels the shot.
@export_range(0.0, 1.0) var min_charge: float = 0.3

@export_group("Ballistics")
@export var rounds_per_second: float = 10.0
## Speed relative to the firing ship (rounds inherit the ship's velocity).
@export var muzzle_speed: float = 1200.0
@export var lifetime: float = 1.5
@export var damage: float = 10.0
## Random cone half-angle in degrees.
@export var spread_deg: float = 0.08
## Impulse (N·s) pushed into rigid bodies on hit.
@export var impact_impulse: float = 400.0
## Radius (m) of area damage around the impact, fading to zero at the edge. 0 = none.
@export var splash_radius: float = 0.0
## Detonates when passing this close (m) to a target it would otherwise miss. 0 = contact only.
@export var proximity_fuse: float = 0.0
## Impulse (N·s) pushing the firing ship backwards.
@export var recoil_impulse: float = 0.0

@export_group("Heat")
@export var heat_capacity: float = 100.0
@export var heat_per_shot: float = 3.0
@export var cooling_per_second: float = 35.0
## Seconds after the last shot before cooling starts.
@export var cooling_delay: float = 0.35
## After overheating, the weapon re-arms once heat drops to this fraction.
@export_range(0.0, 1.0) var overheat_reset_fraction: float = 0.3

@export_group("Look")
@export var tracer_color: Color = Color(1.0, 0.62, 0.22)
@export var tracer_length: float = 16.0
@export var tracer_width: float = 0.22
## Diameter of a glowing ball at the head of the round. 0 = plain tracer.
@export var bolt_glow_size: float = 0.0
@export var flash_size: float = 1.3


func is_charged() -> bool:
	return charge_time > 0.0


func get_range() -> float:
	return muzzle_speed * lifetime
