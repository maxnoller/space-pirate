class_name UiTheme
extends RefCounted
## One look for every menu and screen. Use UiTheme.get_theme() on the root Control of a screen
## and the colours below; do not style controls one by one.

const BG := Color(0.02, 0.035, 0.055, 0.94)
const PANEL := Color(0.045, 0.075, 0.105, 0.96)
const LINE := Color(0.35, 0.75, 0.85, 0.28)
const TEXT := Color(0.86, 0.93, 0.96)
const TEXT_DIM := Color(0.55, 0.66, 0.72)
const ACCENT := Color(0.4, 0.92, 1.0)
const GOOD := Color(0.45, 0.95, 0.6)
const WARN := Color(1.0, 0.72, 0.3)
const BAD := Color(1.0, 0.36, 0.3)

static var _theme: Theme


static func get_theme() -> Theme:
	if _theme == null:
		_theme = Theme.new()
		_theme.default_font_size = 18
		_theme.set_color("font_color", "Label", TEXT)
		_theme.set_stylebox("panel", "PanelContainer", box(PANEL, LINE))
	return _theme


static func box(fill: Color, border: Color = Color.TRANSPARENT, radius := 4, margin := 12.0) -> StyleBoxFlat:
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
