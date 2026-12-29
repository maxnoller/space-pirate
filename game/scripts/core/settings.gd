class_name Settings
extends RefCounted
## Everything the player can choose, in one table. The settings menu is built from the table, the
## file user://settings.cfg stores what differs from it, and `value_changed` tells consumers to update.
##
##   Settings.get_value(&"gameplay/units")
##   Settings.set_value(&"gameplay/units", &"imperial")
##   Settings.value_changed.connect(_on_setting_changed)   # (key: StringName, value: Variant)
##
## Settings that belong to the whole program (window, audio, bindings, UI scale) are applied here.
## Settings of the 3D scene and the HUD are pushed into their objects by SettingsBinder.
## A setting nobody reads yet is marked `hidden` and is not shown.
##
## Command line arguments win over the file and are never saved: --quality=, --vsync=, and
## --set=<key>=<value> for any setting (after `--`). Scripts run with -s and --capture ignore the
## player's file, so tests and screenshots do not depend on it.

const VERSION := 1
const FILE := "user://settings.cfg"
const REFERENCE_HEIGHT := 1080.0
## The interface is never laid out in less room than this, however large the UI scale.
const MIN_LAYOUT := Vector2(1200, 675)

const PAGES: Array[Array] = [
	[&"display", "Display"], [&"graphics", "Graphics"], [&"audio", "Audio"], [&"controls", "Controls"],
	[&"gameplay", "Gameplay"], [&"accessibility", "Accessibility"]]

const QUALITY_STEPS := [["off", "Off"], ["low", "Low"], ["medium", "Medium"], ["high", "High"]]


class Hub extends RefCounted:
	signal value_changed(key: StringName, value: Variant)


static var _hub := Hub.new()
## value_changed(key: StringName, value: Variant)
static var value_changed: Signal:
	get:
		return _hub.value_changed
## The name from docs/game-design.md, same arguments. The engine resolves `Settings.changed` to the
## built-in signal of the script resource before it looks here, so _announce() fires that one too.
static var changed: Signal:
	get:
		return _hub.value_changed

## Multiplier for sudden light: explosions, muzzle flashes, the boost flare. Read every frame.
static var flash_scale := 1.0

static var _defs: Array[Dictionary] = []
static var _by_key: Dictionary[StringName, Dictionary] = {}
static var _values: Dictionary[StringName, Variant] = {}
## From the command line: win over _values until the player changes that setting.
static var _overrides: Dictionary[StringName, Variant] = {}
## key -> old value while a display change waits for confirmation. The file keeps the old value.
static var _trial: Dictionary[StringName, Variant] = {}
static var _loaded := false
static var _started := false
static var _file := FILE
static var _dirty := false
## The window was set up by the command line or a script: leave it alone until the player changes it.
static var _keep_window := false


# --- The table ----------------------------------------------------------------------------------

static func definitions() -> Array[Dictionary]:
	if _defs.is_empty():
		_build_table()
	return _defs


static func definition(key: StringName) -> Dictionary:
	definitions()
	return _by_key.get(key, {})


