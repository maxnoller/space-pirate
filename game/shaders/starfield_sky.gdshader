// Procedural space sky: multi-layer starfield, galactic band, nebula clouds and a sun disc
// driven by the first DirectionalLight (LIGHT0).
shader_type sky;

#include "res://shaders/noise_lib.gdshaderinc"

uniform vec3 nebula_color_a : source_color = vec3(0.34, 0.10, 0.52);
uniform vec3 nebula_color_b : source_color = vec3(0.04, 0.30, 0.58);
uniform vec3 nebula_color_c : source_color = vec3(0.85, 0.30, 0.16);
uniform float nebula_intensity = 0.45;
uniform vec3 galaxy_normal = vec3(0.25, 0.92, 0.3);
uniform float galaxy_width = 0.3;
uniform float star_intensity = 1.0;
uniform float sun_disc_degrees = 0.9;
uniform float sun_disc_intensity = 60.0;
uniform float sun_glow_intensity = 1.0;
uniform sampler2D nebula_map : filter_linear, repeat_enable;
uniform bool use_nebula_map = false;

vec3 star_layer(vec3 dir, float scale, float density, float brightness) {
	vec3 p = dir * scale;
	vec3 cell = floor(p);
	if (hash13(cell + 0.37) > density) {
		return vec3(0.0);
	}
	vec3 jitter = 0.25 + 0.5 * hash33(cell + 13.7);
	vec3 star_pos = normalize(cell + jitter) * scale;
	float d = length(p - star_pos);
	float pixel = length(fwidth(p));
	float r = max(pixel * 0.75, 0.03);
	float core = exp(-d * d / (r * r));
	float mag = pow(hash13(cell + 7.1), 5.0);
	float t = hash13(cell + 3.3);
	vec3 tint = t < 0.15 ? vec3(1.0, 0.72, 0.48) : (t < 0.45 ? vec3(0.68, 0.8, 1.0) : vec3(1.0, 0.97, 0.93));
	// Gentle twinkle-free brightness; a few stars are much brighter than the rest.
	return tint * core * brightness * (0.12 + mag * 4.0);
}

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

void sky() {
	vec3 dir = normalize(EYEDIR);
	float g = dot(dir, normalize(galaxy_normal)) / galaxy_width;
	float band = exp(-g * g);

	vec3 col;
	if (use_nebula_map) {
		vec2 eq_uv = vec2(atan(dir.z, dir.x) / TAU + 0.5, clamp(0.5 - asin(clamp(dir.y, -1.0, 1.0)) / PI, 0.001, 0.999));
		col = textureLod(nebula_map, eq_uv, 0.0).rgb;
	} else {
		col = nebula(dir, band);
		// Unresolved galactic star haze.
		col += vec3(0.55, 0.6, 0.75) * band * (0.015 + 0.05 * fbm(dir * 7.0, 4));
	}

	if (!AT_CUBEMAP_PASS) {
		col += star_layer(dir, 90.0, 0.012, 2.2) * star_intensity;
		col += star_layer(dir, 200.0, 0.01 + band * 0.03, 1.0) * star_intensity;
		col += star_layer(dir, 420.0, 0.004 + band * 0.05, 0.55) * star_intensity;
	}

	if (LIGHT0_ENABLED) {
		float cos_a = clamp(dot(dir, LIGHT0_DIRECTION), -1.0, 1.0);
		float ang = acos(cos_a);
		float rad = radians(sun_disc_degrees);
		float disc = 1.0 - smoothstep(rad * 0.8, rad, ang);
		float glow = exp(-ang * 14.0) * 0.7 + exp(-ang * 3.5) * 0.06;
		if (!AT_CUBEMAP_PASS) {
			col += LIGHT0_COLOR * disc * sun_disc_intensity;
		}
		col += LIGHT0_COLOR * glow * sun_glow_intensity;
	}
	COLOR = col;
}
