class_name ScreenTheme
extends RefCounted
## The dense variant of UiTheme for the in-game screens: same shapes and colours, but smaller type
## and tighter margins, because these screens show tables and not menus.

const FONT := 15
const FONT_SMALL := 13
const FONT_HEAD := 19
## Opaque surfaces for things drawn over other content (table head, chart hover, map labels).
const HEAD := Color(0.062, 0.078, 0.094)
const HAIRLINE := Color(0.78, 0.86, 0.88, 0.09)
const ROW_ON := Color(0.52, 0.88, 0.94, 0.15)
const ROW_HOVER := Color(0.80, 0.90, 0.93, 0.07)
## Screens cover the flight view almost completely: text over moving stars is hard to read.
const BACKDROP := Color(0.016, 0.022, 0.030, 0.98)

const TAB := &"ScreenTab"
const SECTION := &"SectionLabel"
const SMALL := &"SmallLabel"
const FIGURE := &"FigureLabel"
const SURFACE := &"ScreenPanel"

## Same meaning everywhere: how tight a control may get. Horizontal, vertical margin.
const MARGINS := {&"Button": Vector2(12, 4), &"OptionButton": Vector2(10, 4), &"LineEdit": Vector2(9, 4),
	&"CheckBox": Vector2(4, 3), &"CheckButton": Vector2(4, 3)}

static var _theme: Theme
static var _source: Theme


static func get_theme() -> Theme:
	var source := UiTheme.get_theme()
	if _theme == null or _source != source:
		_source = source
		_theme = _build(source)
	return _theme


static func _build(source: Theme) -> Theme:
	var t := Theme.new()
	t.merge_with(source)
	t.default_font = source.default_font
	t.default_font_size = FONT
	for type in t.get_font_size_type_list():
		for item in t.get_font_size_list(type):
			t.set_font_size(item, type, clampi(t.get_font_size(item, type) - 3, FONT_SMALL, FONT_HEAD))
	var buttons := {UiTheme.PRIMARY: &"Button", UiTheme.DANGER: &"Button", UiTheme.FLAT: &"Button"}
	for type: StringName in MARGINS.keys() + buttons.keys():
		for item in t.get_stylebox_list(type):
			if item != "focus":
				t.set_stylebox(item, type, _tight(t.get_stylebox(item, type), MARGINS[buttons.get(type, type)]))
	t.set_constant("v_separation", "PopupMenu", 7)

	# A page of the current screen: the needle under it says "you are here".
	t.set_type_variation(TAB, &"Button")
	t.set_stylebox("normal", TAB, _tab(Color.TRANSPARENT, Color.TRANSPARENT))
	t.set_stylebox("disabled", TAB, _tab(Color.TRANSPARENT, Color.TRANSPARENT))
	t.set_stylebox("hover", TAB, _tab(UiTheme.FILL, Color.TRANSPARENT))
	t.set_stylebox("pressed", TAB, _tab(UiTheme.FILL, UiTheme.NEEDLE))
	t.set_stylebox("hover_pressed", TAB, _tab(UiTheme.FILL_HOVER, UiTheme.NEEDLE))
	for pair: Array in [["font_color", UiTheme.TEXT_DIM], ["font_focus_color", UiTheme.TEXT], ["font_hover_color", UiTheme.TEXT],
			["font_pressed_color", UiTheme.TEXT], ["font_hover_pressed_color", Color.WHITE],
			["font_disabled_color", Color(UiTheme.TEXT_DIM, 0.4)]]:
		t.set_color(pair[0], TAB, pair[1])
	t.set_type_variation(SECTION, &"Label")
	t.set_font("font", SECTION, UiTheme.font(&"caption"))
	t.set_font_size("font_size", SECTION, FONT_SMALL)
	t.set_color("font_color", SECTION, UiTheme.TEXT_DIM)
	t.set_type_variation(SMALL, &"Label")
	t.set_font_size("font_size", SMALL, FONT_SMALL)
	t.set_color("font_color", SMALL, UiTheme.TEXT_DIM)
	t.set_type_variation(FIGURE, &"Label")
	t.set_font_size("font_size", FIGURE, 24)
	t.set_type_variation(SURFACE, &"PanelContainer")
	t.set_stylebox("panel", SURFACE, UiTheme.box(UiTheme.PANEL, ScreenTheme.HAIRLINE, 3, 14.0))
	return t


static func _tight(box: StyleBox, margin: Vector2) -> StyleBox:
	var s: StyleBox = box.duplicate()
	s.content_margin_left = minf(s.content_margin_left, margin.x)
	s.content_margin_right = minf(s.content_margin_right, margin.x)
	s.content_margin_top = minf(s.content_margin_top, margin.y)
	s.content_margin_bottom = minf(s.content_margin_bottom, margin.y)
	return s


static func _tab(fill: Color, needle: Color) -> StyleBoxFlat:
	var s := UiTheme.box(fill, Color.TRANSPARENT, 0, 12.0)
	s.content_margin_top = 8.0
	s.content_margin_bottom = 8.0
	s.border_color = needle
	s.border_width_bottom = 2
	return s
