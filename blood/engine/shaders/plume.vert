#version 450
#extension GL_GOOGLE_include_directive : require
#define VERTEX
#include "frame.glsl"
#include "scene.glsl"
// A plume is 5 vectors (in steps of 8): three rows from its space (jet along +Z) to the world, then
// radius, length, intensity, power, and the seed.
layout(location = 0) out vec3 local;
layout(location = 1) out flat vec3 eye;
layout(location = 2) out flat vec4 shape;
layout(location = 3) out flat vec4 forward_seed;
const uint CORNERS[36] = uint[](0,2,1,1,2,3, 4,5,6,5,7,6, 0,1,4,1,5,4, 2,6,3,3,6,7, 0,4,2,2,4,6, 1,3,5,3,7,5);
void main() {
	uint i = gl_InstanceIndex * 2u, at = gl_InstanceIndex * 8u;
	shape = data[at + 3u];
	uint c = CORNERS[gl_VertexIndex];
	local = vec3((vec2(c & 1u, (c >> 1) & 1u) * 2.0 - 1.0) * shape.x * 2.1, float(c >> 2) * shape.y);
	mat3 rows = mat3(data[at].xyz, data[at + 1u].xyz, data[at + 2u].xyz);
	vec3 origin = vec3(data[at].w, data[at + 1u].w, data[at + 2u].w);
	eye = rows * -origin;
	forward_seed = vec4(rows * cam_z.xyz, data[at + 4u].x);
	gl_Position = view_proj * vec4(transform_point(i, local), 1.0);
}
