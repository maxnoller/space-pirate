#version 450
#extension GL_GOOGLE_include_directive : require
// Rock, after asteroid.gdshader. Weathered skin and freshly broken stone share one material; the vertices say how
// far below the old skin a point lies. Cracks, heat and veins of ore are worked out per pixel in the rock's own
// space, so they stay sharp on a coarse mesh and go on inside cuts.
#include "frame.glsl"
layout(set = 2, binding = 0) uniform sampler2D tone_map;
layout(set = 2, binding = 1) uniform sampler2D line_map;    // thin dark lines between cells
layout(set = 2, binding = 2) uniform sampler2D slope_map;
layout(set = 2, binding = 3) uniform sampler2D facet_map;   // slopes of split stone
layout(set = 2, binding = 4) uniform sampler2DArrayShadow shadow_map;
layout(set = 2, binding = 5) uniform sampler2D sky_map;
layout(std430, set = 2, binding = 6) readonly buffer Data { vec4 data[]; };
#include "light.glsl"
#include "noise.glsl"
layout(location = 0) in vec3 position;
layout(location = 1) in vec3 normal;
layout(location = 4) in vec4 color;          // brightness of the skin / 1.25, depth below it / 4
layout(location = 5) in vec3 local;
layout(location = 6) in vec3 local_normal;
layout(location = 7) in flat uint instance;
layout(location = 8) in flat vec4 params;    // metres per unit, look (see Renderer.rock)
layout(location = 0) out vec4 out_color;
layout(location = 1) out float out_depth;

const vec3 SKIN = vec3(0.1470, 0.1262, 0.1070), FRESH = vec3(0.4479, 0.3931, 0.3185);
vec3 weight, along_x, along_y;               // of the three projections; how `local` changes per pixel

// Three projections; one that fades out completely is not read.
vec2 three(sampler2D map, vec3 p, float scale) {
	vec2 sum = vec2(0.0);
	vec3 dx = along_x * scale, dy = along_y * scale;
	if (weight.z > 0.02) sum += textureGrad(map, p.xy, dx.xy, dy.xy).xy * weight.z;
	if (weight.y > 0.02) sum += textureGrad(map, p.xz, dx.xz, dy.xz).xy * weight.y;
	if (weight.x > 0.02) sum += textureGrad(map, p.zy * vec2(-1, 1), dx.zy * vec2(-1, 1), dy.zy * vec2(-1, 1)).xy * weight.x;
	return sum;
}
vec2 slope(sampler2D map, vec3 p, float scale) { return three(map, p, scale) * 2.0 - 1.0; }

// How far the nearest of `count` cracks is that run outwards from a hit, in radii of the hole. `d`: from the
// middle, `turn`: 0 to 1 around it. 9 where the crack has ended.
float ray_cracks(float d, float turn, float count, float id, float first, float reach) {
	float a = turn * count, k = floor(a);
	vec3 rnd = hash33(vec3(k, id, count));
	// Stone cracks in straight runs with sudden kinks.
	float s = d * 3.1 + rnd.z * 9.0;
	float kink = mix(hash13(vec3(floor(s), k, id)), hash13(vec3(floor(s) + 1.0, k, id)), fract(s)) - 0.5;
	float off = abs(fract(a) - 0.5 - (rnd.x - 0.5) * 0.4 - kink * 0.42) / count * TAU * d;
	float end = mix(first + 0.3, reach, rnd.y * rnd.y);
	return d > first && d < end ? off / max(1.0 - d / end, 0.02) * 0.35 + off * 0.65 : 9.0;
}
// As Cracks.bend.
vec3 bent_space(vec3 p, float f, float amount) {
	return p + vec3(sin(p.y * 3.1 + f) + 0.5 * sin(p.z * 7.3 + f * 1.7), sin(p.z * 3.7 + f * 2.3) + 0.5 * sin(p.x * 6.7 + f),
		sin(p.x * 3.3 + f * 0.7) + 0.5 * sin(p.y * 7.9 + f * 3.1)) * amount;
}

