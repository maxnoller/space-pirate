extends SceneTree
## Renders fleet models in the real engine with the game's sky, sun and tonemapping.
## godot --path game -s <this file> -- --model=ships/mule/mule --out=/dir [--views=a,b] [--fov=40] [--with-marlin]
## Views: name or name:azimuth:elevation:distance_factor:target_x:target_y:target_z (azimuth 0 = front, 90 = starboard = sunny side).

const VIEWS := {
	"front34": [35.0, 18.0, 1.0], "rear34": [150.0, 20.0, 1.0], "side": [90.0, 2.0, 1.0], "top": [90.0, 86.0, 1.05],
	"front": [0.0, 4.0, 0.9], "low34": [50.0, -28.0, 1.0], "shade": [-40.0, 12.0, 1.0], "rear": [180.0, 5.0, 0.9],
}
var args := {}


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var env := SpaceEnvironment.new()
	root.add_child(env)
	if args.has("no-planet"):
		env.planet.visible = false
	var cam := Camera3D.new()
	cam.fov = float(args.get("fov", "40"))
	cam.near = 0.05
	cam.far = 200000.0
	root.add_child(cam)
	for path: String in String(args.model).split(","):
		var model: Node3D = (load("res://assets/%s.glb" % path) as PackedScene).instantiate()
		root.add_child(model)
		if not args.has("show-col"):
			for c in model.find_children("Col_*", "MeshInstance3D", true, false):
				(c as MeshInstance3D).visible = false
		var box := bounds(model)
		var marlin: Node3D = null
		if args.has("with-marlin"):
			marlin = (load("res://assets/ships/marlin/marlin.glb") as PackedScene).instantiate()
			root.add_child(marlin)
			marlin.position = Vector3(box.end.x + 9.0, 0.0, 0.0)
			if args.has("marlin-at"):
				var p := String(args["marlin-at"]).split(",")
				marlin.position = Vector3(float(p[0]), float(p[1]), float(p[2]))
		var radius := box.size.length() * 0.5
		for v: String in String(args.get("views", "front34,rear34,side,top,front,low34")).split(","):
			var f := v.split(":")
			var spec: Array = VIEWS.get(f[0], [0.0, 0.0, 1.0])
			var target := box.get_center()
			if f.size() >= 4:
				spec = [float(f[1]), float(f[2]), float(f[3])]
			if f.size() >= 7:
				target = Vector3(float(f[4]), float(f[5]), float(f[6]))
			var az := deg_to_rad(spec[0])
			var el := deg_to_rad(spec[1])
			var dir := Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el))
			var dist: float = radius / sin(deg_to_rad(cam.fov * 0.5)) * float(spec[2]) * 0.52
			var from := target + dir * dist
			var xf := Transform3D(Basis.looking_at(target - from, Vector3.UP if absf(dir.y) < 0.99 else Vector3.FORWARD), from)
			if f[0] == "eye":
				var eye := model.find_child("Cockpit_Eye", true, false) as Node3D
				xf = eye.global_transform
				cam.fov = 76.0
			cam.global_transform = xf
			for i in 5:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("%s/%s_%s.png" % [args.out, path.get_file(), f[0]])
			cam.fov = float(args.get("fov", "40"))
		print("PREVIEW %s size=%s center=%s draw_calls=%d prims=%d" % [path, box.size, box.get_center(),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
		model.free()
		if marlin != null:
			marlin.free()
	quit()


func bounds(model: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if String(mi.name).begins_with("Col_"):
			continue
		var b := mi.global_transform * mi.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out
