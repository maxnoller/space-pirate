class_name MarketPanel
extends HBoxContainer
## Buying and selling at one station: the ware table on the left, the deal on the right.

var table := DataTable.new()
var slider := HSlider.new()
var amount_box := SpinBox.new()
var deal_button: Button
var buy_tab: Button
var sell_tab: Button

var _screen: StationScreen
var _ware: StringName = &""
var _selling := false
var _ship_id := -1
var _ship_pick: OptionButton
var _hold_bar := HoldBar.new()
var _name: Label
var _facts := LiveFacts.new()
var _hint: Label
var _limit: Label
var _total: Label
var _after: Label
var _max: Button
var _averages := {}
var _partners := {}
var _age := INF
var _setting := false
var _runs := DataTable.new()
var _runs_title: Label
var _trend := TrendChart.new()
var _trend_title: Label


func _init(screen: StationScreen) -> void:
	_screen = screen
	add_theme_constant_override("separation", 12)
	var left := UiKit.panel(self, 0, 10)
	UiKit.expand(left.get_parent())
	var top := UiKit.hbox(10)
	left.add_child(top)
	top.add_child(UiKit.label("Your ship", UiTheme.DIM))
	_ship_pick = UiKit.option([], func(id: int) -> void:
		_ship_id = id
		refresh(), "Any of your ships docked here can trade")
	_ship_pick.custom_minimum_size.x = 190
	_ship_pick.size_flags_horizontal = Control.SIZE_FILL
	top.add_child(_ship_pick)
	top.add_child(_hold_bar)
	table.setup([
		{title = "Ware", width = 140, expand = 1.2},
		{title = "Price", width = 64, right = true, tip = "Credits per unit. Full stores make a ware cheap, empty ones expensive."},
		{title = "vs average", width = 82, right = true, tip = "Compared with the average of all stations you know that trade this ware."},
		{title = "In store", width = 92, right = true, tip = "Units the station has. The bar shows how full its store is."},
		{title = "In your hold", width = 92, right = true},
		{title = "Profit elsewhere", width = 190, expand = 1.5, right = true,
			tip = "Per unit, if you buy here and sell at the best station nearby, or the other way round. Prices can change on the way."},
	])
	table.empty_text = "This station does not trade."
	table.row_selected.connect(func(key: Variant) -> void: _pick_row(key))
	table.row_activated.connect(func(_key: Variant) -> void:
		slider.value = slider.max_value
		if not deal_button.disabled:
			deal_button.grab_focus())
	left.add_child(table)
	_runs_title = UiKit.section("Worth taking along")
	left.add_child(_runs_title)
	_runs.setup([{title = "Ware", width = 140, expand = 1.0}, {title = "Units", width = 70, right = true, tip = "As many as your hold and credits allow"},
		{title = "Sell at", width = 150, expand = 1.2}, {title = "Sector", width = 130, expand = 0.8}, {title = "Distance", width = 100, right = true},
		{title = "Profit", width = 100, right = true, tip = "For the whole load at today's prices"}], 5, true)
	_runs.empty_text = "Nothing here sells for more elsewhere right now."
	_runs.row_selected.connect(func(key: Variant) -> void:
		pick(key)
		if not buy_tab.disabled:
			_set_mode(false)
			slider.value = slider.max_value)
	left.add_child(_runs)

	var right := UiKit.side(UiKit.panel(self, 320, 8), 0.34)
	_name = UiKit.label("", UiTheme.HEADING)
	right.add_child(_name)
	var facts := UiKit.vbox(6)
	right.add_child(facts)
	_facts.add(facts, "Price here", func() -> String: return UiTheme.credits(_price()) if _ware != &"" else "")
	_facts.add(facts, "Average", func() -> String: return UiTheme.credits(roundi(_average(_ware))) if _ware != &"" else "", "Average of all stations you know")
	_facts.add(facts, "Usual range", func() -> String:
		return "%d to %d Cr" % [GameData.WARES[_ware].min, GameData.WARES[_ware].max] if _ware != &"" else "", "Prices never leave this range")
	_facts.add(facts, "Size per unit", func() -> String: return "%s m³" % UiKit.num(GameData.WARES[_ware].volume) if _ware != &"" else "",
		"How much space one unit takes in the hold")
	_hint = UiKit.text("", UiTheme.DIM)
	right.add_child(_hint)
	_trend_title = UiKit.section("Galaxy average since you started playing")
	right.add_child(_trend_title)
	_trend.empty_text = "The graph starts now and grows while you play."
	_trend.custom_minimum_size.y = 150
	right.add_child(_trend)
	var stretch := Control.new()
	stretch.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(stretch)
	right.add_child(HSeparator.new())
	var modes := UiKit.tabs(right, [[false, "Buy"], [true, "Sell"]], func(selling: bool) -> void: _set_mode(selling))
	buy_tab = modes[false]
	sell_tab = modes[true]
	var row := UiKit.hbox(8)
	right.add_child(row)
	amount_box.min_value = 0
	amount_box.custom_minimum_size.x = 110
	amount_box.value_changed.connect(_amount_changed)
	row.add_child(amount_box)
	for step: int in [10, 100]:
		row.add_child(UiKit.button("+%d" % step, func() -> void: slider.value += step))
	_max = UiKit.button("Max", func() -> void: slider.value = slider.max_value, &"", "As much as money, space and stock allow")
	_max.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_max)
	slider.min_value = 0
	slider.step = 1
	slider.focus_mode = Control.FOCUS_ALL
	slider.value_changed.connect(_amount_changed)
	right.add_child(slider)
	_limit = UiKit.label("", ScreenTheme.SMALL)
	right.add_child(_limit)
	_total = UiKit.fact(right, "Total")
	_total.theme_type_variation = UiTheme.HEADING
	_after = UiKit.fact(right, "Credits after")
	deal_button = UiKit.button("", _trade, UiTheme.PRIMARY)
	right.add_child(deal_button)


