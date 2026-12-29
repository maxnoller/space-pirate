class_name AsteroidVolume
extends RefCounted
## A rock as a signed distance field on a grid: negative inside, positive outside, in cells.
##
## Digging is "keep the larger distance", splitting is "cut by a warped plane"; holes, tunnels and
## several pieces need no special cases, and the surface is always closed. The surface is meshed in
## chunks with naive surface nets: a vertex depends only on the eight grid values around it, so
## neighbouring chunks meet exactly and only touched chunks have to be rebuilt.
##
## `skin` is the untouched outline. How far a vertex lies below it tells the shader where rock was
## broken off, so nothing extra has to be stored per hit.
##
## Instances are treated as immutable snapshots once published: worker jobs dig in a copy.
## Everything here is free of nodes and safe on worker threads.

## Cells per mesh chunk edge.
const CHUNK := 24
## Cells per collision block edge: triangle blocks for anchored rocks, convex blocks for moving ones.
const MESH_BLOCK := 12
const HULL_BLOCK := 8
const INSIDE := -1000.0

var dims := Vector3i.ZERO          ## grid points per axis
var origin := Vector3.ZERO         ## position of grid point 0 in rock space
var cell := 1.0                    ## grid spacing in rock space
var field := PackedFloat32Array()
var skin := PackedFloat32Array()
var shade := PackedByteArray()
var solid_cells := 0.0             ## volume in cells
var centroid := Vector3.ZERO
## True once anything was removed (skin and field differ).
var carved := false


# --- Building ------------------------------------------------------------------------------------

## Samples an AsteroidShape with about `resolution` cells along its longest side.
static func from_shape(shape_seed: int, resolution: int) -> AsteroidVolume:
	var shape := AsteroidShape.new(shape_seed)
	var lo := Vector3.ZERO
	var hi := Vector3.ZERO
	for i in 700:
		var y := 1.0 - 2.0 * (i + 0.5) / 700.0
		var a := i * 2.39996323
		var r := sqrt(1.0 - y * y)
		var n := Vector3(cos(a) * r, y, sin(a) * r)
		var p := n * (1.0 + shape.displacement(n)) * shape.squash
		lo = lo.min(p)
		hi = hi.max(p)
	lo -= Vector3.ONE * 0.03
	hi += Vector3.ONE * 0.03
	var vol := AsteroidVolume.new()
	var extent := hi - lo
	vol.cell = maxf(extent.x, maxf(extent.y, extent.z)) / float(resolution - 4)
	vol.dims = Vector3i((extent / vol.cell).ceil()) + Vector3i.ONE * 5
	vol.origin = (lo + hi) * 0.5 - Vector3(vol.dims - Vector3i.ONE) * 0.5 * vol.cell
	vol._fill_from_shape(shape)
	vol._limit_slope()
	vol.skin = vol.field
	vol.measure()
	return vol


## Rough, partly weathered lumps for loose fragments: a few flat breaks around a small core.
static func from_shards(shape_seed: int, resolution: int) -> AsteroidVolume:
	var rng := RandomNumberGenerator.new()
	rng.seed = shape_seed
	var noise := FastNoiseLite.new()
	noise.seed = shape_seed
	noise.frequency = 1.1
	noise.fractal_octaves = 3
	var normals := PackedVector3Array()
	var offsets := PackedFloat32Array()
	for i in 9:
		var y := 1.0 - 2.0 * (i + 0.5) / 9.0
		var a := i * 2.39996323 + rng.randf_range(-0.5, 0.5)
		var r := sqrt(1.0 - y * y)
		normals.append((Vector3(cos(a) * r, y, sin(a) * r) + Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 0.18).normalized())
		offsets.append(rng.randf_range(0.6, 1.05))
	var vol := AsteroidVolume.new()
	vol.cell = 3.2 / float(resolution - 4)
	vol.dims = Vector3i.ONE * (resolution + 1)
	vol.origin = -Vector3(vol.dims - Vector3i.ONE) * 0.5 * vol.cell
	var count := vol.dims.x * vol.dims.y * vol.dims.z
	vol.field.resize(count)
	vol.skin.resize(count)
	vol.shade.resize(count)
	vol.shade.fill(190)
	var i := 0
	for z in vol.dims.z:
		for y in vol.dims.y:
			for x in vol.dims.x:
				var p := vol.origin + Vector3(x, y, z) * vol.cell
				var d := -10.0
				for k in 9:
					d = maxf(d, normals[k].dot(p) - offsets[k])
				d += noise.get_noise_3dv(p) * 0.2
				vol.field[i] = d / vol.cell
				# One side is old skin, the rest fresh breaks.
				vol.skin[i] = (d if p.x + p.y * 0.4 > 0.25 else d - 0.4) / vol.cell
				i += 1
	vol.carved = true
	vol.measure()
	return vol