static func _build_table() -> void:
	var s := ""
	s = "Window"
	_choice(&"display/window_mode", s, "Window mode", &"windowed",
		[[&"windowed", "Windowed"], [&"borderless", "Borderless"], [&"exclusive", "Exclusive fullscreen"]],
		"Borderless covers the screen and switches quickly to other programs. Exclusive fullscreen can lower input delay.")
	_choice(&"display/monitor", s, "Monitor", -1, [], "The screen the game opens on. Automatic leaves the window where it is.")
	_choice(&"display/resolution", s, "Window size", &"1600x900", [],
		"Size of the window. In fullscreen the game always uses the full resolution of the monitor; lower the render scale instead to gain speed.")
	s = "Frame pacing"
	_choice(&"display/vsync", s, "Vertical sync", &"on",
		[[&"off", "Off"], [&"on", "On"], [&"adaptive", "Adaptive"], [&"mailbox", "Mailbox"]],
		"On removes tearing. Adaptive tears instead of stuttering when the frame rate drops. Mailbox has less delay, but works the graphics card harder. A mode the driver does not offer falls back to On.")
	_choice(&"display/fps_limit", s, "Frame rate limit", 0,
		[[0, "Unlimited"], [30, "30"], [60, "60"], [90, "90"], [120, "120"], [144, "144"], [165, "165"], [240, "240"]],
		"Upper limit in frames per second. A limit just below the refresh rate keeps the graphics card cool and quiet.")
	s = "Render resolution"
	_range(&"display/render_scale", s, "Render scale", 100, 50, 150, 5, "%d %%",
		"Resolution of the 3D picture relative to the screen. Text and menus always stay sharp.", 3)
	_choice(&"display/upscaler", s, "Upscaling", &"fsr1",
		[[&"bilinear", "Bilinear"], [&"fsr1", "FSR 1.0"], [&"fsr2", "FSR 2.2"]],
		"How a lower render scale is enlarged. FSR 1.0 sharpens edges at almost no cost. FSR 2.2 rebuilds detail from earlier frames and smooths edges, but fast sparks can leave faint trails.", 1)
	_range(&"display/sharpness", s, "FSR sharpness", 80, 0, 100, 5, "%d %%", "Strength of the sharpening after upscaling.")
	s = "Picture"
	_range(&"display/brightness", s, "Brightness", 100, 60, 150, 5, "%d %%",
		"Brightness of the 3D picture. Unlit hulls should be barely visible against the sky.")
	_range(&"display/fov_cockpit", s, "Field of view, cockpit", 76, 60, 100, 1, "%d°",
		"Vertical angle seen from the pilot's seat. Wide angles feel faster and make targets smaller.", 1)
	_range(&"display/fov_chase", s, "Field of view, chase", 68, 50, 95, 1, "%d°", "Vertical angle of the camera behind the ship.", 1)

	s = "Preset"
	_choice(&"graphics/preset", s, "Quality", &"high",
		[[&"low", "Low"], [&"medium", "Medium"], [&"high", "High"], [&"custom", "Custom"]],
		"Sets every option on this page at once. Changing a single option turns this into Custom.", 3)
	s = "Edges"
	_choice(&"graphics/msaa", s, "Multisampling", &"4x", [[&"off", "Off"], [&"2x", "2x"], [&"4x", "4x"], [&"8x", "8x"]],
		"Smooths the outlines of ships and stations without blurring the picture.", 3)
	_choice(&"graphics/post_aa", s, "Edge filter", &"off", [[&"off", "Off"], [&"fxaa", "FXAA"], [&"smaa", "SMAA"]],
		"Smooths edges in the finished picture. FXAA is the cheapest and softens slightly, SMAA stays sharper. Useful with little or no multisampling.", 1)
	s = "Light"
	_choice(&"graphics/shadows", s, "Shadows", &"high", QUALITY_STEPS, "Sharpness and range of the shadows cast by the sun.", 2)
	_choice(&"graphics/glow", s, "Glow", &"high", QUALITY_STEPS, "Light that bleeds from engines, weapons and the sun. Higher steps spread wider and smoother.", 2)
	_choice(&"graphics/reflections", s, "Sky reflections", &"medium", [[&"low", "Low"], [&"medium", "Medium"], [&"high", "High"]],
		"Detail of the sky mirrored in polished hulls and canopies.", 1)
	s = "World"
	_choice(&"graphics/model_detail", s, "Model detail", &"high", [[&"low", "Low"], [&"medium", "Medium"], [&"high", "High"]],
		"How early distant ships and stations switch to simpler shapes.", 2)
	_choice(&"graphics/asteroid_distance", s, "Asteroid view distance", &"high",
		[[&"low", "Low"], [&"medium", "Medium"], [&"high", "High"], [&"ultra", "Ultra"]],
		"How far away asteroid belts are drawn: 7.5, 10, 12 or 18 kilometres.", 2)
	_choice(&"graphics/asteroid_detail", s, "Asteroid detail", &"high",
		[[&"low", "Low"], [&"medium", "Medium"], [&"high", "High"], [&"ultra", "Ultra"]],
		"How far away asteroids keep their detailed shape.", 2)
	_choice(&"graphics/dust", s, "Space dust", &"high", QUALITY_STEPS, "Fine particles that show your speed and direction.", 1)
	_choice(&"graphics/anisotropic", s, "Texture filtering", &"4x", [[&"off", "Off"], [&"2x", "2x"], [&"4x", "4x"], [&"8x", "8x"], [&"16x", "16x"]],
		"Keeps hull markings sharp when seen at a shallow angle.", 1)

	s = "Volume"
	_range(&"audio/master", s, "Overall", 100, 0, 100, 5, "%d %%", "Everything together.")
	_range(&"audio/music", s, "Music", 70, 0, 100, 5, "%d %%", "The music in the main menu.")
	_range(&"audio/effects", s, "Weapons and impacts", 100, 0, 100, 5, "%d %%", "Guns, hits and explosions.")
	_range(&"audio/engine", s, "Engines", 100, 0, 100, 5, "%d %%", "The hum of running engines.")
	_range(&"audio/interface", s, "Interface", 70, 0, 100, 5, "%d %%", "Clicks and signals of menus and instruments.")
	_range(&"audio/voice", s, "Voice", 100, 0, 100, 5, "%d %%", "Radio messages.", 0, true)
	s = "Output"
	_choice(&"audio/device", s, "Output device", "Default", [], "Default follows the system setting.")
	_toggle(&"audio/mute_unfocused", s, "Mute in the background", false, "Silences the game while another window is active.")

	s = "Mouse"
	_range(&"controls/mouse_sensitivity", s, "Sensitivity", 100, 20, 300, 5, "%d %%",
		"How far the steering cursor moves when you move the mouse.")
	_range(&"controls/stick_size", s, "Steering circle", 28, 14, 45, 1, "%d %%",
		"Radius of the circle in which the mouse steers, as a part of the screen height. A larger circle steers more finely.")
	_range(&"controls/mouse_deadzone", s, "Dead zone", 6, 0, 25, 1, "%d %%", "Part of the circle around the centre in which the ship does not turn.")
	_range(&"controls/mouse_curve", s, "Response curve", 1.5, 1.0, 3.0, 0.1, "%.1f",
		"1.0 is linear. Higher values make small corrections finer and leave full turns at the edge.")
	_toggle(&"controls/mouse_invert_pitch", s, "Invert pitch", false, "Pulling the mouse towards you raises the nose, like a flight stick.")
	_toggle(&"controls/mouse_invert_yaw", s, "Invert turn", false, "Swaps left and right.")
	_range(&"controls/look_sensitivity", s, "Free look sensitivity", 100, 20, 300, 5, "%d %%", "Speed of looking around while free look is held.")
	s = "Gamepad"
	_range(&"controls/pad_steer_deadzone", s, "Steering dead zone", 15, 2, 50, 1, "%d %%", "Raise this if the ship drifts while the stick is untouched.")
	_range(&"controls/pad_move_deadzone", s, "Throttle dead zone", 20, 2, 50, 1, "%d %%", "Raise this if the throttle creeps on its own.")
	_range(&"controls/pad_curve", s, "Response curve", 1.0, 1.0, 3.0, 0.1, "%.1f", "1.0 is linear. Higher values make small stick movements finer.")
	_toggle(&"controls/pad_invert_pitch", s, "Invert pitch", false, "Pulling the stick back raises the nose, like a flight stick.")
	_toggle(&"controls/pad_invert_yaw", s, "Invert turn", false, "Swaps left and right.")
	_range(&"controls/vibration", s, "Vibration", 70, 0, 100, 5, "%d %%", "Strength of the gamepad motors when you fire, boost or hit something.")

	s = "Flight"
	_choice(&"gameplay/aim_assist", s, "Aim assist", &"high", [[&"off", "Off"], [&"low", "Low"], [&"high", "High"]],
		"Bends your shots towards the point where they meet the target. It never steers the ship.")
	_toggle(&"gameplay/flight_assist", s, "Start with flight assist", true,
		"Flight assist holds your speed and cancels drift. Without it the ship keeps moving the way you pushed it.")
	_choice(&"gameplay/camera", s, "Start in", &"chase", [[&"cockpit", "Cockpit"], [&"chase", "Chase view"]], "The view when a game begins.")
	s = "Sense of motion"
	_range(&"gameplay/head_motion", s, "Head motion", 100, 0, 150, 10, "%d %%", "How far the pilot's head and the chase camera give way when the ship accelerates.")
	_range(&"gameplay/camera_shake", s, "Camera shake", 100, 0, 150, 10, "%d %%", "Shaking while boosting.")
	_range(&"gameplay/speed_effect", s, "Speed effect", 100, 0, 150, 10, "%d %%", "How much the view widens at high speed.")
	s = "Instruments"
	_range(&"gameplay/hud_scale", s, "Instrument size", 100, 70, 150, 5, "%d %%", "Size of the flight instruments. Menus follow the interface scale instead.")
	_range(&"gameplay/hud_opacity", s, "Instrument opacity", 100, 30, 100, 5, "%d %%", "Transparency of the flight instruments.")
	_choice(&"gameplay/units", s, "Units", &"metric", [[&"metric", "m/s, km"], [&"road", "km/h, km"], [&"imperial", "mph, miles"]],
		"Units for speed and distance on the instruments.")
	s = "Game"
	_choice(&"gameplay/autosave", s, "Autosave", 10, [[0, "Off"], [5, "5 min"], [10, "10 min"], [15, "15 min"], [30, "30 min"]],
		"Time between automatic saves. The last three are kept.")
	_choice(&"gameplay/difficulty", s, "Difficulty of new games", &"standard", NewGameOptions.difficulty_choices(),
		"Preselected when you start a new game. It sets how much money you begin with. A running game keeps its own.")

	s = "Reading"
	_range(&"accessibility/ui_scale", s, "Interface scale", 100, 75, 150, 5, "%d %%", "Size of all menus and screens. Text grows with it.")
	_choice(&"accessibility/color_vision", s, "Colour vision", &"off",
		[[&"off", "Standard"], [&"deuteranopia", "Deuteranopia"], [&"protanopia", "Protanopia"], [&"tritanopia", "Tritanopia"]],
		"Replaces the colours of friends, enemies and warnings with ones that are easy to tell apart. Deuteranopia and protanopia are red-green, tritanopia is blue-yellow.")
	_toggle(&"accessibility/subtitles", s, "Subtitles", true, "Shows radio messages as text.", true)
	s = "Motion and light"
	_toggle(&"accessibility/reduced_flashing", s, "Reduce flashing", false, "Dims muzzle flashes, explosions and the flare of the boost engine.")
	_toggle(&"accessibility/reduced_motion", s, "Reduce motion", false,
		"Switches off camera shake, head motion and the widening view, holds the menu camera still and skips fades.")
	s = "Holding buttons"
	_choice(&"accessibility/boost_mode", s, "Boost", &"hold", [[&"hold", "Hold"], [&"toggle", "Press to toggle"]],
		"Press to toggle: the first press starts the boost, the second ends it.")
	_choice(&"accessibility/free_look_mode", s, "Free look", &"hold", [[&"hold", "Hold"], [&"toggle", "Press to toggle"]],
		"Press to toggle: the first press starts looking around, the second returns to steering.")


