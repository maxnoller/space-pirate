// Additive atmosphere shell: inner rim over the planet disc and a soft outer halo, both
// computed from the view ray's closest approach to the planet center.
shader_type spatial;
render_mode blend_add, unshaded, cull_back, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 planet_center = vec3(0.0);
uniform float planet_radius = 1.0;
uniform float atmosphere_radius = 1.08;
uniform vec3 sun_direction = vec3(1.0, 0.3, 0.1);
uniform vec3 atmosphere_color : source_color = vec3(0.3, 0.55, 1.0);
uniform vec3 sunset_color : source_color = vec3(1.0, 0.45, 0.2);
uniform float intensity = 1.6;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 ro = CAMERA_POSITION_WORLD;
	vec3 rd = normalize(world_pos - ro);
	float t = dot(planet_center - ro, rd);
	vec3 closest = ro + rd * t;
	float x = length(closest - planet_center) / planet_radius;
	float shell = atmosphere_radius / planet_radius;
	float glow;
	if (x >= 1.0) {
		glow = pow(clamp(1.0 - (x - 1.0) / (shell - 1.0), 0.0, 1.0), 2.2);
	} else {
		glow = pow(x, 10.0) * 0.9;
	}
	vec3 n = normalize(closest - planet_center);
	vec3 sd = normalize(sun_direction);
	float ndl = dot(n, sd);
	float day = smoothstep(-0.3, 0.45, ndl);
	float terminator = smoothstep(-0.35, 0.0, ndl) * (1.0 - smoothstep(0.0, 0.35, ndl));
	float forward_scatter = pow(max(dot(rd, sd), 0.0), 6.0);
	vec3 col = atmosphere_color * day + sunset_color * terminator * 0.25;
	ALBEDO = col * glow * intensity * (1.0 + forward_scatter * 2.0);
}
