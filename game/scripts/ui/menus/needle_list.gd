class_name NeedleList
extends VBoxContainer
## The entries of a main or pause menu beside a graduated scale. A red needle slides to the entry
## that has the focus; the mouse moves the focus too, so there is always exactly one candidate.

const GUTTER := 34.0

var _needle := -1.0
var _entries: Array[Button] = []


func _init() -> void:
	add_theme_constant_override("separation", 2)


func add_entry(text: String, action: Callable, note := "") -> Button:
	var button := UiTheme.button(text, action)
	var empty := StyleBoxEmpty.new()
	empty.content_margin_left = GUTTER
	empty.content_margin_right = 20.0
	empty.content_margin_top = 7.0
	empty.content_margin_bottom = 7.0
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		button.add_theme_stylebox_override(state, empty)
	button.add_theme_font_size_override("font_size", 25)
	button.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_focus_color", Color.WHITE)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	# Only a mouse that moves: one that merely rests where the list appears must not pick an entry.
	button.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseMotion and not button.disabled and not button.has_focus():
			button.grab_focus())
	add_child(button)
	_entries.append(button)
	if not note.is_empty():
		var l := UiTheme.label(note, UiTheme.CAPTION)
		var pad := MarginContainer.new()
		pad.add_theme_constant_override("margin_left", int(GUTTER))
		pad.add_theme_constant_override("margin_bottom", 6)
		pad.add_child(l)
		add_child(pad)
	return button


func first() -> Button:
	for entry in _entries:
		if not entry.disabled:
			return entry
	return null


func _process(delta: float) -> void:
	for entry in _entries:
		if entry.has_focus():
			var goal := entry.position.y + entry.size.y * 0.5
			var before := _needle
			_needle = goal if _needle < 0.0 or Settings.get_value(&"accessibility/reduced_motion") \
				else lerpf(_needle, goal, 1.0 - exp(-22.0 * delta))
			if absf(_needle - goal) < 0.2:
				_needle = goal
			if not is_equal_approx(before, _needle):
				queue_redraw()


func _draw() -> void:
	var y := 0.0
	var i := 0
	while y <= size.y:
		var tall := i % 5 == 0
		draw_line(Vector2(0, roundf(y)), Vector2(11.0 if tall else 6.0, roundf(y)), Color(UiTheme.TEXT, 0.42 if tall else 0.2), 1.0)
		y += 8.0
		i += 1
	if _needle >= 0.0:
		draw_line(Vector2(0, _needle), Vector2(17, _needle), UiTheme.NEEDLE, 2.5, true)
		draw_colored_polygon(PackedVector2Array([Vector2(16, _needle - 5), Vector2(16, _needle + 5), Vector2(25, _needle)]), UiTheme.NEEDLE)
