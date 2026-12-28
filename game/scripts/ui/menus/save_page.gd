class_name SavePage
extends MenuPage
## Save and load screen: slots on the left, details of the selected one on the right.

## The player saved into a slot.
signal saved(slot: String)
## The player wants to play this save. The owner of the page loads it.
signal load_requested(slot: String)

var saving := false
## Goes into the file with the next save.
var picture: Image
## Set to a question that must be answered before loading, "" = load at once.
var unsaved_warning := ""

var selected := ""
var _saves: Array[Dictionary] = []
var _list: VBoxContainer
var _buttons: Dictionary[String, Button] = {}
var _details: VBoxContainer
var _picture_box: TextureRect
var _no_picture: Label
var _name: Label
var _facts: GridContainer
var _action: Button
var _delete: Button
var _new: Button


func _init(save_mode := false) -> void:
	super()
	saving = save_mode


func _ready() -> void:
	build_frame("Save game" if saving else "Load game")
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 32)
	content.add_child(columns)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(left)
	if saving:
		_new = UiTheme.button("New save...", ask_name, UiTheme.PRIMARY)
		left.add_child(_new)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	left.add_child(scroll)
	var inset := MarginContainer.new()
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "top", "bottom"]:
		inset.add_theme_constant_override("margin_" + side, 3)
	inset.add_theme_constant_override("margin_right", 14)
	scroll.add_child(inset)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 4)
	inset.add_child(_list)

	var card := PanelContainer.new()
	card.theme_type_variation = UiTheme.CARD
	card.custom_minimum_size.x = 500
	card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	columns.add_child(card)
	_details = VBoxContainer.new()
	_details.add_theme_constant_override("separation", 14)
	card.add_child(_details)
	var frame := PanelContainer.new()
	frame.theme_type_variation = UiTheme.WELL
	frame.add_theme_stylebox_override("panel", UiTheme.box(Color(0, 0.004, 0.008, 0.6), UiTheme.LINE, 0, 1.0))
	_details.add_child(frame)
	_picture_box = TextureRect.new()
	# On a small screen the picture gives way, so the facts and the footer stay visible.
	var fit := func() -> void: _picture_box.custom_minimum_size = Vector2(466, clampf(size.y - 550.0, 100.0, 262.0))
	resized.connect(fit)
	fit.call()
	_picture_box.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture_box.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	frame.add_child(_picture_box)
	_no_picture = UiTheme.label("No picture", UiTheme.CAPTION)
	_no_picture.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	frame.add_child(_no_picture)
	_name = UiTheme.label("", UiTheme.HEADING)
	_name.clip_text = true
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_details.add_child(_name)
	_facts = GridContainer.new()
	_facts.columns = 2
	_facts.add_theme_constant_override("h_separation", 28)
	_details.add_child(_facts)

	add_footer_space()
	_delete = UiTheme.button("Delete", ask_delete, UiTheme.DANGER)
	footer.add_child(_delete)
	_action = UiTheme.button("Overwrite" if saving else "Load", act, UiTheme.PRIMARY)
	_action.custom_minimum_size.x = 150
	footer.add_child(_action)
	refresh()


func first_focus() -> Control:
	if saving:
		return _new
	return _buttons.get(selected, footer.get_child(0))


func refresh() -> void:
	_saves = Game.list_saves()
	_buttons.clear()
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	var group := ButtonGroup.new()
	for header in _saves:
		var button := _slot_button(header)
		button.button_group = group
		_list.add_child(button)
		_buttons[header.slot] = button
	if _saves.is_empty():
		_list.add_child(UiTheme.label("No saved games yet.", UiTheme.DIM))
	select(selected if _buttons.has(selected) else (_saves[0].slot if not _saves.is_empty() else ""))


func _slot_button(header: Dictionary) -> Button:
	var button := UiTheme.button("", Callable(), UiTheme.NAV)
	button.toggle_mode = true
	button.custom_minimum_size.y = 62
	button.focus_entered.connect(select.bind(header.slot))
	button.pressed.connect(select.bind(header.slot))
	button.gui_input.connect(func(event: InputEvent) -> void:
		var double_click: bool = event is InputEventMouseButton and event.double_click and event.button_index == MOUSE_BUTTON_LEFT
		if double_click or event.is_action_pressed(&"ui_accept"):
			button.accept_event()
			act()
		elif event.is_action_pressed(&"ui_text_delete"):
			button.accept_event()
			ask_delete())
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 20
	line.offset_right = -16
	button.add_child(line)
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	names.add_theme_constant_override("separation", 0)
	names.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(names)
	var title := UiTheme.label(SaveFiles.label(header.slot))
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	names.add_child(title)
	names.add_child(UiTheme.label(header.get("sector", ""), UiTheme.CAPTION))
	var numbers := VBoxContainer.new()
	numbers.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	numbers.add_theme_constant_override("separation", 0)
	numbers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(numbers)
	for text in [UiTheme.credits(int(header.get("credits", 0))), SaveFiles.date(header.unix_time)]:
		var l := UiTheme.label(text, UiTheme.CAPTION if numbers.get_child_count() else &"")
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		numbers.add_child(l)
	return button


