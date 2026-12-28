// Volumetric engine plume: marches a ray through a jet that runs along local +Z from z = 0.
// Drawn on the back faces of a unit box (x/y -0.5..0.5, z 0..1) that is resized here, so the
// node's transform is never touched. Works from any angle, also with the camera inside.
// The scene depth ends the ray, so the ship hides the plume correctly.
shader_type spatial;
render_mode blend_add, unshaded, cull_front, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;

uniform vec3 hot_color : source_color = vec3(0.8, 0.93, 1.0);
uniform vec3 mid_color : source_color = vec3(0.16, 0.5, 1.0);
uniform vec3 tail_color : source_color = vec3(0.3, 0.16, 1.0);
uniform float radius = 0.5;
uniform float plume_length = 3.0;
uniform float intensity = 1.0;
// 0 = calm idle flame, 1 = full thrust, above = boost: stronger shock diamonds and turbulence.
uniform float power = 0.0;
uniform float seed = 0.0;

const int STEPS = 22;

varying vec3 v_local;
varying flat vec3 v_cam;
varying flat mat4 v_view_to_local;

void vertex() {
	float half_width = radius * 2.1;
	VERTEX = vec3(VERTEX.xy * 2.0 * half_width, VERTEX.z * plume_length);
	v_local = VERTEX;
	mat4 world_to_local = inverse(MODEL_MATRIX);
	v_view_to_local = world_to_local * INV_VIEW_MATRIX;
	v_cam = (world_to_local * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.11369, 0.13787));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

float value_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y),
		f.z);
}

void fragment() {
	vec3 rd = normalize(v_local - v_cam);
	// Ray against the bounding box.
	vec3 half_size = vec3(radius * 2.1, radius * 2.1, plume_length * 0.5);
	vec3 ro = v_cam - vec3(0.0, 0.0, plume_length * 0.5);
	vec3 inv = 1.0 / (rd + vec3(equal(rd, vec3(0.0))) * 1e-5);
	vec3 a = (-half_size - ro) * inv;
	vec3 b = (half_size - ro) * inv;
	vec3 lo = min(a, b);
	vec3 hi = max(a, b);
	float t0 = max(max(lo.x, max(lo.y, lo.z)), 0.0);
	float t1 = min(hi.x, min(hi.y, hi.z));
	// Stop at solid geometry.
	vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, textureLod(depth_tex, SCREEN_UV, 0.0).r, 1.0);
	t1 = min(t1, length((v_view_to_local * vec4(scene.xyz / scene.w, 1.0)).xyz - v_cam));
	if (t1 <= t0) {
		discard;
	}

	float dt = (t1 - t0) / float(STEPS);
	float side_on = 1.0 - pow(abs(rd.z), 6.0);  // diamonds blur together when seen end-on
	float cell = radius * 2.3;  // shock diamond spacing
	vec3 sum = vec3(0.0);
	for (int i = 0; i < STEPS; i++) {
		float dist = t0 + (float(i) + 0.5) * dt;
		vec3 p = v_cam + rd * dist;
		float k = clamp(p.z / plume_length, 0.0, 1.0);
		// Leaves the nozzle slightly pinched, swells, then tapers.
		float swell = 1.0 + 0.22 * sin(min(k * 5.0, 1.0) * 3.14159) * min(power, 1.5);
		float base_radius = radius * swell * mix(1.0, 0.42, k);
		float wobble = 0.25 + 1.3 * k;
		float off_axis = length(p.xy);
		// Nothing visible out here even at the widest turbulence: skip the noise.
		if (off_axis > base_radius * (1.0 + 0.5 * wobble) * 1.7) {
			continue;
		}
		// Turbulence: long streaks racing downstream, growing towards the tail.
		vec3 q = vec3(p.xy / radius * 1.9 + seed, p.z / radius * 0.55 - TIME * (9.0 + 9.0 * power));
		float n = value_noise(q) * 0.65 + value_noise(q * 2.3 + 7.0) * 0.35 - 0.5;
		float r = off_axis / max(base_radius * (1.0 + n * wobble), 0.001);
		float body = exp(-r * r * 2.2);
		float core = exp(-r * r * 11.0);
		float fade = pow(1.0 - k, 1.7) * smoothstep(-0.02, 0.05, p.z / radius);
		// Shock diamonds: bright knots that narrow between the cells and die out downstream.
		float phase = abs(fract(p.z / cell - 0.35) - 0.5) * 2.0;
		float knot = smoothstep(0.75, 0.0, mix(phase + r * 0.8, length(vec2(phase, r * 0.8)), 0.6));
		float diamonds = knot * side_on * clamp(power, 0.0, 1.6) * exp(-k * 3.2);
		vec3 color = mix(mid_color, tail_color, smoothstep(0.1, 0.85, k));
		vec3 emission = color * body * (0.8 + n * 1.1) + hot_color * (core * 1.1 * (1.0 - k) + diamonds * 2.6);
		sum += emission * fade * smoothstep(0.5, 5.0, dist);
	}
	sum *= dt / radius * intensity;
	// Soft shoulder: long views through the jet get brighter without turning into a white slab.
	const float PEAK = 3.2;
	ALBEDO = PEAK * (1.0 - exp(-sum / PEAK));
}