## The extras only appear when the window has room for them.
func _fit() -> void:
	var tall := get_parent_control().size.y > 640.0
	for extra: Control in [_runs, _runs_title, _trend, _trend_title]:
		extra.visible = tall


func station_changed() -> void:
	_ware = &""
	_ship_id = -1
	_age = INF
	slider.value = 0


func _ship() -> ShipState:
	return Game.sim.ships.get(_ship_id)


func _price() -> int:
	return _screen.station.price(_ware)


func _average(ware: StringName) -> float:
	return _averages.get(ware, float(GameData.WARES[ware].avg) if ware != &"" else 0.0)


## Averages and partners look at every station: every few seconds is enough.
func _survey() -> void:
	var sim := Game.sim
	var station := _screen.station
	_age = 0.0
	_averages.clear()
	_partners.clear()
	for ware: StringName in station.capacity:
		_averages[ware] = SimAdapter.average_price(sim, ware)
		var sell_there := SimAdapter.best_partner(sim, ware, station.sector_id, true, station.id) if station.sells(ware) else {}
		var buy_there := SimAdapter.best_partner(sim, ware, station.sector_id, false, station.id) if station.buys(ware) else {}
		_partners[ware] = {sell = sell_there, buy = buy_there}


func refresh() -> void:
	var sim := Game.sim
	var station := _screen.station
	_fit()
	_age += _screen.refresh_interval
	if _age > 3.0:
		_survey()
	var ships := SimAdapter.own_ships_at(sim, station.id)
	UiKit.set_options(_ship_pick, ships.map(func(s: ShipState) -> Array: return [s.id, s.name + (" (you)" if s.id == sim.player_ship_id else "")]))
	_ship_pick.disabled = ships.size() < 2
	if ships.is_empty():
		_ship_pick.text = "None docked here"
	if _ship() == null or _ship().docked_at != station.id:
		_ship_id = ships[0].id if not ships.is_empty() else -1
	UiKit.select_option(_ship_pick, _ship_id)
	_hold_bar.ship = _ship()
	_hold_bar.queue_redraw()

	var groups := {"The station sells": [], "The station buys": [], "The station buys and sells": []}
	for ware: StringName in station.capacity:
		var sells := station.sells(ware)
		var buys := station.buys(ware)
		if sells or buys:
			groups["The station buys and sells" if sells and buys else "The station sells" if sells else "The station buys"].append(_row(ware, sells, buys))
	# Things only your hold knows about: they cannot be sold here, but should not seem lost.
	var rest: Array = []
	if _ship() != null:
		for ware: StringName in _ship().cargo:
			if not station.trades(ware):
				rest.append({key = ware, dim = true, tip = "This station does not trade %s" % GameData.ware_name(ware),
					cells = [GameData.ware_name(ware), "", "", "", [UiKit.num(_ship().cargo[ware]), _ship().cargo[ware]], ["", 0]]})
	groups["Only in your hold"] = rest
	var rows: Array[Dictionary] = []
	for title: String in groups:
		if not groups[title].is_empty():
			rows.append({header = title})
			rows.append_array(groups[title])
	table.set_rows(rows)
	if _ware == &"" and not station.capacity.is_empty():
		for row in rows:
			if row.has("key"):
				pick(row.key)
				break
	_fill_runs()
	_facts.refresh()
	_trend.set_points(PriceLog.history(_ware))
	_update_deal()


