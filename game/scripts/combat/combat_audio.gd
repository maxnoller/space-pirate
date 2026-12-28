class_name CombatAudio
extends Node3D
## Weapon and impact sounds. The player's own guns play unpositioned, so they stay crisp in
## both cameras; impacts and explosions are positioned in the world.
## The WAVs are synthesised by art/audio/make_weapon_sfx.py.

const DIR := "res://assets/audio/weapons/"
const BUS := &"SFX"
const WORLD_VOICES := 14
## At most one world impact per this many seconds, so bursts don't turn into mush.
const IMPACT_INTERVAL := 0.045

var _gun: AudioStreamPlayer
var _gun_tail: AudioStreamPlayer
var _plasma: AudioStreamPlayer
var _charge: AudioStreamPlayer
var _hold: AudioStreamPlayer
var _overheat: AudioStreamPlayer
var _dry: AudioStreamPlayer
var _ready_click: AudioStreamPlayer
var _hit: AudioStreamPlayer
var _kill: AudioStreamPlayer

var _metal: AudioStream
var _rock: AudioStream
var _plasma_impact: AudioStream
var _explosion: AudioStream
var _voices: Array[AudioStreamPlayer3D] = []
var _next_voice := 0
var _impact_wait := 0.0
var _shot_wait := 0.0
var _npc_gun: AudioStream

var _ship: ShipController


func _ready() -> void:
	_ensure_bus()
	_gun = _player(_random_set("wing_gun", 6, 1.03), -7.0, 8)
	_gun_tail = _player(_wav("wing_gun_tail"), -8.0, 2)
	_plasma = _player(_random_set("plasma_fire", 2, 1.02), -2.5, 2)
	_charge = _player(_wav("plasma_charge"), -6.0, 1)
	var loop := _wav("plasma_hold").duplicate() as AudioStreamWAV
	loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	loop.loop_begin = 0
	loop.loop_end = int(loop.get_length() * loop.mix_rate)
	_hold = _player(loop, -6.0, 1)
	_overheat = _player(_wav("overheat"), -4.0, 1)
	_dry = _player(_wav("dry_fire"), -3.0, 2)
	_ready_click = _player(_wav("plasma_ready"), -4.0, 1)
	_hit = _player(_random_set("hit_confirm", 4, 1.02), -9.0, 4)
	_kill = _player(_wav("kill_confirm"), -7.0, 2)
	_npc_gun = _random_set("wing_gun", 6, 1.12)
	_metal = _random_set("impact_metal", 6, 1.06)
	_rock = _random_set("impact_rock", 4, 1.08)
	_plasma_impact = _wav("plasma_impact")
	_explosion = _random_set("explosion", 3, 1.05)
	for i in WORLD_VOICES:
		var voice := AudioStreamPlayer3D.new()
		voice.bus = BUS
		voice.unit_size = 90.0
		voice.max_distance = 3500.0
		voice.attenuation_filter_cutoff_hz = 20500.0  # off: distance must not dull the sounds
		add_child(voice)
		_voices.append(voice)


func setup(ship: ShipController, projectiles: ProjectileSystem) -> void:
	set_ship(ship)
	projectiles.impacted.connect(_on_impact)
	projectiles.hit.connect(_on_hit)
	projectiles.spawned.connect(_on_spawned)


## Listens to the guns of this ship as the player's own.
func set_ship(ship: ShipController) -> void:
	_ship = ship
	var guns := ship.weapon
	var heavy := ship.heavy_weapon
	if guns != null:
		guns.fired.connect(func(_power: float) -> void: _gun.play())
		guns.dry_fired.connect(_dry.play)
		guns.overheated_changed.connect(func(on: bool) -> void:
			if on:
				_overheat.play())
	if heavy != null:
		heavy.charge_started.connect(_charge.play)
		heavy.charge_cancelled.connect(_stop_charge)
		heavy.rearmed.connect(_ready_click.play)
		heavy.dry_fired.connect(_dry.play)
		heavy.fired.connect(func(power: float) -> void:
			_stop_charge()
			_plasma.pitch_scale = lerpf(1.25, 1.0, power)
			_plasma.volume_db = lerpf(-10.0, -2.5, power)
			_plasma.play())


var _was_firing := false


func _physics_process(delta: float) -> void:
	_impact_wait -= delta
	_shot_wait -= delta
	if _ship == null:
		return
	if _ship.heavy_weapon != null and _ship.heavy_weapon.charge >= 1.0 and not _hold.playing:
		_hold.play()
	if _ship.weapon != null:
		var firing := _ship.command.fire and not _ship.weapon.overheated
		if _was_firing and not firing:
			_gun_tail.play()
		_was_firing = firing


func _stop_charge() -> void:
	_charge.stop()
	_hold.stop()


func _on_impact(point: Vector3, body: Node3D, stats: WeaponStats) -> void:
	if stats.splash_radius > 0.0:
		_play_at(_plasma_impact, point, 6.0)
	elif _impact_wait <= 0.0:
		_impact_wait = IMPACT_INTERVAL
		_play_at(_metal if Health.of(body) != null else _rock, point, 2.0)


## Guns of other ships, thinned out so a big fight does not become noise.
func _on_spawned(origin: Vector3, _stats: WeaponStats, shooter: Node) -> void:
	if shooter == _ship or _shot_wait > 0.0 or _ship == null:
		return
	if origin.distance_squared_to(_ship.global_position) < 2.25e6:
		_shot_wait = 0.07
		_play_at(_npc_gun, origin, -4.0)


func play_explosion(point: Vector3) -> void:
	_play_at(_explosion, point, 13.0)


func _on_hit(body: Node3D, shooter: Node, health: Health, killed: bool) -> void:
	if health == null:
		return
	if killed:
		_play_at(_explosion, body.global_position, 11.0)
	if shooter == _ship:
		if killed:
			_kill.play()
		else:
			# Climbs in pitch as the target gets closer to breaking.
			_hit.pitch_scale = lerpf(1.35, 0.95, health.get_fraction())
			_hit.play()


func _play_at(stream: AudioStream, point: Vector3, volume_db: float) -> void:
	var voice := _voices[_next_voice]
	_next_voice = (_next_voice + 1) % _voices.size()
	voice.stream = stream
	voice.volume_db = volume_db
	voice.global_position = point
	voice.play()


func _player(stream: AudioStream, volume_db: float, polyphony: int) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume_db
	player.max_polyphony = polyphony
	player.bus = BUS
	add_child(player)
	return player


static func _wav(sound: String) -> AudioStreamWAV:
	return load(DIR + sound + ".wav") as AudioStreamWAV


static func _random_set(sound: String, count: int, pitch: float) -> AudioStreamRandomizer:
	var set_ := AudioStreamRandomizer.new()
	set_.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
	set_.random_pitch = pitch
	for i in count:
		set_.add_stream(-1, _wav("%s_%d" % [sound, i + 1]))
	return set_


## SFX bus, plus a limiter on Master so many simultaneous sounds never clip.
static func _ensure_bus() -> void:
	if AudioServer.get_bus_index(BUS) >= 0:
		return
	AudioServer.add_bus()
	var index := AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, BUS)
	AudioServer.set_bus_send(index, &"Master")
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -0.5
	AudioServer.add_bus_effect(0, limiter)
