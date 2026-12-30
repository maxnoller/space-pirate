#version 450
#extension GL_GOOGLE_include_directive : require
layout(std140, set = 1, binding = 0) uniform Light { mat4 light_proj; };
#include "scene.glsl"
void main() { gl_Position = light_proj * vec4(transform_point(gl_InstanceIndex, vertex_position(gl_VertexIndex)), 1.0); }
