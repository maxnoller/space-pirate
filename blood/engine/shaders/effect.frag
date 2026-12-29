#version 450
#extension GL_GOOGLE_include_directive : require
#include "frame.glsl"
layout(location = 0) in vec2 q;           // -1..1; y runs along a streak
layout(location = 1) in flat vec4 color;  // a = seed
layout(location = 2) in flat int kind;
layout(location = 0) out vec4 out_color;  // a = how much of what is behind it disappears
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = p - i;
	f *= f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void main() {
	float r = length(q), x = abs(q.x), k = q.y * 0.5 + 0.5, light = 0.0;
	vec3 tint = color.rgb;
	out_color.a = 0.0;
	if (kind == 0) {          // glow
		light = exp(-r * r * 5.0) * (1.0 - smoothstep(0.75, 1.0, r));
	} else if (kind == 1) {   // tracer, spark, flame
		light = exp(-x * x * 5.0) * (1.0 - smoothstep(0.7, 1.0, x)) * (1.0 - smoothstep(0.5, 1.0, abs(q.y)));
	} else if (kind == 2) {   // gas from a small nozzle at the start: a needle that spreads and ripples
		float spread = mix(0.1, 0.62, pow(k, 0.8)), at = q.x / spread;
		float ripple = 0.82 + 0.18 * sin(k * 17.0 - sun_dir.w * 70.0 + at * 1.6);
		light = exp(-at * at * 2.4) * (1.0 - smoothstep(0.75, 1.0, x)) * pow(1.0 - k, 2.2) * (0.16 / spread) * smoothstep(0.0, 0.03, k) * ripple;
	} else if (kind == 3) {   // dust that fades towards its end
		light = (1.0 - x) * (1.0 - k * 0.85);
	} else if (kind == 4) {   // line of the travel drive
		light = (1.0 - x) * clamp(k * (1.0 - k) * 4.0, 0.0, 1.0);
	} else if (kind == 5) {   // a gate's surface: a slow vortex, bright at the rim
		float a = atan(q.y, q.x + 1e-5), t = sun_dir.w;
		float bands = 0.5 + 0.5 * sin(a * 3.0 + 5.0 / (clamp(r, 0.05, 1.0) + 0.35) - t * 0.7 + sin(r * 9.0 - t * 1.3) * 0.8);
		float fine = 0.5 + 0.5 * sin(a * 11.0 - r * 26.0 + t * 1.9), rim = min(r * r * r, 1.0);
		light = (0.05 + rim * 0.75 * (0.45 + 0.55 * bands) + bands * bands * 0.16 * r + fine * 0.07 * rim) * (1.0 - smoothstep(0.96, 1.0, r));
		tint = mix(tint, vec3(0.4479, 0.7874, 1.0), clamp(rim * bands * 0.7, 0.0, 1.0));
	} else {                  // burn mark
		float n = noise(q * 3.0 + color.a * 91.0) + noise(q * 7.0 + color.a * 37.0) * 0.5 - 0.75;
		out_color.a = (1.0 - smoothstep(0.15, 0.95, r + n * 0.45)) * (1.0 - smoothstep(0.85, 1.0, r)) * 0.92 * tint.r;
		tint = vec3(0.0);
	}
	out_color.rgb = tint * light;
}
