class_name MissionBoard
extends HBoxContainer
## A list of missions and the details of the chosen one. Used by the missions page and by stations.

var table := DataTable.new()
var accept_button: Button
## Which mission states to list.
var states: Array[StringName] = [&"offered"]
## Only offers of this station, -1 = all.
var station_id := -1

var _screen: GameScreen
var _id := -1
var _shown := ""
var _detail: VBoxContainer
var _title: Label
var _sub: Label
var _text: Label
var _steps := UiKit.vbox(4)
var _reward: Label
var _time: Label
var _where: Label
var _offer: Label
var _standing: Label
var _map: Button
var _track: Button
var _abandon: Button
var _abandon_armed := false


func _init(screen: GameScreen) -> void:
	_screen = screen
	add_theme_constant_override("separation", 12)
	var left := UiKit.panel(self, 0, 10)
	UiKit.expand(left.get_parent())
	table.setup([{title = "Mission", width = 200, expand = 2.0}, {title = "Kind", width = 90, expand = 0.5}, {title = "For", width = 120, expand = 0.8},
		{title = "Where", width = 120, expand = 0.9}, {title = "Time", width = 100, right = true}, {title = "Reward", width = 90, right = true}])
	table.row_selected.connect(func(key: Variant) -> void:
		_id = key
		_abandon_armed = false
		refresh())
	left.add_child(table)
	_detail = UiKit.side(UiKit.panel(self, 340, 8), 0.4)
	_title = UiKit.text("", UiTheme.HEADING)
	_detail.add_child(_title)
	_sub = UiKit.label("", UiTheme.DIM)
	_detail.add_child(_sub)
	_text = UiKit.text("", &"")
	_detail.add_child(_text)
	_detail.add_child(_steps)
	_detail.add_child(HSeparator.new())
	_reward = UiKit.fact(_detail, "Reward")
	_time = UiKit.fact(_detail, "Time limit")
	_offer = UiKit.fact(_detail, "Offer ends in")
	_standing = UiKit.fact(_detail, "Standing", "", "How much this faction likes you afterwards")
	_where = UiKit.fact(_detail, "Destination")
	var stretch := Control.new()
	stretch.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail.add_child(stretch)
	var row := UiKit.hbox(8)
	_detail.add_child(row)
	_map = UiKit.button("Show on map", _show_on_map)
	row.add_child(_map)
	_track = UiKit.button("Track", _track_it, &"", "Shows this mission's goal in flight")
	row.add_child(_track)
	_abandon = UiKit.button("Abandon", _give_up, UiTheme.DANGER)
	row.add_child(_abandon)
	accept_button = UiKit.button("Accept", _accept, UiTheme.PRIMARY)
	_detail.add_child(accept_button)


func select(id: int) -> void:
	_id = id
	refresh()


func station_changed() -> void:
	_id = -1


func _here(mission: Dictionary) -> bool:
	return station_id < 0 or int(mission.get("station", -1)) == station_id \
		or mission.get("faction", &"") == Game.sim.stations[station_id].owner


func refresh() -> void:
	var sim := Game.sim
	var rows: Array[Dictionary] = []
	var chosen := {}
	for m in sim.missions:
		if m.state not in states or not _here(m):
			continue
		var left := time_left(m)
		var tracked: bool = SimAdapter.is_tracked(sim, m) and m.state == &"active"
		rows.append({key = m.id, cells = [[m.title, null, null, null, UiTheme.NEEDLE] if tracked else m.title, kind_name(m), SimAdapter.faction_name(m.faction) if m.get("faction", &"") != &"" else "",
			where(m), [state_time(m, left), left if left >= 0.0 else INF, UiTheme.warn() if left >= 0.0 and left < 300.0 and m.state == &"active" else null],
			[UiKit.num(m.get("reward", 0)), m.get("reward", 0)]]})
		if m.id == _id or chosen.is_empty():
			chosen = m
	table.empty_text = {&"offered": "No offers right now. New ones appear as stations and traders need help.",
		&"active": "You have no active missions. Look under Offers."}.get(states[0], "Finished and failed missions are listed here.")
	table.set_rows(rows)
	_detail.get_parent().visible = not chosen.is_empty()
	if chosen.is_empty():
		_id = -1
		return
	_id = chosen.id
	table.select_silent(_id)
	_title.text = chosen.title
	_sub.text = kind_name(chosen) + (" for " + SimAdapter.faction_name(chosen.faction) if chosen.get("faction", &"") != &"" else "")
	_text.text = chosen.get("text", "")
	_fill_steps(chosen)
	_reward.text = UiTheme.credits(chosen.get("reward", 0))
	var left := time_left(chosen)
	_time.text = "No limit" if left < 0.0 else UiKit.duration(left)
	_where.text = where(chosen)
	_where.get_parent().visible = not _where.text.is_empty()
	_offer.get_parent().visible = chosen.state == &"offered" and float(chosen.get("expires", 0.0)) > 0.0
	_offer.text = UiKit.duration(float(chosen.get("expires", 0.0)) - sim.time)
	_standing.get_parent().visible = float(chosen.get("rep", 0.0)) > 0.0 and chosen.get("faction", &"") != &""
	_standing.text = "%+d with %s" % [roundi(float(chosen.get("rep", 0.0)) * 100.0), SimAdapter.faction_name(chosen.get("faction", &""))]
	var state: StringName = chosen.state
	accept_button.visible = state == &"offered"
	_map.disabled = SimAdapter.mission_target(sim, chosen).is_empty()
	_track.visible = state == &"active" and sim.has_method(&"track_mission")
	_track.text = "Tracked" if SimAdapter.is_tracked(sim, chosen) else "Track"
	_track.disabled = SimAdapter.is_tracked(sim, chosen)
	_abandon.visible = state == &"active" and sim.has_method(&"abandon_mission")
	_abandon.text = "Really give up?" if _abandon_armed else "Abandon"


