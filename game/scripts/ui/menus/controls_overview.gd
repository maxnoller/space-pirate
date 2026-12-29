class_name ControlsOverview
extends HBoxContainer
## All actions with their current bindings, in three columns. Used by F1 and by the pause menu.

## Group names per column.
const COLUMNS := [["Movement"], ["Drives and assistance", "Combat", "Camera"], ["Company", "Game"]]


func _init() -> void:
	add_theme_constant_override("separation", 30)


func _ready() -> void:
	refresh()
	Settings.value_changed.connect(func(key: StringName, _v: Variant) -> void:
		if key == &"controls/bindings":
			refresh())


func refresh() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	for groups: Array in COLUMNS:
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 6)
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(column)
		for group: String in groups:
			column.add_child(SettingsMenu._section_header(group))
			var grid := GridContainer.new()
			grid.columns = 3
			grid.add_theme_constant_override("h_separation", 12)
			grid.add_theme_constant_override("v_separation", 5)
			column.add_child(grid)
			for def in GameInput.actions():
				if def.group == group:
					_add_line(grid, def)
		if groups == COLUMNS[2]:
			column.add_child(SettingsMenu._section_header("Mouse"))
			var note := UiTheme.label("The mouse moves a cursor away from the centre of the screen. The further out it is, the faster the ship turns. Bring it back to the centre to fly straight.", UiTheme.DIM)
			note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			note.add_theme_font_size_override("font_size", UiTheme.FONT_SMALL)
			column.add_child(note)


func _add_line(grid: GridContainer, def: Dictionary) -> void:
	var keys := GameInput.action_text(def.id)
	var pad := GameInput.action_text(def.id, true)
	if def.id in GameInput.STICK_ACTIONS and keys == "not bound":
		keys = "Mouse"
	var texts := [def.label, keys if keys != "not bound" else "-", pad if pad != "not bound" else ""]
	for i in 3:
		var l := UiTheme.label(texts[i], [&"", UiTheme.VALUE, UiTheme.DIM][i])
		l.add_theme_font_size_override("font_size", UiTheme.FONT_SMALL)
		if i == 0:
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			# With long bindings the name gives way, not the edge of the screen.
			l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			l.custom_minimum_size.x = 150
		else:
			l.custom_minimum_size.x = 78 if i == 1 else 96
		grid.add_child(l)
