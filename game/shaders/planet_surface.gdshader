// Procedural terrestrial planet (oceans, continents, ice caps, clouds) on a unit sphere.
shader_type spatial;
render_mode cull_back;

#include "res://shaders/noise_lib.gdshaderinc"

uniform vec3 ocean_deep : source_color = vec3(0.01, 0.035, 0.11);
uniform vec3 ocean_shallow : source_color = vec3(0.03, 0.16, 0.3);
uniform vec3 land_low : source_color = vec3(0.13, 0.2, 0.08);
uniform vec3 land_mid : source_color = vec3(0.36, 0.29, 0.17);
uniform vec3 land_high : source_color = vec3(0.52, 0.5, 0.47);
uniform vec3 desert : source_color = vec3(0.5, 0.4, 0.27);
uniform vec3 ice_color : source_color = vec3(0.85, 0.9, 0.95);
uniform vec3 cloud_color : source_color = vec3(0.96, 0.97, 1.0);
uniform vec3 atmosphere_color : source_color = vec3(0.35, 0.6, 1.0);
uniform float sea_level = 0.53;
uniform float cloud_coverage = 0.48;
uniform vec3 sun_direction = vec3(1.0, 0.3, 0.1);
uniform vec3 seed = vec3(12.3, 4.5, 7.8);
uniform sampler2D surface_map : filter_linear, repeat_enable;
uniform bool use_surface_map = false;

varying vec3 obj_dir;

void vertex() {
	obj_dir = normalize(VERTEX);
}

void fragment() {
	vec3 p = normalize(obj_dir);
	vec3 col;
	float rough;
	float spec;

	if (use_surface_map) {
		vec2 eq_uv = vec2(atan(p.z, p.x) / TAU + 0.5, clamp(0.5 - asin(clamp(p.y, -1.0, 1.0)) / PI, 0.0005, 0.9995));
		vec4 s = textureLod(surface_map, eq_uv, 0.0);
		col = s.rgb;
		rough = s.a;
		spec = mix(0.7, 0.2, smoothstep(0.35, 0.92, rough));
	} else {
		vec3 q = p * 1.8 + seed;
		float warp = fbm(q * 1.3, 4);
		float h = fbm(q + vec3(warp * 0.9), 7);
		float lat = abs(p.y);

		float land = smoothstep(sea_level - 0.004, sea_level + 0.004, h);
		float depth = clamp((sea_level - h) * 7.0, 0.0, 1.0);
		vec3 ocean = mix(ocean_shallow, ocean_deep, depth);
		float elev = clamp((h - sea_level) * 5.0, 0.0, 1.0);
		vec3 ground = mix(land_low, land_mid, smoothstep(0.05, 0.5, elev));
		ground = mix(ground, land_high, smoothstep(0.55, 1.0, elev));
		ground = mix(ground, desert, smoothstep(0.35, 0.0, lat) * smoothstep(0.5, 0.65, fbm(q * 2.5, 3)) * 0.7);
		col = mix(ocean, ground, land);

		float ice = smoothstep(0.8, 0.86, lat + (fbm(q * 4.0, 3) - 0.5) * 0.18);
		col = mix(col, ice_color, ice);
		rough = mix(0.3, 0.92, max(land, ice));

		vec3 cq = p * 2.6 + seed.zxy;
		float cw = fbm(cq * 0.8, 3);
		float c = fbm(cq + vec3(cw * 1.6, cw * 0.4, -cw), 6);
		float cloud = smoothstep(1.0 - cloud_coverage, 1.0 - cloud_coverage + 0.22, c);
		col = mix(col, cloud_color, cloud * 0.92);
		rough = mix(rough, 1.0, cloud);
		spec = mix(0.7, 0.2, max(land, cloud));
	}

	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = 0.0;
	SPECULAR = spec;

	// Atmospheric haze toward the limb on the day side.
	vec3 n_world = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float ndl = dot(n_world, normalize(sun_direction));
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	EMISSION = atmosphere_color * fres * smoothstep(-0.25, 0.4, ndl) * 0.5;
}
