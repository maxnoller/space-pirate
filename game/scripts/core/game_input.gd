class_name GameInput
extends RefCounted
## Every input action, its default bindings and the player's own bindings.
##
## Actions are registered in code (not in project.godot) so the bindings live next to the code
## that documents them. Each action has four slots: keyboard/mouse 1 and 2, gamepad 1 and 2. A
## binding is a short text code, which makes it easy to save and compare:
##   key:<physical keycode>   the same place on every keyboard layout (WASD)
##   label:<keycode>          the key with this letter printed on it (Z on QWERTY and QWERTZ)
##   mouse:<button>   pad:<button>   axis:<axis>:<-1|1>

const THRUST_FORWARD := &"thrust_forward"
const THRUST_BACK := &"thrust_back"
const STRAFE_LEFT := &"strafe_left"
const STRAFE_RIGHT := &"strafe_right"
const THRUST_UP := &"thrust_up"
const THRUST_DOWN := &"thrust_down"
const ROLL_LEFT := &"roll_left"
const ROLL_RIGHT := &"roll_right"
const PITCH_UP := &"pitch_up"
const PITCH_DOWN := &"pitch_down"
const YAW_LEFT := &"yaw_left"
const YAW_RIGHT := &"yaw_right"
const BOOST := &"boost"
const FIRE := &"fire"
const FIRE_SECONDARY := &"fire_secondary"
const CYCLE_AIM_ASSIST := &"cycle_aim_assist"
const CYCLE_TARGET := &"cycle_target"
const FULL_STOP := &"full_stop"
const TOGGLE_FLIGHT_ASSIST := &"toggle_flight_assist"
const TOGGLE_CAMERA := &"toggle_camera"
const FREE_LOOK := &"free_look"
const ZOOM_IN := &"zoom_in"
const ZOOM_OUT := &"zoom_out"
const TOGGLE_MOUSE_CAPTURE := &"toggle_mouse_capture"
const TRAVEL_DRIVE := &"travel_drive"
const DOCK := &"dock"
const AUTOPILOT := &"autopilot"
const OPEN_MAP := &"open_map"
const OPEN_COMPANY := &"open_company"
const OPEN_MISSIONS := &"open_missions"
const TOGGLE_HELP := &"toggle_help"
const TOGGLE_PERF := &"toggle_perf"
const CYCLE_QUALITY := &"cycle_quality"
const PAUSE_MENU := &"pause_menu"
const QUICK_SAVE := &"quick_save"
const QUICK_LOAD := &"quick_load"

enum Slot { KEY_1, KEY_2, PAD_1, PAD_2 }

const SLOT_COUNT := 4
const STICK_ACTIONS: Array[StringName] = [PITCH_UP, PITCH_DOWN, YAW_LEFT, YAW_RIGHT]
const MOVE_ACTIONS: Array[StringName] = [THRUST_FORWARD, THRUST_BACK, STRAFE_LEFT, STRAFE_RIGHT]
const TRIGGER_ACTIONS: Array[StringName] = [FIRE, FIRE_SECONDARY]

## Actions the player switched from "hold" to "press once, press again" (accessibility).
static var toggled: Dictionary[StringName, bool] = {}

static var _latched: Dictionary[StringName, bool] = {}
## Array of {id, group, label, defaults: [4 codes]} in the order menus show them.
static var _actions: Array[Dictionary] = []
static var _by_id: Dictionary[StringName, Dictionary] = {}
## action -> Array of 4 codes ("" = free)
static var _slots: Dictionary[StringName, Array] = {}


## Registers all actions that are not defined yet. Safe to call more than once.
static func register_defaults() -> void:
	_build_table()
	# The engine's menu actions know the D-pad, but not which buttons confirm and go back.
	_add_menu_button(&"ui_accept", JOY_BUTTON_A)
	_add_menu_button(&"ui_cancel", JOY_BUTTON_B)
	for def in _actions:
		var id: StringName = def.id
		if not _slots.has(id):
			_slots[id] = (def.defaults as Array).duplicate()
		if not InputMap.has_action(id):
			InputMap.add_action(id, _default_deadzone(id))
			_apply(id)


