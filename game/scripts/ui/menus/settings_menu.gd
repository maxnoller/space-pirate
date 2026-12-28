class_name SettingsMenu
extends MenuPage
## The settings pages, built from the table in Settings. Every change works at once; only a new
## window mode, size or monitor has to be confirmed, because it can leave the player with a black screen.

## The player looks at a setting that has to be judged on the picture behind the menu.
signal peek(on: bool)

const CONFIRM_SECONDS := 10.0
const BINDINGS := &"bindings"

var page: StringName = &""
var rows: Dictionary[StringName, SettingRow] = {}
var bindings_page: KeyBindingsPage
var trial_dialog: MenuDialog

var _tabs: Dictionary[StringName, Button] = {}
var _scroll: ScrollContainer
var _list: VBoxContainer
var _info: PanelContainer
var _info_title: Label
var _info_text: Label
var _info_reason: Label
var _info_cost: Control
var _info_scale: InstrumentScale
var _info_cost_text: Label
var _info_default: Label
var _reset_page: Button
var _hints: Label
var _noticed: StringName = &""


func _ready() -> void:
	build_frame("Settings")
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 28)
	content.add_child(columns)

	var nav := VBoxContainer.new()
	nav.custom_minimum_size.x = 190
	nav.add_theme_constant_override("separation", 4)
	columns.add_child(nav)
	var group := ButtonGroup.new()
	var pages := Settings.PAGES.duplicate()
	pages.insert(4, [BINDINGS, "Key bindings"])
	for entry: Array in pages:
		var tab := UiTheme.button(entry[1], show_page.bind(entry[0]), UiTheme.NAV)
		tab.toggle_mode = true
		tab.button_group = group
		tab.alignment = HORIZONTAL_ALIGNMENT_LEFT
		nav.add_child(tab)
		_tabs[entry[0]] = tab

	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	columns.add_child(_scroll)
	var inset := MarginContainer.new()
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.add_theme_constant_override("margin_right", 14)
	inset.add_theme_constant_override("margin_bottom", 12)
	inset.add_theme_constant_override("margin_top", 3)
	inset.add_theme_constant_override("margin_left", 3)
	_scroll.add_child(inset)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 4)
	inset.add_child(_list)

	_build_info(columns)

	add_footer_space()
	_hints = UiTheme.label("", UiTheme.CAPTION)
	footer.add_child(_hints)
	add_footer_space()
	_reset_page = UiTheme.button("Reset this page", _ask_reset)
	footer.add_child(_reset_page)

	Settings.value_changed.connect(_on_setting_changed)
	if UiRuntime.instance != null:
		UiRuntime.instance.device_changed.connect(_update_hints.unbind(1))
	_update_hints()
	show_page(&"display")


func first_focus() -> Control:
	return _tabs[page]


func on_closed() -> void:
	Settings.save_if_needed()


func _build_info(columns: HBoxContainer) -> void:
	_info = PanelContainer.new()
	_info.theme_type_variation = UiTheme.CARD
	_info.custom_minimum_size.x = 290
	_info.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	columns.add_child(_info)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	_info.add_child(box)
	_info_title = UiTheme.label("", UiTheme.HEADING)
	_info_text = UiTheme.label("", UiTheme.DIM)
	_info_reason = UiTheme.label("", &"", UiTheme.warn())
	for l: Label in [_info_title, _info_text, _info_reason]:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 250
		box.add_child(l)
	_info_cost = VBoxContainer.new()
	box.add_child(_info_cost)
	_info_cost.add_child(UiTheme.label("Cost in frame rate", UiTheme.CAPTION))
	_info_scale = InstrumentScale.new()
	_info_scale.major = 3
	_info_scale.minor = 6
	_info_cost.add_child(_info_scale)
	_info_cost_text = UiTheme.label("")
	_info_cost.add_child(_info_cost_text)
	_info_default = UiTheme.label("", UiTheme.CAPTION)
	_info_default.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_info_default)


# --- Pages ------------------------------------------------------------------------------------

func show_page(id: StringName) -> void:
	_tabs[id].button_pressed = true
	if id == page:
		return
	page = id
	rows.clear()
	bindings_page = null
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_scroll.scroll_vertical = 0
	_info.visible = id != BINDINGS
	peek.emit(false)
	if id == BINDINGS:
		bindings_page = KeyBindingsPage.new()
		bindings_page.host = self
		_list.add_child(bindings_page)
		return
	var section := ""
	for def in Settings.definitions():
		if def.page != id or def.hidden:
			continue
		if def.section != section:
			section = def.section
			_list.add_child(_section_header(section))
		var row := SettingRow.new(def.key)
		row.noticed.connect(_show_info)
		row.chosen.connect(choose)
		rows[def.key] = row
		_list.add_child(row)
	_show_info(rows.keys()[0])


