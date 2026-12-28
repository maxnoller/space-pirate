// Stars as screen-space points at infinity. Each star is a quad (all 4 vertices share its
// direction) holding a Gaussian that is always wide enough for the pixel grid, so stars neither
// flicker nor change size while the camera turns.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

uniform sampler2D nebula_map : filter_linear, repeat_enable, hint_default_white;
uniform vec3 sun_direction = vec3(0.0, 1.0, 0.0);

varying flat vec3 v_light;

const float EXTENT = 3.0;  // quad half size in standard deviations

void vertex() {
	vec3 dir = VERTEX;
	vec3 view_dir = (VIEW_MATRIX * vec4(dir, 0.0)).xyz;
	vec4 clip = PROJECTION_MATRIX * vec4(view_dir, 1.0);
	// CUSTOM0 = color * peak brightness, size relative to the smallest star.
	float sigma = 0.68 * max(VIEWPORT_SIZE.y / 1080.0, 1.0) * CUSTOM0.w;
	clip.xy += (UV * 2.0 - 1.0) * EXTENT * sigma * 2.0 / VIEWPORT_SIZE * clip.w;
	clip.z = 0.0;  // the far plane (reversed depth): everything solid hides the stars
	POSITION = clip;

	vec2 map_uv = vec2(atan(dir.z, dir.x) / TAU + 0.5, 0.5 - asin(clamp(dir.y, -1.0, 1.0)) / PI);
	float dust = textureLod(nebula_map, map_uv, 0.0).a;
	float glare = smoothstep(0.06, 0.55, acos(clamp(dot(dir, sun_direction), -1.0, 1.0)));
	v_light = CUSTOM0.rgb * dust * glare;
}

void fragment() {
	vec2 q = (UV * 2.0 - 1.0) * EXTENT;
	// The offset brings the Gaussian to exactly zero at the quad's edge.
	ALBEDO = v_light * max(exp(-0.5 * dot(q, q)) - 0.0111, 0.0);
}
