// Additive streak for tracers and sparks, drawn from a MultiMesh of 1x1 quads.
// Instance basis: length(x) = width, y = full axis. Turns around its axis to face the camera
// and stays about a pixel wide at distance. Instance color is HDR.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, world_vertex_coords;

varying vec3 tint;

void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 axis = MODEL_MATRIX[1].xyz;
	vec3 to_cam = CAMERA_POSITION_WORLD - center;
	float dist = max(length(to_cam), 0.001);
	vec3 view = to_cam / dist;
	float width = max(length(MODEL_MATRIX[0].xyz), dist * 0.003);
	vec3 side = cross(axis, view);
	float side_len = length(side);
	side = side_len > 0.0001 ? side / side_len : INV_VIEW_MATRIX[0].xyz;
	vec3 up = cross(view, side);
	float along = 0.5 - UV.y;
	// The extra `up` part keeps a round dot visible when looking straight down the axis.
	VERTEX = center + axis * along + side * (UV.x - 0.5) * width + up * along * width;
	tint = COLOR.rgb;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float across = exp(-p.x * p.x * 5.0) * (1.0 - smoothstep(0.7, 1.0, abs(p.x)));
	float ends = 1.0 - smoothstep(0.5, 1.0, abs(p.y));
	ALBEDO = tint * across * ends;
}
