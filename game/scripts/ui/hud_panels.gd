class_name HudPanels
extends Control
## The slow part of the HUD: sector, credits, objective, own hull and shield, the selected target
## and the message log. Redrawn ten times per second, or at once when something important happens.

const REDRAW := 0.1
const LOG_LINES := 5
const LOG_TIME := 10.0
const TITLE_TIME := 4.5
const SHIELD := Color(0.45, 0.72, 1.0, 0.95)

var session: PlayerSession
var view: SectorView
var tracker: TargetTracker
## Size of the instruments, 1 = designed size (gameplay/hud_scale).
var scale_factor := 1.0
var sim: GalaxySim

var _wait := 0.0
var _time := 0.0
var _log_text := PackedStringArray()
var _log_time := PackedFloat32Array()
var _log_color := PackedColorArray()
var _title := ""
var _subtitle := ""
var _title_time := 0.0
var _killer := ""
var _flash := 0.0
var _credits_text := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_priority = 21


func setup(galaxy: GalaxySim) -> void:
	sim = galaxy
	sim.message.connect(func(category: StringName, text: String) -> void: add_message(category, text))
	sim.credits_changed.connect(func(credits: int, delta: int, reason: String) -> void:
		_credits_text = UiTheme.credits(credits)
		if absi(delta) >= 1 and not reason.is_empty():
			add_message(&"trade", "%s   %s%s" % [reason, "+" if delta > 0 else "", UiTheme.credits(delta)]))
	_credits_text = UiTheme.credits(sim.credits)


func add_message(category: StringName, text: String) -> void:
	_log_text.append(text)
	_log_time.append(_time)
	_log_color.append(_category_color(category))
	while _log_text.size() > LOG_LINES:
		_log_text.remove_at(0)
		_log_time.remove_at(0)
		_log_color.remove_at(0)
	queue_redraw()


static func _category_color(category: StringName) -> Color:
	match category:
		&"combat":
			return HudOverlay.COLOR_HOSTILE
		&"trade":
			return HudOverlay.COLOR_WARN
		&"mission":
			return HudOverlay.COLOR_GOOD
		&"company":
			return HudOverlay.COLOR_MAIN
	return HudOverlay.COLOR_NEUTRAL


## Large sector name for a moment, on arrival.
func show_title(title: String, subtitle: String) -> void:
	_title = title
	_subtitle = subtitle
	_title_time = TITLE_TIME


func show_death(killer: String) -> void:
	_killer = killer
	queue_redraw()


func flash() -> void:
	_flash = Settings.flash_scale
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	_wait -= delta
	_flash = maxf(_flash - delta * 3.0, 0.0)
	if _title_time > 0.0:
		_title_time -= delta
		queue_redraw()
	if _wait <= 0.0 or _flash > 0.0:
		_wait = REDRAW
		queue_redraw()


func _draw() -> void:
	var vp := get_viewport_rect().size
	if session == null or session.ship == null or view.sector == null or vp.y < 120.0:
		return
	var ui := vp.y / 1080.0 * scale_factor
	var font := ThemeDB.fallback_font
	_draw_place(font, ui)
	_draw_log(font, vp, ui)
	if _title_time > 0.0:
		_draw_title(font, vp, ui)
	if session.is_dead:
		_text(font, Vector2(vp.x * 0.5, vp.y * 0.4), "SHIP LOST", int(44 * ui), HudOverlay.COLOR_HOSTILE, 0)
		if not _killer.is_empty():
			_text(font, Vector2(vp.x * 0.5, vp.y * 0.4 + 34 * ui), "Destroyed by " + _killer, int(18 * ui), UiTheme.TEXT, 0)
		return
	if session.dock_state == PlayerSession.Dock.DOCKED:
		if not session.is_screen_open():
			var hint := "%s  LAUNCH     %s  STATION" % [GameInput.action_text(GameInput.DOCK).to_upper(),
				GameInput.describe("pad:%d" % JOY_BUTTON_A).to_upper() if UiRuntime.using_gamepad else "ENTER"]
			_text(font, Vector2(vp.x * 0.5, vp.y * 0.9), "DOCKED AT " + session.dock_station.station.name.to_upper(), int(20 * ui), HudOverlay.COLOR_GOOD, 0)
			_text(font, Vector2(vp.x * 0.5, vp.y * 0.9 + 24 * ui), hint, int(15 * ui), HudOverlay.COLOR_MAIN, 0)
		return
	if session.is_jumping:
		return
	_draw_own_status(font, vp, ui)
	_draw_target(font, vp, ui)


