class_name LoadingScreen
extends CanvasLayer
## Covers the screen from the moment a scene starts loading until its shaders are compiled. Lives
## on the root, so it survives the scene change: change_scene() loads, ShaderWarmup takes over for
## the second half and calls finish().

const MAIN_SCENE := "res://scenes/main.tscn"
const MENU_SCENE := "res://scenes/ui/menus/main_menu.tscn"
const FADE := 0.35

static var current: LoadingScreen

## The new scene warms up by itself and will call finish().
var claimed := false

var _root: Control
var _title: Label
var _step: Label
var _scale: InstrumentScale
var _target := 0.0
var _path := ""
var _frames_since_change := -1
var _leaving := false


## The visible loading screen, or a new one.
static func open(tree: SceneTree, title := "", step := "") -> LoadingScreen:
	if not is_instance_valid(current) or current._leaving:
		current = LoadingScreen.new()
		# Scenes open it from _ready(), while the root is still busy adding them.
		tree.root.add_child.call_deferred(current)
	if not title.is_empty():
		current._title.text = title
	current.set_progress(current._target, step)
	return current


static func change_scene(tree: SceneTree, path: String, title: String) -> void:
	var screen := open(tree, title, "Loading")
	screen._path = path
	screen.claimed = false
	screen._target = 0.0
	ResourceLoader.load_threaded_request(path)


## Starts the running Game.sim.
static func enter_game(tree: SceneTree) -> void:
	tree.paused = false
	var ship := Game.sim.player_ship() if Game.sim != null else null
	change_scene(tree, MAIN_SCENE, Game.sim.sectors[ship.sector_id].name if ship != null else "")


static func enter_menu(tree: SceneTree) -> void:
	tree.paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Game.sim = null
	change_scene(tree, MENU_SCENE, "")


func _init() -> void:
	name = "LoadingScreen"
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.theme = UiTheme.get_theme()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	var ground := ColorRect.new()
	ground.color = Color(0.012, 0.017, 0.023)
	ground.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(ground)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 96)
	margin.add_theme_constant_override("margin_bottom", 72)
	_root.add_child(margin)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_END
	column.add_theme_constant_override("separation", 14)
	margin.add_child(column)
	_title = UiTheme.label("", UiTheme.TITLE)
	column.add_child(_title)
	_step = UiTheme.label("", UiTheme.CAPTION)
	column.add_child(_step)
	_scale = InstrumentScale.new()
	_scale.major = 20
	_scale.custom_minimum_size.y = 30
	column.add_child(_scale)
	var tip := UiTheme.label(tips().pick_random(), UiTheme.DIM)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.custom_minimum_size.y = 56
	tip.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	column.add_child(tip)


## Nothing behind the screen may react while it covers everything.
func _input(event: InputEvent) -> void:
	if not _leaving and event is not InputEventMouseMotion:
		get_viewport().set_input_as_handled()


func _exit_tree() -> void:
	if current == self:
		current = null


func set_progress(value: float, step := "") -> void:
	_target = maxf(_target, value)
	if not step.is_empty():
		_step.text = step


## Fades away. Must be called on every loading screen that was claimed.
func finish(instant := false) -> void:
	if _leaving:
		return
	_leaving = true
	if instant or not is_inside_tree() or Settings.get_value(&"accessibility/reduced_motion"):
		queue_free()
		return
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in _root.get_children():
		(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tween := create_tween()
	tween.tween_property(_root, "modulate:a", 0.0, FADE)
	tween.tween_callback(queue_free)


func _process(delta: float) -> void:
	_scale.value = lerpf(_scale.value, _target, 1.0 - exp(-10.0 * delta))
	if _frames_since_change >= 0:
		_frames_since_change += 1
		if _frames_since_change > 4 and not claimed:
			finish()
	if _path.is_empty():
		return
	var progress: Array = []
	match ResourceLoader.load_threaded_get_status(_path, progress):
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			set_progress(progress[0] * 0.45)
		ResourceLoader.THREAD_LOAD_LOADED:
			var scene := ResourceLoader.load_threaded_get(_path) as PackedScene
			_path = ""
			set_progress(0.5, "Building the sector" if not _title.text.is_empty() else "Preparing")
			# Let the text appear: building the scene blocks for a moment.
			await get_tree().process_frame
			await get_tree().process_frame
			_frames_since_change = 0
			get_tree().change_scene_to_packed(scene)
		_:
			push_error("Cannot load " + _path)
			_path = ""
			finish()


static func tips() -> Array[String]:
	return [
		"With flight assist off (%s) the ship keeps drifting the way you pushed it. Turn around and shoot at whoever follows you." % GameInput.action_text(GameInput.TOGGLE_FLIGHT_ASSIST),
		"%s stops the ship from any speed, with or without flight assist." % GameInput.action_text(GameInput.FULL_STOP),
		"The green circle shows where you are really going, not where your nose points.",
		"Wing guns overheat after about four seconds. Short bursts keep them ready.",
		"Hold %s to charge the plasma cannon. A full charge does the most damage." % GameInput.action_text(GameInput.FIRE_SECONDARY),
		"The aiming circle turns green when the next shot will hit.",
		"Prices rise where a ware is scarce. Buy from the station that makes it, sell to the one that has run out.",
		"Hold %s to look around without turning the ship." % GameInput.action_text(GameInput.FREE_LOOK),
		"If the camera moves too much for comfort, try Reduce motion in the accessibility settings.",
		"%s saves quickly, %s loads that save again." % [GameInput.action_text(GameInput.QUICK_SAVE), GameInput.action_text(GameInput.QUICK_LOAD)],
		"The galaxy does not wait for you: factories run out, freighters get lost and prices move while you fly.",
	]