func _fill_from_shape(shape: AsteroidShape) -> void:
	var nx := dims.x
	var ny := dims.y
	var nz := dims.z
	field.resize(nx * ny * nz)
	shade.resize(nx * ny * nz)
	var inv_squash := Vector3.ONE / shape.squash
	var inv_cell := 1.0 / cell
	# Every second point first; only the cells near the surface get the full treatment.
	var cx := (nx + 1) / 2 + 1
	var cy := (ny + 1) / 2 + 1
	var cz := (nz + 1) / 2 + 1
	var coarse := PackedFloat32Array()
	coarse.resize(cx * cy * cz)
	var i := 0
	for z in cz:
		for y in cy:
			for x in cx:
				coarse[i] = _shape_distance(shape, inv_squash, origin + Vector3(x, y, z) * (2.0 * cell)) * inv_cell
				i += 1
	i = 0
	for z in nz:
		for y in ny:
			var row := (z >> 1) * cx * cy + (y >> 1) * cx
			for x in nx:
				var d := coarse[row + (x >> 1)]
				if d > -6.0 and d < 6.0:
					var p := origin + Vector3(x, y, z) * cell
					var q := p * inv_squash
					var r := q.length()
					if r > 0.0001:
						var disp := shape.displacement(q / r)
						d = p.length() * (1.0 - (1.0 + disp) / r) * inv_cell
						shade[i] = int(AsteroidShape.shade_of(disp) * 230.0)
				else:
					shade[i] = 184
				field[i] = d
				i += 1


## Radial distance overestimates how far away steep crater walls are. Limits every value to its
## neighbours plus 1.2, so meshing can safely skip ahead through empty and solid space.
func _limit_slope() -> void:
	var sy := dims.x
	var sz := dims.x * dims.y
	var last := field.size() - 1
	for direction: int in [1, -1]:
		var i := 0 if direction > 0 else last
		for _n in field.size():
			var d := field[i]
			var a := absf(d)
			if a >= 9.0:
				field[i] = 9.0 if d > 0.0 else -9.0
			elif a > 1.2:
				var m := a
				var j := i - direction
				if j >= 0 and j <= last:
					m = minf(m, absf(field[j]) + 1.2)
				j = i - sy * direction
				if j >= 0 and j <= last:
					m = minf(m, absf(field[j]) + 1.2)
				j = i - sz * direction
				if j >= 0 and j <= last:
					m = minf(m, absf(field[j]) + 1.2)
				if m < a:
					field[i] = m if d > 0.0 else -m
			i += direction


static func _shape_distance(shape: AsteroidShape, inv_squash: Vector3, p: Vector3) -> float:
	var q := p * inv_squash
	var r := q.length()
	if r < 0.05:
		return -0.5
	return p.length() * (1.0 - (1.0 + shape.displacement(q / r)) / r)


