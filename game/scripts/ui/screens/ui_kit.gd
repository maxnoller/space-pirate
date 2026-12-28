class_name UiKit
extends RefCounted
## Small builders for the controls the screens are made of, so every screen spaces, aligns and
## colours things the same way, and the number formats they share.


static func label(text := "", variation: StringName = &"", color := Color.TRANSPARENT) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = variation
	if color.a > 0.0:
		l.add_theme_color_override("font_color", color)
	return l


## A label that may break lines. Give it a parent that expands.
static func text(content := "", variation: StringName = UiTheme.DIM) -> Label:
	var l := label(content, variation)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size.x = 60
	return l


static func section(content: String) -> Label:
	return label(content, ScreenTheme.SECTION)


static func button(content: String, on_press: Callable, variation: StringName = &"", tip := "") -> Button:
	var b := Button.new()
	b.text = content
	b.theme_type_variation = variation
	b.tooltip_text = tip
	b.pressed.connect(on_press)
	return b


## A quiet left-aligned line that leads somewhere, for lists of places.
static func link(content: String, on_press: Callable) -> Button:
	var b := button(content, on_press, UiTheme.FLAT)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return b


## Lets the value of a fact() take several lines instead of being cut.
static func wrap(value: Label) -> Label:
	value.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	(value.get_parent().get_child(0) as Label).size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	return value


static func vbox(gap := 8) -> VBoxContainer:
	var b := VBoxContainer.new()
	b.add_theme_constant_override("separation", gap)
	return b


static func hbox(gap := 8) -> HBoxContainer:
	var b := HBoxContainer.new()
	b.add_theme_constant_override("separation", gap)
	return b


static func expand(c: Control, horizontal := true, vertical := true) -> Control:
	if horizontal:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if vertical:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


static func spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## A framed panel; put content into the returned box.
static func panel(parent: Control, min_width := 0.0, gap := 8) -> VBoxContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = ScreenTheme.SURFACE
	p.custom_minimum_size.x = min_width
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(p)
	var b := vbox(gap)
	p.add_child(b)
	return b


## A details panel beside a table: at least `min_width`, and a fair share of a wide window.
static func side(box: VBoxContainer, share := 0.3) -> VBoxContainer:
	var node: Node = box
	while not node is PanelContainer:
		node = node.get_parent()
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.size_flags_stretch_ratio = share
	return box


## Same as panel(), but the content scrolls when it is taller than the panel.
static func scroll_panel(parent: Control, min_width := 0.0, gap := 8) -> VBoxContainer:
	var outer := panel(parent, min_width, 0)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	expand(scroll)
	outer.add_child(scroll)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_right", 8)
	expand(pad)
	scroll.add_child(pad)
	var b := vbox(gap)
	pad.add_child(b)
	return b


static func clear(box: Node) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()


## "Name ........ value" line. Returns the value label.
static func fact(parent: Control, caption: String, value := "", tip := "", color := Color.TRANSPARENT) -> Label:
	var row := hbox(10)
	row.tooltip_text = tip
	row.mouse_filter = Control.MOUSE_FILTER_PASS if not tip.is_empty() else Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)
	row.add_child(label(caption, UiTheme.DIM))
	var v := label(value, &"", color)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(v)
	return v


## Row of mutually exclusive tabs. `on_pick` gets the id. Returns {id: Button}.
static func tabs(parent: Control, items: Array, on_pick: Callable) -> Dictionary:
	var row := hbox(2)
	parent.add_child(row)
	var group := ButtonGroup.new()
	var out := {}
	for item: Array in items:
		var b := Button.new()
		b.text = item[1]
		b.toggle_mode = true
		b.button_group = group
		b.theme_type_variation = ScreenTheme.TAB
		b.pressed.connect(on_pick.bind(item[0]))
		row.add_child(b)
		out[item[0]] = b
	return out


## Marks a tab without telling anybody. (Buttons only untick their neighbours when clicked.)
static func show_tab(buttons: Dictionary, id: Variant) -> void:
	for other: Variant in buttons:
		buttons[other].set_pressed_no_signal(other == id)


static func option(items: Array, on_pick: Callable, tip := "") -> OptionButton:
	var o := OptionButton.new()
	o.tooltip_text = tip
	o.fit_to_longest_item = false
	o.clip_text = true
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set_options(o, items)
	o.item_selected.connect(func(index: int) -> void: on_pick.call(o.get_item_metadata(index)))
	return o


## items: [[id, text], ...]. Keeps the current choice if it still exists.
static func set_options(o: OptionButton, items: Array) -> void:
	var old: Variant = o.get_selected_metadata() if o.selected >= 0 else null
	o.clear()
	for item: Array in items:
		o.add_item(item[1])
		o.set_item_metadata(o.item_count - 1, item[0])
		if typeof(item[0]) == typeof(old) and item[0] == old:
			o.select(o.item_count - 1)


static func select_option(o: OptionButton, id: Variant) -> void:
	for i in o.item_count:
		if typeof(o.get_item_metadata(i)) == typeof(id) and o.get_item_metadata(i) == id:
			o.select(i)
			return


# --- Formats -----------------------------------------------------------------------------

static func num(value: float) -> String:
	return UiTheme.credits(roundi(value)).trim_suffix(" Cr")


static func signed_credits(value: int) -> String:
	return ("+" if value > 0 else "") + UiTheme.credits(value)


## Short form for axes and tight cells: 1.2M, 340k.
static func compact(value: float) -> String:
	var a := absf(value)
	if a >= 1.0e9:
		return "%.1fB" % (value / 1.0e9)
	if a >= 1.0e6:
		return "%.1fM" % (value / 1.0e6)
	if a >= 1.0e4:
		return "%dk" % roundi(value / 1.0e3)
	return num(value)


static func percent(share: float) -> String:
	return "%d%%" % roundi(share * 100.0)


static func duration(seconds: float) -> String:
	var s := maxi(roundi(seconds), 0)
	if s < 60:
		return "%d s" % s
	if s < 3600:
		return "%d min" % ceili(s / 60.0)
	return "%d h %02d min" % [s / 3600, s / 60 % 60]


static func clock(seconds: float) -> String:
	var s := int(seconds)
	return "Day %d  %02d:%02d" % [s / 86400 + 1, s / 3600 % 24, s / 60 % 60]


static func distance(metres: float) -> String:
	return "%d m" % roundi(metres) if metres < 1000.0 else "%.1f km" % (metres / 1000.0)


## Green to red for "how much is left" values such as hull.
static func health_color(share: float) -> Color:
	return UiTheme.TEXT if share > 0.7 else UiTheme.warn() if share > 0.35 else UiTheme.bad()
