extends SceneTree
## Tests for settings, bindings, menus, saving and the way from menu to game and back.
##   godot-standard-4.6.2 --headless --path game --fixed-fps 60 -s res://tests/test_menus.gd
## With a display (no --headless) the window settings are checked too. Exit code 0 = pass.

const TEST_FILE := "user://test_settings.cfg"

var _passed := 0
var _failed := 0
## Automatic slots of the player, put back at the end.
var _kept_files: Dictionary[String, PackedByteArray] = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_keep_player_files()
	Settings.start(self)
	await _frames(2)
	print("== Settings ==")
	_test_table()
	_test_round_trip()
	_test_signals()
	_test_broken_files()
	_test_presets()
	_test_trial_file()
	_test_ui_scale()
	print("== Bindings ==")
	_test_binding_codes()
	_test_conflicts()
	_test_binding_file()
	_test_toggle_latch()
	print("== Menus ==")
	await _test_flow()
	if DisplayServer.get_name() != "headless":
		print("== Window ==")
		await _test_window()
	Settings.use_file("")
	DirAccess.remove_absolute(TEST_FILE)
	_restore_player_files()
	print("== %d passed, %d failed ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


# --- helpers ------------------------------------------------------------------------------------

func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  PASS ", label)
	else:
		_failed += 1
		print("  FAIL ", label)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _wait_until(condition: Callable, frames := 1200) -> bool:
	for i in frames:
		if condition.call():
			return true
		await process_frame
	return false


func _keep_player_files() -> void:
	for slot in [SaveFiles.QUICK, "autosave_1", "autosave_2", "autosave_3"]:
		for path in [Game.slot_path(slot), SaveFiles.picture_path(slot)]:
			if FileAccess.file_exists(path):
				_kept_files[path] = FileAccess.get_file_as_bytes(path)


func _restore_player_files() -> void:
	for slot in [SaveFiles.QUICK, "autosave_1", "autosave_2", "autosave_3", "unit test menu"]:
		SaveFiles.delete(slot)
	for path in _kept_files:
		FileAccess.open(path, FileAccess.WRITE).store_buffer(_kept_files[path])


func _press(key: Key) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = key
		ev.physical_keycode = key
		ev.pressed = down
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		await process_frame


func _pad(button: JoyButton) -> void:
	for down in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = button
		ev.pressed = down
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		await process_frame


## A valid value that differs from the default.
func _other_value(key: StringName) -> Variant:
	var def := Settings.definition(key)
	match def.type:
		&"toggle":
			return not def.default
		&"range":
			return def.min if def.default != def.min else def.max
	for option: Array in Settings.options_of(key):
		if option[0] != def.default:
			return option[0]
	return def.default


# --- Settings ------------------------------------------------------------------------------------

func _test_table() -> void:
	var complete := true
	var keys := {}
	for def in Settings.definitions():
		var key: StringName = def.key
		var ok: bool = not keys.has(key) and not def.label.is_empty() and def.help.length() > 10 \
			and Settings.sanitize(key, def.default) == def.default and def.cost in [0, 1, 2, 3] \
			and Settings.PAGES.any(func(p: Array) -> bool: return p[0] == def.page) and "—" not in def.help
		keys[key] = true
		if not ok:
			complete = false
			print("    bad definition: ", key)
	_check(complete and keys.size() > 50, "%d settings have a page, a description and a valid default" % keys.size())
	var hidden := Settings.definitions().filter(func(d: Dictionary) -> bool: return d.hidden).map(func(d: Dictionary) -> StringName: return d.key)
	_check(hidden == [&"audio/voice", &"accessibility/subtitles"], "only settings without a consumer are hidden")


## Both names must reach a listener exactly once: `changed` collides with a signal of the script resource.
func _test_signals() -> void:
	var heard: Array[String] = []
	var a := func(key: StringName, _value: Variant) -> void: heard.append("a " + key)
	var b := func(key: StringName, _value: Variant) -> void: heard.append("b " + key)
	Settings.value_changed.connect(a)
	Settings.changed.connect(b)
	Settings.set_value(&"display/fov_chase", 71.0)
	Settings.set_value(&"display/fov_chase", 71.0)
	Settings.value_changed.disconnect(a)
	Settings.changed.disconnect(b)
	heard.sort()
	_check(", ".join(heard) == "a display/fov_chase, b display/fov_chase", "listeners hear a change once under both names")
	Settings.set_value(&"display/fov_chase", Settings.default_of(&"display/fov_chase"))


func _test_round_trip() -> void:
	DirAccess.remove_absolute(TEST_FILE)
	Settings.use_file(TEST_FILE)
	var wanted := {}
	for def in Settings.definitions():
		if def.page != &"graphics" and def.key not in Settings.TRIAL_KEYS and def.key != &"audio/device":
			wanted[def.key] = _other_value(def.key)
	wanted[&"graphics/shadows"] = &"off"
	wanted[&"display/resolution"] = &"1920x1080"
	for key: StringName in wanted:
		Settings.set_value(key, wanted[key])
	Settings.save()
	Settings.use_file("")
	_check(wanted.keys().all(func(k: StringName) -> bool: return Settings.is_default(k)), "without a file everything is at its default")
	Settings.use_file(TEST_FILE)
	var wrong := wanted.keys().filter(func(k: StringName) -> bool:
		return Settings.get_value(k) != wanted[k] or typeof(Settings.get_value(k)) != typeof(wanted[k]))
	_check(wrong.is_empty(), "all %d changed values survive saving and loading %s" % [wanted.size(), wrong])
	_check(Settings.get_value(&"graphics/preset") == &"custom", "the preset is recognised as custom after loading")
	for page: Array in Settings.PAGES:
		Settings.reset_page(page[0])
	Settings.save()
	var config := ConfigFile.new()
	config.load(TEST_FILE)
	_check(config.get_value("meta", "version") == Settings.VERSION and config.get_sections().size() == 1, "defaults are not written, the version is")
	Settings.use_file("")


func _test_broken_files() -> void:
	var file := FileAccess.open(TEST_FILE, FileAccess.WRITE)
	file.store_string("[meta]\nversion=99\n[display]\nfov_cockpit=9000\nvsync=\"warp\"\nbrightness=\"bright\"\nfps_limit=61\nresolution=\"0x0\"\n" +
		"[controls]\nmouse_invert_pitch=true\nmouse_curve=nan\n[unknown]\nx=1\n[bindings]\nboost=PackedStringArray(\"key:abc\")\nfire=7\npause_menu=PackedStringArray(\"\", \"\", \"\", \"\")\n")
	file.close()
	Settings.use_file(TEST_FILE)
	_check(Settings.get_value(&"display/fov_cockpit") == 100.0 and Settings.get_value(&"display/vsync") == &"on"
		and Settings.get_value(&"display/brightness") == 100.0 and Settings.get_value(&"display/fps_limit") == 0
		and Settings.get_value(&"display/resolution") == &"1600x900" and Settings.get_value(&"controls/mouse_curve") == 1.5
		and Settings.get_value(&"controls/mouse_invert_pitch"), "nonsense in the file is corrected, the rest is kept")
	_check(GameInput.get_binding(GameInput.BOOST, 0) == "key:%d" % KEY_SHIFT and GameInput.get_binding(GameInput.PAUSE_MENU, 0) == "label:%d" % KEY_ESCAPE,
		"broken bindings fall back and the pause menu always keeps a key")
	Settings.use_file("")


func _test_presets() -> void:
	Settings.set_value(&"graphics/preset", &"low")
	_check(Settings.get_value(&"graphics/msaa") == &"off" and Settings.get_value(&"graphics/dust") == &"low", "a preset sets the single options")
	Settings.set_value(&"graphics/glow", &"high")
	_check(Settings.get_value(&"graphics/preset") == &"custom", "changing one option makes the preset custom")
	Settings.set_value(&"graphics/glow", &"low")
	_check(Settings.get_value(&"graphics/preset") == &"low", "changing it back restores the preset name")
	_check(GraphicsSettings.next_preset(&"custom") == &"low" and GraphicsSettings.next_preset(&"high") == &"low"
		and GraphicsSettings.next_preset(&"low") == &"medium", "F3 cycles through the presets")
	Settings.set_value(&"graphics/preset", &"high")


func _test_trial_file() -> void:
	DirAccess.remove_absolute(TEST_FILE)
	Settings.use_file(TEST_FILE)
	Settings.begin_trial(&"display/resolution")
	Settings.set_value(&"display/resolution", &"1280x720")
	Settings.save()
	var config := ConfigFile.new()
	config.load(TEST_FILE)
	_check(not config.has_section_key("display", "resolution"), "an unconfirmed display change is not saved")
	Settings.revert_trial()
	_check(Settings.get_value(&"display/resolution") == &"1600x900" and not Settings.has_trial(), "reverting brings the old size back")
	Settings.begin_trial(&"display/resolution")
	Settings.set_value(&"display/resolution", &"1280x720")
	Settings.commit_trial()
	Settings.save()
	config.load(TEST_FILE)
	_check(config.get_value("display", "resolution") == "1280x720", "a confirmed one is")
	Settings.use_file("")


func _test_ui_scale() -> void:
	_check(is_equal_approx(Settings.ui_factor(Vector2(1920, 1080), 100), 1.0) and is_equal_approx(Settings.ui_factor(Vector2(3840, 2160), 100), 2.0),
		"menus are twice as large in pixels on a 4K screen")
	var fits := true
	for window: Vector2 in [Vector2(1280, 720), Vector2(1920, 1080), Vector2(3440, 1440), Vector2(1920, 1200)]:
		for percent in [75, 100, 150]:
			var room := window / Settings.ui_factor(window, percent)
			fits = fits and room.x >= 1199.0 and room.y >= 674.0
	_check(fits, "no interface scale leaves too little room for a page")


# --- Bindings --------------------------------------------------------------------------------------

func _test_binding_codes() -> void:
	var ok := true
	for def in GameInput.actions():
		for code: String in def.defaults:
			if code.is_empty():
				continue
			var ev := GameInput.event_from_code(code)
			if ev is InputEventKey or ev is InputEventMouseButton or ev is InputEventJoypadButton:
				ev.pressed = true
			var back := GameInput.code_from_event(ev)
			ok = ok and back == code and not GameInput.describe(code).is_empty() and InputMap.event_is_action(ev, def.id)
	_check(ok, "every default binding is an event, a code and a readable name")
	var doubles := []
	for def in GameInput.actions():
		for slot in GameInput.SLOT_COUNT:
			if not GameInput.find_conflicts(def.id, slot, GameInput.get_binding(def.id, slot)).is_empty():
				doubles.append(def.id)
	_check(doubles.is_empty(), "the default bindings have no conflicts %s" % [doubles])
	_check(GameInput.describe("label:%d" % 0xD6) == "Ö" and GameInput.describe("label:%d" % 0xDF) == "ß", "umlaut keys have names")


func _test_conflicts() -> void:
	var w := "key:%d" % KEY_W
	var found := GameInput.find_conflicts(GameInput.BOOST, 0, w)
	_check(found.size() == 1 and found[0].action == GameInput.THRUST_FORWARD and found[0].slot == 0, "a conflict names the other action")
	_check(GameInput.find_conflicts(GameInput.BOOST, 0, "label:%d" % KEY_W).size() == 1, "the same key by position and by label is a conflict too")
	GameInput.take_binding(GameInput.BOOST, 1, w)
	_check(GameInput.get_binding(GameInput.THRUST_FORWARD, 0).is_empty() and GameInput.get_binding(GameInput.BOOST, 1) == w, "replacing takes the key away")
	var ev := GameInput.event_from_code(w)
	_check(InputMap.event_is_action(ev, GameInput.BOOST) and not InputMap.event_is_action(ev, GameInput.THRUST_FORWARD), "the engine follows the new binding")
	_check(GameInput.is_modified(GameInput.BOOST), "the action counts as modified")
	GameInput.reset(GameInput.BOOST)
	GameInput.reset(GameInput.THRUST_FORWARD)
	_check(not GameInput.is_modified(GameInput.BOOST) and GameInput.get_binding(GameInput.THRUST_FORWARD, 0) == w, "resetting an action restores it")


func _test_binding_file() -> void:
	DirAccess.remove_absolute(TEST_FILE)
	Settings.use_file(TEST_FILE)
	GameInput.set_binding(GameInput.FIRE, GameInput.Slot.KEY_2, "key:%d" % KEY_KP_0)
	GameInput.set_binding(GameInput.DOCK, GameInput.Slot.PAD_1, "axis:5:1")
	Settings.bindings_changed()
	Settings.save()
	Settings.use_file("")
	_check(GameInput.get_binding(GameInput.FIRE, 1).is_empty(), "bindings return to default without the file")
	Settings.use_file(TEST_FILE)
	_check(GameInput.get_binding(GameInput.FIRE, 1) == "key:%d" % KEY_KP_0 and GameInput.get_binding(GameInput.DOCK, 2) == "axis:5:1"
		and GameInput.export_bindings().size() == 2, "changed bindings survive saving and loading")
	Settings.use_file("")


func _test_toggle_latch() -> void:
	var down := GameInput.event_from_code("key:%d" % KEY_SHIFT) as InputEventKey
	down.pressed = true
	Settings.set_value(&"accessibility/boost_mode", &"toggle")
	GameInput.update_latches(down)
	var on := GameInput.is_held(GameInput.BOOST)
	GameInput.update_latches(down)
	_check(on and not GameInput.is_held(GameInput.BOOST), "boost can be switched on and off with single presses")
	Settings.set_value(&"accessibility/boost_mode", &"hold")
	GameInput.update_latches(down)
	_check(not GameInput.is_held(GameInput.BOOST), "in hold mode the key has to stay down")


# --- Menus --------------------------------------------------------------------------------------------

func _test_flow() -> void:
	Game.sim = _make_save()
	change_scene_to_file(LoadingScreen.MENU_SCENE)
	await _wait_until(_menu_ready)
	await _frames(5)
	var menu := current_scene as MainMenu
	_check(menu != null and root.gui_get_focus_owner() == menu.list.first(), "the main menu opens with the focus on its first entry")
	_check(menu.list.first().text == "Continue", "with a save there is something to continue")
	var orphans := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	await _test_menu_navigation(menu)
	await _test_settings_menu(menu)
	await _test_save_page(menu)
	await _test_small_layout(menu)
	await _frames(3)
	var menu_nodes := get_node_count()

	menu.open_new_game()
	var page := menu.stack.top() as NewGamePage
	page._name.text = "Test Pilot"
	page._seed.text = "77"
	page._cards[&"hauler"].pressed.emit()
	page._start.pressed.emit()
	_check(await _wait_until(func() -> bool: return current_scene != null and current_scene.scene_file_path == LoadingScreen.MAIN_SCENE),
		"New game leads into the game scene")
	await _frames(10)
	_check(Game.sim.seed_value == 77 and Game.sim.player_ship().pilot_name == "Test Pilot" and Game.sim.credits == 10000
		and Game.sim.ships_of(&"player").size() == 2, "the choices of the page reach the simulation")
	_check(await _wait_until(func() -> bool: return LoadingScreen.current == null and current_scene.warmup.is_done), "the loading screen goes away")
	_test_consumers()
	await _test_pause(current_scene)
	_check(await _wait_until(_menu_ready), "the pause menu leads back to the main menu")
	await _frames(10)
	_check(not paused and Game.sim == null, "nothing of the game keeps running")
	var entries := (current_scene as MainMenu).list.get_child_count()
	print("    nodes in the menu: %d before, %d after the game" % [menu_nodes, get_node_count()])
	_check(absi(get_node_count() - menu_nodes) <= entries and Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) <= orphans,
		"menu, game, menu leaves no nodes behind")
	SaveFiles.delete("unit test menu")
	(current_scene as MainMenu).queue_free()
	current_scene = null
	await _frames(3)


