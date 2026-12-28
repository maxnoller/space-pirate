// Additive ribbon with soft edges. UV.x runs across, vertex color carries the fade.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

void fragment() {
	float x = UV.x * 2.0 - 1.0;
	ALBEDO = COLOR.rgb * exp(-x * x * 5.0) * (1.0 - x * x);
}
