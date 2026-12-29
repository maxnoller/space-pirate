class_name HudOverlay
extends Control
## Immediate-mode HUD drawing: nose crosshair, mouse-steer cursor, velocity markers,
## speed/throttle and boost gauges, flight status and toasts.
##
## Batches all geometry before text to minimize 2D draw calls, reads physics-interpolated
## ship state for 165+ Hz smoothness, and caches formatted strings to avoid per-frame GC churn.

const COLOR_MAIN := Color(0.55, 0.95, 1.0, 0.92)
const COLOR_DIM := Color(0.55, 0.95, 1.0, 0.32)
## Small text has to stay readable in front of a bright planet or nebula.
const COLOR_LABEL := Color(0.55, 0.95, 1.0, 0.78)
const COLOR_FAINT := Color(0.55, 0.95, 1.0, 0.14)
# These three change with the colour vision setting, see use_signal_colors().
static var COLOR_WARN := Color(1.0, 0.68, 0.22, 0.95)
static var COLOR_GOOD := Color(0.45, 1.0, 0.6, 0.95)
static var COLOR_HOSTILE := Color(1.0, 0.36, 0.28, 0.95)
const COLOR_NEUTRAL := Color(0.86, 0.88, 0.8, 0.92)
const COLOR_PLASMA := Color(0.4, 1.0, 0.75, 0.95)
const ASSIST_LABELS: Array[String] = ["ASSIST OFF", "ASSIST LOW", "ASSIST HIGH"]
const COLOR_SHADOW := Color(0.0, 0.02, 0.04, 0.8)

var ship: ShipController
var flight_input: PlayerFlightInput
var camera_rig: CameraRig
var tracker: TargetTracker
var session: PlayerSession
## Docked, dead or jumping: only toasts and the frame rate are drawn.
var minimal := false
## Hidden when the detailed F2 perf overlay is active so the top-right corner doesn't overlap.
var show_corner_fps := true
## Size of the instruments, 1 = designed size (gameplay/hud_scale).
var scale_factor := 1.0

var _toast_text := ""
var _toast_time := 0.0
var _fps_smoothed := 60.0
var _hit_time := 0.0
var _hit_killed := false
var _nose_distance := 2000.0
var _tri_buf := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])

# Cached formatted strings (reformatted only when the rounded display value changes).
var _help_hint := "F1  CONTROLS"
var _speed_unit := "M/S"
var _cached_speed := -99999
var _cached_speed_str := "0"
var _cached_set := -99999
var _cached_set_fa := false
var _cached_set_str := "SET 0"
var _cached_thr := -99999
var _cached_thr_str := "THR 0%"
var _cached_boost := -99999
var _cached_boost_str := "100%"
var _cached_zoom_tenths := -1
var _cached_zoom_str := "CHASE 1.0x"
var _cached_range := -1
var _cached_range_str := "0 m"
var _cached_fps := -1
var _cached_fps_str := "60 FPS"

# Fixed-capacity status chip scratch (max 7 chips) to avoid per-frame Array allocations.
var _status_labels: Array[String] = ["", "", "", "", "", "", ""]
var _status_colors: Array[Color] = [COLOR_MAIN, COLOR_MAIN, COLOR_MAIN, COLOR_MAIN, COLOR_MAIN, COLOR_MAIN, COLOR_MAIN]
var _status_count := 0
var _target_on_screen := false
var _target_screen := Vector2.ZERO


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_priority = 20


static func relation_color(relation: ShipController.Relation) -> Color:
	match relation:
		ShipController.Relation.HOSTILE:
			return COLOR_HOSTILE
		ShipController.Relation.FRIENDLY:
			return COLOR_GOOD
		ShipController.Relation.OWN:
			return COLOR_MAIN
	return COLOR_NEUTRAL


