extends "reference.gd"
## The stats of every ship class and the functions of FlightModel.

const CLASSES: Array[StringName] = [
	&"marlin", &"mule", &"burrow", &"jackal", &"warden", &"skiff",
	&"tern", &"drover", &"quarry", &"kestrel", &"reaver", &"bastion",
]
const STATS: Array[StringName] = [
	&"mass_kg", &"thrust_forward", &"thrust_reverse", &"thrust_lateral", &"thrust_up", &"thrust_down",
	&"max_speed_forward", &"max_speed_reverse", &"max_speed_lateral", &"max_speed_vertical",
	&"max_speed_absolute", &"max_rotation_rate_deg", &"rotation_accel_deg", &"fa_linear_response",
	&"fa_angular_response", &"boost_thrust_multiplier", &"boost_max_speed", &"boost_energy_max",
	&"boost_drain_per_second", &"boost_regen_per_second", &"boost_regen_delay", &"boost_min_to_start",
	&"throttle_rate",
]


func _initialize() -> void:
	open("flight.bin")
	assert(CLASSES.size() == GameData.SHIP_CLASSES.size())
	for ship_class in CLASSES:
		_stats(ship_class)
	for i in cases:
		_model(ShipFactory.stats_for(CLASSES[i % CLASSES.size()]))
	close()


func _stats(ship_class: StringName) -> void:
	var stats := ShipFactory.stats_for(ship_class)
	for property in STATS:
		var value: Variant = stats.get(property)
		if value is Vector3:
			put_vec3(value)
		else:
			put_f64(value)
	put_f64(GameData.SHIP_CLASSES[ship_class].travel_speed)
	put_vec3(stats.max_rotation_rate_rad())
	put_vec3(stats.rotation_accel_rad())
	put_vec3(FlightModel.accel_limits_positive(stats))
	put_vec3(FlightModel.accel_limits_negative(stats))
	put_vec3(FlightModel.accel_limits_negative(stats, stats.boost_thrust_multiplier))


func _model(stats: ShipStats) -> void:
	var current := some_vec3(400.0)
	var target := some_vec3(400.0)
	var input := some_vec3(1.0)
	var positive := some_vec3(30.0).abs()
	var negative := some_vec3(30.0).abs()
	var response := rng.randf_range(0.0, 0.5)
	var dt := rng.randf_range(0.001, 0.1)
	var speed := some_float(400.0)
	put_vec3(current)
	put_vec3(target)
	put_vec3(input)
	put_vec3(positive)
	put_vec3(negative)
	put_f64(response)
	put_f64(dt)
	put_f64(speed)
	put_vec3(FlightModel.assist_linear_accel(current, target, response, positive, negative, dt))
	put_vec3(FlightModel.assist_angular_accel(current, target, response, positive, dt))
	put_vec3(FlightModel.raw_thrust_accel(input, positive, negative))
	put_vec3(FlightModel.target_local_velocity(stats, input, speed))
	put_f64(FlightModel.throttle_to_speed(stats, input.x))
	put_f64(FlightModel.speed_to_throttle(stats, speed))
	put_vec3(FlightModel.command_to_local_rotation(input))
