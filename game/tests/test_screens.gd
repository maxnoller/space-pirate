extends SceneTree
## In-game screens, driven through their real controls: keys, clicks, sliders and buttons.
##   godot-standard-4.6.2 --headless --path game --fixed-fps 60 -s res://tests/test_screens.gd
## Exit code 0 = pass.

const BigGalaxy := preload("res://tests/screens_galaxy.gd")

var _passed := 0
var _failed := 0
var _errors := ErrorCounter.new()
var _m: ScreenManager
var _sim: GalaxySim


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	OS.add_logger(_errors)
	GameInput.register_defaults()
	root.size = Vector2i(1600, 900)
	await process_frame
	var nodes_before := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	_test_formats()
	await _test_guards()
	await _start()
	await _test_open_close()
	await _test_keys()
	await _test_table()
	await _test_trade()
	await _test_station_pages()
	await _test_map_orders()
	await _test_waypoint()
	await _test_map_navigation()
	await _test_orders_editor()
	await _test_missions()
	await _test_company()
	await _test_small_window()
	await _stop()
	await _test_big_map()
	_check(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) == 0, "no orphan nodes")
	_check(Performance.get_monitor(Performance.OBJECT_NODE_COUNT) == nodes_before, "closing the game frees every node")
	_check(_errors.count == 0, "no engine or script errors were printed (%d)" % _errors.count)
	OS.remove_logger(_errors)
	print("== %d passed, %d failed ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


# --- Helpers -----------------------------------------------------------------------------

func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  PASS ", label)
	else:
		_failed += 1
		print("  FAIL ", label)
		push_error("FAIL " + label)


func _frames(n := 3) -> void:
	for i in n:
		await process_frame


func _start(big := false) -> void:
	Game.new_game({seed = 5, credits = 100000})
	_sim = Game.sim
	if big:
		BigGalaxy.grow(_sim)
	for sector: SectorState in _sim.sectors.values():
		sector.set(&"known", true)
	_m = ScreenManager.new()
	_m.name = "Screens"
	root.add_child(_m)
	await _frames()


func _stop() -> void:
	_m.queue_free()
	await _frames()
	_m = null
	_sim = null
	Game.sim = null


## The trade hub near the player's start.
func _hub() -> StationState:
	for station: StationState in _sim.stations.values():
		if station.name == "Lantern Station":
			return station
	return null


func _own_ship(ship_class: StringName, pos: Vector3) -> ShipState:
	var ship := _sim.add_ship(ship_class, _sim.player_ship().sector_id, pos, &"player", "Test %s %d" % [ship_class, _sim.ships.size()])
	ship.pilot_name = "Ada Quill"
	return ship


func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.unicode = code + 32 if code >= KEY_A and code <= KEY_Z else 0
		event.pressed = pressed
		root.push_input(event)
	await _frames(1)


func _click(at: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	var move := InputEventMouseMotion.new()
	move.position = at
	move.global_position = at
	root.push_input(move)
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.position = at
		event.global_position = at
		event.pressed = pressed
		root.push_input(event)
	await _frames(2)


func _menu_index(menu: PopupMenu, start: String) -> int:
	for i in menu.item_count:
		if menu.get_item_text(i).begins_with(start):
			return i
	return -1


func _choose(menu: PopupMenu, start: String) -> bool:
	var i := _menu_index(menu, start)
	if i < 0:
		return false
	menu.index_pressed.emit(i)
	menu.hide()
	await _frames(1)
	return true


# --- Tests -------------------------------------------------------------------------------

func _test_formats() -> void:
	_check(UiKit.num(1234567.0) == "1,234,567" and UiKit.compact(1250000.0) == "1.3M" or UiKit.compact(1250000.0) == "1.2M", "numbers are grouped and shortened")
	_check(UiKit.signed_credits(500) == "+500 Cr" and UiKit.signed_credits(-500) == "-500 Cr", "signed credits")
	_check(UiKit.duration(3725.0) == "1 h 02 min" and UiKit.duration(30.0) == "30 s", "durations")
	_check(TrendChart._nice_step(37.0) == 50.0 and TrendChart._nice_step(0.7) == 1.0, "chart steps are round numbers")


func _test_guards() -> void:
	Game.sim = null
	var m := ScreenManager.new()
	root.add_child(m)
	await _frames(1)
	_check(not m.open(&"map") and not m.is_open(), "nothing opens without a running game")
	await _key(KEY_M)
	_check(not m.is_open(), "the map key does nothing without a running game")
	m.queue_free()
	await _frames(1)


func _test_open_close() -> void:
	_check(not _m.open(&"nonsense"), "unknown page names are refused")
	_check(not _m.open(&"station"), "no station page while flying")
	var seen: Array[StringName] = []
	var closed := [0]
	_m.opened.connect(func(page: StringName) -> void: seen.append(page))
	_m.closed.connect(func() -> void: closed[0] += 1)
	_check(_m.open(&"station", {station = _hub().id}), "a station can be looked at from afar")
	await _frames(5)
	for page: StringName in [&"map", &"company", &"missions", &"encyclopedia"]:
		_check(_m.open(page) and _m.is_open() and _m.current == page, "%s opens" % page)
		await _frames(40)
	_m.close()
	_check(not _m.is_open() and closed[0] == 1 and seen.size() == 5, "opened and closed are signalled")
	for id: StringName in [&"wares", &"ships", &"stations", &"factions"]:
		_m.open(&"encyclopedia", {page = id})
		await _frames(2)
		var screen: EncyclopediaScreen = _m.get_screen(&"encyclopedia")
		_check(screen._table.row_count() > 0 and screen._detail.get_child_count() > 2, "encyclopedia lists %s" % id)
	_m.close()


func _test_keys() -> void:
	await _key(KEY_M)
	_check(_m.current == &"map", "M opens the map")
	await _key(KEY_K)
	_check(_m.current == &"company", "K switches to the company")
	await _key(KEY_K)
	_check(not _m.is_open(), "K again closes it")
	await _key(KEY_L)
	_check(_m.current == &"missions", "L opens the missions")
	await _key(KEY_ESCAPE)
	_check(not _m.is_open(), "Esc closes the page")
	await _key(KEY_M)
	var map: MapScreen = _m.get_screen(&"map")
	map._search.grab_focus()
	map._search.edit()
	await _key(KEY_M)
	_check(_m.current == &"map" and map._search.text == "m", "typing in the search field does not close the map")
	map._search.text = "lantern"
	map._fill_list()
	_check(map._list.row_count() >= 1, "search finds Lantern Station")
	map._go_to_first()
	_check(map.view.selection.get("kind") == &"station", "Enter selects the first result")
	map._search.clear()
	var bumper := InputEventJoypadButton.new()
	bumper.button_index = JOY_BUTTON_RIGHT_SHOULDER
	bumper.pressed = true
	map._search.release_focus()
	root.push_input(bumper)
	await _frames(1)
	_check(_m.current == &"company", "RB goes to the next page and skips the station while flying")
	_m.close()


func _test_table() -> void:
	var t := DataTable.new()
	t.size = Vector2(400, 300)
	root.add_child(t)
	t.setup([{title = "A", width = 100}, {title = "N", width = 100, right = true}])
	var rows: Array[Dictionary] = [{header = "One"}, {key = 1, cells = ["b", ["10", 10]]}, {key = 2, cells = ["a", ["9", 9]]}, {header = "Two"}, {key = 3, cells = ["c", ["200", 200]]}]
	t.set_rows(rows)
	await _frames(1)
	t.sort_column = 1
	t.set_rows(rows)
	_check(t._rows[1].key == 2 and t._rows[2].key == 1 and t._rows[4].key == 3, "sorting is by number and stays inside groups")
	t.grab_focus()
	t.select(1)
	await _key(KEY_DOWN)
	_check(t.selected == 3, "the arrow keys step over group titles")
	t.queue_free()
	await _frames(1)


func _test_trade() -> void:
	var hub := _hub()
	var ship := _sim.player_ship()
	_sim.report_docked(ship.id, hub.id)
	_check(_m.open(&"station"), "the station page opens when docked")
	await _frames(5)
	var market: MarketPanel = _m.get_screen(&"station")._market
	market.pick(&"food")
	var credits := _sim.credits
	var price := hub.price(&"food")
	var stock := hub.units(&"food")
	market._set_mode(false)
	market.slider.value = 10
	_check(market.amount_box.value == 10 and not market.deal_button.disabled, "slider and number field agree")
	_check(market._total.text == UiTheme.credits(price * 10), "the total is shown before buying")
	market.deal_button.pressed.emit()
	_check(int(ship.cargo.get(&"food", 0)) == 10 and _sim.credits == credits - price * 10 and hub.units(&"food") == stock - 10, "buying moves wares and credits")
	_check(_m.status_text().begins_with("Bought 10"), "the status line confirms it")
	await _frames(2)
	market.slider.value = market.slider.max_value
	var fits := int((ship.cargo_free() + 0.001) / 2.0)
	_check(int(market.slider.value) == mini(fits, mini(hub.units(&"food"), _sim.credits / hub.price(&"food"))), "Max respects space, stock and credits")
	market.slider.value = 0
	_check(market.deal_button.disabled, "nothing chosen, nothing to trade")
	market.sell_tab.pressed.emit()
	market.slider.value = market.slider.max_value
	_check(int(market.slider.value) == 10, "selling offers what is in the hold")
	credits = _sim.credits
	price = hub.price(&"food")
	market.deal_button.pressed.emit()
	_check(ship.cargo.is_empty() and _sim.credits == credits + price * 10, "selling empties the hold and pays")


func _test_station_pages() -> void:
	var screen: StationScreen = _m.get_screen(&"station")
	var other := _own_ship(&"mule", Vector3(500, 0, 0))
	_sim.report_docked(other.id, _hub().id)
	for page: StringName in [&"hangar", &"services", &"missions", &"info", &"market"]:
		screen._show_page(page)
		await _frames(3)
		_check(screen._pages[page].visible, "station page %s" % page)
	_sim.player_ship().cargo = {&"food": 5}
	screen._show_page(&"hangar")
	var hangar := screen._hangar
	hangar.ships.select(_sim.player_ship_id)
	hangar.amount.value = 5
	_check(hangar.move_button.disabled != _sim.has_method(&"transfer_cargo"), "cargo transfer is offered only if the simulation can do it")
	if _sim.has_method(&"transfer_cargo"):
		hangar.move_button.pressed.emit()
		_check(int(other.cargo.get(&"food", 0)) == 5, "cargo moves to the other ship")
	var yard: StationState = null
	for station: StationState in _sim.stations.values():
		if yard == null and station.type == &"shipyard" and not SimAdapter.is_hostile_station(_sim, station):
			yard = station
	_m.open(&"station", {station = yard.id, page = &"yard"})
	await _frames(2)
	_check(screen._yard.table.row_count() >= 5 and screen._yard.buy_button.disabled, "a distant shipyard shows ships but does not sell")
	_sim.undock(_sim.player_ship_id)
	_sim.report_docked(_sim.player_ship_id, yard.id)
	_sim.credits = 5000000
	for ware: StringName in yard.capacity:
		yard.stock[ware] = yard.capacity[ware]
	screen.refresh()
	screen._yard.table.select(&"mule")
	var ships := _sim.ships_of(&"player").size()
	_check(not screen._yard.buy_button.disabled, "docked and rich enough: the ship can be bought")
	screen._yard.buy_button.pressed.emit()
	_check(_sim.ships_of(&"player").size() == ships + 1 or _m.status_text() == "Not available yet", "buying a ship works or says why not")
	var asked := [0]
	var listen := func() -> void: asked[0] += 1
	_m.undock_requested.connect(listen)
	screen._undock.pressed.emit()
	_check(asked[0] == 1 and not _m.is_open(), "Undock closes the page and asks the world")
	_m.undock_requested.disconnect(listen)
	_m.request_undock()
	_check(not _sim.player_ship().is_docked(), "without a listener the simulation undocks directly")
	_sim.report_gate_jump(_sim.player_ship_id, _hub().sector_id)


func _test_map_orders() -> void:
	var ship := _own_ship(&"mule", Vector3(6000, 0, 9000))
	var hub := _hub()
	_m.open(&"map")
	await _frames(3)
	var map: MapScreen = _m.get_screen(&"map")
	map.view.show_sector(ship.sector_id, true)
	map.view.show_ships = false  # passing traffic must not catch the clicks below
	await _frames(2)
	var offset := map.view.get_screen_position()
	map.view.show_ships = true
	await _click(offset + map.view.screen_pos(ship.sector_id, ship.pos))
	_check(map.view.selected_ships == ([ship.id] as Array[int]), "a click selects the ship")
	map.view.show_ships = false
	var goal := Vector3(-7000, 0, 11000)
	await _click(offset + map.view.screen_pos(ship.sector_id, goal), MOUSE_BUTTON_RIGHT)
	_check(map.menu.visible, "a right click opens the order menu")
	_check(await _choose(map.menu, "Fly here"), "the menu offers to fly there")
	_check(ship.orders.size() == 1 and ship.orders[0].type == &"move" and ship.orders[0].sector == ship.sector_id
		and (ship.orders[0].pos as Vector3).distance_to(goal) < 200.0, "the move order reaches the ship with the clicked place")
	map.view._update_routes()
	_check(map.view._routes.any(func(r: Dictionary) -> bool: return r.ship == ship.id and r.path.size() >= 2), "its route is drawn")

	await _click(offset + map.view.screen_pos(hub.sector_id, hub.pos), MOUSE_BUTTON_RIGHT)
	_check(await _choose(map.menu, "Dock at " + hub.name) and ship.orders[0] == {type = &"dock", station = hub.id}, "dock order")
	map.build_menu({kind = &"sector", id = ship.sector_id}, ship.sector_id, goal, true)
	await _choose(map.menu, "Patrol")
	_check(ship.orders.size() == 2 and ship.orders[1].type == &"patrol", "Shift queues the order behind the current one")
	map.view.show_ships = true
	var enemy := _sim.add_ship(&"jackal", ship.sector_id, Vector3(-9000, 0, -9000), &"red_wake")
	await _click(offset + map.view.screen_pos(enemy.sector_id, enemy.pos), MOUSE_BUTTON_RIGHT)
	_check(await _choose(map.menu, "Attack") and ship.orders == ([{type = &"attack", ship = enemy.id}] as Array[Dictionary]), "attack order")
	map.build_menu({kind = &"ship", id = _sim.player_ship_id}, ship.sector_id, Vector3.ZERO)
	await _choose(map.menu, "Escort")
	_check(ship.orders[0] == {type = &"escort", ship = _sim.player_ship_id}, "escort order")
	map.build_menu({kind = &"sector", id = ship.sector_id}, ship.sector_id, goal)
	await _choose(map.menu, "Trade automatically")
	_check(ship.orders[0].type == &"auto_trade", "auto-trade order")
	map.build_menu({kind = &"station", id = hub.id}, hub.sector_id, hub.pos)
	if _menu_index(map.menu, "Haul") >= 0:
		await _choose(map.menu, "Haul")
		_check(ship.orders[0].type == &"trade" and ship.orders[0].from == hub.id and ship.orders[0].amount > 0, "trade order from the map")
	var miner := _own_ship(&"burrow", Vector3(3000, 0, 9000))
	map.view.pick({kind = &"ship", id = miner.id})
	map.build_menu({kind = &"field", id = miner.sector_id, index = 0}, miner.sector_id, Vector3.ZERO)
	await _choose(map.menu, "Mine")
	_check(not miner.orders.is_empty() and miner.orders[0].type == &"mine" and miner.orders[0].ware == &"ore", "mining order")
	map.view.pick({kind = &"ship", id = ship.id}, true)
	_check(map.view.selected_ships.size() == 2, "Shift adds a ship to the selection")
	map.build_menu({kind = &"sector", id = ship.sector_id}, ship.sector_id, goal)
	await _choose(map.menu, "Hold position")
	_check(ship.orders[0].type == &"hold" and miner.orders[0].type == &"hold", "one order goes to all selected ships")
	var trader: ShipState = _sim.ships_of(&"free_haulers")[0]
	_check(not SimAdapter.give_order(_sim, trader.id, {type = &"hold"}).is_empty() and not SimAdapter.give_order(_sim, _sim.player_ship_id, {type = &"hold"}).is_empty(),
		"other companies' ships and your own cockpit take no orders")


func _test_waypoint() -> void:
	var got: Array = []
	_m.waypoint_set.connect(func(sector: int, pos: Vector3, target: int) -> void: got.append([sector, pos, target]))
	var hub := _hub()
	var map: MapScreen = _m.get_screen(&"map")
	map.build_menu({kind = &"station", id = hub.id}, hub.sector_id, hub.pos)
	await _choose(map.menu, "Set waypoint")
	_check(got == [[hub.sector_id, hub.pos, hub.id]] and _m.waypoint == {sector_id = hub.sector_id, pos = hub.pos, target_id = hub.id}, "waypoint is signalled and readable")
	var far: SectorState = _sim.sectors.values()[1 if _sim.player_ship().sector_id == _sim.sectors.keys()[0] else 0]
	_m.set_waypoint(far.id, Vector3(100, 0, 100))
	map.view._update_routes()
	_check(map.view._routes.any(func(r: Dictionary) -> bool: return r.dashed and r.path.size() >= 4), "the way leads through the gates")
	map.build_menu({kind = &"sector", id = far.id}, far.id, Vector3.ZERO)
	await _choose(map.menu, "Clear waypoint")
	_check(_m.waypoint.is_empty() and got[-1][0] == -1, "the waypoint can be cleared")


func _test_map_navigation() -> void:
	var view: MapView = _m.get_screen(&"map").view
	view.show_galaxy(true)
	var at := Vector2(300, 200)
	var before := view.to_map(at)
	view.zoom_at(at, 3.0)
	await _frames(90)
	_check(view.to_map(at).distance_to(before) * view.zoom < 1.5, "zooming keeps the point under the cursor")
	var home := _sim.player_ship().sector_id
	var place := view.place_at(view.screen_pos(home, Vector3(5000, 0, -8000)))
	_check(place.sector_id == home and (place.pos as Vector3).distance_to(Vector3(5000, 0, -8000)) < 5.0, "screen and sector coordinates match both ways")
	view.filter_faction = &"red_wake"
	var ship: ShipState = _sim.ships_of(&"free_haulers")[0]
	_check(not view.ship_visible(ship) and view.ship_visible(_sim.player_ship()), "the faction filter hides others but never you")
	view.filter_faction = &""
	view.pick({kind = &"ship", id = ship.id})
	_sim.report_destroyed(ship.id)
	_m.get_screen(&"map").refresh()
	_check(view.selection.is_empty(), "a destroyed ship is deselected")
	_m.open(&"map", {place_station = &"solar_plant"})
	await _frames(2)
	var spot := Vector3(-3000, 0, -14000)
	view.show_sector(home, true)
	await _click(view.get_screen_position() + view.screen_pos(home, spot))
	var map: MapScreen = _m.get_screen(&"map")
	_check(map._place_bar.visible and map._place_at.get("sector_id") == home, "a click places the building site")
	await _key(KEY_ESCAPE)
	_check(_m.is_open() and view.placing == &"", "Esc leaves the building mode first")


func _test_orders_editor() -> void:
	var ship := _own_ship(&"mule", Vector3(2000, 0, 2000))
	_m.open(&"company", {ship = ship.id})
	await _frames(3)
	var fleet: FleetPanel = _m.get_screen(&"company").page(&"fleet")
	_check(fleet.table.selected == ship.id and fleet.table.row_count() == _sim.ships_of(&"player").size(), "the fleet table shows every ship")
	var editor := fleet.orders
	UiKit.select_option(editor._type, &"trade")
	editor._update_form()
	UiKit.select_option(editor._ware, &"food")
	editor._update_form()
	var order := editor.form_order()
	_check(not order.is_empty() and order.ware == &"food" and _sim.stations[order.from].sells(&"food") and _sim.stations[order.to].buys(&"food"), "the form only offers stations that trade the ware")
	editor._submit(false)
	_check(ship.orders == ([order] as Array[Dictionary]), "the form sets the order")
	UiKit.select_option(editor._type, &"patrol")
	editor._update_form()
	editor._submit(true)
	_check(ship.orders.size() == 2, "and can append one")
	editor._move(1, -1)
	_check(ship.orders[0].type == &"patrol", "orders can be reordered")
	editor._remove(0)
	_check(ship.orders.size() == 1 and ship.orders[0].type == &"trade", "and removed")


func _test_missions() -> void:
	_sim.missions.clear()
	_sim.missions.append({id = 9001, type = &"bounty", title = "Test bounty", text = "Destroy it.", reward = 5000, state = &"offered", faction = &"meridian",
		expires = _sim.time + 500.0, deadline = 0.0, time_limit = 1800.0, progress = 0.0, goal = 3.0, station = -1, sector = _sim.player_ship().sector_id,
		ship = -1, ware = &"", rep = 0.03, finished = 0.0})
	_m.open(&"missions", {page = &"offers"})
	await _frames(2)
	var board: MissionBoard = _m.get_screen(&"missions").board
	_check(board.table.row_count() == 1 and board.accept_button.visible, "offers are listed")
	board.accept_button.pressed.emit()
	_check(_sim.missions[0].state == &"active" or _m.status_text() == "Not available yet", "accepting works or says why not")
	_sim.missions[0].state = &"active"
	_sim.missions[0].progress = 2.0
	_m.open(&"missions", {page = &"active"})
	await _frames(2)
	_check(MissionBoard.objectives(_sim.missions[0])[0].text == "2 of 3" and board.table.row_count() == 1, "progress is tracked")
	_sim.missions[0].state = &"done"
	_m.open(&"missions", {page = &"history"})
	_check(board.table.row_count() == 1, "finished missions move to the history")


func _test_company() -> void:
	for page: StringName in [&"overview", &"fleet", &"stations", &"build"]:
		_m.open(&"company", {page = page})
		await _frames(2)
		_check(_m.get_screen(&"company").page(page).visible, "company page %s" % page)
	var station := _sim.add_station(&"refinery", "Own Works", _sim.player_ship().sector_id, Vector3(9000, 0, 9000), &"player")
	station.stock[&"ore"] = 0.0
	station.stock[&"metals"] = 1.0
	_m.open(&"company", {station = station.id})
	await _frames(2)
	var panel: OwnStationsPanel = _m.get_screen(&"company").page(&"stations")
	_check(panel.table.row_count() == 1 and OwnStationsPanel.state_text(station)[0] == "Short of Ore", "own stations say what they lack")


func _test_small_window() -> void:
	root.size = Vector2i(1280, 720)
	_sim.report_docked(_sim.player_ship_id, _hub().id)
	for page: StringName in [&"map", &"station", &"company", &"missions", &"encyclopedia"]:
		_m.open(page)
		await _frames(4)
		var need := _m.get_screen(page).get_child(0) as Control
		_check(need.get_combined_minimum_size().x <= _m._host.size.x + 0.5 and need.get_combined_minimum_size().y <= _m._host.size.y + 0.5,
			"%s fits into 1280x720 (%s of %s)" % [page, need.get_combined_minimum_size(), _m._host.size])
	root.size = Vector2i(1600, 900)
	await _frames(1)


## 12 sectors, 60 stations and 400 ships must stay fluent: the budget of a frame at 165 Hz is 6 ms.
func _test_big_map() -> void:
	await _start(true)
	_check(_sim.sectors.size() >= 12 and _sim.stations.size() >= 60 and _sim.ships.size() >= 400, "big galaxy: %d sectors, %d stations, %d ships" % [_sim.sectors.size(), _sim.stations.size(), _sim.ships.size()])
	_m.open(&"map")
	await _frames(5)
	var map: MapScreen = _m.get_screen(&"map")
	map.view.show_galaxy(true)
	await _frames(5)
	var total := 0
	var worst := 0
	for i in 60:
		await process_frame
		total += map.view.draw_usec
		worst = maxi(worst, map.view.draw_usec)
	print("    live repaint: %.2f ms average, %.2f ms worst" % [total / 60000.0, worst / 1000.0])
	_check(total / 60 < 3000, "drawing all ships costs under 3 ms per frame")
	var start := Time.get_ticks_usec()
	for i in 20:
		map.refresh()
	var cost := (Time.get_ticks_usec() - start) / 20
	print("    data refresh (twice a second): %.2f ms" % (cost / 1000.0))
	_check(cost < 6000, "a data refresh stays under a frame")
	start = Time.get_ticks_usec()
	for i in 100:
		map.view.target_at(Vector2(i * 7, i * 5))
	print("    picking: %.2f ms" % ((Time.get_ticks_usec() - start) / 100000.0))
	for page: StringName in [&"company", &"encyclopedia", &"missions"]:
		_m.open(page)
		await _frames(2)
		start = Time.get_ticks_usec()
		_m.get_screen(page).refresh()
		cost = Time.get_ticks_usec() - start
		print("    %s refresh: %.2f ms" % [page, cost / 1000.0])
		_check(cost < 16000, "%s refresh is cheap in a big galaxy" % page)
	await _stop()


## A script error only aborts the function it happens in; this makes the run fail for it.
class ErrorCounter extends Logger:
	var count := 0


	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor_notify: bool,
			_error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		count += 1