## mode: &"off" or a colour vision setting; see UiTheme.SIGNAL_COLORS.
func use_signal_colors(mode: StringName) -> void:
	var standard := mode == &"off"
	COLOR_GOOD = Color(0.45, 1.0, 0.6, 0.95) if standard else Color(UiTheme.good(), 0.95)
	COLOR_WARN = Color(1.0, 0.68, 0.22, 0.95) if standard else Color(UiTheme.warn(), 0.95)
	COLOR_HOSTILE = Color(1.0, 0.36, 0.28, 0.95) if standard else Color(UiTheme.bad(), 0.95)


## Call after changing units or key bindings.
func refresh_texts() -> void:
	_help_hint = GameInput.action_text(GameInput.TOGGLE_HELP).to_upper() + "  CONTROLS"
	_speed_unit = Units.speed_unit().to_upper()
	_cached_range = -1


func toast(text: String) -> void:
	_toast_text = text
	_toast_time = 2.0


## Flashes the hit marker around the crosshair.
func notify_hit(killed: bool) -> void:
	_hit_time = 0.4 if killed else 0.15
	_hit_killed = killed


func _process(delta: float) -> void:
	_hit_time = maxf(_hit_time - delta, 0.0)
	# Draw the crosshair at the target's depth: in chase view the camera sits off the gun line,
	# so crosshair and lead marker only line up correctly at the same distance.
	var nose_goal := 2000.0
	if tracker != null and is_instance_valid(tracker.target):
		nose_goal = maxf(tracker.target.global_position.distance_to(ship.global_position), 60.0)
	_nose_distance = lerpf(_nose_distance, nose_goal, 1.0 - exp(-12.0 * delta))
	_toast_time = maxf(_toast_time - delta, 0.0)
	if delta > 0.0:
		_fps_smoothed = lerpf(_fps_smoothed, 1.0 / delta, 0.05)
	queue_redraw()


func _draw() -> void:
	if ship == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var vp := get_viewport_rect().size
	if vp.y < 120.0:
		return  # e.g. headless runs
	var center := vp * 0.5
	var ui := vp.y / 1080.0 * scale_factor
	var font := ThemeDB.fallback_font

	minimal = session != null and (session.is_dead or session.is_jumping
		or session.dock_state == PlayerSession.Dock.CAPTURE or session.dock_state == PlayerSession.Dock.DOCKED)
	if minimal:
		_draw_corner_text(vp, ui, font, true)
		_draw_corner_text(vp, ui, font, false)
		_draw_toast(vp, center, ui, font, true)
		_draw_toast(vp, center, ui, font, false)
		return

	_build_status_items()

	# Pass 1: all 2D geometry (lines, arcs, rects, circles, polygon) so Godot batches them.
	_draw_nose_marker(cam, ui)
	_draw_velocity_markers(cam, ui)
	_draw_target_geom(cam, ui)
	_draw_stick(center, ui)
	_draw_speed_gauge_geom(center, ui)
	_draw_boost_gauge_geom(center, ui)
	_draw_heat_gauge_geom(center, ui)
	_draw_status_geom(vp, ui)

	# Pass 2: all text outlines, then Pass 3: all text fills (avoids outline/fill atlas switches).
	_draw_all_text(vp, center, ui, font, true)
	_draw_all_text(vp, center, ui, font, false)


func _draw_all_text(vp: Vector2, center: Vector2, ui: float, font: Font, outline: bool) -> void:
	_draw_speed_gauge_text(center, ui, font, outline)
	_draw_boost_gauge_text(center, ui, font, outline)
	_draw_heat_gauge_text(center, ui, font, outline)
	_draw_target_text(ui, font, outline)
	_draw_status_text(vp, ui, font, outline)
	_draw_corner_text(vp, ui, font, outline)
	_draw_toast(vp, center, ui, font, outline)