## Volume and centre of mass.
func measure() -> void:
	var total := 0.0
	var sum := Vector3.ZERO
	var i := 0
	for z in dims.z:
		for y in dims.y:
			var row := 0.0
			var row_x := 0.0
			for x in dims.x:
				var d := field[i]
				i += 1
				if d < 0.5:
					var w := 1.0 if d < -0.5 else 0.5 - d
					row += w
					row_x += w * x
			total += row
			sum += Vector3(row_x, row * y, row * z)
	solid_cells = total
	centroid = origin + (sum / maxf(total, 0.001)) * cell


## Solid volume in rock space units cubed.
func get_volume() -> float:
	return solid_cells * cell * cell * cell


func duplicate_volume() -> AsteroidVolume:
	var v := AsteroidVolume.new()
	v.dims = dims
	v.origin = origin
	v.cell = cell
	v.field = field.duplicate()  # packed arrays are shared by reference
	v.skin = skin
	v.shade = shade
	v.solid_cells = solid_cells
	v.centroid = centroid
	v.carved = carved
	return v


# --- Queries -------------------------------------------------------------------------------------

## Signed distance in cells at a position in rock space (trilinear).
func sample(p: Vector3) -> float:
	var g := (p - origin) / cell
	var x := int(floorf(g.x))
	var y := int(floorf(g.y))
	var z := int(floorf(g.z))
	if x < 0 or y < 0 or z < 0 or x >= dims.x - 1 or y >= dims.y - 1 or z >= dims.z - 1:
		return 3.0
	var i := x + (y + z * dims.y) * dims.x
	var sy := dims.x
	var sz := dims.x * dims.y
	var u := g.x - x
	var v := g.y - y
	return lerpf(
		lerpf(lerpf(field[i], field[i + 1], u), lerpf(field[i + sy], field[i + sy + 1], u), v),
		lerpf(lerpf(field[i + sz], field[i + sz + 1], u), lerpf(field[i + sz + sy], field[i + sz + sy + 1], u), v),
		g.z - z)


## Distance to the original skin in cells at the nearest grid point (negative below it).
func sample_skin(p: Vector3) -> float:
	var g := Vector3i(((p - origin) / cell).round()).clamp(Vector3i.ZERO, dims - Vector3i.ONE)
	return skin[g.x + (g.y + g.z * dims.y) * dims.x]


func gradient(p: Vector3) -> Vector3:
	var e := cell * 0.75
	var g := Vector3(
		sample(p + Vector3(e, 0, 0)) - sample(p - Vector3(e, 0, 0)),
		sample(p + Vector3(0, e, 0)) - sample(p - Vector3(0, e, 0)),
		sample(p + Vector3(0, 0, e)) - sample(p - Vector3(0, 0, e)))
	return g.normalized() if g.length_squared() > 1e-8 else Vector3.UP


## Walks from `from` along `dir` (rock space) to the visible surface. Returns the distance or -1.
func raycast(from: Vector3, dir: Vector3, max_distance: float) -> float:
	# Skip the empty space in front of the grid.
	var t := 0.0
	var box := AABB(origin, Vector3(dims - Vector3i.ONE) * cell)
	if not box.has_point(from):
		var entry: Variant = box.intersects_ray(from, dir)
		if entry == null:
			return -1.0
		t = from.distance_to(entry)
	var prev := t
	for i in 200:
		var d := sample(from + dir * t)
		if d <= 0.0:
			return lerpf(prev, t, 0.6)
		prev = t
		t += maxf(d * 0.6, 0.35) * cell
		if t > max_distance:
			break
	return -1.0


# --- Digging -------------------------------------------------------------------------------------

