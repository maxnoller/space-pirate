class_name HelpOverlay
extends Control
## F1 controls overlay.

const BINDINGS: Array[Array] = [
	["W / S", "Throttle up / down (FA on)  ·  forward / reverse thrust (FA off)"],
	["A / D", "Strafe left / right"],
	["Space / Ctrl", "Thrust up / down"],
	["Q / E", "Roll left / right"],
	["Mouse", "Pitch / yaw (virtual joystick: offset from center = turn rate)"],
	["Left mouse", "Wing guns (overheat if held too long)"],
	["Right mouse", "Plasma cannon: hold to charge, release to fire"],
	["G / T", "Aim assist: off / low / high  ·  next target (enemies first)"],
	["Shift", "Boost (limited energy, regenerates)"],
	["J", "Travel drive: 2-3 km/s, stops near obstacles and when hit"],
	["F", "Docking: request, again for auto dock, launch when docked"],
	["P", "Autopilot to the waypoint, or to what the nose points at"],
	["M / K / L", "Map  ·  company  ·  missions"],
	["X", "Full stop (kills all velocity, also with FA off)"],
	["Z", "Toggle flight assist"],
	["V", "Cockpit / chase camera"],
	["C (hold)", "Free look"],
	["Mouse wheel", "Zoom (chase camera)"],
	["Esc", "Release / capture mouse"],
	["F1", "Toggle this help"],
	["F2", "Toggle FPS / frame-time overlay (avg, 1% low, graph)"],
	["F3", "Cycle graphics quality (Low / Medium / High)"],
	["", ""],
	["Gamepad", "L-stick: throttle + strafe  ·  R-stick: pitch/yaw  ·  LB/RB: roll"],
	["", "RT: guns  ·  LT: plasma  ·  D-pad up/down: thrust up/down  ·  D-pad left/right: zoom"],
	["", "A: boost  ·  B: full stop  ·  Y: FA  ·  X: camera  ·  R3: free look  ·  Start: next target"],
]


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.01, 0.04, 0.07, 0.82)
	style.border_color = Color(0.55, 0.95, 1.0, 0.5)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "FLIGHT CONTROLS"
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(0.55, 0.95, 1.0))
	vbox.add_child(title)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 6)
	vbox.add_child(grid)
	for row in BINDINGS:
		var key := Label.new()
		key.text = row[0]
		key.add_theme_font_size_override("font_size", 17)
		key.add_theme_color_override("font_color", Color(0.55, 0.95, 1.0))
		grid.add_child(key)
		var desc := Label.new()
		desc.text = row[1]
		desc.add_theme_font_size_override("font_size", 17)
		desc.add_theme_color_override("font_color", Color(0.85, 0.9, 0.95))
		grid.add_child(desc)

	var note := Label.new()
	note.text = "FA ON: the ship holds the set speed and cancels drift and spin.  FA OFF: pure Newtonian inertia."
	note.add_theme_font_size_override("font_size", 15)
	note.add_theme_color_override("font_color", Color(0.6, 0.7, 0.8))
	vbox.add_child(note)
