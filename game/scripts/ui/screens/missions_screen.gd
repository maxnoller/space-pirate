class_name MissionsScreen
extends GameScreen
## Offers, active missions and what became of the old ones.

const LISTS := {&"active": [&"active"], &"offers": [&"offered"], &"history": [&"done", &"failed"]}

var board: MissionBoard
var _tabs := {}
var _page: StringName = &""


func _build() -> void:
	var column := UiKit.vbox(10)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(column)
	_tabs = UiKit.tabs(column, [[&"active", "Active"], [&"offers", "Offers"], [&"history", "History"]], show_page)
	board = MissionBoard.new(self)
	UiKit.expand(board)
	column.add_child(board)


## args: {page = &"active" | &"offers" | &"history", mission = id}
func _opened(args: Dictionary) -> void:
	var active := sim.missions.any(func(m: Dictionary) -> bool: return m.state == &"active")
	show_page(args.get("page", _page if _page != &"" else &"active" if active else &"offers"))
	if args.has("mission"):
		board.select(args.mission)


func first_focus() -> Control:
	return board.table


func show_page(id: StringName) -> void:
	_page = id
	UiKit.show_tab(_tabs, id)
	board.states.assign(LISTS[id])
	refresh()


func _refresh() -> void:
	for id: StringName in LISTS:
		var n := sim.missions.filter(func(m: Dictionary) -> bool: return m.state in LISTS[id]).size()
		_tabs[id].text = "%s (%d)" % [String(id).capitalize(), n]
	board.refresh()