func _draw_place(font: Font, ui: float) -> void:
	var x := 24.0 * ui
	var sector := view.sector
	var owner_def: Dictionary = GameData.FACTIONS.get(sector.owner, {})
	_text(font, Vector2(x, 40 * ui), sector.name, int(22 * ui), UiTheme.TEXT, -1)
	_text(font, Vector2(x, 62 * ui), owner_def.get("name", "Unclaimed"), int(14 * ui),
		Color(owner_def.get("color", UiTheme.TEXT_DIM), 0.85), -1)
	_text(font, Vector2(x, 88 * ui), _credits_text, int(17 * ui), HudOverlay.COLOR_WARN, -1)
	var y := 122.0 * ui
	var mission := session.current_mission()
	if mission.is_empty():
		return
	_text(font, Vector2(x, y), String(mission.get("title", "Mission")), int(17 * ui), HudOverlay.COLOR_GOOD, -1)
	draw_multiline_string_outline(font, Vector2(x, y + 19 * ui), _objective(mission), HORIZONTAL_ALIGNMENT_LEFT,
		380 * ui, int(15 * ui), 3, 2, HudOverlay.COLOR_SHADOW)
	draw_multiline_string(font, Vector2(x, y + 19 * ui), _objective(mission), HORIZONTAL_ALIGNMENT_LEFT,
		380 * ui, int(15 * ui), 3, Color(UiTheme.TEXT, 0.88))


## What is left to do, in one line if the numbers say it, else the mission's own words.
func _objective(mission: Dictionary) -> String:
	var goal := int(mission.get("goal", 0))
	var progress := int(mission.get("progress", 0))
	var station: StationState = sim.stations.get(mission.get("station", -1))
	var ware: StringName = mission.get("ware", &"")
	if goal > 1 and station != null and GameData.WARES.has(ware):
		return "%s: %d / %d to %s" % [GameData.WARES[ware].name, progress, goal, station.name]
	if mission.get("type") == &"patrol" and goal > 0:
		return "%d:%02d left on patrol" % [(goal - progress) / 60, (goal - progress) % 60]
	return String(mission.get("objective", mission.get("text", "")))


func _draw_log(font: Font, vp: Vector2, ui: float) -> void:
	var y := vp.y - 30.0 * ui
	for i in range(_log_text.size() - 1, -1, -1):
		var age := _time - _log_time[i]
		if age > LOG_TIME:
			break
		var a := 1.0 - smoothstep(LOG_TIME - 2.0, LOG_TIME, age)
		draw_rect(Rect2(24 * ui, y - 12 * ui, 2.5 * ui, 15 * ui), Color(_log_color[i], a))
		_text(font, Vector2(34 * ui, y), _log_text[i], int(14 * ui), Color(UiTheme.TEXT, a * 0.92), -1)
		y -= 21.0 * ui


func _draw_title(font: Font, vp: Vector2, ui: float) -> void:
	var a := smoothstep(0.0, 1.0, _title_time) * smoothstep(0.0, 0.7, TITLE_TIME - _title_time)
	var y := vp.y * 0.27
	_text(font, Vector2(vp.x * 0.5, y), _title.to_upper(), int(42 * ui), Color(UiTheme.TEXT, a), 0)
	_text(font, Vector2(vp.x * 0.5, y + 32 * ui), _subtitle, int(18 * ui), Color(UiTheme.TEXT_DIM, a), 0)
	draw_rect(Rect2(vp.x * 0.5 - 90 * ui, y + 48 * ui, 180 * ui, maxf(1.5 * ui, 1.0)), Color(UiTheme.ACCENT, a * 0.6))


