class_name ControlsPage
extends MenuPage
## Read-only overview of all controls, with a short way to change them.

signal change_requested


func _ready() -> void:
	build_frame("Controls")
	var scroll := add_reader()
	var overview := ControlsOverview.new()
	overview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(overview)
	add_footer_space()
	footer.add_child(UiTheme.button("Change bindings", change_requested.emit))


func first_focus() -> Control:
	return footer.get_child(0)
