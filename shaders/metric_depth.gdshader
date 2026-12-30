shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, depth_test_disabled, cull_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform float min_depth_m = 0.25;
uniform float max_depth_m = 8.0;

vec3 turbo_colormap(float t) {
	t = clamp(t, 0.0, 1.0);
	vec3 c0 = vec3(0.11, 0.06, 0.28);
	vec3 c1 = vec3(0.12, 0.56, 0.88);
	vec3 c2 = vec3(0.24, 0.86, 0.44);
	vec3 c3 = vec3(0.98, 0.84, 0.16);
	vec3 c4 = vec3(0.92, 0.20, 0.14);
	if (t < 0.25) {
		return mix(c0, c1, t / 0.25);
	} else if (t < 0.50) {
		return mix(c1, c2, (t - 0.25) / 0.25);
	} else if (t < 0.75) {
		return mix(c2, c3, (t - 0.50) / 0.25);
	}
	return mix(c3, c4, (t - 0.75) / 0.25);
}

void fragment() {
	float raw_depth = texture(depth_tex, SCREEN_UV).r;
	vec4 view_pos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_depth, 1.0);
	view_pos.xyz /= max(abs(view_pos.w), 0.0001) * sign(view_pos.w);
	float dist_m = clamp(-view_pos.z, min_depth_m, max_depth_m);
	float nearness = 1.0 - ((dist_m - min_depth_m) / max(max_depth_m - min_depth_m, 0.01));
	ALBEDO = turbo_colormap(nearness);
}