## Removes a lumpy ball. Returns the removed volume in cells; grows `dirty` (grid points).
func carve(center: Vector3, radius: float, noise: FastNoiseLite, roughness: float, dirty: Array[Vector3i]) -> float:
	var c := (center - origin) / cell
	var r := radius / cell
	var reach := r * (1.0 + roughness * 1.5) + 1.0
	var lo := Vector3i((c - Vector3.ONE * reach).ceil()).clamp(Vector3i.ONE, dims - Vector3i.ONE * 2)
	var hi := Vector3i((c + Vector3.ONE * reach).floor()).clamp(Vector3i.ONE, dims - Vector3i.ONE * 2)
	var removed := 0.0
	# Lumps about the size of the crater, but never finer than the grid can show.
	var freq := 1.0 / maxf(r * 1.1, 4.5)
	var amp := r * roughness * 1.5
	var changed := false
	for z in range(lo.z, hi.z + 1):
		for y in range(lo.y, hi.y + 1):
			var i := lo.x + (y + z * dims.y) * dims.x
			for x in range(lo.x, hi.x + 1):
				var old := field[i]
				var bare := r - Vector3(x, y, z).distance_to(c)
				if bare + amp > old:
					var now := bare + noise.get_noise_3d(x * freq, y * freq, z * freq) * amp
					if now > old:
						field[i] = now
						changed = true
						if old < 0.5:
							removed += clampf(0.5 - old, 0.0, 1.0) - clampf(0.5 - now, 0.0, 1.0)
				i += 1
	if changed:
		carved = true
		solid_cells -= removed
		if dirty.is_empty():
			dirty.append(lo)
			dirty.append(hi)
		else:
			dirty[0] = dirty[0].min(lo)
			dirty[1] = dirty[1].max(hi)
	return removed


## Deletes crumbs left floating inside the box (solid groups that do not touch its border).
func drop_floaters(lo: Vector3i, hi: Vector3i) -> float:
	lo = lo.clamp(Vector3i.ONE, dims - Vector3i.ONE * 2)
	hi = hi.clamp(Vector3i.ONE, dims - Vector3i.ONE * 2)
	var size := hi - lo + Vector3i.ONE
	var seen := PackedByteArray()
	seen.resize(size.x * size.y * size.z)
	var removed := 0.0
	var sy := dims.x
	var sz := dims.x * dims.y
	var i0 := lo.x + (lo.y + lo.z * dims.y) * dims.x
	var stack := PackedInt32Array()
	var group := PackedInt32Array()
	# Flood from the border first: whatever is left and solid is a crumb.
	for whole_pass in 2:
		for z in size.z:
			for y in size.y:
				for x in size.x:
					if whole_pass == 0 and x > 0 and y > 0 and z > 0 and x < size.x - 1 and y < size.y - 1 and z < size.z - 1:
						continue
					var s := x + (y + z * size.y) * size.x
					if seen[s] or field[i0 + x + y * sy + z * sz] >= 0.0:
						continue
					seen[s] = 1
					stack.append(s)
					group.clear()
					while not stack.is_empty():
						var at := stack[stack.size() - 1]
						stack.resize(stack.size() - 1)
						if whole_pass == 1:
							group.append(at)
						var ax := at % size.x
						var ay := (at / size.x) % size.y
						var az := at / (size.x * size.y)
						for k in 6:
							var bx := ax + (1 if k == 0 else -1 if k == 1 else 0)
							var by := ay + (1 if k == 2 else -1 if k == 3 else 0)
							var bz := az + (1 if k == 4 else -1 if k == 5 else 0)
							if bx < 0 or by < 0 or bz < 0 or bx >= size.x or by >= size.y or bz >= size.z:
								continue
							var b := bx + (by + bz * size.y) * size.x
							if seen[b] == 0 and field[i0 + bx + by * sy + bz * sz] < 0.0:
								seen[b] = 1
								stack.append(b)
					for at in group:
						var j := i0 + at % size.x + ((at / size.x) % size.y) * sy + (at / (size.x * size.y)) * sz
						removed += clampf(0.5 - field[j], 0.0, 1.0)
						field[j] = 0.6
	solid_cells -= removed
	return removed


# --- Splitting -----------------------------------------------------------------------------------

