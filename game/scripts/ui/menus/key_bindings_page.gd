class_name KeyBindingsPage
extends VBoxContainer
## Every action with its four bindings. Click one, press the new key, button or stick. If something
## else already uses it, the player decides; doubles that remain are shown in the warning colour.

const LISTEN_SECONDS := 8.0
const COLUMNS := ["Keyboard / mouse", "Alternative", "Gamepad", "Alternative"]
const SLOT_WIDTH := 158.0

## The settings page, for dialogs.
var host: Control
var listening := {}  # {action, slot} while waiting for input

var _search: LineEdit
var _groups: Dictionary[String, Control] = {}
var _lines: Dictionary[StringName, Dictionary] = {}  # action -> {line, slots: Array[Button], reset}
var _empty: Label
var _listen_dialog: MenuDialog
var _listen_armed := false


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 3)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 16)
	add_child(top)
	_search = LineEdit.new()
	_search.placeholder_text = "Search action, group or key"
	_search.clear_button_enabled = true
	_search.custom_minimum_size.x = 320
	_search.text_changed.connect(filter)
	top.add_child(_search)
	var hint := UiTheme.label("Select a field and press the new key. Delete clears a field.", UiTheme.CAPTION)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(hint)

	var head := _line()
	add_child(head)
	head.add_child(_cell(""))
	for column in COLUMNS:
		var l := UiTheme.label(column, UiTheme.CAPTION)
		l.custom_minimum_size.x = SLOT_WIDTH
		head.add_child(l)

	for def in GameInput.actions():
		if not _groups.has(def.group):
			_groups[def.group] = SettingsMenu._section_header(def.group)
			add_child(_groups[def.group])
		_add_action(def)
	_empty = UiTheme.label("Nothing matches.", UiTheme.DIM)
	_empty.visible = false
	add_child(_empty)
	refresh()
	Settings.value_changed.connect(func(key: StringName, _v: Variant) -> void:
		if key == &"controls/bindings":
			refresh())


static func _line() -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 6)
	return line


static func _cell(text: String) -> Label:
	var l := UiTheme.label(text)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return l


func _add_action(def: Dictionary) -> void:
	var line := _line()
	add_child(line)
	line.add_child(_cell(def.label))
	var reset := UiTheme.button("", _reset_action.bind(def.id), UiTheme.FLAT)
	reset.icon = UiTheme.icon(18, "<path d='M4.2 6.2A6 6 0 1 1 3 9.6M4 2.6v4h4' fill='none' stroke='#fff' stroke-width='1.6'/>")
	reset.tooltip_text = "Default bindings for this action"
	line.add_child(reset)
	var slots: Array[Button] = []
	for slot in GameInput.SLOT_COUNT:
		var button := UiTheme.button("", listen.bind(def.id, slot))
		button.custom_minimum_size = Vector2(SLOT_WIDTH, 36)
		button.clip_text = true
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.add_theme_font_size_override("font_size", UiTheme.FONT_SMALL + 1)
		button.gui_input.connect(_on_slot_input.bind(def.id, slot))
		line.add_child(button)
		slots.append(button)
	_lines[def.id] = {line = line, slots = slots, reset = reset}


func refresh() -> void:
	for action in _lines:
		var entry: Dictionary = _lines[action]
		entry.reset.modulate.a = 1.0 if GameInput.is_modified(action) else 0.0
		entry.reset.disabled = not GameInput.is_modified(action)
		entry.reset.focus_mode = Control.FOCUS_ALL if GameInput.is_modified(action) else Control.FOCUS_NONE
		for slot in GameInput.SLOT_COUNT:
			var button: Button = entry.slots[slot]
			var code := GameInput.get_binding(action, slot)
			var conflicts := GameInput.find_conflicts(action, slot, code)
			button.text = GameInput.describe(code) if not code.is_empty() else "-"
			var color := UiTheme.TEXT if not code.is_empty() else Color(UiTheme.TEXT_DIM, 0.5)
			button.tooltip_text = ""
			if not conflicts.is_empty():
				color = UiTheme.warn()
				button.tooltip_text = "Also used by: " + ", ".join(conflicts.map(func(c: Dictionary) -> String: return GameInput.action_label(c.action)))
			button.add_theme_color_override("font_color", color)
			button.add_theme_color_override("font_hover_color", color.lightened(0.3))
			button.add_theme_color_override("font_focus_color", color.lightened(0.3))


