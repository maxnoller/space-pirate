class_name OwnStationsPanel
extends HBoxContainer
## The company's stations: what they make, what they lack, and the money they keep.

var table := DataTable.new()

var _screen: GameScreen
var _id := -1
var _built_for := -2
var _facts := LiveFacts.new()
var _detail: VBoxContainer
var _stock: DataTable
var _budget: SpinBox
var _chain_title := UiKit.section("Production")
var _chain := ChainView.new()


func _init(screen: GameScreen) -> void:
	_screen = screen
	add_theme_constant_override("separation", 12)
	var left := UiKit.panel(self, 0, 10)
	UiKit.expand(left.get_parent())
	table.setup([{title = "Station", width = 150, expand = 1.2}, {title = "Type", width = 110, expand = 0.8}, {title = "Sector", width = 120, expand = 0.8},
		{title = "State", width = 150, expand = 1.2}, {title = "Cash", width = 100, right = true, tip = "Money the station uses to buy what it needs"},
		{title = "Earned", width = 100, right = true, tip = "Sales minus purchases since it was built"}])
	table.empty_text = "You own no station yet.\nStations make wares for you around the clock. Look under Build a station."
	table.row_selected.connect(func(key: Variant) -> void: select(key))
	table.row_activated.connect(func(key: Variant) -> void: _screen.manager.show_on_map({station = key}))
	left.add_child(table)
	left.add_child(_chain_title)
	left.add_child(_chain)
	_detail = UiKit.side(UiKit.panel(self, 380, 9))


func first_focus() -> Control:
	return table


func select(id: int) -> void:
	_id = id
	if is_inside_tree() and visible:
		refresh()


func refresh() -> void:
	var sim := Game.sim
	var stations := SimAdapter.own_stations(sim)
	var rows: Array[Dictionary] = []
	for station in stations:
		var state := state_text(station)
		var earned := int(station.get(&"earned")) - int(station.get(&"spent")) if station.get(&"earned") != null else 0
		rows.append({key = station.id, tip = "Double click to see it on the map", cells = [station.name, station.def().name, SimAdapter.sector_name(sim, station.sector_id),
			[state[0], null, state[1]], [UiKit.num(station.credits), station.credits], [UiKit.num(earned), earned]]})
	table.set_rows(rows)
	if not table.has_key(_id):
		_id = stations[0].id if not stations.is_empty() else -1
	table.select_silent(_id)
	_chain_title.visible = _id >= 0
	_chain.visible = _id >= 0
	_detail.get_parent().visible = _id >= 0
	if _id >= 0:
		_show_station(sim.stations[_id])


## [text, colour]: the one thing worth knowing about a station.
static func state_text(station: StationState) -> Array:
	var site := SimAdapter.construction(station)
	if not site.is_empty():
		var missing := missing_materials(station)
		if missing.is_empty():
			var left := float(site.get("finish_at", -1.0)) - Game.sim.time
			return ["Being built" + (", %s left" % UiKit.duration(left) if left > 0.0 else ""), UiTheme.ACCENT]
		return ["Waiting for %s" % GameData.ware_name(missing.keys()[0]), UiTheme.warn()]
	for ware: StringName in station.def().consumes:
		if station.units(ware) < float(station.capacity.get(ware, 0.0)) * 0.03:
			return ["Short of %s" % GameData.ware_name(ware), UiTheme.warn()]
	for ware: StringName in station.def().produces:
		if station.units(ware) > float(station.capacity.get(ware, 0.0)) * 0.98:
			return ["Store full: %s" % GameData.ware_name(ware), UiTheme.warn()]
	var share := SimAdapter.efficiency(station)
	return ["Running at %s" % UiKit.percent(share) if share >= 0.0 and not station.def().produces.is_empty() else "Working", UiTheme.TEXT]