static func _section_header(text: String) -> Control:
	var box := MarginContainer.new()
	box.add_theme_constant_override("margin_top", 14)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 14)
	box.add_child(line)
	line.add_child(UiTheme.label(text, UiTheme.CAPTION))
	var rule := HSeparator.new()
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(rule)
	return box


func _show_info(key: StringName) -> void:
	_noticed = key
	peek.emit(key == &"display/brightness")
	var def := Settings.definition(key)
	_info_title.text = def.label
	_info_text.text = def.help
	_info_reason.text = Settings.inactive_reason(key)
	_info_reason.add_theme_color_override("font_color", UiTheme.warn())
	_info_reason.visible = not _info_reason.text.is_empty()
	_info_cost.visible = def.page in [&"display", &"graphics"]
	_info_scale.value = def.cost / 3.0
	_info_cost_text.text = ["None", "Low", "Medium", "High"][def.cost]
	_info_default.text = "Default: " + Settings.text_of(key, def.default)


func _update_hints() -> void:
	if UiRuntime.using_gamepad:
		_hints.text = "%s / %s  change page     %s  default     %s  back" % ["pad:9", "pad:10", "pad:2", "pad:1"].map(GameInput.describe)
	else:
		_hints.text = "Page Up / Page Down  change page     Delete  default     Esc  back"


# --- Changing -----------------------------------------------------------------------------------

## What a row does when the player picks a value.
func choose(key: StringName, value: Variant) -> void:
	if key in Settings.TRIAL_KEYS and value != Settings.get_value(key):
		Settings.begin_trial(key)
		Settings.set_value(key, value)
		_ask_to_keep()
		return
	Settings.set_value(key, value)
	match key:
		&"audio/master":
			_preview(AudioBuses.MASTER)
		&"audio/music":
			_preview(AudioBuses.MUSIC)
		&"audio/effects":
			_preview(AudioBuses.EFFECTS)
		&"audio/engine":
			_preview(AudioBuses.ENGINE)
		&"controls/vibration":
			GamepadRumble.pulse(0.5, 0.7, 0.25, true)


func _preview(bus: StringName) -> void:
	if UiRuntime.instance != null:
		UiRuntime.instance.preview(bus)


func _ask_to_keep() -> void:
	if trial_dialog != null:
		return
	trial_dialog = MenuDialog.ask(self, "Keep this display setting?", "", [
		["Keep", func() -> void: Settings.commit_trial(), UiTheme.PRIMARY],
		["Revert", func() -> void: Settings.revert_trial()]])
	trial_dialog.count_down(CONFIRM_SECONDS, "The previous setting returns in %d seconds.")
	trial_dialog.closed.connect(func() -> void: trial_dialog = null)


func _ask_reset() -> void:
	if page == BINDINGS:
		bindings_page.ask_reset_all()
		return
	MenuDialog.ask(self, "Reset this page?", "All options on the page \"%s\" return to their defaults." % _tabs[page].text, [
		["Reset", _reset_current_page, UiTheme.DANGER], ["Cancel", Callable()]])


func _reset_current_page() -> void:
	var trial := false
	for key in Settings.TRIAL_KEYS:
		if key.begins_with(page) and not Settings.is_default(key):
			Settings.begin_trial(key)
			trial = true
	Settings.reset_page(page)
	if trial:
		_ask_to_keep()


func _on_setting_changed(_key: StringName, _value: Variant) -> void:
	for row: SettingRow in rows.values():
		row.refresh()
	if rows.has(_noticed):
		_show_info(_noticed)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or focus_behavior_recursive == Control.FOCUS_BEHAVIOR_DISABLED:
		return
	var by := 0
	if event is InputEventJoypadButton and event.pressed:
		by = int(event.button_index == JOY_BUTTON_RIGHT_SHOULDER) - int(event.button_index == JOY_BUTTON_LEFT_SHOULDER)
	elif event is InputEventKey and event.pressed:
		by = int(event.keycode == KEY_PAGEDOWN) - int(event.keycode == KEY_PAGEUP)
	if by == 0:
		return
	get_viewport().set_input_as_handled()
	var ids := _tabs.keys()
	var next: StringName = ids[posmod(ids.find(page) + by, ids.size())]
	show_page(next)
	_tabs[next].grab_focus()
	UiRuntime.play(&"click")