func _fill_runs() -> void:
	var rows: Array[Dictionary] = []
	var ship := _ship() if _ship() != null else Game.sim.player_ship()
	if ship != null and _runs.visible:
		for haul in SimAdapter.hauls_from(Game.sim, _screen.station, ship, 12):
			var cost := _screen.station.price(haul.ware)
			var units := mini(haul.amount, Game.sim.credits / maxi(cost, 1))
			if units > 0:
				var profit := int(haul.profit) / int(haul.amount) * units
				var hops := SimAdapter.jumps(Game.sim, _screen.station.sector_id, haul.to.sector_id)
				rows.append({key = haul.ware, cells = [GameData.ware_name(haul.ware), [UiKit.num(units), units], haul.to.name,
					SimAdapter.sector_name(Game.sim, haul.to.sector_id), [SimAdapter.jumps_text(hops), hops], [UiKit.num(profit), profit, UiTheme.good()]]})
	_runs.set_rows(rows)


func _row(ware: StringName, sells: bool, buys: bool) -> Dictionary:
	var station := _screen.station
	var price := station.price(ware)
	var average := _average(ware)
	var diff := price / maxf(average, 1.0) - 1.0
	# Cheap is good where you can only buy, expensive is good where you can only sell.
	var color := UiTheme.TEXT_DIM
	if absf(diff) >= 0.03 and sells != buys:
		color = UiTheme.good() if (diff < 0.0) == sells else UiTheme.warn()
	var held := int(_ship().cargo.get(ware, 0)) if _ship() != null else 0
	var profit := profit_hint(ware)
	return {key = ware, cells = [
		GameData.ware_name(ware), [UiKit.num(price), price], ["%+d%%" % roundi(diff * 100.0), diff, color],
		[UiKit.num(station.units(ware)), station.units(ware), null, float(station.stock.get(ware, 0.0)) / float(station.capacity[ware])],
		[UiKit.num(held) if held > 0 else "", held],
		[profit.text, profit.value, UiTheme.good() if profit.value > 0 else UiTheme.TEXT_DIM]]}


## {value: credits per unit, text}
func profit_hint(ware: StringName) -> Dictionary:
	var price := _screen.station.price(ware)
	var best := {value = 0, text = ""}
	var partners: Dictionary = _partners.get(ware, {sell = {}, buy = {}})
	if not partners.sell.is_empty() and partners.sell.price - price > best.value:
		best = {value = partners.sell.price - price, text = "+%d at %s" % [partners.sell.price - price, partners.sell.station.name]}
	if not partners.buy.is_empty() and price - partners.buy.price > best.value:
		best = {value = price - partners.buy.price, text = "+%d from %s" % [price - partners.buy.price, partners.buy.station.name]}
	return best


func pick(ware: StringName) -> void:
	table.select(ware)


func _pick_row(ware: StringName) -> void:
	var changed := ware != _ware
	_ware = ware
	var station := _screen.station
	buy_tab.disabled = not station.sells(ware)
	sell_tab.disabled = not station.buys(ware)
	if changed:
		var held := int(_ship().cargo.get(ware, 0)) if _ship() != null else 0
		_set_mode(not station.sells(ware) or (station.buys(ware) and held > 0))


func _set_mode(selling: bool) -> void:
	_selling = selling
	UiKit.show_tab({false: buy_tab, true: sell_tab}, selling)
	slider.value = 0
	_facts.refresh()
	_update_deal()


## [units, reason] of the largest deal possible right now.
func _largest() -> Array:
	var ship := _ship()
	var station := _screen.station
	if ship == null or _ware == &"":
		return [0, "Dock here to trade" if ship == null else ""]
	if _selling:
		var held := int(ship.cargo.get(_ware, 0))
		var room := int(float(station.capacity.get(_ware, 0.0)) - float(station.stock.get(_ware, 0.0)))
		var payable := station.credits / maxi(_price(), 1)
		var most := mini(held, mini(room, payable))
		return [most, "You have none" if held == 0 else "The whole hold" if most == held else "Limited by the station's store" if most == room
			else "Limited by the station's cash"]
	var fits := int((ship.cargo_free() + 0.001) / float(GameData.WARES[_ware].volume))
	var affordable := Game.sim.credits / maxi(_price(), 1)
	var most := mini(station.units(_ware), mini(fits, affordable))
	return [most, "Nothing in store" if station.units(_ware) == 0 else "Limited by your cargo space" if most == fits
		else "Limited by your credits" if most == affordable else "All the station has"]


