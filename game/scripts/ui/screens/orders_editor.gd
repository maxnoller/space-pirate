class_name OrdersEditor
extends VBoxContainer
## The order list of one own ship: what it does now and next, with buttons to reorder and remove,
## and a small form to add an order without using the map.

signal reported(error: String, success: String)

const TYPES: Array[Array] = [
	[&"auto_trade", "Trade automatically", "Looks for profitable trades on its own"],
	[&"trade", "Trade run", "Buy one ware at one station and sell it at another"],
	[&"supply", "Supply station", "Keep bringing one of your stations what it needs"],
	[&"mine", "Mine", "Fill the hold with a raw material and sell it"],
	[&"dock", "Dock", "Fly to a station and wait there"],
	[&"patrol", "Patrol", "Guard a sector against pirates"],
	[&"escort", "Escort", "Stay close to another ship and defend it"],
	[&"move", "Fly to sector", "Fly to the middle of a sector. Use the map for exact places."],
	[&"hold", "Hold position", "Stay where it is"],
]

var ship_id := -1
var _list := UiKit.vbox(2)
var _form := UiKit.vbox(6)
var _type: OptionButton
var _sector: OptionButton
var _ware: OptionButton
var _from: OptionButton
var _to: OptionButton
var _ship: OptionButton
var _amount := SpinBox.new()
var _rows := {}
var _shown: Array[Dictionary] = []
var _shown_for := -2


func _init() -> void:
	add_theme_constant_override("separation", 10)
	add_child(_list)
	add_child(_form)
	_build_form()


func _build_form() -> void:
	var types: Array = []
	for t in TYPES:
		types.append([t[0], t[1]])
	_form.add_child(HSeparator.new())
	_form.add_child(UiKit.section("Add an order"))
	_type = UiKit.option(types, func(_id: Variant) -> void: _update_form())
	_form.add_child(_type)
	_sector = _field("Sector", &"sector")
	_ware = _field("Ware", &"ware")
	_from = _field("Buy at", &"from")
	_to = _field("Station", &"to")
	_ship = _field("Ship", &"ship")
	_ware.item_selected.connect(func(_i: int) -> void: _update_form())
	_amount.min_value = 1
	_amount.max_value = 10000
	_amount.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_add_row("Amount", &"amount", _amount)
	var buttons := UiKit.hbox()
	_form.add_child(buttons)
	buttons.add_child(UiKit.button("Do this now", _submit.bind(false), &"", "Replaces all current orders"))
	buttons.add_child(UiKit.button("Add to the end", _submit.bind(true), &"", "Starts after the orders above are done"))


func _field(caption: String, id: StringName) -> OptionButton:
	var o := UiKit.option([], func(_v: Variant) -> void: pass)
	_add_row(caption, id, o)
	return o


func _add_row(caption: String, id: StringName, control: Control) -> void:
	var row := UiKit.hbox()
	var l := UiKit.label(caption, UiTheme.DIM)
	l.custom_minimum_size.x = 64
	row.add_child(l)
	row.add_child(control)
	_form.add_child(row)
	_rows[id] = row


func set_ship(id: int) -> void:
	if id == ship_id:
		return
	ship_id = id
	_update_form()
	refresh()


func refresh() -> void:
	var sim := Game.sim
	var ship: ShipState = sim.ships.get(ship_id) if sim != null else null
	if ship == null:
		UiKit.clear(_list)
		_shown_for = -2
		return
	if _shown_for == ship_id and _shown == ship.orders:
		return
	_shown_for = ship_id
	_shown = ship.orders.duplicate(true)
	UiKit.clear(_list)
	if ship.orders.is_empty():
		_list.add_child(UiKit.text("You fly this ship yourself." if ship_id == sim.player_ship_id else "No orders. The ship waits where it is."))
	for i in ship.orders.size():
		var row := UiKit.hbox(4)
		var number := UiKit.label("%d" % (i + 1), UiTheme.DIM)
		number.custom_minimum_size.x = 18
		row.add_child(number)
		row.add_child(UiKit.text(SimAdapter.order_text(sim, ship.orders[i]), &""))
		if ship.orders.size() > 1:
			var up := UiKit.button("▲", _move.bind(i, -1), UiTheme.FLAT, "Do this earlier")
			up.disabled = i == 0
			row.add_child(up)
		row.add_child(UiKit.button("✕", _remove.bind(i), UiTheme.FLAT, "Remove this order"))
		_list.add_child(row)


