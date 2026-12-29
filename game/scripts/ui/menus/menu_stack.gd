class_name MenuStack
extends Control
## Shows one page at a time and remembers the way back, including where the focus was.
## Pages are MenuPages; the root of the stack may be any Control.

signal changed

var _entries: Array[Dictionary] = []  # {page, focus}


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func depth() -> int:
	return _entries.size()


func top() -> Control:
	return _entries.back().page if not _entries.is_empty() else null


func open(page: Control) -> void:
	if not _entries.is_empty():
		_entries.back().focus = get_viewport().gui_get_focus_owner()
		top().visible = false
	_entries.append({page = page, focus = null})
	add_child(page)
	if page is MenuPage:
		page.closed.connect(back)
		_fade_in(page)
	_focus_first(page)
	changed.emit()


func back() -> void:
	if _entries.size() < 2 or (top() is MenuPage and not (top() as MenuPage).can_close()):
		return
	var entry: Dictionary = _entries.pop_back()
	if entry.page is MenuPage:
		(entry.page as MenuPage).on_closed()
	entry.page.queue_free()
	var page := top()
	page.visible = true
	var focus: Variant = _entries.back().focus
	if is_instance_valid(focus) and focus.is_visible_in_tree():
		focus.grab_focus()
	else:
		_focus_first(page)
	changed.emit()


## Closes everything above the root page.
func reset() -> void:
	for child in get_children():
		if child is MenuDialog:
			(child as MenuDialog).cancel()
	while _entries.size() > 1:
		var entry: Dictionary = _entries.pop_back()
		if entry.page is MenuPage:
			(entry.page as MenuPage).on_closed()
		entry.page.queue_free()
	if top() != null:
		top().visible = true
	changed.emit()


func has_dialog() -> bool:
	return get_children().any(func(c: Node) -> bool: return c is MenuDialog and not c.is_queued_for_deletion())


func _focus_first(page: Control) -> void:
	var target: Control = page.first_focus() if page.has_method(&"first_focus") else page.find_next_valid_focus()
	if target != null:
		target.grab_focus()


func _fade_in(page: Control) -> void:
	if Settings.get_value(&"accessibility/reduced_motion"):
		return
	page.modulate.a = 0.0
	create_tween().tween_property(page, "modulate:a", 1.0, 0.12)


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _entries.size() < 2:
		return
	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(GameInput.PAUSE_MENU):
		get_viewport().set_input_as_handled()
		UiRuntime.play(&"back")
		back()
