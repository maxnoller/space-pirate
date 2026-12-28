class_name FleetPanel
extends HBoxContainer
## All ships of the company in one table, and one of them in detail with its pilot and orders.

var table := DataTable.new()
var orders := OrdersEditor.new()

var _screen: GameScreen
var _id := -1
var _built_for := ""
var _facts := LiveFacts.new()
var _name := LineEdit.new()
var _fact_box := UiKit.vbox(6)
var _pilot_box := UiKit.vbox(6)
var _history := DataTable.new()
var _role_filter: OptionButton
var _role: StringName = &""


func _init(screen: GameScreen) -> void:
	_screen = screen
	add_theme_constant_override("separation", 12)
	var left := UiKit.panel(self, 0, 10)
	UiKit.expand(left.get_parent())
	var top := UiKit.hbox(10)
	left.add_child(top)
	top.add_child(UiKit.label("Show", UiTheme.DIM))
	var roles: Array = [[&"", "All ships"], [&"idle", "Without orders"]]
	for def: Dictionary in GameData.SHIP_CLASSES.values():
		if not roles.any(func(r: Array) -> bool: return r[0] == def.role):
			roles.append([def.role, SimAdapter.role_name(def.role)])
	_role_filter = UiKit.option(roles, func(id: StringName) -> void:
		_role = id
		refresh())
	_role_filter.size_flags_horizontal = Control.SIZE_FILL
	_role_filter.custom_minimum_size.x = 170
	top.add_child(_role_filter)
	table.setup([{title = "Ship", width = 116, expand = 1.0}, {title = "Order", width = 130, expand = 1.3}, {title = "Now", width = 130, expand = 1.3},
		{title = "Location", width = 104, expand = 0.8}, {title = "Hold", width = 64, right = true, tip = "How full the hold is"},
		{title = "Hull", width = 64, right = true}, {title = "Profit", width = 82, right = true, tip = "Sales minus purchases since you own the ship"}])
	table.empty_text = "No ship matches."
	table.row_selected.connect(func(key: Variant) -> void: select(key))
	table.row_activated.connect(func(key: Variant) -> void: _screen.manager.show_on_map({ship = key}))
	left.add_child(table)

	var right := UiKit.side(UiKit.scroll_panel(self, 350, 9))
	_name.tooltip_text = "Type a new name and press Enter"
	_name.max_length = 40
	_name.text_submitted.connect(_rename)
	right.add_child(_name)
	right.add_child(_fact_box)
	right.add_child(UiKit.button("Show on map", func() -> void: _screen.manager.show_on_map({ship = _id})))
	right.add_child(HSeparator.new())
	right.add_child(UiKit.section("Pilot"))
	right.add_child(_pilot_box)
	right.add_child(HSeparator.new())
	right.add_child(UiKit.section("Orders"))
	orders.reported.connect(_screen.report)
	right.add_child(orders)
	right.add_child(HSeparator.new())
	right.add_child(UiKit.section("Latest trades"))
	_history.setup([{title = "When", width = 60, sort = false}, {title = "Trade", width = 150, expand = 1.0, sort = false}, {title = "Credits", width = 80, right = true, sort = false}])
	_history.empty_text = "No trades yet."
	_history.custom_minimum_size.y = 170
	right.add_child(_history)


func first_focus() -> Control:
	return table


func select(id: int) -> void:
	_id = id
	if is_inside_tree() and visible:
		refresh()


func refresh() -> void:
	var sim := Game.sim
	var rows: Array[Dictionary] = []
	for ship in sim.ships_of(&"player"):
		var idle := ship.orders.is_empty() and ship.id != sim.player_ship_id
		if _role != &"" and not (idle if _role == &"idle" else ship.def().role == _role):
			continue
		var used := GameData.cargo_volume(ship.cargo) / float(ship.def().cargo)
		var profit: Variant = SimAdapter.ship_profit(ship)
		var order := SimAdapter.current_order_text(sim, ship)
		if ship.orders.size() > 1:
			order += "  (+%d)" % (ship.orders.size() - 1)
		rows.append({key = ship.id, tip = "%s\n%s\nDouble click to see it on the map" % [ship.name, SimAdapter.cargo_text(ship.cargo)], cells = [
			[ship.name, null, null, null, UiTheme.NEEDLE if ship.id == sim.player_ship_id else null], [order, null, UiTheme.warn() if idle else null],
			[SimAdapter.task_text(sim, ship) if ship.id != sim.player_ship_id else "", null, UiTheme.TEXT_DIM], SimAdapter.sector_name(sim, ship.sector_id),
			[UiKit.percent(used), used, null, used], [UiKit.percent(ship.hull), ship.hull, UiKit.health_color(ship.hull)],
			[UiKit.num(profit) if profit != null else "", profit if profit != null else 0]]})
	table.set_rows(rows)
	var ship: ShipState = sim.ships.get(_id)
	if ship == null or ship.owner != &"player":
		_id = sim.player_ship_id
		ship = sim.player_ship()
	table.select_silent(_id)
	if ship != null:
		_show_ship(ship)