## cost: effect on the frame rate, 0 none .. 3 strong.
static func _add(key: StringName, section: String, label: String, default: Variant, type: StringName, help: String, cost: int, hidden: bool) -> Dictionary:
	var def := {key = key, page = StringName(String(key).get_slice("/", 0)), section = section, label = label, default = default,
		type = type, help = help, cost = cost, hidden = hidden}
	_defs.append(def)
	_by_key[key] = def
	return def


static func _toggle(key: StringName, section: String, label: String, default: bool, help: String, hidden := false) -> void:
	_add(key, section, label, default, &"toggle", help, 0, hidden)


static func _choice(key: StringName, section: String, label: String, default: Variant, options: Array, help: String, cost := 0) -> void:
	var list: Array = []
	for option: Array in options:
		list.append([StringName(option[0]) if option[0] is String else option[0], option[1]])
	_add(key, section, label, default, &"choice", help, cost, false).options = list


static func _range(key: StringName, section: String, label: String, default: float, low: float, high: float, step: float,
		format: String, help: String, cost := 0, hidden := false) -> void:
	_add(key, section, label, default, &"range", help, cost, hidden).merge({min = low, max = high, step = step, format = format})


## [[value, label], ...]; some lists depend on the computer.
static func options_of(key: StringName) -> Array:
	match key:
		&"display/monitor":
			var out: Array = [[-1, "Automatic"]]
			for i in DisplayServer.get_screen_count():
				var size := DisplayServer.screen_get_size(i)
				out.append([i, "%d: %d x %d" % [i + 1, size.x, size.y]])
			return out
		&"display/resolution":
			return _window_sizes()
		&"audio/device":
			var out: Array = []
			for device in AudioServer.get_output_device_list():
				out.append([device, "System default" if device == "Default" else _device_label(device)])
			return out
	return definition(key).get("options", [])


