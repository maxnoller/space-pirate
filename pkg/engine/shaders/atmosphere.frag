#version 450
#extension GL_GOOGLE_include_directive : require
#include "frame.glsl"
layout(std140, set = 3, binding = 1) uniform Planet { vec4 center; vec4 color; vec4 sunset; };   // w: radius, shell / radius
layout(location = 0) in vec3 position;
layout(location = 0) out vec4 out_color;
void main() {
	vec3 rd = normalize(position);
	vec3 off = rd * dot(center.xyz, rd) - center.xyz;
	float x = length(off) / center.w;
	float glow = x >= 1.0 ? pow(clamp(1.0 - (x - 1.0) / (color.w - 1.0), 0.0, 1.0), 2.2) : pow(x, 10.0) * 0.9;
	float ndl = dot(normalize(off), sun_dir.xyz);
	float day = smoothstep(-0.3, 0.45, ndl);
	float terminator = smoothstep(-0.35, 0.0, ndl) * (1.0 - smoothstep(0.0, 0.35, ndl));
	float forward_scatter = pow(max(dot(rd, sun_dir.xyz), 0.0), 6.0);
	out_color = vec4((color.rgb * day + sunset.rgb * terminator * 0.25) * glow * 1.6 * (1.0 + forward_scatter * 2.0), 0.0);
}
