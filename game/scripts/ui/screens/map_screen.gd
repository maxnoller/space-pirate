class_name MapScreen
extends GameScreen
## The map page: search and filters on the left, MapView in the middle, details and orders of the
## selection on the right.

const SEARCH_LIMIT := 60

var view := MapView.new()
var menu := PopupMenu.new()

var _search := LineEdit.new()
var _list := DataTable.new()
var _info: VBoxContainer
var _facts := LiveFacts.new()
var _orders: OrdersEditor
var _shown: Dictionary = {}
var _shown_count := -1
var _faction: OptionButton
var _ware: OptionButton
var _role: OptionButton
var _place_bar: PanelContainer
var _place_text: Label
var _place_confirm: Button
var _place_at: Dictionary = {}
var _actions: Array[Callable] = []
var _append := false


func _build() -> void:
	var row := UiKit.hbox(12)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(row)
	_build_left(UiKit.panel(row, 300, 8))
	var well := PanelContainer.new()
	well.theme_type_variation = UiTheme.WELL
	var frame := UiTheme.box(Color(0.0, 0.004, 0.008, 0.5), ScreenTheme.HAIRLINE, 3, 1.0)
	well.add_theme_stylebox_override("panel", frame)
	UiKit.expand(well)
	row.add_child(well)
	well.add_child(view)
	_build_view_buttons()
	_info = UiKit.scroll_panel(row, 292, 7)
	menu.index_pressed.connect(func(i: int) -> void: _actions[i].call())
	add_child(menu)
	view.picked.connect(func(_t: Dictionary) -> void: _show_info())
	view.context_requested.connect(_open_menu)
	view.placed.connect(_on_placed)


func _build_left(box: VBoxContainer) -> void:
	_search.placeholder_text = "Search ships, stations, sectors"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t: String) -> void: _fill_list())
	_search.text_submitted.connect(func(_t: String) -> void: _go_to_first())
	box.add_child(_search)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 5)
	box.add_child(grid)
	var factions: Array = [[&"", "All factions"]]
	for id: StringName in GameData.FACTIONS:
		factions.append([id, SimAdapter.faction_name(id)])
	_faction = UiKit.option(factions, func(id: StringName) -> void: _set_filter(&"filter_faction", id), "Show only one faction")
	var wares: Array = [[&"", "All wares"]]
	for id: StringName in GameData.WARES:
		wares.append([id, GameData.ware_name(id)])
	_ware = UiKit.option(wares, func(id: StringName) -> void: _set_filter(&"filter_ware", id),
		"Highlights stations that trade this ware and shows their price")
	var roles: Array = [[&"", "All ships"]]
	for ship_class: Dictionary in GameData.SHIP_CLASSES.values():
		if not roles.any(func(r: Array) -> bool: return r[0] == ship_class.role):
			roles.append([ship_class.role, SimAdapter.role_name(ship_class.role)])
	_role = UiKit.option(roles, func(id: StringName) -> void: _set_filter(&"filter_role", id), "Show only one kind of ship")
	for pair: Array in [["Faction", _faction], ["Ware", _ware], ["Ships", _role]]:
		grid.add_child(UiKit.label(pair[0], UiTheme.DIM))
		grid.add_child(pair[1])
	var toggles := UiKit.hbox(6)
	box.add_child(toggles)
	for pair: Array in [["Traffic", &"show_ships"], ["Stations", &"show_stations"], ["Fields", &"show_fields"]]:
		var check := CheckBox.new()
		check.text = pair[0]
		check.button_pressed = true
		check.add_theme_font_size_override("font_size", ScreenTheme.FONT_SMALL)
		check.toggled.connect(func(on: bool) -> void:
			view.set(pair[1], on)
			view.refresh())
		toggles.add_child(check)
	_list.setup([{title = "Name", width = 138, expand = 1.0}, {title = "Where", width = 114}])
	_list.empty_text = "Nothing found."
	_list.row_selected.connect(_on_list_picked)
	_list.row_activated.connect(_on_list_picked)
	box.add_child(_list)


