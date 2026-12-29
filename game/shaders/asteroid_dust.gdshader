// Puffs of rock dust: soft sprites lit by the sun, written once and animated here like asteroid_bits.
// Instance scale = final size, custom = velocity + birth time, color = life, opacity, tone, seed.
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, shadows_disabled, specular_disabled, world_vertex_coords;

uniform float now = 0.0;
uniform vec3 dust_color : source_color = vec3(0.62, 0.57, 0.50);
uniform sampler2D puff_noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;

varying vec4 data;
varying float progress;

void vertex() {
	float age = now - INSTANCE_CUSTOM.w;
	float life = max(COLOR.r, 0.01);
	progress = clamp(age / life, 0.0, 1.0);
	data = COLOR;
	float size = length(MODEL_MATRIX[0].xyz) * (0.3 + 0.7 * (1.0 - exp(-4.0 * progress)));
	if (age < 0.0 || age >= life) {
		size = 0.0;
	}
	// The puff is thin gas from chips: it shoots out and then hangs.
	vec3 center = MODEL_MATRIX[3].xyz + INSTANCE_CUSTOM.xyz * life * (1.0 - exp(-2.2 * progress)) / 2.2;
	float a = COLOR.a * 6.283 + progress * (COLOR.a - 0.5) * 1.6;
	vec2 q = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * (UV - 0.5);
	VERTEX = center + (INV_VIEW_MATRIX[0].xyz * q.x - INV_VIEW_MATRIX[1].xyz * q.y) * size;
	NORMAL = INV_VIEW_MATRIX[2].xyz;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float n = texture(puff_noise, UV * 0.55 + data.a * 7.3).r;
	float n2 = texture(puff_noise, UV * 1.3 - data.a * 3.1).r;
	// The shared noise has little contrast (it colours rock); stretch it to get wisps.
	n = (n - 0.5) * 1.7 + 0.5;
	n2 = (n2 - 0.5) * 1.7 + 0.5;
	float body = (n * 0.65 + n2 * 0.35) * 1.5 - r * 0.85 - progress * 0.55 + 0.12;
	float alpha = smoothstep(0.0, 0.55, body) * (1.0 - smoothstep(0.7, 1.0, r));
	float z = texture(depth_tex, SCREEN_UV).r;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, z, 1.0);
	float gap = -behind.z / max(behind.w, 1e-9) + VERTEX.z;
	alpha *= clamp(gap / 2.5, 0.0, 1.0) * smoothstep(2.0, 14.0, -VERTEX.z);
	ALPHA = clamp(alpha * data.g * (1.0 - progress), 0.0, 1.0);
	ALBEDO = dust_color * data.b;
	NORMAL = normalize(vec3(p.x, -p.y, 0.9) + vec3(n - 0.5, n2 - 0.5, 0.0) * 1.4);
	ROUGHNESS = 1.0;
}

void light() {
	// Dust scatters: light wraps far around.
	float wrap = clamp(dot(NORMAL, LIGHT) * 0.6 + 0.4, 0.0, 1.0);
	DIFFUSE_LIGHT += wrap * ATTENUATION * LIGHT_COLOR / PI;
}
