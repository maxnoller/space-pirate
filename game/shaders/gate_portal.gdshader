// The shimmering surface inside a jump gate: a slow vortex, bright at the rim, thin in the middle
// so the stars behind stay visible. Additive, drawn on a unit quad.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 color : source_color = vec3(0.16, 0.5, 1.0);
uniform vec3 hot_color : source_color = vec3(0.7, 0.9, 1.0);
uniform float intensity = 1.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float inside = 1.0 - smoothstep(0.96, 1.0, r);
	float a = atan(p.y, p.x + 1e-5);
	float depth = clamp(r, 0.05, 1.0);
	float swirl = a * 3.0 + 5.0 / (depth + 0.35) - TIME * 0.7;
	float bands = 0.5 + 0.5 * sin(swirl + sin(r * 9.0 - TIME * 1.3) * 0.8);
	float fine = 0.5 + 0.5 * sin(a * 11.0 - r * 26.0 + TIME * 1.9);
	float rim = clamp(r * r * r, 0.0, 1.0);
	float glow = 0.05 + rim * 0.75 * (0.45 + 0.55 * bands) + bands * bands * 0.16 * r + fine * 0.07 * rim;
	ALBEDO = mix(color, hot_color, clamp(rim * bands * 0.7, 0.0, 1.0)) * glow * inside * intensity;
}
