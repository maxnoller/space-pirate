class_name SettingRow
extends PanelContainer
## One line of the settings menu: name, control, value. Built from the definition in Settings.

## The player reached this row (mouse or focus): show its description.
signal noticed(key: StringName)
## The player chose a value. The menu decides what to do with it.
signal chosen(key: StringName, value: Variant)

const CONTROL_WIDTH := 340.0

var key: StringName
var control: Control
var _label: Label
var _value: Label
var _reset: Button
var _type: StringName
var _options: Array = []
var _updating := false


func _init(setting: StringName) -> void:
	key = setting
	var def := Settings.definition(key)
	_type = def.type
	mouse_filter = Control.MOUSE_FILTER_PASS
	_set_lit(false)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	add_child(line)
	_label = UiTheme.label(def.label)
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label.clip_text = true
	_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.add_child(_label)
	_reset = UiTheme.button("", _choose_default, UiTheme.FLAT)
	_reset.icon = UiTheme.icon(18, "<path d='M4.2 6.2A6 6 0 1 1 3 9.6M4 2.6v4h4' fill='none' stroke='#fff' stroke-width='1.6'/>")
	_reset.tooltip_text = "Back to the default"
	_reset.focus_mode = Control.FOCUS_NONE  # Delete does the same from the keyboard
	line.add_child(_reset)
	var holder := HBoxContainer.new()
	holder.custom_minimum_size = Vector2(CONTROL_WIDTH, 40)
	line.add_child(holder)
	control = _make_control(def, holder)
	control.focus_entered.connect(_on_focus.bind(true))
	control.focus_exited.connect(_on_focus.bind(false))
	mouse_entered.connect(func() -> void: noticed.emit(key))
	refresh()


func _make_control(def: Dictionary, holder: HBoxContainer) -> Control:
	match _type:
		&"toggle":
			var toggle := CheckButton.new()
			toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			toggle.toggled.connect(_choose)
			holder.add_child(toggle)
			return toggle
		&"range":
			var slider := ScaleSlider.new()
			slider.min_value = def.min
			slider.max_value = def.max
			slider.step = def.step
			slider.default_value = def.default
			slider.value_changed.connect(_choose)
			holder.add_child(slider)
			_value = UiTheme.label("", UiTheme.VALUE)
			_value.custom_minimum_size.x = 64
			_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			holder.add_child(_value)
			return slider
	_options = Settings.options_of(key)
	if (def.options as Array).is_empty() or _options.size() > 9:
		var list := OptionButton.new()
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.clip_text = true
		list.fit_to_longest_item = false
		list.alignment = HORIZONTAL_ALIGNMENT_LEFT
		for option: Array in _options:
			list.add_item(option[1])
		list.item_selected.connect(func(i: int) -> void: _choose(_options[i][0]))
		holder.add_child(list)
		return list
	var stepper := OptionStepper.new()
	stepper.labels = PackedStringArray(_options.map(func(o: Array) -> String: return o[1]))
	stepper.selected.connect(func(i: int) -> void: _choose(_options[i][0]))
	holder.add_child(stepper)
	return stepper


## Shows the current value without telling anyone.
func refresh() -> void:
	_updating = true
	var value: Variant = Settings.get_value(key)
	var active := Settings.inactive_reason(key).is_empty()
	match _type:
		&"toggle":
			(control as CheckButton).set_pressed_no_signal(value)
			(control as CheckButton).text = "On" if value else "Off"
			(control as CheckButton).disabled = not active
		&"range":
			(control as Slider).set_value_no_signal(value)
			(control as Slider).editable = active
			control.queue_redraw()
			_value.text = Settings.text_of(key)
			_value.modulate.a = 1.0 if active else 0.35
		_:
			var at := 0
			for i in _options.size():
				if _options[i][0] == value:
					at = i
			if control is OptionButton:
				(control as OptionButton).select(at)
				(control as OptionButton).disabled = not active
			else:
				(control as OptionStepper).index = at
				(control as OptionStepper).disabled = not active
	_label.modulate.a = 1.0 if active else 0.4
	_reset.modulate.a = 0.0 if Settings.is_default(key) else 1.0
	_reset.disabled = Settings.is_default(key)
	_updating = false


func _choose(value: Variant) -> void:
	if not _updating:
		noticed.emit(key)
		chosen.emit(key, value)


func _choose_default() -> void:
	_choose(Settings.default_of(key))


func _on_focus(on: bool) -> void:
	_set_lit(on)
	if on:
		noticed.emit(key)


func _set_lit(on: bool) -> void:
	var s := UiTheme.box(UiTheme.FILL if on else Color.TRANSPARENT, Color.TRANSPARENT, 0, 4.0)
	s.content_margin_left = 14.0
	s.content_margin_right = 8.0
	s.border_color = UiTheme.NEEDLE if on else Color.TRANSPARENT
	s.border_width_left = 3
	add_theme_stylebox_override("panel", s)


func _input(event: InputEvent) -> void:
	var wanted: bool = event.is_action_pressed(&"ui_text_delete") \
		or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_X)
	if wanted and control.has_focus() and not Settings.is_default(key):
		get_viewport().set_input_as_handled()
		UiRuntime.play(&"back")
		_choose_default()
