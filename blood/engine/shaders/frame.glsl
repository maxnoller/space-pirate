// What every pass of a frame knows. Positions are relative to the camera (so nothing jitters far from
// the origin), metres, Y up, -Z forward. SDL's sets: vertex 0/1, fragment 2/3 (resources/uniforms).
#ifdef VERTEX
#define FRAME_SET 1
#else
#define FRAME_SET 3
#endif
layout(std140, set = FRAME_SET, binding = 0) uniform Frame {
	mat4 view_proj;
	mat4 cascade[4];       // to shadow map uv and depth
	vec4 cascade_far;      // view distances where the cascades end
	vec4 cascade_texel;    // metres per shadow texel
	vec4 cam_x;            // right * tan(half fov x)
	vec4 cam_y;            // up * tan(half fov y)
	vec4 cam_z;            // forward
	vec4 sun_dir;          // towards the sun, w = time in seconds
	vec4 sun_color;
	vec4 fill_dir;
	vec4 fill_color;
	vec4 ambient;          // rgb, w = share of the sky's light
	vec4 viewport;         // w, h, 1/w, 1/h
	vec4 sky_turn[3];      // rows: a direction in the world to one in the galaxy map
	vec4 lamp_count;       // x, y = where the looks of rocks begin in the frame's data
	vec4 lamps[16];        // two each: place and 1 / range, colour and falloff
};
const float PI = 3.14159265;
const float TAU = 6.2831853;

vec3 to_sky(vec3 d) { return vec3(dot(sky_turn[0].xyz, d), dot(sky_turn[1].xyz, d), dot(sky_turn[2].xyz, d)); }
vec2 equirect(vec3 d) {
	return vec2(atan(d.z, d.x) / TAU + 0.5, clamp(0.5 - asin(clamp(d.y, -1.0, 1.0)) / PI, 0.001, 0.999));
}
