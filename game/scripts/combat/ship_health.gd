class_name ShipHealth
extends Health
## Hull behind a shield. The shield takes damage first and recharges after a quiet moment;
## the hull only heals at a station.

const REGEN_DELAY := 6.0
## Seconds from an empty to a full shield.
const REGEN_TIME := 20.0

@export var max_shield := 100.0

var shield := 0.0
## Set while docked, respawning or jumping through a gate.
var invulnerable := false
var since_hit := 1000.0


func _ready() -> void:
	super()
	shield = max_shield


## `hull` and `shield_level` are 0..1, as the simulation stores them.
func setup(hull_points: float, shield_points: float, hull := 1.0, shield_level := 1.0) -> void:
	max_health = hull_points
	max_shield = shield_points
	current = maxf(hull_points * hull, 1.0)
	shield = shield_points * shield_level
	invulnerable = false
	since_hit = 1000.0
	last_attacker_id = 0


func get_shield_fraction() -> float:
	return shield / max_shield if max_shield > 0.0 else 0.0


func reset() -> void:
	super()
	shield = max_shield


## Call every now and then with the time since the last call.
func regenerate(delta: float) -> void:
	since_hit += delta
	if since_hit >= REGEN_DELAY and shield < max_shield and is_alive():
		shield = minf(shield + max_shield / REGEN_TIME * delta, max_shield)


func apply_damage(amount: float) -> bool:
	if invulnerable or not is_alive() or amount <= 0.0:
		return false
	since_hit = 0.0
	var absorbed := minf(shield, amount)
	shield -= absorbed
	if absorbed >= amount:
		damaged.emit(amount)
		return false
	return super(amount - absorbed)
