// Shared hash and noise helpers, as in the first version (game/shaders/noise_lib.gdshaderinc).

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

vec3 hash33(vec3 p3) {
	p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yxz + 33.33);
	return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float value_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float n000 = hash13(i);
	float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
	return mix(
		mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
		mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y),
		u.z);
}

float fbm(vec3 p, int octaves) {
	float v = 0.0;
	float a = 0.5;
	float norm = 0.0;
	for (int i = 0; i < octaves; i++) {
		v += a * value_noise(p);
		norm += a;
		p = p * 2.03 + vec3(1.7, 9.2, 3.1);
		a *= 0.5;
	}
	return v / norm;
}

// Gradient noise in about [-1, 1]. Smoother than value_noise (no blocky blobs), for soft clouds.
float gradient_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float n[8];
	for (int c = 0; c < 8; c++) {
		vec3 o = vec3(float(c & 1), float((c >> 1) & 1), float(c >> 2));
		n[c] = dot(hash33(i + o) * 2.0 - 1.0, f - o);
	}
	return 1.2 * mix(
		mix(mix(n[0], n[1], u.x), mix(n[2], n[3], u.x), u.y),
		mix(mix(n[4], n[5], u.x), mix(n[6], n[7], u.x), u.y),
		u.z);
}

// Every octave is rotated, which hides the noise lattice.
float gradient_fbm(vec3 p, int octaves) {
	const mat3 turn = mat3(vec3(0.0, 0.8, 0.6), vec3(-0.8, 0.36, -0.48), vec3(-0.6, -0.48, 0.64));
	float v = 0.0;
	float a = 0.5;
	float norm = 0.0;
	p = turn * p;
	for (int i = 0; i < octaves; i++) {
		v += a * gradient_noise(p);
		norm += a;
		p = turn * p * 2.03 + vec3(11.7, 9.2, 3.1);
		a *= 0.5;
	}
	return v / norm;
}
