// Asteroid rock. Weathered skin and freshly broken stone share one triplanar material; vertex data of
// an AsteroidVolume says how far below the old skin a point lies. Cracks, heat and ore veins are
// evaluated per pixel in rock space, so they stay sharp on a coarse mesh and continue inside cuts.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/noise_lib.gdshaderinc"

uniform vec3 skin_color : source_color = vec3(0.42, 0.39, 0.36);
uniform vec3 fresh_color : source_color = vec3(0.70, 0.66, 0.60);
uniform sampler2D albedo_noise : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_noise : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
// Cellular noise: facets of split stone, and the thin lines between cells for cracks.
uniform sampler2D facet_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D crack_lines : filter_linear_mipmap_anisotropic, repeat_enable;

// Metres per rock space unit.
instance uniform float rock_size = 10.0;
// Rock space position of the mesh origin (pieces are centred on their own mass).
instance uniform vec3 rock_origin = vec3(0.0);
// rgb = tint, a = how much of the rock is ore. Metallic if ore_metal is 1.
instance uniform vec4 ore = vec4(0.0);
instance uniform float ore_metal = 1.0;
instance uniform float ore_glow = 0.0;

// Heavy impacts: xyz = rock space position, w = crater radius.
uniform int wound_count = 0;
uniform vec4 wounds[8];
uniform vec3 wound_normals[8];
uniform float wound_heat[8];
// Break lines: the cells around these points become the pieces (see AsteroidVolume.warp).
uniform int site_count = 0;
uniform vec3 sites[8];
uniform float crack_progress = 0.0;
uniform float warp_amount = 0.0;
uniform float warp_phase = 0.0;

varying vec3 rock_pos;
varying vec3 rock_normal;

void vertex() {
	rock_pos = VERTEX + rock_origin;
	rock_normal = NORMAL;
}

vec4 triplanar(sampler2D tex, vec3 p, vec3 w) {
	return texture(tex, p.xy) * w.z + texture(tex, p.xz) * w.y + texture(tex, p.zy * vec2(-1.0, 1.0)) * w.x;
}

vec3 warped(vec3 p) {
	float f = warp_phase;
	return p + vec3(
		sin(p.y * 3.1 + f) + 0.5 * sin(p.z * 7.3 + f * 1.7),
		sin(p.z * 3.7 + f * 2.3) + 0.5 * sin(p.x * 6.7 + f),
		sin(p.x * 3.3 + f * 0.7) + 0.5 * sin(p.y * 7.9 + f * 3.1)) * warp_amount;
}

// Distance (in crater radii) to the nearest of `count` cracks that run outwards from an impact.
// `d` = distance from the centre, `turn` = 0..1 around it. Returns 9 where the crack has ended.
float ray_cracks(float d, float turn, float count, float id, float first, float reach) {
	float a = turn * count;
	float k = floor(a);
	vec3 rnd = hash33(vec3(k, id, count));
	// Stone cracks in straight runs with sudden kinks.
	float s = d * 3.1 + rnd.z * 9.0;
	float kink = mix(hash13(vec3(floor(s), k, id)), hash13(vec3(floor(s) + 1.0, k, id)), fract(s)) - 0.5;
	float off = abs(fract(a) - 0.5 - (rnd.x - 0.5) * 0.4 - kink * 0.42) / count * 6.2832 * d;
	float end = mix(first + 0.3, reach, rnd.y * rnd.y);
	return (d > first && d < end) ? off / max(1.0 - d / end, 0.02) * 0.35 + off * 0.65 : 9.0;
}