func _amount_changed(value: float) -> void:
	if _setting:
		return
	_setting = true
	slider.value = value
	amount_box.value = value
	_setting = false
	_update_deal()


func _update_deal() -> void:
	if _screen.station == null:
		return
	var station := _screen.station
	var possible := _ware != &"" and (station.buys(_ware) if _selling else station.sells(_ware))
	var largest := _largest() if possible else [0, "This station does not trade it"]
	_setting = true
	slider.max_value = maxi(largest[0], 1)
	amount_box.max_value = maxi(largest[0], 1)
	slider.value = mini(int(slider.value), largest[0])
	amount_box.value = slider.value
	slider.editable = largest[0] > 0
	amount_box.editable = largest[0] > 0
	_max.disabled = largest[0] == 0
	_setting = false
	var amount := int(slider.value)
	_name.text = GameData.ware_name(_ware) if _ware != &"" else "Choose a ware"
	_limit.text = "Up to %s.  %s" % [UiKit.num(largest[0]), largest[1]] if largest[0] > 0 else largest[1]
	var total := _price() * amount if possible else 0
	_total.text = UiTheme.credits(total)
	_after.text = UiTheme.credits(Game.sim.credits + (total if _selling else -total))
	deal_button.disabled = amount <= 0
	var verb := "Sell" if _selling else "Buy"
	deal_button.text = "%s %s" % [verb, UiKit.num(amount)] if amount > 0 else verb
	_hint.text = _advice(amount)


func _advice(amount: int) -> String:
	if _ware == &"":
		return ""
	var price := _price()
	var partners: Dictionary = _partners.get(_ware, {sell = {}, buy = {}})
	var best: Dictionary = partners.buy if _selling else partners.sell
	if GameData.WARES[_ware].get("illegal", false):
		return "Illegal goods. Lawful stations confiscate them."
	if best.is_empty():
		return ""
	var where := "%s (%s)" % [best.station.name, SimAdapter.jumps_text(best.jumps).to_lower()]
	var gain: int = price - best.price if _selling else best.price - price
	if _selling:
		return "Cheapest source nearby: %s at %d Cr." % [where, best.price] + (" You would make %d Cr per unit." % gain if gain > 0 else "")
	if gain <= 0:
		return "Nobody nearby pays more than this station asks."
	return "Best buyer nearby: %s pays %d Cr. That is %d Cr more per unit%s" % [where, best.price, gain,
		", %s for this amount." % UiTheme.credits(gain * amount) if amount > 0 else "."]


func _trade() -> void:
	var amount := int(slider.value)
	var sim := Game.sim
	var total := _price() * amount
	var error := sim.sell(_ship_id, _ware, amount) if _selling else sim.buy(_ship_id, _ware, amount)
	slider.value = 0
	_screen.report(error, "%s %s %s for %s" % ["Sold" if _selling else "Bought", UiKit.num(amount), GameData.ware_name(_ware), UiTheme.credits(total)])


## The hold as one bar, a piece per ware.
class HoldBar extends Control:
	var ship: ShipState


	func _init() -> void:
		custom_minimum_size = Vector2(160, 30)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_PASS


	func _get_tooltip(_at: Vector2) -> String:
		return SimAdapter.cargo_text(ship.cargo) if ship != null else ""


	func _draw() -> void:
		if ship == null:
			return
		var font := get_theme_default_font()
		var used := GameData.cargo_volume(ship.cargo)
		var full := float(ship.def().cargo)
		draw_string(font, Vector2(0, 15), "Hold", HORIZONTAL_ALIGNMENT_LEFT, -1, ScreenTheme.FONT_SMALL, UiTheme.TEXT_DIM)
		draw_string(font, Vector2(0, 15), "%s of %s m³" % [UiKit.num(used), UiKit.num(full)], HORIZONTAL_ALIGNMENT_RIGHT, size.x, ScreenTheme.FONT_SMALL, UiTheme.TEXT)
		draw_rect(Rect2(0, 21, size.x, 5), Color(UiTheme.TEXT, 0.1))
		var x := 0.0
		for ware: StringName in ship.cargo:
			var w := float(GameData.WARES[ware].volume) * int(ship.cargo[ware]) / full * size.x
			draw_rect(Rect2(x, 21, maxf(w - 1.0, 1.0), 5), Color(UiTheme.ACCENT, 0.8))
			x += w
