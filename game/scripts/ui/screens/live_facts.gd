class_name LiveFacts
extends RefCounted
## Value labels that reread their source on every refresh. Panels are built once per selection and
## only their texts change afterwards, so tooltips, focus and scrolling survive live data.

var _items: Array[Array] = []


func clear() -> void:
	_items.clear()


## `read` returns a text, or [text, colour].
func add(parent: Control, caption: String, read: Callable, tip := "") -> Label:
	return bind(UiKit.fact(parent, caption, "", tip), read)


func bind(target: Label, read: Callable) -> Label:
	_items.append([target, read])
	_update(target, read)
	return target


func refresh() -> void:
	for item in _items:
		if is_instance_valid(item[0]):
			_update(item[0], item[1])


func _update(target: Label, read: Callable) -> void:
	var value: Variant = read.call()
	var content: String = value[0] if value is Array else str(value)
	if target.text != content:
		target.text = content
	if value is Array:
		target.add_theme_color_override("font_color", value[1])
