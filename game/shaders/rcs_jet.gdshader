// Cold-gas puff from an RCS nozzle: a soft cone that starts as a thin bright needle and spreads
// out. Drawn from a MultiMesh of 1x1 quads, instance basis as in streak.gdshader:
// length(x) = width at the far end, y = full axis with the nozzle at its start.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, world_vertex_coords;

varying vec3 tint;

void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 axis = MODEL_MATRIX[1].xyz;
	vec3 view = normalize(CAMERA_POSITION_WORLD - center);
	vec3 side = cross(axis, view);
	float side_len = length(side);
	side = side_len > 0.0001 ? side / side_len : INV_VIEW_MATRIX[0].xyz;
	VERTEX = center + axis * (0.5 - UV.y) + side * (UV.x - 0.5) * length(MODEL_MATRIX[0].xyz);
	tint = COLOR.rgb;
}

void fragment() {
	// 0 at the nozzle. MSAA can push UV just outside 0..1, and pow() of a negative is NaN.
	float k = clamp(1.0 - UV.y, 0.0, 1.0);
	float spread = mix(0.1, 0.62, pow(k, 0.8));
	float x = (UV.x * 2.0 - 1.0) / spread;
	// Smooth ripples running outwards keep the gas from looking like a solid rod.
	float ripple = 0.82 + 0.18 * sin(k * 17.0 - TIME * 70.0 + x * 1.6);
	float gas = exp(-x * x * 2.4) * (1.0 - smoothstep(0.75, 1.0, abs(UV.x * 2.0 - 1.0)));
	float density = pow(1.0 - k, 2.2) * (0.16 / spread) * smoothstep(0.0, 0.03, k);
	ALBEDO = tint * gas * density * ripple;
}
