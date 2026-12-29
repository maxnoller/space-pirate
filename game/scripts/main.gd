extends Node3D
## The flight scene: shows the running galaxy (Game.sim) around the player's ship. Wires settings,
## combat, world and HUD together, drives the simulation, warms up shaders behind the loading
## screen, and starts capture mode if requested (`-- --capture=<dir>`). Normally the main menu has
## filled Game.sim before; started directly, it begins a default game.

@onready var space_env: SpaceEnvironment = $SpaceEnvironment
@onready var ship: ShipController = $PlayerShip
@onready var flight_input: PlayerFlightInput = $PlayerInput
@onready var camera_rig: CameraRig = $CameraRig
@onready var space_dust: SpaceDust = $SpaceDust
@onready var hud: Hud = $HUD
@onready var combat_effects: CombatEffects = $CombatEffects
@onready var projectiles: ProjectileSystem = $Projectiles
@onready var drone_range: DroneRange = $DroneRange
@onready var target_tracker: TargetTracker = $TargetTracker
@onready var combat_audio: CombatAudio = $CombatAudio
@onready var sector_view: SectorView = $SectorView
@onready var session: PlayerSession = $PlayerSession
@onready var travel_effect: TravelEffect = $TravelEffect
@onready var transition: Transition = $Transition
## Map, station, company, missions, encyclopedia.
@onready var screens: ScreenManager = $Screens
@onready var pause_menu: PauseMenu = $PauseMenu

var sim: GalaxySim
var graphics_settings := GraphicsSettings.new()
var warmup: ShaderWarmup
var aim_assist := AimAssist.new()
var binder: SettingsBinder
var asteroids: AsteroidField:
	get:
		return sector_view.asteroids if sector_view != null else null
var _capture_dir := ""


func _enter_tree() -> void:
	Settings.start(get_tree())
	GameInput.release_latches()
	if Game.sim == null:
		Game.new_game()
	sim = Game.sim
	var state := sim.player_ship()
	if state != null and state.ship_class != &"marlin":
		var old := $PlayerShip
		var replacement := ShipFactory.create_player(state.ship_class)
		var index := old.get_index()
		remove_child(old)
		old.free()
		add_child(replacement)
		move_child(replacement, index)
		replacement.name = "PlayerShip"
	if "--placeholder-ship" in OS.get_cmdline_user_args():
		($PlayerShip/Model as ShipModel).force_placeholder = true


func _ready() -> void:
	ShipHull.prepare_all()
	hud.perf.graphics_settings = graphics_settings
	_bind_settings()
	_setup_combat()
	_setup_world()

	_capture_dir = _capture_dir_from_args()
	if not _capture_dir.is_empty():
		# CaptureDirector configures scripted input and vsync right away so no mouse capture happens.
		var director := CaptureDirector.new()
		director.name = "CaptureDirector"
		director.output_dir = _capture_dir
		director.ship = ship
		director.flight_input = flight_input
		director.camera_rig = camera_rig
		director.hud = hud
		director.graphics_settings = graphics_settings
		warmup = _create_warmup()
		director.warmup = warmup
		add_child(director)
		warmup.start()
		return

	warmup = _create_warmup()
	warmup.finished.connect(_on_warmup_finished, CONNECT_ONE_SHOT)
	warmup.start()


func _physics_process(delta: float) -> void:
	sim.advance(delta)


func _bind_settings() -> void:
	binder = SettingsBinder.new()
	binder.name = "SettingsBinder"
	binder.graphics_settings = graphics_settings
	binder.space_env = space_env
	binder.dust = space_dust
	binder.ship = ship
	binder.camera_rig = camera_rig
	binder.flight_input = flight_input
	binder.hud = hud
	binder.travel_effect = travel_effect
	binder.transition = transition
	binder.aim_assist = aim_assist
	add_child(binder)
	binder.apply_start_choices()


func _setup_combat() -> void:
	projectiles.effects = combat_effects
	drone_range.set_effects(combat_effects)
	combat_audio.setup(ship, projectiles)
	projectiles.hit.connect(func(_body: Node3D, shooter: Node, health: Health, killed: bool) -> void:
		if shooter == ship and health != null:
			hud.overlay.notify_hit(killed)
			if killed:
				hud.overlay.toast("TARGET DESTROYED"))
	_fit_ship()