func _menu_ready() -> bool:
	var menu := current_scene as MainMenu
	return menu != null and menu.warmup != null and menu.warmup.is_done and LoadingScreen.current == null


func _make_save() -> GalaxySim:
	NewGameOptions.start({seed = 3, name = "Saver", scenario = &"frontier", difficulty = &"relaxed"})
	var lawless: SectorState = Game.sim.sectors[Game.sim.player_ship().sector_id]
	_check(Game.sim.credits == 120000 and lawless.security < 0.2, "the frontier start is rich and lawless")
	_check(SaveFiles.save("unit test menu") == "", "a game can be saved")
	var header: Dictionary = Game.list_saves()[0]
	_check(header.pilot == "Saver" and header.profile.difficulty == &"relaxed", "the save header names pilot and difficulty")
	_check(Game.sim.difficulty == &"easy", "a relaxed game reaches the simulation as an easy one")
	return null


func _test_menu_navigation(menu: MainMenu) -> void:
	await _press(KEY_DOWN)
	var second := root.gui_get_focus_owner() as Button
	_check(second != null and second.text == "New game", "the arrow keys move through the main menu")
	await _press(KEY_ENTER)
	_check(menu.stack.top() is NewGamePage, "Enter opens a page")
	await _press(KEY_ESCAPE)
	_check(menu.stack.depth() == 1 and (root.gui_get_focus_owner() as Button).text == "New game", "Esc goes back to the same entry")
	await _pad(JOY_BUTTON_DPAD_DOWN)
	await _pad(JOY_BUTTON_DPAD_DOWN)
	await _pad(JOY_BUTTON_A)
	_check(menu.stack.top() is SettingsMenu and UiRuntime.using_gamepad, "the gamepad opens the settings")


