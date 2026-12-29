#version 450
#extension GL_GOOGLE_include_directive : require
#include "frame.glsl"
layout(set = 2, binding = 0) uniform sampler2D tone_map;
layout(set = 2, binding = 1) uniform sampler2D slope_map;
layout(set = 2, binding = 2) uniform sampler2DArrayShadow shadow_map;
layout(set = 2, binding = 3) uniform sampler2D sky_map;
#include "light.glsl"
layout(location = 0) in vec3 position;
layout(location = 1) in vec3 normal;
layout(location = 4) in vec4 color;
layout(location = 5) in vec3 local;
layout(location = 6) in vec3 local_normal;
layout(location = 7) in flat uint instance;
layout(location = 8) in flat vec4 params;   // metres per unit, tint
layout(location = 0) out vec4 out_color;
layout(location = 1) out float out_depth;
// Three projections; the one that fades out completely is not read.
vec3 slope_and_tone(vec3 p, vec3 w) {
	vec3 sum = vec3(0.0);
	vec2 dx, dy;
	vec3 px = dFdx(p), py = dFdy(p);
	if (w.z > 0.02) sum += vec3(textureGrad(slope_map, p.xy, px.xy, py.xy).xy * 2.0 - 1.0, textureGrad(tone_map, p.xy, px.xy, py.xy).r) * w.z;
	if (w.y > 0.02) sum += vec3(textureGrad(slope_map, p.xz, px.xz, py.xz).xy * 2.0 - 1.0, textureGrad(tone_map, p.xz, px.xz, py.xz).r) * w.y;
	if (w.x > 0.02) sum += vec3(textureGrad(slope_map, p.zy, px.zy, py.zy).xy * 2.0 - 1.0, textureGrad(tone_map, p.zy, px.zy, py.zy).r) * w.x;
	return sum;
}
void main() {
	vec3 n = normalize(local_normal);
	vec3 w = n * n; w *= w;
	w /= w.x + w.y + w.z;
	vec3 coarse = slope_and_tone(local * 0.9, w);
	vec2 bump = coarse.xy;
	float grain = 1.0;
	float near = 1.0 - smoothstep(60.0, 420.0, length(position));
	if (near > 0.0) {
		vec3 fine = slope_and_tone(local * params.x / 9.0, w);
		bump += fine.xy * near * 0.8;
		grain = mix(1.0, fine.z / 0.214, near);
	}
	vec3 g = normalize(normal);
	vec3 side = normalize(abs(g.y) < 0.95 ? cross(vec3(0.0, 1.0, 0.0), g) : cross(vec3(1.0, 0.0, 0.0), g));
	vec3 bent = normalize(g + side * bump.x + cross(g, side) * bump.y);
	vec3 albedo = params.yzw * (color.rgb * 1.1) * coarse.z * mix(1.0, grain, 0.55);
	out_color = vec4(shade(position, g, bent, albedo, 0.0, 0.95, 1.0, 0.35, 0.0), 1.0);
	out_depth = min(dot(position, cam_z.xyz), 1.0e5);
}
