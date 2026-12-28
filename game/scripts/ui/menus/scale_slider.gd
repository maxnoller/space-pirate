class_name ScaleSlider
extends HSlider
## Slider over a graduated scale. A taller mark shows the default value.

var default_value := NAN:
	set(v):
		default_value = v
		queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(200, 34)
	scrollable = false  # the wheel scrolls the page
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _draw() -> void:
	var inset := 8.5  # half the grabber
	var width := size.x - inset * 2.0
	var y := size.y * 0.5 + 7.0
	var faint := Color(UiTheme.TEXT, 0.22 if editable else 0.10)
	for i in 21:
		var x := roundf(inset + width * i / 20.0)
		draw_line(Vector2(x, y), Vector2(x, y + (5.0 if i % 5 == 0 else 3.0)), faint, 1.0)
	if is_finite(default_value) and max_value > min_value:
		var x := inset + width * (default_value - min_value) / (max_value - min_value)
		draw_line(Vector2(x, y - 1.0), Vector2(x, y + 8.0), Color(UiTheme.TEXT, 0.75 if editable else 0.3), 1.5)
