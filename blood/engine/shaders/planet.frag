#version 450
#extension GL_GOOGLE_include_directive : require
#include "frame.glsl"
layout(set = 2, binding = 0) uniform sampler2D surface_map;
layout(set = 2, binding = 1) uniform sampler2D sky_map;
layout(set = 2, binding = 2) uniform sampler2DArrayShadow shadow_map;
#include "light.glsl"
layout(location = 0) in vec3 position;
layout(location = 1) in vec3 normal;
layout(location = 5) in vec3 local;
layout(location = 8) in flat vec4 params;   // atmosphere colour
layout(location = 0) out vec4 out_color;
layout(location = 1) out float out_depth;
void main() {
	vec3 n = normalize(normal), v = -normalize(position);
	vec4 s = textureLod(surface_map, equirect(normalize(local)), 0.0);
	float gloss = mix(0.7, 0.2, smoothstep(0.35, 0.92, s.a));
	float ndl = dot(n, sun_dir.xyz);
	vec3 col = sun_color.rgb * (s.rgb * max(ndl, 0.0) + PI * specular(n, v, sun_dir.xyz, s.a, vec3(0.16 * gloss * gloss)));
	col += s.rgb * mix(ambient.rgb, sky_light(n, 1.0), ambient.w);
	float fres = pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 2.5);
	col += params.rgb * fres * smoothstep(-0.25, 0.4, ndl) * 0.5;
	out_color = vec4(col, 1.0);
	out_depth = 1.0e5;
}
