#version 450
#extension GL_GOOGLE_include_directive : require
#define VERTEX
#include "frame.glsl"
#include "scene.glsl"
// Points of a ribbon, 2 vectors each: position and half width, colour. An instance is one piece between
// two points; a width of 0 ends a ribbon.
layout(location = 0) out vec3 color;
layout(location = 1) out float across;
void main() {
	uint end = uint(gl_VertexIndex >> 1), at = gl_InstanceIndex * 2u;
	vec4 a = data[at], b = data[at + 2u], p = end == 0u ? a : b;
	across = float(gl_VertexIndex & 1) * 2.0 - 1.0;
	color = data[at + end * 2u + 1u].rgb;
	vec3 side = cross(b.xyz - a.xyz, -p.xyz);
	side = dot(side, side) > 1e-12 ? normalize(side) : vec3(0.0);
	gl_Position = view_proj * vec4(p.xyz + side * across * p.w * float(a.w > 0.0 && b.w > 0.0), 1.0);
}
