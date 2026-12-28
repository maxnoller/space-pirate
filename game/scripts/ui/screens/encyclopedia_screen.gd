class_name EncyclopediaScreen
extends GameScreen
## Reference: wares with their makers, users and prices, ship classes, station types and factions.

var _page: StringName = &"wares"
var _tabs := {}
var _table := DataTable.new()
var _detail: VBoxContainer
var _chosen := {}
var _built_for := ""
var _facts := LiveFacts.new()
var _chart: TrendChart
var _makers: DataTable
var _users: DataTable


func _init() -> void:
	refresh_interval = 1.0


func _build() -> void:
	var column := UiKit.vbox(10)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(column)
	_tabs = UiKit.tabs(column, [[&"wares", "Wares"], [&"ships", "Ships"], [&"stations", "Stations"], [&"factions", "Factions"]], show_page)
	var row := UiKit.hbox(12)
	UiKit.expand(row)
	column.add_child(row)
	var left := UiKit.panel(row, 0, 8)
	UiKit.expand(left.get_parent())
	_table.row_selected.connect(func(key: Variant) -> void:
		_chosen[_page] = key
		refresh())
	left.add_child(_table)
	_detail = UiKit.side(UiKit.scroll_panel(row, 470, 9), 0.55)


## args: {page = &"wares" | &"ships" | &"stations" | &"factions", id = StringName}
func _opened(args: Dictionary) -> void:
	if args.has("id"):
		_chosen[args.get("page", _page)] = args.id
	show_page(args.get("page", _page))


func first_focus() -> Control:
	return _table


func show_page(id: StringName) -> void:
	_page = id
	UiKit.show_tab(_tabs, id)
	_built_for = ""
	var columns: Array[Dictionary] = []
	match id:
		&"wares":
			columns.assign([{title = "Ware", width = 130, expand = 1.2}, {title = "Stage", width = 100, expand = 0.6, tip = "Raw materials come from fields, the rest is made from lower stages"},
				{title = "Average now", width = 100, right = true, tip = "Over all stations you know"}, {title = "Usual range", width = 110, right = true, sort = false},
				{title = "m³ per unit", width = 92, right = true}])
		&"ships":
			columns.assign([{title = "Class", width = 100, expand = 1.0}, {title = "Role", width = 90, expand = 0.6}, {title = "Size", width = 50},
				{title = "Hull", width = 74, right = true}, {title = "Shield", width = 74, right = true}, {title = "Hold m³", width = 80, right = true},
				{title = "Speed m/s", width = 84, right = true}, {title = "List price", width = 100, right = true}])
		&"stations":
			columns.assign([{title = "Type", width = 110, expand = 0.8}, {title = "Makes", width = 150, expand = 1.2}, {title = "Uses", width = 180, expand = 1.6},
				{title = "Known", width = 70, right = true, tip = "How many of them stand in sectors you know"}])
		&"factions":
			columns.assign([{title = "Faction", width = 160, expand = 1.2}, {title = "Your standing", width = 110, expand = 0.6}, {title = "Value", width = 70, right = true},
				{title = "Sectors", width = 74, right = true}, {title = "Stations", width = 74, right = true}])
	_table.setup(columns, 0)
	refresh()


func _refresh() -> void:
	var rows: Array[Dictionary] = []
	match _page:
		&"wares":
			for id: StringName in GameData.WARES:
				var w: Dictionary = GameData.WARES[id]
				var average := SimAdapter.average_price(sim, id)
				rows.append({key = id, cells = [w.name, [_stage(w.tier), w.tier], [UiKit.num(average), average], "%s to %s" % [UiKit.num(w.min), UiKit.num(w.max)], [UiKit.num(w.volume), w.volume]]})
		&"ships":
			for id: StringName in GameData.SHIP_CLASSES:
				var c: Dictionary = GameData.SHIP_CLASSES[id]
				rows.append({key = id, cells = [c.name, SimAdapter.role_name(c.role), [c.size, ["S", "M", "L", "XL"].find(c.size)], [UiKit.num(c.hull), c.hull], [UiKit.num(c.shield), c.shield],
					[UiKit.num(c.cargo), c.cargo], [UiKit.num(c.travel_speed), c.travel_speed], [UiKit.num(c.price), c.price]]})
		&"stations":
			var counts := {}
			for station: StationState in sim.stations.values():
				if SimAdapter.sector_known(sim.sectors[station.sector_id]):
					counts[station.type] = int(counts.get(station.type, 0)) + 1
			for id: StringName in GameData.STATION_TYPES:
				var t: Dictionary = GameData.STATION_TYPES[id]
				rows.append({key = id, cells = [t.name, BuildPanel._names(t.produces), [BuildPanel._names(t.consumes), null, UiTheme.TEXT_DIM], [str(counts.get(id, 0)), counts.get(id, 0)]]})
		&"factions":
			for id: StringName in GameData.FACTIONS:
				if id == &"player":
					continue
				var standing := float(sim.reputation.get(id, 0.0))
				var sectors := sim.sectors.values().filter(func(s: SectorState) -> bool: return s.owner == id).size()
				var stations := sim.stations.values().filter(func(s: StationState) -> bool: return s.owner == id).size()
				rows.append({key = id, cells = [[SimAdapter.faction_name(id), null, null, null, SimAdapter.faction_color(id)], [SimAdapter.standing_name(standing), standing, SimAdapter.standing_color(standing)],
					["%+d" % roundi(standing * 100.0), standing], [str(sectors), sectors], [str(stations), stations]]})
	_table.set_rows(rows)
	if not _table.has_key(_chosen.get(_page)):
		_chosen[_page] = _table._rows[0].key
	_table.select_silent(_chosen[_page])
	var key := "%s/%s" % [_page, _chosen[_page]]
	if key != _built_for:
		_built_for = key
		_facts.clear()
		_chart = null
		_makers = null
		UiKit.clear(_detail)
		call("_build_" + String(_page), _chosen[_page])
	_facts.refresh()
	if _page == &"wares":
		_refresh_ware(_chosen[_page])


