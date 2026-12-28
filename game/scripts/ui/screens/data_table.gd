class_name DataTable
extends Control
## A sortable table that draws only the visible rows itself. The screens refresh several times a
## second with hundreds of rows; a node per cell would cost far more than the numbers are worth.
##
## Columns: {title, width, expand := 0.0, right := false, tip := "", sort := true}
## Rows: {key, cells: Array, dim := false, tip := ""} or {header = "Group title"}.
## Sorting stays inside the groups. A cell is a text or [text, sort value, colour, bar 0..1, dot colour]
## (the later entries optional, null to skip one).

signal row_selected(key: Variant)
signal row_activated(key: Variant)
signal row_context(key: Variant, at: Vector2)

const ROW_H := 27.0
const HEAD_H := 28.0
const PAD := 9.0
const SCROLL_W := 10.0

var columns: Array[Dictionary] = []
var empty_text := "Nothing here yet."
var selected: Variant = null
var sort_column := -1
var sort_descending := false

var _source: Array[Dictionary] = []
var _rows: Array[Dictionary] = []
var _hover := -1
var _hover_head := -1
var _bar := VScrollBar.new()


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(120, HEAD_H + ROW_H * 3)
	add_child(_bar)
	_bar.focus_mode = Control.FOCUS_NONE
	_bar.step = 1.0
	_bar.value_changed.connect(func(_v: float) -> void: queue_redraw())
	mouse_exited.connect(func() -> void:
		_hover = -1
		_hover_head = -1
		queue_redraw())
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	resized.connect(_layout)


func setup(cols: Array[Dictionary], sort_by := -1, descending := false) -> DataTable:
	columns = cols
	# A column is never narrower than its title.
	for c in columns:
		c.width = maxf(c.width, UiTheme.font().get_string_size(c.title, HORIZONTAL_ALIGNMENT_LEFT, -1, ScreenTheme.FONT_SMALL).x + PAD * 2.0 + 12.0)
	sort_column = sort_by
	sort_descending = descending
	queue_redraw()
	return self


## Replaces the content but keeps selection, scroll position and sorting.
func set_rows(rows: Array[Dictionary]) -> void:
	_source = rows
	_sort()


func row_count() -> int:
	var n := 0
	for row in _rows:
		n += 0 if row.has("header") else 1
	return n


func has_key(key: Variant) -> bool:
	return _index_of(key) >= 0


## Selects a row and tells listeners, exactly like a click on it.
func select(key: Variant) -> void:
	if _index_of(key) < 0:
		return
	selected = key
	_show_row(_index_of(key))
	row_selected.emit(key)
	queue_redraw()


func select_silent(key: Variant) -> void:
	selected = key
	queue_redraw()


func _same(a: Variant, b: Variant) -> bool:
	return typeof(a) == typeof(b) and a == b


func _index_of(key: Variant) -> int:
	if key == null:
		return -1
	for i in _rows.size():
		if _rows[i].has("key") and _same(_rows[i].key, key):
			return i
	return -1


func _sort() -> void:
	_rows = []
	var group: Array[Dictionary] = []
	for row in _source:
		if row.has("header"):
			_flush(group)
			_rows.append(row)
		else:
			group.append(row)
	_flush(group)
	_layout()


func _flush(group: Array[Dictionary]) -> void:
	if sort_column >= 0:
		# sort_custom is not stable: break ties by the incoming order, or equal rows would jump around.
		var order := {}
		for i in group.size():
			order[group[i].key] = i
		group.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var x: Variant = _sort_value(a)
			var y: Variant = _sort_value(b)
			if typeof(x) != typeof(y) and (x is String or y is String):
				x = str(x)
				y = str(y)
			if x == y:
				return order[a.key] < order[b.key]
			return x > y if sort_descending else x < y)
	_rows.append_array(group)
	group.clear()


func _sort_value(row: Dictionary) -> Variant:
	var cell: Variant = row.cells[sort_column]
	return cell[1] if cell is Array and cell.size() > 1 and cell[1] != null else cell[0] if cell is Array else cell


func _layout() -> void:
	var view := maxf(size.y - HEAD_H, 1.0)
	var total := _rows.size() * ROW_H
	_bar.visible = total > view
	_bar.position = Vector2(size.x - SCROLL_W, HEAD_H)
	_bar.size = Vector2(SCROLL_W, view)
	_bar.max_value = total
	_bar.page = view
	queue_redraw()


