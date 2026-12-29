class_name MainMenu
extends Node3D
## The start scene. `-- --skip-menu` and `-- --capture` go straight into the game.

## --skip-menu works once; "Main menu" in the pause menu still leads here.
static var _skipped := false

var backdrop: MenuBackdrop
var stack: MenuStack
var root_page: Control
var list: NeedleList
var warmup: ShaderWarmup

var _shade: TextureRect
var _dim: ColorRect


func _enter_tree() -> void:
	Settings.start(get_tree())


func _ready() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if Settings.is_capturing():
		get_tree().change_scene_to_file.call_deferred(LoadingScreen.MAIN_SCENE)
		return
	if "--skip-menu" in OS.get_cmdline_user_args() and not _skipped:
		_skipped = true
		NewGameOptions.start({seed = NewGameOptions.random_seed()})
		LoadingScreen.enter_game(get_tree())
		return
	_build()


func _build() -> void:
	backdrop = MenuBackdrop.new()
	backdrop.name = "Backdrop"
	add_child(backdrop)
	var binder := SettingsBinder.new()
	binder.space_env = backdrop.space_env
	binder.dust = backdrop.dust
	add_child(binder)
	_build_sound()

	var layer := CanvasLayer.new()
	add_child(layer)
	_shade = TextureRect.new()
	_shade.texture = _gradient()
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shade.stretch_mode = TextureRect.STRETCH_SCALE
	_shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_shade)
	_dim = ColorRect.new()
	_dim.color = Color(UiTheme.BG, 0.90)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.modulate.a = 0.0
	layer.add_child(_dim)
	stack = MenuStack.new()
	stack.theme = UiTheme.get_theme()
	layer.add_child(stack)
	root_page = _build_root()
	stack.open(root_page)
	stack.changed.connect(_on_stack_changed)

	warmup = ShaderWarmup.new()
	warmup.name = "ShaderWarmup"
	warmup.space_env = backdrop.space_env
	add_child(warmup)
	warmup.start()


func _build_sound() -> void:
	for entry: Array in [["menu_music", AudioBuses.MUSIC, -9.0], ["engine_idle", AudioBuses.ENGINE, -20.0]]:
		var player := AudioStreamPlayer.new()
		var stream := (load(UiRuntime.DIR + entry[0] + ".wav") as AudioStreamWAV).duplicate() as AudioStreamWAV
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = int(stream.get_length() * stream.mix_rate)
		player.stream = stream
		player.bus = entry[1]
		player.volume_db = entry[2]
		add_child(player)
		player.play()


static func _gradient() -> Texture2D:
	var ramp := Gradient.new()
	ramp.set_color(0, Color(UiTheme.BG, 0.88))
	ramp.set_color(1, Color(UiTheme.BG, 0.0))
	ramp.add_point(0.45, Color(UiTheme.BG, 0.55))
	var texture := GradientTexture2D.new()
	texture.gradient = ramp
	texture.fill_to = Vector2(0.62, 0.0)
	return texture


func _build_root() -> Control:
	var page := MarginContainer.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_theme_constant_override("margin_left", 96)
	page.add_theme_constant_override("margin_top", 72)
	page.add_theme_constant_override("margin_bottom", 48)
	page.add_theme_constant_override("margin_right", 64)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 0)
	page.add_child(column)
	var title := UiTheme.label("Space Pirate", UiTheme.TITLE)
	title.add_theme_font_size_override("font_size", 74)
	column.add_child(title)
	var space := Control.new()
	space.custom_minimum_size.y = 24
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	space.size_flags_stretch_ratio = 0.8
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(space)

	list = NeedleList.new()
	list.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	list.custom_minimum_size.x = 420
	column.add_child(list)
	fill_list()

	var rest := Control.new()
	rest.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rest.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(rest)
	column.add_child(UiTheme.label("Prototype", UiTheme.CAPTION))
	return page


func fill_list() -> void:
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	list._entries.clear()
	var saves := Game.list_saves()
	if not saves.is_empty():
		var last := saves[0]
		list.add_entry("Continue", play_save.bind(last.slot), "%s, %s" % [last.get("sector", ""), SaveFiles.ago(Time.get_unix_time_from_system() - last.unix_time)])
	list.add_entry("New game", open_new_game)
	if not saves.is_empty():
		list.add_entry("Load", open_load)
	list.add_entry("Settings", open_settings)
	list.add_entry("Credits", func() -> void: stack.open(CreditsPage.new()))
	list.add_entry("Quit", quit)


func _on_stack_changed() -> void:
	var at_root := stack.depth() <= 1
	if at_root:
		_refresh_after_page()
	backdrop.stage = 1.0 if at_root else 0.0
	_set_dim(0.0 if at_root else 1.0)


## 1 = a page is open, the picture behind it steps back.
func _set_dim(goal: float) -> void:
	if Settings.get_value(&"accessibility/reduced_motion"):
		_dim.modulate.a = goal
	else:
		create_tween().tween_property(_dim, "modulate:a", goal, 0.25)


## The saves may have changed: rebuild the list, keep the entry.
func _refresh_after_page() -> void:
	var focus := get_viewport().gui_get_focus_owner() as Button
	var text := focus.text if focus != null else ""
	fill_list()
	var target := list.first()
	for entry in list._entries:
		if entry.text == text:
			target = entry
	target.grab_focus()


func open_settings() -> SettingsMenu:
	var page := SettingsMenu.new()
	page.peek.connect(func(on: bool) -> void: _set_dim(0.3 if on else 1.0))
	stack.open(page)
	return page


func open_new_game() -> void:
	var page := NewGamePage.new()
	page.started.connect(func(options: Dictionary) -> void:
		NewGameOptions.start(options)
		LoadingScreen.enter_game(get_tree()))
	stack.open(page)


func open_load() -> void:
	var page := SavePage.new(false)
	page.load_requested.connect(play_save)
	stack.open(page)


func play_save(slot: String) -> void:
	var error := Game.load_game(slot)
	if error.is_empty():
		LoadingScreen.enter_game(get_tree())
		return
	UiRuntime.play(&"error")
	MenuDialog.ask(stack.top(), "The game could not be loaded", error + ".", [["Close", Callable()]])


func quit() -> void:
	Settings.save_if_needed()
	get_tree().quit()