func _draw_toast(vp: Vector2, center: Vector2, ui: float, font: Font, outline: bool) -> void:
	if _toast_time > 0.0:
		var a := clampf(_toast_time / 0.4, 0.0, 1.0)
		_text(font, Vector2(center.x, vp.y * 0.2), _toast_text, int(30 * ui), Color(COLOR_MAIN, a), HORIZONTAL_ALIGNMENT_CENTER, outline)


func _draw_nose_marker(cam: Camera3D, ui: float) -> void:
	var xf := ship.get_global_transform_interpolated()
	var target := xf.origin - xf.basis.z.normalized() * _nose_distance
	if cam.is_position_behind(target):
		return
	var p := cam.unproject_position(target)
	var r := 14.0 * ui
	var gap := 6.0 * ui
	var w := maxf(1.5 * ui, 1.0)
	draw_line(p + Vector2(-gap, 0.0), p + Vector2(-r, 0.0), COLOR_MAIN, w, true)
	draw_line(p + Vector2(gap, 0.0), p + Vector2(r, 0.0), COLOR_MAIN, w, true)
	draw_line(p + Vector2(0.0, gap), p + Vector2(0.0, r), COLOR_MAIN, w, true)
	draw_line(p + Vector2(-r * 0.5, -gap), p + Vector2(r * 0.5, -gap), COLOR_MAIN, w, true)
	draw_circle(p, 1.6 * ui, COLOR_MAIN)
	if ship.travel_state == ShipController.Travel.CHARGING:
		draw_arc(p, 32.0 * ui, -PI * 0.5, -PI * 0.5 + TAU * minf(ship.travel_charge, 1.0), 48, COLOR_MAIN, w * 2.0, true)
	var heavy := ship.heavy_weapon
	if heavy != null and heavy.charge > 0.0:
		var full := heavy.charge >= 1.0
		var plasma := COLOR_PLASMA if heavy.charge >= heavy.stats.min_charge else COLOR_DIM
		draw_arc(p, 25.0 * ui, -PI * 0.5, -PI * 0.5 + TAU * heavy.charge, 40, plasma, w * (3.0 if full else 2.0), true)
	if _hit_time > 0.0:
		var col := COLOR_HOSTILE if _hit_killed else Color.WHITE
		var near := (34.0 if _hit_killed else 31.0) * ui
		var far := near + (12.0 if _hit_killed else 8.0) * ui
		for i in 4:
			var d := Vector2.from_angle(PI * 0.25 + i * PI * 0.5)
			draw_line(p + d * near, p + d * far, col, w * 1.6, true)


