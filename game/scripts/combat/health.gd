class_name Health
extends Node
## Hit points. Add as a child named "Health" to any physics body to make it damageable.

signal damaged(amount: float)
signal died

@export var max_health: float = 100.0

var current := 0.0
## Instance id of the node that last shot at this body, 0 = nobody.
var last_attacker_id := 0


func _ready() -> void:
	current = max_health


static func of(body: Node) -> Health:
	return body.get_node_or_null("Health") as Health if body != null else null


## The body that last shot at this one, or null if it is gone.
func get_attacker() -> Node:
	return instance_from_id(last_attacker_id) as Node if last_attacker_id != 0 and is_instance_id_valid(last_attacker_id) else null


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
