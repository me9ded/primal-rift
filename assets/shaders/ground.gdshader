shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// Stylised terrain: two-tone noise patches plus darker paths near the centre line.
uniform vec4 color_a : source_color = vec4(0.36, 0.6, 0.28, 1.0);
uniform vec4 color_b : source_color = vec4(0.28, 0.5, 0.24, 1.0);
uniform vec4 color_path : source_color = vec4(0.62, 0.52, 0.36, 1.0);
uniform float scale = 0.08;
uniform float path_width = 3.0;
uniform vec3 shadow_tint : source_color = vec3(0.6, 0.62, 0.92);
uniform float shadow_floor = 0.6;

varying vec3 wpos;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	float n = noise(wpos.xz * scale) * 0.6 + noise(wpos.xz * scale * 3.1) * 0.4;
	vec3 c = mix(color_a.rgb, color_b.rgb, smoothstep(0.4, 0.62, n));
	float wobble = (noise(vec2(wpos.z * 0.05, 3.0)) - 0.5) * 10.0;
	float path = 1.0 - smoothstep(path_width * 0.6, path_width, abs(wpos.x - wobble));
	c = mix(c, color_path.rgb, path * 0.85);
	ALBEDO = c;
	ROUGHNESS = 0.95;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	if (!LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * smoothstep(0.0, 0.08, ndl) / PI;
	} else {
		float lit = smoothstep(0.0, 0.08, ndl) * smoothstep(0.3, 0.6, ATTENUATION);
		DIFFUSE_LIGHT += LIGHT_COLOR * mix(shadow_tint * shadow_floor, vec3(1.0), lit) / PI;
	}
}