## Bracket + health bar on the tracked target, and the lead marker to put the crosshair on.
func _draw_target_geom(cam: Camera3D, ui: float) -> void:
	_target_on_screen = false
	if tracker == null or not is_instance_valid(tracker.target):
		return
	var pos := tracker.target.get_global_transform_interpolated().origin
	if cam.is_position_behind(pos):
		return
	var p := cam.unproject_position(pos)
	var dist := maxf(cam.global_position.distance_to(pos), 1.0)
	var px_per_m := get_viewport_rect().size.y * 0.5 / tan(deg_to_rad(cam.fov * 0.5)) / dist
	var body := tracker.target as ShipController
	var color := relation_color(TargetTracker.relation_of(tracker.target))
	var r := clampf((body.get_half_length() * 0.75 if body != null else 3.4) * px_per_m, 24.0 * ui, 260.0 * ui)
	var w := maxf(1.5 * ui, 1.0)
	_target_on_screen = true
	_target_screen = p + Vector2(0.0, r)
	for i in 4:
		var sx := 1.0 if i % 2 == 0 else -1.0
		var sy := 1.0 if i < 2 else -1.0
		var c := p + Vector2(sx, sy) * r
		var arm := minf(r * 0.45, 26.0 * ui)
		draw_line(c, c - Vector2(sx * arm, 0.0), color, w, true)
		draw_line(c, c - Vector2(0.0, sy * arm), color, w, true)
	var health := Health.of(tracker.target)
	var bar := Rect2(p.x - 28.0 * ui, p.y - r - 14.0 * ui, 56.0 * ui, 4.0 * ui)
	draw_rect(bar, COLOR_SHADOW, true)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * health.get_fraction(), bar.size.y)), color, true)
	if health is ShipHealth:
		bar.position.y -= 6.0 * ui
		draw_rect(bar, COLOR_SHADOW, true)
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * (health as ShipHealth).get_shield_fraction(), bar.size.y)),
			Color(0.45, 0.72, 1.0, 0.95), true)
	if distance_too_far_to_shoot(dist):
		return

	var lead := tracker.get_lead_point()
	if not lead.is_finite() or cam.is_position_behind(lead):
		return
	var lp := cam.unproject_position(lead)
	draw_line(p, lp, Color(color, 0.3), w, true)
	draw_arc(lp, 9.0 * ui, 0.0, TAU, 24, color, w * 1.4, true)
	draw_circle(lp, 2.0 * ui, color)
	# Aim assist will bring the next shot onto the target: the circle turns green and doubles.
	if ship.weapon.is_assist_engaged():
		draw_arc(lp, 9.0 * ui, 0.0, TAU, 24, COLOR_GOOD, w * 1.8, true)
		draw_arc(lp, 13.0 * ui, 0.0, TAU, 28, COLOR_GOOD, w, true)
	# The plasma bolt is slower, so it needs more lead: shown while charging.
	var heavy := ship.heavy_weapon
	if heavy == null or heavy.charge <= 0.0:
		return
	var heavy_lead := tracker.get_lead_point_for(heavy.stats.muzzle_speed, heavy.stats.lifetime)
	if not heavy_lead.is_finite() or cam.is_position_behind(heavy_lead):
		return
	var hp := cam.unproject_position(heavy_lead)
	var s := 12.0 * ui
	draw_line(p, hp, Color(COLOR_PLASMA, 0.3), w, true)
	for i in 4:
		draw_line(hp + Vector2.from_angle(i * PI * 0.5) * s, hp + Vector2.from_angle((i + 1) * PI * 0.5) * s, COLOR_PLASMA, w * 1.4, true)


static func distance_too_far_to_shoot(distance: float) -> bool:
	return distance > TargetTracker.MAX_RANGE


func _draw_target_text(ui: float, font: Font, outline: bool) -> void:
	if not _target_on_screen or not is_instance_valid(tracker.target):
		return
	var dist := roundi(ship.global_position.distance_to(tracker.target.global_position))
	if dist != _cached_range:
		_cached_range = dist
		_cached_range_str = Units.distance(dist)
	var color := relation_color(TargetTracker.relation_of(tracker.target))
	if tracker.manual_lock:
		_text(font, _target_screen + Vector2(0.0, 40.0 * ui), "LOCKED", int(13 * ui), color, HORIZONTAL_ALIGNMENT_CENTER, outline)
	_text(font, _target_screen + Vector2(0.0, 23.0 * ui), _cached_range_str, int(17 * ui), color, HORIZONTAL_ALIGNMENT_CENTER, outline)