void fragment() {
	vec3 n = normalize(rock_normal);
	vec3 w = abs(n) + 0.0001;
	w *= w;
	w *= w;
	w /= w.x + w.y + w.z;
	vec3 tangent = normalize(vec3(abs(n.y) + abs(n.z), 0.0, -abs(n.x)));
	vec3 binormal = normalize(vec3(0.0, abs(n.x) + abs(n.z), -abs(n.y)));
	vec3 mirror = vec3(1.0, -1.0, 1.0);
	float dist = length(VERTEX);

	// Display meshes store a colour, volumes store (shade, depth below the skin, 0).
	bool volume = COLOR.b < 0.01;
	vec3 shade = volume ? vec3(1.0, 0.96, 0.92) * COLOR.r * 1.25 : COLOR.rgb;
	float depth = volume ? COLOR.g * 4.0 : 0.0;

	vec3 macro_p = rock_pos * 0.9 * mirror;
	float macro = triplanar(albedo_noise, macro_p, w).r;
	vec2 bump = triplanar(normal_noise, macro_p, w).xy * 2.0 - 1.0;

	// Metric detail, so a 60 m rock is as crisp up close as a 5 m one.
	vec3 metres = rock_pos * rock_size * mirror;
	float near = 1.0 - smoothstep(60.0, 420.0, dist);
	float detail = 0.214;
	if (near > 0.0) {
		detail = mix(0.214, triplanar(albedo_noise, metres / 9.0, w).r, near);
		bump += (triplanar(normal_noise, metres / 9.0, w).xy * 2.0 - 1.0) * near * 0.8;
	}
	float grain = detail / 0.214;

	float fresh = smoothstep(0.08, 0.34, depth + (grain - 1.0) * 0.12);
	vec3 albedo = skin_color * shade * macro * mix(1.0, grain, 0.55);
	float rough = 0.95;
	float metal = 0.0;
	float gloss = 0.35;
	vec3 glow = vec3(0.0);

	if (fresh > 0.0) {
		float scale = 1.0 / clamp(rock_size * 0.45, 2.5, 14.0);
		vec2 facets = triplanar(facet_normal, metres * scale, w).xy * 2.0 - 1.0;
		vec2 fine = triplanar(facet_normal, metres * scale * 3.1 + 0.37, w).xy * 2.0 - 1.0;
		float tone = triplanar(crack_lines, metres * scale * 0.7, w).r;
		vec3 stone = fresh_color * mix(0.17, 0.36, smoothstep(0.05, 0.6, tone)) * mix(0.75, 1.0, grain);
		// Thin rim of crushed, almost white rock where the skin ends.
		stone *= 1.0 + 0.35 * (1.0 - smoothstep(0.3, 1.1, depth));
		albedo = mix(albedo, stone, fresh);
		bump = mix(bump, facets * 1.15 + fine * 0.8 + bump * 0.3, fresh);
		rough = mix(rough, 0.82, fresh);
	}

	if (ore.a > 0.0) {
		vec3 p = rock_pos * 2.3 + ore.rgb * 17.0;
		float a = value_noise(p) * 0.65 + value_noise(p * 2.7 + 5.3) * 0.35;
		float vein = 1.0 - smoothstep(0.01, 0.02 + 0.07 * ore.a, abs(a - 0.5) + (1.0 - grain) * 0.02);
		vein = max(vein, smoothstep(0.75, 1.0, ore.a));
		vein *= mix(0.3, 0.85, fresh);
		albedo = mix(albedo, ore.rgb * (0.35 + 0.65 * macro * 3.0) * mix(0.8, 1.15, clamp(grain - 0.5, 0.0, 1.0)), vein);
		rough = mix(rough, 0.42, vein);
		metal = 0.65 * ore_metal * vein;
		glow += ore.rgb * ore_glow * vein;
	}

	if (wound_count > 0) {
		float jag = value_noise(metres * 0.9);
		float line = 0.0;
		float soot = 0.0;
		float heat = 0.0;
		for (int i = 0; i < wound_count; i++) {
			vec3 away = (rock_pos - wounds[i].xyz) / max(wounds[i].w, 0.0001);
			float d = length(away);
			if (d < 3.6) {
				vec3 up = wound_normals[i];
				vec3 side = normalize(abs(up.y) < 0.9 ? vec3(-up.z, 0.0, up.x) : vec3(0.0, up.z, -up.y));
				float turn = atan(dot(away, cross(up, side)), dot(away, side)) / 6.2832 + 0.5;
				// Damage stays near the surface: faces cut deep inside later are clean.
				float shallow = 1.0 - smoothstep(0.5, 1.1, -dot(away, up));
				float id = float(i) * 3.7 + 1.0;
				float off = min(ray_cracks(d, turn, 7.0, id, 0.0, 3.4), ray_cracks(d, turn, 15.0, id + 0.5, 0.95, 2.3));
				float px = fwidth(d) + 0.002;
				float cut = (1.0 - smoothstep(0.007, 0.007 + px + 0.006, off)) * shallow;
				line = max(line, cut * smoothstep(0.5, 0.9, d));
				soot = max(soot, (1.0 - smoothstep(0.7, 1.9, d + jag * 0.7)) * 0.5 * shallow);
				float hot = wound_heat[i];
				float core = (1.0 - smoothstep(0.15, 0.8 + 0.5 * hot, d + (jag - 0.5) * 0.7)) * shallow;
				float seam = (1.0 - smoothstep(0.0, 0.09, off)) * shallow * (1.0 - smoothstep(0.8, 2.3, d));
				heat = max(heat, hot * max(core * mix(0.45, 1.0, max(hot, grain - 0.6)), max(seam * 0.7, cut * (1.0 - smoothstep(0.9, 2.6, d)))));
			}
		}
		albedo *= (1.0 - 0.9 * line) * (1.0 - soot * 0.6);
		gloss *= 1.0 - line;
		// Black body like ramp: dull red, orange, yellow-white.
		float t = heat * heat;
		glow += vec3(1.0, 0.20, 0.03) * t * 5.0 + vec3(1.0, 0.55, 0.2) * t * t * 9.0;
	}

	if (site_count > 1 && crack_progress > 0.0) {
		vec3 q = warped(rock_pos);
		float d1 = 1e9;
		float d2 = 1e9;
		vec3 s1 = vec3(0.0);
		vec3 s2 = vec3(1.0);
		for (int i = 0; i < site_count; i++) {
			vec3 v = q - sites[i];
			float d = dot(v, v);
			if (d < d1) {
				d2 = d1;
				s2 = s1;
				d1 = d;
				s1 = sites[i];
			} else if (d < d2) {
				d2 = d;
				s2 = sites[i];
			}
		}
		float edge = (d2 - d1) / max(2.0 * distance(s1, s2), 0.001);
		float ragged = value_noise(rock_pos * 23.0) + 0.5 * value_noise(rock_pos * 61.0) - 0.75;
		edge = abs(edge + ragged * 0.018);
		// Cracks creep along the break lines instead of appearing everywhere at once.
		float open = smoothstep(0.0, 0.35, crack_progress * 1.45 - value_noise(rock_pos * 2.7 + 3.0));
		float width = open * mix(0.004, 0.016, crack_progress);
		float line = open * (1.0 - smoothstep(width * 0.6, width * 1.3 + 0.001, edge));
		float lip = open * (1.0 - smoothstep(width, width * 4.0 + 0.004, edge));
		albedo = mix(albedo * (1.0 + 0.5 * lip), vec3(0.006), line);
		glow *= 1.0 - 0.7 * line;
		gloss *= 1.0 - line;
	}

	vec3 bent = normalize(n + tangent * bump.x + binormal * bump.y);
	NORMAL = normalize((VIEW_MATRIX * vec4(MODEL_NORMAL_MATRIX * bent, 0.0)).xyz);
	ALBEDO = albedo;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = gloss;
	EMISSION = glow;
}
