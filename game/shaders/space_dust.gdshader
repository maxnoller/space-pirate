// Infinite field of dust motes around the camera, stretched into streaks along the ship's
// velocity so speed is readable. Each quad's 4 vertices share a base point in [0, box)^3;
// UV.x = along streak, UV.y = side.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

uniform float box_size = 140.0;
uniform vec3 velocity = vec3(0.0);
uniform float streak_time = 0.045;
uniform float width = 0.035;
uniform vec3 color : source_color = vec3(0.75, 0.82, 1.0);
uniform float intensity = 0.9;

varying float v_alpha;

float hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec3 base = VERTEX;
	// Wrap the point into the box centered on the camera (points stay fixed in world space).
	vec3 wp = mod(base - cam, box_size) - box_size * 0.5 + cam;
	float dist = length(wp - cam);
	vec3 tail = wp + velocity * streak_time;
	vec3 p0 = (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
	vec3 p1 = (VIEW_MATRIX * vec4(tail, 1.0)).xyz;
	// Collapse motes outside the fade sphere or entirely behind the camera to avoid overdraw.
	if (dist >= box_size * 0.5 || dist <= 1.5 || (p0.z > 0.0 && p1.z > 0.0)) {
		VERTEX = vec3(0.0);
		v_alpha = 0.0;
	} else {
		float w = max(width, length(p0) * 0.0012);
		vec3 d = p1 - p0;
		float d_len = length(d);
		if (d_len < w * 2.0) {
			vec3 dir = d_len > 1e-5 ? d / d_len : vec3(0.0, 1.0, 0.0);
			d = dir * w * 2.0;
			p1 = p0 + d;
			d_len = w * 2.0;
		}
		vec3 side = cross(d, p0);
		side = length(side) > 1e-6 ? normalize(side) : vec3(1.0, 0.0, 0.0);
		VERTEX = mix(p0, p1, UV.x) + side * w * (UV.y * 2.0 - 1.0);

		float speed = length(velocity);
		v_alpha = (1.0 - smoothstep(box_size * 0.3, box_size * 0.5, dist)) * smoothstep(1.5, 5.0, dist);
		v_alpha *= mix(0.25, 1.0, clamp(speed / 120.0, 0.0, 1.0));
		v_alpha *= 0.4 + 0.6 * hash(base);
		// Longer streaks spread the same light over more pixels.
		v_alpha *= clamp(w * 2.0 / max(d_len, 1e-4), 0.12, 1.0) * 1.6;
	}
}

void fragment() {
	float edge = 1.0 - abs(UV.y * 2.0 - 1.0);
	float fade = 1.0 - UV.x * 0.85;
	ALBEDO = color * intensity * v_alpha * edge * fade;
}
