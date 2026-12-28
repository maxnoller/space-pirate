// 1-shot GPU equirectangular bake of everything soft in the sky: the galactic band with its dust
// lanes and two large nebulae. Far too expensive per frame, so ShaderWarmup renders it once.
// RGB = linear light, A = how much starlight the dust lets through (read by stars.gdshader).
shader_type canvas_item;
render_mode blend_disabled;

#include "res://shaders/noise_lib.gdshaderinc"

// Directions must be normalized, colors are linear (set by SpaceEnvironment).
uniform vec3 galaxy_normal = vec3(-0.48, 0.77, 0.41);
uniform vec3 galaxy_core = vec3(0.2, 0.5, -0.84);
uniform vec3 cool_nebula_dir = vec3(0.0, 0.0, 1.0);
uniform vec3 warm_nebula_dir = vec3(-1.0, 0.0, 0.0);

const vec3 VOID_COLOR = vec3(0.0022, 0.0032, 0.0062);
const vec3 BAND_COLOR = vec3(0.56, 0.70, 1.0);
const vec3 CORE_COLOR = vec3(1.0, 0.77, 0.53);
const vec3 COOL_DEEP = vec3(0.05, 0.13, 0.42);
const vec3 COOL_LIGHT = vec3(0.16, 0.42, 0.62);
const vec3 WARM_DEEP = vec3(0.24, 0.07, 0.17);
const vec3 WARM_LIGHT = vec3(0.80, 0.38, 0.32);

// Low-frequency 3D displacement that turns round noise blobs into drifting clouds.
vec3 warp(vec3 p, int octaves) {
	return vec3(
		gradient_fbm(p + vec3(3.1, 17.7, 5.3), octaves),
		gradient_fbm(p + vec3(41.3, 2.9, 23.1), octaves),
		gradient_fbm(p + vec3(7.7, 31.1, 61.7), octaves));
}

// One coherent cloud: a soft falloff around `center` broken up by warped noise.
// Returns (density, light from the hot stars in its heart).
vec2 cloud(vec3 dir, vec3 center, float radius, vec3 offset) {
	vec3 q = dir * (0.9 / radius) + offset;
	vec3 w = warp(q, 4);
	float ang = acos(clamp(dot(normalize(dir + w * radius * 0.55), center), -1.0, 1.0)) / radius;
	float mask = exp(-ang * ang);
	float body = gradient_fbm(q * 1.4 + w * 1.5, 7);
	float dens = mask * smoothstep(-0.5, 0.5, body);
	float folds = 1.0 - abs(gradient_fbm(q * 1.7 + w * 1.8 + vec3(9.0), 6));
	float heart = exp(-ang * ang * 3.0);
	return vec2(dens, dens * heart * (0.35 + 1.3 * smoothstep(0.72, 1.0, folds)));
}

void fragment() {
	float lon = (UV.x - 0.5) * TAU;
	float lat = (0.5 - UV.y) * PI;
	vec3 dir = vec3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon));

	// --- Galactic band ------------------------------------------------------------------
	float height = dot(dir, galaxy_normal);
	float to_core = acos(clamp(dot(normalize(dir - galaxy_normal * height), galaxy_core), -1.0, 1.0));
	float core = exp(-to_core * to_core / 0.42);
	// Noise space squeezed across the band, so clouds and lanes run along it.
	vec3 p = dir + galaxy_normal * height * 1.6;
	vec3 w = warp(p * 1.6, 4);
	float h = height + w.x * 0.10;
	float width = mix(0.13, 0.23, core);
	float disc = exp(-h * h / (width * width));
	float halo = exp(-abs(h) / 0.30);
	float bulge = exp(-(to_core * to_core * 4.5 + h * h * 28.0));
	// Bright star clouds along the arms, an even glow in the bulge.
	float star_clouds = 0.6 + 0.8 * smoothstep(-0.4, 0.5, gradient_fbm(p * 3.0 + w * 0.8, 7));
	star_clouds = mix(star_clouds, 1.0, bulge * 0.8);
	float light = disc * star_clouds * mix(0.35, 1.0, smoothstep(2.6, 0.3, to_core));
	vec3 band = mix(BAND_COLOR, CORE_COLOR, core * 0.6) * light * (0.044 + 0.045 * core);
	band += CORE_COLOR * bulge * 0.16;
	band += mix(BAND_COLOR, CORE_COLOR, core * 0.2) * halo * (0.0035 + 0.013 * core);

	// Dust: a rift along the midline that splits into filaments.
	float lane_h = (height + w.y * 0.16 + 0.012) / (0.05 + 0.008 * core);
	float rift = exp(-lane_h * lane_h);
	float wisps = 1.0 - abs(gradient_fbm(p * 3.4 + w * 1.5 + vec3(21.0), 7)) * 2.2;
	float clumps = smoothstep(-0.25, 0.45, gradient_fbm(p * 2.3 + w + vec3(5.0), 6));
	float tau = rift * (0.5 + 2.2 * clumps) + disc * smoothstep(0.55, 1.0, wisps) * clumps * 1.2;
	band *= exp(-tau * vec3(1.0, 1.2, 1.42));

	// --- Nebulae ------------------------------------------------------------------------
	vec2 cool = cloud(dir, cool_nebula_dir, 0.72, vec3(2.0, 8.0, 4.0));
	vec2 warm = cloud(dir, warm_nebula_dir, 0.40, vec3(13.0, 1.0, 7.0));
	vec3 col = VOID_COLOR + band;
	col += COOL_DEEP * cool.x * 0.10 + COOL_LIGHT * cool.y * 0.17;
	col += WARM_DEEP * warm.x * 0.085 + WARM_LIGHT * warm.y * 0.065;

	float see_through = exp(-tau * 0.8) * (1.0 - 0.45 * clamp(cool.x + warm.x, 0.0, 1.0));
	COLOR = vec4(col, see_through);
}
