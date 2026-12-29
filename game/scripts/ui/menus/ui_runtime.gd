class_name UiRuntime
extends Node
## Lives beside the current scene for the whole session. Gives every button and slider of every
## screen its sounds, knows whether the player holds a gamepad, saves changed settings and mutes
## the game in the background. Nobody has to register anything.

signal device_changed(gamepad: bool)

const DIR := "res://assets/audio/ui/"
const SOUNDS: Array[StringName] = [&"hover", &"click", &"back", &"tick", &"confirm", &"error"]
const VOLUME_DB := {&"hover": -14.0, &"tick": -12.0, &"click": -8.0, &"back": -9.0, &"confirm": -8.0, &"error": -8.0}
const SAVE_DELAY := 0.5

static var instance: UiRuntime
static var using_gamepad := false

var _players: Dictionary[StringName, AudioStreamPlayer] = {}
var _preview: AudioStreamPlayer
var _preview_left := 0.0
var _last_tick := 0
var _last_step := -1000
var _save_wait := 0.0


static func ensure(tree: SceneTree) -> void:
	if instance != null:
		return
	instance = UiRuntime.new()
	instance.name = "UiRuntime"
	# The first scene is usually still being added to the root.
	tree.root.add_child.call_deferred(instance)


static func play(sound: StringName) -> void:
	if instance != null and instance._players.has(sound) and instance.is_inside_tree():
		instance._players[sound].play()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	AudioBuses.ensure()
	for sound in SOUNDS:
		var player := AudioStreamPlayer.new()
		player.stream = load(DIR + sound + ".wav")
		player.volume_db = VOLUME_DB[sound]
		player.bus = AudioBuses.INTERFACE
		player.max_polyphony = 3
		add_child(player)
		_players[sound] = player
	_preview = AudioStreamPlayer.new()
	add_child(_preview)
	get_tree().node_added.connect(_wire)
	_wire_existing(get_tree().root)
	Settings.value_changed.connect(func(_key: StringName, _value: Variant) -> void: _save_wait = SAVE_DELAY)


func _exit_tree() -> void:
	Settings.save_if_needed()
	UiTheme.release()
	if instance == self:
		instance = null


func _process(delta: float) -> void:
	if _save_wait > 0.0:
		_save_wait -= delta
		if _save_wait <= 0.0:
			Settings.save_if_needed()
	if _preview_left > 0.0:
		_preview_left -= delta
		if _preview_left <= 0.0:
			_preview.stop()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			if Settings.get_value(&"audio/mute_unfocused"):
				AudioServer.set_bus_mute(0, true)
		NOTIFICATION_APPLICATION_FOCUS_IN:
			AudioBuses.set_volume(AudioBuses.MASTER, Settings.get_value(&"audio/master"))
		NOTIFICATION_WM_CLOSE_REQUEST:
			Settings.save_if_needed()


func _input(event: InputEvent) -> void:
	var pad := using_gamepad
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.5):
		pad = true
	elif event is InputEventKey or event is InputEventMouseButton or (event is InputEventMouseMotion and event.relative.length() > 3.0):
		pad = false
	if pad != using_gamepad:
		using_gamepad = pad
		device_changed.emit(pad)
	if event is not InputEventMouse:
		for action: StringName in [&"ui_up", &"ui_down", &"ui_left", &"ui_right", &"ui_focus_next", &"ui_focus_prev"]:
			if event.is_action_pressed(action, true):
				_last_step = Time.get_ticks_msec()


# --- Sounds -----------------------------------------------------------------------------------

func _wire_existing(node: Node) -> void:
	_wire(node)
	for child in node.get_children(true):
		_wire_existing(child)


func _wire(node: Node) -> void:
	if node is BaseButton:
		var button := node as BaseButton
		button.mouse_entered.connect(_on_hover.bind(button))
		button.focus_entered.connect(_on_focus)
		button.pressed.connect(_on_pressed.bind(button))
	elif node is Slider:
		(node as Slider).value_changed.connect(_on_slider_moved.bind(node))
		(node as Slider).focus_entered.connect(_on_focus)


func _on_hover(button: BaseButton) -> void:
	if not button.disabled:
		play(&"hover")


## Focus also moves by itself when a page opens; only steps of the player are heard.
func _on_focus() -> void:
	if Time.get_ticks_msec() - _last_step < 60:
		play(&"hover")


## A button can carry another sound: button.set_meta(&"sound", &"confirm"), or &"" for none.
func _on_pressed(button: BaseButton) -> void:
	var sound: StringName = button.get_meta(&"sound", &"click")
	if sound != &"":
		play(sound)


func _on_slider_moved(_value: float, slider: Slider) -> void:
	var now := Time.get_ticks_msec()
	if slider.is_visible_in_tree() and now - _last_tick > 45:
		_last_tick = now
		play(&"tick")


## Lets the player hear a bus while its slider moves.
func preview(bus: StringName) -> void:
	if _preview_left > 0.0 and _preview.bus == bus:
		_preview_left = 1.6
		return
	var stream: AudioStream
	match bus:
		AudioBuses.MUSIC:
			stream = load(DIR + "menu_music.wav")
		AudioBuses.ENGINE:
			stream = load(DIR + "engine_idle.wav")
		AudioBuses.INTERFACE:
			return  # the slider itself ticks
		_:
			stream = load("res://assets/audio/weapons/plasma_fire_1.wav")
	_preview.stream = stream
	_preview.bus = bus if bus != AudioBuses.MASTER else AudioBuses.EFFECTS
	_preview.volume_db = -6.0
	_preview.play()
	_preview_left = 1.6