func _draw_velocity_markers(cam: Camera3D, ui: float) -> void:
	var v := ship.get_linear_velocity_interpolated()
	var speed_sq := v.length_squared()
	if speed_sq < 1.0:
		return
	var cam_pos := cam.global_position
	var dir := v / sqrt(speed_sq)
	var w := maxf(1.5 * ui, 1.0)
	var r := 11.0 * ui
	var pro := cam_pos + dir * 5000.0
	if not cam.is_position_behind(pro):
		var p := cam.unproject_position(pro)
		draw_arc(p, r, 0.0, TAU, 24, COLOR_GOOD, w, true)
		draw_line(p + Vector2(0, -r), p + Vector2(0, -r * 1.8), COLOR_GOOD, w, true)
		draw_line(p + Vector2(-r, 0), p + Vector2(-r * 1.8, 0), COLOR_GOOD, w, true)
		draw_line(p + Vector2(r, 0), p + Vector2(r * 1.8, 0), COLOR_GOOD, w, true)
		draw_circle(p, 2.0 * ui, COLOR_GOOD)
	var retro := cam_pos - dir * 5000.0
	if not cam.is_position_behind(retro):
		var p := cam.unproject_position(retro)
		draw_arc(p, r, 0.0, TAU, 24, COLOR_WARN, w, true)
		var k := r * 0.7
		draw_line(p + Vector2(-k, -k), p + Vector2(k, k), COLOR_WARN, w, true)
		draw_line(p + Vector2(-k, k), p + Vector2(k, -k), COLOR_WARN, w, true)


func _draw_stick(center: Vector2, ui: float) -> void:
	if flight_input == null:
		return
	var radius := flight_input.get_stick_radius_px()
	var w := maxf(1.2 * ui, 1.0)
	draw_arc(center, radius, 0.0, TAU, 64, COLOR_FAINT, w, true)
	draw_arc(center, radius * flight_input.stick_deadzone, 0.0, TAU, 24, COLOR_DIM, w, true)
	var stick := flight_input.virtual_stick
	var stick_len := stick.length()
	if stick_len <= flight_input.stick_deadzone * 0.5:
		return
	var p := center + stick * radius
	var active := stick_len > flight_input.stick_deadzone
	var col := COLOR_MAIN if active else COLOR_DIM
	var from := center + (stick / stick_len) * radius * flight_input.stick_deadzone
	draw_line(from, p, Color(col, col.a * 0.6), w, true)
	draw_arc(p, 7.0 * ui, 0.0, TAU, 20, col, w * 1.4, true)
	draw_circle(p, 2.0 * ui, col)


static func _speed_to_y(s: float, top: float, h: float, vmin: float, vmax: float) -> float:
	return top + h * (1.0 - (s - vmin) / (vmax - vmin))


func _draw_speed_gauge_geom(center: Vector2, ui: float) -> void:
	var stats := ship.stats
	var h := 220.0 * ui
	var bw := 10.0 * ui
	var x := center.x - 330.0 * ui
	var top := center.y + 30.0 * ui
	var vmin := -stats.max_speed_reverse
	var vmax := stats.boost_max_speed
	var zero_y := _speed_to_y(0.0, top, h, vmin, vmax)
	var w := maxf(1.2 * ui, 1.0)
	draw_rect(Rect2(x, top, bw, h), COLOR_FAINT, true)
	draw_rect(Rect2(x, top, bw, h), COLOR_DIM, false, w)
	var max_y := _speed_to_y(stats.max_speed_forward, top, h, vmin, vmax)
	draw_line(Vector2(x - 4 * ui, max_y), Vector2(x + bw + 4 * ui, max_y), COLOR_DIM, w)
	draw_line(Vector2(x - 6 * ui, zero_y), Vector2(x + bw + 6 * ui, zero_y), COLOR_MAIN, w)
	var fwd := clampf(ship.get_forward_speed_interpolated(), vmin, vmax)
	var fy := _speed_to_y(fwd, top, h, vmin, vmax)
	var fill_col := COLOR_WARN if ship.is_boosting else COLOR_MAIN
	draw_rect(Rect2(x + 2 * ui, minf(fy, zero_y), bw - 4 * ui, absf(zero_y - fy)), Color(fill_col, 0.7), true)
	if ship.flight_assist:
		var cy := _speed_to_y(clampf(ship.get_commanded_forward_speed(), vmin, vmax), top, h, vmin, vmax)
		_tri_buf[0] = Vector2(x + bw + 3 * ui, cy)
		_tri_buf[1] = Vector2(x + bw + 13 * ui, cy - 6 * ui)
		_tri_buf[2] = Vector2(x + bw + 13 * ui, cy + 6 * ui)
		draw_colored_polygon(_tri_buf, COLOR_MAIN)


