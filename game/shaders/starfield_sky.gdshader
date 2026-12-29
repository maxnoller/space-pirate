// Space sky: the baked galaxy/nebula map plus the sun (the first DirectionalLight, LIGHT0).
// The stars are a mesh (stars.gdshader), which costs less than looking for them in every pixel.
shader_type sky;

uniform sampler2D nebula_map : filter_linear, repeat_enable, hint_default_black;
uniform float sun_disc_degrees = 0.9;
uniform float sun_disc_intensity = 60.0;
uniform float sun_glow_intensity = 1.0;

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec2 uv = vec2(atan(dir.z, dir.x) / TAU + 0.5, 0.5 - asin(clamp(dir.y, -1.0, 1.0)) / PI);
	uv.y = clamp(uv.y, 0.001, 0.999);
	vec3 col = textureLod(nebula_map, uv, 0.0).rgb;

	if (LIGHT0_ENABLED) {
		float ang = acos(clamp(dot(dir, LIGHT0_DIRECTION), -1.0, 1.0));
		float rad = radians(sun_disc_degrees);
		float disc = 1.0 - smoothstep(rad * 0.8, rad, ang);
		float glow = exp(-ang * 14.0) * 0.7 + exp(-ang * 4.5) * 0.05;
		if (!AT_CUBEMAP_PASS) {
			col += LIGHT0_COLOR * disc * sun_disc_intensity;
		}
		col += LIGHT0_COLOR * glow * sun_glow_intensity;
	}
	COLOR = col;
}
