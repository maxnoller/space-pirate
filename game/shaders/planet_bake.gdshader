// 1-shot GPU equirectangular bake of the static procedural planet surface.
// Outputs linear RGB albedo in .rgb and roughness in .a so planet_surface.gdshader
// avoids evaluating 26 octaves of 3D FBM per pixel every frame.
shader_type canvas_item;
render_mode blend_disabled;

#include "res://shaders/noise_lib.gdshaderinc"

// Linear colors matching planet_surface.gdshader defaults (converted from sRGB).
uniform vec3 ocean_deep = vec3(0.00077, 0.00273, 0.01161);
uniform vec3 ocean_shallow = vec3(0.00232, 0.02217, 0.07324);
uniform vec3 land_low = vec3(0.01520, 0.03310, 0.00699);
uniform vec3 land_mid = vec3(0.10702, 0.06848, 0.02416);
uniform vec3 land_high = vec3(0.23455, 0.21404, 0.18782);
uniform vec3 desert = vec3(0.21404, 0.13287, 0.05951);
uniform vec3 ice_color = vec3(0.69387, 0.78354, 0.89627);
uniform vec3 cloud_color = vec3(0.91310, 0.93869, 1.0);
uniform float sea_level = 0.53;
uniform float cloud_coverage = 0.48;
uniform vec3 seed = vec3(12.3, 4.5, 7.8);

void fragment() {
	float lon = (UV.x - 0.5) * TAU;
	float lat = (0.5 - UV.y) * PI;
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

	COLOR = vec4(col, rough);
}
