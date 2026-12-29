#version 450
// Bloom, one step smaller. The first step keeps only what is brighter than the screen can show.
layout(set = 2, binding = 0) uniform sampler2D source;
layout(std140, set = 3, binding = 0) uniform P { vec4 p; };   // source texel, 1 = first step
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 out_color;
vec3 tap(float x, float y) { return textureLod(source, uv + vec2(x, y) * p.xy, 0.0).rgb; }
vec3 keep(vec3 c) {
	if (p.z < 0.5) return c;
	float l = max(c.r, max(c.g, c.b));
	c *= max(smoothstep(1.0, 3.0, l), 0.02);
	return c * min(1.0, 12.0 / max(l, 1e-4));
}
void main() {
	vec3 sum = keep(tap(-1, -1)) + keep(tap(1, -1)) + keep(tap(-1, 1)) + keep(tap(1, 1));
	sum *= 0.125;
	sum += (keep(tap(-2, -2)) + keep(tap(2, -2)) + keep(tap(-2, 2)) + keep(tap(2, 2))) * 0.03125;
	sum += (keep(tap(-2, 0)) + keep(tap(2, 0)) + keep(tap(0, -2)) + keep(tap(0, 2))) * 0.0625;
	out_color = vec4(sum + keep(tap(0, 0)) * 0.125, 1.0);
}
