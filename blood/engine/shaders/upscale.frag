#version 450
// A smaller picture enlarged without soft or jagged edges, after the published description of edge adaptive spatial
// upsampling (AMD FidelityFX Super Resolution 1.0, see fsr.txt): the twelve pixels around the place are weighted by a
// Lanczos-like kernel that is turned along the edge and drawn out in its direction. Wants colours as the screen shows them.
layout(set = 2, binding = 0) uniform sampler2D source;
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 out_color;
ivec2 last, base;
vec3 fetch(int x, int y) { return texelFetch(source, clamp(base + ivec2(x, y), ivec2(0), last), 0).rgb; }
float luma(vec3 c) { return c.g + 0.5 * (c.r + c.b); }
vec2 way = vec2(0.0);
float edge = 0.0;
// What one of the four nearest pixels says about the edge: its neighbours left, right, above, below, itself.
void look(float share, float l, float r, float u, float d, float c) {
	vec2 slope = vec2(r - l, d - u);
	// 1: runs evenly from one side to the other, 0: a thin line or noise.
	vec2 steady = clamp(abs(slope) / max(max(abs(vec2(r, d) - c), abs(c - vec2(l, u))), vec2(1e-5)), 0.0, 1.0);
	way += slope * share;
	edge += dot(steady * steady, vec2(share));
}
vec3 sum = vec3(0.0);
float weights = 0.0;
vec2 turn, stretch;
float lobe;
void add(vec2 off, vec3 c) {
	vec2 v = vec2(dot(off, turn), dot(off, vec2(-turn.y, turn.x))) * stretch;
	float d = min(dot(v, v), 1.0 / lobe);
	float a = 0.4 * d - 1.0, b = lobe * d - 1.0;
	float w = (1.5625 * a * a - 0.5625) * b * b;
	sum += c * w;
	weights += w;
}
void main() {
	ivec2 size = textureSize(source, 0);
	last = size - 1;
	vec2 at = uv * vec2(size) - 0.5;
	base = ivec2(floor(at));
	vec2 f = at - vec2(base);
	vec3 u0 = fetch(0, -1), u1 = fetch(1, -1);
	vec3 al = fetch(-1, 0), a0 = fetch(0, 0), a1 = fetch(1, 0), ar = fetch(2, 0);
	vec3 bl = fetch(-1, 1), b0 = fetch(0, 1), b1 = fetch(1, 1), br = fetch(2, 1);
	vec3 d0 = fetch(0, 2), d1 = fetch(1, 2);
	float la0 = luma(a0), la1 = luma(a1), lb0 = luma(b0), lb1 = luma(b1);
	look((1.0 - f.x) * (1.0 - f.y), luma(al), la1, luma(u0), lb0, la0);
	look(f.x * (1.0 - f.y), la0, luma(ar), luma(u1), lb1, la1);
	look((1.0 - f.x) * f.y, luma(bl), lb1, la0, luma(d0), lb0);
	look(f.x * f.y, lb0, luma(br), la1, luma(d1), lb1);
	float steep = dot(way, way);
	turn = steep < 1.0 / 32768.0 ? vec2(1.0, 0.0) : way * inversesqrt(steep);
	edge = 0.25 * edge * edge;
	// Diagonal edges need a longer kernel to reach the same pixels.
	float reach = 1.0 / max(abs(turn.x), abs(turn.y));
	stretch = vec2(1.0 + (reach - 1.0) * edge, 1.0 - 0.5 * edge);
	lobe = 0.5 - 0.29 * edge;
	add(vec2(0, -1) - f, u0); add(vec2(1, -1) - f, u1);
	add(vec2(-1, 0) - f, al); add(vec2(0, 0) - f, a0); add(vec2(1, 0) - f, a1); add(vec2(2, 0) - f, ar);
	add(vec2(-1, 1) - f, bl); add(vec2(0, 1) - f, b0); add(vec2(1, 1) - f, b1); add(vec2(2, 1) - f, br);
	add(vec2(0, 2) - f, d0); add(vec2(1, 2) - f, d1);
	// No brighter or darker than the four nearest: no halos.
	out_color = vec4(clamp(sum / weights, min(min(a0, a1), min(b0, b1)), max(max(a0, a1), max(b0, b1))), 1.0);
}
