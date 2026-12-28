// Long soft lines sliding past the camera while the travel drive runs. They keep to the outside
// of the view, move at one calm speed whatever the ship does, and never flicker: speed without
// nausea. VERTEX = (angle, radius, start) of a line, UV.x = along it, UV.y = side.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

uniform vec3 axis = vec3(0.0, 0.0, 1.0);
uniform float scroll = 0.0;
uniform float amount = 0.0;
uniform float span = 900.0;
uniform vec3 color : source_color = vec3(0.35, 0.62, 1.0);

varying float v_alpha;

void vertex() {
	if (amount <= 0.001) {
		VERTEX = vec3(0.0);
		v_alpha = 0.0;
	} else {
		vec3 side = abs(axis.y) < 0.9 ? normalize(cross(axis, vec3(0.0, 1.0, 0.0))) : normalize(cross(axis, vec3(1.0, 0.0, 0.0)));
		vec3 up = cross(side, axis);
		float z = mod(VERTEX.z * span + scroll, span) - span * 0.8;
		float len = 60.0 + 110.0 * amount;
		vec3 at = CAMERA_POSITION_WORLD + (side * cos(VERTEX.x) + up * sin(VERTEX.x)) * VERTEX.y;
		vec3 p0 = (VIEW_MATRIX * vec4(at + axis * z, 1.0)).xyz;
		vec3 p1 = (VIEW_MATRIX * vec4(at + axis * (z + len), 1.0)).xyz;
		vec3 p = mix(p0, p1, UV.x);
		vec3 across = cross(p1 - p0, p);
		across = length(across) > 1e-5 ? normalize(across) : vec3(1.0, 0.0, 0.0);
		float width = 0.05 + length(p) * 0.0011;
		VERTEX = p + across * width * (UV.y * 2.0 - 1.0);
		float fade = smoothstep(-span * 0.8, -span * 0.45, z) * (1.0 - smoothstep(span * 0.02, span * 0.12, z));
		v_alpha = fade * amount;
	}
}

void fragment() {
	float edge = 1.0 - abs(UV.y * 2.0 - 1.0);
	float ends = clamp(UV.x * (1.0 - UV.x) * 4.0, 0.0, 1.0);
	ALBEDO = color * v_alpha * edge * ends * 0.8;
}
