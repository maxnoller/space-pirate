class_name HelpOverlay
extends Control
## F1 controls overlay: the pause menu's overview, readable while you fly. Shows the player's
## own bindings.


func _ready() -> void:
	theme = UiTheme.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(UiTheme.PANEL, 0.86), UiTheme.LINE, 3, 24.0))
	center.add_child(panel)
	var overview := ControlsOverview.new()
	overview.custom_minimum_size.x = 1130
	panel.add_child(overview)