func _show_row(index: int) -> void:
	var y := index * ROW_H
	if y < _bar.value:
		_bar.value = y
	elif y + ROW_H > _bar.value + _bar.page:
		_bar.value = y + ROW_H - _bar.page


## Left edge and width of every column at the current size.
func _spans() -> PackedVector2Array:
	var fixed := 0.0
	var ratio := 0.0
	for c in columns:
		fixed += float(c.width)
		ratio += float(c.get("expand", 0.0))
	var room := size.x - (SCROLL_W + 2.0 if _bar.visible else 0.0)
	var spare := room - fixed
	var out := PackedVector2Array()
	var x := 0.0
	for c in columns:
		var w := float(c.width)
		if spare > 0.0 and ratio > 0.0:
			w += spare * float(c.get("expand", 0.0)) / ratio
		elif spare < 0.0:
			w *= room / fixed
		out.append(Vector2(x, w))
		x += w
	return out


func _draw() -> void:
	var font := get_theme_default_font()
	var fs := ScreenTheme.FONT
	var small := ScreenTheme.FONT_SMALL
	var spans := _spans()
	var room := size.x - (SCROLL_W + 2.0 if _bar.visible else 0.0)
	var base := (ROW_H + font.get_ascent(fs) - font.get_descent(fs)) * 0.5
	if _rows.is_empty():
		draw_multiline_string(font, Vector2(PAD, HEAD_H + 30.0), empty_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - PAD * 2.0,
			fs, -1, UiTheme.TEXT_DIM)
	var first := int(_bar.value / ROW_H) if _bar.visible else 0
	var scroll := _bar.value if _bar.visible else 0.0
	for i in range(first, _rows.size()):
		var row := _rows[i]
		var y := HEAD_H + i * ROW_H - scroll
		if y > size.y:
			break
		if row.has("header"):
			draw_string(font, Vector2(PAD, y + base + 1.0), row.header, HORIZONTAL_ALIGNMENT_LEFT, room - PAD * 2.0,
				small, UiTheme.TEXT_DIM)
			draw_line(Vector2(0, y + ROW_H - 0.5), Vector2(room, y + ROW_H - 0.5), ScreenTheme.HAIRLINE)
			continue
		if _same(row.key, selected):
			draw_rect(Rect2(0, y, room, ROW_H), ScreenTheme.ROW_ON)
			draw_rect(Rect2(0, y, 3, ROW_H), UiTheme.NEEDLE)
		elif i == _hover:
			draw_rect(Rect2(0, y, room, ROW_H), ScreenTheme.ROW_HOVER)
		draw_line(Vector2(0, y + ROW_H - 0.5), Vector2(room, y + ROW_H - 0.5), Color(ScreenTheme.HAIRLINE, 0.05))
		var dim: bool = row.get("dim", false)
		for c in columns.size():
			_draw_cell(font, fs, columns[c], row.cells[c], spans[c], y, base, dim)
	# Header last: it covers the half-scrolled first row.
	draw_rect(Rect2(0, 0, size.x, HEAD_H), ScreenTheme.HEAD)
	for c in columns.size():
		var right: bool = columns[c].get("right", false)
		var color := UiTheme.TEXT if c == sort_column or c == _hover_head else UiTheme.TEXT_DIM
		var w := spans[c].y - PAD * 2.0
		var title: String = columns[c].title
		if c == sort_column:
			w -= 11.0
			var tx := minf(font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, small).x, w)
			var ax := spans[c].x + PAD + (w + 11.0 if right else tx + 9.0) - 4.0
			var up := -1.0 if sort_descending else 1.0
			draw_colored_polygon(PackedVector2Array([Vector2(ax - 4, 14 + 2 * up), Vector2(ax + 4, 14 + 2 * up), Vector2(ax, 14 - 3 * up)]),
				UiTheme.ACCENT)
		draw_string(font, Vector2(spans[c].x + PAD, 19), title, HORIZONTAL_ALIGNMENT_RIGHT if right else HORIZONTAL_ALIGNMENT_LEFT,
			maxf(w, 1.0), small, color)
	draw_line(Vector2(0, HEAD_H - 0.5), Vector2(size.x, HEAD_H - 0.5), UiTheme.LINE)
	if has_focus(true):
		draw_rect(Rect2(Vector2(0.5, 0.5), size - Vector2.ONE), Color(UiTheme.ACCENT, 0.7), false, 1.0)