func _build_view_buttons() -> void:
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	view.add_child(margin)
	view.keep_clear = Rect2(8, 8, 264, 36)
	var column := UiKit.vbox()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(column)
	var top := UiKit.hbox(6)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(top)
	top.add_child(UiKit.button("Galaxy", func() -> void: view.show_galaxy(), &"", "Show all sectors"))
	top.add_child(UiKit.button("My ship", func() -> void: _focus({ship = sim.player_ship_id}), &"", "Centre on yourself (Home)"))
	top.add_child(UiKit.button("Waypoint", func() -> void:
		if not manager.waypoint.is_empty():
			var place := view.waypoint_place()
			view.show_place(place.sector_id, place.pos), &"", "Centre on your waypoint"))
	column.add_child(_vertical_gap())
	_place_bar = PanelContainer.new()
	_place_bar.visible = false
	_place_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(_place_bar)
	var row := UiKit.hbox(12)
	_place_bar.add_child(row)
	_place_text = UiKit.label()
	row.add_child(_place_text)
	_place_confirm = UiKit.button("Build here", _confirm_place, UiTheme.PRIMARY)
	row.add_child(_place_confirm)
	row.add_child(UiKit.button("Cancel", _stop_placing))


static func _vertical_gap() -> Control:
	var c := UiKit.expand(Control.new())
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func first_focus() -> Control:
	return view


## args: {focus = {ship | station | sector, pos}, place_station = type, ware = id}
func _opened(args: Dictionary) -> void:
	var fresh := view.sim != sim
	view.setup(sim)
	view.waypoint = manager.waypoint
	if not manager.waypoint_set.is_connected(_on_waypoint):
		manager.waypoint_set.connect(_on_waypoint)
	manager.set_hint("Wheel  Zoom     Drag  Move     Right click  Orders     Shift  Several ships")
	if fresh or args.has("focus"):
		_when_sized(func() -> void:
			if fresh:
				view.show_galaxy(true)
				_focus({ship = sim.player_ship_id})
			if args.has("focus"):
				_focus(args.focus))
	if args.has("ware"):
		UiKit.select_option(_ware, args.ware)
		_set_filter(&"filter_ware", args.ware)
		_when_sized(func() -> void: view.show_galaxy())
	_stop_placing()
	if args.has("place_station"):
		view.placing = args.place_station
		_place_bar.visible = true
		_place_confirm.visible = false
		_place_text.text = "Click a place for the new %s" % GameData.STATION_TYPES[args.place_station].name
	_show_info()


## The first open happens before the containers have given the map its size.
func _when_sized(action: Callable) -> void:
	if view.size.x > 100.0:
		action.call()
	else:
		get_tree().process_frame.connect(func() -> void: action.call(), CONNECT_ONE_SHOT)


func _refresh() -> void:
	view.refresh()
	_facts.refresh()
	if _orders != null:
		_orders.refresh()
	_fill_list()
	if not view.selection.is_empty() and view.place_of(view.selection).is_empty():
		view.pick({})


func _on_waypoint(_sector: int, _pos: Vector3, _target: int) -> void:
	view.waypoint = manager.waypoint
	view.refresh()


func _set_filter(which: StringName, value: StringName) -> void:
	view.set(which, value)
	view.refresh()


func handle_cancel() -> bool:
	if view.placing != &"":
		_stop_placing()
		return true
	if not _search.text.is_empty():
		_search.clear()
		_fill_list()
		return true
	return false


# --- Finding things ------------------------------------------------------------------------