## The same waves run in asteroid.gdshader, so the cracks that open under fire are exactly the lines
## along which the rock comes apart.
static func warp(p: Vector3, amount: float, phase: float) -> Vector3:
	return p + Vector3(
		sin(p.y * 3.1 + phase) + 0.5 * sin(p.z * 7.3 + phase * 1.7),
		sin(p.z * 3.7 + phase * 2.3) + 0.5 * sin(p.x * 6.7 + phase),
		sin(p.x * 3.3 + phase * 0.7) + 0.5 * sin(p.y * 7.9 + phase * 3.1)) * amount


## The part of this rock closest to sites[index]. `refine` 2 doubles the grid so small pieces keep
## enough detail to be dug into again. Returns null if nothing solid is left there.
func extract_piece(sites: PackedVector3Array, index: int, warp_amount: float, phase: float, refine: int) -> AsteroidVolume:
	var normals := PackedVector3Array()
	var offsets := PackedFloat32Array()
	var signs := PackedFloat32Array()
	for k in sites.size():
		if k == index:
			continue
		var n := (sites[k] - sites[index]).normalized()
		normals.append(n)
		offsets.append(n.dot((sites[k] + sites[index]) * 0.5))
		signs.append(1.0 if k > index else -1.0)
	var planes := normals.size()
	# Bounds of the piece, sampled coarsely.
	var lo := dims
	var hi := -Vector3i.ONE
	for z in range(0, dims.z, 2):
		for y in range(0, dims.y, 2):
			var i := (y + z * dims.y) * dims.x
			for x in range(0, dims.x, 2):
				if field[i + x] < 1.5:
					var p := warp(origin + Vector3(x, y, z) * cell, warp_amount, phase)
					var inside := true
					for k in planes:
						if normals[k].dot(p) - offsets[k] > 2.0 * cell:
							inside = false
							break
					if inside:
						lo = lo.min(Vector3i(x, y, z))
						hi = hi.max(Vector3i(x, y, z))
	if hi.x < lo.x:
		return null
	lo = (lo - Vector3i.ONE * 3)
	hi = (hi + Vector3i.ONE * 3)
	var piece := AsteroidVolume.new()
	piece.cell = cell / refine
	piece.dims = (hi - lo) * refine + Vector3i.ONE
	piece.origin = origin + Vector3(lo) * cell
	piece.carved = true
	var count := piece.dims.x * piece.dims.y * piece.dims.z
	piece.field.resize(count)
	piece.skin.resize(count)
	piece.shade.resize(count)
	var rough := FastNoiseLite.new()
	rough.seed = int(phase * 1000.0)
	rough.frequency = 0.16
	rough.fractal_octaves = 3
	var sy := dims.x
	var sz := dims.x * dims.y
	var step := 1.0 / refine
	var inv := 1.0 / piece.cell
	var o := 0
	for z in piece.dims.z:
		var gz := lo.z + z * step
		var iz := int(floorf(gz))
		for y in piece.dims.y:
			var gy := lo.y + y * step
			var iy := int(floorf(gy))
			for x in piece.dims.x:
				var gx := lo.x + x * step
				var ix := int(floorf(gx))
				if ix < 0 or iy < 0 or iz < 0 or ix >= dims.x - 1 or iy >= dims.y - 1 or iz >= dims.z - 1:
					piece.field[o] = 4.0
					piece.skin[o] = 4.0
					o += 1
					continue
				var i := ix + iy * sy + iz * sz
				var d := field[i]
				var s := skin[i]
				piece.shade[o] = shade[i]
				if d > 4.0:
					piece.field[o] = d * refine
					piece.skin[o] = s * refine
					o += 1
					continue
				if refine > 1 and d > -4.0:
					var u := gx - ix
					var v := gy - iy
					var w := gz - iz
					d = lerpf(
						lerpf(lerpf(d, field[i + 1], u), lerpf(field[i + sy], field[i + sy + 1], u), v),
						lerpf(lerpf(field[i + sz], field[i + sz + 1], u), lerpf(field[i + sz + sy], field[i + sz + sy + 1], u), v), w)
					s = lerpf(
						lerpf(lerpf(s, skin[i + 1], u), lerpf(skin[i + sy], skin[i + sy + 1], u), v),
						lerpf(lerpf(skin[i + sz], skin[i + sz + 1], u), lerpf(skin[i + sz + sy], skin[i + sz + sy + 1], u), v), w)
				var q := warp(origin + Vector3(gx, gy, gz) * cell, warp_amount, phase)
				var cut := INSIDE
				var side := 1.0
				for k in planes:
					var g := normals[k].dot(q) - offsets[k]
					if g > cut:
						cut = g
						side = signs[k]
				cut = cut * inv
				if cut > -4.0 and cut < 4.0:
					# Mirrored for the neighbour, so both faces still fit together.
					cut += rough.get_noise_3d(gx, gy, gz) * 1.6 * refine * side + 0.12 * refine
				piece.field[o] = maxf(d * refine, cut)
				piece.skin[o] = s * refine
				o += 1
	piece.keep_largest()
	piece.measure()
	return piece if piece.solid_cells > 30.0 else null


