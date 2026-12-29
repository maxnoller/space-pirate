class_name ShipCompare
extends VBoxContainer
## The numbers of a ship class as bars, compared with another class.

const STATS: Array[Array] = [["Hull", "hull", ""], ["Shield", "shield", ""], ["Cargo hold", "cargo", " m³"], ["Travel speed", "travel_speed", " m/s"]]

var _bars: Array[StatBar] = []


func _init() -> void:
	add_theme_constant_override("separation", 3)
	for stat in STATS:
		var bar := StatBar.new()
		_bars.append(bar)
		add_child(bar)


## `other` may be &"" for no comparison.
func show_class(id: StringName, other: StringName = &"") -> void:
	for i in STATS.size():
		var key: String = STATS[i][1]
		var full := 0.0
		for c: Dictionary in GameData.SHIP_CLASSES.values():
			if c.size == GameData.SHIP_CLASSES[id].size or (other != &"" and c.size == GameData.SHIP_CLASSES[other].size):
				full = maxf(full, c[key])
		_bars[i].show_values(STATS[i][0], GameData.SHIP_CLASSES[id][key],
			float(GameData.SHIP_CLASSES[other][key]) if other != &"" else NAN, full, STATS[i][2])