static func _add_menu_button(action: StringName, button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.device = -1
	if not InputMap.action_has_event(action, event):
		InputMap.action_add_event(action, event)


static func _build_table() -> void:
	if not _actions.is_empty():
		return
	_group("Movement")
	_action(THRUST_FORWARD, "Throttle up", _k(KEY_W), "", _a(JOY_AXIS_LEFT_Y, -1))
	_action(THRUST_BACK, "Throttle down", _k(KEY_S), "", _a(JOY_AXIS_LEFT_Y, 1))
	_action(STRAFE_LEFT, "Strafe left", _k(KEY_A), "", _a(JOY_AXIS_LEFT_X, -1))
	_action(STRAFE_RIGHT, "Strafe right", _k(KEY_D), "", _a(JOY_AXIS_LEFT_X, 1))
	_action(THRUST_UP, "Thrust up", _k(KEY_SPACE), "", _p(JOY_BUTTON_DPAD_UP))
	_action(THRUST_DOWN, "Thrust down", _k(KEY_CTRL), "", _p(JOY_BUTTON_DPAD_DOWN))
	_action(ROLL_LEFT, "Roll left", _k(KEY_Q), "", _p(JOY_BUTTON_LEFT_SHOULDER))
	_action(ROLL_RIGHT, "Roll right", _k(KEY_E), "", _p(JOY_BUTTON_RIGHT_SHOULDER))
	# Mouse pitch/yaw goes through the virtual joystick in PlayerFlightInput.
	_action(PITCH_UP, "Pitch up", "", "", _a(JOY_AXIS_RIGHT_Y, -1))
	_action(PITCH_DOWN, "Pitch down", "", "", _a(JOY_AXIS_RIGHT_Y, 1))
	_action(YAW_LEFT, "Turn left", "", "", _a(JOY_AXIS_RIGHT_X, -1))
	_action(YAW_RIGHT, "Turn right", "", "", _a(JOY_AXIS_RIGHT_X, 1))
	_group("Drives and assistance")
	_action(BOOST, "Boost", _k(KEY_SHIFT), "", _p(JOY_BUTTON_A), _p(JOY_BUTTON_LEFT_STICK))
	_action(TRAVEL_DRIVE, "Travel drive", _k(KEY_J))
	_action(AUTOPILOT, "Autopilot", _l(KEY_P))
	_action(FULL_STOP, "Full stop", _k(KEY_X), "", _p(JOY_BUTTON_B))
	_action(TOGGLE_FLIGHT_ASSIST, "Flight assist on / off", _l(KEY_Z), "", _p(JOY_BUTTON_Y))
	_action(DOCK, "Dock / undock", _k(KEY_F))
	_group("Combat")
	_action(FIRE, "Fire guns", _m(MOUSE_BUTTON_LEFT), "", _a(JOY_AXIS_TRIGGER_RIGHT, 1))
	_action(FIRE_SECONDARY, "Charge cannon", _m(MOUSE_BUTTON_RIGHT), "", _a(JOY_AXIS_TRIGGER_LEFT, 1))
	_action(CYCLE_TARGET, "Next target", _k(KEY_T), "", _p(JOY_BUTTON_BACK))
	_action(CYCLE_AIM_ASSIST, "Aim assist level", _k(KEY_G))
	_group("Camera")
	_action(TOGGLE_CAMERA, "Cockpit / chase view", _k(KEY_V), "", _p(JOY_BUTTON_X))
	_action(FREE_LOOK, "Free look", _k(KEY_C), "", _p(JOY_BUTTON_RIGHT_STICK))
	_action(ZOOM_IN, "Zoom in", _m(MOUSE_BUTTON_WHEEL_UP), "", _p(JOY_BUTTON_DPAD_RIGHT))
	_action(ZOOM_OUT, "Zoom out", _m(MOUSE_BUTTON_WHEEL_DOWN), "", _p(JOY_BUTTON_DPAD_LEFT))
	_group("Company")
	# Share button on Xbox pads, touchpad click on PlayStation pads.
	_action(OPEN_MAP, "Map", _l(KEY_M), "", _p(JOY_BUTTON_MISC1), _p(JOY_BUTTON_TOUCHPAD))
	_action(OPEN_COMPANY, "Company", _l(KEY_K))
	_action(OPEN_MISSIONS, "Missions", _l(KEY_L))
	_group("Game")
	_action(PAUSE_MENU, "Pause menu / back", _l(KEY_ESCAPE), "", _p(JOY_BUTTON_START))
	_action(QUICK_SAVE, "Quick save", _l(KEY_F5))
	_action(QUICK_LOAD, "Quick load", _l(KEY_F9))
	_action(TOGGLE_HELP, "Show controls", _l(KEY_F1))
	_action(TOGGLE_PERF, "Performance data", _l(KEY_F2))
	_action(CYCLE_QUALITY, "Next graphics preset", _l(KEY_F3))
	_action(TOGGLE_MOUSE_CAPTURE, "Free the mouse")


static var _current_group := ""


static func _group(name: String) -> void:
	_current_group = name


static func _action(id: StringName, label: String, key_1 := "", key_2 := "", pad_1 := "", pad_2 := "") -> void:
	var def := {id = id, group = _current_group, label = label, defaults = [key_1, key_2, pad_1, pad_2]}
	_actions.append(def)
	_by_id[id] = def


static func _k(key: Key) -> String:
	return "key:%d" % key


static func _l(key: Key) -> String:
	return "label:%d" % key


static func _m(button: MouseButton) -> String:
	return "mouse:%d" % button


static func _p(button: JoyButton) -> String:
	return "pad:%d" % button


static func _a(axis: JoyAxis, direction: int) -> String:
	return "axis:%d:%d" % [axis, direction]


static func _default_deadzone(action: StringName) -> float:
	if action in STICK_ACTIONS:
		return 0.15
	return 0.3 if action in TRIGGER_ACTIONS else 0.2


## Dead zones of the two gamepad sticks, 0..1.
static func set_stick_deadzones(steer: float, move: float) -> void:
	for action in STICK_ACTIONS:
		InputMap.action_set_deadzone(action, steer)
	for action in MOVE_ACTIONS:
		InputMap.action_set_deadzone(action, move)


# --- Hold or toggle ---------------------------------------------------------------------------

## Use instead of Input.is_action_pressed() for actions that can be set to toggle.
static func is_held(action: StringName) -> bool:
	if toggled.get(action, false):
		return _latched.get(action, false)
	return Input.is_action_pressed(action)


## Call with every unhandled event while flying.
static func update_latches(event: InputEvent) -> void:
	for action in toggled:
		if toggled[action] and event.is_action_pressed(action):
			_latched[action] = not _latched.get(action, false)


static func release_latch(action: StringName) -> void:
	_latched.erase(action)


static func release_latches() -> void:
	_latched.clear()


# --- Bindings ---------------------------------------------------------------------------------

static func actions() -> Array[Dictionary]:
	_build_table()
	return _actions


static func action_label(action: StringName) -> String:
	_build_table()
	return _by_id[action].label


static func get_binding(action: StringName, slot: int) -> String:
	return _slots[action][slot]


static func set_binding(action: StringName, slot: int, code: String) -> void:
	_slots[action][slot] = code
	_apply(action)


## Binds `code` and takes it away from every other slot that uses it.
static func take_binding(action: StringName, slot: int, code: String) -> void:
	for other in find_conflicts(action, slot, code):
		set_binding(other.action, other.slot, "")
	set_binding(action, slot, code)


## Other slots that react to the same key, button or stick: [{action, slot}].
static func find_conflicts(action: StringName, slot: int, code: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if code.is_empty():
		return out
	var wanted := _canonical(code)
	for id in _slots:
		for i in SLOT_COUNT:
			if (id != action or i != slot) and not _slots[id][i].is_empty() and _canonical(_slots[id][i]) == wanted:
				out.append({action = id, slot = i})
	return out


static func is_modified(action: StringName) -> bool:
	return _slots[action] != _by_id[action].defaults


static func reset(action: StringName) -> void:
	_slots[action] = (_by_id[action].defaults as Array).duplicate()
	_apply(action)


static func reset_all() -> void:
	for def in _actions:
		reset(def.id)


## Only what differs from the defaults, for the settings file.
static func export_bindings() -> Dictionary:
	var out := {}
	for id in _slots:
		if is_modified(id):
			out[String(id)] = PackedStringArray(_slots[id])
	return out


static func import_bindings(saved: Dictionary) -> void:
	register_defaults()
	for def in _actions:
		var id: StringName = def.id
		var codes: Variant = saved.get(String(id))
		var clean: Array = (def.defaults as Array).duplicate()
		if codes is PackedStringArray and codes.size() == SLOT_COUNT:
			for i in SLOT_COUNT:
				if codes[i].is_empty() or (event_from_code(codes[i]) != null and is_pad_code(codes[i]) == (i >= Slot.PAD_1)):
					clean[i] = codes[i]
		# The way into the menus must never get lost.
		if id == PAUSE_MENU and clean[Slot.KEY_1].is_empty() and clean[Slot.KEY_2].is_empty():
			clean[Slot.KEY_1] = def.defaults[0]
		_slots[id] = clean
		_apply(id)


static func _apply(action: StringName) -> void:
	InputMap.action_erase_events(action)
	for code: String in _slots[action]:
		var ev := event_from_code(code)
		if ev != null:
			InputMap.action_add_event(action, ev)


static func event_from_code(code: String) -> InputEvent:
	var parts := code.split(":")
	if parts.size() < 2 or not parts[1].is_valid_int():
		return null
	var value := parts[1].to_int()
	match parts[0]:
		"key":
			var ev := InputEventKey.new()
			ev.physical_keycode = value as Key
			return ev
		"label":
			var ev := InputEventKey.new()
			ev.keycode = value as Key
			return ev
		"mouse":
			var ev := InputEventMouseButton.new()
			ev.button_index = value as MouseButton
			return ev
		"pad":
			var ev := InputEventJoypadButton.new()
			ev.button_index = value as JoyButton
			return ev
		"axis":
			if parts.size() == 3 and parts[2].is_valid_int():
				var ev := InputEventJoypadMotion.new()
				ev.axis = value as JoyAxis
				ev.axis_value = signf(parts[2].to_float())
				return ev
	return null


## Code for something the player just pressed, or "" if it cannot be bound.
static func code_from_event(event: InputEvent) -> String:
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return ""
		if key.physical_keycode != KEY_NONE:
			return "key:%d" % key.physical_keycode
		return "label:%d" % key.keycode if key.keycode != KEY_NONE else ""
	if event is InputEventMouseButton:
		return "mouse:%d" % event.button_index if event.pressed else ""
	if event is InputEventJoypadButton:
		return "pad:%d" % event.button_index if event.pressed else ""
	if event is InputEventJoypadMotion and absf(event.axis_value) > 0.6:
		return "axis:%d:%d" % [event.axis, int(signf(event.axis_value))]
	return ""


static func is_pad_code(code: String) -> bool:
	return code.begins_with("pad:") or code.begins_with("axis:")


## Two codes mean the same input when their canonical forms are equal.
static func _canonical(code: String) -> String:
	if code.begins_with("key:"):
		return "label:%d" % _printed_key(code.get_slice(":", 1).to_int())
	return code


## The key the player's layout prints on a physical key.
static func _printed_key(physical: int) -> int:
	if DisplayServer.get_name() == "headless":
		return physical
	var printed := DisplayServer.keyboard_get_label_from_physical(physical as Key)
	return printed if printed != KEY_NONE else physical


# --- Names -------------------------------------------------------------------------------------

const _KEY_NAMES := {
	KEY_ESCAPE: "Esc", KEY_SPACE: "Space", KEY_ENTER: "Enter", KEY_KP_ENTER: "Num Enter", KEY_BACKSPACE: "Backspace",
	KEY_PAGEUP: "Page Up", KEY_PAGEDOWN: "Page Down", KEY_CAPSLOCK: "Caps Lock", KEY_PRINT: "Print",
	KEY_UP: "Up", KEY_DOWN: "Down", KEY_LEFT: "Left", KEY_RIGHT: "Right", KEY_META: "Super",
	KEY_COMMA: ",", KEY_PERIOD: ".", KEY_MINUS: "-", KEY_PLUS: "+", KEY_SEMICOLON: ";", KEY_SLASH: "/",
	KEY_BACKSLASH: "\\", KEY_BRACKETLEFT: "[", KEY_BRACKETRIGHT: "]", KEY_EQUAL: "=", KEY_APOSTROPHE: "'",
	KEY_NUMBERSIGN: "#", KEY_LESS: "<", KEY_QUOTELEFT: "`", KEY_ASCIICIRCUM: "^", 0xB4: "´",
	KEY_KP_ADD: "Num +", KEY_KP_SUBTRACT: "Num -", KEY_KP_MULTIPLY: "Num *", KEY_KP_DIVIDE: "Num /", KEY_KP_PERIOD: "Num ,",
}
const _MOUSE_NAMES := {
	MOUSE_BUTTON_LEFT: "Left mouse", MOUSE_BUTTON_RIGHT: "Right mouse", MOUSE_BUTTON_MIDDLE: "Middle mouse",
	MOUSE_BUTTON_WHEEL_UP: "Wheel up", MOUSE_BUTTON_WHEEL_DOWN: "Wheel down", MOUSE_BUTTON_WHEEL_LEFT: "Wheel left",
	MOUSE_BUTTON_WHEEL_RIGHT: "Wheel right", MOUSE_BUTTON_XBUTTON1: "Mouse 4", MOUSE_BUTTON_XBUTTON2: "Mouse 5",
}
const _PAD_NAMES := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y", JOY_BUTTON_BACK: "Back",
	JOY_BUTTON_GUIDE: "Guide", JOY_BUTTON_START: "Start", JOY_BUTTON_LEFT_STICK: "L stick click",
	JOY_BUTTON_RIGHT_STICK: "R stick click", JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_DPAD_UP: "D-pad up", JOY_BUTTON_DPAD_DOWN: "D-pad down", JOY_BUTTON_DPAD_LEFT: "D-pad left",
	JOY_BUTTON_DPAD_RIGHT: "D-pad right", JOY_BUTTON_PADDLE1: "Paddle 1", JOY_BUTTON_PADDLE2: "Paddle 2",
	JOY_BUTTON_PADDLE3: "Paddle 3", JOY_BUTTON_PADDLE4: "Paddle 4", JOY_BUTTON_TOUCHPAD: "Touchpad", JOY_BUTTON_MISC1: "Share",
}
const _PLAYSTATION_NAMES := {
	JOY_BUTTON_A: "Cross", JOY_BUTTON_B: "Circle", JOY_BUTTON_X: "Square", JOY_BUTTON_Y: "Triangle",
	JOY_BUTTON_BACK: "Create", JOY_BUTTON_START: "Options", JOY_BUTTON_LEFT_SHOULDER: "L1", JOY_BUTTON_RIGHT_SHOULDER: "R1",
	JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
}
const _AXIS_NAMES := {
	JOY_AXIS_LEFT_X: ["L stick left", "L stick right"], JOY_AXIS_LEFT_Y: ["L stick up", "L stick down"],
	JOY_AXIS_RIGHT_X: ["R stick left", "R stick right"], JOY_AXIS_RIGHT_Y: ["R stick up", "R stick down"],
	JOY_AXIS_TRIGGER_LEFT: ["LT", "LT"], JOY_AXIS_TRIGGER_RIGHT: ["RT", "RT"],
}


## What the player reads: "W", "Left mouse", "RT". Keys are named as printed on the keyboard.
static func describe(code: String) -> String:
	if code.is_empty():
		return ""
	var parts := code.split(":")
	var value := parts[1].to_int()
	match parts[0]:
		"key":
			return _key_name(_printed_key(value))
		"label":
			return _key_name(value)
		"mouse":
			return _MOUSE_NAMES.get(value, "Mouse %d" % value)
		"pad":
			if _is_playstation() and _PLAYSTATION_NAMES.has(value):
				return _PLAYSTATION_NAMES[value]
			return _PAD_NAMES.get(value, "Button %d" % value)
		"axis":
			if _is_playstation() and value == JOY_AXIS_TRIGGER_LEFT:
				return "L2"
			if _is_playstation() and value == JOY_AXIS_TRIGGER_RIGHT:
				return "R2"
			if _AXIS_NAMES.has(value):
				return _AXIS_NAMES[value][0 if parts[2].begins_with("-") else 1]
			return "Axis %d%s" % [value, "-" if parts[2].begins_with("-") else "+"]
	return code


static func _key_name(key: int) -> String:
	if _KEY_NAMES.has(key):
		return _KEY_NAMES[key]
	var name := OS.get_keycode_string(key as Key)
	return name.replace("Kp ", "Num ") if not name.is_empty() else "Key %d" % key


static func _is_playstation() -> bool:
	for id in Input.get_connected_joypads():
		var name := Input.get_joy_name(id).to_lower()
		return "sony" in name or "playstation" in name or "ps4" in name or "ps5" in name or "dualsense" in name or "dualshock" in name
	return false


## The bindings of an action for a prompt: "F" or "Shift, Mouse 4"; "not bound" if there is none.
static func action_text(action: StringName, gamepad := false) -> String:
	var names := PackedStringArray()
	for slot in ([Slot.PAD_1, Slot.PAD_2] if gamepad else [Slot.KEY_1, Slot.KEY_2]):
		var name := describe(get_binding(action, slot))
		if not name.is_empty():
			names.append(name)
	return ", ".join(names) if not names.is_empty() else "not bound"