static func missing_materials(station: StationState) -> Dictionary:
	var out := {}
	var needs: Dictionary = SimAdapter.construction(station).get("needs", {})
	for ware: StringName in needs:
		var left := int(needs[ware]) - station.units(ware)
		if left > 0:
			out[ware] = left
	return out


func _show_station(station: StationState) -> void:
	var sim := Game.sim
	if _built_for != station.id:
		_built_for = station.id
		_chain.show_type(station.type, station)
		_chain_title.text = "Production of %s" % station.name
		_facts.clear()
		_budget = SpinBox.new()
		UiKit.clear(_detail)
		_detail.add_child(UiKit.label(station.name, UiTheme.HEADING))
		_facts.bind(_add(UiKit.label("", UiTheme.DIM)), func() -> Array: return state_text(station))
		var row := UiKit.hbox(8)
		_detail.add_child(row)
		row.add_child(UiKit.button("Show on map", func() -> void: _screen.manager.show_on_map({station = station.id})))
		row.add_child(UiKit.button("Station page", func() -> void: _screen.manager.open(&"station", {station = station.id, page = &"info"})))
		_detail.add_child(UiKit.section("Stock and prices"))
		_stock = DataTable.new()
		_stock.setup([{title = "Ware", width = 120, expand = 1.0}, {title = "Trade", width = 56}, {title = "In store", width = 116, right = true}, {title = "Price", width = 60, right = true}])
		_detail.add_child(_stock)
		_detail.add_child(HSeparator.new())
		_detail.add_child(UiKit.section("Money"))
		_facts.add(_detail, "Cash at the station", func() -> String: return UiTheme.credits(station.credits))
		var budget := UiKit.hbox(8)
		_detail.add_child(budget)
		var caption := UiKit.label("Keeps up to", UiTheme.DIM)
		caption.mouse_filter = Control.MOUSE_FILTER_PASS
		caption.tooltip_text = "Everything above this is sent to your account. Too little and the station cannot buy what it needs."
		budget.add_child(caption)
		_budget.max_value = 100000000
		_budget.step = 10000
		_budget.value = int(station.get(&"budget")) if station.get(&"budget") != null else station.credits
		_budget.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		budget.add_child(_budget)
		var can_set := sim.has_method(&"set_station_budget")
		var set_button := UiKit.button("Set", func() -> void:
			_screen.report(SimAdapter.command(sim, &"set_station_budget", [station.id, int(_budget.value)]), "%s keeps up to %s" % [station.name, UiTheme.credits(int(_budget.value))]))
		set_button.disabled = not can_set
		budget.add_child(set_button)
		var transfer := UiKit.hbox(8)
		_detail.add_child(transfer)
		for amount: int in [100000, -100000]:
			var b := UiKit.button("Pay in 100k" if amount > 0 else "Take out 100k", func() -> void:
				_screen.report(SimAdapter.command(sim, &"transfer_station_credits", [station.id, amount]),
					"%s %s %s" % [UiTheme.credits(absi(amount)), "sent to" if amount > 0 else "taken from", station.name]))
			b.disabled = not sim.has_method(&"transfer_station_credits")
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			transfer.add_child(b)
		if not can_set:
			_detail.add_child(UiKit.text(SimAdapter.MISSING, ScreenTheme.SMALL))
	_facts.refresh()
	_chain.queue_redraw()
	var rows: Array[Dictionary] = []
	var needs: Dictionary = SimAdapter.construction(station).get("needs", {})
	for ware: StringName in station.capacity:
		var units := station.units(ware)
		var full := float(needs.get(ware, station.capacity[ware]))
		rows.append({key = ware, cells = [GameData.ware_name(ware), [("Sells" if station.sells(ware) else "Buys"), null, UiTheme.TEXT_DIM],
			["%s / %s" % [UiKit.compact(units), UiKit.compact(full)], units, null, units / maxf(full, 1.0)], [str(station.price(ware)), station.price(ware)]]})
	_stock.set_rows(rows)


func _add(l: Label) -> Label:
	_detail.add_child(l)
	return l
