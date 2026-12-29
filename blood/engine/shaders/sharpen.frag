#version 450
// Sharpens as much as the contrast around a pixel allows without going beyond black and white, after the published
// description of robust contrast adaptive sharpening (AMD FidelityFX Super Resolution 1.0, see fsr.txt).
layout(set = 2, binding = 0) uniform sampler2D source;
layout(std140, set = 3, binding = 0) uniform P { vec4 p; };   // strength 0..1, -, time
layout(location = 0) out vec4 out_color;
vec3 fetch(int x, int y) { return texelFetch(source, clamp(ivec2(gl_FragCoord.xy) + ivec2(x, y), ivec2(0), textureSize(source, 0) - 1), 0).rgb; }
void main() {
	vec3 c = fetch(0, 0), u = fetch(0, -1), d = fetch(0, 1), l = fetch(-1, 0), r = fetch(1, 0);
	vec3 low = min(min(u, d), min(l, r)), high = max(max(u, d), max(l, r));
	vec3 to_black = min(low, c) / max(4.0 * high, 1e-4), to_white = (1.0 - max(high, c)) / min(4.0 * low - 4.0, -1e-4);
	vec3 most = max(-to_black, to_white);
	float k = clamp(max(most.r, max(most.g, most.b)), -0.1875, 0.0) * p.x;
	c = (c + k * (u + d + l + r)) / (1.0 + 4.0 * k);
	float noise = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)) + p.z));
	out_color = vec4(c + (noise - 0.5) / 255.0, 1.0);
}
