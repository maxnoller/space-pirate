class_name ProceduralTextures
extends RefCounted
## Small runtime-generated textures (no binary assets needed for the prototype).


## Tileable sci-fi hull panelling. Returns {"albedo": Texture2D, "normal": Texture2D}.
static func hull_panels(size: int = 512, seed: int = 1) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var albedo := Image.create_empty(size, size, false, Image.FORMAT_RGB8)
	var height := Image.create_empty(size, size, false, Image.FORMAT_RGB8)
	albedo.fill(Color(0.5, 0.5, 0.5))
	height.fill(Color(0.6, 0.6, 0.6))
	_split_panels(Rect2i(0, 0, size, size), 0, rng, albedo, height)
	albedo.generate_mipmaps()
	height.bump_map_to_normal_map(6.0)
	height.generate_mipmaps()
	return {
		"albedo": ImageTexture.create_from_image(albedo),
		"normal": ImageTexture.create_from_image(height),
	}


static func _split_panels(rect: Rect2i, depth: int, rng: RandomNumberGenerator, albedo: Image, height: Image) -> void:
	var can_split_x := rect.size.x >= 48
	var can_split_y := rect.size.y >= 48
	var stop := depth >= 6 or (not can_split_x and not can_split_y) or (depth >= 3 and rng.randf() < 0.22)
	if stop:
		_fill_panel(rect, rng, albedo, height)
		return
	var split_x := can_split_x and (not can_split_y or rect.size.x >= rect.size.y or rng.randf() < 0.3)
	if split_x:
		var cut := snappedi(int(rect.size.x * rng.randf_range(0.3, 0.7)), 8)
		cut = clampi(cut, 16, rect.size.x - 16)
		_split_panels(Rect2i(rect.position, Vector2i(cut, rect.size.y)), depth + 1, rng, albedo, height)
		_split_panels(Rect2i(rect.position + Vector2i(cut, 0), Vector2i(rect.size.x - cut, rect.size.y)), depth + 1, rng, albedo, height)
	else:
		var cut := snappedi(int(rect.size.y * rng.randf_range(0.3, 0.7)), 8)
		cut = clampi(cut, 16, rect.size.y - 16)
		_split_panels(Rect2i(rect.position, Vector2i(rect.size.x, cut)), depth + 1, rng, albedo, height)
		_split_panels(Rect2i(rect.position + Vector2i(0, cut), Vector2i(rect.size.x, rect.size.y - cut)), depth + 1, rng, albedo, height)


static func _fill_panel(rect: Rect2i, rng: RandomNumberGenerator, albedo: Image, height: Image) -> void:
	var v := rng.randf_range(0.44, 0.62)
	var tint := Color(v, v, v * 1.02)
	albedo.fill_rect(rect, tint)
	var h := rng.randf_range(0.5, 0.7)
	height.fill_rect(rect, Color(h, h, h))
	# Seams on the top/left edge (tiles seamlessly because the root rect starts at 0,0).
	var seam := Color(0.16, 0.16, 0.17)
	albedo.fill_rect(Rect2i(rect.position, Vector2i(rect.size.x, 2)), seam)
	albedo.fill_rect(Rect2i(rect.position, Vector2i(2, rect.size.y)), seam)
	height.fill_rect(Rect2i(rect.position, Vector2i(rect.size.x, 2)), Color(0, 0, 0))
	height.fill_rect(Rect2i(rect.position, Vector2i(2, rect.size.y)), Color(0, 0, 0))
	var roll := rng.randf()
	if roll < 0.18 and rect.size.x > 40 and rect.size.y > 40:
		# Vent grille
		var inner := rect.grow(-10)
		var dark := Color(v * 0.45, v * 0.45, v * 0.47)
		var y := inner.position.y
		while y < inner.end.y - 3:
			albedo.fill_rect(Rect2i(inner.position.x, y, inner.size.x, 3), dark)
			height.fill_rect(Rect2i(inner.position.x, y, inner.size.x, 3), Color(0.2, 0.2, 0.2))
			y += 7
	elif roll < 0.32 and rect.size.x > 32 and rect.size.y > 32:
		# Raised plate
		var inner := rect.grow(-6)
		albedo.fill_rect(inner, tint.lightened(0.08))
		height.fill_rect(inner, Color(0.9, 0.9, 0.9))
	elif roll < 0.4:
		# Warning stripe / accent
		var stripe := Rect2i(rect.position + Vector2i(4, 4), Vector2i(maxi(rect.size.x - 8, 4), 5))
		albedo.fill_rect(stripe, Color(0.75, 0.55, 0.15))
	# Rivets in the corners
	var rivet := Color(v * 0.7, v * 0.7, v * 0.72)
	for corner in [Vector2i(5, 5), Vector2i(rect.size.x - 8, 5), Vector2i(5, rect.size.y - 8), Vector2i(rect.size.x - 8, rect.size.y - 8)]:
		var c: Vector2i = corner
		if c.x > 2 and c.y > 2:
			albedo.fill_rect(Rect2i(rect.position + c, Vector2i(3, 3)), rivet)
			height.fill_rect(Rect2i(rect.position + c, Vector2i(3, 3)), Color(1, 1, 1))


## Grayscale seamless noise texture (generated on a worker thread by NoiseTexture2D).
## `contrast` < 1 squeezes the value range around mid-grey (via a color ramp).
static func noise_texture(seed: int, frequency: float, as_normal_map: bool = false, size: int = 512,
		contrast: float = 1.0) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = frequency
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 5
	var tex := NoiseTexture2D.new()
	tex.width = size
	tex.height = size
	tex.seamless = true
	tex.noise = noise
	tex.generate_mipmaps = true
	if contrast < 1.0 and not as_normal_map:
		var ramp := Gradient.new()
		var lo := 0.5 - 0.5 * contrast
		var hi := 0.5 + 0.5 * contrast
		ramp.set_color(0, Color(lo, lo, lo))
		ramp.set_color(1, Color(hi, hi, hi))
		tex.color_ramp = ramp
	if as_normal_map:
		tex.as_normal_map = true
		tex.bump_strength = 8.0
	return tex