static func _stage(tier: int) -> String:
	return ["Raw", "Refined", "Component", "High tech"][clampi(tier, 0, 3)]


func _head(title: String, sub: String, color := Color.TRANSPARENT) -> void:
	_detail.add_child(UiKit.label(title, UiTheme.HEADING))
	_detail.add_child(UiKit.label(sub, UiTheme.DIM, color))


# --- Wares -----------------------------------------------------------------------------------

func _build_wares(id: StringName) -> void:
	var w: Dictionary = GameData.WARES[id]
	_head(w.name, _stage(w.tier) + (", illegal in lawful sectors" if w.get("illegal", false) else ""))
	_facts.add(_detail, "Average price now", func() -> String: return UiTheme.credits(roundi(SimAdapter.average_price(sim, id))))
	UiKit.fact(_detail, "Usual range", "%s to %s" % [UiTheme.credits(w.min), UiTheme.credits(w.max)])
	UiKit.fact(_detail, "Size", "%s m³ per unit" % UiKit.num(w.volume))
	_detail.add_child(UiKit.button("Show prices on map", func() -> void: manager.open(&"map", {ware = id})))
	_detail.add_child(UiKit.section("Average price since you started playing"))
	_chart = TrendChart.new()
	_chart.reference = w.avg
	_chart.reference_label = "Long term average"
	_chart.empty_text = "The graph starts now and grows while you play."
	_chart.custom_minimum_size.y = 170
	_detail.add_child(_chart)
	_makers = _station_table("Nobody you know sells it.")
	_users = _station_table("Nobody you know buys it.")
	_detail.add_child(UiKit.section("Cheapest sellers"))
	_detail.add_child(_makers)
	_detail.add_child(UiKit.section("Best buyers"))
	_detail.add_child(_users)


func _station_table(empty: String) -> DataTable:
	var t := DataTable.new()
	t.setup([{title = "Station", width = 140, expand = 1.2}, {title = "Sector", width = 110, expand = 1.0}, {title = "Units", width = 70, right = true}, {title = "Price", width = 60, right = true}])
	t.empty_text = empty
	t.custom_minimum_size.y = DataTable.HEAD_H + DataTable.ROW_H * 5
	t.row_activated.connect(func(key: Variant) -> void: manager.open(&"station", {station = key}))
	return t


func _refresh_ware(id: StringName) -> void:
	_chart.set_points(PriceLog.history(id))
	for selling: bool in [true, false]:
		var found: Array[Dictionary] = []
		for station: StationState in sim.stations.values():
			if (station.sells(id) if selling else station.buys(id)) and SimAdapter.sector_known(sim.sectors[station.sector_id]):
				var units := station.units(id) if selling else int(station.capacity[id]) - station.units(id)
				found.append({key = station.id, tip = "Double click to see this station", price = station.price(id),
					cells = [[station.name, null, null, null, SimAdapter.faction_color(station.owner)], SimAdapter.sector_name(sim, station.sector_id), [UiKit.num(units), units], [str(station.price(id)), station.price(id)]]})
		found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.price < b.price if selling else a.price > b.price)
		(_makers if selling else _users).set_rows(found.slice(0, 12))


# --- Ships, stations, factions ------------------------------------------------------------------

