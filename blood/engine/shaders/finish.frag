#version 450
// HDR to the screen: bloom, AgX, the grade of the first version, and noise against colour steps.
layout(set = 2, binding = 0) uniform sampler2D scene;
layout(set = 2, binding = 1) uniform sampler2D bloom;
layout(std140, set = 3, binding = 0) uniform P { vec4 p; };   // bloom, exposure, time, 1 = more passes follow, which add the noise
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 out_color;
vec3 agx(vec3 c) {
	const mat3 inset = mat3(0.544908136, 0.140440059, 0.088827412, 0.373779460, 0.754109599, 0.178877125, 0.081384977, 0.105433585, 0.732249999);
	const mat3 outset = mat3(1.964550960, -0.299322434, -0.164368338, -0.855858451, 1.326451074, -0.238224641, -0.108867108, -0.027084021, 1.402665347);
	c = clamp(log2(inset * max(c, 2e-10)), -12.4739311883324, 4.02606881166759);
	vec3 x = (c + 12.4739311883324) / 16.5;
	vec3 x2 = x * x, x4 = x2 * x2;
	x = 0.021 * x + 4.0111 * x2 - 25.682 * x2 * x + 70.359 * x4 - 74.778 * x4 * x + 27.069 * x4 * x2;
	return max(outset * pow(max(x, 0.0), vec3(2.4)), 0.0);
}
vec3 encode(vec3 c) { return mix(c * 12.92, 1.055 * pow(max(c, 1e-6), vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c)); }
void main() {
	vec3 c = min(agx(textureLod(scene, uv, 0.0).rgb * p.y), 1.0);
	// Without bloom nobody has drawn into its texture.
	vec3 g = p.x > 0.0 ? min(agx(textureLod(bloom, uv, 0.0).rgb * p.x), 1.0) : vec3(0.0);
	c = encode(c + g - c * g);
	c = mix(vec3(0.5), c, 1.06);
	c = mix(vec3(dot(c, vec3(1.0 / 3.0))), c, 1.12);
	float noise = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)) + p.z));
	out_color = vec4(c + (noise - 0.5) / 255.0 * (1.0 - p.w), 1.0);
}
