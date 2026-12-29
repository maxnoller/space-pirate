// Small flying stone chips in one MultiMesh. Every chip is written once when it is knocked loose; its
// whole flight is computed here, so hundreds of them cost no script time.
// Instance basis = size and start rotation, custom = velocity + birth time, color = life, spin, tone, ore.
shader_type spatial;
render_mode world_vertex_coords, shadows_disabled, specular_disabled;

uniform float now = 0.0;
uniform vec3 stone : source_color = vec3(0.45, 0.42, 0.38);
uniform vec3 ore_tint : source_color = vec3(0.75, 0.45, 0.2);

varying vec3 tint;

void vertex() {
	float age = now - INSTANCE_CUSTOM.w;
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 offset = VERTEX - center;
	float life = max(COLOR.r, 0.01);
	float t = clamp(age / life, 0.0, 1.0);
	vec3 v = INSTANCE_CUSTOM.xyz;
	vec3 axis = normalize(v.yzx + vec3(0.13, 0.31, 0.17));
	float angle = COLOR.g * age;
	float c = cos(angle);
	float s = sin(angle);
	float size = (age >= 0.0 && age < life) ? 1.0 - smoothstep(0.65, 1.0, t) : 0.0;
	offset = (offset * c + cross(axis, offset) * s + axis * dot(axis, offset) * (1.0 - c)) * size;
	NORMAL = NORMAL * c + cross(axis, NORMAL) * s + axis * dot(axis, NORMAL) * (1.0 - c);
	VERTEX = center + v * age + offset;
	tint = mix(stone * COLOR.b, ore_tint, COLOR.a);
}

void fragment() {
	ALBEDO = tint;
	ROUGHNESS = 0.95;
}