func _fill_list() -> void:
	var rows: Array[Dictionary] = []
	var needle := _search.text.strip_edges().to_lower()
	var mine: Array[Dictionary] = []
	var stations: Array[Dictionary] = []
	var others: Array[Dictionary] = []
	var sectors: Array[Dictionary] = []
	for ship: ShipState in sim.ships.values():
		var own := ship.owner == &"player"
		if (own and needle.is_empty()) or (not needle.is_empty() and others.size() < SEARCH_LIMIT and (needle in ship.name.to_lower() or needle in String(ship.def().name).to_lower())):
			(mine if own else others).append(_list_row("ship", ship.id, ship.name, SimAdapter.location(sim, ship), ship.owner))
	for station: StationState in sim.stations.values():
		var own := station.owner == &"player"
		if (own and needle.is_empty()) or (not needle.is_empty() and SimAdapter.sector_known(sim.sectors[station.sector_id])
				and (needle in station.name.to_lower() or needle in String(station.def().name).to_lower())):
			stations.append(_list_row("station", station.id, station.name, SimAdapter.sector_name(sim, station.sector_id), station.owner))
	for sector: SectorState in sim.sectors.values():
		if needle.is_empty() or needle in sector.name.to_lower():
			sectors.append(_list_row("sector", sector.id, sector.name, SimAdapter.security_name(sector.security), sector.owner))
	for group: Array in [["Your ships", mine], ["Your stations" if needle.is_empty() else "Stations", stations], ["Sectors", sectors], ["Ships", others]]:
		if not group[1].is_empty():
			rows.append({header = group[0]})
			rows.append_array(group[1])
	_list.set_rows(rows)


static func _list_row(kind: String, id: int, title: String, where: String, owner: StringName) -> Dictionary:
	return {key = "%s:%d" % [kind, id], cells = [[title, null, null, null, SimAdapter.faction_color(owner)], [where, null, UiTheme.TEXT_DIM]],
		tip = "%s\n%s" % [title, where]}


func _on_list_picked(key: Variant) -> void:
	var parts := String(key).split(":")
	_focus({parts[0]: int(parts[1])})


func _go_to_first() -> void:
	for row in _list._rows:
		if row.has("key"):
			_list.select(row.key)
			return


## Selects something and flies the view to it.
func _focus(what: Dictionary) -> void:
	for kind: String in ["ship", "station"]:
		if what.has(kind):
			var target := {kind = StringName(kind), id = int(what[kind])}
			var place := view.place_of(target)
			if not place.is_empty():
				view.pick(target)
				view.show_place(place.sector_id, place.pos)
			return
	if what.has("sector") and sim.sectors.has(what.sector):
		view.pick({kind = &"sector", id = what.sector})
		if what.has("pos"):
			view.show_place(what.sector, what.pos)
		else:
			view.show_sector(what.sector)


# --- Selection details -----------------------------------------------------------------------

func _show_info() -> void:
	var target := view.selection
	if target == _shown and view.selected_ships.size() == _shown_count and _info.get_child_count() > 0:
		return
	_shown = target.duplicate()
	_shown_count = view.selected_ships.size()
	_facts.clear()
	_orders = null
	UiKit.clear(_info)
	if view.selected_ships.size() > 1:
		_info_group()
		return
	match target.get("kind", &""):
		&"ship":
			_info_ship(target.id)
		&"station":
			_info_station(target.id)
		&"sector":
			_info_sector(sim.sectors[target.id])
		&"gate":
			_title("Gate to " + SimAdapter.sector_name(sim, target.to), SimAdapter.sector_name(sim, target.id))
			_info.add_child(UiKit.text("Fly through the ring to jump to %s." % SimAdapter.sector_name(sim, target.to)))
			_waypoint_button()
		&"field":
			var field := sim.sectors[target.id].resources[target.index]
			_title(GameData.ware_name(field.ware) + " field", SimAdapter.sector_name(sim, target.id))
			_facts.add(_info, "Size", func() -> String: return UiKit.distance(field.radius * 2.0) + " across")
			_facts.add(_info, "Left to mine", func() -> String: return UiKit.compact(field.amount) + " units")
			_info.add_child(UiKit.text("Select a mining ship of yours and right-click here to send it."))
			_waypoint_button()
		_:
			_title("Nothing selected", "")
			_info.add_child(UiKit.text("Click a ship, station or sector to see it here.\n\nSelect one of your ships, then right-click a place, station or ship to give orders. Hold Shift to queue an order after the current ones."))


