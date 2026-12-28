class_name SaveFiles
extends RefCounted
## What the menus need around Game's save slots: readable names, times, pictures, rotating autosaves.

const QUICK := "quicksave"
const AUTO := "autosave_"
const AUTO_COUNT := 3
const PICTURE_SIZE := Vector2i(560, 315)


static func label(slot: String) -> String:
	if slot == QUICK:
		return "Quick save"
	if slot.begins_with(AUTO):
		return "Autosave " + slot.trim_prefix(AUTO)
	return slot


## Slots the game writes by itself; the player cannot pick them for a manual save.
static func is_automatic(slot: String) -> bool:
	return slot == QUICK or slot.begins_with(AUTO)


static func exists(slot: String) -> bool:
	return FileAccess.file_exists(Game.slot_path(slot))


## The autosave to write next: a free one, else the oldest.
static func next_auto_slot() -> String:
	var oldest := AUTO + "1"
	var oldest_time := INF
	var times := {}
	for header in Game.list_saves():
		times[header.slot] = header.unix_time
	for i in range(1, AUTO_COUNT + 1):
		var slot := AUTO + str(i)
		var time: float = times.get(slot, -1.0)
		if time < oldest_time:
			oldest_time = time
			oldest = slot
	return oldest


static func picture_path(slot: String) -> String:
	return Game.slot_path(slot).get_basename() + ".jpg"


## Saves the running game; picture may be null.
static func save(slot: String, picture: Image = null) -> String:
	var error := Game.save_game(slot)
	if error.is_empty():
		if picture != null:
			picture.save_jpg(picture_path(slot), 0.85)
		else:
			DirAccess.remove_absolute(picture_path(slot))
	return error


static func delete(slot: String) -> void:
	Game.delete_save(slot)
	DirAccess.remove_absolute(picture_path(slot))


static func load_picture(slot: String) -> Texture2D:
	if not FileAccess.file_exists(picture_path(slot)):
		return null
	var image := Image.load_from_file(picture_path(slot))
	return ImageTexture.create_from_image(image) if image != null else null


## What the player sees right now, cropped to the shape of the save picture.
static func grab_picture(viewport: Viewport) -> Image:
	if DisplayServer.get_name() == "headless":
		return null
	var image := viewport.get_texture().get_image()
	if image == null or image.is_empty():
		return null
	var size := image.get_size()
	var shape := float(PICTURE_SIZE.x) / PICTURE_SIZE.y
	var crop := Vector2i(mini(size.x, int(size.y * shape)), mini(size.y, int(size.x / shape)))
	image = image.get_region(Rect2i((size - crop) / 2, crop))
	image.resize(PICTURE_SIZE.x, PICTURE_SIZE.y, Image.INTERPOLATE_BILINEAR)
	return image


static func date(unix_time: float) -> String:
	var local := int(unix_time) + int(Time.get_time_zone_from_system().bias) * 60
	var d := Time.get_datetime_dict_from_unix_time(local)
	return "%04d-%02d-%02d  %02d:%02d" % [d.year, d.month, d.day, d.hour, d.minute]


static func duration(seconds: float) -> String:
	var minutes := int(seconds / 60.0)
	if minutes < 1:
		return "less than a minute"
	return "%d min" % minutes if minutes < 60 else "%d h %02d min" % [minutes / 60, minutes % 60]


static func ago(seconds: float) -> String:
	return "just now" if seconds < 60.0 else duration(seconds) + " ago"