## Drops every solid group except the biggest.
func keep_largest() -> void:
	var label := PackedInt32Array()
	label.resize(field.size())
	var sy := dims.x
	var sz := dims.x * dims.y
	var best := 0
	var best_size := 0
	var groups := 0
	var stack := PackedInt32Array()
	for i in field.size():
		if field[i] >= 0.0 or label[i] != 0:
			continue
		groups += 1
		label[i] = groups
		stack.append(i)
		var size := 0
		while not stack.is_empty():
			var at := stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			size += 1
			# The border is always outside, so neighbours stay in range.
			if field[at + 1] < 0.0 and label[at + 1] == 0:
				label[at + 1] = groups
				stack.append(at + 1)
			if field[at - 1] < 0.0 and label[at - 1] == 0:
				label[at - 1] = groups
				stack.append(at - 1)
			if field[at + sy] < 0.0 and label[at + sy] == 0:
				label[at + sy] = groups
				stack.append(at + sy)
			if field[at - sy] < 0.0 and label[at - sy] == 0:
				label[at - sy] = groups
				stack.append(at - sy)
			if field[at + sz] < 0.0 and label[at + sz] == 0:
				label[at + sz] = groups
				stack.append(at + sz)
			if field[at - sz] < 0.0 and label[at - sz] == 0:
				label[at - sz] = groups
				stack.append(at - sz)
		if size > best_size:
			best_size = size
			best = groups
	if groups > 1:
		for i in field.size():
			if label[i] != 0 and label[i] != best:
				field[i] = 0.6


# --- Meshing -------------------------------------------------------------------------------------

func get_chunk_count() -> Vector3i:
	return (dims - Vector3i.ONE + Vector3i.ONE * (CHUNK - 1)) / CHUNK


func get_block_count(block: int) -> Vector3i:
	return get_chunk_count() * (CHUNK / block)


## Chunks whose mesh depends on grid points lo..hi.
func chunks_touching(lo: Vector3i, hi: Vector3i) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	var count := get_chunk_count()
	var a := ((lo - Vector3i.ONE).max(Vector3i.ZERO)) / CHUNK
	var b := ((hi + Vector3i.ONE) / CHUNK).min(count - Vector3i.ONE)
	for z in range(a.z, b.z + 1):
		for y in range(a.y, b.y + 1):
			for x in range(a.x, b.x + 1):
				out.append(Vector3i(x, y, z))
	return out


