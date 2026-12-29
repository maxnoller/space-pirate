extends "reference.gd"
## Aiming, aim assist, and hulls that are shot at.


func _initialize() -> void:
	open("combat.bin")


## Nodes have no place in the world before the first frame.
func _physics_process(_delta: float) -> bool:
	for i in cases:
		var offset := some_direction() * rng.randf_range(1.0, 2500.0)
		var velocity := some_direction() * rng.randf_range(0.0, 900.0 if i % 4 else 1600.0)
		var speed: float = [1500.0, 650.0, 1150.0, 1250.0][i % 4]
		if i % 16 == 0:
			velocity = velocity.normalized() * speed
		var time := Ballistics.intercept_time(offset, velocity, speed)
		put_vec3(offset)
		put_vec3(velocity)
		put_f64(time)
		var lead := Ballistics.lead_offset(offset, velocity, speed, [1.2, 2.6, 1.1, 1.2][i % 4])
		put_bool(lead.is_finite())
		if lead.is_finite():
			put_vec3(lead)
	var assist := AimAssist.new()
	var target := Target.new()
	root.add_child(target)
	for i in cases:
		assist.level = i % 3 as AimAssist.Level
		target.global_position = some_direction() * rng.randf_range(100.0, 1500.0)
		target.linear_velocity = some_direction() * rng.randf_range(0.0, 300.0)
		var ahead := target.global_position.normalized().rotated(some_direction(), rng.randf_range(0.0, 0.2))
		var origin := some_direction() * 5.0
		var own := some_direction() * rng.randf_range(0.0, 300.0)
		for v: Vector3 in [target.global_position, target.linear_velocity, ahead, origin, own]:
			put_vec3(v)
		put_vec3(assist.resolve_direction(origin, ahead, own, target, 1500.0, 1.2))
		put_bool(assist.is_engaged(origin, ahead, own, target, 1500.0, 1.2))
	for ship_class: StringName in GameData.SHIP_CLASSES:
		var def: Dictionary = GameData.SHIP_CLASSES[ship_class]
		var health := ShipHealth.new()
		var hull := rng.randf_range(0.0, 1.0)
		var shield := rng.randf_range(0.0, 1.0)
		put_f64(hull)
		put_f64(shield)
		health.setup(def.hull, def.shield, hull, shield)
		var hurt := [0]
		health.damaged.connect(func(_amount: float) -> void: hurt[0] += 1)
		for i in 100:
			var amount := rng.randf_range(-1.0, 12.0) if i % 10 else 60.0
			var elapsed := rng.randf_range(0.0, 1.0) if i / 20 % 2 else 0.02
			health.invulnerable = i % 25 == 3
			hurt[0] = 0
			put_f64(amount)
			put_f64(elapsed)
			put_bool(health.apply_damage(amount) if elapsed < 0.1 else false)
			put_bool(hurt[0] > 0)
			health.regenerate(elapsed)
			put_f64(health.current)
			put_f64(health.shield)
		health.free()
	target.queue_free()
	close()
	return true


class Target:
	extends RigidBody3D

	func _init() -> void:
		var health := Health.new()
		health.name = "Health"
		health.current = 1.0
		add_child(health)
