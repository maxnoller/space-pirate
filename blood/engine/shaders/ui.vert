#version 450
#extension GL_GOOGLE_include_directive : require
#define VERTEX
#include "frame.glsl"
#include "scene.glsl"
// Flat shapes in pixels, 4 vectors: box (x, y, w, h) or line (x0, y0, x1, y1); atlas box; colour;
// kind (0 box, 1 glyph, 2 line, 3 arc, 4 triangle: corners in the first two, 5 cover, 6 picture), then per kind.
layout(location = 0) out vec2 at;
layout(location = 1) out vec2 uv;
layout(location = 2) out flat vec4 box;
layout(location = 3) out flat vec4 color;
layout(location = 4) out flat vec4 kind;
layout(location = 5) out flat vec4 atlas;
void main() {
	uint i = gl_InstanceIndex * 4u;
	box = data[i]; atlas = data[i + 1u]; color = data[i + 2u]; kind = data[i + 3u];
	vec2 c = vec2(gl_VertexIndex & 1, gl_VertexIndex >> 1);
	if (kind.x == 2.0) {
		vec2 d = box.zw - box.xy, along = length(d) > 0.0 ? normalize(d) : vec2(1.0, 0.0);
		float r = kind.y * 0.5 + 1.0;
		at = mix(box.xy - along * r, box.zw + along * r, c.x) + vec2(-along.y, along.x) * (c.y * 2.0 - 1.0) * r;
	} else if (kind.x == 4.0) {
		at = mix(min(min(box.xy, box.zw), atlas.xy) - 1.0, max(max(box.xy, box.zw), atlas.xy) + 1.0, c);
	} else {
		float grow = kind.x == 1.0 || kind.x == 5.0 ? 0.0 : 1.0 + (kind.x == 0.0 ? max(-kind.z, 0.0) : 0.0);
		at = mix(box.xy - grow, box.xy + box.zw + grow, c);
	}
	uv = atlas.xy + atlas.zw * c;
	gl_Position = vec4(at * viewport.zw * vec2(2.0, -2.0) + vec2(-1.0, 1.0), 0.0, 1.0);
}
