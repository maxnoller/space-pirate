// Camera-facing additive glow drawn from a MultiMesh. Instance scale = size, color is HDR.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, world_vertex_coords;

varying vec3 tint;

void vertex() {
	float size = length(MODEL_MATRIX[0].xyz);
	VERTEX = MODEL_MATRIX[3].xyz
		+ INV_VIEW_MATRIX[0].xyz * (UV.x - 0.5) * size
		+ INV_VIEW_MATRIX[1].xyz * (0.5 - UV.y) * size;
	tint = COLOR.rgb;
}

void fragment() {
	float d = length(UV - 0.5) * 2.0;
	ALBEDO = tint * exp(-d * d * 5.0) * (1.0 - smoothstep(0.75, 1.0, d));
}
