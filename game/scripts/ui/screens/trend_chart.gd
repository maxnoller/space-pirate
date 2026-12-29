class_name TrendChart
extends Control
## One measure over time: a line (balance, price) or bars above and below zero (income).
## Hovering shows the exact value; the tables beside it hold the same numbers.

enum Mode { LINE, BARS }

const LEFT := 62.0
const BOTTOM := 22.0
const TOP := 10.0
const RIGHT := 12.0

var mode := Mode.LINE
var empty_text := "Not enough data yet."
## Line: x = simulated seconds, y = value. Bars: x = start of the bucket.
var points := PackedVector2Array()
var value_format: Callable = UiKit.compact
var hover_format: Callable = UiTheme.credits
var bar_seconds := 60.0
## Optional labelled horizontal reference, NAN = none.
var reference := NAN
var reference_label := ""
var _mouse := -1.0


func _init() -> void:
	custom_minimum_size = Vector2(200, 130)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_exited.connect(func() -> void:
		_mouse = -1.0
		queue_redraw())


func set_points(p: PackedVector2Array) -> void:
	points = p
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_mouse = event.position.x
		queue_redraw()


func _draw() -> void:
	var font := get_theme_default_font()
	var fs := ScreenTheme.FONT_SMALL
	var area := Rect2(LEFT, TOP, size.x - LEFT - RIGHT, size.y - TOP - BOTTOM)
	if points.size() < (2 if mode == Mode.LINE else 1) or area.size.x < 10.0:
		draw_multiline_string(font, Vector2(0, size.y * 0.5), empty_text, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, -1, UiTheme.TEXT_DIM)
		return
	var lo := 0.0 if mode == Mode.BARS else points[0].y
	var hi := lo
	for p in points:
		lo = minf(lo, p.y)
		hi = maxf(hi, p.y)
	if not is_nan(reference):
		lo = minf(lo, reference)
		hi = maxf(hi, reference)
	var step := _nice_step(maxf(hi - lo, maxf(absf(hi) * 0.02, 1.0)) / 3.0)
	lo = floorf(lo / step) * step
	hi = maxf(ceilf(hi / step) * step, lo + step)
	var t0 := points[0].x
	var t1 := points[-1].x + (bar_seconds if mode == Mode.BARS else 0.0)
	t1 = maxf(t1, t0 + 1.0)
	var to_y := func(v: float) -> float: return area.end.y - (v - lo) / (hi - lo) * area.size.y
	var to_x := func(t: float) -> float: return area.position.x + (t - t0) / (t1 - t0) * area.size.x

	var v := lo
	while v <= hi + step * 0.5:
		var y: float = to_y.call(v)
		draw_line(Vector2(area.position.x, y), Vector2(area.end.x, y), Color(1, 1, 1, 0.13 if absf(v) < step * 0.01 else 0.05))
		draw_string(font, Vector2(0, y + 4.0), value_format.call(v), HORIZONTAL_ALIGNMENT_RIGHT, LEFT - 8.0, fs, UiTheme.TEXT_DIM)
		v += step
	draw_string(font, Vector2(area.position.x, size.y - 4.0), "%s ago" % UiKit.duration(t1 - t0), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.TEXT_DIM)
	draw_string(font, Vector2(area.position.x, size.y - 4.0), "now", HORIZONTAL_ALIGNMENT_RIGHT, area.size.x, fs, UiTheme.TEXT_DIM)
	if not is_nan(reference):
		var ry: float = to_y.call(reference)
		draw_dashed_line(Vector2(area.position.x, ry), Vector2(area.end.x, ry), Color(UiTheme.TEXT_DIM, 0.8), 1.0, 5.0)
		draw_string(font, Vector2(area.position.x + 4.0, ry - 4.0), reference_label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.TEXT_DIM)

	var hover := _nearest(to_x)
	if mode == Mode.BARS:
		var w := maxf(area.size.x * bar_seconds / (t1 - t0) - 2.0, 1.0)
		var zero: float = to_y.call(0.0)
		for i in points.size():
			var y: float = to_y.call(points[i].y)
			var color := UiTheme.good() if points[i].y >= 0.0 else UiTheme.bad()
			draw_rect(Rect2(float(to_x.call(points[i].x)) + 1.0, minf(y, zero), minf(w, 26.0), maxf(absf(zero - y), 1.0)),
				color if i == hover else Color(color, 0.7))
	else:
		var line := PackedVector2Array()
		for p in points:
			line.append(Vector2(to_x.call(p.x), to_y.call(p.y)))
		if line[-1].x - line[0].x > 2.0:
			for i in line.size() - 1:
				if line[i + 1].x - line[i].x > 0.01:
					draw_primitive(PackedVector2Array([line[i], line[i + 1], Vector2(line[i + 1].x, area.end.y), Vector2(line[i].x, area.end.y)]),
						PackedColorArray([Color(UiTheme.ACCENT, 0.1)]), PackedVector2Array())
		draw_polyline(line, UiTheme.ACCENT, 2.0, true)
		if hover >= 0:
			draw_line(Vector2(line[hover].x, area.position.y), Vector2(line[hover].x, area.end.y), Color(1, 1, 1, 0.25))
			draw_circle(line[hover], 4.0, UiTheme.ACCENT)
	if hover >= 0:
		var tip := "%s   %s" % [hover_format.call(roundi(points[hover].y)), "now" if t1 - points[hover].x < 1.0
			else UiKit.duration(t1 - points[hover].x) + " ago"]
		var tw := font.get_string_size(tip, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 16.0
		var tx := clampf(_mouse + 12.0, 0.0, size.x - tw)
		draw_rect(Rect2(tx, 0, tw, 22), ScreenTheme.HEAD)
		draw_rect(Rect2(tx, 0, tw, 22), UiTheme.LINE, false)
		draw_string(font, Vector2(tx + 8.0, 15.5), tip, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.TEXT)


func _nearest(to_x: Callable) -> int:
	if _mouse < LEFT:
		return -1
	var best := -1
	var dist := INF
	for i in points.size():
		var x: float = to_x.call(points[i].x + (bar_seconds * 0.5 if mode == Mode.BARS else 0.0))
		if absf(x - _mouse) < dist:
			dist = absf(x - _mouse)
			best = i
	return best


static func _nice_step(raw: float) -> float:
	var mag := pow(10.0, floorf(log(raw) / log(10.0)))
	for m: float in [1.0, 2.0, 5.0]:
		if raw <= m * mag * 1.0001:
			return m * mag
	return 10.0 * mag
