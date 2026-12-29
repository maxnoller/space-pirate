#version 450
#extension GL_GOOGLE_include_directive : require
#define SAMPLES 96
// The sky as seen by a surface of a given roughness (GGX), for reflections and ambient light.
layout(set = 2, binding = 0) uniform sampler2D nebula_map;
layout(std140, set = 3, binding = 0) uniform P { vec4 p; vec4 sun_dir; vec4 sun_color; vec4 sky_turn[3]; };   // p.x = roughness
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 out_color;
const float PI = 3.14159265, TAU = 6.2831853;
vec3 sky(vec3 d, float lod) {
	vec3 s = vec3(dot(sky_turn[0].xyz, d), dot(sky_turn[1].xyz, d), dot(sky_turn[2].xyz, d));
	vec3 col = textureLod(nebula_map, vec2(atan(s.z, s.x) / TAU + 0.5, 0.5 - asin(clamp(s.y, -1.0, 1.0)) / PI), lod).rgb;
	float ang = acos(clamp(dot(d, sun_dir.xyz), -1.0, 1.0));
	return col + sun_color.rgb * (exp(-ang * 14.0) * 0.7 + exp(-ang * 4.5) * 0.05);
}
void main() {
	float lon = (uv.x - 0.5) * TAU, lat = (0.5 - uv.y) * PI;
	vec3 n = vec3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon));
	if (p.x < 0.01) { out_color = vec4(sky(n, 2.0), 1.0); return; }
	vec3 t = normalize(abs(n.y) < 0.99 ? cross(vec3(0, 1, 0), n) : cross(vec3(1, 0, 0), n)), b = cross(n, t);
	float a = p.x * p.x, weight = 0.0;
	vec3 sum = vec3(0.0);
	float lod = log2(float(textureSize(nebula_map, 0).x) / 64.0) * sqrt(p.x) + 1.0;
	for (int i = 0; i < SAMPLES; i++) {
		float u = (float(i) + 0.5) / float(SAMPLES), phi = float(i) * 2.39996323;
		float c = sqrt((1.0 - u) / (1.0 + (a * a - 1.0) * u)), s = sqrt(1.0 - c * c);
		vec3 h = t * (cos(phi) * s) + b * (sin(phi) * s) + n * c;
		vec3 l = 2.0 * dot(n, h) * h - n;
		float nl = dot(n, l);
		if (nl > 0.0) { sum += sky(l, lod) * nl; weight += nl; }
	}
	out_color = vec4(sum / weight, 1.0);
}
