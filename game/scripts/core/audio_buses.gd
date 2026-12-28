class_name AudioBuses
extends RefCounted
## Every sound of the game goes through one of these buses, so the player can balance them.
## Created in code and safe to call from anywhere: whoever plays the first sound sets them up.

const MASTER := &"Master"
const MUSIC := &"Music"
const EFFECTS := &"SFX"
const ENGINE := &"Engine"
const INTERFACE := &"UI"
const VOICE := &"Voice"
const ALL: Array[StringName] = [MUSIC, EFFECTS, ENGINE, INTERFACE, VOICE]


static func ensure() -> void:
	for bus in ALL:
		if AudioServer.get_bus_index(bus) >= 0:
			continue
		AudioServer.add_bus()
		var index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, bus)
		AudioServer.set_bus_send(index, MASTER)
	# A limiter on Master, so many simultaneous sounds never clip.
	for i in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, i) is AudioEffectHardLimiter:
			return
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -0.5
	AudioServer.add_bus_effect(0, limiter)


## percent 0..100. The curve is a little steeper than linear, so the lower half of a slider is useful.
static func set_volume(bus: StringName, percent: float) -> void:
	var index := AudioServer.get_bus_index(bus)
	if index < 0:
		return
	AudioServer.set_bus_mute(index, percent < 0.5)
	AudioServer.set_bus_volume_db(index, linear_to_db(pow(maxf(percent, 0.5) / 100.0, 1.6)))
