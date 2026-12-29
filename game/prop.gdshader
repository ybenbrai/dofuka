shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;
uniform float wind = 0.0;
uniform float see_through = 0.0; // opens a dithered window when this stands between camera and player
uniform float flash = 0.0;
uniform float dye = 0.0; // turns the hue of clothing; pale faces are left alone
uniform vec3 hero = vec3(0.0, -99.0, 0.0);
varying vec3 nv;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	float h = max(VERTEX.y - 0.04, 0.0);
	VERTEX.x += wind * h * (sin(TIME * 1.6 + o.x * 0.7 + o.z * 0.4) + 0.4 * sin(TIME * 4.3 + VERTEX.y * 3.0 + VERTEX.x * 4.0 + o.x));
	VERTEX.z += wind * h * 0.6 * sin(TIME * 1.9 + o.z * 0.6 + VERTEX.x * 2.0);
	nv = MODELVIEW_NORMAL_MATRIX * NORMAL; // leaves carry the normal of their whole canopy, so never flip it
}
void fragment() {
	if (see_through > 0.5 && !IN_SHADOW_PASS) {
		vec3 hv = (VIEW_MATRIX * vec4(hero, 1.0)).xyz;
		if (VERTEX.z > hv.z + 0.9) {
			float d = distance(VERTEX.xy / VERTEX.z * hv.z, hv.xy);
			vec2 f = mod(floor(FRAGCOORD.xy), 4.0);
			float b = fract(dot(f, vec2(0.5, 0.25)) + floor(f.y / 2.0) * 0.125 + floor(f.x / 2.0) * 0.0625);
			if (b > smoothstep(0.7, 1.9, d) - 0.03 && d < 1.9) discard;
		}
	}
	NORMAL = normalize(nv);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec3 col = COLOR.rgb;
	if (dye > 0.001) {
		vec3 s = pow(col, vec3(0.4545)); // hue turns look even in display space
		float hi = max(s.r, max(s.g, s.b)), sat = (hi - min(s.r, min(s.g, s.b))) / max(hi, 0.001), a = dye * 6.28318;
		vec3 k = vec3(0.57735);
		vec3 t = clamp(s * cos(a) + cross(k, s) * sin(a) + k * dot(k, s) * (1.0 - cos(a)), 0.0, 1.0);
		col = pow(mix(s, t, smoothstep(0.3, 0.5, sat)), vec3(2.2));
	}
	ALBEDO = col;
	EMISSION = col * rim * 0.22 + vec3(flash);
	ROUGHNESS = 0.6; SPECULAR = 0.0;
}
