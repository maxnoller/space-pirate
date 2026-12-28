class_name YardPanel
extends HBoxContainer
## The shipyard: which ships are for sale, how they compare with one you own, and buying one.

var table := DataTable.new()
var buy_button: Button

var _screen: StationScreen
var _class: StringName = &""
var _compare := ShipCompare.new()
var _with: OptionButton
var _name: Label
var _role: Label
var _price: Label
var _after: Label
var _reason: Label


func _init(screen: StationScreen) -> void:
	_screen = screen
	add_theme_constant_override("separation", 12)
	var left := UiKit.panel(self, 0, 10)
	UiKit.expand(left.get_parent())
	left.add_child(UiKit.section("Ships for sale"))
	table.setup([{title = "Class", width = 100, expand = 1.0}, {title = "Role", width = 80, expand = 0.6},
		{title = "Size", width = 48, tip = "S fighters and couriers, M workhorses, L big haulers and warships"},
		{title = "Price", width = 100, right = true}, {title = "Hull", width = 66, right = true}, {title = "Shield", width = 66, right = true},
		{title = "Hold m³", width = 76, right = true}, {title = "Speed m/s", width = 84, right = true}, {title = "Available", width = 130, expand = 1.0}], 3)
	table.empty_text = "This station does not sell ships."
	table.row_selected.connect(func(key: Variant) -> void:
		_class = key
		refresh())
	left.add_child(table)
	var right := UiKit.side(UiKit.panel(self, 340, 8))
	_name = UiKit.label("", UiTheme.HEADING)
	_role = UiKit.label("", UiTheme.DIM)
	right.add_child(_name)
	right.add_child(_role)
	var row := UiKit.hbox(8)
	right.add_child(row)
	row.add_child(UiKit.label("Compare with", UiTheme.DIM))
	_with = UiKit.option([], func(_id: Variant) -> void: refresh())
	row.add_child(_with)
	right.add_child(_compare)
	var stretch := Control.new()
	stretch.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(stretch)
	right.add_child(HSeparator.new())
	_price = UiKit.fact(right, "Price")
	_price.theme_type_variation = UiTheme.HEADING
	_after = UiKit.fact(right, "Credits after")
	_reason = UiKit.text("", ScreenTheme.SMALL)
	right.add_child(_reason)
	buy_button = UiKit.button("Buy", _buy, UiTheme.PRIMARY)
	right.add_child(buy_button)


func station_changed() -> void:
	_class = &""


func refresh() -> void:
	var sim := Game.sim
	var offers := SimAdapter.ships_for_sale(sim, _screen.station)
	var rows: Array[Dictionary] = []
	var chosen := {}
	for offer in offers:
		var def: Dictionary = GameData.SHIP_CLASSES[offer.ship_class]
		var ready: bool = offer.get("available", true)
		rows.append({key = offer.ship_class, dim = not ready, tip = offer.get("reason", ""), cells = [def.name, SimAdapter.role_name(def.role), [def.size, ["S", "M", "L", "XL"].find(def.size)],
			[UiKit.num(offer.price), offer.price, UiTheme.TEXT if offer.price <= sim.credits else UiTheme.TEXT_DIM], [UiKit.num(def.hull), def.hull], [UiKit.num(def.shield), def.shield],
			[UiKit.num(def.cargo), def.cargo], [UiKit.num(def.travel_speed), def.travel_speed], "Now" if ready else offer.get("reason", "Not now")]})
		if offer.ship_class == _class or chosen.is_empty():
			chosen = offer
	table.set_rows(rows)
	var own: Array = [[&"", "Nothing"]]
	for ship in sim.ships_of(&"player"):
		if not own.any(func(o: Array) -> bool: return o[0] == ship.ship_class):
			own.append([ship.ship_class, "Your %s" % ship.def().name])
	UiKit.set_options(_with, own)
	if _class == &"" and own.size() > 1:
		_with.select(1)
	if chosen.is_empty():
		buy_button.disabled = true
		return
	_class = chosen.ship_class
	table.select_silent(_class)
	var def: Dictionary = GameData.SHIP_CLASSES[_class]
	_name.text = def.name
	_role.text = "%s, size %s" % [SimAdapter.role_name(def.role), def.size]
	_compare.show_class(_class, _with.get_selected_metadata())
	_price.text = UiTheme.credits(chosen.price)
	_after.text = UiTheme.credits(sim.credits - int(chosen.price))
	var why := ""
	if not _screen.is_docked_here():
		why = "Dock here to buy ships."
	elif not chosen.get("available", true):
		why = chosen.get("reason", "Not available now")
	elif chosen.price > sim.credits:
		why = "You need %s more." % UiTheme.credits(int(chosen.price) - sim.credits)
	_reason.text = why if not why.is_empty() else "The ship waits here in the docks. It needs a pilot before it takes orders."
	buy_button.disabled = not why.is_empty()
	buy_button.text = "Buy %s" % def.name


func _buy() -> void:
	_screen.report(Game.sim.buy_ship(_screen.station_id, _class), "%s bought. Hire a pilot under Repair and pilots, or fly it yourself" % GameData.SHIP_CLASSES[_class].name)