func _title(content: String, sub: String, color := Color.TRANSPARENT) -> void:
	var head := UiKit.text(content, UiTheme.HEADING)
	_info.add_child(head)
	if not sub.is_empty():
		_info.add_child(UiKit.label(sub, UiTheme.DIM, color))


func _info_ship(id: int) -> void:
	var ship: ShipState = sim.ships[id]
	_title(ship.name, SimAdapter.faction_name(ship.owner), SimAdapter.faction_color(ship.owner))
	_info.add_child(HSeparator.new())
	_facts.add(_info, "Class", func() -> String: return "%s, %s" % [ship.def().name, SimAdapter.role_name(ship.def().role).to_lower()])
	_facts.add(_info, "Location", func() -> String: return SimAdapter.location(sim, ship))
	_facts.add(_info, "Hull", func() -> Array: return [UiKit.percent(ship.hull), UiKit.health_color(ship.hull)])
	_facts.add(_info, "Shield", func() -> String: return UiKit.percent(ship.shield))
	if id != sim.player_ship_id:
		UiKit.wrap(_facts.add(_info, "Doing", func() -> String: return SimAdapter.task_text(sim, ship)))
	var own := ship.owner == &"player"
	if own:
		_facts.add(_info, "Cargo", func() -> String: return "%s of %s m³" % [UiKit.num(GameData.cargo_volume(ship.cargo)), UiKit.num(ship.def().cargo)])
		var cargo := UiKit.text("", ScreenTheme.SMALL)
		_facts.bind(cargo, func() -> String: return SimAdapter.cargo_text(ship.cargo))
		_info.add_child(cargo)
		if id == sim.player_ship_id:
			_info.add_child(UiKit.text("This is you."))
		else:
			_info.add_child(HSeparator.new())
			_info.add_child(UiKit.section("Orders"))
			_orders = OrdersEditor.new()
			_orders.reported.connect(report)
			_info.add_child(_orders)
			_orders.set_ship(id)
			_info.add_child(UiKit.button("Open in fleet list", func() -> void: manager.open(&"company", {ship = id})))
	else:
		UiKit.wrap(_facts.add(_info, "Order", func() -> String: return SimAdapter.current_order_text(sim, ship)))
		_facts.add(_info, "Attitude to you", func() -> Array:
			return ["Hostile", UiTheme.bad()] if sim.is_hostile(ship.owner, &"player") else ["Peaceful", UiTheme.TEXT])
	if id != sim.player_ship_id:
		_waypoint_button()


func _info_group() -> void:
	_title("%d ships" % view.selected_ships.size(), "Right-click the map to order them all")
	for id in view.selected_ships:
		var ship: ShipState = sim.ships.get(id)
		if ship != null:
			_facts.add(_info, ship.name, func() -> String: return SimAdapter.current_order_text(sim, ship))


func _info_station(id: int) -> void:
	var station: StationState = sim.stations[id]
	_title(station.name, SimAdapter.faction_name(station.owner), SimAdapter.faction_color(station.owner))
	_info.add_child(HSeparator.new())
	_facts.add(_info, "Type", func() -> String: return station.def().name)
	_facts.add(_info, "Sector", func() -> String: return SimAdapter.sector_name(sim, station.sector_id))
	_facts.add(_info, "Distance", func() -> String: return _distance_to(station.sector_id, station.pos))
	_info.add_child(UiKit.button("Market and services", func() -> void: manager.open(&"station", {station = id}), &"",
		"You can look at prices from anywhere. Trading needs docking."))
	_waypoint_button()
	for side: Array in [["Sells", station.sells, "Your price when you buy here"], ["Buys", station.buys, "What the station pays you"]]:
		var wares: Array = station.capacity.keys().filter(side[1])
		if not wares.is_empty():
			_info.add_child(UiKit.section(side[0]))
			for ware: StringName in wares:
				_facts.add(_info, GameData.ware_name(ware), func() -> String:
					return "%s at %d Cr" % [UiKit.num(station.units(ware)), station.price(ware)], side[2])


