shader_type spatial;
// Painted ground. Control maps hold one texel per tile and are warped by noise so borders look hand made.
uniform sampler2D tint : source_color, filter_linear, repeat_disable;
uniform sampler2D ctrl : filter_linear, repeat_disable; // r road, g plaza, b water, a rock
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D cobble : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 origin;
varying vec3 w;
void vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = w.xz;
	vec3 big = texture(noise_tex, p * 0.017).rgb, mid = texture(noise_tex, p * 0.09).rgb, fine = texture(noise_tex, p * 0.37).rgb;
	vec2 uv = (p - origin + 2.0 + (mid.rg - 0.5) * 1.3 + (fine.rg - 0.5) * 0.35) / 20.0;
	vec3 g = texture(tint, uv).rgb;
	vec4 c = texture(ctrl, uv);
	// grass or sand: broad warm and cool patches, then brush strokes
	vec3 base = mix(g * vec3(0.70, 0.82, 0.92), g * vec3(1.22, 1.13, 0.80), smoothstep(0.2, 0.85, big.r * 0.6 + mid.r * 0.4));
	base *= 0.84 + 0.32 * smoothstep(0.25, 0.8, fine.b);
	base = mix(base, base * vec3(1.25, 1.2, 0.95), smoothstep(0.80, 0.92, texture(noise_tex, p * 0.8).g) * 0.5);
	// trodden earth
	vec3 earth = mix(vec3(0.50, 0.31, 0.17), vec3(0.68, 0.47, 0.27), smoothstep(0.15, 0.9, mid.g * 0.5 + fine.r * 0.5));
	float peb = smoothstep(0.86, 0.93, texture(noise_tex, p * 0.61).g);
	earth = mix(earth, vec3(0.82, 0.72, 0.56), peb * 0.7);
	float road = smoothstep(0.38, 0.62, c.r + c.g * 0.8 + (fine.g - 0.5) * 0.45);
	base = mix(base, base * vec3(0.95, 0.80, 0.62), smoothstep(0.12, 0.5, c.r + c.g + (mid.g - 0.5) * 0.3) * 0.7);
	base = mix(base, earth, road);
	// cobbles, worn away towards the edge
	vec2 q = vec2(p.x + p.y, p.y - p.x) * 0.064;
	vec4 k = texture(cobble, q);
	float lit = k.r - texture(cobble, q + vec2(0.006, 0.0025)).r;
	vec3 stone = mix(vec3(0.42, 0.36, 0.31), vec3(0.78, 0.66, 0.45), k.g) * (0.86 + 0.25 * k.b) * (1.0 + clamp(lit, -0.6, 0.6) * 0.5);
	stone = mix(stone, stone * vec3(0.78, 0.92, 0.62), smoothstep(0.55, 0.85, mid.r) * 0.6);
	float keep = smoothstep(0.42, 0.62, c.g + c.r * 0.32 + (k.g - 0.5) * 0.5 + (mid.b - 0.5) * 0.3);
	base = mix(base, stone, keep * smoothstep(0.10, 0.24, k.r));
	base = mix(base, base * 0.62, keep * (1.0 - smoothstep(0.05, 0.22, k.r)));
	base = mix(base, base * vec3(0.72, 0.66, 0.62), smoothstep(0.2, 0.8, c.a) * 0.8);
	// beach down to a dark lake bed
	vec3 sand = mix(vec3(0.72, 0.55, 0.34), vec3(0.93, 0.80, 0.55), fine.r);
	base = mix(base, sand, smoothstep(-0.05, -0.17, w.y + (fine.g - 0.5) * 0.10));
	base = mix(base, vec3(0.06, 0.22, 0.27), smoothstep(-0.35, -0.95, w.y));
	ALBEDO = base; ROUGHNESS = 1.0; SPECULAR = 0.0;
}