func _test_settings_menu(menu: MainMenu) -> void:
	var settings := menu.stack.top() as SettingsMenu
	await _pad(JOY_BUTTON_RIGHT_SHOULDER)
	_check(settings.page == &"graphics", "the shoulder buttons change the page")
	await _pad(JOY_BUTTON_B)
	_check(menu.stack.depth() == 1, "B goes back")
	menu.open_settings()
	settings = menu.stack.top() as SettingsMenu
	var shown := 0
	var reachable := true
	for entry: Array in Settings.PAGES:
		settings.show_page(entry[0])
		await _frames(2)
		shown += settings.rows.size()
		for row: SettingRow in settings.rows.values():
			var active := Settings.inactive_reason(row.key).is_empty()
			row.control.grab_focus()
			if active and not row.control.has_focus():
				reachable = false
				print("    cannot focus ", row.key)
	var visible_defs := Settings.definitions().filter(func(d: Dictionary) -> bool: return not d.hidden).size()
	_check(shown == visible_defs and reachable, "all %d visible settings have a row that takes the focus" % shown)

	settings.show_page(&"graphics")
	var row: SettingRow = settings.rows[&"graphics/shadows"]
	row.control.grab_focus()
	await _press(KEY_LEFT)
	_check(Settings.get_value(&"graphics/shadows") == &"medium" and (settings.rows[&"graphics/preset"].control as OptionStepper).index == 3,
		"the left arrow lowers a setting and the preset row follows")
	await _press(KEY_DELETE)
	_check(Settings.is_default(&"graphics/shadows") and Settings.get_value(&"graphics/preset") == &"high", "Delete restores the default")

	settings.show_page(&"display")
	settings.choose(&"display/window_mode", &"borderless")
	var dialog := settings.trial_dialog
	_check(dialog != null and Settings.has_trial() and not Settings.inactive_reason(&"display/resolution").is_empty(), "a new window mode asks for confirmation")
	dialog.count_down(0.05, "%d")
	await _frames(12)
	_check(Settings.get_value(&"display/window_mode") == &"windowed" and settings.trial_dialog == null, "without an answer it reverts")
	settings.choose(&"display/window_mode", &"borderless")
	settings.trial_dialog.press(0)
	_check(Settings.get_value(&"display/window_mode") == &"borderless" and not Settings.has_trial(), "Keep keeps it")
	Settings.set_value(&"display/window_mode", &"windowed")

	settings.show_page(SettingsMenu.BINDINGS)
	await _frames(2)
	var bindings := settings.bindings_page
	bindings.filter("boost")
	var hits := bindings._lines.values().filter(func(l: Dictionary) -> bool: return l.line.visible).size()
	bindings.filter("shift")
	_check(hits == 1 and bindings._lines[GameInput.BOOST].line.visible and not bindings._lines[GameInput.FIRE].line.visible, "search finds actions by name and by key")
	bindings.filter("combat")
	_check(bindings._lines[GameInput.FIRE].line.visible and not bindings._lines[GameInput.BOOST].line.visible, "and by group")
	bindings.filter("")
	bindings.listen(GameInput.DOCK, 0)
	await _frames(4)
	await _press(KEY_F)
	_check(GameInput.get_binding(GameInput.DOCK, 0) == "key:%d" % KEY_F and bindings.listening.is_empty(), "the pressed key is bound")
	bindings.listen(GameInput.DOCK, 0)
	await _frames(4)
	await _press(KEY_G)
	await _frames(2)
	_check(menu.stack.has_dialog() and GameInput.get_binding(GameInput.DOCK, 0) == "key:%d" % KEY_F, "a key in use asks first")
	(menu.stack.get_children().back() as MenuDialog).press(0)
	await _frames(2)
	_check(GameInput.get_binding(GameInput.DOCK, 0) == "key:%d" % KEY_G and GameInput.get_binding(GameInput.CYCLE_AIM_ASSIST, 0).is_empty(), "Replace moves the key")
	bindings.listen(GameInput.DOCK, 2)
	await _frames(4)
	await _press(KEY_H)
	_check(GameInput.get_binding(GameInput.DOCK, 2).is_empty() and not bindings.listening.is_empty(), "a key is not accepted for the gamepad")
	await _press(KEY_ESCAPE)
	await _frames(2)
	_check(bindings.listening.is_empty() and menu.stack.depth() == 2, "Esc cancels listening and stays on the page")
	bindings.clear(GameInput.PAUSE_MENU, 0)
	_check(not GameInput.get_binding(GameInput.PAUSE_MENU, 0).is_empty(), "the last key of the pause menu cannot be cleared")
	GameInput.reset_all()
	Settings.bindings_changed()
	menu.stack.back()
	await _frames(2)


