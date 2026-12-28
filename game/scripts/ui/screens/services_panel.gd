class_name ServicesPanel
extends HBoxContainer
## Repairs for the docked ships and pilots looking for work.

var pilots := DataTable.new()
var hire_button: Button

var _screen: StationScreen
var _repairs := UiKit.vbox(6)
var _repair_key := ""
var _pilot_id: Variant = null
var _ship: OptionButton
var _hint: Label


func _init(screen: StationScreen) -> void:
	_screen = screen
	add_theme_constant_override("separation", 12)
	var left := UiKit.scroll_panel(self, 360, 10)
	left.add_child(UiKit.section("Repairs"))
	left.add_child(_repairs)
	left.add_child(UiKit.text("Shields and boost energy recharge on their own. Hull damage stays until it is repaired.", ScreenTheme.SMALL))
	var right := UiKit.panel(self, 0, 10)
	UiKit.expand(right.get_parent())
	right.add_child(UiKit.section("Pilots looking for work"))
	pilots.setup([{title = "Name", width = 150, expand = 1.0},
		{title = "Skill", width = 150, expand = 0.8, tip = "Better pilots load and mine faster, fight better and learn on the job"},
		{title = "Wage per hour", width = 110, right = true, tip = "Taken from your account while the pilot works for you"},
		{title = "Hiring fee", width = 100, right = true, tip = "Paid once"}])
	pilots.empty_text = "Nobody is looking for work right now."
	pilots.row_selected.connect(func(key: Variant) -> void:
		_pilot_id = key
		refresh())
	right.add_child(pilots)
	var row := UiKit.hbox(10)
	right.add_child(row)
	row.add_child(UiKit.label("Pilot for", UiTheme.DIM))
	_ship = UiKit.option([], func(_id: Variant) -> void: pass)
	row.add_child(_ship)
	hire_button = UiKit.button("Hire", _hire, UiTheme.PRIMARY)
	row.add_child(hire_button)
	_hint = UiKit.text("", ScreenTheme.SMALL)
	right.add_child(_hint)


func station_changed() -> void:
	_repair_key = ""


func refresh() -> void:
	var sim := Game.sim
	_fill_repairs()
	var rows: Array[Dictionary] = []
	var chosen := {}
	for p in SimAdapter.pilots_for_hire(sim):
		rows.append({key = p.id, cells = [p.name, [SimAdapter.skill_text(p.skill), p.skill], [UiKit.num(p.wage), p.wage], [UiKit.num(p.get("fee", 0)), p.get("fee", 0)]]})
		if p.id == _pilot_id:
			chosen = p
	if chosen.is_empty() and not rows.is_empty():
		_pilot_id = rows[0].key
		chosen = SimAdapter.pilots_for_hire(sim)[0]
	pilots.set_rows(rows)
	pilots.select_silent(_pilot_id)
	var ships: Array = []
	for ship in sim.ships_of(&"player"):
		if SimAdapter.pilot_needed(sim, ship):
			ships.append([ship.id, "%s, %s" % [ship.name, SimAdapter.location(sim, ship)]])
	UiKit.set_options(_ship, ships)
	_ship.disabled = ships.is_empty()
	var why := ""
	if not SimAdapter.has(sim, &"hire_pilot"):
		why = SimAdapter.MISSING
	elif ships.is_empty():
		why = "All your ships have a pilot. Buy a ship at a shipyard first."
	elif chosen.is_empty():
		why = "Nobody to hire here."
	elif not _screen.is_docked_here():
		why = "Dock here to hire someone."
	elif int(chosen.get("fee", 0)) > sim.credits:
		why = "You cannot pay the hiring fee."
	hire_button.disabled = not why.is_empty()
	hire_button.text = "Hire %s" % chosen.name if not chosen.is_empty() else "Hire"
	_hint.text = why


func _fill_repairs() -> void:
	var sim := Game.sim
	var ships := SimAdapter.own_ships_at(sim, _screen.station_id)
	var key := str(ships.map(func(s: ShipState) -> Array: return [s.id, roundi(s.hull * 100.0), SimAdapter.repair_cost(sim, s.id) <= sim.credits]))
	if key == _repair_key:
		return
	_repair_key = key
	UiKit.clear(_repairs)
	if ships.is_empty():
		_repairs.add_child(UiKit.text("None of your ships is docked here."))
	for ship in ships:
		var row := UiKit.hbox(8)
		var name_label := UiKit.label(ship.name)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(name_label)
		row.add_child(UiKit.label("Hull " + UiKit.percent(ship.hull), &"", UiKit.health_color(ship.hull)))
		var cost := SimAdapter.repair_cost(sim, ship.id)
		var b := UiKit.button("Fine" if ship.hull > 0.995 else "Repair" if cost < 0 else "Repair for %s" % UiTheme.credits(cost), _repair.bind(ship.id))
		b.custom_minimum_size.x = 150
		b.disabled = ship.hull > 0.995 or cost < 0 or cost > sim.credits
		b.tooltip_text = SimAdapter.MISSING if cost < 0 else "Not enough credits" if cost > sim.credits else ""
		row.add_child(b)
		_repairs.add_child(row)


func _repair(ship_id: int) -> void:
	_screen.report(SimAdapter.command(Game.sim, &"repair_ship", [ship_id]), "%s repaired" % SimAdapter.ship_name(Game.sim, ship_id))


func _hire() -> void:
	var ship_id: int = _ship.get_selected_metadata()
	_screen.report(SimAdapter.command(Game.sim, &"hire_pilot", [ship_id, _pilot_id]), "%s has a pilot and takes orders now" % SimAdapter.ship_name(Game.sim, ship_id))