static func _device_label(device: String) -> String:
	var name := device.replace("_", " ").replace(".", " ")
	return name if name.length() <= 34 else name.left(32) + "..."


static func _window_sizes() -> Array:
	var out: Array = []
	var screen := DisplayServer.screen_get_size(DisplayServer.window_get_current_screen())
	for size: Vector2i in [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(1920, 1200),
			Vector2i(2560, 1080), Vector2i(2560, 1440), Vector2i(2560, 1600), Vector2i(3440, 1440), Vector2i(3840, 2160)]:
		if screen.x <= 0 or (size.x <= screen.x and size.y <= screen.y):
			out.append([StringName("%dx%d" % [size.x, size.y]), "%d x %d" % [size.x, size.y]])
	var current: StringName = get_value(&"display/resolution")
	if not out.any(func(o: Array) -> bool: return o[0] == current):
		out.append([current, String(current).replace("x", " x ")])
	return out


## False while another setting makes this one meaningless. The menu greys it out and says why.
static func inactive_reason(key: StringName) -> String:
	match key:
		&"display/resolution":
			if get_value(&"display/window_mode") != &"windowed":
				return "Fullscreen uses the resolution of the monitor."
		&"display/upscaler":
			if get_value(&"display/render_scale") >= 100.0:
				return "Used below a render scale of 100 %."
		&"display/sharpness":
			if get_value(&"display/render_scale") >= 100.0:
				return "Used below a render scale of 100 %."
			if get_value(&"display/upscaler") == &"bilinear":
				return "Bilinear upscaling does not sharpen."
		&"gameplay/head_motion", &"gameplay/camera_shake", &"gameplay/speed_effect":
			if get_value(&"accessibility/reduced_motion"):
				return "Switched off by Reduce motion on the Accessibility page."
	return ""


