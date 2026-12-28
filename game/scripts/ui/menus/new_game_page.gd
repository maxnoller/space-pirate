class_name NewGamePage
extends MenuPage
## Pilot name, starting situation, difficulty and galaxy seed.

signal started(options: Dictionary)

var _name: LineEdit
var _seed: LineEdit
var _scenario: StringName = &"pilot"
var _difficulty: StringName
var _cards: Dictionary[StringName, Button] = {}
var _money: Dictionary[StringName, Label] = {}
var _difficulty_text: Label
var _start: Button


func _ready() -> void:
	_difficulty = Settings.get_value(&"gameplay/difficulty")
	build_frame("New game")
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	content.add_child(scroll)
	var inset := MarginContainer.new()
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "top", "right", "bottom"]:
		inset.add_theme_constant_override("margin_" + side, 4)
	scroll.add_child(inset)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	inset.add_child(column)

	column.add_child(UiTheme.label("Where you begin", UiTheme.CAPTION))
	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 14)
	column.add_child(cards)
	var group := ButtonGroup.new()
	for scenario in NewGameOptions.SCENARIOS:
		cards.add_child(_card(scenario, group))

	column.add_child(_gap())
	column.add_child(UiTheme.label("Difficulty", UiTheme.CAPTION))
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 24)
	column.add_child(line)
	var stepper := OptionStepper.new()
	stepper.labels = PackedStringArray(NewGameOptions.DIFFICULTIES.map(func(d: Dictionary) -> String: return d.label))
	stepper.index = NewGameOptions.DIFFICULTIES.find_custom(func(d: Dictionary) -> bool: return d.id == _difficulty)
	stepper.size_flags_horizontal = Control.SIZE_FILL
	stepper.custom_minimum_size.x = 340
	stepper.selected.connect(func(i: int) -> void:
		_difficulty = NewGameOptions.DIFFICULTIES[i].id
		_update())
	line.add_child(stepper)
	_difficulty_text = UiTheme.label("", UiTheme.DIM)
	_difficulty_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_difficulty_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_difficulty_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(_difficulty_text)

	column.add_child(_gap())
	var fields := HBoxContainer.new()
	fields.add_theme_constant_override("separation", 32)
	column.add_child(fields)
	_name = _field(fields, "Pilot name", "", "Optional")
	_name.max_length = 28
	_seed = _field(fields, "Galaxy seed", str(NewGameOptions.random_seed()), "")
	_seed.max_length = 24
	var dice := UiTheme.button("Another", func() -> void: _seed.text = str(NewGameOptions.random_seed()))
	dice.size_flags_vertical = Control.SIZE_SHRINK_END
	dice.tooltip_text = "The same seed always creates the same galaxy. Words work too."
	fields.add_child(dice)

	add_footer_space()
	_start = UiTheme.button("Start", _on_start, UiTheme.PRIMARY)
	_start.custom_minimum_size.x = 150
	_start.set_meta(&"sound", &"confirm")
	footer.add_child(_start)
	_update()


func first_focus() -> Control:
	return _cards[_scenario]


static func _gap() -> Control:
	var gap := Control.new()
	gap.custom_minimum_size.y = 8
	return gap


func _card(scenario: Dictionary, group: ButtonGroup) -> Button:
	var card := UiTheme.button("", func() -> void:
		_scenario = scenario.id
		_update())
	card.toggle_mode = true
	card.button_group = group
	card.button_pressed = scenario.id == _scenario
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size.y = 236
	var on := UiTheme.box(UiTheme.FILL_HOVER, UiTheme.NEEDLE, 0, 0.0)
	on.set_border_width_all(0)
	on.border_width_top = 3
	card.add_theme_stylebox_override("pressed", on)
	card.add_theme_stylebox_override("hover_pressed", on)
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	card.add_child(margin)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(box)
	box.add_child(UiTheme.label(scenario.label, UiTheme.HEADING))
	var text := UiTheme.label(scenario.text, UiTheme.DIM)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(text)
	var rest := Control.new()
	rest.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rest.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(rest)
	box.add_child(UiTheme.label(scenario.fleet, UiTheme.CAPTION))
	_money[scenario.id] = UiTheme.label("", UiTheme.VALUE)
	box.add_child(_money[scenario.id])
	_cards[scenario.id] = card
	return card


static func _field(parent: Control, title: String, text: String, placeholder: String) -> LineEdit:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(box)
	box.add_child(UiTheme.label(title, UiTheme.CAPTION))
	var field := LineEdit.new()
	field.text = text
	field.placeholder_text = placeholder
	box.add_child(field)
	return field


func _update() -> void:
	_difficulty_text.text = NewGameOptions.find(NewGameOptions.DIFFICULTIES, _difficulty).text
	for id in _money:
		_money[id].text = UiTheme.credits(NewGameOptions.starting_credits(_difficulty, id))


func options() -> Dictionary:
	return {name = _name.text.strip_edges(), seed = NewGameOptions.seed_from_text(_seed.text), scenario = _scenario, difficulty = _difficulty}


func _on_start() -> void:
	_start.disabled = true
	started.emit(options())