func _info_sector(sector: SectorState) -> void:
	_title(sector.name, SimAdapter.faction_name(sector.owner), SimAdapter.faction_color(sector.owner))
	_info.add_child(HSeparator.new())
	_facts.add(_info, "Security", func() -> Array: return [SimAdapter.security_name(sector.security), SimAdapter.security_color(sector.security)],
		"How quickly patrols deal with pirates here")
	if not SimAdapter.sector_known(sector):
		_info.add_child(UiKit.text("You have not been here yet. Fly there to see its stations."))
	else:
		_facts.add(_info, "Stations", func() -> String: return str(sim.stations_in_sector(sector.id).size()))
		_facts.add(_info, "Ships", func() -> String: return str(sim.ships_in_sector(sector.id).size()))
	UiKit.wrap(_facts.add(_info, "Gates to", func() -> String:
		return ", ".join(sector.gates.map(func(g: Dictionary) -> String: return SimAdapter.sector_name(sim, g.to)))))
	_facts.add(_info, "Fields", func() -> String:
		return ", ".join(sector.resources.map(func(f: Dictionary) -> String: return GameData.ware_name(f.ware))) if not sector.resources.is_empty() else "None")
	_facts.add(_info, "Distance", func() -> String: return _distance_to(sector.id, Vector3.ZERO))
	_info.add_child(UiKit.button("Zoom in", func() -> void: view.show_sector(sector.id)))


func _distance_to(sector_id: int, pos: Vector3) -> String:
	var me := sim.player_ship()
	if me == null:
		return "Unknown"
	if me.sector_id == sector_id:
		return UiKit.distance(me.pos.distance_to(pos))
	var hops := SimAdapter.jumps(sim, me.sector_id, sector_id)
	return SimAdapter.jumps_text(hops) if hops >= 0 else "No route"


func _waypoint_button() -> void:
	_info.add_child(UiKit.button("Set waypoint", func() -> void: _waypoint_to(view.selection), &"", "Shows the way there in flight"))


func _waypoint_to(target: Dictionary) -> void:
	var place := view.place_of(target)
	if not place.is_empty():
		manager.set_waypoint(place.sector_id, place.pos, target.id if target.kind in [&"ship", &"station"] else -1)
		manager.notify("Waypoint set")


# --- Right click ----------------------------------------------------------------------------------

## Own ships that would follow an order given now.
func _crew() -> Array[int]:
	var out: Array[int] = []
	for id in view.selected_ships:
		if id != sim.player_ship_id and sim.ships.has(id):
			out.append(id)
	return out


func _open_menu(target: Dictionary, sector_id: int, pos: Vector3, at: Vector2) -> void:
	build_menu(target, sector_id, pos, Input.is_key_pressed(KEY_SHIFT))
	menu.reset_size()
	menu.position = Vector2i(at)
	menu.popup()