func _draw_speed_gauge_text(center: Vector2, ui: float, font: Font, outline: bool) -> void:
	var bw := 10.0 * ui
	var x := center.x - 330.0 * ui
	var top := center.y + 30.0 * ui
	var size_big := int(34 * ui)
	var size_small := int(17 * ui)
	var tx := x + bw + 22 * ui

	var spd := roundi(Units.speed_value(ship.get_speed_interpolated()))
	if spd != _cached_speed:
		_cached_speed = spd
		_cached_speed_str = "%d" % spd
	_text(font, Vector2(tx, top + 30 * ui), _cached_speed_str, size_big, COLOR_MAIN, HORIZONTAL_ALIGNMENT_LEFT, outline)
	_text(font, Vector2(tx, top + 48 * ui), _speed_unit, size_small, COLOR_LABEL, HORIZONTAL_ALIGNMENT_LEFT, outline)

	var cmd_spd := roundi(Units.speed_value(ship.get_commanded_forward_speed()))
	if cmd_spd != _cached_set or ship.flight_assist != _cached_set_fa:
		_cached_set = cmd_spd
		_cached_set_fa = ship.flight_assist
		_cached_set_str = ("SET %d" % cmd_spd) if ship.flight_assist else "SET --"
	_text(font, Vector2(tx, top + 80 * ui), _cached_set_str, size_small, COLOR_MAIN, HORIZONTAL_ALIGNMENT_LEFT, outline)

	var thr := roundi(ship.throttle * 100.0)
	if thr != _cached_thr:
		_cached_thr = thr
		_cached_thr_str = "THR %d%%" % thr
	_text(font, Vector2(tx, top + 100 * ui), _cached_thr_str, size_small, COLOR_LABEL, HORIZONTAL_ALIGNMENT_LEFT, outline)


func _draw_boost_gauge_geom(center: Vector2, ui: float) -> void:
	var h := 220.0 * ui
	var bw := 10.0 * ui
	var x := center.x + 320.0 * ui
	var top := center.y + 30.0 * ui
	var w := maxf(1.2 * ui, 1.0)
	var frac := ship.get_boost_fraction()
	var col := COLOR_WARN if ship.boost_locked or frac < 0.2 else COLOR_MAIN
	draw_rect(Rect2(x, top, bw, h), COLOR_FAINT, true)
	draw_rect(Rect2(x, top, bw, h), COLOR_DIM, false, w)
	draw_rect(Rect2(x + 2 * ui, top + h * (1.0 - frac), bw - 4 * ui, h * frac), Color(col, 0.75), true)


func _draw_boost_gauge_text(center: Vector2, ui: float, font: Font, outline: bool) -> void:
	var x := center.x + 320.0 * ui
	var top := center.y + 30.0 * ui
	var frac := ship.get_boost_fraction()
	var col := COLOR_WARN if ship.boost_locked or frac < 0.2 else COLOR_MAIN
	var size_small := int(17 * ui)
	_text(font, Vector2(x - 12 * ui, top + 30 * ui), "BOOST", size_small, col, HORIZONTAL_ALIGNMENT_RIGHT, outline)
	var pct := roundi(frac * 100.0)
	if pct != _cached_boost:
		_cached_boost = pct
		_cached_boost_str = "%d%%" % pct
	_text(font, Vector2(x - 12 * ui, top + 50 * ui), _cached_boost_str, size_small, COLOR_LABEL, HORIZONTAL_ALIGNMENT_RIGHT, outline)
	if ship.is_boosting:
		_text(font, Vector2(x - 12 * ui, top + 76 * ui), "ACTIVE", size_small, COLOR_WARN, HORIZONTAL_ALIGNMENT_RIGHT, outline)


