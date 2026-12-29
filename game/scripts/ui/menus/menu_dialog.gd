class_name MenuDialog
extends Control
## A question over the current page. While it is open the page behind it cannot be reached with
## the mouse, the keyboard or a gamepad. The last button is the safe one: Esc and B choose it.

signal closed

var _behind: Control
var _focus_before: Control
var _buttons: Array[Button] = []
var _body: VBoxContainer
var _text: Label
var _seconds := 0.0
var _countdown_text := ""


## buttons: [[label, Callable, type variation], ...]
static func ask(over: Control, title: String, text: String, buttons: Array) -> MenuDialog:
	var dialog := MenuDialog.new()
	dialog._behind = over
	dialog._build(title, text, buttons)
	dialog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dialog.theme = UiTheme.get_theme()
	dialog.z_index = 10
	dialog._focus_before = over.get_viewport().gui_get_focus_owner()
	over.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	over.get_parent().add_child(dialog)
	dialog._buttons.back().grab_focus()
	return dialog


## Chooses the last button by itself. `text` holds one %d for the seconds left.
func count_down(seconds: float, text: String) -> void:
	_seconds = seconds
	_countdown_text = text
	_update_countdown()


## Extra content between the text and the buttons. It gets the focus if it can take it.
func add_content(control: Control) -> void:
	_body.add_child(control)
	_body.move_child(control, _text.get_index() + 1)
	if control.focus_mode == Control.FOCUS_ALL:
		control.grab_focus.call_deferred()


func press(index: int) -> void:
	_buttons[index].pressed.emit()


## Chooses the safe button.
func cancel() -> void:
	press(_buttons.size() - 1)


func _build(title: String, text: String, buttons: Array) -> void:
	focus_behavior_recursive = Control.FOCUS_BEHAVIOR_ENABLED
	mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_ENABLED
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.005, 0.01, 0.72)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 520
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(UiTheme.PANEL, 1.0), UiTheme.LINE_STRONG, 3, 28.0))
	center.add_child(panel)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 16)
	panel.add_child(_body)
	_body.add_child(UiTheme.label(title, UiTheme.HEADING))
	_text = UiTheme.label(text, UiTheme.DIM)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size.x = 460
	_body.add_child(_text)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	_body.add_child(row)
	for entry: Array in buttons:
		var button := UiTheme.button(entry[0], _choose.bind(entry[1]), entry[2] if entry.size() > 2 else &"")
		button.custom_minimum_size.x = 120
		row.add_child(button)
		_buttons.append(button)
	_buttons.back().set_meta(&"sound", &"back")


func _choose(action: Callable) -> void:
	if is_queued_for_deletion():
		return
	# Give the page its focus back first: the action may open something else.
	if is_instance_valid(_behind):
		_behind.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	if is_instance_valid(_focus_before) and _focus_before.is_visible_in_tree():
		_focus_before.grab_focus()
	queue_free()
	if action.is_valid():
		action.call()
	closed.emit()


func _process(delta: float) -> void:
	if _seconds <= 0.0:
		return
	_seconds -= delta
	_update_countdown()
	if _seconds <= 0.0:
		cancel()


func _update_countdown() -> void:
	_text.text = _countdown_text % ceili(maxf(_seconds, 0.0))


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(GameInput.PAUSE_MENU):
		get_viewport().set_input_as_handled()
		UiRuntime.play(&"back")
		cancel()
