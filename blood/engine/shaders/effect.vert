#version 450
#extension GL_GOOGLE_include_directive : require
#define VERTEX
#include "frame.glsl"
#include "scene.glsl"
// Every flat effect in the world, 4 vectors: middle and kind, half its width, half its length, colour and seed.
layout(location = 0) out vec2 q;
layout(location = 1) out flat vec4 color;
layout(location = 2) out flat int kind;
layout(location = 3) out vec3 side;
void main() {
	uint i = gl_InstanceIndex * 4u;
	q = vec2(gl_VertexIndex & 1, gl_VertexIndex >> 1) * 2.0 - 1.0;
	color = data[i + 3u];
	kind = int(data[i].w);
	side = data[i + 1u].xyz * q.x + data[i + 2u].xyz * q.y;
	gl_Position = view_proj * vec4(data[i].xyz + side, 1.0);
	side /= max(length(data[i + 1u].xyz), 1e-6);
}
