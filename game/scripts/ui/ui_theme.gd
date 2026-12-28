class_name UiTheme
extends RefCounted
## One look for every menu and screen. Put UiTheme.get_theme() on the root Control of a screen
## and use the colours, type variations and helpers below; do not style controls one by one.
##
## The idea is a ship's instrument: ink dial, bone lettering, hairline scales, one cool light for
## "live" things and one red needle that always means "you are here". No glow, no brackets.
##
## Type variations (`control.theme_type_variation = UiTheme.TITLE`):
##   Label:  TITLE, HEADING, CAPTION, DIM, VALUE (tabular figures, accent)
##   Button: PRIMARY (the one main action), DANGER, FLAT (no frame), NAV (left aligned list entry)
##   PanelContainer: WELL (recessed), CARD (raised), BARE (no frame)
## Colours that carry a meaning (hostile, profit...) must come from good() / warn() / bad() /
## relation_color() / faction_color(), so the colour vision setting reaches them.

const BG := Color(0.020, 0.027, 0.036, 0.95)
const PANEL := Color(0.038, 0.050, 0.063, 0.97)
const LINE := Color(0.78, 0.86, 0.88, 0.17)
const TEXT := Color(0.93, 0.92, 0.88)
const TEXT_DIM := Color(0.62, 0.66, 0.67)
const ACCENT := Color(0.52, 0.88, 0.94)
const GOOD := Color(0.50, 0.88, 0.60)
const WARN := Color(1.0, 0.74, 0.36)
const BAD := Color(1.0, 0.42, 0.35)
## The needle: marks the current entry, page or value. Never used for text or for danger.
const NEEDLE := Color(0.90, 0.25, 0.15)
const LINE_STRONG := Color(0.78, 0.86, 0.88, 0.38)
const FILL := Color(0.80, 0.90, 0.93, 0.055)
const FILL_HOVER := Color(0.80, 0.90, 0.93, 0.125)

const TITLE := &"TitleLabel"
const HEADING := &"HeadingLabel"
const CAPTION := &"CaptionLabel"
const DIM := &"DimLabel"
const VALUE := &"ValueLabel"
const PRIMARY := &"PrimaryButton"
const DANGER := &"DangerButton"
const FLAT := &"FlatButton"
const NAV := &"NavButton"
const WELL := &"WellPanel"
const CARD := &"CardPanel"
const BARE := &"BarePanel"

const FONT_SIZE := 18
const FONT_SMALL := 15
const FONT_HEADING := 23
const FONT_TITLE := 40

## [good, warn, bad] per colour vision setting. The alternatives separate by lightness and along
## the axis that stays visible: blue/orange for red-green, teal/red for blue-yellow blindness.
const SIGNAL_COLORS := {
	&"off": [GOOD, WARN, BAD],
	&"deuteranopia": [Color(0.42, 0.72, 1.0), Color(0.98, 0.92, 0.55), Color(1.0, 0.52, 0.10)],
	&"protanopia": [Color(0.40, 0.74, 1.0), Color(0.97, 0.94, 0.62), Color(1.0, 0.62, 0.05)],
	&"tritanopia": [Color(0.25, 0.86, 0.80), Color(0.96, 0.92, 0.95), Color(1.0, 0.30, 0.42)],
}
const FACTION_COLORS := {
	&"deuteranopia": {&"player": Color(0.62, 0.92, 1.0), &"meridian": Color(0.96, 0.88, 0.45),
		&"free_haulers": Color(0.36, 0.58, 1.0), &"red_wake": Color(1.0, 0.48, 0.08)},
	&"protanopia": {&"player": Color(0.62, 0.92, 1.0), &"meridian": Color(0.97, 0.92, 0.55),
		&"free_haulers": Color(0.36, 0.58, 1.0), &"red_wake": Color(1.0, 0.60, 0.05)},
	&"tritanopia": {&"player": Color(0.55, 0.95, 0.95), &"meridian": Color(0.95, 0.90, 0.92),
		&"free_haulers": Color(0.18, 0.72, 0.62), &"red_wake": Color(1.0, 0.24, 0.36)},
}

## Set by Settings (accessibility/color_vision).
static var color_vision: StringName = &"off"