func _draw_own_status(font: Font, vp: Vector2, ui: float) -> void:
	var health := session.ship.health
	var size := Vector2(250, 7) * ui
	var x := vp.x * 0.5 - size.x * 0.5
	# In the cockpit the instrument panel fills the bottom of the picture.
	var y := 86.0 * ui if session.camera_rig.mode == CameraRig.Mode.FIRST_PERSON else vp.y - 134.0 * ui
	var hull := health.get_fraction()
	var hull_color := HudOverlay.COLOR_HOSTILE if hull < 0.35 else HudOverlay.COLOR_WARN if hull < 0.65 else HudOverlay.COLOR_GOOD
	_bar(Rect2(Vector2(x, y), size), health.get_shield_fraction(), SHIELD)
	_bar(Rect2(Vector2(x, y + 12 * ui), size), hull, hull_color)
	_text(font, Vector2(x - 10 * ui, y + 8 * ui), "SHIELD", int(14 * ui), Color(SHIELD, 0.8), 1)
	_text(font, Vector2(x - 10 * ui, y + 21 * ui), "HULL", int(14 * ui), Color(hull_color, 0.8), 1)
	_text(font, Vector2(x + size.x + 10 * ui, y + 8 * ui), "%d" % roundi(health.shield), int(14 * ui), Color(SHIELD, 0.8), -1)
	_text(font, Vector2(x + size.x + 10 * ui, y + 21 * ui), "%d" % roundi(health.current), int(14 * ui), Color(hull_color, 0.8), -1)
	if _flash > 0.0:
		draw_rect(Rect2(x - 3 * ui, y - 3 * ui, size.x + 6 * ui, 25 * ui), Color(1, 1, 1, _flash * 0.6), false, 1.5 * ui)


func _draw_target(font: Font, vp: Vector2, ui: float) -> void:
	if tracker == null or not is_instance_valid(tracker.target):
		return
	var body := tracker.target
	var ship := body as ShipController
	var health := Health.of(body)
	if health == null:
		return
	var x := vp.x - 24.0 * ui
	var y := 84.0 * ui
	var name_ := "Practice Drone"
	var line := "Training Range"
	if ship != null and sim.ships.has(ship.sim_id):
		var state := sim.ships[ship.sim_id]
		name_ = state.name
		line = "%s   %s" % [String(state.def().name), GameData.FACTIONS[state.owner].name]
	var color := HudOverlay.relation_color(TargetTracker.relation_of(body))
	_text(font, Vector2(x, y), name_, int(20 * ui), color, 1)
	_text(font, Vector2(x, y + 20 * ui), line, int(16 * ui), Color(UiTheme.TEXT, 0.85), 1)
	var size := Vector2(200, 5) * ui
	var at := Vector2(x - size.x, y + 30 * ui)
	if health is ShipHealth:
		_bar(Rect2(at, size), (health as ShipHealth).get_shield_fraction(), SHIELD)
		at.y += 9 * ui
	_bar(Rect2(at, size), health.get_fraction(), color)
	_text(font, Vector2(x, at.y + 24 * ui), Units.distance(body.global_position.distance_to(session.ship.global_position)),
		int(16 * ui), Color(UiTheme.TEXT, 0.85), 1)


func _bar(rect: Rect2, fraction: float, color: Color) -> void:
	draw_rect(rect, Color(color, 0.16))
	draw_rect(Rect2(rect.position, Vector2(rect.size.x * clampf(fraction, 0.0, 1.0), rect.size.y)), Color(color, 0.85))


## align: -1 left, 0 centre, 1 right.
func _text(font: Font, pos: Vector2, text: String, size: int, color: Color, align: int) -> void:
	var width := -1.0
	var alignment := HORIZONTAL_ALIGNMENT_LEFT
	if align >= 0:
		width = 900.0
		alignment = HORIZONTAL_ALIGNMENT_CENTER if align == 0 else HORIZONTAL_ALIGNMENT_RIGHT
		pos.x -= width * (0.5 if align == 0 else 1.0)
	draw_string_outline(font, pos, text, alignment, width, size, maxi(size / 6, 2), Color(HudOverlay.COLOR_SHADOW, color.a * 0.8))
	draw_string(font, pos, text, alignment, width, size, color)
