class_name Hud
extends CanvasLayer
## HUD root: owns the drawn overlay, F1 help panel and F2 performance overlay,
## and turns game events into toasts.

@export var ship_path: NodePath
@export var input_path: NodePath
@export var camera_rig_path: NodePath

var overlay: HudOverlay
var contacts: HudContacts
var panels: HudPanels
var help: HelpOverlay
var perf: PerfOverlay


func _ready() -> void:
	contacts = HudContacts.new()
	contacts.name = "Contacts"
	add_child(contacts)
	overlay = HudOverlay.new()
	overlay.name = "Overlay"
	overlay.ship = get_node_or_null(ship_path) as ShipController
	overlay.flight_input = get_node_or_null(input_path) as PlayerFlightInput
	overlay.camera_rig = get_node_or_null(camera_rig_path) as CameraRig
	add_child(overlay)

	panels = HudPanels.new()
	panels.name = "Panels"
	add_child(panels)

	perf = PerfOverlay.new()
	perf.name = "PerfOverlay"
	perf.visible = false
	add_child(perf)

	help = HelpOverlay.new()
	help.name = "Help"
	help.visible = false
	add_child(help)

	if overlay.ship != null:
		_listen_to(overlay.ship)
	if overlay.camera_rig != null:
		overlay.camera_rig.mode_changed.connect(func(mode: CameraRig.Mode) -> void:
			overlay.toast("COCKPIT VIEW" if mode == CameraRig.Mode.FIRST_PERSON else "CHASE VIEW"))


## Connects the HUD to the running game.
func setup(sim: GalaxySim, session: PlayerSession, view: SectorView, tracker: TargetTracker) -> void:
	overlay.tracker = tracker
	overlay.session = session
	contacts.session = session
	contacts.view = view
	contacts.tracker = tracker
	panels.session = session
	panels.view = view
	panels.tracker = tracker
	panels.setup(sim)
	session.notice.connect(overlay.toast)
	session.hurt.connect(func(from: Vector3, _fraction: float, on_shield: bool) -> void:
		contacts.notify_hurt(from, on_shield)
		panels.flash())
	session.died.connect(panels.show_death)
	session.sector_entered.connect(show_sector)


func show_sector(sector: SectorState) -> void:
	var security := "Lawless" if sector.security < 0.2 else "Low security" if sector.security < 0.6 else "Policed"
	panels.show_title(sector.name, "%s   %s" % [GameData.FACTIONS.get(sector.owner, {}).get("name", "Unclaimed"), security])


func set_ship(ship: ShipController) -> void:
	overlay.ship = ship
	_listen_to(ship)


func _listen_to(ship: ShipController) -> void:
	ship.flight_assist_changed.connect(func(on: bool) -> void:
		overlay.toast("FLIGHT ASSIST " + ("ON" if on else "OFF")))
	ship.full_stop_changed.connect(func(active: bool) -> void:
		if active:
			overlay.toast("FULL STOP"))


## scale_factor: size of the instruments, 1 = designed size. opacity: 0..1.
func set_look(scale_factor: float, opacity: float) -> void:
	for part: Control in [overlay, contacts, panels]:
		part.set(&"scale_factor", scale_factor)
		part.modulate.a = opacity


func set_help_visible(show: bool) -> void:
	help.visible = show


func set_perf_visible(show: bool) -> void:
	perf.visible = show
	overlay.show_corner_fps = not show


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(GameInput.TOGGLE_HELP):
		set_help_visible(not help.visible)
	elif event.is_action_pressed(GameInput.TOGGLE_PERF):
		set_perf_visible(not perf.visible)
