#version 450
#extension GL_GOOGLE_include_directive : require
#define VERTEX
#include "frame.glsl"
#include "scene.glsl"
// A round glow facing the camera, 2 vectors: position and radius, colour.
layout(location = 0) out vec3 color;
layout(location = 1) out vec2 q;
void main() {
	vec4 a = data[gl_InstanceIndex * 2];
	color = data[gl_InstanceIndex * 2 + 1].rgb;
	q = vec2(gl_VertexIndex & 1, gl_VertexIndex >> 1) * 2.0 - 1.0;
	gl_Position = view_proj * vec4(a.xyz + (normalize(cam_x.xyz) * q.x + normalize(cam_y.xyz) * q.y) * a.w, 1.0);
}
