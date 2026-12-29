class_name BuildPanel
extends HBoxContainer
## Founding a station: compare the types, see what one costs and needs, then place it on the map.

var table := DataTable.new()
var place_button: Button

var _screen: GameScreen
var _type: StringName = &""
var _built_for: StringName = &""
var _detail: VBoxContainer
var _why: Label


func _init(screen: GameScreen) -> void:
	_screen = screen
	add_theme_constant_override("separation", 12)
	var left := UiKit.panel(self, 0, 10)
	UiKit.expand(left.get_parent())
	table.setup([{title = "Type", width = 110, expand = 0.8}, {title = "Makes", width = 150, expand = 1.2}, {title = "Needs", width = 190, expand = 1.6},
		{title = "Cost", width = 100, right = true, tip = "Licence plus the money the site needs to buy its materials"},
		{title = "Value per hour", width = 110, right = true, tip = "What it makes minus what it uses, at average prices and full speed. Real results depend on supply."}], 3)
	table.empty_text = "Stations cannot be built in this version of the simulation."
	table.row_selected.connect(func(key: Variant) -> void:
		_type = key
		refresh())
	left.add_child(table)
	_detail = UiKit.side(UiKit.scroll_panel(self, 440, 9), 0.4)


func first_focus() -> Control:
	return table


func refresh() -> void:
	var sim := Game.sim
	var rows: Array[Dictionary] = []
	for id in SimAdapter.buildable(sim):
		var def: Dictionary = GameData.STATION_TYPES[id]
		var cost := SimAdapter.station_cost(sim, id)
		var margin := SimAdapter.station_margin(id)
		var trader: bool = def.get("trader", false)
		rows.append({key = id, cells = [def.name, "Buys and sells everything" if trader else _names(def.produces), [_names(def.consumes) if not def.consumes.is_empty() else "Nothing", null, UiTheme.TEXT_DIM],
			[UiKit.num(cost.total), cost.total, UiTheme.TEXT if cost.total <= sim.credits else UiTheme.TEXT_DIM], ["" if trader else UiKit.num(margin), margin]]})
	table.set_rows(rows)
	if _type == &"" and not rows.is_empty():
		_type = &"solar_plant" if table.has_key(&"solar_plant") else rows[0].key
	table.select_silent(_type)
	_detail.visible = _type != &""
	if _type != &"":
		if _type != _built_for:
			_fill_detail(sim)
		var total: int = SimAdapter.station_cost(sim, _type).total
		place_button.disabled = total > sim.credits
		_why.text = "You need %s more." % UiTheme.credits(total - sim.credits) if total > sim.credits \
			else "You choose the place next. A site near its suppliers saves long flights."


static func _names(wares: Dictionary) -> String:
	return ", ".join(wares.keys().map(func(w: StringName) -> String: return GameData.ware_name(w)))


func _fill_detail(sim: GalaxySim) -> void:
	_built_for = _type
	UiKit.clear(_detail)
	var def: Dictionary = GameData.STATION_TYPES[_type]
	var cost := SimAdapter.station_cost(sim, _type)
	_detail.add_child(UiKit.label(def.name, UiTheme.HEADING))
	var chain := ChainView.new()
	_detail.add_child(chain)
	chain.show_type(_type)
	_detail.add_child(HSeparator.new())
	_detail.add_child(UiKit.section("Materials"))
	for ware: StringName in cost.materials:
		UiKit.fact(_detail, GameData.ware_name(ware), "%s units, about %s" % [UiKit.num(cost.materials[ware]),
			UiTheme.credits(int(cost.materials[ware]) * int(SimAdapter.average_price(sim, ware)))])
	_detail.add_child(UiKit.text("Freighters bring these to the site once it stands on the map. You can also deliver them yourself, which saves time.", ScreenTheme.SMALL))
	_detail.add_child(HSeparator.new())
	UiKit.fact(_detail, "Licence and plot", UiTheme.credits(cost.fee))
	UiKit.fact(_detail, "Money for materials", UiTheme.credits(cost.deposit), "Paid into the station's own account")
	UiKit.fact(_detail, "Total", UiTheme.credits(cost.total)).theme_type_variation = UiTheme.HEADING
	_why = UiKit.text("", ScreenTheme.SMALL)
	_detail.add_child(_why)
	place_button = UiKit.button("Choose a place on the map", func() -> void: _screen.manager.open(&"map", {place_station = _type}), UiTheme.PRIMARY)
	_detail.add_child(place_button)
