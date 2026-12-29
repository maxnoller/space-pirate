// Vertex pulling: all static geometry is one buffer, all per frame data another.
layout(std430, set = 0, binding = 0) readonly buffer Vertices { uint vertices[]; };
layout(std430, set = 0, binding = 1) readonly buffer Data { vec4 data[]; };

vec3 vertex_position(uint i) { return uintBitsToFloat(uvec3(vertices[i * 8u], vertices[i * 8u + 1u], vertices[i * 8u + 2u])); }

vec3 octahedral(uint w) {
	vec2 e = (vec2(float(w & 0xFFFFu), float((w >> 16) & 0xFFFEu)) - 32768.0) / 32767.0;
	vec3 v = vec3(e, 1.0 - abs(e.x) - abs(e.y));
	if (v.z < 0.0) v.xy = (1.0 - abs(v.yx)) * vec2(v.x >= 0.0 ? 1.0 : -1.0, v.y >= 0.0 ? 1.0 : -1.0);
	return normalize(v);
}

// An instance is 4 vectors: three rows of its matrix and four free numbers.
vec3 transform_point(uint i, vec3 p) {
	vec4 h = vec4(p, 1.0);
	return vec3(dot(data[i * 4u], h), dot(data[i * 4u + 1u], h), dot(data[i * 4u + 2u], h));
}
vec3 transform_normal(uint i, vec3 n) {
	mat3 rows = mat3(data[i * 4u].xyz, data[i * 4u + 1u].xyz, data[i * 4u + 2u].xyz);
	vec3 squared = rows[0] * rows[0] + rows[1] * rows[1] + rows[2] * rows[2];
	return normalize((n / squared) * rows);
}
vec3 transform_vector(uint i, vec3 v) { return v * mat3(data[i * 4u].xyz, data[i * 4u + 1u].xyz, data[i * 4u + 2u].xyz); }