func _draw_heat_gauge_geom(center: Vector2, ui: float) -> void:
	if ship.weapon == null:
		return
	var h := 220.0 * ui
	var bw := 10.0 * ui
	var x := center.x + 340.0 * ui
	var top := center.y + 30.0 * ui
	var frac := ship.weapon.get_heat_fraction()
	draw_rect(Rect2(x, top, bw, h), COLOR_FAINT, true)
	draw_rect(Rect2(x, top, bw, h), COLOR_DIM, false, maxf(1.2 * ui, 1.0))
	draw_rect(Rect2(x + 2 * ui, top + h * (1.0 - frac), bw - 4 * ui, h * frac), Color(_heat_color(), 0.75), true)
	var heavy := ship.heavy_weapon
	if heavy == null:
		return
	x += 20.0 * ui
	frac = heavy.charge if heavy.charge > 0.0 else heavy.get_rearm_fraction()
	draw_rect(Rect2(x, top, bw, h), COLOR_FAINT, true)
	draw_rect(Rect2(x, top, bw, h), COLOR_DIM, false, maxf(1.2 * ui, 1.0))
	var fill := Color(COLOR_PLASMA, 0.85 if heavy.charge > 0.0 else 0.35)
	draw_rect(Rect2(x + 2 * ui, top + h * (1.0 - frac), bw - 4 * ui, h * frac), fill, true)


func _draw_heat_gauge_text(center: Vector2, ui: float, font: Font, outline: bool) -> void:
	if ship.weapon == null:
		return
	var pos := center + Vector2(382.0, 60.0) * ui
	_text(font, pos, "HEAT", int(17 * ui), _heat_color(), HORIZONTAL_ALIGNMENT_LEFT, outline)
	if ship.heavy_weapon != null:
		var state := "PLASMA"
		if ship.heavy_weapon.charge >= 1.0:
			state = "PLASMA  FULL"
		elif ship.heavy_weapon.get_rearm_fraction() < 1.0:
			state = "PLASMA  WAIT"
		_text(font, pos + Vector2(0.0, 50.0 * ui), state, int(17 * ui), COLOR_PLASMA, HORIZONTAL_ALIGNMENT_LEFT, outline)
	if ship.weapon.aim_assist != null:
		var level := ship.weapon.aim_assist.level
		_text(font, pos + Vector2(0.0, 80.0 * ui), ASSIST_LABELS[level], int(17 * ui), COLOR_MAIN, HORIZONTAL_ALIGNMENT_LEFT, outline)
	if ship.weapon.overheated:
		_text(font, pos + Vector2(0.0, 20.0 * ui), "COOLING", int(17 * ui), COLOR_HOSTILE, HORIZONTAL_ALIGNMENT_LEFT, outline)


func _heat_color() -> Color:
	if ship.weapon.overheated:
		return COLOR_HOSTILE
	return COLOR_WARN if ship.weapon.get_heat_fraction() > 0.7 else COLOR_MAIN


func _build_status_items() -> void:
	_status_count = 0
	if ship.flight_assist:
		_push_status("FA ON", COLOR_GOOD)
	else:
		_push_status("FA OFF", COLOR_WARN)
	if ship.full_stop_active:
		_push_status("FULL STOP", COLOR_WARN)
	if ship.is_boosting:
		_push_status("BOOST", COLOR_WARN)
	match ship.travel_state:
		ShipController.Travel.CHARGING:
			_push_status("CHARGING", COLOR_MAIN)
		ShipController.Travel.ACTIVE:
			_push_status("TRAVEL", COLOR_MAIN)
		ShipController.Travel.BRAKING:
			_push_status("BRAKING", COLOR_WARN)
	if session != null:
		if session.autopilot != null:
			_push_status("AUTOPILOT", COLOR_GOOD)
		if session.dock_state == PlayerSession.Dock.GRANTED:
			_push_status("DOCKING", COLOR_GOOD)
	if camera_rig != null:
		if camera_rig.mode == CameraRig.Mode.FIRST_PERSON:
			_push_status("COCKPIT", COLOR_LABEL)
		else:
			var z10 := roundi(camera_rig.get_zoom() * 10.0)
			if z10 != _cached_zoom_tenths:
				_cached_zoom_tenths = z10
				_cached_zoom_str = "CHASE %.1fx" % (z10 * 0.1)
			_push_status(_cached_zoom_str, COLOR_LABEL)
		if camera_rig.is_free_looking():
			_push_status("FREE LOOK", COLOR_MAIN)


