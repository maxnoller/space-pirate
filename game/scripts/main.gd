extends Node3D
## The flight scene: shows the running galaxy (Game.sim) around the player's ship. Wires the
## pieces together, drives the simulation, and starts capture mode if requested
## (`-- --capture=<dir>`).

const SCREENS := ["res://scenes/ui/screens/screen_manager.tscn", "res://scripts/ui/screens/screen_manager.gd"]
const PAUSE_MENU := ["res://scenes/ui/menus/pause_menu.tscn", "res://scripts/ui/menus/pause_menu.gd"]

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

var sim: GalaxySim
var graphics_settings := GraphicsSettings.new()
var warmup: ShaderWarmup
var aim_assist := AimAssist.new()
## ScreenManager (map, station, company...); null until that package is present.
var screens: Node
var asteroids: AsteroidField:
	get:
		return sector_view.asteroids if sector_view != null else null
var _capture_dir := ""


func _enter_tree() -> void:
	GameInput.register_defaults()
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
	_setup_combat()
	_setup_world()
	_apply_initial_settings()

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


func _apply_initial_settings() -> void:
	GraphicsSettings.apply_vsync_from_args()
	var initial_q := GraphicsSettings.quality_from_args(GraphicsSettings.Quality.HIGH)
	graphics_settings.apply(initial_q, get_viewport(), space_env, asteroids, space_dust)
	hud.perf.graphics_settings = graphics_settings


func _physics_process(delta: float) -> void:
	sim.advance(delta)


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
	screens = _find_or_add("Screens", SCREENS)
	session.screens = screens
	if screens != null and screens.has_signal("closed"):
		screens.connect("closed", _on_screen_closed)
	session.setup(sim)
	session.ship_changed.connect(_on_ship_changed)
	hud.setup(sim, session, sector_view, target_tracker)
	_find_or_add("PauseMenu", PAUSE_MENU)
	var state := sim.player_ship()
	if state == null:
		state = session._replacement_ship()
	ship.global_position = state.pos
	sector_view.load_sector(state.sector_id, true)
	session.adopt(state)


## Other packages bring their own scene or script; without them the flight scene still works.
func _find_or_add(node_name: String, paths: Array) -> Node:
	var node := get_node_or_null(node_name)
	if node != null:
		return node
	for path: String in paths:
		if not ResourceLoader.exists(path):
			continue
		var resource := load(path)
		node = (resource as PackedScene).instantiate() if resource is PackedScene else (resource as GDScript).new()
		node.name = node_name
		add_child(node)
		return node
	return null


func _on_sector_loaded(sector: SectorState) -> void:
	SectorLook.apply(space_env, sector, sector_view.is_home())
	drone_range.set_active(sector_view.is_home())


func _on_ship_changed(new_ship: ShipController) -> void:
	ship = new_ship
	flight_input.ship = ship
	camera_rig.set_ship(ship)
	space_dust.set_ship(ship)
	hud.set_ship(ship)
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
	if session.dock_state != PlayerSession.Dock.DOCKED:
		flight_input.set_mouse_captured(true)
	else:
		session.open_station_screen()
	hud.perf.reset_history()
	hud.show_sector(sector_view.sector)
	hud.overlay.toast("F1 CONTROLS  ·  F2 PERF  ·  F3 QUALITY")


func _unhandled_input(event: InputEvent) -> void:
	if not _capture_dir.is_empty():
		return
	if event.is_action_pressed(GameInput.CYCLE_QUALITY):
		graphics_settings.cycle(get_viewport(), space_env, asteroids, space_dust)
		hud.overlay.toast("QUALITY: " + graphics_settings.get_quality_name())
	if session.is_screen_open():
		return
	if event.is_action_pressed(GameInput.CYCLE_AIM_ASSIST):
		aim_assist.cycle()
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
