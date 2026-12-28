class_name CompanyScreen
extends GameScreen
## The player's company: money, ships, stations and founding new ones.

var _page: StringName = &"overview"
var _pages := {}
var _tabs := {}


func _build() -> void:
	var column := UiKit.vbox(10)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(column)
	_tabs = UiKit.tabs(column, [[&"overview", "Overview"], [&"fleet", "Fleet"], [&"stations", "Stations"], [&"build", "Build a station"]], show_page)
	var host := UiKit.expand(Control.new())
	column.add_child(host)
	_pages = {&"overview": CompanyOverview.new(self), &"fleet": FleetPanel.new(self), &"stations": OwnStationsPanel.new(self), &"build": BuildPanel.new(self)}
	for id: StringName in _pages:
		_pages[id].set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_pages[id].visible = false
		host.add_child(_pages[id])


## args: {page = &"overview" | &"fleet" | &"stations" | &"build", ship = id, station = id}
func _opened(args: Dictionary) -> void:
	if args.has("ship"):
		_pages[&"fleet"].select(args.ship)
	if args.has("station"):
		_pages[&"stations"].select(args.station)
	show_page(args.get("page", &"fleet" if args.has("ship") else &"stations" if args.has("station") else _page))


func first_focus() -> Control:
	return _pages[_page].first_focus()


func page(id: StringName) -> Control:
	return _pages[id]


func show_page(id: StringName) -> void:
	_page = id
	for other: StringName in _pages:
		_pages[other].visible = other == id
	UiKit.show_tab(_tabs, id)
	refresh()


func _refresh() -> void:
	_tabs[&"fleet"].text = "Fleet (%d)" % sim.ships_of(&"player").size()
	_tabs[&"stations"].text = "Stations (%d)" % SimAdapter.own_stations(sim).size()
	_pages[_page].refresh()
