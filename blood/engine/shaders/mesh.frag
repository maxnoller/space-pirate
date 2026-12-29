#version 450
#extension GL_GOOGLE_include_directive : require
#include "frame.glsl"
layout(set = 2, binding = 0) uniform sampler2D base_map;
layout(set = 2, binding = 1) uniform sampler2D orm_map;
layout(set = 2, binding = 2) uniform sampler2D normal_map;
layout(set = 2, binding = 3) uniform sampler2D emissive_map;
layout(set = 2, binding = 4) uniform sampler2DArrayShadow shadow_map;
layout(set = 2, binding = 5) uniform sampler2D sky_map;
layout(std140, set = 3, binding = 1) uniform Material {
	vec4 base;
	vec4 emissive;   // rgb, w = clearcoat
	vec4 pbr;        // metal, rough, normal scale, alpha blended
};
#include "light.glsl"
layout(location = 0) in vec3 position;
layout(location = 1) in vec3 normal;
layout(location = 2) in vec4 tangent;
layout(location = 3) in vec2 uv;
layout(location = 4) in vec4 color;
layout(location = 8) in flat vec4 params;   // x = brightness of the engine glow
layout(location = 0) out vec4 out_color;
#ifndef BLENDED
layout(location = 1) out float out_depth;
#endif
void main() {
	vec4 albedo = texture(base_map, uv) * base * color;
	vec3 orm = texture(orm_map, uv).rgb;
	vec3 g = normalize(gl_FrontFacing ? normal : -normal);
	vec3 t = normalize(tangent.xyz - g * dot(g, tangent.xyz));
	vec3 b = cross(g, t) * tangent.w;
	vec2 m = (texture(normal_map, uv).xy * 2.0 - 1.0) * pbr.z;
	vec3 n = normalize(t * m.x + b * m.y + g * sqrt(max(1.0 - dot(m, m), 0.0)));
	vec3 light = shade(position, g, n, albedo.rgb, orm.b * pbr.x, orm.g * pbr.y, orm.r, 0.5, emissive.w);
	light += texture(emissive_map, uv).rgb * emissive.rgb * params.x;
#ifdef BLENDED
	out_color = vec4(light, albedo.a);
#else
	out_color = vec4(light, 1.0);
	out_depth = min(dot(position, cam_z.xyz), 1.0e5);
#endif
}
