#version 450
#extension GL_GOOGLE_include_directive : require
#include "frame.glsl"
layout(set = 2, binding = 0) uniform sampler2D depth_map;
layout(location = 0) in vec2 q;           // -1..1; y runs along a streak
layout(location = 1) in flat vec4 color;  // a = seed
layout(location = 2) in flat int kind;
layout(location = 3) in vec3 side;        // from the middle, in its own radii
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
	} else if (kind == 7) {   // stone dust; colour = opacity, tone, how far it has spread
		vec2 turned = q + color.a * 37.0;
		float n = noise(turned * 1.7) * 0.55 + noise(turned * 3.9 + 5.0) * 0.3 + noise(turned * 8.3) * 0.15;
		float n2 = noise(turned * 3.1 + 17.0) * 0.6 + noise(turned * 7.1 + 3.0) * 0.4;
		float body = (n * 0.65 + n2 * 0.35) * 1.5 - r * 0.85 - tint.b * 0.55 + 0.12;
		float depth = 1.0 / gl_FragCoord.w, gap = texelFetch(depth_map, ivec2(gl_FragCoord.xy), 0).r - depth;
		float a = smoothstep(0.0, 0.55, body) * (1.0 - smoothstep(0.7, 1.0, r)) * clamp(gap / 2.5, 0.0, 1.0) * smoothstep(2.0, 14.0, depth) * tint.r * (1.0 - tint.b);
		// A ball of haze that scatters: light wraps far around it.
		vec3 out_of = normalize(side + (vec3(n - 0.5) * normalize(cam_x.xyz) + vec3(n2 - 0.5) * normalize(cam_y.xyz)) * 1.4 - cam_z.xyz * 0.9);
		vec3 lit = sun_color.rgb * clamp(dot(out_of, sun_dir.xyz) * 0.6 + 0.4, 0.0, 1.0) + fill_color.rgb * clamp(dot(out_of, fill_dir.xyz) * 0.6 + 0.4, 0.0, 1.0) + ambient.rgb;
		out_color = vec4(vec3(0.3424, 0.2850, 0.2140) * tint.g * lit * a, a);
		return;
	} else {                  // burn mark
		float n = noise(q * 3.0 + color.a * 91.0) + noise(q * 7.0 + color.a * 37.0) * 0.5 - 0.75;
		out_color.a = (1.0 - smoothstep(0.15, 0.95, r + n * 0.45)) * (1.0 - smoothstep(0.85, 1.0, r)) * 0.92 * tint.r;
		tint = vec3(0.0);
	}
	out_color.rgb = tint * light;
}
