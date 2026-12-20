// 1-shot GPU equirectangular bake of the static nebula clouds + galactic haze.
// Matches starfield_sky.gdshader's nebula() and haze math in linear color space.
shader_type canvas_item;
render_mode blend_disabled;

#include "res://shaders/noise_lib.gdshaderinc"

// Linear colors passed from SpaceEnvironment (converted via Color.srgb_to_linear()).
uniform vec3 nebula_color_a = vec3(0.095, 0.010, 0.235);
uniform vec3 nebula_color_b = vec3(0.003, 0.073, 0.296);
uniform vec3 nebula_color_c = vec3(0.694, 0.073, 0.022);
uniform float nebula_intensity = 0.45;
uniform vec3 galaxy_normal = vec3(0.25, 0.92, 0.3);
uniform float galaxy_width = 0.3;

vec3 nebula(vec3 dir, float band) {
	vec3 q = dir * 1.7;
	float w = fbm(q * 1.4 + vec3(3.1, 0.7, 5.3), 4);
	float n = fbm(q + vec3(w * 1.3), 5);
	float n2 = fbm(q * 2.4 - vec3(w), 4);
	float dens = smoothstep(0.42, 0.78, n) * (0.2 + 0.8 * band);
	dens += smoothstep(0.55, 0.85, n2) * 0.25 * band;
	vec3 col = mix(nebula_color_a, nebula_color_b, smoothstep(0.35, 0.65, n2));
	col = mix(col, nebula_color_c, smoothstep(0.55, 0.8, w) * 0.7);
	float dust = smoothstep(0.48, 0.7, fbm(q * 3.2 + vec3(11.0), 4));
	return col * dens * nebula_intensity * (1.0 - 0.75 * dust * band);
}

void fragment() {
	float lon = (UV.x - 0.5) * TAU;
	float lat = (0.5 - UV.y) * PI;
	float cl = cos(lat);
	vec3 dir = normalize(vec3(cl * cos(lon), sin(lat), cl * sin(lon)));
	float g = dot(dir, normalize(galaxy_normal)) / galaxy_width;
	float band = exp(-g * g);
	vec3 col = nebula(dir, band);
	col += vec3(0.55, 0.6, 0.75) * band * (0.015 + 0.05 * fbm(dir * 7.0, 4));
	COLOR = vec4(col, 1.0);
}
