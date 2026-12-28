class_name HangarPanel
extends HBoxContainer
## The player's ships docked at this station: change ship, move cargo between them, sell one.

var ships := DataTable.new()
var cargo := DataTable.new()
var amount := HSlider.new()
var move_button: Button

var _screen: StationScreen
var _ship_id := -1
var _ware: StringName = &""
var _to: OptionButton
var _name: Label
var _hint: Label
var _transfer := UiKit.vbox(8)
var _amount_text: Label
var _fly: Button
var _sell: Button
var _details: Button
var _sell_armed := false


func _init(screen: StationScreen) -> void:
	_screen = screen
	add_theme_constant_override("separation", 12)
	var left := UiKit.panel(self, 0, 10)
	UiKit.expand(left.get_parent())
	left.add_child(UiKit.section("Your ships docked here"))
	ships.setup([{title = "Ship", width = 150, expand = 1.2}, {title = "Class", width = 90, expand = 0.6}, {title = "Pilot", width = 110, expand = 0.8},
		{title = "Hull", width = 60, right = true}, {title = "Hold used", width = 90, right = true}, {title = "Orders", width = 150, expand = 1.4}])
	ships.empty_text = "None of your ships is docked here."
	ships.row_selected.connect(func(key: Variant) -> void:
		_ship_id = key
		_ware = &""
		_sell_armed = false
		refresh())
	left.add_child(ships)

	var right := UiKit.side(UiKit.panel(self, 340, 8))
	_name = UiKit.label("", UiTheme.HEADING)
	right.add_child(_name)
	var buttons := UiKit.hbox(8)
	right.add_child(buttons)
	_fly = UiKit.button("Fly this ship", _switch, UiTheme.PRIMARY, "You take the controls. Your old ship stays docked here.")
	buttons.add_child(_fly)
	_details = UiKit.button("Orders and pilot", func() -> void: _screen.manager.open(&"company", {ship = _ship_id}))
	buttons.add_child(_details)
	_sell = UiKit.button("Sell ship", _sell_ship, UiTheme.DANGER)
	right.add_child(_sell)
	right.add_child(HSeparator.new())
	right.add_child(UiKit.section("Cargo"))
	cargo.setup([{title = "Ware", width = 120, expand = 1.0}, {title = "Units", width = 70, right = true}, {title = "Space", width = 80, right = true}])
	cargo.empty_text = "The hold is empty."
	cargo.row_selected.connect(func(key: Variant) -> void:
		_ware = key
		amount.value = 0
		refresh())
	right.add_child(cargo)
	right.add_child(_transfer)
	var row := UiKit.hbox(8)
	_transfer.add_child(row)
	row.add_child(UiKit.label("To", UiTheme.DIM))
	_to = UiKit.option([], func(_id: Variant) -> void: refresh())
	row.add_child(_to)
	_amount_text = UiKit.label("")
	_transfer.add_child(_amount_text)
	amount.step = 1
	amount.value_changed.connect(func(_v: float) -> void: _update_amount())
	_transfer.add_child(amount)
	move_button = UiKit.button("Move", _move)
	_transfer.add_child(move_button)
	_hint = UiKit.text("", ScreenTheme.SMALL)
	right.add_child(_hint)


func station_changed() -> void:
	_ship_id = -1
	_ware = &""


