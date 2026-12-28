class_name GameScreen
extends Control
## Base of every page the ScreenManager shows. A screen builds its controls once in _build(), gets its
## arguments in _opened() and rereads the simulation in _refresh() a few times per second: the
## galaxy keeps running behind it.

var manager: ScreenManager
var refresh_interval := 0.5
var _since := 0.0
var _built := false

var sim: GalaxySim:
	get:
		return Game.sim


func open(args: Dictionary) -> void:
	if not _built:
		_built = true
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_build()
	_opened(args)
	refresh()


func refresh() -> void:
	_since = 0.0
	if sim != null:
		_refresh()


func _process(delta: float) -> void:
	_since += delta
	if _since >= refresh_interval and is_visible_in_tree():
		refresh()


## Reports a command's result in the status line. Returns true on success.
func report(error: String, success: String) -> bool:
	manager.notify(success if error.is_empty() else error, error.is_empty())
	refresh()
	return error.is_empty()


func _build() -> void:
	pass


func _opened(_args: Dictionary) -> void:
	pass


func _refresh() -> void:
	pass


## Esc / gamepad B. Return true if the screen used it (left a mode), false to close the screen.
func handle_cancel() -> bool:
	return false


## Control that gets keyboard and gamepad focus when the screen opens.
func first_focus() -> Control:
	return null
