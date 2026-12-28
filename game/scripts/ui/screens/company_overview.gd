class_name CompanyOverview
extends VBoxContainer
## Money at a glance: worth, income over time, where it comes from and every booking.

const SPANS: Array[Array] = [[3600.0, "Last hour"], [14400.0, "Last 4 hours"], [86400.0, "Last day"]]
const CATEGORY_NAMES := {&"trade": "Trade", &"ships": "Ships bought and sold", &"pilots": "Pilot wages", &"stations": "Stations",
	&"missions": "Missions", &"bounties": "Bounties", &"repairs": "Repairs", &"fines": "Fines", &"other": "Other"}

var _screen: GameScreen
var _span := 3600.0
var _span_pick: OptionButton
var _tiles := {}
var _chart := TrendChart.new()
var _split := DataTable.new()
var _ledger := DataTable.new()


func _init(screen: GameScreen) -> void:
	_screen = screen
	add_theme_constant_override("separation", 12)
	var tiles := UiKit.hbox(12)
	add_child(tiles)
	for item: Array in [["credits", "Credits", "Money you can spend"], ["value", "Company value", "Credits plus what your ships and stations would bring"],
			["net", "Result", "Income minus costs in the chosen time"], ["ships", "Ships", "How many of them are working"], ["stations", "Stations", ""]]:
		var box := UiKit.panel(tiles, 0, 2)
		box.get_parent().size_flags_vertical = Control.SIZE_FILL
		box.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.get_parent().tooltip_text = item[2]
		box.add_child(UiKit.section(item[1]))
		var figure := UiKit.label("", ScreenTheme.FIGURE)
		figure.clip_text = true
		box.add_child(figure)
		var sub := UiKit.label("", ScreenTheme.SMALL)
		sub.clip_text = true
		box.add_child(sub)
		_tiles[item[0]] = [figure, sub]
	var middle := UiKit.hbox(12)
	UiKit.expand(middle)
	middle.size_flags_stretch_ratio = 0.8
	add_child(middle)
	var chart_box := UiKit.panel(middle, 0, 8)
	UiKit.expand(chart_box.get_parent())
	chart_box.get_parent().size_flags_stretch_ratio = 1.7
	var head := UiKit.hbox(10)
	chart_box.add_child(head)
	head.add_child(UiKit.section("Income minus costs, every 5 minutes"))
	head.add_child(UiKit.spacer())
	_span_pick = UiKit.option(SPANS, func(seconds: float) -> void:
		_span = seconds
		refresh())
	_span_pick.size_flags_horizontal = Control.SIZE_FILL
	_span_pick.custom_minimum_size.x = 130
	head.add_child(_span_pick)
	_chart.mode = TrendChart.Mode.BARS
	_chart.bar_seconds = 300.0
	_chart.empty_text = "No income recorded yet."
	_chart.hover_format = UiKit.signed_credits
	UiKit.expand(_chart)
	chart_box.add_child(_chart)
	var split_box := UiKit.panel(middle, 0, 8)
	UiKit.expand(split_box.get_parent())
	split_box.add_child(UiKit.section("Where it comes from"))
	_split.setup([{title = "Source", width = 120, expand = 1.0}, {title = "Result", width = 110, right = true}], 1, true)
	_split.empty_text = "No bookings in this time."
	split_box.add_child(_split)
	var ledger_box := UiKit.panel(self, 0, 8)
	UiKit.expand(ledger_box.get_parent())
	ledger_box.add_child(UiKit.section("Bookings"))
	_ledger.setup([{title = "When", width = 110, tip = "Game time"}, {title = "What", width = 220, expand = 2.0}, {title = "Kind", width = 120, expand = 0.5},
		{title = "By", width = 140, expand = 0.8}, {title = "Amount", width = 120, right = true}])
	_ledger.empty_text = "Nothing booked yet. Buy or sell something."
	_ledger.row_activated.connect(func(key: Variant) -> void: _open_source(key))
	ledger_box.add_child(_ledger)


func first_focus() -> Control:
	return _ledger


func _tile(id: String, figure: String, sub: String, color := UiTheme.TEXT) -> void:
	_tiles[id][0].text = figure
	_tiles[id][0].add_theme_color_override("font_color", color)
	_tiles[id][1].text = sub


func refresh() -> void:
	var sim := Game.sim
	var ships := sim.ships_of(&"player")
	var busy := ships.filter(func(s: ShipState) -> bool: return s.id != sim.player_ship_id and not s.orders.is_empty()).size()
	var stations := SimAdapter.own_stations(sim)
	var building := stations.filter(SimAdapter.under_construction).size()
	_tile("credits", UiTheme.credits(sim.credits), "")
	var value := SimAdapter.company_value(sim)
	_tile("value", UiTheme.credits(value) if value >= 0 else "Unknown", "" if value >= 0 else SimAdapter.MISSING)
	_tile("ships", str(ships.size()), "%d working, %d without orders" % [busy, ships.size() - busy - 1] if ships.size() > 1 else "Just you so far")
	_tile("stations", str(stations.size()), "%d under construction" % building if building > 0 else "")
	var totals := SimAdapter.totals(sim, _span)
	var split: Array[Dictionary] = []
	if totals.is_empty():
		_tile("net", "Unknown", SimAdapter.MISSING)
	else:
		_tile("net", UiKit.signed_credits(totals.net), "+%s  and  -%s" % [UiKit.compact(totals.income), UiKit.compact(absf(totals.expense))],
			UiTheme.good() if totals.net > 0 else UiTheme.bad() if totals.net < 0 else UiTheme.TEXT)
		for category: StringName in totals.by_category:
			var net := int(totals.by_category[category])
			split.append({key = category, cells = [CATEGORY_NAMES.get(category, String(category).capitalize()), [UiKit.signed_credits(net), net, _color(net)]]})
	_split.set_rows(split)
	_chart.set_points(SimAdapter.income_points(sim, int(_span / 300.0)))
	var rows: Array[Dictionary] = []
	var bookings := SimAdapter.ledger(sim)
	for i in bookings.size():
		var b := bookings[i]
		rows.append({key = "%s:%d:%s" % [b.get("source", -1), i, b.time], cells = [[UiKit.clock(b.time), -b.time, UiTheme.TEXT_DIM], b.reason, CATEGORY_NAMES.get(b.get("category", &""), ""),
			_source_name(sim, b.get("source", -1)), [UiKit.signed_credits(b.delta), b.delta, _color(b.delta)]]})
	_ledger.set_rows(rows)


static func _color(amount: int) -> Color:
	return UiTheme.good() if amount > 0 else UiTheme.TEXT


static func _source_name(sim: GalaxySim, id: int) -> String:
	return sim.ships[id].name if sim.ships.has(id) else sim.stations[id].name if sim.stations.has(id) else ""


func _open_source(key: String) -> void:
	var id := int(key.get_slice(":", 0))
	if Game.sim.ships.has(id):
		_screen.manager.open(&"company", {ship = id})
	elif Game.sim.stations.has(id):
		_screen.manager.open(&"company", {station = id})