func _show_ship(ship: ShipState) -> void:
	var sim := Game.sim
	var key := "%d %s %s" % [ship.id, ship.pilot_name, ship.is_docked()]
	if key != _built_for:
		_built_for = key
		_name.text = ship.name
		_facts.clear()
		UiKit.clear(_fact_box)
		var id := ship.id
		_facts.add(_fact_box, "Class", func() -> String: return "%s, %s" % [ship.def().name, SimAdapter.role_name(ship.def().role).to_lower()])
		_facts.add(_fact_box, "Location", func() -> String: return SimAdapter.location(sim, ship))
		_facts.add(_fact_box, "Hull and shield", func() -> Array: return ["%s, %s" % [UiKit.percent(ship.hull), UiKit.percent(ship.shield)], UiKit.health_color(ship.hull)])
		_facts.add(_fact_box, "Hold", func() -> String: return "%s of %s m³" % [UiKit.num(GameData.cargo_volume(ship.cargo)), UiKit.num(ship.def().cargo)])
		_facts.add(_fact_box, "Cargo", func() -> String: return SimAdapter.cargo_text(ship.cargo))
		if id != sim.player_ship_id and sim.has_method(&"eta"):
			_facts.add(_fact_box, "Arrives in", func() -> String:
				var eta := SimAdapter.eta(sim, id)
				return UiKit.duration(eta) if eta > 0.0 else "Not travelling")
		_fill_pilot(ship)
	_facts.refresh()
	orders.visible = ship.id != sim.player_ship_id
	orders.set_ship(ship.id)
	orders.refresh()
	var rows: Array[Dictionary] = []
	var trades := SimAdapter.ship_history(ship)
	for i in range(trades.size() - 1, -1, -1):
		var t: Dictionary = trades[i]
		var sold: bool = t.kind == &"sell"
		var sum := int(t.price) * int(t.amount) * (1 if sold else -1)
		rows.append({key = i, tip = SimAdapter.station_name(sim, t.station), cells = [[UiKit.duration(sim.time - t.time), null, UiTheme.TEXT_DIM],
			"%s %d %s" % ["Sold" if sold else "Bought", t.amount, GameData.ware_name(t.ware)], [UiKit.num(sum), sum, UiTheme.good() if sold else null]]})
	_history.set_rows(rows)


func _fill_pilot(ship: ShipState) -> void:
	var sim := Game.sim
	UiKit.clear(_pilot_box)
	if ship.id == sim.player_ship_id:
		_pilot_box.add_child(UiKit.text("You fly this ship yourself."))
		return
	if ship.pilot_name.is_empty():
		var can_hire := SimAdapter.has(sim, &"hire_pilot")
		_pilot_box.add_child(UiKit.text("Nobody. Without a pilot the ship cannot take orders." if can_hire else "Pilots are not part of this version of the simulation."))
		if can_hire:
			var recruits := SimAdapter.pilots_for_hire(sim)
			recruits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.fee < b.fee)
			for p in recruits.slice(0, 4):
				_pilot_box.add_child(UiKit.button("%s, %s, %s" % [p.name, SimAdapter.skill_text(p.skill).get_slice(" (", 0).to_lower(), UiTheme.credits(p.fee)], func() -> void:
					_screen.report(SimAdapter.command(sim, &"hire_pilot", [ship.id, p.id]), "%s now flies %s" % [p.name, ship.name]), &"",
					"Hiring fee %s, wage %s per hour" % [UiTheme.credits(p.fee), UiTheme.credits(p.wage)]))
		return
	UiKit.fact(_pilot_box, "Name", ship.pilot_name)
	if SimAdapter.pilot_skill(ship) >= 0.0:
		_facts.add(_pilot_box, "Skill", func() -> String: return SimAdapter.skill_text(SimAdapter.pilot_skill(ship)), "Grows with experience")
		UiKit.fact(_pilot_box, "Wage", "%s per hour" % UiTheme.credits(int(ship.get(&"pilot_wage"))))
	if sim.has_method(&"dismiss_pilot"):
		_pilot_box.add_child(UiKit.button("Dismiss", func() -> void:
			_screen.report(SimAdapter.command(sim, &"dismiss_pilot", [ship.id]), "%s has no pilot now" % ship.name), &"", "The ship keeps waiting where it is"))


func _rename(new_name: String) -> void:
	_screen.report(SimAdapter.command(Game.sim, &"rename_ship", [_id, new_name]), "Renamed to %s" % new_name)
	_name.text = SimAdapter.ship_name(Game.sim, _id)
	_name.release_focus()
