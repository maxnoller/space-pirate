class_name Hud
extends CanvasLayer
## HUD root: owns the drawn overlay, F1 help panel and F2 performance overlay,
## and turns game events into toasts.

@export var ship_path: NodePath
@export var input_path: NodePath
@export var camera_rig_path: NodePath

var overlay: HudOverlay
var help: HelpOverlay
var perf: PerfOverlay


func _ready() -> void:
	overlay = HudOverlay.new()
	overlay.name = "Overlay"
	overlay.ship = get_node_or_null(ship_path) as ShipController
	overlay.flight_input = get_node_or_null(input_path) as PlayerFlightInput
	overlay.camera_rig = get_node_or_null(camera_rig_path) as CameraRig
	add_child(overlay)

	perf = PerfOverlay.new()
	perf.name = "PerfOverlay"
	perf.visible = false
	add_child(perf)

	help = HelpOverlay.new()
	help.name = "Help"
	help.visible = false
	add_child(help)

	if overlay.ship != null:
		overlay.ship.flight_assist_changed.connect(func(on: bool) -> void:
			overlay.toast("FLIGHT ASSIST " + ("ON" if on else "OFF")))
		overlay.ship.full_stop_changed.connect(func(active: bool) -> void:
			if active:
				overlay.toast("FULL STOP"))
	if overlay.camera_rig != null:
		overlay.camera_rig.mode_changed.connect(func(mode: CameraRig.Mode) -> void:
			overlay.toast("COCKPIT VIEW" if mode == CameraRig.Mode.FIRST_PERSON else "CHASE VIEW"))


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