## Shows actions whose name, group or bound key contains the text.
func filter(text: String) -> void:
	var wanted := text.strip_edges().to_lower()
	var visible_groups := {}
	for def in GameInput.actions():
		var haystack: String = def.label + " " + def.group
		var hit := wanted.is_empty() or wanted in haystack.to_lower()
		for slot in GameInput.SLOT_COUNT:
			hit = hit or GameInput.describe(GameInput.get_binding(def.id, slot)).to_lower() == wanted
		_lines[def.id].line.visible = hit
		if hit:
			visible_groups[def.group] = true
	for group in _groups:
		_groups[group].visible = visible_groups.has(group)
	_empty.visible = visible_groups.is_empty()


# --- Listening -----------------------------------------------------------------------------------

func listen(action: StringName, slot: int) -> void:
	listening = {action = action, slot = slot}
	_listen_armed = false
	var pad := slot >= GameInput.Slot.PAD_1
	_listen_dialog = MenuDialog.ask(host, GameInput.action_label(action), "", [["Cancel", Callable()]])
	_listen_dialog.count_down(LISTEN_SECONDS, ("Press a gamepad button, or push a stick or trigger." if pad
		else "Press a key, a mouse button or turn the wheel. Esc cancels.") + "\n\nWaiting %d seconds.")
	_listen_dialog.closed.connect(func() -> void:
		listening = {}
		_listen_dialog = null)
	# The press that opened this must not be taken as the answer.
	await get_tree().process_frame
	await get_tree().process_frame
	_listen_armed = true


func _input(event: InputEvent) -> void:
	if listening.is_empty():
		return
	if event is InputEventMouseMotion:
		return
	if event is InputEventMouseButton and _over_cancel(event):
		return
	get_viewport().set_input_as_handled()
	if not _listen_armed:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_close_listener()
		UiRuntime.play(&"back")
		return
	var code := GameInput.code_from_event(event)
	if code.is_empty() or GameInput.is_pad_code(code) != (listening.slot >= GameInput.Slot.PAD_1):
		return
	var action: StringName = listening.action
	var slot: int = listening.slot
	_close_listener()
	propose(action, slot, code)


func _over_cancel(event: InputEventMouseButton) -> bool:
	return _listen_dialog != null and _listen_dialog._buttons[0].get_global_rect().has_point(event.position)


func _close_listener() -> void:
	if _listen_dialog != null:
		_listen_dialog.press(0)


## Binds the code, after asking if something else already uses it.
func propose(action: StringName, slot: int, code: String) -> void:
	var conflicts := GameInput.find_conflicts(action, slot, code)
	var others := {}
	for c in conflicts:
		if c.action != action:
			others[GameInput.action_label(c.action)] = true
	if others.is_empty():
		GameInput.take_binding(action, slot, code)
		_changed()
		return
	UiRuntime.play(&"error")
	MenuDialog.ask(host, "%s is already in use" % GameInput.describe(code),
		"It is bound to: %s.\nReplace takes it away from there. Keep both lets one press do two things." % ", ".join(PackedStringArray(others.keys())), [
		["Replace", func() -> void:
			GameInput.take_binding(action, slot, code)
			_changed(), UiTheme.PRIMARY],
		["Keep both", func() -> void:
			GameInput.set_binding(action, slot, code)
			_changed()],
		["Cancel", Callable()]])


func clear(action: StringName, slot: int) -> void:
	if action == GameInput.PAUSE_MENU and slot < GameInput.Slot.PAD_1 \
			and GameInput.get_binding(action, 1 - slot).is_empty():
		UiRuntime.play(&"error")  # without it there would be no way back into this menu
		return
	GameInput.set_binding(action, slot, "")
	UiRuntime.play(&"back")
	Settings.bindings_changed()


func _changed() -> void:
	if GameInput.get_binding(GameInput.PAUSE_MENU, 0).is_empty() and GameInput.get_binding(GameInput.PAUSE_MENU, 1).is_empty():
		GameInput.set_binding(GameInput.PAUSE_MENU, 0, "label:%d" % KEY_ESCAPE)
	UiRuntime.play(&"confirm")
	Settings.bindings_changed()


func _on_slot_input(event: InputEvent, action: StringName, slot: int) -> void:
	if (event is InputEventKey and event.pressed and event.keycode in [KEY_DELETE, KEY_BACKSPACE]) \
			or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_X):
		accept_event()
		clear(action, slot)


func _reset_action(action: StringName) -> void:
	GameInput.reset(action)
	_lines[action].slots[0].grab_focus()
	Settings.bindings_changed()


func ask_reset_all() -> void:
	MenuDialog.ask(host, "Reset all bindings?", "Every action returns to its default keys and buttons.", [
		["Reset", func() -> void:
			GameInput.reset_all()
			Settings.bindings_changed(), UiTheme.DANGER],
		["Cancel", Callable()]])
