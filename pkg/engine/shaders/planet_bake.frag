#version 450
#extension GL_GOOGLE_include_directive : require
#include "noise.glsl"
// Bakes the planet's surface once: colour, and roughness in alpha.
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 out_color;
const float PI = 3.14159265, TAU = 6.2831853;
const vec3 ocean_deep = vec3(0.00077, 0.00273, 0.01161);
const vec3 ocean_shallow = vec3(0.00232, 0.02217, 0.07324);
const vec3 land_low = vec3(0.01520, 0.03310, 0.00699);
const vec3 land_mid = vec3(0.10702, 0.06848, 0.02416);
const vec3 land_high = vec3(0.23455, 0.21404, 0.18782);
const vec3 desert = vec3(0.21404, 0.13287, 0.05951);
const vec3 ice_color = vec3(0.69387, 0.78354, 0.89627);
const vec3 cloud_color = vec3(0.91310, 0.93869, 1.0);
const float sea_level = 0.53;
const float cloud_coverage = 0.48;
const vec3 seed = vec3(12.3, 4.5, 7.8);

void main() {
	float lon = (uv.x - 0.5) * TAU;
	float lat = (0.5 - uv.y) * PI;
	float cl = cos(lat);
	vec3 p = normalize(vec3(cl * cos(lon), sin(lat), cl * sin(lon)));

	vec3 q = p * 1.8 + seed;
	float warp = fbm(q * 1.3, 4);
	float h = fbm(q + vec3(warp * 0.9), 7);
	float alat = abs(p.y);

	float land = smoothstep(sea_level - 0.004, sea_level + 0.004, h);
	float depth = clamp((sea_level - h) * 7.0, 0.0, 1.0);
	vec3 ocean = mix(ocean_shallow, ocean_deep, depth);
	float elev = clamp((h - sea_level) * 5.0, 0.0, 1.0);
	vec3 ground = mix(land_low, land_mid, smoothstep(0.05, 0.5, elev));
	ground = mix(ground, land_high, smoothstep(0.55, 1.0, elev));
	ground = mix(ground, desert, smoothstep(0.35, 0.0, alat) * smoothstep(0.5, 0.65, fbm(q * 2.5, 3)) * 0.7);
	vec3 col = mix(ocean, ground, land);

	float ice = smoothstep(0.8, 0.86, alat + (fbm(q * 4.0, 3) - 0.5) * 0.18);
	col = mix(col, ice_color, ice);
	float rough = mix(0.3, 0.92, max(land, ice));

	vec3 cq = p * 2.6 + seed.zxy;
	float cw = fbm(cq * 0.8, 3);
	float c = fbm(cq + vec3(cw * 1.6, cw * 0.4, -cw), 6);
	float cloud = smoothstep(1.0 - cloud_coverage, 1.0 - cloud_coverage + 0.22, c);
	col = mix(col, cloud_color, cloud * 0.92);
	rough = mix(rough, 1.0, cloud);

	out_color = vec4(col, rough);
}