func _fill_steps(m: Dictionary) -> void:
	var steps := objectives(m)
	var key := str(m.id, steps)
	if key == _shown:
		return
	_shown = key
	UiKit.clear(_steps)
	for step in steps:
		var row := UiKit.hbox(8)
		row.add_child(UiKit.label("●" if step.done else "○", &"", UiTheme.good() if step.done else UiTheme.TEXT_DIM))
		row.add_child(UiKit.text(step.text, UiTheme.DIM if step.done else &""))
		_steps.add_child(row)


## The goals as [{text, done}], from whichever shape the simulation uses.
static func objectives(m: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for step: Variant in m.get("objectives", m.get("steps", [])):
		if step is Dictionary:
			var line := String(step.get("text", ""))
			if step.has("progress") and step.has("goal"):
				line += "  (%s of %s)" % [UiKit.num(step.progress), UiKit.num(step.goal)]
			out.append({text = line, done = bool(step.get("done", false))})
	if out.is_empty() and m.has("objective"):
		out.append({text = str(m.objective), done = m.state == &"done"})
	if out.is_empty() and float(m.get("goal", 1.0)) > 1.0 and m.state != &"offered":
		var what := " " + GameData.ware_name(m.ware) if m.get("ware", &"") != &"" else ""
		out.append({text = "%s of %s%s" % [UiKit.num(m.get("progress", 0.0)), UiKit.num(m.goal), what], done = float(m.get("progress", 0.0)) >= float(m.goal)})
	return out


static func kind_name(m: Dictionary) -> String:
	return String(m.get("type", "")).capitalize()


## Seconds an active mission has left, or the time an offer would give you. -1 without a limit.
static func time_left(m: Dictionary) -> float:
	if m.state == &"offered":
		return float(m.time_limit) if float(m.get("time_limit", 0.0)) > 0.0 else -1.0
	return maxf(float(m.deadline) - Game.sim.time, 0.0) if float(m.get("deadline", 0.0)) > 0.0 else -1.0


static func state_time(m: Dictionary, left: float) -> String:
	if m.state == &"done":
		return "Done"
	if m.state == &"failed":
		return "Failed"
	return "" if left < 0.0 else UiKit.duration(left)


static func where(m: Dictionary) -> String:
	var target := SimAdapter.mission_target(Game.sim, m)
	if target.is_empty():
		return ""
	if int(target.get("station", -1)) >= 0:
		return SimAdapter.station_name(Game.sim, target.station)
	return SimAdapter.sector_name(Game.sim, target.get("sector", -1))


func _mission() -> Dictionary:
	for m in Game.sim.missions:
		if m.id == _id:
			return m
	return {}


func _accept() -> void:
	var title: String = _mission().get("title", "")
	_screen.report(Game.sim.accept_mission(_id), "Accepted: %s" % title)


func _track_it() -> void:
	SimAdapter.ask(Game.sim, &"track_mission", [_id], null)
	_screen.report("", "Tracking: %s" % _mission().get("title", ""))


func _give_up() -> void:
	if not _abandon_armed:
		_abandon_armed = true
		refresh()
		return
	_abandon_armed = false
	_screen.report(SimAdapter.command(Game.sim, &"abandon_mission", [_id]), "Mission abandoned")


func _show_on_map() -> void:
	var target := SimAdapter.mission_target(Game.sim, _mission())
	if int(target.get("ship", -1)) >= 0:
		_screen.manager.show_on_map({ship = target.ship})
	elif int(target.get("station", -1)) >= 0:
		_screen.manager.show_on_map({station = target.station})
	else:
		_screen.manager.show_on_map({sector = target.sector, pos = target.get("pos", Vector3.ZERO)})
