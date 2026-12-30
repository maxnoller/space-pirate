// Direct light with shadows and light from the baked sky.
float shadow_tap(int c, vec3 p) {
	vec3 q = (cascade[c] * vec4(p, 1.0)).xyz;
	if (q.z >= 1.0) return 1.0;
	vec2 texel = 1.0 / vec2(textureSize(shadow_map, 0).xy);
	float sum = 0.0;
	for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++)
		sum += texture(shadow_map, vec4(q.xy + vec2(x, y) * texel * 1.25, float(c), q.z));
	return sum / 9.0;
}
float sun_shadow(vec3 p, vec3 n, float depth) {
	if (depth >= cascade_far.w) return 1.0;
	int c = depth < cascade_far.x ? 0 : depth < cascade_far.y ? 1 : depth < cascade_far.z ? 2 : 3;
	float slope = 1.0 - clamp(dot(n, sun_dir.xyz), 0.0, 1.0);
	float lit = shadow_tap(c, p + n * cascade_texel[c] * (0.8 + 2.2 * slope));
	float from = c == 0 ? 0.0 : cascade_far[c - 1];
	float edge = smoothstep(0.85, 1.0, (depth - from) / (cascade_far[c] - from));
	if (edge > 0.0) lit = mix(lit, c == 3 ? 1.0 : shadow_tap(c + 1, p + n * cascade_texel[c + 1] * (0.8 + 2.2 * slope)), edge);
	return lit;
}
vec3 specular(vec3 n, vec3 v, vec3 l, float rough, vec3 f0) {
	vec3 h = normalize(v + l);
	float nl = max(dot(n, l), 0.0), nv = max(dot(n, v), 0.001), nh = max(dot(n, h), 0.0);
	float a = rough * rough, a2 = a * a;
	float d = nh * nh * (a2 - 1.0) + 1.0;
	float vis = 0.5 / (nl * sqrt(nv * nv * (1.0 - a2) + a2) + nv * sqrt(nl * nl * (1.0 - a2) + a2) + 1e-5);
	vec3 f = f0 + (1.0 - f0) * pow(1.0 - max(dot(l, h), 0.0), 5.0);
	return f * (a2 / (PI * d * d)) * vis * nl;
}
vec3 sky_light(vec3 dir, float rough) {
	return textureLod(sky_map, equirect(dir), rough * float(textureQueryLevels(sky_map) - 1)).rgb;
}
vec3 shade(vec3 p, vec3 geometry_normal, vec3 n, vec3 albedo, float metal, float rough, float ao, float gloss, float coat) {
	vec3 v = -normalize(p);
	float depth = dot(p, cam_z.xyz);
	rough = clamp(rough, 0.045, 1.0);
	vec3 f0 = mix(vec3(0.16 * gloss * gloss), albedo, metal);
	vec3 diffuse = albedo * (1.0 - metal);
#ifdef NO_SHADOW
	float shadow = 1.0;
#else
	float shadow = dot(geometry_normal, sun_dir.xyz) > -0.05 ? sun_shadow(p, geometry_normal, depth) : 0.0;
#endif
	vec3 light = sun_color.rgb * shadow;
	vec3 sum = light * (diffuse * max(dot(n, sun_dir.xyz), 0.0) + PI * specular(n, v, sun_dir.xyz, rough, f0));
	// It throws no shadows, but a surface that faces away from it gets nothing, however its bumps stand.
	sum += fill_color.rgb * smoothstep(-0.15, 0.1, dot(geometry_normal, fill_dir.xyz)) * (diffuse * max(dot(n, fill_dir.xyz), 0.0)
		+ smoothstep(0.0, 0.4, dot(n, v)) * PI * specular(n, v, fill_dir.xyz, rough, f0));   // no glints on bumps seen from behind
	if (coat > 0.0) sum += light * PI * coat * specular(geometry_normal, v, sun_dir.xyz, 0.3, vec3(0.04));
	for (int i = 0; i < int(lamp_count.x); i++) {
		vec3 to = lamps[i * 2].xyz - p;
		float away = max(length(to), 1e-3), near = away * lamps[i * 2].w;
		if (near >= 1.0) continue;
		near = 1.0 - near * near * near * near;
		vec3 l = to / away, bright = lamps[i * 2 + 1].rgb * near * near * pow(away, -lamps[i * 2 + 1].w);
		sum += bright * (diffuse * max(dot(n, l), 0.0) + 0.5 * PI * specular(n, v, l, rough, f0));
	}
	// Light from everywhere: a constant part and the sky itself.
	sum += diffuse * ao * mix(ambient.rgb, sky_light(n, 1.0), ambient.w);
	float nv = max(dot(n, v), 0.0);
	vec4 r = rough * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
	vec2 ab = vec2(-1.04, 1.04) * (min(r.x * r.x, exp2(-9.28 * nv)) * r.x + r.y) + r.zw;
	sum += sky_light(reflect(-v, n), rough) * (f0 * ab.x + ab.y) * ao;
	return sum;
}
