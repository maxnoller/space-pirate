class_name MenuPage
extends Control
## A full-screen page of a MenuStack: title on top, content, a line of hints and actions below.

## Asks the stack to go back.
signal closed

## Lines longer than this are tiring to follow from a name to its value.
const MAX_WIDTH := 1480.0

var content: MarginContainer
var footer: HBoxContainer
var _header: HBoxContainer
var _reader: ScrollContainer


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## The control that gets the focus when the page opens.
func first_focus() -> Control:
	return find_next_valid_focus()


## Return false to keep the page open, for example to ask first.
func can_close() -> bool:
	return true


## Called once when the page leaves the stack.
func on_closed() -> void:
	pass


func build_frame(title: String) -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fit := func() -> void:
		for side in ["left", "right"]:
			margin.add_theme_constant_override("margin_" + side, int(maxf(48.0, (size.x - MAX_WIDTH) * 0.5)))
	resized.connect(fit)
	fit.call()
	margin.add_theme_constant_override("margin_top", 36)
	margin.add_theme_constant_override("margin_bottom", 28)
	add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 18)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(column)
	_header = HBoxContainer.new()
	_header.add_theme_constant_override("separation", 24)
	column.add_child(_header)
	var label := UiTheme.label(title, UiTheme.TITLE)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header.add_child(label)
	content = MarginContainer.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(content)
	column.add_child(HSeparator.new())
	footer = HBoxContainer.new()
	footer.add_theme_constant_override("separation", 14)
	column.add_child(footer)
	var back := UiTheme.button("Back", closed.emit)
	back.set_meta(&"sound", &"back")
	back.custom_minimum_size.x = 130
	footer.add_child(back)


## A scrolling area for text without controls in it. Up and down scroll it, since nothing in it takes the focus.
func add_reader() -> ScrollContainer:
	_reader = ScrollContainer.new()
	_reader.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(_reader)
	return _reader


func _process(delta: float) -> void:
	if _reader != null and is_visible_in_tree():
		var step := Input.get_axis(&"ui_up", &"ui_down") * 700.0 * delta
		if step != 0.0:
			_reader.scroll_vertical += int(signf(step) * ceilf(absf(step)))


func add_footer_space() -> void:
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(space)
