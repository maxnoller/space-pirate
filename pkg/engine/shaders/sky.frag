#version 450
#extension GL_GOOGLE_include_directive : require
#include "frame.glsl"
layout(set = 2, binding = 0) uniform sampler2D nebula_map;
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 out_color;
layout(location = 1) out float out_depth;
void main() {
	vec2 q = uv * 2.0 - 1.0;
	vec3 dir = normalize(cam_z.xyz + cam_x.xyz * q.x - cam_y.xyz * q.y);
	vec3 col = textureLod(nebula_map, equirect(to_sky(dir)), 0.0).rgb;
	float ang = acos(clamp(dot(dir, sun_dir.xyz), -1.0, 1.0));
	float rad = radians(0.9);
	col += sun_color.rgb * ((1.0 - smoothstep(rad * 0.8, rad, ang)) * 60.0 + exp(-ang * 14.0) * 0.7 + exp(-ang * 4.5) * 0.05);
	out_color = vec4(col, 1.0);
	out_depth = 1.0e5;
}