## The smallest layout the interface scale allows: every page must keep its footer and right edge on the screen.
func _test_small_layout(menu: MainMenu) -> void:
	var before := root.size
	root.size = Vector2i(1200, 675)
	Settings.set_value(&"accessibility/ui_scale", 150.0)
	await _frames(2)
	var space := root.get_visible_rect()
	var outside: Array[String] = []
	var openers: Array[Callable] = [menu.open_settings, menu.open_new_game, menu.open_load,
		func() -> void: menu.stack.open(CreditsPage.new()), func() -> void: menu.stack.open(ControlsPage.new()),
		func() -> void: menu.stack.open(SavePage.new(true))]
	for open in openers:
		open.call()
		var page := menu.stack.top() as MenuPage
		var pages: Array = Settings.PAGES.map(func(e: Array) -> StringName: return e[0]) + [SettingsMenu.BINDINGS] if page is SettingsMenu else [&""]
		for name: StringName in pages:
			if page is SettingsMenu:
				(page as SettingsMenu).show_page(name)
			await _frames(3)
			if not space.encloses(page.footer.get_global_rect()) or not space.encloses(page.content.get_global_rect()):
				outside.append("%s %s %s" % [page.get_script().get_global_name(), name, page.footer.get_global_rect()])
		menu.stack.back()
		await _frames(2)
	menu.stack.open(CreditsPage.new())
	await _frames(2)
	Input.action_press(&"ui_down")
	await _frames(10)
	Input.action_release(&"ui_down")
	_check((menu.stack.top() as MenuPage)._reader.scroll_vertical > 50, "the down key scrolls a page of text")
	menu.stack.back()
	await _frames(2)
	_check(space.size.is_equal_approx(Vector2(1200, 675)) and outside.is_empty(), "every page fits the smallest layout %s %s" % [space.size, outside])
	Settings.set_value(&"accessibility/ui_scale", 100.0)
	root.size = before
	await _frames(2)


