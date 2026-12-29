class_name Transition
extends CanvasLayer
## Covers the screen while a sector is swapped or the player gets a new ship.

const SHADER := preload("res://shaders/transition.gdshader")

## Plain dark instead of rushing light lines (accessibility/reduced_motion).
var calm := false

var _rect: ColorRect
var _material: ShaderMaterial
var _cover := 0.0
var _goal := 0.0
var _speed := 3.0
var _time := 0.0


func _ready() -> void:
	layer = 5  # above the HUD, below screens and menus
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_rect = ColorRect.new()
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.material = _material
	_rect.visible = false
	add_child(_rect)


func get_material() -> ShaderMaterial:
	return _material


## Fades to covered. `tunnel` shows the light lines of a jump, else it is plain dark.
func cover(seconds: float, tunnel := true) -> void:
	_material.set_shader_parameter("tunnel", 1.0 if tunnel and not calm else 0.0)
	_goal = 1.0
	_speed = 1.0 / maxf(seconds, 0.01)
	while _cover < 1.0 and _goal == 1.0:
		await get_tree().process_frame
	await get_tree().process_frame


func reveal(seconds: float) -> void:
	_goal = 0.0
	_speed = 1.0 / maxf(seconds, 0.01)


func is_covered() -> bool:
	return _cover >= 1.0


func _process(delta: float) -> void:
	if _cover == 0.0 and _goal == 0.0:
		return
	# A long loading frame must not skip the animation.
	delta = minf(delta, 0.04)
	_time = fmod(_time + delta, 100.0)
	_cover = move_toward(_cover, _goal, _speed * delta)
	_rect.visible = _cover > 0.0
	_material.set_shader_parameter("cover", _cover)
	_material.set_shader_parameter("time", _time)
	_material.set_shader_parameter("aspect", _rect.size.x / maxf(_rect.size.y, 1.0))
