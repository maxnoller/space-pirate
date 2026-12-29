class_name OptionStepper
extends Control
## Picks one of a few options: left and right step through them, a click on a side does the same.
## A row of marks shows how many options there are and where you are. Easier with a gamepad than
## a drop-down list, and the neighbours of the current value are one press away.

signal selected(index: int)

var labels := PackedStringArray():
	set(v):
		labels = v
		queue_redraw()
var index := 0:
	set(v):
		index = clampi(v, 0, maxi(labels.size() - 1, 0))
		queue_redraw()
var disabled := false:
	set(v):
		disabled = v
		focus_mode = Control.FOCUS_NONE if v else Control.FOCUS_ALL
		queue_redraw()

const SIDE := 38.0

var _hover_side := 0


func _init() -> void:
	custom_minimum_size = Vector2(260, 40)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	focus_mode = Control.FOCUS_ALL
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	mouse_exited.connect(func() -> void:
		_hover_side = 0
		queue_redraw())


func step(by: int) -> void:
	var next := clampi(index + by, 0, labels.size() - 1)
	if disabled or next == index:
		return
	index = next
	UiRuntime.play(&"tick")
	selected.emit(index)


func _gui_input(event: InputEvent) -> void:
	if disabled:
		return
	if event is InputEventMouseMotion:
		var side := 0
		if event.position.x < size.x * 0.5 and index > 0:
			side = -1
		elif event.position.x >= size.x * 0.5 and index < labels.size() - 1:
			side = 1
		if side != _hover_side:
			_hover_side = side
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		step(-1 if event.position.x < size.x * 0.5 else 1)
		accept_event()
	elif event.is_action_pressed(&"ui_left", true):
		step(-1)
		accept_event()
	elif event.is_action_pressed(&"ui_right", true):
		step(1)
		accept_event()
	elif event.is_action_pressed(&"ui_accept"):
		if index == labels.size() - 1:
			step(-index)
		else:
			step(1)
		accept_event()


func _draw() -> void:
	var area := Rect2(Vector2.ZERO, size)
	var alpha := 0.35 if disabled else 1.0
	draw_style_box(UiTheme.box(UiTheme.FILL if not disabled else Color(UiTheme.FILL, 0.02), Color(UiTheme.LINE, UiTheme.LINE.a * alpha)), area)
	if has_focus():
		draw_style_box(UiTheme.focus_box(), area)
	if labels.is_empty():
		return
	for side: int in [-1, 1]:
		var possible := index > 0 if side < 0 else index < labels.size() - 1
		var c := Vector2(SIDE * 0.5 if side < 0 else size.x - SIDE * 0.5, size.y * 0.5)
		var color := Color(UiTheme.TEXT, (0.75 if possible else 0.15) * alpha)
		if side == _hover_side and not disabled:
			color = UiTheme.ACCENT
			draw_rect(Rect2(0.0 if side < 0 else size.x - SIDE, 1.0, SIDE, size.y - 2.0), UiTheme.FILL_HOVER)
		draw_polyline(PackedVector2Array([c + Vector2(-3.0 * side, -6), c + Vector2(3.0 * side, 0), c + Vector2(-3.0 * side, 6)]), color, 1.8, true)
	var font := get_theme_default_font()
	var font_size := UiTheme.FONT_SIZE
	var width := size.x - SIDE * 2.0
	while font_size > 13 and font.get_string_size(labels[index], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width:
		font_size -= 1
	draw_string(font, Vector2(SIDE, size.y * 0.5 + font_size * 0.36 - 3.0), labels[index], HORIZONTAL_ALIGNMENT_CENTER, width, font_size,
		Color(UiTheme.TEXT, alpha))
	var pitch := minf(16.0, width / labels.size())
	var x := size.x * 0.5 - pitch * (labels.size() - 1) * 0.5
	for i in labels.size():
		var here := i == index
		draw_rect(Rect2(x + i * pitch - pitch * 0.36, size.y - 6.0, pitch * 0.72, 2.0),
			Color(UiTheme.NEEDLE if here else UiTheme.TEXT, (1.0 if here else 0.2) * alpha))