func refresh() -> void:
	var sim := Game.sim
	var here := SimAdapter.own_ships_at(sim, _screen.station_id)
	var rows: Array[Dictionary] = []
	for ship in here:
		var used := GameData.cargo_volume(ship.cargo)
		rows.append({key = ship.id, cells = [ship.name, ship.def().name, "You" if ship.id == sim.player_ship_id else ship.pilot_name if not ship.pilot_name.is_empty() else ["None", "", UiTheme.warn()],
			[UiKit.percent(ship.hull), ship.hull, UiKit.health_color(ship.hull)], [UiKit.percent(used / float(ship.def().cargo)), used, null, used / float(ship.def().cargo)],
			SimAdapter.current_order_text(sim, ship)]})
	ships.set_rows(rows)
	if not ships.has_key(_ship_id):
		_ship_id = here[0].id if not here.is_empty() else -1
	ships.select_silent(_ship_id)
	var ship: ShipState = sim.ships.get(_ship_id)
	_name.text = ship.name if ship != null else "No ship here"
	var others: Array = []
	var cargo_rows: Array[Dictionary] = []
	if ship != null:
		for other in here:
			if other != ship:
				others.append([other.id, "%s (%s m³ free)" % [other.name, UiKit.num(other.cargo_free())]])
		for ware: StringName in ship.cargo:
			var volume := float(GameData.WARES[ware].volume) * int(ship.cargo[ware])
			cargo_rows.append({key = ware, cells = [GameData.ware_name(ware), [UiKit.num(ship.cargo[ware]), ship.cargo[ware]], ["%s m³" % UiKit.num(volume), volume]]})
	UiKit.set_options(_to, others)
	_transfer.visible = not others.is_empty()
	cargo.set_rows(cargo_rows)
	if not cargo.has_key(_ware):
		_ware = ship.cargo.keys()[0] if ship != null and not ship.cargo.is_empty() else &""
	cargo.select_silent(_ware)
	var mine := ship != null and ship.id == sim.player_ship_id
	var can_switch := SimAdapter.has(sim, &"switch_ship")
	_fly.disabled = ship == null or mine or not can_switch or not _screen.is_docked_here()
	_fly.text = "You fly this one" if mine else "Fly this ship"
	_fly.tooltip_text = SimAdapter.MISSING if not can_switch else "You take the controls. Your old ship stays docked here."
	_details.disabled = ship == null
	var can_sell := SimAdapter.is_shipyard(_screen.station) and SimAdapter.has(sim, &"sell_ship")
	_sell.visible = can_sell
	_sell.disabled = ship == null or mine
	if ship != null and can_sell:
		_sell.text = ("Really sell for %s?" if _sell_armed else "Sell ship for %s") % UiTheme.credits(SimAdapter.ask(sim, &"resale_value", [_ship_id], 0))
	_hint.text = "Dock a second ship here to move cargo between them." if others.is_empty() else "" if SimAdapter.has(sim, &"transfer_cargo") else SimAdapter.MISSING
	_update_amount()


func _update_amount() -> void:
	var sim := Game.sim
	var ship: ShipState = sim.ships.get(_ship_id)
	var to: ShipState = sim.ships.get(_to.get_selected_metadata()) if _to.selected >= 0 else null
	var most := 0
	if ship != null and to != null and _ware != &"":
		most = mini(int(ship.cargo.get(_ware, 0)), int(to.cargo_free() / float(GameData.WARES[_ware].volume)))
	amount.max_value = maxi(most, 1)
	amount.editable = most > 0
	var n := mini(int(amount.value), most)
	_amount_text.text = "%s of up to %s" % [UiKit.num(n), UiKit.num(most)]
	move_button.disabled = n <= 0 or not SimAdapter.has(sim, &"transfer_cargo")
	move_button.text = "Move %s %s" % [UiKit.num(n), GameData.ware_name(_ware)] if n > 0 else "Move"


func _move() -> void:
	var n := int(amount.value)
	var to: int = _to.get_selected_metadata()
	amount.value = 0
	_screen.report(SimAdapter.command(Game.sim, &"transfer_cargo", [_ship_id, to, _ware, n]),
		"Moved %d %s to %s" % [n, GameData.ware_name(_ware), SimAdapter.ship_name(Game.sim, to)])


func _switch() -> void:
	_screen.report(SimAdapter.command(Game.sim, &"switch_ship", [_ship_id]), "You are now flying %s" % SimAdapter.ship_name(Game.sim, _ship_id))


## Selling cannot be undone, so the button asks once more on itself.
func _sell_ship() -> void:
	if not _sell_armed:
		_sell_armed = true
		refresh()
		return
	_sell_armed = false
	var ship_name := SimAdapter.ship_name(Game.sim, _ship_id)
	_screen.report(SimAdapter.command(Game.sim, &"sell_ship", [_ship_id]), "%s sold" % ship_name)
