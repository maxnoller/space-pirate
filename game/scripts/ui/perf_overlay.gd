class_name PerfOverlay
extends Control
## F2 performance & frame-pacing overlay: average FPS, 1% low FPS/ms, p99/worst frame time,
## GPU/CPU render time, draw calls, primitives, active quality preset and a live frame-time graph.
## Zero hot-path allocations; refreshes formatted text at 4 Hz while active.

const HISTORY_SIZE := 240
const GRAPH_SAMPLES := 160
const TEXT_REFRESH_INTERVAL := 0.25

const COL_BG := Color(0.01, 0.035, 0.065, 0.78)
const COL_BORDER := Color(0.55, 0.95, 1.0, 0.45)
const COL_TEXT := Color(0.82, 0.96, 1.0, 0.95)
const COL_DIM := Color(0.55, 0.85, 0.95, 0.65)
const COL_GOOD := Color(0.45, 1.0, 0.6, 0.95)
const COL_WARN := Color(1.0, 0.72, 0.25, 0.95)
const COL_BAD := Color(1.0, 0.35, 0.32, 0.95)

var graphics_settings: GraphicsSettings

var _history := PackedFloat32Array()
var _sorted := PackedFloat32Array()
var _head := 0
var _filled := 0
var _text_timer := 0.0
var _measuring_gpu := false

var _line_fps := "FPS   -- avg  |  -- 1% low"
var _line_ms := "FRAME --.- ms | p99 --.- | max --.-"
var _line_gpu := "GPU   --.- ms | CPU --.- ms"
var _line_scene := "DRAWS ---     | PRIMS ---k"
var _line_cfg := "QUAL  HIGH    | VSYNC FIFO"
var _low_color := COL_GOOD


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_priority = 25
	_history.resize(HISTORY_SIZE)
	_sorted.resize(HISTORY_SIZE)
	visibility_changed.connect(_on_visibility_changed)


func reset_history() -> void:
	_head = 0
	_filled = 0
	_text_timer = TEXT_REFRESH_INTERVAL


func _on_visibility_changed() -> void:
	var vp := get_viewport()
	if vp != null and DisplayServer.get_name() != "headless":
		var want := visible
		if want != _measuring_gpu:
			_measuring_gpu = want
			RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), want)
	if visible:
		reset_history()


func _process(delta: float) -> void:
	if not visible:
		return
	var dt_ms := delta * 1000.0
	_history[_head] = dt_ms
	_head = (_head + 1) % HISTORY_SIZE
	if _filled < HISTORY_SIZE:
		_filled += 1

	_text_timer += delta
	if _text_timer >= TEXT_REFRESH_INTERVAL and _filled > 0:
		_text_timer = 0.0
		_recompute_stats()
	queue_redraw()


func _recompute_stats() -> void:
	var n := _filled
	var sum := 0.0
	for i in n:
		var v := _history[i]
		_sorted[i] = v
		sum += v
	# Sort only the active prefix [0, n).
	if n == HISTORY_SIZE:
		_sorted.sort()
	else:
		var sub := _sorted.slice(0, n)
		sub.sort()
		for i in n:
			_sorted[i] = sub[i]

	var avg_ms := sum / float(n)
	var avg_fps := 1000.0 / maxf(avg_ms, 0.001)
	var p99_ms := _sorted[mini(int(n * 0.99), n - 1)]
	var worst_ms := _sorted[n - 1]

	# 1% low = average of the worst 1% of frames in the window.
	var low_count := maxi(1, int(ceil(n * 0.01)))
	var low_sum := 0.0
	for i in range(n - low_count, n):
		low_sum += _sorted[i]
	var low_ms := low_sum / float(low_count)
	var low_fps := 1000.0 / maxf(low_ms, 0.001)

	_low_color = COL_GOOD if low_ms <= 7.0 else (COL_WARN if low_ms <= 16.7 else COL_BAD)
	_line_fps = "FPS   %3d avg  |  %3d 1%% low (%.1f ms)" % [roundi(avg_fps), roundi(low_fps), low_ms]
	_line_ms = "FRAME %4.2f ms  |  p99 %4.2f  |  max %4.1f" % [avg_ms, p99_ms, worst_ms]

	var vp := get_viewport()
	if vp != null and _measuring_gpu:
		var rid := vp.get_viewport_rid()
		var gpu_ms := RenderingServer.viewport_get_measured_render_time_gpu(rid)
		var cpu_ms := RenderingServer.viewport_get_measured_render_time_cpu(rid)
		_line_gpu = "GPU   %4.2f ms  |  CPU %4.2f ms" % [gpu_ms, cpu_ms]
	var draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var prims_k := Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0
	_line_scene = "DRAWS %3d      |  PRIMS %.0fk" % [draws, prims_k]
	var qname := graphics_settings.get_quality_name() if graphics_settings != null else "HIGH"
	_line_cfg = "QUAL  %-6s   |  VSYNC %s  (F3 quality)" % [qname, GraphicsSettings.vsync_mode_name()]