## Connects guns, targeting and audio of the ship the player sits in.
func _fit_ship() -> void:
	target_tracker.ship = ship
	travel_effect.ship = ship
	travel_effect.dust = space_dust
	for gun: ShipWeapon in [ship.weapon, ship.heavy_weapon]:
		if gun != null:
			gun.projectiles = projectiles
			gun.aim_assist = aim_assist
			gun.tracker = target_tracker
	if ship.weapon != null:
		ship.weapon.overheated_changed.connect(func(overheated: bool) -> void:
			if overheated:
				hud.overlay.toast("GUNS OVERHEATED"))


func _setup_world() -> void:
	sector_view.projectiles = projectiles
	sector_view.effects = combat_effects
	sector_view.setup(sim, ship)
	sector_view.sector_loaded.connect(_on_sector_loaded)
	session.view = sector_view
	session.ship = ship
	session.flight_input = flight_input
	session.camera_rig = camera_rig
	session.transition = transition
	session.effects = combat_effects
	session.audio = combat_audio
	session.screens = screens
	screens.closed.connect(_on_screen_closed)
	session.setup(sim)
	session.ship_changed.connect(_on_ship_changed)
	hud.setup(sim, session, sector_view, target_tracker)
	var state := sim.player_ship()
	ship.global_position = state.pos
	sector_view.load_sector(state.sector_id, true)
	session.adopt(state)


func _on_sector_loaded(sector: SectorState) -> void:
	SectorLook.apply(space_env, sector, sector_view.is_home())
	drone_range.set_active(sector_view.is_home())
	binder.asteroids = asteroids
	binder.refresh()


func _on_ship_changed(new_ship: ShipController) -> void:
	ship = new_ship
	flight_input.ship = ship
	camera_rig.set_ship(ship)
	space_dust.set_ship(ship)
	hud.set_ship(ship)
	binder.set_ship(ship)
	combat_audio.set_ship(ship)
	_fit_ship()


func _on_screen_closed() -> void:
	if session.dock_state != PlayerSession.Dock.DOCKED and not flight_input.scripted and warmup.is_done:
		flight_input.set_mouse_captured(true)


func _create_warmup() -> ShaderWarmup:
	var w := ShaderWarmup.new()
	w.name = "ShaderWarmup"
	w.space_env = space_env
	w.sector_view = sector_view
	w.travel_effect = travel_effect
	w.transition = transition
	w.asteroids = asteroids
	w.ship = ship
	w.camera_rig = camera_rig
	w.hud = hud
	w.combat_effects = combat_effects
	w.projectiles = projectiles
	add_child(w)
	return w


func _on_warmup_finished() -> void:
	pause_menu.enabled = true
	if session.dock_state != PlayerSession.Dock.DOCKED:
		flight_input.set_mouse_captured(true)
	else:
		session.open_station_screen()
	hud.perf.reset_history()
	hud.show_sector(sector_view.sector)
	hud.overlay.toast("%s  CONTROLS" % GameInput.action_text(GameInput.TOGGLE_HELP).to_upper())


func _unhandled_input(event: InputEvent) -> void:
	if not _capture_dir.is_empty():
		return
	if event.is_action_pressed(GameInput.CYCLE_QUALITY):
		Settings.set_value(&"graphics/preset", GraphicsSettings.next_preset(Settings.get_value(&"graphics/preset")))
		hud.overlay.toast("QUALITY: " + graphics_settings.get_quality_name())
	if session.is_screen_open():
		return
	if event.is_action_pressed(GameInput.CYCLE_AIM_ASSIST):
		aim_assist.cycle()
		Settings.set_value(&"gameplay/aim_assist", StringName(AimAssist.level_name(aim_assist.level).to_lower()))
		hud.overlay.toast("AIM ASSIST: " + AimAssist.level_name(aim_assist.level).to_upper())
	elif event.is_action_pressed(GameInput.CYCLE_TARGET):
		target_tracker.cycle_target()
	elif event.is_action_pressed(GameInput.DOCK):
		session.press_dock()
	elif event.is_action_pressed(GameInput.TRAVEL_DRIVE):
		session.toggle_travel()
	elif event.is_action_pressed(GameInput.AUTOPILOT):
		session.toggle_autopilot()
	elif event.is_action_pressed(&"ui_accept") and session.dock_state == PlayerSession.Dock.DOCKED:
		session.open_station_screen()


static func _capture_dir_from_args() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			var dir := arg.trim_prefix("--capture=")
			if dir.is_relative_path():
				dir = OS.get_environment("PWD").path_join(dir)
			return dir
		if arg == "--capture":
			return OS.get_environment("PWD").path_join("captures")
	return ""
