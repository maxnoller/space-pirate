class_name HudOverlay
extends Control
## Immediate-mode HUD drawing: nose crosshair, mouse-steer cursor, velocity markers,
## speed/throttle and boost gauges, flight status and toasts.
##
## Batches all geometry before text to minimize 2D draw calls, reads physics-interpolated
## ship state for 165+ Hz smoothness, and caches formatted strings to avoid per-frame GC churn.

const COLOR_MAIN := Color(0.55, 0.95, 1.0, 0.92)
const COLOR_DIM := Color(0.55, 0.95, 1.0, 0.32)
const COLOR_FAINT := Color(0.55, 0.95, 1.0, 0.14)
const COLOR_WARN := Color(1.0, 0.68, 0.22, 0.95)
const COLOR_GOOD := Color(0.45, 1.0, 0.6, 0.95)
const COLOR_SHADOW := Color(0.0, 0.02, 0.04, 0.55)

var ship: ShipController
var flight_input: PlayerFlightInput
var camera_rig: CameraRig
## Hidden when the detailed F2 perf overlay is active so the top-right corner doesn't overlap.
var show_corner_fps := true

var _toast_text := ""
var _toast_time := 0.0
var _fps_smoothed := 60.0
var _tri_buf := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])

# Cached formatted strings (reformatted only when the rounded display value changes).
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
var _cached_fps := -1
var _cached_fps_str := "60 FPS"

# Fixed-capacity status chip scratch (max 5 chips) to avoid per-frame Array allocations.
var _status_labels: Array[String] = ["", "", "", "", ""]
var _status_colors: Array[Color] = [COLOR_MAIN, COLOR_MAIN, COLOR_MAIN, COLOR_MAIN, COLOR_MAIN]
var _status_count := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_priority = 20


func toast(text: String) -> void:
	_toast_text = text
	_toast_time = 2.0


func _process(delta: float) -> void:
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
	var ui := vp.y / 1080.0
	var font := ThemeDB.fallback_font

	_build_status_items()

	# Pass 1: all 2D geometry (lines, arcs, rects, circles, polygon) so Godot batches them.
	_draw_nose_marker(cam, ui)
	_draw_velocity_markers(cam, ui)
	_draw_stick(center, ui)
	_draw_speed_gauge_geom(center, ui)
	_draw_boost_gauge_geom(center, ui)
	_draw_status_geom(vp, ui)

	# Pass 2: all text outlines, then Pass 3: all text fills (avoids outline/fill atlas switches).
	_draw_all_text(vp, center, ui, font, true)
	_draw_all_text(vp, center, ui, font, false)


func _draw_all_text(vp: Vector2, center: Vector2, ui: float, font: Font, outline: bool) -> void:
	_draw_speed_gauge_text(center, ui, font, outline)
	_draw_boost_gauge_text(center, ui, font, outline)
	_draw_status_text(vp, ui, font, outline)
	_draw_corner_text(vp, ui, font, outline)
	if _toast_time > 0.0:
		var a := clampf(_toast_time / 0.4, 0.0, 1.0)
		_text(font, Vector2(center.x, vp.y * 0.2), _toast_text, int(30 * ui), Color(COLOR_MAIN, a), HORIZONTAL_ALIGNMENT_CENTER, outline)