## Fills the context menu. Split from showing it so tests can use the real entries.
func build_menu(target: Dictionary, sector_id: int, pos: Vector3, append := false) -> void:
	menu.clear()
	_actions.clear()
	_append = append
	var kind: StringName = target.get("kind", &"")
	var crew := _crew()
	var where := SimAdapter.sector_name(sim, sector_id)
	if not crew.is_empty():
		var who := SimAdapter.ship_name(sim, crew[0]) if crew.size() == 1 else "%d ships" % crew.size()
		_menu_title(who + (", after the current orders" if append else ""))
		var first: ShipState = sim.ships[crew[0]]
		match kind:
			&"station":
				var station := sim.stations[target.id]
				_menu_order("Dock at %s" % station.name, {type = &"dock", station = target.id})
				if crew.size() == 1:
					for haul in SimAdapter.hauls_from(sim, station, first):
						_menu_order("Haul %d %s to %s  (+%s)" % [haul.amount, GameData.ware_name(haul.ware), haul.to.name, UiTheme.credits(haul.profit)],
							{type = &"trade", ware = haul.ware, amount = haul.amount, from = station.id, to = haul.to.id})
			&"ship":
				var other: ShipState = sim.ships[target.id]
				if other.owner != &"player":
					_menu_order("Attack %s" % other.name, {type = &"attack", ship = other.id})
				if not target.id in crew:
					_menu_order("Escort %s" % other.name, {type = &"escort", ship = other.id})
			&"field":
				var field := sim.sectors[target.id].resources[target.index]
				_menu_order("Mine %s here" % GameData.ware_name(field.ware), {type = &"mine", sector = target.id, ware = field.ware})
		if kind != &"station":
			_menu_order("Fly here", {type = &"move", sector = sector_id, pos = pos})
		_menu_order("Patrol %s" % where, {type = &"patrol", sector = sector_id})
		_menu_order("Trade automatically", {type = &"auto_trade"})
		_menu_order("Hold position", {type = &"hold"})
	_menu_title("You")
	var place := view.place_of(target) if kind in [&"ship", &"station", &"gate", &"field"] else {sector_id = sector_id, pos = pos}
	var target_id: int = target.id if kind in [&"ship", &"station"] else -1
	_menu_item("Set waypoint here", func() -> void:
		manager.set_waypoint(place.sector_id, place.pos, target_id)
		manager.notify("Waypoint set in %s" % SimAdapter.sector_name(sim, place.sector_id)))
	if not manager.waypoint.is_empty():
		_menu_item("Clear waypoint", manager.clear_waypoint)
	if kind == &"station":
		_menu_item("Market and services", func() -> void: manager.open(&"station", {station = target.id}))


func _menu_title(content: String) -> void:
	menu.add_separator(content)
	_actions.append(Callable())


func _menu_item(content: String, action: Callable) -> void:
	menu.add_item(content)
	_actions.append(action)


func _menu_order(content: String, order: Dictionary) -> void:
	var append := _append
	_menu_item(content, func() -> void: _command(order, append))


func _command(order: Dictionary, append: bool) -> void:
	var failed := ""
	var done := 0
	for id in _crew():
		if order.get("ship", -1) == id:
			continue
		var error := SimAdapter.give_order(sim, id, order.duplicate(true), append)
		if error.is_empty():
			done += 1
		else:
			failed = "%s: %s" % [SimAdapter.ship_name(sim, id), error]
	report(failed, "%s: %s" % [SimAdapter.ship_name(sim, _crew()[0]) if done == 1 else "%d ships" % done, SimAdapter.order_text(sim, order)])
	view.refresh()


# --- Placing a station -------------------------------------------------------------------------

func _on_placed(sector_id: int, pos: Vector3) -> void:
	_place_at = {sector_id = sector_id, pos = pos}
	var problem := SimAdapter.can_build_at(sim, view.placing, sector_id, pos)
	_place_text.text = problem if not problem.is_empty() else "%s in %s" % [GameData.STATION_TYPES[view.placing].name, SimAdapter.sector_name(sim, sector_id)]
	_place_confirm.visible = true
	_place_confirm.disabled = not problem.is_empty()
	view.placed_at = _place_at


func _confirm_place() -> void:
	var type := view.placing
	if report(sim.build_station(type, _place_at.sector_id, _place_at.pos), "%s ordered in %s" % [GameData.STATION_TYPES[type].name,
			SimAdapter.sector_name(sim, _place_at.sector_id)]):
		_stop_placing()
		manager.open(&"company", {page = &"stations"})


func _stop_placing() -> void:
	view.placing = &""
	view.placed_at = {}
	_place_bar.visible = false