func _test_save_page(menu: MainMenu) -> void:
	menu.open_load()
	var page := menu.stack.top() as SavePage
	await _frames(2)
	_check(page._buttons.has("unit test menu") and root.gui_get_focus_owner() == page._buttons[page.selected], "the load screen lists the save and focuses the newest")
	page.select("unit test menu")
	page.ask_delete()
	_check(menu.stack.has_dialog(), "deleting asks first")
	(menu.stack.get_children().back() as MenuDialog).press(1)
	await _frames(2)
	_check(SaveFiles.exists("unit test menu"), "Cancel keeps the save")
	menu.stack.back()


## Changes every visible setting and looks at what the player would notice.
func _test_consumers() -> void:
	var main := current_scene
	var rig: CameraRig = main.camera_rig
	var input: PlayerFlightInput = main.flight_input
	var env: Environment = main.space_env.world_environment.environment
	var overlay: HudOverlay = main.hud.overlay
	var bus := func(name: StringName) -> Callable:
		return func() -> float: return AudioServer.get_bus_volume_db(AudioServer.get_bus_index(name))
	var probes := {
		&"display/fps_limit": func() -> int: return Engine.max_fps,
		&"display/render_scale": func() -> float: return root.scaling_3d_scale,
		&"display/upscaler": func() -> int: return root.scaling_3d_mode,
		&"display/sharpness": func() -> float: return root.fsr_sharpness,
		&"display/brightness": func() -> float: return env.adjustment_brightness,
		&"display/fov_cockpit": func() -> float: return rig.fp_fov,
		&"display/fov_chase": func() -> float: return rig.tp_fov,
		&"graphics/preset": func() -> int: return root.msaa_3d,
		&"graphics/msaa": func() -> int: return root.msaa_3d,
		&"graphics/post_aa": func() -> int: return root.screen_space_aa,
		&"graphics/shadows": func() -> bool: return main.space_env.sun.shadow_enabled,
		&"graphics/glow": func() -> bool: return env.glow_enabled,
		&"graphics/reflections": func() -> int: return env.sky.radiance_size,
		&"graphics/model_detail": func() -> float: return root.mesh_lod_threshold,
		&"graphics/asteroid_distance": func() -> float: return main.asteroids.far_visibility,
		&"graphics/asteroid_detail": func() -> float: return main.asteroids.near_lod_distance,
		&"graphics/dust": func() -> int: return main.space_dust.count,
		&"graphics/anisotropic": func() -> int: return root.anisotropic_filtering_level,
		&"audio/master": func() -> bool: return AudioServer.is_bus_mute(0),
		&"audio/music": bus.call(AudioBuses.MUSIC),
		&"audio/effects": bus.call(AudioBuses.EFFECTS),
		&"audio/engine": bus.call(AudioBuses.ENGINE),
		&"audio/interface": bus.call(AudioBuses.INTERFACE),
		&"audio/mute_unfocused": func() -> bool:
			UiRuntime.instance.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
			var muted := AudioServer.is_bus_mute(0)
			UiRuntime.instance.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
			return muted and not AudioServer.is_bus_mute(0),
		&"controls/mouse_sensitivity": func() -> float: return input.mouse_sensitivity,
		&"controls/stick_size": func() -> float: return input.stick_radius_fraction,
		&"controls/mouse_deadzone": func() -> float: return input.stick_deadzone,
		&"controls/mouse_curve": func() -> float: return input.stick_curve,
		&"controls/mouse_invert_pitch": func() -> float: return input.mouse_direction.y,
		&"controls/mouse_invert_yaw": func() -> float: return input.mouse_direction.x,
		&"controls/look_sensitivity": func() -> float: return rig.free_look_sensitivity,
		&"controls/pad_steer_deadzone": func() -> float: return InputMap.action_get_deadzone(GameInput.PITCH_UP),
		&"controls/pad_move_deadzone": func() -> float: return InputMap.action_get_deadzone(GameInput.STRAFE_LEFT),
		&"controls/pad_curve": func() -> float: return input.pad_curve,
		&"controls/pad_invert_pitch": func() -> float: return input.pad_direction.y,
		&"controls/pad_invert_yaw": func() -> float: return input.pad_direction.x,
		&"gameplay/aim_assist": func() -> int: return main.aim_assist.level,
		&"gameplay/flight_assist": func() -> bool:
			main.get_node("SettingsBinder").apply_start_choices()
			return main.ship.flight_assist,
		&"gameplay/camera": func() -> int:
			main.get_node("SettingsBinder").apply_start_choices()
			return rig.mode,
		&"gameplay/head_motion": func() -> float: return rig.head_accel_offset,
		&"gameplay/camera_shake": func() -> float: return rig.boost_shake,
		&"gameplay/speed_effect": func() -> float: return rig.speed_fov_gain,
		&"gameplay/hud_scale": func() -> float: return overlay.scale_factor,
		&"gameplay/hud_opacity": func() -> float: return overlay.modulate.a,
		&"gameplay/units": func() -> String: return Units.speed(100.0) + overlay._speed_unit,
		&"gameplay/difficulty": func() -> int:
			var keep := Game.sim
			NewGameOptions.start({})
			var credits := Game.sim.credits
			Game.sim = keep
			return credits,
		&"accessibility/color_vision": func() -> Color: return HudOverlay.COLOR_HOSTILE,
		&"accessibility/reduced_flashing": func() -> float:
			main.combat_effects.add_glow(Vector3.ZERO, Vector3.ZERO, Color.WHITE, 1.0, 1.0)
			return main.combat_effects._glow_color[main.combat_effects._glow_count - 1].r,
		&"accessibility/reduced_motion": func() -> float: return rig.boost_shake + rig.speed_fov_gain,
		&"accessibility/boost_mode": func() -> bool: return GameInput.toggled.get(GameInput.BOOST, false),
		&"accessibility/free_look_mode": func() -> bool: return GameInput.toggled.get(GameInput.FREE_LOOK, false),
	}
	# Seen only with a real screen, speaker or pad (_test_window covers the first five), or over time (_test_pause).
	var elsewhere: Array[StringName] = [&"display/window_mode", &"display/monitor", &"display/resolution", &"display/vsync",
		&"accessibility/ui_scale", &"audio/device", &"controls/vibration", &"gameplay/autosave"]
	var deaf: Array[StringName] = []
	var stuck: Array[StringName] = []
	var unknown: Array[StringName] = []
	for def in Settings.definitions():
		var key: StringName = def.key
		if def.hidden or key in elsewhere:
			continue
		if not probes.has(key):
			unknown.append(key)
			continue
		if key in [&"display/upscaler", &"display/sharpness"]:
			Settings.set_value(&"display/render_scale", 70.0)
		var before: Variant = probes[key].call()
		Settings.set_value(key, _other_value(key))
		if probes[key].call() == before:
			deaf.append(key)
		Settings.set_value(key, def.default)
		if probes[key].call() != before:
			stuck.append(key)
		Settings.set_value(&"display/render_scale", 100.0)
	_check(unknown.is_empty(), "every visible setting is covered by a test %s" % [unknown])
	_check(deaf.is_empty(), "every setting changes something in the running game %s" % [deaf])
	_check(stuck.is_empty(), "and its default changes it back %s" % [stuck])


