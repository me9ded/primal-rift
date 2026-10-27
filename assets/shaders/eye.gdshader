shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// Anime eye drawn analytically: sclera, gradient iris with a dark rim,
// slit pupil, two highlights and a lash line. UV is the eye-plane
// coordinate (-1..1) facing the gaze; the back of the ball is UV (2, 2).
// Iris colour comes from the vertex colour.
uniform float pupil_width = 0.17;
uniform float iris_radius = 0.66;
uniform bool round_pupil = false;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0);

varying vec4 vcol;

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void vertex() {
	vcol = COLOR;
}

void fragment() {
	vec2 uv = UV;
	float r = length(uv);
	vec3 iris = to_linear(vcol.rgb);
	vec3 c = vec3(0.98, 0.96, 0.9);
	float in_iris = 1.0 - smoothstep(iris_radius - 0.025, iris_radius, r);
	float rim = smoothstep(iris_radius + 0.07, iris_radius + 0.03, r);
	c = mix(c, iris * 0.18, rim);
	vec3 grad = mix(iris * 1.35 + vec3(0.06), iris * 0.38, smoothstep(-0.55, 0.5, uv.y));
	c = mix(c, grad, in_iris);
	float pupil;
	if (round_pupil) {
		pupil = 1.0 - smoothstep(0.3, 0.33, r);
	} else {
		float yy = clamp(uv.y / 0.58, -1.0, 1.0);
		float w = pupil_width * sqrt(max(1.0 - yy * yy, 0.0)) + 0.002;
		pupil = (1.0 - smoothstep(w * 0.85, w, abs(uv.x))) * step(abs(uv.y), 0.58);
	}
	c = mix(c, vec3(0.015, 0.01, 0.02), pupil * in_iris);
	float h1 = 1.0 - smoothstep(0.15, 0.17, length(uv - vec2(-0.24, 0.3)));
	float h2 = 1.0 - smoothstep(0.065, 0.085, length(uv - vec2(0.22, -0.24)));
	c = mix(c, vec3(1.0), max(h1, h2 * 0.9));
	float lash = smoothstep(0.7, 0.76, uv.y) + smoothstep(0.86, 0.9, r) * step(0.0, uv.y);
	c = mix(c, vec3(0.04, 0.02, 0.05), clamp(lash, 0.0, 1.0));
	if (r > 1.5) {
		c = vec3(0.05);
	}
	ALBEDO = mix(c, flash_color.rgb, flash);
	EMISSION = mix(c * 0.35, flash_color.rgb * 0.6, flash);
	ROUGHNESS = 0.3;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	// point lights (VFX flashes, beacons) fall off normally; only the sun is cel-banded
	float a = LIGHT_IS_DIRECTIONAL ? 1.0 : ATTENUATION;
	DIFFUSE_LIGHT += LIGHT_COLOR * a * mix(0.55, 1.0, smoothstep(-0.2, 0.1, ndl)) / PI;
}
