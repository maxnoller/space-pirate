class_name Health
extends Node
## Hit points. Add as a child named "Health" to any physics body to make it damageable.

signal damaged(amount: float)
signal died

@export var max_health: float = 100.0

var current := 0.0


func _ready() -> void:
	current = max_health


static func of(body: Node) -> Health:
	return body.get_node_or_null("Health") as Health if body != null else null


func is_alive() -> bool:
	return current > 0.0


func get_fraction() -> float:
	return current / max_health


func reset() -> void:
	current = max_health


## Returns true if this hit was the killing blow.
func apply_damage(amount: float) -> bool:
	if not is_alive() or amount <= 0.0:
		return false
	current = maxf(current - amount, 0.0)
	damaged.emit(amount)
	if current <= 0.0:
		died.emit()
		return true
	return false