func _draw_cell(font: Font, fs: int, column: Dictionary, cell: Variant, span: Vector2, y: float, base: float, dim: bool) -> void:
	var content := ""
	var color := UiTheme.TEXT
	var x := span.x + PAD
	var w := span.y - PAD * 2.0
	if cell is Array:
		content = cell[0]
		if cell.size() > 2 and cell[2] != null:
			color = cell[2]
		if cell.size() > 3 and cell[3] != null:
			var bar := Rect2(x, y + ROW_H - 5.0, w, 2.0)
			draw_rect(bar, Color(1, 1, 1, 0.07))
			draw_rect(Rect2(bar.position, Vector2(w * clampf(cell[3], 0.0, 1.0), 2.0)), Color(UiTheme.ACCENT, 0.6))
		if cell.size() > 4 and cell[4] != null:
			draw_circle(Vector2(x + 4.0, y + ROW_H * 0.5), 4.0, cell[4], true, -1.0, true)
			x += 15.0
			w -= 15.0
	else:
		content = str(cell)
	if dim:
		color = Color(color, 0.5)
	if w > 4.0 and not content.is_empty():
		if font.get_string_size(content, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w:
			content = _shorten(font, fs, content, w)
		draw_string(font, Vector2(x, y + base), content,
			HORIZONTAL_ALIGNMENT_RIGHT if column.get("right", false) else HORIZONTAL_ALIGNMENT_LEFT, w, fs, color)


static func _shorten(font: Font, fs: int, content: String, w: float) -> String:
	var lo := 0
	var hi := content.length()
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if font.get_string_size(content.left(mid) + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= w:
			lo = mid
		else:
			hi = mid - 1
	return content.left(lo).rstrip(" ,") + "…"


func _row_at(at: Vector2) -> int:
	if at.y < HEAD_H:
		return -1
	var i := int((at.y - HEAD_H + (_bar.value if _bar.visible else 0.0)) / ROW_H)
	return i if i < _rows.size() and not _rows[i].has("header") else -1


func _column_at(at: Vector2) -> int:
	var spans := _spans()
	for c in spans.size():
		if at.x >= spans[c].x and at.x < spans[c].x + spans[c].y:
			return c
	return -1


func _get_tooltip(at: Vector2) -> String:
	if at.y < HEAD_H:
		var c := _column_at(at)
		return columns[c].get("tip", "") if c >= 0 else ""
	var row := _row_at(at)
	return _rows[row].get("tip", "") if row >= 0 else ""


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var h := _row_at(event.position)
		var hh := _column_at(event.position) if event.position.y < HEAD_H else -1
		if h != _hover or hh != _hover_head:
			_hover = h
			_hover_head = hh
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		_mouse_pressed(event)
	else:
		_keys(event)


func _mouse_pressed(event: InputEventMouseButton) -> void:
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			_bar.value += ROW_H * 3.0 * (-1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0)
			accept_event()
		MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT:
			grab_focus(true)
			accept_event()
			if event.position.y < HEAD_H:
				var c := _column_at(event.position)
				if event.button_index == MOUSE_BUTTON_LEFT and c >= 0 and columns[c].get("sort", true):
					# Numbers are most interesting from the top, names from A.
					sort_descending = not sort_descending if c == sort_column else bool(columns[c].get("right", false))
					sort_column = c
					_sort()
				return
			var i := _row_at(event.position)
			if i >= 0:
				select(_rows[i].key)
				if event.button_index == MOUSE_BUTTON_RIGHT:
					row_context.emit(_rows[i].key, get_screen_position() + event.position)
				elif event.double_click:
					row_activated.emit(_rows[i].key)


func _keys(event: InputEvent) -> void:
	var step := 0
	if event.is_action_pressed(&"ui_down", true):
		step = 1
	elif event.is_action_pressed(&"ui_up", true):
		step = -1
	elif event.is_action_pressed(&"ui_page_down", true):
		step = 10
	elif event.is_action_pressed(&"ui_page_up", true):
		step = -10
	elif event.is_action_pressed(&"ui_accept"):
		if _index_of(selected) >= 0:
			row_activated.emit(selected)
			accept_event()
		return
	else:
		return
	var i := _index_of(selected)
	var next := _next_row(i, step)
	# At the ends the event is left alone, so focus can move on to the neighbouring control.
	if next != i and next >= 0:
		select(_rows[next].key)
		accept_event()


func _next_row(from: int, step: int) -> int:
	var i := clampi(from + step, 0, _rows.size() - 1)
	var dir := signi(step)
	while i >= 0 and i < _rows.size() and _rows[i].has("header"):
		i += dir
	return i if i >= 0 and i < _rows.size() else from
