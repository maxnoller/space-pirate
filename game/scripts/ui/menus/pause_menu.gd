class_name PauseMenu
extends CanvasLayer
## Esc in the game: closes the open screen, else pauses and shows this menu. Also owns quick save,
## quick load and autosave, because it knows how long ago the last save was.

signal opened
signal resumed

## Off in capture mode and while the scene is still loading.
var enabled := false
var stack: MenuStack
var list: NeedleList

var _shade: ColorRect
var _status: GridContainer
var _picture: Image
var _since_save := 0.0
var _since_autosave := 0.0
var _ever_saved := Game.loaded_from > 0.0
## Age of the save at the moment it was loaded.
var _save_age := maxf(Time.get_unix_time_from_system() - Game.loaded_from, 0.0)
var _mouse_was_captured := false


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false


func is_open() -> bool:
	return visible


func _process(delta: float) -> void:
	if get_tree().paused or not enabled:
		return
	_since_save += delta
	_since_autosave += delta
	var minutes: int = Settings.get_value(&"gameplay/autosave")
	if minutes > 0 and _since_autosave >= minutes * 60.0:
		_since_autosave = 0.0
		var error := SaveFiles.save(SaveFiles.next_auto_slot())
		_after_save(error, "AUTOSAVED")


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	if visible:
		if stack.depth() <= 1 and not stack.has_dialog() \
				and (event.is_action_pressed(GameInput.PAUSE_MENU) or event.is_action_pressed(&"ui_cancel")):
			get_viewport().set_input_as_handled()
			UiRuntime.play(&"back")
			resume()
	elif event.is_action_pressed(GameInput.PAUSE_MENU):
		get_viewport().set_input_as_handled()
		var screens := get_parent().get_node_or_null(^"Screens")
		if screens != null and screens.is_open():
			screens.close()
		else:
			open()
	elif event.is_action_pressed(GameInput.QUICK_SAVE):
		quick_save()
	elif event.is_action_pressed(GameInput.QUICK_LOAD):
		quick_load()


# --- Opening and closing ------------------------------------------------------------------------

func open() -> void:
	if visible:
		return
	_picture = SaveFiles.grab_picture(get_viewport())
	_show_hud(false)
	if stack == null:
		_build()
	visible = true
	_mouse_was_captured = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	UiRuntime.play(&"click")
	_update_status()
	list.first().grab_focus()
	opened.emit()


func resume() -> void:
	if not visible:
		return
	stack.reset()
	visible = false
	_show_hud(true)
	get_tree().paused = false
	Settings.save_if_needed()
	var input := get_parent().get_node_or_null(^"PlayerInput") as PlayerFlightInput
	var screens := get_parent().get_node_or_null(^"Screens")
	if input != null and not input.scripted and (screens == null or not screens.is_open()):
		input.resume_control()
	resumed.emit()


func _build() -> void:
	_shade = ColorRect.new()
	_shade.color = Color(UiTheme.BG, 0.80)
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_shade)
	stack = MenuStack.new()
	stack.theme = UiTheme.get_theme()
	add_child(stack)
	stack.changed.connect(func() -> void:
		_shade.color.a = 0.80 if stack.depth() <= 1 else 0.93
		_update_status())
	var page := MarginContainer.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		page.add_theme_constant_override("margin_" + side, 96)
	page.add_theme_constant_override("margin_top", 72)
	page.add_theme_constant_override("margin_bottom", 48)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 48)
	page.add_child(row)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 36)
	row.add_child(column)
	column.add_child(UiTheme.label("Paused", UiTheme.TITLE))
	list = NeedleList.new()
	list.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	list.custom_minimum_size.x = 380
	column.add_child(list)
	list.add_entry("Resume", resume).set_meta(&"sound", &"back")
	list.add_entry("Save", open_save)
	list.add_entry("Load", open_load)
	list.add_entry("Settings", open_settings)
	list.add_entry("Controls", open_controls)
	list.add_entry("Main menu", ask_leave.bind(false))
	list.add_entry("Quit", ask_leave.bind(true))
	var card := PanelContainer.new()
	card.theme_type_variation = UiTheme.CARD
	card.custom_minimum_size.x = 400
	card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(card)
	_status = GridContainer.new()
	_status.columns = 2
	_status.add_theme_constant_override("h_separation", 32)
	card.add_child(_status)
	stack.open(page)