# --- Values --------------------------------------------------------------------------------------

static func get_value(key: StringName) -> Variant:
	_ensure_loaded()
	if _overrides.has(key):
		return _overrides[key]
	return _values.get(key)


## Applies and saves the value at once. Values that do not fit the setting are corrected.
static func set_value(key: StringName, value: Variant) -> void:
	_ensure_loaded()
	if not _by_key.has(key):
		push_warning("Unknown setting " + key)
		return
	var clean: Variant = sanitize(key, value)
	var before: Variant = get_value(key)
	_overrides.erase(key)
	_values[key] = clean
	_dirty = true
	if clean == before:
		return
	_apply(key)
	_announce(key, clean)
	_couple_preset(key, clean)


static func _announce(key: StringName, value: Variant) -> void:
	_hub.value_changed.emit(key, value)
	var script: Object = Settings
	script.emit_signal(&"changed", key, value)


static func default_of(key: StringName) -> Variant:
	return definition(key).default


static func is_default(key: StringName) -> bool:
	return get_value(key) == default_of(key)


static func reset_page(page: StringName) -> void:
	for def in definitions():
		if def.page == page:
			set_value(def.key, def.default)


static func text_of(key: StringName, value: Variant = null) -> String:
	var def := definition(key)
	var v: Variant = get_value(key) if value == null else value
	match def.type:
		&"toggle":
			return "On" if v else "Off"
		&"range":
			return def.format % v
	for option: Array in options_of(key):
		if option[0] == v:
			return option[1]
	return str(v)


## The nearest valid value: right type, inside the range, one of the options.
static func sanitize(key: StringName, value: Variant) -> Variant:
	var def := definition(key)
	match def.type:
		&"toggle":
			return bool(value) if value is bool or value is int else def.default
		&"range":
			if not (value is float or value is int) or not is_finite(value):
				return def.default
			return clampf(snappedf(value, def.step), def.min, def.max)
	if def.default is StringName and value is String:
		value = StringName(value)
	if typeof(value) != typeof(def.default):
		return def.default
	match key:
		&"display/resolution":
			return value if _parse_size(value) != Vector2i.ZERO else def.default
		&"display/monitor", &"audio/device":
			return value  # may be unplugged right now; applying falls back without forgetting it
	for option: Array in def.options:
		if option[0] == value:
			return value
	return def.default