void main() {
	uint look = uint(lamp_count.y) + uint(params.y);
	vec4 ore = data[look], counts = data[look + 1u], cracks = data[look + 2u];
	vec3 at = local + data[look + 3u].xyz;
	float metres = params.x, away = length(position);
	vec3 n = normalize(local_normal);
	weight = n * n; weight *= weight;
	weight /= weight.x + weight.y + weight.z;
	along_x = dFdx(local) * vec3(1, -1, 1);
	along_y = dFdy(local) * vec3(1, -1, 1);
	float pixel = max(length(along_x), length(along_y));
	vec3 mirrored = at * vec3(1, -1, 1);

	float macro = three(tone_map, mirrored * 0.9, 0.9).x, detail = 0.214;
	vec2 bump = slope(slope_map, mirrored * 0.9, 0.9);
	// Detail in metres, so that a rock of 60 m is as crisp up close as one of 5 m.
	vec3 p = mirrored * metres;
	float near = 1.0 - smoothstep(60.0, 420.0, away);
	if (near > 0.0) {
		detail = mix(detail, three(tone_map, p / 9.0, metres / 9.0).x, near);
		bump += slope(slope_map, p / 9.0, metres / 9.0) * near * 0.8;
	}
	float grain = detail / 0.214, depth = color.g * 4.0;
	float fresh = smoothstep(0.08, 0.34, depth + (grain - 1.0) * 0.12);
	vec3 albedo = SKIN * vec3(1.0, 0.96, 0.92) * color.r * 1.25 * macro * mix(1.0, grain, 0.55), glow = vec3(0.0);
	float rough = 0.95, metal = 0.0, gloss = 0.35;
	if (fresh > 0.0) {
		float scale = 1.0 / clamp(metres * 0.45, 2.5, 14.0);
		vec2 facets = slope(facet_map, p * scale, metres * scale), fine = slope(facet_map, p * scale * 3.1 + 0.37, metres * scale * 3.1);
		float tone = three(line_map, p * scale * 0.7, metres * scale * 0.7).x;
		vec3 stone = FRESH * mix(0.17, 0.36, smoothstep(0.05, 0.6, tone)) * mix(0.75, 1.0, grain);
		// A thin rim of crushed, almost white rock where the skin ends.
		stone *= 1.0 + 0.35 * (1.0 - smoothstep(0.3, 1.1, depth));
		albedo = mix(albedo, stone, fresh);
		bump = mix(bump, facets * 1.15 + fine * 0.8 + bump * 0.3, fresh);
		rough = mix(rough, 0.82, fresh);
	}
	if (ore.a > 0.0) {
		vec3 q = at * 2.3 + ore.rgb * 17.0;
		float a = value_noise(q) * 0.65 + value_noise(q * 2.7 + 5.3) * 0.35;
		float vein = 1.0 - smoothstep(0.01, 0.02 + 0.07 * ore.a, abs(a - 0.5) + (1.0 - grain) * 0.02);
		vein = max(vein, smoothstep(0.75, 1.0, ore.a)) * mix(0.3, 0.85, fresh);
		albedo = mix(albedo, ore.rgb * (0.35 + 0.65 * macro * 3.0) * mix(0.8, 1.15, clamp(grain - 0.5, 0.0, 1.0)), vein);
		rough = mix(rough, 0.42, vein);
		metal = 0.65 * counts.x * vein;
		glow += ore.rgb * counts.y * vein;
	}
	int wounds = int(counts.z), sites = int(counts.w);
	if (wounds > 0) {
		float jag = value_noise(p * 0.9), line = 0.0, soot = 0.0, heat = 0.0;
		for (int i = 0; i < wounds; i++) {
			vec4 hole = data[look + 4u + uint(i) * 2u], up = data[look + 5u + uint(i) * 2u];
			vec3 off_center = (local - hole.xyz) / max(hole.w, 0.0001);
			float d = length(off_center);
			if (d >= 3.6) continue;
			vec3 side = normalize(abs(up.y) < 0.9 ? vec3(-up.z, 0.0, up.x) : vec3(0.0, up.z, -up.y));
			float turn = atan(dot(off_center, cross(up.xyz, side)), dot(off_center, side)) / TAU + 0.5;
			// Damage stays near the surface: faces cut deep inside later are clean.
			float shallow = 1.0 - smoothstep(0.5, 1.1, -dot(off_center, up.xyz)), id = float(i) * 3.7 + 1.0;
			float off = min(ray_cracks(d, turn, 7.0, id, 0.0, 3.4), ray_cracks(d, turn, 15.0, id + 0.5, 0.95, 2.3));
			float cut = (1.0 - smoothstep(0.007, 0.015 + pixel / max(hole.w, 0.0001), off)) * shallow, hot = up.w;
			line = max(line, cut * smoothstep(0.5, 0.9, d));
			soot = max(soot, (1.0 - smoothstep(0.7, 1.9, d + jag * 0.7)) * 0.5 * shallow);
			float middle = (1.0 - smoothstep(0.15, 0.8 + 0.5 * hot, d + (jag - 0.5) * 0.7)) * shallow;
			float seam = (1.0 - smoothstep(0.0, 0.09, off)) * shallow * (1.0 - smoothstep(0.8, 2.3, d));
			heat = max(heat, hot * max(middle * mix(0.45, 1.0, max(hot, grain - 0.6)), max(seam * 0.7, cut * (1.0 - smoothstep(0.9, 2.6, d)))));
		}
		albedo *= (1.0 - 0.9 * line) * (1.0 - soot * 0.6);
		gloss *= 1.0 - line;
		// As hot stone glows: dull red, orange, yellow-white.
		float t = heat * heat;
		glow += vec3(1.0, 0.20, 0.03) * t * 5.0 + vec3(1.0, 0.55, 0.2) * t * t * 9.0;
	}
	if (sites > 1 && cracks.x > 0.0) {
		vec3 q = bent_space(local, cracks.y, cracks.z), s1 = vec3(0.0), s2 = vec3(1.0);
		float d1 = 1e9, d2 = 1e9;
		for (int i = 0; i < sites; i++) {
			vec3 site = data[look + 4u + uint(wounds) * 2u + uint(i)].xyz, v = q - site;
			float d = dot(v, v);
			if (d < d1) { d2 = d1; s2 = s1; d1 = d; s1 = site; } else if (d < d2) { d2 = d; s2 = site; }
		}
		float edge = (d2 - d1) / max(2.0 * distance(s1, s2), 0.001);
		edge = abs(edge + (value_noise(local * 23.0) + 0.5 * value_noise(local * 61.0) - 0.75) * 0.018);
		// Cracks creep along the borders instead of opening everywhere at once.
		float open = smoothstep(0.0, 0.35, cracks.x * 1.45 - value_noise(local * 2.7 + 3.0)), width = open * mix(0.004, 0.016, cracks.x);
		float line = open * (1.0 - smoothstep(width * 0.6, width * 1.3 + 0.001, edge)), lip = open * (1.0 - smoothstep(width, width * 4.0 + 0.004, edge));
		albedo = mix(albedo * (1.0 + 0.5 * lip), vec3(0.006), line);
		glow *= 1.0 - 0.7 * line;
		gloss *= 1.0 - line;
	}
	// Bent in the rock's own space, so that the light does not crawl when it turns.
	vec3 tangent = normalize(vec3(abs(n.y) + abs(n.z), 0.0, -abs(n.x))), other = normalize(vec3(0.0, abs(n.x) + abs(n.z), -abs(n.y)));
	vec3 b = n + tangent * bump.x + other * bump.y;
	uint i = instance * 4u;
	vec3 bent = normalize(vec3(dot(data[i].xyz, b), dot(data[i + 1u].xyz, b), dot(data[i + 2u].xyz, b)));
	out_color = vec4(shade(position, normalize(normal), bent, albedo, metal, rough, 1.0, gloss, 0.0) + glow, 1.0);
	out_depth = min(dot(position, cam_z.xyz), 1.0e5);
}
