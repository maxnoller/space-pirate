class_name InstrumentScale
extends Control
## A graduated scale with a red needle: loading progress, performance impact, anything 0..1.

@export var major := 10
@export var minor := 5
var value := 0.0:
	set(v):
		value = clampf(v, 0.0, 1.0)
		queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(120, 22)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var base := size.y - 1.0
	var steps := major * minor
	for i in steps + 1:
		var x := roundf(size.x * i / steps)
		var tall := i % minor == 0
		var lit := float(i) / steps <= value + 0.001
		var color := Color(UiTheme.TEXT, (0.85 if lit else 0.30) * (1.0 if tall else 0.6))
		draw_line(Vector2(x, base), Vector2(x, base - size.y * (0.42 if tall else 0.22)), color, 1.0)
	draw_line(Vector2(0, base), Vector2(size.x, base), UiTheme.LINE_STRONG, 1.0)
	var nx := size.x * value
	draw_line(Vector2(nx, base), Vector2(nx, 0), UiTheme.NEEDLE, 2.0, true)
	draw_colored_polygon(PackedVector2Array([Vector2(nx - 4, 0), Vector2(nx + 4, 0), Vector2(nx, 7)]), UiTheme.NEEDLE)