## Meshes one chunk. `block` is the collision block size to build shapes for (0 = none, else
## MESH_BLOCK: triangle soups, HULL_BLOCK: convex point sets).
## Returns {} if the chunk is empty, else {arrays, blocks: {block index: PackedVector3Array}}.
func mesh_chunk(chunk: Vector3i, block: int) -> Dictionary:
	var x0 := chunk.x * CHUNK
	var y0 := chunk.y * CHUNK
	var z0 := chunk.z * CHUNK
	var x1 := mini(x0 + CHUNK, dims.x - 1)
	var y1 := mini(y0 + CHUNK, dims.y - 1)
	var z1 := mini(z0 + CHUNK, dims.z - 1)
	var sy := dims.x
	var sz := dims.x * dims.y
	const W := CHUNK + 1
	const WW := W * W
	# Pass 1: every grid edge the surface crosses gives one quad between the four cells around it.
	var quads := PackedInt32Array()
	for z in range(maxi(z0, 1), z1):
		for y in range(maxi(y0, 1), y1):
			var row := (y + z * dims.y) * sy
			var local := (y - y0 + 1) * W + (z - z0 + 1) * WW - x0 + 1
			var x := maxi(x0, 1)
			while x < x1:
				var i := row + x
				var a := field[i]
				if a > 5.0 or a < -5.0:
					# Far from the surface: distance fields let us jump ahead.
					x += maxi(int(absf(a) * 0.25), 1)
					continue
				var j := local + x
				if a < 0.0:
					if field[i + 1] >= 0.0:
						quads.append_array([j, j - WW, j - WW - W, j - W])
					if field[i + sy] >= 0.0:
						quads.append_array([j, j - 1, j - 1 - WW, j - WW])
					if field[i + sz] >= 0.0:
						quads.append_array([j, j - W, j - W - 1, j - 1])
				else:
					if field[i + 1] < 0.0:
						quads.append_array([j, j - W, j - WW - W, j - WW])
					if field[i + sy] < 0.0:
						quads.append_array([j, j - WW, j - 1 - WW, j - 1])
					if field[i + sz] < 0.0:
						quads.append_array([j, j - 1, j - W - 1, j - W])
				x += 1
	if quads.is_empty():
		return {}
	# Pass 2: one vertex per used cell, moved onto the surface along the gradient.
	var index_of := PackedInt32Array()
	index_of.resize(W * WW)
	index_of.fill(-1)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var remap := PackedInt32Array()
	remap.resize(quads.size())
	for q in quads.size():
		var j := quads[q]
		var v := index_of[j]
		if v < 0:
			v = verts.size()
			index_of[j] = v
			var cx := x0 - 1 + j % W
			var cy := y0 - 1 + (j / W) % W
			var cz := z0 - 1 + j / WW
			var i := cx + cy * sy + cz * sz
			var a := field[i]
			var b := field[i + 1]
			var c := field[i + sy]
			var d := field[i + sy + 1]
			var e := field[i + sz]
			var f := field[i + sz + 1]
			var g := field[i + sz + sy]
			var h := field[i + sz + sy + 1]
			var grad := Vector3(b + d + f + h - a - c - e - g, c + d + g + h - a - b - e - f, e + f + g + h - a - b - c - d) * 0.25
			var p := Vector3(0.5, 0.5, 0.5)
			var len_sq := grad.length_squared()
			if len_sq > 0.0001:
				p -= grad * ((a + b + c + d + e + f + g + h) * 0.125 / len_sq)
				p = p.clampf(0.0, 1.0)
			verts.append(origin + (Vector3(cx, cy, cz) + p) * cell)
			normals.append(grad.normalized())
			var depth := 0.0
			if carved:
				depth = -lerpf(
					lerpf(lerpf(skin[i], skin[i + 1], p.x), lerpf(skin[i + sy], skin[i + sy + 1], p.x), p.y),
					lerpf(lerpf(skin[i + sz], skin[i + sz + 1], p.x), lerpf(skin[i + sz + sy], skin[i + sz + sy + 1], p.x), p.y), p.z)
			colors.append(Color(shade[i] / 230.0 * 0.8, clampf(depth * 0.25, 0.0, 1.0), 0.0, 1.0))
		remap[q] = v
	var indices := PackedInt32Array()
	indices.resize(quads.size() / 4 * 6)
	var blocks := {}
	var blocks_per_chunk := CHUNK / block if block > 0 else 0
	var k := 0
	for q in range(0, remap.size(), 4):
		var a := remap[q]
		var b := remap[q + 1]
		var c := remap[q + 2]
		var d := remap[q + 3]
		# Cut along the shorter diagonal, so the grid does not show as a direction in the surface.
		if verts[a].distance_squared_to(verts[c]) <= verts[b].distance_squared_to(verts[d]):
			indices[k] = a
			indices[k + 1] = b
			indices[k + 2] = c
			indices[k + 3] = a
			indices[k + 4] = c
			indices[k + 5] = d
		else:
			indices[k] = a
			indices[k + 1] = b
			indices[k + 2] = d
			indices[k + 3] = b
			indices[k + 4] = c
			indices[k + 5] = d
		if block > 0:
			var j := quads[q]
			var bx := clampi((j % W - 1) / block, 0, blocks_per_chunk - 1)
			var by := clampi(((j / W) % W - 1) / block, 0, blocks_per_chunk - 1)
			var bz := clampi((j / WW - 1) / block, 0, blocks_per_chunk - 1)
			var key := bx + (by + bz * blocks_per_chunk) * blocks_per_chunk
			if not blocks.has(key):
				blocks[key] = PackedInt32Array()
			if block == MESH_BLOCK:
				blocks[key].append_array(indices.slice(k, k + 6))
			else:
				blocks[key].append_array([a, b, c, d])
		k += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var shapes := {}
	var count := get_block_count(block) if block > 0 else Vector3i.ZERO
	for key: int in blocks:
		var at := chunk * blocks_per_chunk + Vector3i(key % blocks_per_chunk,
			(key / blocks_per_chunk) % blocks_per_chunk, key / (blocks_per_chunk * blocks_per_chunk))
		var used: PackedInt32Array = blocks[key]
		var points := PackedVector3Array()
		if block == MESH_BLOCK:
			points.resize(used.size())
			for n in used.size():
				points[n] = verts[used[n]]
		else:
			points = _hull_points(used, verts, normals)
		shapes[at.x + (at.y + at.z * count.y) * count.x] = points
	return {arrays = arrays, blocks = shapes}


