#version 450
#extension GL_GOOGLE_include_directive : require
#define VERTEX
#include "frame.glsl"
#include "scene.glsl"
layout(location = 0) out vec3 position;
layout(location = 1) out vec3 normal;
layout(location = 2) out vec4 tangent;
layout(location = 3) out vec2 uv;
layout(location = 4) out vec4 color;
layout(location = 5) out vec3 local;
layout(location = 6) out vec3 local_normal;
layout(location = 7) out flat uint instance;
layout(location = 8) out flat vec4 params;
void main() {
	uint v = gl_VertexIndex, i = gl_InstanceIndex;
	local = vertex_position(v);
	local_normal = octahedral(vertices[v * 8u + 3u]);
	position = transform_point(i, local);
	normal = transform_normal(i, local_normal);
	uint t = vertices[v * 8u + 4u];
	tangent = vec4(transform_vector(i, octahedral(t)), (t & 0x10000u) != 0u ? -1.0 : 1.0);
	uv = uintBitsToFloat(uvec2(vertices[v * 8u + 5u], vertices[v * 8u + 6u]));
	color = unpackUnorm4x8(vertices[v * 8u + 7u]);
	instance = i;
	params = data[i * 4u + 3u];
	gl_Position = view_proj * vec4(position, 1.0);
}