func _push_status(label: String, col: Color) -> void:
	if _status_count >= _status_labels.size():
		return
	_status_labels[_status_count] = label
	_status_colors[_status_count] = col
	_status_count += 1


## The bottom of the screen; in the cockpit the instrument panel is there, so the top.
func _status_y(vp: Vector2, ui: float) -> float:
	return 60.0 * ui if camera_rig != null and camera_rig.mode == CameraRig.Mode.FIRST_PERSON else vp.y - 70.0 * ui


func _draw_status_geom(vp: Vector2, ui: float) -> void:
	var y := _status_y(vp, ui)
	var spacing := 150.0 * ui
	var start_x := vp.x * 0.5 - spacing * (_status_count - 1) * 0.5
	var bw := maxf(1.0 * ui, 1.0)
	for i in _status_count:
		var col := _status_colors[i]
		var cx := start_x + i * spacing
		var box := Rect2(cx - 64 * ui, y - 22 * ui, 128 * ui, 32 * ui)
		draw_rect(box, Color(col, 0.08), true)
		draw_rect(box, Color(col, 0.5), false, bw)


func _draw_status_text(vp: Vector2, ui: float, font: Font, outline: bool) -> void:
	var y := _status_y(vp, ui)
	var size := int(18 * ui)
	var spacing := 150.0 * ui
	var start_x := vp.x * 0.5 - spacing * (_status_count - 1) * 0.5
	for i in _status_count:
		var cx := start_x + i * spacing
		_text(font, Vector2(cx, y), _status_labels[i], size, _status_colors[i], HORIZONTAL_ALIGNMENT_CENTER, outline)


func _draw_corner_text(vp: Vector2, ui: float, font: Font, outline: bool) -> void:
	var size := int(17 * ui)
	_text(font, Vector2(vp.x - 24 * ui, vp.y - 30 * ui), _help_hint, size, COLOR_LABEL, HORIZONTAL_ALIGNMENT_RIGHT, outline)
	if show_corner_fps:
		var fps_i := roundi(_fps_smoothed)
		if fps_i != _cached_fps:
			_cached_fps = fps_i
			_cached_fps_str = "%d FPS" % fps_i
		_text(font, Vector2(vp.x - 24 * ui, 36 * ui), _cached_fps_str, size, COLOR_LABEL, HORIZONTAL_ALIGNMENT_RIGHT, outline)
	if flight_input != null and flight_input.enabled and not flight_input.scripted and not flight_input.is_mouse_captured():
		_text(font, Vector2(vp.x * 0.5, vp.y * 0.3), "MOUSE RELEASED  -  CLICK TO FLY", int(22 * ui), COLOR_WARN, HORIZONTAL_ALIGNMENT_CENTER, outline)


func _text(font: Font, pos: Vector2, text: String, size: int, color: Color,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, outline: bool = false) -> void:
	var width := -1.0
	var p := pos
	if align != HORIZONTAL_ALIGNMENT_LEFT:
		width = 600.0
		p.x -= width * (0.5 if align == HORIZONTAL_ALIGNMENT_CENTER else 1.0)
	if outline:
		draw_string_outline(font, p, text, align, width, size, maxi(size / 6, 2), COLOR_SHADOW)
	else:
		draw_string(font, p, text, align, width, size, color)