static var _theme: Theme
static var _fonts: Dictionary[StringName, Font] = {}


static func get_theme() -> Theme:
	if _theme == null:
		_theme = _build()
	return _theme


## Drops the shared resources. Statics outlive the engine's servers, which would report them as leaks.
static func release() -> void:
	_theme = null
	_fonts.clear()


static func box(fill: Color, border: Color = Color.TRANSPARENT, radius := 3, margin := 12.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(1 if border.a > 0.0 else 0)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(margin)
	return s


static func credits(amount: int) -> String:
	var digits := str(absi(amount))
	var out := ""
	for i in digits.length():
		if i > 0 and (digits.length() - i) % 3 == 0:
			out += ","
		out += digits[i]
	return ("-" if amount < 0 else "") + out + " Cr"


# --- Colours with a meaning ---------------------------------------------------------------

static func good() -> Color:
	return SIGNAL_COLORS[color_vision][0]


static func warn() -> Color:
	return SIGNAL_COLORS[color_vision][1]


static func bad() -> Color:
	return SIGNAL_COLORS[color_vision][2]


## relation: &"own" | &"friend" | &"neutral" | &"hostile"
static func relation_color(relation: StringName) -> Color:
	match relation:
		&"own":
			return ACCENT
		&"friend":
			return good()
		&"hostile":
			return bad()
	return TEXT


static func faction_color(faction: StringName) -> Color:
	var set_: Dictionary = FACTION_COLORS.get(color_vision, {})
	if set_.has(faction):
		return set_[faction]
	return GameData.FACTIONS[faction].color if GameData.FACTIONS.has(faction) else TEXT_DIM


# --- Type -----------------------------------------------------------------------------------

## The engine's own font, cut into the few weights the interface needs. `kind` is one of
## &"body", &"title" (thin, for large sizes), &"strong", &"caption" (tracked small text).
static func font(kind: StringName = &"body") -> Font:
	if _fonts.has(kind):
		return _fonts[kind]
	var f := FontVariation.new()
	f.base_font = ThemeDB.fallback_font
	f.opentype_features = {"tnum": 1}  # figures do not dance while values change
	match kind:
		&"title":
			f.variation_embolden = -0.55
			f.spacing_glyph = 1
		&"strong":
			f.variation_embolden = 0.15
		&"caption":
			f.variation_embolden = -0.1
			f.spacing_glyph = 1
		_:
			f.variation_embolden = -0.2
	_fonts[kind] = f
	return f


# --- Building blocks ------------------------------------------------------------------------

static func label(text: String, variation: StringName = &"", color := Color.TRANSPARENT) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = variation
	if color.a > 0.0:
		l.add_theme_color_override("font_color", color)
	return l


static func button(text: String, action: Callable, variation: StringName = &"") -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = variation
	if action.is_valid():
		b.pressed.connect(action)
	return b


## Vector icon that stays sharp at every UI scale. `body` is SVG content on a size x size canvas;
## every stroke and fill should be white, tint it with theme colours or modulate.
static func icon(size: int, body: String) -> Texture2D:
	return DPITexture.create_from_string(
		"<svg xmlns='http://www.w3.org/2000/svg' width='%d' height='%d' viewBox='0 0 %d %d'>%s</svg>"
		% [size, size, size, size, body])


# --- Theme ------------------------------------------------------------------------------------

static func _build() -> Theme:
	var t := Theme.new()
	t.default_font = font()
	t.default_font_size = FONT_SIZE
	_labels(t)
	_panels(t)
	_buttons(t)
	_toggles(t)
	_fields(t)
	_sliders(t)
	_scrollbars(t)
	_lists(t)
	_tabs(t)
	_popups(t)
	for type in ["HBoxContainer", "VBoxContainer", "BoxContainer"]:
		t.set_constant("separation", type, 10)
	t.set_constant("h_separation", "GridContainer", 18)
	t.set_constant("v_separation", "GridContainer", 8)
	for axis in ["HSeparator", "VSeparator"]:
		var line := StyleBoxLine.new()
		line.color = LINE
		line.vertical = axis == "VSeparator"
		t.set_stylebox("separator", axis, line)
		t.set_constant("separation", axis, 12)
	return t


static func _variation(t: Theme, name: StringName, base: StringName) -> void:
	t.set_type_variation(name, base)


static func _labels(t: Theme) -> void:
	t.set_color("font_color", "Label", TEXT)
	_variation(t, TITLE, &"Label")
	t.set_font("font", TITLE, font(&"title"))
	t.set_font_size("font_size", TITLE, FONT_TITLE)
	_variation(t, HEADING, &"Label")
	t.set_font_size("font_size", HEADING, FONT_HEADING)
	_variation(t, CAPTION, &"Label")
	t.set_font("font", CAPTION, font(&"caption"))
	t.set_font_size("font_size", CAPTION, FONT_SMALL)
	t.set_color("font_color", CAPTION, TEXT_DIM)
	_variation(t, DIM, &"Label")
	t.set_color("font_color", DIM, TEXT_DIM)
	_variation(t, VALUE, &"Label")
	t.set_color("font_color", VALUE, ACCENT)
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_font("bold_font", "RichTextLabel", font(&"strong"))
	t.set_stylebox("focus", "RichTextLabel", StyleBoxEmpty.new())


static func _panels(t: Theme) -> void:
	t.set_stylebox("panel", "PanelContainer", box(PANEL, LINE, 3, 18.0))
	t.set_stylebox("panel", "Panel", box(PANEL, LINE, 3, 18.0))
	_variation(t, WELL, &"PanelContainer")
	t.set_stylebox("panel", WELL, box(Color(0.0, 0.004, 0.008, 0.45), LINE, 3, 14.0))
	_variation(t, CARD, &"PanelContainer")
	t.set_stylebox("panel", CARD, box(FILL, LINE, 3, 16.0))
	_variation(t, BARE, &"PanelContainer")
	t.set_stylebox("panel", BARE, StyleBoxEmpty.new())


static func focus_box(radius := 3) -> StyleBoxFlat:
	var s := box(Color.TRANSPARENT, ACCENT, radius, 0.0)
	s.draw_center = false
	s.set_border_width_all(2)
	s.set_expand_margin_all(2.0)
	return s


static func _button_box(fill: Color, border: Color, h := 18.0, v := 8.0) -> StyleBoxFlat:
	var s := box(fill, border)
	s.content_margin_left = h
	s.content_margin_right = h
	s.content_margin_top = v
	s.content_margin_bottom = v
	return s


static func _button_states(t: Theme, type: StringName, normal: StyleBox, hover: StyleBox, pressed: StyleBox,
		disabled: StyleBox, focus: StyleBox) -> void:
	t.set_stylebox("normal", type, normal)
	t.set_stylebox("hover", type, hover)
	t.set_stylebox("pressed", type, pressed)
	t.set_stylebox("hover_pressed", type, pressed)
	t.set_stylebox("disabled", type, disabled)
	t.set_stylebox("focus", type, focus)


static func _button_colors(t: Theme, type: StringName, normal: Color, hover: Color, pressed: Color) -> void:
	for state in [["font_color", normal], ["font_focus_color", hover], ["font_hover_color", hover],
			["font_pressed_color", pressed], ["font_hover_pressed_color", pressed],
			["font_disabled_color", Color(TEXT_DIM, 0.45)],
			["icon_normal_color", normal], ["icon_focus_color", hover], ["icon_hover_color", hover],
			["icon_pressed_color", pressed], ["icon_hover_pressed_color", pressed],
			["icon_disabled_color", Color(TEXT_DIM, 0.45)]]:
		t.set_color(state[0], type, state[1])


static func _buttons(t: Theme) -> void:
	var off := _button_box(Color(FILL, 0.02), Color(LINE, 0.08))
	for type: StringName in [&"Button", &"OptionButton", &"MenuButton"]:
		_button_states(t, type, _button_box(FILL, LINE), _button_box(FILL_HOVER, LINE_STRONG),
			_button_box(Color(ACCENT, 0.20), Color(ACCENT, 0.7)), off, focus_box())
		_button_colors(t, type, TEXT, Color.WHITE, Color.WHITE)
		t.set_constant("h_separation", type, 10)
	t.set_icon("arrow", "OptionButton", icon(14, "<path d='M3 5l4 4 4-4' fill='none' stroke='#fff' stroke-width='1.6'/>"))
	t.set_constant("arrow_margin", "OptionButton", 12)
	t.set_constant("modulate_arrow", "OptionButton", 1)

	_variation(t, PRIMARY, &"Button")
	_button_states(t, PRIMARY, _button_box(TEXT, Color.TRANSPARENT), _button_box(Color.WHITE, Color.TRANSPARENT),
		_button_box(ACCENT, Color.TRANSPARENT), off, focus_box())
	var ink := Color(0.03, 0.045, 0.055)
	_button_colors(t, PRIMARY, ink, ink, ink)
	t.set_font("font", PRIMARY, font(&"strong"))

	_variation(t, DANGER, &"Button")
	_button_states(t, DANGER, _button_box(Color(BAD, 0.07), Color(BAD, 0.40)), _button_box(Color(BAD, 0.22), Color(BAD, 0.8)),
		_button_box(Color(BAD, 0.4), BAD), off, focus_box())
	_button_colors(t, DANGER, Color(1.0, 0.72, 0.66), Color.WHITE, Color.WHITE)

	_variation(t, FLAT, &"Button")
	_button_states(t, FLAT, _button_box(Color.TRANSPARENT, Color.TRANSPARENT, 10.0), _button_box(FILL_HOVER, Color.TRANSPARENT, 10.0),
		_button_box(Color(ACCENT, 0.2), Color.TRANSPARENT, 10.0), _button_box(Color.TRANSPARENT, Color.TRANSPARENT, 10.0), focus_box())
	_button_colors(t, FLAT, TEXT_DIM, TEXT, Color.WHITE)

	# Entries of a vertical list; the pressed one carries the needle on its left edge.
	_variation(t, NAV, &"Button")
	var nav_on := _button_box(Color(FILL_HOVER, 0.10), NEEDLE, 18.0, 9.0)
	nav_on.set_border_width_all(0)
	nav_on.border_width_left = 3
	nav_on.set_corner_radius_all(0)
	var nav_hover := _button_box(Color(FILL_HOVER, 0.07), Color.TRANSPARENT, 18.0, 9.0)
	_button_states(t, NAV, _button_box(Color.TRANSPARENT, Color.TRANSPARENT, 18.0, 9.0), nav_hover, nav_on,
		_button_box(Color.TRANSPARENT, Color.TRANSPARENT, 18.0, 9.0), focus_box())
	_button_colors(t, NAV, TEXT_DIM, TEXT, TEXT)

	_button_states(t, &"LinkButton", StyleBoxEmpty.new(), StyleBoxEmpty.new(), StyleBoxEmpty.new(), StyleBoxEmpty.new(), focus_box())
	_button_colors(t, &"LinkButton", ACCENT, Color.WHITE, Color.WHITE)


static func _toggles(t: Theme) -> void:
	# Switch: a slot with a needle that leans to the lit side.
	var slot := "<rect x='.75' y='4.75' width='42.5' height='18.5' rx='3' fill='%s' stroke='%s' stroke-width='1.5'/>"
	var on := "<rect x='25' y='8' width='15' height='12' rx='1.5' fill='#85e0f0'/>"
	var off := "<rect x='4' y='8' width='15' height='12' rx='1.5' fill='#8b9698'/>"
	var on_icon := _wide_icon(44, 28, slot % ["#16343b", "#85e0f0"] + on)
	var off_icon := _wide_icon(44, 28, slot % ["#0b0f13", "#4a5357"] + off)
	t.set_icon("checked", "CheckButton", on_icon)
	t.set_icon("unchecked", "CheckButton", off_icon)
	t.set_icon("checked_disabled", "CheckButton", _wide_icon(44, 28, "<g opacity='.35'>" + slot % ["#16343b", "#85e0f0"] + on + "</g>"))
	t.set_icon("unchecked_disabled", "CheckButton", _wide_icon(44, 28, "<g opacity='.35'>" + slot % ["#0b0f13", "#4a5357"] + off + "</g>"))
	var frame := "<rect x='1.75' y='1.75' width='16.5' height='16.5' rx='2' fill='%s' stroke='%s' stroke-width='1.5'/>"
	var tick := "<path d='M5.5 10.2l3.2 3.2 6-6.6' fill='none' stroke='#fff' stroke-width='2'/>"
	t.set_icon("checked", "CheckBox", icon(20, frame % ["#16343b", "#85e0f0"] + tick))
	t.set_icon("unchecked", "CheckBox", icon(20, frame % ["#0b0f13", "#6d777a"]))
	t.set_icon("checked_disabled", "CheckBox", icon(20, "<g opacity='.35'>" + frame % ["#16343b", "#85e0f0"] + tick + "</g>"))
	t.set_icon("unchecked_disabled", "CheckBox", icon(20, "<g opacity='.35'>" + frame % ["#0b0f13", "#6d777a"] + "</g>"))
	var ring := "<circle cx='10' cy='10' r='7.5' fill='#0b0f13' stroke='%s' stroke-width='1.5'/>"
	t.set_icon("radio_checked", "CheckBox", icon(20, ring % "#85e0f0" + "<circle cx='10' cy='10' r='3.6' fill='#85e0f0'/>"))
	t.set_icon("radio_unchecked", "CheckBox", icon(20, ring % "#6d777a"))
	var plain := _button_box(Color.TRANSPARENT, Color.TRANSPARENT, 6.0, 5.0)
	var hover := _button_box(FILL, Color.TRANSPARENT, 6.0, 5.0)
	for type: StringName in [&"CheckButton", &"CheckBox"]:
		_button_states(t, type, plain, hover, plain, plain, focus_box())
		t.set_stylebox("hover_pressed", type, hover)
		_button_colors(t, type, TEXT, Color.WHITE, TEXT)
		t.set_constant("h_separation", type, 10)


static func _wide_icon(w: int, h: int, body: String) -> Texture2D:
	return DPITexture.create_from_string(
		"<svg xmlns='http://www.w3.org/2000/svg' width='%d' height='%d' viewBox='0 0 %d %d'>%s</svg>" % [w, h, w, h, body])


static func _fields(t: Theme) -> void:
	for type in ["LineEdit", "TextEdit", "CodeEdit"]:
		t.set_stylebox("normal", type, _button_box(Color(0.0, 0.004, 0.008, 0.55), LINE, 12.0))
		t.set_stylebox("read_only", type, _button_box(Color(0.0, 0.004, 0.008, 0.25), Color(LINE, 0.08), 12.0))
		t.set_stylebox("focus", type, focus_box())
		t.set_color("font_color", type, TEXT)
		t.set_color("font_placeholder_color", type, Color(TEXT_DIM, 0.6))
		t.set_color("font_uneditable_color", type, TEXT_DIM)
		t.set_color("caret_color", type, NEEDLE)
		t.set_color("selection_color", type, Color(ACCENT, 0.3))
	t.set_constant("caret_width", "LineEdit", 2)
	t.set_icon("clear", "LineEdit", icon(16, "<path d='M4 4l8 8M12 4l-8 8' stroke='#fff' stroke-width='1.5'/>"))
	t.set_stylebox("background", "ProgressBar", box(Color(0.0, 0.004, 0.008, 0.55), LINE, 2, 3.0))
	t.set_stylebox("fill", "ProgressBar", box(Color(ACCENT, 0.75), Color.TRANSPARENT, 1, 3.0))
	t.set_color("font_color", "ProgressBar", TEXT)
	t.set_font_size("font_size", "ProgressBar", FONT_SMALL)


static func _sliders(t: Theme) -> void:
	for axis in ["HSlider", "VSlider"]:
		var horizontal: bool = axis == "HSlider"
		var track := box(Color(TEXT, 0.20), Color.TRANSPARENT, 0, 0.0)
		var area := box(Color(ACCENT, 0.85), Color.TRANSPARENT, 0, 0.0)
		for s: StyleBoxFlat in [track, area]:
			if horizontal:
				s.content_margin_top = 1.5
				s.content_margin_bottom = 1.5
			else:
				s.content_margin_left = 1.5
				s.content_margin_right = 1.5
		t.set_stylebox("slider", axis, track)
		t.set_stylebox("grabber_area", axis, area)
		t.set_stylebox("grabber_area_highlight", axis, area)
		var shape := "<rect x='%d' y='%d' width='%d' height='%d' rx='1.5' fill='%s'/>"
		var dims := [6, 1, 5, 22] if horizontal else [1, 6, 22, 5]
		var size := Vector2i(17, 24) if horizontal else Vector2i(24, 17)
		t.set_icon("grabber", axis, _wide_icon(size.x, size.y, shape % (dims + ["#ece9df"])))
		t.set_icon("grabber_highlight", axis, _wide_icon(size.x, size.y, shape % (dims + ["#ffffff"])))
		t.set_icon("grabber_disabled", axis, _wide_icon(size.x, size.y, shape % (dims + ["#4a5357"])))
		t.set_icon("tick", axis, _wide_icon(1 if horizontal else 6, 6 if horizontal else 1, "<rect width='6' height='6' fill='#6d777a'/>"))
		t.set_stylebox("focus", axis, focus_box())


static func _scrollbars(t: Theme) -> void:
	for type in ["VScrollBar", "HScrollBar"]:
		var rail := box(Color(TEXT, 0.05), Color.TRANSPARENT, 2, 3.0)
		t.set_stylebox("scroll", type, rail)
		t.set_stylebox("scroll_focus", type, rail)
		t.set_stylebox("grabber", type, box(Color(TEXT, 0.28), Color.TRANSPARENT, 2, 3.0))
		t.set_stylebox("grabber_highlight", type, box(Color(TEXT, 0.5), Color.TRANSPARENT, 2, 3.0))
		t.set_stylebox("grabber_pressed", type, box(ACCENT, Color.TRANSPARENT, 2, 3.0))
		for part in ["increment", "increment_highlight", "increment_pressed", "decrement", "decrement_highlight", "decrement_pressed"]:
			t.set_icon(part, type, ImageTexture.new())
	t.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	t.set_stylebox("focus", "ScrollContainer", StyleBoxEmpty.new())


static func _lists(t: Theme) -> void:
	var selected := box(Color(ACCENT, 0.16), Color.TRANSPARENT, 0, 8.0)
	selected.border_color = NEEDLE
	selected.border_width_left = 3
	var hover := box(FILL_HOVER, Color.TRANSPARENT, 0, 8.0)
	for type in ["ItemList", "Tree"]:
		t.set_stylebox("panel", type, box(Color(0.0, 0.004, 0.008, 0.45), LINE, 3, 6.0))
		t.set_stylebox("focus", type, focus_box())
		t.set_stylebox("selected", type, selected)
		t.set_stylebox("selected_focus", type, selected)
		t.set_stylebox("hovered", type, hover)
		t.set_stylebox("hovered_selected", type, selected)
		t.set_stylebox("hovered_selected_focus", type, selected)
		t.set_stylebox("cursor", type, StyleBoxEmpty.new())
		t.set_stylebox("cursor_unfocused", type, StyleBoxEmpty.new())
		t.set_color("font_color", type, TEXT)
		t.set_color("font_hovered_color", type, Color.WHITE)
		t.set_color("font_selected_color", type, Color.WHITE)
		t.set_color("font_hovered_selected_color", type, Color.WHITE)
		t.set_color("guide_color", type, Color(LINE, 0.09))
		t.set_constant("v_separation", type, 8)
	t.set_constant("draw_guides", "Tree", 1)
	t.set_constant("draw_relationship_lines", "Tree", 0)
	t.set_constant("inner_item_margin_left", "Tree", 8)
	t.set_constant("inner_item_margin_right", "Tree", 8)
	var head := _button_box(Color(TEXT, 0.04), Color.TRANSPARENT, 10.0, 7.0)
	head.border_color = LINE_STRONG
	head.border_width_bottom = 1
	head.set_corner_radius_all(0)
	t.set_stylebox("title_button_normal", "Tree", head)
	t.set_stylebox("title_button_hover", "Tree", head)
	t.set_stylebox("title_button_pressed", "Tree", head)
	t.set_color("title_button_color", "Tree", TEXT_DIM)
	t.set_font("title_button_font", "Tree", font(&"caption"))
	t.set_font_size("title_button_font_size", "Tree", FONT_SMALL)
	t.set_icon("arrow", "Tree", icon(14, "<path d='M3 5l4 4 4-4' fill='none' stroke='#fff' stroke-width='1.6'/>"))
	t.set_icon("arrow_collapsed", "Tree", icon(14, "<path d='M5 3l4 4-4 4' fill='none' stroke='#fff' stroke-width='1.6'/>"))


static func _tabs(t: Theme) -> void:
	var plain := _button_box(Color.TRANSPARENT, Color.TRANSPARENT, 18.0, 9.0)
	var hover := _button_box(FILL, Color.TRANSPARENT, 18.0, 9.0)
	var on := _button_box(FILL_HOVER, Color.TRANSPARENT, 18.0, 9.0)
	on.set_corner_radius_all(0)
	on.border_color = NEEDLE
	on.border_width_top = 3
	for type in ["TabBar", "TabContainer"]:
		t.set_stylebox("tab_unselected", type, plain)
		t.set_stylebox("tab_hovered", type, hover)
		t.set_stylebox("tab_selected", type, on)
		t.set_stylebox("tab_disabled", type, plain)
		t.set_stylebox("tab_focus", type, focus_box())
		t.set_color("font_unselected_color", type, TEXT_DIM)
		t.set_color("font_hovered_color", type, TEXT)
		t.set_color("font_selected_color", type, TEXT)
		t.set_color("font_disabled_color", type, Color(TEXT_DIM, 0.4))
	t.set_stylebox("panel", "TabContainer", box(PANEL, LINE, 0, 16.0))
	t.set_stylebox("tabbar_background", "TabContainer", StyleBoxEmpty.new())


static func _popups(t: Theme) -> void:
	var sheet := box(Color(PANEL, 0.99), LINE_STRONG, 3, 6.0)
	sheet.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	sheet.shadow_size = 14
	t.set_stylebox("panel", "PopupMenu", sheet)
	t.set_stylebox("hover", "PopupMenu", box(Color(ACCENT, 0.18), Color.TRANSPARENT, 2, 6.0))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_color("font_disabled_color", "PopupMenu", Color(TEXT_DIM, 0.45))
	t.set_constant("v_separation", "PopupMenu", 10)
	t.set_constant("item_start_padding", "PopupMenu", 10)
	t.set_constant("item_end_padding", "PopupMenu", 14)
	var dot := "<circle cx='8' cy='8' r='3' fill='#e64026'/>"
	t.set_icon("radio_checked", "PopupMenu", icon(16, dot))
	t.set_icon("radio_unchecked", "PopupMenu", icon(16, ""))
	t.set_icon("checked", "PopupMenu", icon(16, "<path d='M3 8.2l3.2 3.2 6.6-7' fill='none' stroke='#fff' stroke-width='1.8'/>"))
	t.set_icon("unchecked", "PopupMenu", icon(16, ""))
	t.set_stylebox("panel", "PopupPanel", sheet)
	t.set_stylebox("panel", "TooltipPanel", box(Color(0.075, 0.092, 0.108, 0.99), LINE_STRONG, 2, 9.0))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", FONT_SMALL + 1)
	var dialog := box(Color(PANEL, 0.99), LINE_STRONG, 3, 20.0)
	t.set_stylebox("panel", "AcceptDialog", dialog)
	t.set_constant("buttons_separation", "AcceptDialog", 12)
	var frame := box(Color(PANEL, 0.99), LINE_STRONG, 3, 10.0)
	frame.expand_margin_top = 34.0
	t.set_stylebox("embedded_border", "Window", frame)
	t.set_stylebox("embedded_unfocused_border", "Window", frame)
	t.set_color("title_color", "Window", TEXT)
	t.set_font_size("title_font_size", "Window", FONT_SIZE)
	t.set_icon("close", "Window", icon(16, "<path d='M4 4l8 8M12 4l-8 8' stroke='#fff' stroke-width='1.5'/>"))
	t.set_icon("close_pressed", "Window", icon(16, "<path d='M4 4l8 8M12 4l-8 8' stroke='#85e0f0' stroke-width='1.8'/>"))
