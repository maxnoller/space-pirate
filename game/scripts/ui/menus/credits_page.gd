class_name CreditsPage
extends MenuPage


func _ready() -> void:
	build_frame("Credits")
	var scroll := add_reader()
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 14)
	scroll.add_child(column)
	column.add_child(UiTheme.label("Space Pirate", UiTheme.HEADING))
	_paragraph(column, "Ships, stations, planets, sounds and music in this game are made by code. There are no recordings, no photographs and no purchased models.")
	column.add_child(HSeparator.new())
	column.add_child(UiTheme.label("Made with", UiTheme.HEADING))
	_paragraph(column, "Godot Engine %s, under the MIT licence.\n%s" % [Engine.get_version_info().string, "Copyright (c) 2014-present Godot Engine contributors, (c) 2007-2014 Juan Linietsky, Ariel Manzur."])
	_paragraph(column, "Blender built the models. NumPy and SciPy calculated the sounds.")
	column.add_child(HSeparator.new())
	column.add_child(UiTheme.label("Open source components in the engine", UiTheme.HEADING))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 32)
	column.add_child(grid)
	for component in Engine.get_copyright_info():
		var licences := {}
		for part: Dictionary in component.parts:
			licences[part.license] = true
		grid.add_child(UiTheme.label(component.name))
		var l := UiTheme.label(", ".join(PackedStringArray(licences.keys())), UiTheme.DIM)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		grid.add_child(l)


static func _paragraph(column: VBoxContainer, text: String) -> void:
	var l := UiTheme.label(text, UiTheme.DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(l)


func first_focus() -> Control:
	return footer.get_child(0)
