shader_type spatial;
render_mode unshaded, depth_draw_never;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
varying vec3 w;
void vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth_tex, SCREEN_UV).r, 1.0);
	float deep = clamp(-v.z / v.w + VERTEX.z, 0.0, 4.0);
	vec2 p = w.xz;
	float n = texture(noise_tex, p * 0.05 + TIME * vec2(0.006, 0.004)).r, m = texture(noise_tex, p * 0.11 - TIME * vec2(0.009, 0.003)).r;
	vec3 c = mix(vec3(0.20, 0.66, 0.66), vec3(0.03, 0.27, 0.40), smoothstep(0.1, 1.3, deep + (n - 0.5) * 0.5));
	c = mix(c, c * 1.35 + 0.03, smoothstep(0.62, 0.70, n * 0.5 + m * 0.5) * 0.5);
	float ripple = smoothstep(0.93, 0.965, texture(noise_tex, vec2(p.x - p.y, (p.x + p.y) * 3.2) * 0.045 + TIME * 0.006).r);
	float edge = deep + (m - 0.5) * 0.16;
	float foam = (1.0 - smoothstep(0.07, 0.12, edge)) + 0.55 * smoothstep(0.05, 0.0, abs(edge - 0.33 - 0.06 * sin(TIME * 1.1 + n * 9.0)) - 0.012);
	c = mix(c, vec3(0.86, 0.95, 0.90), clamp(foam + ripple * 0.6, 0.0, 0.9));
	ALBEDO = c; ALPHA = clamp(smoothstep(0.0, 0.5, deep) * 0.45 + 0.5 + foam * 0.3, 0.0, 0.97) * smoothstep(0.0, 0.03, deep);
}
