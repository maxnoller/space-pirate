// Full-screen cover for jumps and respawns: soft light lines rushing out of the centre over deep
// blue. cover 0 = invisible, 1 = opaque.
shader_type canvas_item;
render_mode unshaded;

uniform float cover = 0.0;
uniform float tunnel = 1.0;
uniform float aspect = 1.78;
uniform float time = 0.0;

float hash(float n) {
	return fract(sin(n * 91.345) * 4752.31);
}

void fragment() {
	vec2 p = (UV - 0.5) * vec2(aspect, 1.0);
	float r = length(p) + 1e-4;
	float a = (atan(p.y, p.x) / TAU + 0.5) * 90.0;
	float ray = floor(a);
	float across = 1.0 - abs(fract(a) - 0.5) * 2.0;
	float speed = 0.5 + hash(ray) * 0.8;
	float along = fract(hash(ray + 7.0) - time * speed - 0.22 / (r + 0.15));
	float line = smoothstep(0.45, 0.85, along) * smoothstep(1.0, 0.86, along) * across * across * smoothstep(0.04, 0.5, r) * 1.2;
	vec3 deep = mix(vec3(0.004, 0.012, 0.03), vec3(0.03, 0.12, 0.26), smoothstep(0.7, 0.0, r) * tunnel);
	vec3 lines = vec3(0.35, 0.65, 1.0) * line * 0.75 * tunnel;
	float opening = smoothstep(0.0, 1.0, cover * 1.8 - (1.0 - clamp(r, 0.0, 1.0)) * 0.8);
	COLOR = vec4(deep + lines, clamp(opening, 0.0, 1.0));
}
