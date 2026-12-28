class_name StatBar
extends Control
## One line of a ship comparison: name, value, difference to the other ship, and a bar on which a tick
## marks the other ship.

var caption := ""
var value := 0.0
var other := NAN
var full := 1.0
var unit := ""


func _init() -> void:
	custom_minimum_size = Vector2(120, 34)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func show_values(title: String, mine: float, compared: float, scale_to: float, suffix := "") -> void:
	caption = title
	value = mine
	other = compared
	full = maxf(scale_to, 1.0)
	unit = suffix
	queue_redraw()


func _draw() -> void:
	var font := get_theme_default_font()
	var fs := ScreenTheme.FONT
	draw_string(font, Vector2(0, 17), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.TEXT_DIM)
	draw_string(font, Vector2(0, 17), UiKit.num(value) + unit, HORIZONTAL_ALIGNMENT_RIGHT, size.x - 78.0, fs, UiTheme.TEXT)
	if not is_nan(other):
		var diff := value - other
		draw_string(font, Vector2(size.x - 72.0, 17), "same" if absf(diff) < 0.5 else ("+" if diff > 0.0 else "") + UiKit.compact(diff),
			HORIZONTAL_ALIGNMENT_RIGHT, 72.0, ScreenTheme.FONT_SMALL,
			UiTheme.TEXT_DIM if absf(diff) < 0.5 else UiTheme.good() if diff > 0.0 else UiTheme.bad())
	draw_rect(Rect2(0, 25, size.x, 3), Color(UiTheme.TEXT, 0.1))
	draw_rect(Rect2(0, 25, size.x * clampf(value / full, 0.0, 1.0), 3), Color(UiTheme.ACCENT, 0.8))
	if not is_nan(other):
		draw_rect(Rect2(size.x * clampf(other / full, 0.0, 1.0) - 1.0, 22, 2, 9), UiTheme.TEXT)