func _draw() -> void:
	var vp := get_viewport_rect().size
	if vp.y < 120.0:
		return
	var ui := vp.y / 1080.0
	var pad := 12.0 * ui
	var w := 350.0 * ui
	var graph_h := 56.0 * ui
	var line_h := 19.0 * ui
	var h := pad * 2.0 + line_h * 5.0 + graph_h + 14.0 * ui
	var rect := Rect2(vp.x - w - 18.0 * ui, 16.0 * ui, w, h)

	# Pass 1: panel + frame-time graph geometry
	draw_rect(rect, COL_BG, true)
	draw_rect(rect, COL_BORDER, false, maxf(1.0 * ui, 1.0))

	var g_rect := Rect2(rect.position.x + pad, rect.end.y - pad - graph_h, w - pad * 2.0, graph_h)
	draw_rect(g_rect, Color(0.0, 0.015, 0.03, 0.85), true)
	draw_rect(g_rect, Color(COL_BORDER, 0.28), false, maxf(1.0 * ui, 1.0))

	# Reference lines: 6.06 ms (165 Hz) and 16.67 ms (60 Hz), graph scale 0..24 ms
	var max_ms := 24.0
	var y165 := g_rect.end.y - (6.06 / max_ms) * g_rect.size.y
	var y60 := g_rect.end.y - (16.67 / max_ms) * g_rect.size.y
	draw_line(Vector2(g_rect.position.x, y165), Vector2(g_rect.end.x, y165), Color(COL_GOOD, 0.3), 1.0)
	draw_line(Vector2(g_rect.position.x, y60), Vector2(g_rect.end.x, y60), Color(COL_WARN, 0.3), 1.0)

	var count := mini(_filled, GRAPH_SAMPLES)
	if count > 1:
		var bar_w := g_rect.size.x / float(GRAPH_SAMPLES)
		var start_idx := (_head - count + HISTORY_SIZE) % HISTORY_SIZE
		for i in count:
			var ms := _history[(start_idx + i) % HISTORY_SIZE]
			var frac := clampf(ms / max_ms, 0.02, 1.0)
			var bh := frac * g_rect.size.y
			var bx := g_rect.position.x + (GRAPH_SAMPLES - count + i) * bar_w
			var col := COL_GOOD if ms <= 6.8 else (COL_WARN if ms <= 16.7 else COL_BAD)
			draw_rect(Rect2(bx, g_rect.end.y - bh, maxf(bar_w - 0.5, 1.0), bh), col, true)

	# Pass 2: text
	var font := ThemeDB.fallback_font
	var fsize := maxi(int(13.5 * ui), 10)
	var tx := rect.position.x + pad
	var ty := rect.position.y + pad + fsize
	draw_string(font, Vector2(tx, ty), _line_fps, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fsize, _low_color)
	draw_string(font, Vector2(tx, ty + line_h), _line_ms, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fsize, COL_TEXT)
	draw_string(font, Vector2(tx, ty + line_h * 2.0), _line_gpu, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fsize, COL_TEXT)
	draw_string(font, Vector2(tx, ty + line_h * 3.0), _line_scene, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fsize, COL_DIM)
	draw_string(font, Vector2(tx, ty + line_h * 4.0), _line_cfg, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fsize, COL_DIM)
	var small := maxi(int(10.5 * ui), 9)
	draw_string(font, Vector2(g_rect.position.x + 3.0 * ui, y165 - 2.0 * ui), "165Hz", HORIZONTAL_ALIGNMENT_LEFT, -1.0, small, Color(COL_GOOD, 0.6))
	draw_string(font, Vector2(g_rect.position.x + 3.0 * ui, y60 - 2.0 * ui), "60Hz", HORIZONTAL_ALIGNMENT_LEFT, -1.0, small, Color(COL_WARN, 0.6))
