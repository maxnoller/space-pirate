class_name Game
extends RefCounted
## The running game, reachable from every scene without an autoload: menus create or load a
## GalaxySim here and then switch to scenes/main.tscn, which shows it.

const SAVE_DIR := "user://saves"

static var sim: GalaxySim
## What the player chose for this game: {difficulty, scenario}. Kept in the save header.
static var profile: Dictionary = {}
## When the save this game was loaded from was written; 0 for a new game.
static var loaded_from := 0.0


static func new_game(options: Dictionary = {}) -> void:
	sim = GalaxySim.new_game(options)
	sim.difficulty = _sim_difficulty(sim.difficulty)
	loaded_from = 0.0
	profile = {difficulty = options.get("difficulty", &"standard"), scenario = options.get("scenario", &"pilot")}


## The menu's names for the difficulties, in the words of the simulation.
static func _sim_difficulty(id: StringName) -> StringName:
	return {&"relaxed": &"easy", &"standard": &"normal"}.get(id, id)


## Save slots are files user://saves/<slot>.sav. Returns "" or an error text.
static func save_game(slot: String) -> String:
	if sim == null:
		return "No game running"
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var path := slot_path(slot)
	# Write beside the old save first, so a crash never leaves a half-written slot.
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		return "Cannot write the save: " + error_string(FileAccess.get_open_error())
	var ship := sim.player_ship()
	file.store_var({slot = slot, unix_time = Time.get_unix_time_from_system(), play_time = sim.time,
		credits = sim.credits, sector = sim.sectors[ship.sector_id].name if ship != null else "",
		pilot = ship.pilot_name if ship != null else "", profile = profile})
	file.store_var(sim.to_dict())
	file.close()
	var err := DirAccess.rename_absolute(path + ".tmp", path)
	return "" if err == OK else "Cannot write the save: " + error_string(err)


static func load_game(slot: String) -> String:
	var file := FileAccess.open(slot_path(slot), FileAccess.READ)
	if file == null:
		return "Save not found"
	var header: Variant = file.get_var()
	var data: Variant = file.get_var()
	var loaded := GalaxySim.from_dict(data) if data is Dictionary else null
	if loaded == null:
		return "This save is damaged or from another version"
	sim = loaded
	sim.difficulty = _sim_difficulty(sim.difficulty)
	profile = header.get("profile", {}) if header is Dictionary else {}
	loaded_from = header.get("unix_time", 0.0) if header is Dictionary else 0.0
	return ""


## Headers of all saves, newest first: {slot, unix_time, play_time, credits, sector}.
static func list_saves() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for file_name in DirAccess.get_files_at(SAVE_DIR) if DirAccess.dir_exists_absolute(SAVE_DIR) else PackedStringArray():
		if file_name.ends_with(".sav"):
			var file := FileAccess.open(SAVE_DIR.path_join(file_name), FileAccess.READ)
			var header: Variant = file.get_var() if file != null else null
			if header is Dictionary and header.has("unix_time"):
				out.append(header)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.unix_time > b.unix_time)
	return out


static func delete_save(slot: String) -> void:
	DirAccess.remove_absolute(slot_path(slot))


static func slot_path(slot: String) -> String:
	return SAVE_DIR.path_join(slot.validate_filename() + ".sav")
