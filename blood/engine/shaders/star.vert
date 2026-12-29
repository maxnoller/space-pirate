#version 450
#extension GL_GOOGLE_include_directive : require
#define VERTEX
#include "frame.glsl"
layout(set = 0, binding = 0) uniform sampler2D nebula_map;
layout(std430, set = 0, binding = 1) readonly buffer Stars { vec4 stars[]; };   // direction and size, colour
layout(location = 0) out vec2 q;
layout(location = 1) out flat vec3 light;
void main() {
	vec4 star = stars[gl_InstanceIndex * 2];
	vec2 corner = vec2(gl_VertexIndex & 1, gl_VertexIndex >> 1) * 2.0 - 1.0;
	q = corner * 3.0;
	vec3 dir = star.x * sky_turn[0].xyz + star.y * sky_turn[1].xyz + star.z * sky_turn[2].xyz;
	vec4 clip = view_proj * vec4(dir, 0.0);
	float sigma = 0.68 * max(viewport.y / 1080.0, 1.0) * star.w;
	clip.xy += q * sigma * 2.0 * viewport.zw * clip.w;
	clip.z = 0.0;
	gl_Position = clip;
	float dust = textureLod(nebula_map, equirect(star.xyz), 0.0).a;
	light = stars[gl_InstanceIndex * 2 + 1].rgb * dust * smoothstep(0.06, 0.55, acos(clamp(dot(dir, sun_dir.xyz), -1.0, 1.0)));
}