static func _couple_preset(key: StringName, value: Variant) -> void:
	if key == &"graphics/preset":
		var preset: Dictionary = GraphicsSettings.PRESETS.get(value, {})
		for option: StringName in preset:
			if get_value(option) != preset[option]:
				_values[option] = preset[option]
				_overrides.erase(option)
				_announce(option, preset[option])
	elif GraphicsSettings.PRESETS[&"high"].has(key):
		var match_: StringName = GraphicsSettings.matching_preset(graphics_options())
		if get_value(&"graphics/preset") != match_:
			_overrides.erase(&"graphics/preset")
			_values[&"graphics/preset"] = match_
			_announce(&"graphics/preset", match_)


## All options of the graphics page except the preset, as GraphicsSettings.apply_options takes them.
static func graphics_options() -> Dictionary:
	var out := {}
	for key: StringName in GraphicsSettings.PRESETS[&"high"]:
		out[key] = get_value(key)
	return out


# --- Bindings -------------------------------------------------------------------------------------

## Call after changing GameInput bindings.
static func bindings_changed() -> void:
	_dirty = true
	_announce(&"controls/bindings", null)


# --- Display changes on trial ----------------------------------------------------------------------

const TRIAL_KEYS: Array[StringName] = [&"display/window_mode", &"display/monitor", &"display/resolution"]


## Remembers the value of `key` so the change that follows can be undone. A crash also undoes it.
static func begin_trial(key: StringName) -> void:
	if not _trial.has(key):
		_trial[key] = get_value(key)


static func has_trial() -> bool:
	return not _trial.is_empty()


static func commit_trial() -> void:
	_trial.clear()
	_dirty = true


static func revert_trial() -> void:
	var old := _trial.duplicate()
	_trial.clear()
	for key in old:
		set_value(key, old[key])


# --- File ------------------------------------------------------------------------------------------

static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	for def in definitions():
		_values[def.key] = def.default
	GameInput.register_defaults()
	if _is_automated():
		_file = ""
	_read_file()
	_read_arguments()


## Tests (`-s`) and capture mode must behave the same on every computer.
static func _is_automated() -> bool:
	var loop := Engine.get_main_loop()
	if loop != null and loop.get_script() != null:
		return true
	return is_capturing()


static func is_capturing() -> bool:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture"):
			return true
	return false


## Reads another file ("" = keep nothing). For tests.
static func use_file(path: String) -> void:
	_ensure_loaded()
	save_if_needed()
	_file = path
	_trial.clear()
	_overrides.clear()
	for def in definitions():
		_values[def.key] = def.default
	GameInput.reset_all()
	_read_file()
	_dirty = false
	if _started:
		apply_all()
	for def in definitions():
		_announce(def.key, get_value(def.key))


static func _read_file() -> void:
	if _file.is_empty() or not FileAccess.file_exists(_file):
		return
	var config := ConfigFile.new()
	var err := config.load(_file)
	if err != OK:
		push_warning("Settings file is unreadable (%s), using defaults" % error_string(err))
		return
	_migrate(config, int(config.get_value("meta", "version", 0)))
	for def in definitions():
		var section: String = def.page
		var name: String = String(def.key).get_slice("/", 1)
		if config.has_section_key(section, name):
			_values[def.key] = sanitize(def.key, config.get_value(section, name))
	var bindings := {}
	if config.has_section("bindings"):
		for action in config.get_section_keys("bindings"):
			bindings[action] = config.get_value("bindings", action)
	GameInput.import_bindings(bindings)
	# A hand-edited file may name a preset that its options contradict.
	_values[&"graphics/preset"] = GraphicsSettings.matching_preset(graphics_options())


## Rewrites files of older versions in place. Add a step whenever a key is renamed or changes meaning.
static func _migrate(_config: ConfigFile, _from_version: int) -> void:
	pass


## Settings save themselves half a second after the last change; UiRuntime calls this.
static func save_if_needed() -> void:
	if _dirty:
		save()