static var _hull_dirs := _make_directions(22)


## The outermost points of a surface patch plus a layer beneath it, so flat patches have thickness.
func _hull_points(used: PackedInt32Array, verts: PackedVector3Array, normals: PackedVector3Array) -> PackedVector3Array:
	var candidates := PackedVector3Array()
	var last := -1
	var seen := {}
	for v in used:
		if v != last and not seen.has(v):
			seen[v] = true
			candidates.append(verts[v])
			candidates.append(verts[v] - normals[v] * cell * 1.5)
		last = v
	return extreme_points(candidates, _hull_dirs)


static func extreme_points(candidates: PackedVector3Array, dirs: PackedVector3Array) -> PackedVector3Array:
	var picked := {}
	for dir in dirs:
		var best := -INF
		var at := 0
		for i in candidates.size():
			var d := candidates[i].dot(dir)
			if d > best:
				best = d
				at = i
		picked[at] = true
	var out := PackedVector3Array()
	for i: int in picked:
		out.append(candidates[i])
	return out


static func _make_directions(count: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in count:
		var y := 1.0 - 2.0 * (i + 0.5) / count
		var a := i * 2.39996323
		var r := sqrt(1.0 - y * y)
		out.append(Vector3(cos(a) * r, y, sin(a) * r))
	return out


## One convex hull around everything solid, slightly shrunk so fitted pieces do not overlap.
func whole_hull(shrink: float) -> PackedVector3Array:
	var candidates := PackedVector3Array()
	var i := 0
	for z in dims.z:
		for y in dims.y:
			for x in dims.x:
				var d := field[i]
				i += 1
				if d < 0.0 and d > -1.3:
					candidates.append(Vector3(x, y, z))
	var out := extreme_points(candidates, _make_directions(30))
	var c := (centroid - origin) / cell
	for k in out.size():
		out[k] = origin + (c + (out[k] - c) * shrink) * cell
	return out