func _update_form() -> void:
	var sim := Game.sim
	var ship: ShipState = sim.ships.get(ship_id)
	if ship == null:
		return
	var type: StringName = _type.get_selected_metadata()
	var shown: Array = {&"trade": [&"ware", &"from", &"to", &"amount"], &"mine": [&"sector", &"ware"], &"dock": [&"to"], &"supply": [&"to"],
		&"patrol": [&"sector"], &"move": [&"sector"], &"escort": [&"ship"]}.get(type, [])
	for id: StringName in _rows:
		_rows[id].visible = id in shown
	_type.tooltip_text = TYPES.filter(func(t: Array) -> bool: return t[0] == type)[0][2]
	var wares: Array = []
	for ware: StringName in GameData.WARES:
		if type != &"mine" or _is_mineable(sim, ware):
			wares.append([ware, GameData.ware_name(ware)])
	UiKit.set_options(_ware, wares)
	var ware: StringName = _ware.get_selected_metadata() if _ware.selected >= 0 else &""
	var sectors: Array = []
	for sector: SectorState in sim.sectors.values():
		if type != &"mine" or sector.resources.any(func(f: Dictionary) -> bool: return f.ware == ware):
			sectors.append([sector.id, sector.name])
	UiKit.set_options(_sector, sectors)
	var from: Array = []
	var to: Array = []
	for station: StationState in sim.stations.values():
		if SimAdapter.is_hostile_station(sim, station) or not SimAdapter.sector_known(sim.sectors[station.sector_id]):
			continue
		if (type != &"trade" or station.buys(ware)) and (type != &"supply" or station.owner == &"player"):
			to.append([station.id, _station_label(sim, station, ware if type == &"trade" else &"")])
		if station.sells(ware):
			from.append([station.id, _station_label(sim, station, ware)])
	UiKit.set_options(_from, from)
	UiKit.set_options(_to, to)
	var ships: Array = []
	for other in sim.ships_of(&"player"):
		if other.id != ship_id:
			ships.append([other.id, other.name])
	UiKit.set_options(_ship, ships)
	if ware != &"":
		_amount.max_value = maxi(int(float(ship.def().cargo) / float(GameData.WARES[ware].volume)), 1)
		_amount.value = _amount.max_value


static func _station_label(sim: GalaxySim, station: StationState, ware: StringName) -> String:
	var where := SimAdapter.sector_name(sim, station.sector_id)
	return "%s, %s" % [station.name, where] if ware == &"" else "%d Cr  %s, %s" % [station.price(ware), station.name, where]


static func _is_mineable(sim: GalaxySim, ware: StringName) -> bool:
	for sector: SectorState in sim.sectors.values():
		for field in sector.resources:
			if field.ware == ware:
				return true
	return false


## The order described by the form, {} if something is missing.
func form_order() -> Dictionary:
	var type: StringName = _type.get_selected_metadata()
	var order := {type = type}
	match type:
		&"trade":
			if _from.selected < 0 or _to.selected < 0:
				return {}
			order.merge({ware = _ware.get_selected_metadata(), amount = int(_amount.value), from = _from.get_selected_metadata(),
				to = _to.get_selected_metadata()})
		&"mine":
			if _sector.selected < 0 or _ware.selected < 0:
				return {}
			order.merge({sector = _sector.get_selected_metadata(), ware = _ware.get_selected_metadata()})
		&"dock", &"supply":
			if _to.selected < 0:
				return {}
			order.station = _to.get_selected_metadata()
		&"patrol", &"move":
			order.sector = _sector.get_selected_metadata()
			if type == &"move":
				order.pos = Vector3.ZERO
		&"escort":
			if _ship.selected < 0:
				return {}
			order.ship = _ship.get_selected_metadata()
	return order


func _submit(append: bool) -> void:
	var order := form_order()
	if order.is_empty():
		reported.emit("Nothing to choose for this order right now", "")
		return
	var error := SimAdapter.give_order(Game.sim, ship_id, order, append)
	reported.emit(error, "%s: %s" % [SimAdapter.ship_name(Game.sim, ship_id), SimAdapter.order_text(Game.sim, order)])
	refresh()


func _move(index: int, step: int) -> void:
	var orders: Array[Dictionary] = _shown.duplicate(true)
	var order: Dictionary = orders.pop_at(index)
	orders.insert(index + step, order)
	_apply(orders, "Order moved")


func _remove(index: int) -> void:
	var orders: Array[Dictionary] = _shown.duplicate(true)
	orders.remove_at(index)
	_apply(orders, "Order removed")


func _apply(orders: Array[Dictionary], success: String) -> void:
	reported.emit(Game.sim.set_orders(ship_id, orders), success)
	refresh()