static func save() -> void:
	_dirty = false
	if _file.is_empty() or not _loaded:
		return
	var config := ConfigFile.new()
	config.set_value("meta", "version", VERSION)
	for def in definitions():
		var value: Variant = _trial.get(def.key, _values[def.key])
		if value != def.default:
			config.set_value(def.page, String(def.key).get_slice("/", 1), String(value) if value is StringName else value)
	var bindings := GameInput.export_bindings()
	for action: String in bindings:
		config.set_value("bindings", action, bindings[action])
	var err := config.save(_file)
	if err != OK:
		push_warning("Cannot save the settings: " + error_string(err))


static func _read_arguments() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--set="):
			var key := StringName(arg.trim_prefix("--set=").get_slice("=", 0))
			var text := arg.trim_prefix("--set=").get_slice("=", 1)
			if _by_key.has(key):
				var parsed: Variant = str_to_var(text) if definition(key).type != &"choice" or text.is_valid_int() else text
				_override(key, sanitize(key, parsed))
		elif arg.begins_with("--quality="):
			var preset := GraphicsSettings.preset_from_args()
			if not preset.is_empty():
				_override(&"graphics/preset", preset)
				for option: StringName in GraphicsSettings.PRESETS[preset]:
					_override(option, GraphicsSettings.PRESETS[preset][option])
		elif arg.begins_with("--vsync="):
			var mode := GraphicsSettings.vsync_from_args()
			if not mode.is_empty():
				_override(&"display/vsync", mode)


static func _override(key: StringName, value: Variant) -> void:
	_overrides[key] = value


# --- Applying -----------------------------------------------------------------------------------------

## Called by the first scene. Later calls only make sure everything is in place.
static func start(tree: SceneTree) -> void:
	_ensure_loaded()
	GameInput.register_defaults()
	AudioBuses.ensure()
	UiRuntime.ensure(tree)
	if _started:
		return
	_started = true
	_read_engine_arguments()
	_keep_window = _keep_window or _is_automated()
	if not tree.root.size_changed.is_connected(_apply_ui_scale):
		tree.root.size_changed.connect(_apply_ui_scale)
	apply_all()


## The engine keeps its own arguments (--fullscreen, --resolution, --max-fps...) to itself, but at this
## point they are the only thing that can have moved the window away from the project's defaults.
static func _read_engine_arguments() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var project_size := Vector2i(ProjectSettings.get_setting("display/window/size/viewport_width"),
		ProjectSettings.get_setting("display/window/size/viewport_height"))
	var mode := DisplayServer.window_get_mode()
	if mode != DisplayServer.WINDOW_MODE_WINDOWED or DisplayServer.window_get_size() != project_size:
		_keep_window = true
	if Engine.max_fps != 0 and not _overrides.has(&"display/fps_limit"):
		_override(&"display/fps_limit", Engine.max_fps)


static func apply_all() -> void:
	if not _keep_window:
		_apply_window()
	for key: StringName in [&"display/vsync", &"display/fps_limit", &"display/render_scale", &"audio/device", &"audio/master", &"audio/music",
			&"audio/effects", &"audio/engine", &"audio/interface", &"audio/voice", &"controls/pad_steer_deadzone", &"gameplay/units",
			&"accessibility/ui_scale", &"accessibility/color_vision", &"accessibility/reduced_flashing", &"accessibility/boost_mode"]:
		_apply(key)