func _update_status() -> void:
	for child in _status.get_children():
		_status.remove_child(child)
		child.queue_free()
	var sim := Game.sim
	if sim == null:
		_status.get_parent().visible = false
		return
	var ship := sim.player_ship()
	if ship != null:
		_fact("Pilot", ship.pilot_name)
		_fact("Ship", ship.name)
		_fact("Sector", sim.sectors[ship.sector_id].name)
	_fact("Credits", UiTheme.credits(sim.credits))
	_fact("Time played", SaveFiles.duration(sim.time))
	if Game.profile.has("difficulty"):
		_fact("Difficulty", NewGameOptions.find(NewGameOptions.DIFFICULTIES, Game.profile.difficulty).label)
	_fact("Last save", SaveFiles.ago(_since_save + _save_age) if _ever_saved else "not saved yet")


func _fact(title: String, value: String) -> void:
	if value.is_empty():
		return
	_status.add_child(UiTheme.label(title, UiTheme.DIM))
	_status.add_child(UiTheme.label(value))


# --- Pages -----------------------------------------------------------------------------------------

func open_settings() -> SettingsMenu:
	var page := SettingsMenu.new()
	page.peek.connect(func(on: bool) -> void: _shade.color.a = 0.45 if on else 0.93)
	stack.open(page)
	return page


func open_controls() -> void:
	var page := ControlsPage.new()
	page.change_requested.connect(func() -> void: open_settings().show_page(SettingsMenu.BINDINGS))
	stack.open(page)


func open_save() -> void:
	var page := SavePage.new(true)
	page.picture = _picture
	page.saved.connect(func(_slot: String) -> void: _after_save("", ""))
	stack.open(page)


func open_load() -> void:
	var page := SavePage.new(false)
	page.unsaved_warning = _unsaved_text()
	page.load_requested.connect(func(slot: String) -> void:
		var error := play_save(slot)
		if not error.is_empty():
			page.show_error("The game could not be loaded", error))
	stack.open(page)


## "" when nothing worth mentioning would be lost.
func _unsaved_text() -> String:
	if _since_save < 5.0:
		return ""
	return "Your progress since the last save (%s) will be lost." % SaveFiles.ago(_since_save) if _ever_saved \
		else "This game has not been saved. Your progress will be lost."


func ask_leave(to_desktop: bool) -> void:
	var leave := _quit if to_desktop else LoadingScreen.enter_menu.bind(get_tree())
	var warning := _unsaved_text()
	if warning.is_empty():
		leave.call()
		return
	MenuDialog.ask(stack.top(), "Quit the game?" if to_desktop else "Leave to the main menu?", warning, [
		["Save first", func() -> void:
			var error := SaveFiles.save(SaveFiles.QUICK, _picture)
			if error.is_empty():
				leave.call()
			else:
				MenuDialog.ask(stack.top(), "The game was not saved", error + ".", [["Close", Callable()]]), UiTheme.PRIMARY],
		["Leave without saving", leave, UiTheme.DANGER],
		["Cancel", Callable()]])


func _quit() -> void:
	Settings.save_if_needed()
	get_tree().quit()


# --- Saving -----------------------------------------------------------------------------------------

func quick_save() -> void:
	_after_save(SaveFiles.save(SaveFiles.QUICK, SaveFiles.grab_picture(get_viewport())), "GAME SAVED")


func quick_load() -> void:
	if not SaveFiles.exists(SaveFiles.QUICK):
		_toast("NO QUICK SAVE YET")
		return
	var error := play_save(SaveFiles.QUICK)
	if not error.is_empty():
		_toast(error.to_upper())


func play_save(slot: String) -> String:
	var error := Game.load_game(slot)
	if error.is_empty():
		enabled = false
		LoadingScreen.enter_game(get_tree())
	return error


func _after_save(error: String, message: String) -> void:
	if error.is_empty():
		_since_save = 0.0
		_save_age = 0.0
		_since_autosave = 0.0
		_ever_saved = true
		if not message.is_empty():
			UiRuntime.play(&"confirm")
	else:
		message = error.to_upper()
		UiRuntime.play(&"error")
	if not message.is_empty():
		_toast(message)


## The instruments would shine through the pages.
func _show_hud(on: bool) -> void:
	var hud := get_parent().get_node_or_null(^"HUD") as CanvasLayer
	if hud != null:
		hud.visible = on


func _toast(text: String) -> void:
	var hud := get_parent().get_node_or_null(^"HUD") as Hud
	if hud != null and hud.overlay != null:
		hud.overlay.toast(text)