func _build_ships(id: StringName) -> void:
	var c: Dictionary = GameData.SHIP_CLASSES[id]
	_head(c.name, "%s, size %s" % [SimAdapter.role_name(c.role), c.size])
	_detail.add_child(UiKit.text({&"fighter": "Small and quick. Hunts pirates and protects your trade.", &"freighter": "Carries wares between stations. The backbone of every company.",
		&"miner": "Collects raw materials in asteroid fields and sells them.", &"escort": "Heavy guard that stays with a freighter or holds a sector."}.get(c.role, ""), &""))
	var mine := sim.player_ship()
	if mine != null and mine.ship_class != id:
		_detail.add_child(UiKit.section("Compared with your %s" % mine.def().name))
	var compare := ShipCompare.new()
	_detail.add_child(compare)
	compare.show_class(id, mine.ship_class if mine != null and mine.ship_class != id else &"")
	UiKit.fact(_detail, "List price", UiTheme.credits(c.price))
	_detail.add_child(UiKit.section("Sold at"))
	var yards := 0
	for station: StationState in sim.stations.values():
		if SimAdapter.is_shipyard(station) and SimAdapter.sector_known(sim.sectors[station.sector_id]) and not SimAdapter.is_hostile_station(sim, station):
			if SimAdapter.ships_for_sale(sim, station).any(func(o: Dictionary) -> bool: return o.ship_class == id):
				yards += 1
				_detail.add_child(UiKit.button("%s, %s" % [station.name, SimAdapter.sector_name(sim, station.sector_id)],
					func() -> void: manager.show_on_map({station = station.id}), UiTheme.FLAT))
	if yards == 0:
		_detail.add_child(UiKit.text("No shipyard you know sells it."))


func _build_stations(id: StringName) -> void:
	var t: Dictionary = GameData.STATION_TYPES[id]
	_head(t.name, "Trades many wares" if t.get("trader", false) else "Builds ships" if t.get("yard", false) else "Production" if not t.produces.is_empty() else "Consumer")
	var chain := ChainView.new()
	_detail.add_child(chain)
	chain.show_type(id)
	if not t.produces.is_empty():
		UiKit.fact(_detail, "Value per hour", UiTheme.credits(SimAdapter.station_margin(id)), "What it makes minus what it uses, at average prices")
	var cost := SimAdapter.station_cost(sim, id) if id in SimAdapter.buildable(sim) else {}
	UiKit.fact(_detail, "Build it yourself", UiTheme.credits(cost.total) if not cost.is_empty() else "Not for sale")
	_detail.add_child(UiKit.section("Known stations"))
	var shown := 0
	for station: StationState in sim.stations.values():
		if station.type == id and SimAdapter.sector_known(sim.sectors[station.sector_id]) and shown < 12:
			shown += 1
			_detail.add_child(UiKit.button("%s, %s" % [station.name, SimAdapter.sector_name(sim, station.sector_id)],
				func() -> void: manager.show_on_map({station = station.id}), UiTheme.FLAT))
	if shown == 0:
		_detail.add_child(UiKit.text("None that you know of."))


func _build_factions(id: StringName) -> void:
	_head(SimAdapter.faction_name(id), "", SimAdapter.faction_color(id))
	if GameData.FACTIONS[id].has("text"):
		_detail.add_child(UiKit.text(GameData.FACTIONS[id].text, &""))
	_facts.add(_detail, "Your standing", func() -> Array:
		var v := float(sim.reputation.get(id, 0.0))
		return ["%s (%+d of 100)" % [SimAdapter.standing_name(v), roundi(v * 100.0)], SimAdapter.standing_color(v)])
	_detail.add_child(UiKit.text("Trade, missions and shooting their enemies raise it. Attacking their ships lowers it. At -50 they refuse docking and open fire.", ScreenTheme.SMALL))
	var info: Dictionary = SimAdapter.ask(sim, &"faction_info", [id], {})
	if not info.is_empty():
		UiKit.fact(_detail, "Ships", UiKit.num(info.ships), "Freighters, miners and warships together")
		UiKit.fact(_detail, "Warships", UiKit.num(info.warships))
		for pair: Array in [["Allies", info.allies], ["Enemies", info.enemies]]:
			UiKit.fact(_detail, pair[0], ", ".join(pair[1].filter(func(f: StringName) -> bool: return f != &"player").map(func(f: StringName) -> String: return SimAdapter.faction_name(f)))
				if not pair[1].is_empty() else "None")
		if int(info.get("fine", 0)) > 0:
			_detail.add_child(UiKit.button("Settle for %s" % UiTheme.credits(info.fine), func() -> void:
				if report(SimAdapter.command(sim, &"settle_fine", [id]), "%s let you dock again" % SimAdapter.faction_name(id)):
					_built_for = "", UiTheme.PRIMARY, "Pays your debts so that they stop shooting at you"))
	_detail.add_child(UiKit.section("Sectors"))
	var owned := 0
	for sector: SectorState in sim.sectors.values():
		if sector.owner == id:
			owned += 1
			_detail.add_child(UiKit.button(sector.name, func() -> void: manager.show_on_map({sector = sector.id}), UiTheme.FLAT))
	if owned == 0:
		_detail.add_child(UiKit.text("They hold no sector."))
