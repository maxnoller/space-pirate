class_name ChainView
extends Control
## Production chain of a station type: what goes in per hour, what comes out, and, for a real
## station, how full each store is.

const ROW := 44.0
const BOX_W := 0.33

var type: StringName = &""
var station: StationState


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(300, ROW)


func show_type(id: StringName, real: StationState = null) -> void:
	type = id
	station = real
	var def: Dictionary = GameData.STATION_TYPES[id]
	custom_minimum_size.y = ROW * maxi(maxi(def.consumes.size(), def.produces.size()), 1) + 4.0
	queue_redraw()


func _draw() -> void:
	if type == &"":
		return
	var def: Dictionary = GameData.STATION_TYPES[type]
	var font := get_theme_default_font()
	var w := size.x * BOX_W
	var mid := size.y * 0.5
	var hub := Rect2(size.x * 0.5 - w * 0.4, mid - 19.0, w * 0.8, 38.0)
	_side(font, def.consumes, 0.0, w, hub, true)
	_side(font, def.produces, size.x - w, w, hub, false)
	draw_style_box(UiTheme.box(ScreenTheme.HEAD, UiTheme.LINE_STRONG), hub)
	draw_string(font, Vector2(hub.position.x, mid + 5.0), def.name, HORIZONTAL_ALIGNMENT_CENTER, hub.size.x, ScreenTheme.FONT, UiTheme.TEXT)
	if def.produces.is_empty():
		draw_string(font, Vector2(size.x - w, mid + 5.0), "Trades wares" if def.get("trader", type == &"trade_hub") else "Builds ships"
			if def.get("yard", type == &"shipyard") else "Uses these up", HORIZONTAL_ALIGNMENT_CENTER, w, ScreenTheme.FONT_SMALL, UiTheme.TEXT_DIM)
	if def.consumes.is_empty():
		draw_string(font, Vector2(0, mid + 5.0), "Needs nothing", HORIZONTAL_ALIGNMENT_CENTER, w, ScreenTheme.FONT_SMALL, UiTheme.TEXT_DIM)


func _side(font: Font, wares: Dictionary, x: float, w: float, hub: Rect2, inputs: bool) -> void:
	var i := 0
	var top := (size.y - ROW * wares.size()) * 0.5
	for ware: StringName in wares:
		var box := Rect2(x, top + i * ROW + 3.0, w, ROW - 6.0)
		var from := Vector2(box.end.x, box.get_center().y) if inputs else Vector2(hub.end.x, hub.get_center().y)
		var to := Vector2(hub.position.x, hub.get_center().y) if inputs else Vector2(box.position.x, box.get_center().y)
		var bend := (from.x + to.x) * 0.5
		draw_polyline(PackedVector2Array([from, Vector2(bend, from.y), Vector2(bend, to.y), to]), UiTheme.LINE_STRONG, 1.0)
		draw_style_box(UiTheme.box(UiTheme.FILL, ScreenTheme.HAIRLINE), box)
		draw_string(font, box.position + Vector2(8, 16), GameData.ware_name(ware), HORIZONTAL_ALIGNMENT_LEFT, w - 16.0, ScreenTheme.FONT_SMALL + 1, UiTheme.TEXT)
		var line := "%s per hour" % UiKit.num(wares[ware])
		if station != null and station.capacity.has(ware):
			var share := float(station.stock.get(ware, 0.0)) / float(station.capacity[ware])
			line = "%s/h   %s in store" % [UiKit.compact(wares[ware]), UiKit.compact(station.units(ware))]
			# An empty input or a full output stops the production: those are the ones to notice.
			var stuck := share < 0.05 if inputs else share > 0.98
			draw_rect(Rect2(box.position.x, box.end.y - 2.0, w * share, 2.0), UiTheme.warn() if stuck else Color(UiTheme.ACCENT, 0.7))
		draw_string(font, box.position + Vector2(8, 31), line, HORIZONTAL_ALIGNMENT_LEFT, w - 12.0, ScreenTheme.FONT_SMALL - 1, UiTheme.TEXT_DIM)
		i += 1