static func _apply(key: StringName) -> void:
	var value: Variant = get_value(key)
	match key:
		&"display/window_mode", &"display/monitor", &"display/resolution":
			if _started:
				_keep_window = false
				_apply_window()
		&"display/vsync":
			if DisplayServer.get_name() != "headless":
				DisplayServer.window_set_vsync_mode(GraphicsSettings.VSYNC_MODES[value])
		&"display/fps_limit":
			Engine.max_fps = value
		&"display/render_scale", &"display/upscaler", &"display/sharpness":
			_apply_render_scale()
		&"audio/master":
			AudioBuses.set_volume(AudioBuses.MASTER, value)
		&"audio/music":
			AudioBuses.set_volume(AudioBuses.MUSIC, value)
		&"audio/effects":
			AudioBuses.set_volume(AudioBuses.EFFECTS, value)
		&"audio/engine":
			AudioBuses.set_volume(AudioBuses.ENGINE, value)
		&"audio/interface":
			AudioBuses.set_volume(AudioBuses.INTERFACE, value)
		&"audio/voice":
			AudioBuses.set_volume(AudioBuses.VOICE, value)
		&"audio/device":
			var device: String = value if value in AudioServer.get_output_device_list() else "Default"
			if AudioServer.output_device != device:
				AudioServer.output_device = device
		&"controls/pad_steer_deadzone", &"controls/pad_move_deadzone":
			GameInput.set_stick_deadzones(get_value(&"controls/pad_steer_deadzone") / 100.0, get_value(&"controls/pad_move_deadzone") / 100.0)
		&"gameplay/units":
			Units.system = value
		&"accessibility/ui_scale":
			_apply_ui_scale()
		&"accessibility/color_vision":
			UiTheme.color_vision = value
		&"accessibility/reduced_flashing":
			flash_scale = 0.25 if value else 1.0
		&"accessibility/boost_mode", &"accessibility/free_look_mode":
			GameInput.toggled = {GameInput.BOOST: get_value(&"accessibility/boost_mode") == &"toggle",
				GameInput.FREE_LOOK: get_value(&"accessibility/free_look_mode") == &"toggle"}
			GameInput.release_latches()


## Goes through the Window node: on X11 it does not notice a size set on the DisplayServer, and the
## picture and the interface would keep the old one.
static func _apply_window() -> void:
	var window := _root()
	if window == null or DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor():
		return
	var monitor: int = get_value(&"display/monitor")
	var screen := monitor if monitor >= 0 and monitor < DisplayServer.get_screen_count() else window.current_screen
	var mode := Window.MODE_WINDOWED
	match get_value(&"display/window_mode"):
		&"borderless":
			mode = Window.MODE_FULLSCREEN
		&"exclusive":
			mode = Window.MODE_EXCLUSIVE_FULLSCREEN
	var was_fullscreen := window.mode != Window.MODE_WINDOWED
	if screen != window.current_screen:
		# A fullscreen window has to let go of its screen before it can move.
		if window.mode != Window.MODE_WINDOWED:
			window.mode = Window.MODE_WINDOWED
		window.current_screen = screen
	if window.mode != mode:
		window.mode = mode
	if mode != Window.MODE_WINDOWED:
		return
	var area := DisplayServer.screen_get_usable_rect(screen)
	var size := _parse_size(get_value(&"display/resolution"))
	if area.size.x > 0:
		size = size.min(area.size)
	if window.size != size:
		window.size = size
		window.position = area.position + (area.size - size) / 2
	if was_fullscreen:
		# The window manager adds the title bar a moment later and takes its height off the picture.
		window.get_tree().create_timer(0.3, true, false, true).timeout.connect(_apply_window)


static func _parse_size(text: String) -> Vector2i:
	var parts := text.split("x")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return Vector2i.ZERO
	var size := Vector2i(parts[0].to_int(), parts[1].to_int())
	return size if size.x >= 640 and size.y >= 360 and size.x <= 16384 and size.y <= 16384 else Vector2i.ZERO


static func _apply_render_scale() -> void:
	var root := _root()
	if root == null:
		return
	var scale: float = get_value(&"display/render_scale") / 100.0
	root.scaling_3d_scale = scale
	root.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	if scale < 1.0:
		match get_value(&"display/upscaler"):
			&"fsr1":
				root.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
			&"fsr2":
				root.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
	root.fsr_sharpness = 2.0 * (1.0 - get_value(&"display/sharpness") / 100.0)  # Godot: 0 = sharpest


## Menus are designed for 1080 lines and grow with the window, so they look the same on a 4K screen.
static func _apply_ui_scale() -> void:
	var root := _root()
	if root == null or DisplayServer.get_name() == "headless":
		return
	root.content_scale_factor = ui_factor(Vector2(root.size), get_value(&"accessibility/ui_scale"))


static func ui_factor(window: Vector2, percent: float) -> float:
	var room := window / MIN_LAYOUT
	# Small windows do not shrink the text below what can be read.
	var base := maxf(window.y / REFERENCE_HEIGHT, 0.8)
	return clampf(base * percent / 100.0, 0.25, maxf(minf(room.x, room.y), 0.25))


static func _root() -> Window:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root if tree != null else null