func _test_pause(main: Node) -> void:
	var pause: PauseMenu = main.pause_menu
	var clock: float = main.camera_rig._time
	await _press(KEY_ESCAPE)
	_check(pause.is_open() and paused, "Esc pauses the game")
	await _frames(2)
	clock = main.camera_rig._time
	await _frames(5)
	_check(main.camera_rig._time == clock and root.gui_get_focus_owner() == pause.list.first(), "the world stands still, the first entry has the focus")
	await _press(KEY_ESCAPE)
	_check(not pause.is_open() and not paused, "Esc again resumes")
	await _press(KEY_F5)
	_check(SaveFiles.exists(SaveFiles.QUICK), "F5 saves")
	Settings.set_value(&"gameplay/autosave", 5)
	pause._since_autosave = 299.99
	var auto := SaveFiles.next_auto_slot()
	var written := func() -> float:
		var found := Game.list_saves().filter(func(h: Dictionary) -> bool: return h.slot == auto)
		return found[0].unix_time if not found.is_empty() else 0.0
	var old_time: float = written.call()
	await _frames(4)
	_check(written.call() > old_time and SaveFiles.next_auto_slot() != auto, "autosave writes its slots in turn")
	Settings.set_value(&"gameplay/autosave", 10)

	pause._since_save = 100.0
	pause.open()
	pause.open_save()
	var page := pause.stack.top() as SavePage
	page.save_as("unit test menu")
	await _frames(2)
	_check(pause.stack.has_dialog(), "saving into a used slot asks before overwriting")
	(pause.stack.get_children().back() as MenuDialog).press(0)
	await _frames(2)
	_check(pause._since_save < 5.0 and page.selected == "unit test menu", "the save is written and selected")
	page.select(SaveFiles.QUICK)
	_check(page._action.disabled, "the quick save cannot be overwritten by hand")
	pause.stack.back()
	pause.open_controls()
	(pause.stack.top() as ControlsPage).change_requested.emit()
	await _frames(2)
	_check((pause.stack.top() as SettingsMenu).page == SettingsMenu.BINDINGS, "the controls overview leads to the bindings")
	pause.stack.back()
	pause.stack.back()
	pause._since_save = 100.0
	pause.ask_leave(false)
	_check(pause.stack.has_dialog(), "leaving with unsaved progress warns")
	(pause.stack.get_children().back() as MenuDialog).press(1)


# --- With a display -----------------------------------------------------------------------------------

func _test_window() -> void:
	Settings.set_value(&"display/resolution", &"1280x720")
	await _frames(5)
	_check(DisplayServer.window_get_size() == Vector2i(1280, 720) and root.size == Vector2i(1280, 720), "the window takes the chosen size")
	_check(is_equal_approx(root.content_scale_factor, 0.8), "the interface follows the window size")
	Settings.set_value(&"accessibility/ui_scale", 125.0)
	_check(is_equal_approx(root.content_scale_factor, 1.0), "the interface scale makes it larger")
	Settings.set_value(&"accessibility/ui_scale", 100.0)
	Settings.set_value(&"display/window_mode", &"borderless")
	await _frames(5)
	print("    window mode after borderless: ", DisplayServer.window_get_mode())
	Settings.set_value(&"display/window_mode", &"windowed")
	Settings.set_value(&"display/vsync", &"off")
	_check(DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_DISABLED, "vertical sync can be switched off")
	Settings.set_value(&"display/vsync", &"on")
