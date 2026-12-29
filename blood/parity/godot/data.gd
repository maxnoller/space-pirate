extends "reference.gd"
## The tables of GameData, one hash per table, or with PARITY_FULL=1 every row.

const ROLES := [&"fighter", &"freighter", &"miner", &"escort"]
const SIZES := ["S", "M", "L"]

var full := OS.get_environment("PARITY_FULL") == "1"
var rows: Array[PackedByteArray] = []
var row := StreamPeerBuffer.new()


func _initialize() -> void:
	open("data.bin")
	put_bool(full)
	for id: StringName in GameData.WARES:
		var w: Dictionary = GameData.WARES[id]
		_text(w.name)
		row.put_double(w.volume)
		for value: int in [w.min, w.avg, w.max, w.tier, 0 if GameData.is_legal(id) else 1]:
			row.put_64(value)
		_end_row()
	_table()
	for id: StringName in GameData.FACTIONS:
		var f: Dictionary = GameData.FACTIONS[id]
		_text(f.name)
		_text(f.get("text", ""))
		for value: float in [f.color.r, f.color.g, f.color.b]:
			row.put_float(value)
		row.put_64(1 if f.has("pirate") else 0)
		_end_row()
	_table()
	for id: StringName in GameData.STATION_TYPES:
		var s: Dictionary = GameData.STATION_TYPES[id]
		_text(s.name)
		for list: Dictionary in [s.produces, s.consumes, s.get("storage", {}), s.get("build", {})]:
			row.put_64(list.size())
			for ware: StringName in list:
				row.put_64(GameData.WARES.keys().find(ware))
				row.put_double(list[ware])
		for value: int in [int(s.has("trader")), int(s.has("yard")), int(s.has("fee")), s.get("fee", 0)]:
			row.put_64(value)
		_end_row()
	_table()
	for id: StringName in GameData.SHIP_CLASSES:
		var c: Dictionary = GameData.SHIP_CLASSES[id]
		_text(id)
		_text(c.name)
		for value: int in [ROLES.find(c.role), SIZES.find(c.size), c.price]:
			row.put_64(value)
		for value: float in [c.hull, c.shield, c.cargo, c.travel_speed, GameData.SHIP_WORK[id].dps, GameData.SHIP_WORK[id].mine,
				GameData.ship_build_time(id)]:
			row.put_double(value)
		var materials := GameData.ship_materials(id)
		row.put_64(materials.size())
		for ware: StringName in materials:
			row.put_64(GameData.WARES.keys().find(ware))
			row.put_64(materials[ware])
		_end_row()
	_table()
	close()


func _text(text: String) -> void:
	row.put_utf8_string(text)


func _end_row() -> void:
	rows.append(row.data_array)
	row = StreamPeerBuffer.new()


func _table() -> void:
	put_i64(rows.size())
	var all := PackedByteArray()
	for bytes in rows:
		all.append_array(bytes)
		if full:
			put_i64(bytes.size())
			out.store_buffer(bytes)
	if not full:
		var hasher := HashingContext.new()
		hasher.start(HashingContext.HASH_SHA256)
		hasher.update(all)
		out.store_buffer(hasher.finish().slice(0, 8))
	rows = []