func _draw_nose_marker(cam: Camera3D, ui: float) -> void:
	var xf := ship.get_global_transform_interpolated()
	var target := xf.origin - xf.basis.z.normalized() * 2000.0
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
	var size_small := int(15 * ui)
	var tx := x + bw + 22 * ui

	var spd := roundi(ship.get_speed_interpolated())
	if spd != _cached_speed:
		_cached_speed = spd
		_cached_speed_str = "%d" % spd
	_text(font, Vector2(tx, top + 30 * ui), _cached_speed_str, size_big, COLOR_MAIN, HORIZONTAL_ALIGNMENT_LEFT, outline)
	_text(font, Vector2(tx, top + 48 * ui), "M/S", size_small, COLOR_DIM, HORIZONTAL_ALIGNMENT_LEFT, outline)

	var cmd_spd := roundi(ship.get_commanded_forward_speed())
	if cmd_spd != _cached_set or ship.flight_assist != _cached_set_fa:
		_cached_set = cmd_spd
		_cached_set_fa = ship.flight_assist
		_cached_set_str = ("SET %d" % cmd_spd) if ship.flight_assist else "SET --"
	_text(font, Vector2(tx, top + 80 * ui), _cached_set_str, size_small, COLOR_MAIN, HORIZONTAL_ALIGNMENT_LEFT, outline)

	var thr := roundi(ship.throttle * 100.0)
	if thr != _cached_thr:
		_cached_thr = thr
		_cached_thr_str = "THR %d%%" % thr
	_text(font, Vector2(tx, top + 100 * ui), _cached_thr_str, size_small, COLOR_DIM, HORIZONTAL_ALIGNMENT_LEFT, outline)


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
	var size_small := int(15 * ui)
	_text(font, Vector2(x - 12 * ui, top + 30 * ui), "BOOST", size_small, col, HORIZONTAL_ALIGNMENT_RIGHT, outline)
	var pct := roundi(frac * 100.0)
	if pct != _cached_boost:
		_cached_boost = pct
		_cached_boost_str = "%d%%" % pct
	_text(font, Vector2(x - 12 * ui, top + 50 * ui), _cached_boost_str, size_small, COLOR_DIM, HORIZONTAL_ALIGNMENT_RIGHT, outline)
	if ship.is_boosting:
		_text(font, Vector2(x - 12 * ui, top + 76 * ui), "ACTIVE", size_small, COLOR_WARN, HORIZONTAL_ALIGNMENT_RIGHT, outline)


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
	if camera_rig != null:
		if camera_rig.mode == CameraRig.Mode.FIRST_PERSON:
			_push_status("COCKPIT", COLOR_DIM)
		else:
			var z10 := roundi(camera_rig.get_zoom() * 10.0)
			if z10 != _cached_zoom_tenths:
				_cached_zoom_tenths = z10
				_cached_zoom_str = "CHASE %.1fx" % (z10 * 0.1)
			_push_status(_cached_zoom_str, COLOR_DIM)
		if camera_rig.is_free_looking():
			_push_status("FREE LOOK", COLOR_MAIN)


func _push_status(label: String, col: Color) -> void:
	if _status_count >= _status_labels.size():
		return
	_status_labels[_status_count] = label
	_status_colors[_status_count] = col
	_status_count += 1


func _draw_status_geom(vp: Vector2, ui: float) -> void:
	var y := vp.y - 70.0 * ui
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
	var y := vp.y - 70.0 * ui
	var size := int(18 * ui)
	var spacing := 150.0 * ui
	var start_x := vp.x * 0.5 - spacing * (_status_count - 1) * 0.5
	for i in _status_count:
		var cx := start_x + i * spacing
		_text(font, Vector2(cx, y), _status_labels[i], size, _status_colors[i], HORIZONTAL_ALIGNMENT_CENTER, outline)


func _draw_corner_text(vp: Vector2, ui: float, font: Font, outline: bool) -> void:
	var size := int(15 * ui)
	_text(font, Vector2(24 * ui, 36 * ui), "F1  CONTROLS", size, COLOR_DIM, HORIZONTAL_ALIGNMENT_LEFT, outline)
	if show_corner_fps:
		var fps_i := roundi(_fps_smoothed)
		if fps_i != _cached_fps:
			_cached_fps = fps_i
			_cached_fps_str = "%d FPS" % fps_i
		_text(font, Vector2(vp.x - 24 * ui, 36 * ui), _cached_fps_str, size, COLOR_DIM, HORIZONTAL_ALIGNMENT_RIGHT, outline)
	if flight_input != null and not flight_input.scripted and not flight_input.is_mouse_captured():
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
