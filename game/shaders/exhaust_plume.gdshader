// Additive engine plume on a cone (mesh y: -0.5 = nozzle, +0.5 = tail).
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 core_color : source_color = vec3(1.0, 0.95, 0.9);
uniform vec3 edge_color : source_color = vec3(0.3, 0.55, 1.0);
uniform float intensity = 1.0;
uniform vec3 plume_scale = vec3(1.0, 1.0, 1.0);

varying float v_t;

void vertex() {
	v_t = clamp(VERTEX.y + 0.5, 0.0, 1.0);
	VERTEX.x *= plume_scale.x;
	VERTEX.z *= plume_scale.y;
	VERTEX.y = (VERTEX.y + 0.5) * plume_scale.z - 0.5;
	NORMAL = vec3(NORMAL.x / max(plume_scale.x, 0.01), NORMAL.y / max(plume_scale.z, 0.01), NORMAL.z / max(plume_scale.y, 0.01));
}

void fragment() {
	float nl = length(NORMAL);
	float facing = nl > 1e-4 ? clamp(abs(dot(NORMAL / nl, VIEW)), 0.0, 1.0) : 0.0;
	float body = pow(facing, 1.6);
	float along = pow(1.0 - v_t, 1.4);
	// Shock-diamond style banding that slides down the plume.
	float bands = 0.82 + 0.18 * sin(v_t * 34.0 - TIME * 40.0);
	float flicker = 0.9 + 0.1 * sin(TIME * 63.0 + v_t * 7.0);
	vec3 col = mix(edge_color, core_color, pow(facing, 5.0) * (1.0 - v_t));
	ALBEDO = clamp(col * body * along * bands * flicker * intensity, vec3(0.0), vec3(16.0));
}