func select(slot: String) -> void:
	selected = slot
	if _buttons.has(slot):
		_buttons[slot].button_pressed = true
	_details.get_parent().visible = not slot.is_empty()
	_delete.disabled = slot.is_empty()
	_action.disabled = slot.is_empty() or (saving and SaveFiles.is_automatic(slot))
	_action.tooltip_text = "Quick saves and autosaves are written by the game." if saving and SaveFiles.is_automatic(slot) else ""
	if slot.is_empty():
		return
	var header: Dictionary = _saves[_saves.find_custom(func(h: Dictionary) -> bool: return h.slot == slot)]
	_picture_box.texture = SaveFiles.load_picture(slot)
	_no_picture.visible = _picture_box.texture == null
	_name.text = SaveFiles.label(slot)
	for child in _facts.get_children():
		_facts.remove_child(child)
		child.queue_free()
	var profile: Dictionary = header.get("profile", {})
	_fact("Pilot", header.get("pilot", ""))
	_fact("Sector", header.get("sector", ""))
	_fact("Credits", UiTheme.credits(int(header.get("credits", 0))))
	_fact("Time played", SaveFiles.duration(header.get("play_time", 0.0)))
	if profile.has("difficulty"):
		_fact("Difficulty", NewGameOptions.find(NewGameOptions.DIFFICULTIES, profile.difficulty).label)
	_fact("Saved", SaveFiles.date(header.unix_time))


func _fact(title: String, value: String) -> void:
	if value.is_empty():
		return
	_facts.add_child(UiTheme.label(title, UiTheme.DIM))
	_facts.add_child(UiTheme.label(value))


# --- Actions ------------------------------------------------------------------------------------

func act() -> void:
	if selected.is_empty() or _action.disabled:
		return
	if saving:
		_ask_overwrite(selected)
	elif unsaved_warning.is_empty():
		load_requested.emit(selected)
	else:
		MenuDialog.ask(self, "Load \"%s\"?" % SaveFiles.label(selected), unsaved_warning, [
			["Load", func() -> void: load_requested.emit(selected), UiTheme.PRIMARY], ["Cancel", Callable()]])


func ask_name() -> void:
	var field := LineEdit.new()
	field.max_length = 40
	field.text = _suggest_name()
	field.select_all_on_focus = true
	var dialog: MenuDialog
	var confirm := func() -> void: save_as(field.text)
	dialog = MenuDialog.ask(self, "New save", "Name of the save", [["Save", confirm, UiTheme.PRIMARY], ["Cancel", Callable()]])
	dialog.add_content(field)
	field.text_submitted.connect(func(_t: String) -> void: dialog.press(0))


func _suggest_name() -> String:
	var ship := Game.sim.player_ship() if Game.sim != null else null
	var base: String = Game.sim.sectors[ship.sector_id].name if ship != null else "Save"
	var i := 1
	while SaveFiles.exists("%s %d" % [base, i]):
		i += 1
	return "%s %d" % [base, i]


func save_as(slot: String) -> void:
	slot = slot.strip_edges()
	if slot.is_empty():
		slot = _suggest_name()
	if SaveFiles.is_automatic(slot.to_lower()):
		slot += " (manual)"
	if SaveFiles.exists(slot):
		_ask_overwrite(slot)
	else:
		_write(slot)


func _ask_overwrite(slot: String) -> void:
	MenuDialog.ask(self, "Overwrite \"%s\"?" % SaveFiles.label(slot), "The game saved there is lost.", [
		["Overwrite", _write.bind(slot), UiTheme.DANGER], ["Cancel", Callable()]])


func _write(slot: String) -> void:
	var error := SaveFiles.save(slot, picture)
	if not error.is_empty():
		show_error("The game was not saved", error)
		return
	UiRuntime.play(&"confirm")
	selected = slot
	refresh()
	if _buttons.has(slot):
		_buttons[slot].grab_focus()
	saved.emit(slot)


func show_error(title: String, text: String) -> void:
	UiRuntime.play(&"error")
	MenuDialog.ask(self, title, text + ".", [["Close", Callable()]])


func ask_delete() -> void:
	if selected.is_empty():
		return
	MenuDialog.ask(self, "Delete \"%s\"?" % SaveFiles.label(selected), "This cannot be undone.", [
		["Delete", delete_selected, UiTheme.DANGER], ["Cancel", Callable()]])


func delete_selected() -> void:
	var at := _buttons.keys().find(selected)
	SaveFiles.delete(selected)
	refresh()
	if not _buttons.is_empty():
		_buttons.values()[mini(at, _buttons.size() - 1)].grab_focus()
	else:
		(_new if saving else footer.get_child(0) as Control).grab_focus()
