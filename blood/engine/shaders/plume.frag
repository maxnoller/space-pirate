#version 450
#extension GL_GOOGLE_include_directive : require
#include "frame.glsl"
layout(set = 2, binding = 0) uniform sampler2D depth_map;
layout(location = 0) in vec3 local;
layout(location = 1) in flat vec3 eye;
layout(location = 2) in flat vec4 shape;
layout(location = 3) in flat vec4 forward_seed;
layout(location = 0) out vec4 out_color;
const int STEPS = 22;
const vec3 HOT = vec3(0.6038, 0.8469, 1.0), MID = vec3(0.0219, 0.2140, 1.0), TAIL = vec3(0.0732, 0.0219, 1.0);
float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.11369, 0.13787));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}
float value_noise(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
void main() {
	float radius = shape.x, plume_length = shape.y, power = shape.w, seed = forward_seed.w;
	vec3 rd = normalize(local - eye);
	vec3 half_size = vec3(radius * 2.1, radius * 2.1, plume_length * 0.5);
	vec3 ro = eye - vec3(0.0, 0.0, plume_length * 0.5);
	vec3 inv = 1.0 / (rd + vec3(equal(rd, vec3(0.0))) * 1e-5);
	vec3 a = (-half_size - ro) * inv, b = (half_size - ro) * inv, lo = min(a, b), hi = max(a, b);
	float t0 = max(max(lo.x, max(lo.y, lo.z)), 0.0), t1 = min(hi.x, min(hi.y, hi.z));
	t1 = min(t1, texelFetch(depth_map, ivec2(gl_FragCoord.xy), 0).r / max(dot(rd, forward_seed.xyz), 0.01));
	if (t1 <= t0) discard;
	float dt = (t1 - t0) / float(STEPS);
	float side_on = 1.0 - pow(abs(rd.z), 6.0);
	float cell = radius * 2.3;
	vec3 sum = vec3(0.0);
	for (int i = 0; i < STEPS; i++) {
		float dist = t0 + (float(i) + 0.5) * dt;
		vec3 p = eye + rd * dist;
		float k = clamp(p.z / plume_length, 0.0, 1.0);
		float swell = 1.0 + 0.22 * sin(min(k * 5.0, 1.0) * PI) * min(power, 1.5);
		float base_radius = radius * swell * mix(1.0, 0.42, k);
		float wobble = 0.25 + 1.3 * k;
		float off_axis = length(p.xy);
		if (off_axis > base_radius * (1.0 + 0.5 * wobble) * 1.7) continue;
		vec3 q = vec3(p.xy / radius * 1.9 + seed, p.z / radius * 0.55 - sun_dir.w * (9.0 + 9.0 * power));
		float n = value_noise(q) * 0.65 + value_noise(q * 2.3 + 7.0) * 0.35 - 0.5;
		float r = off_axis / max(base_radius * (1.0 + n * wobble), 0.001);
		float body = exp(-r * r * 2.2), core = exp(-r * r * 11.0);
		float fade = pow(1.0 - k, 1.7) * smoothstep(-0.02, 0.05, p.z / radius);
		float phase = abs(fract(p.z / cell - 0.35) - 0.5) * 2.0;
		float knot = 1.0 - smoothstep(0.0, 0.75, mix(phase + r * 0.8, length(vec2(phase, r * 0.8)), 0.6));
		float diamonds = knot * side_on * clamp(power, 0.0, 1.6) * exp(-k * 3.2);
		vec3 emission = mix(MID, TAIL, smoothstep(0.1, 0.85, k)) * body * (0.8 + n * 1.1) + HOT * (core * 1.1 * (1.0 - k) + diamonds * 2.6);
		sum += emission * fade * smoothstep(0.5, 5.0, dist);
	}
	sum *= dt / radius * shape.z;
	out_color = vec4(3.2 * (1.0 - exp(-sum / 3.2)), 0.0);
}
