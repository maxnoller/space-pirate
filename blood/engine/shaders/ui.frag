#version 450
layout(set = 2, binding = 0) uniform sampler2D font;
layout(location = 0) in vec2 at;
layout(location = 1) in vec2 uv;
layout(location = 2) in flat vec4 box;
layout(location = 3) in flat vec4 color;
layout(location = 4) in flat vec4 kind;
layout(location = 5) in flat vec4 atlas;
layout(location = 0) out vec4 out_color;
// Distance to the line through a and b, positive on its left.
float side(vec2 a, vec2 b) { vec2 d = normalize(b - a); return dot(at - a, vec2(-d.y, d.x)); }
// Distance to the edge of the box, positive outside.
float edge(float corner) {
	vec2 q = abs(at - box.xy - box.zw * 0.5) - box.zw * 0.5 + corner;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner;
}
void main() {
	float a;
	vec4 c = color;
	if (kind.x == 1.0) {          // y = pixels per unit of the distance field, z = weight
		a = clamp((textureLod(font, uv, 0.0).r - 0.5 + kind.z) * kind.y + 0.5, 0.0, 1.0);
	} else if (kind.x == 2.0) {   // y = thickness
		vec2 d = box.zw - box.xy, q = at - box.xy;
		float t = clamp(dot(q, d) / max(dot(d, d), 1e-6), 0.0, 1.0);
		a = clamp(kind.y * 0.5 + 0.5 - length(q - d * t), 0.0, 1.0);
	} else if (kind.x == 3.0) {   // y = thickness, z = middle angle, w = half width of the arc
		vec2 q = at - box.xy - box.zw * 0.5;
		a = clamp(kind.y * 0.5 + 0.5 - abs(length(q) - box.z * 0.5 + kind.y * 0.5), 0.0, 1.0);
		float turn = atan(q.y, q.x) - kind.z;
		turn = abs(turn - 6.2831853 * round(turn / 6.2831853));
		a *= clamp((kind.w - turn) * length(q) + 0.5, 0.0, 1.0);
	} else if (kind.x == 4.0) {
		vec3 d = vec3(side(box.xy, box.zw), side(box.zw, atlas.xy), side(atlas.xy, box.xy));
		a = clamp(max(min(d.x, min(d.y, d.z)), min(-d.x, min(-d.y, -d.z))) + 0.5, 0.0, 1.0);
	} else if (kind.x == 5.0) {   // y = corner radius
		a = kind.y > 0.0 ? clamp(0.5 - edge(kind.y), 0.0, 1.0) : 1.0;
		c.rgb *= textureLod(font, uv, 0.0).rgb;
	} else {                      // y = corner radius; z > 0: thickness of the outline, < 0: softness; w: 1 fades to the right, 2 down
		float d = edge(kind.y);
		a = kind.z < 0.0 ? 1.0 - smoothstep(0.0, -kind.z, d) : clamp(0.5 - d, 0.0, 1.0);
		if (kind.z > 0.0) a -= clamp(0.5 - d - kind.z, 0.0, 1.0);
		if (kind.w > 0.0) {
			vec2 t = (at - box.xy) / box.zw;
			c = mix(color, atlas, clamp(kind.w == 1.0 ? t.x : t.y, 0.0, 1.0));
		}
	}
	out_color = vec4(c.rgb, c.a * a);
}
