class_name StationScreen
extends GameScreen
## Everything a station offers. While the player's ship is docked here all of it works; opened from
## the map it is a read-only look at the market.

var station_id := -1
var station: StationState:
	get:
		return sim.stations.get(station_id)

var _title: Label
var _sub: Label
var _undock: Button
var _pages := {}
var _tabs := {}
var _page: StringName = &"market"
var _market: MarketPanel
var _hangar: HangarPanel
var _yard: YardPanel
var _services: ServicesPanel
var _board: MissionBoard
var _chain := ChainView.new()
var _facts := LiveFacts.new()
var _fact_box: VBoxContainer
var _supply := DataTable.new()


func _build() -> void:
	var column := UiKit.vbox(10)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(column)
	var head := UiKit.hbox(14)
	column.add_child(head)
	var names := UiKit.vbox(0)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(names)
	_title = UiKit.label("", UiTheme.HEADING)
	_sub = UiKit.label("", UiTheme.DIM)
	names.add_child(_title)
	names.add_child(_sub)
	head.add_child(UiKit.button("Show on map", func() -> void: manager.show_on_map({station = station_id})))
	_undock = UiKit.button("Undock", func() -> void: manager.request_undock(), UiTheme.PRIMARY, "Leave the station and fly on")
	head.add_child(_undock)
	for b: Control in head.get_children():
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tabs = UiKit.tabs(column, [[&"market", "Market"], [&"hangar", "Your ships here"], [&"yard", "Shipyard"], [&"services", "Repair and pilots"],
		[&"missions", "Missions"], [&"info", "Station"]], _show_page)
	var host := UiKit.expand(Control.new())
	column.add_child(host)
	_market = MarketPanel.new(self)
	_hangar = HangarPanel.new(self)
	_yard = YardPanel.new(self)
	_services = ServicesPanel.new(self)
	_board = MissionBoard.new(self)
	_board.states = [&"offered"]
	_pages = {&"market": _market, &"hangar": _hangar, &"yard": _yard, &"services": _services, &"missions": _board, &"info": _build_info()}
	for id: StringName in _pages:
		_pages[id].set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_pages[id].visible = false
		host.add_child(_pages[id])


func _build_info() -> Control:
	var row := UiKit.hbox(12)
	var left := UiKit.scroll_panel(row, 420, 12)
	UiKit.side(left, 1.0)
	left.add_child(UiKit.section("Production"))
	left.add_child(_chain)
	left.add_child(UiKit.section("Trade partners nearby"))
	_supply.setup([{title = "Ware", width = 130, expand = 1.0}, {title = "Trade", width = 100}, {title = "Best partner", width = 160, expand = 1.4},
		{title = "Price", width = 70, right = true}, {title = "Distance", width = 100, right = true}])
	_supply.empty_text = "No known partners."
	_supply.custom_minimum_size.y = 250
	_supply.row_activated.connect(func(key: Variant) -> void:
		var id := int(String(key).get_slice(":", 2))
		manager.open(&"station", {station = id}))
	left.add_child(_supply)
	_fact_box = UiKit.side(UiKit.panel(row, 300, 7), 0.28)
	return row


## args: {station = id, page = &"market" ..., ware = id}
func _opened(args: Dictionary) -> void:
	var changed: bool = station_id != args.station
	station_id = args.station
	if changed:
		for page: Control in [_market, _hangar, _yard, _services]:
			page.station_changed()
		_board.station_id = station_id
		_fill_facts()
	_show_page(args.get("page", &"market" if changed else _page))
	if args.has("ware"):
		_market.pick(args.ware)


func is_docked_here() -> bool:
	var ship := sim.player_ship()
	return ship != null and ship.docked_at == station_id


func first_focus() -> Control:
	return _market.table if _page == &"market" else null


func _show_page(id: StringName) -> void:
	_page = id
	for other: StringName in _pages:
		_pages[other].visible = other == id
	UiKit.show_tab(_tabs, id)
	manager.set_hint("Prices are live. Dock here to trade" if not is_docked_here() else "Double click a row  Trade the maximum" if id == &"market" else "")
	refresh()


func _refresh() -> void:
	if station == null:
		manager.close()
		return
	var here := is_docked_here()
	_title.text = station.name
	var standing := float(sim.reputation.get(station.owner, 0.0))
	_sub.text = "%s  ·  %s  ·  %s%s" % [station.def().name, SimAdapter.faction_name(station.owner), SimAdapter.sector_name(sim, station.sector_id),
		"" if station.owner == &"player" else "  ·  You are %s here" % SimAdapter.standing_name(standing).to_lower()]
	_undock.visible = here
	_tabs[&"yard"].visible = SimAdapter.is_shipyard(station)
	var ships := SimAdapter.own_ships_at(sim, station_id).size()
	_tabs[&"hangar"].text = "Your ships here (%d)" % ships
	if _page == &"yard" and not _tabs[&"yard"].visible:
		_show_page(&"market")
		return
	if _page == &"info":
		_chain.show_type(station.type, station)
		_facts.refresh()
		_fill_supply()
	else:
		_pages[_page].refresh()


func _fill_facts() -> void:
	UiKit.clear(_fact_box)
	_facts.clear()
	_fact_box.add_child(UiKit.section("Station"))
	_facts.add(_fact_box, "Type", func() -> String: return station.def().name)
	_facts.add(_fact_box, "Owner", func() -> Array: return [SimAdapter.faction_name(station.owner), SimAdapter.faction_color(station.owner)])
	_facts.add(_fact_box, "Sector", func() -> String: return SimAdapter.sector_name(sim, station.sector_id))
	_facts.add(_fact_box, "Cash for purchases", func() -> String: return UiTheme.credits(station.credits), "The station can only buy what it can pay for")
	if SimAdapter.efficiency(station) >= 0.0 and not station.def().produces.is_empty():
		_facts.add(_fact_box, "Running at", func() -> String: return UiKit.percent(SimAdapter.efficiency(station)),
			"Share of full production lately. Missing inputs or full stores slow it down")
	if SimAdapter.under_construction(station):
		_facts.add(_fact_box, "State", func() -> String: return "Under construction" if SimAdapter.under_construction(station) else "Finished")
	var queue: Variant = station.get(&"build_queue")
	if queue is Array and SimAdapter.is_shipyard(station):
		_facts.add(_fact_box, "Ships in the yard", func() -> String: return str(station.get(&"build_queue").size()))
	_fact_box.add_child(UiKit.text(_describe()))


func _describe() -> String:
	var def := station.def()
	if not def.produces.is_empty():
		return "Makes %s. If a warning colour shows below an input, the station is short of it and pays well." \
			% " and ".join(def.produces.keys().map(func(w: StringName) -> String: return GameData.ware_name(w)))
	if SimAdapter.is_shipyard(station):
		return "Builds ships from parts that freighters bring."
	return "Has no production of its own."


func _fill_supply() -> void:
	var rows: Array[Dictionary] = []
	for ware: StringName in station.capacity:
		# The station's purchases come from sellers and the other way round.
		for selling: bool in [false, true]:
			if not (station.sells(ware) if selling else station.buys(ware)):
				continue
			var best := SimAdapter.best_partner(sim, ware, station.sector_id, selling, station.id)
			if not best.is_empty():
				rows.append({key = "%s:%s:%d" % [ware, selling, best.station.id], tip = "Double click to see this station",
					cells = [GameData.ware_name(ware), "Sells to" if selling else "Buys from", best.station.name, [str(best.price), best.price],
					[SimAdapter.jumps_text(best.jumps), best.jumps]]})
	_supply.set_rows(rows)
