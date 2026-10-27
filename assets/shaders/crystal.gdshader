shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// Faceted rift crystal (props.py crystal_cluster): flat facets, cel light,
// tinted by `tint`, with an inner glow that brightens at grazing angles and
// toward the tips (vertex colour value = height along the crystal).
uniform vec4 tint : source_color = vec4(0.5, 0.9, 1.0, 1.0);
uniform float glow = 1.0;
uniform vec3 shadow_tint : source_color = vec3(0.6, 0.62, 0.92);

varying vec4 vcol;
varying float phase;

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void vertex() {
	vcol = COLOR;
	vec3 wp = MODEL_MATRIX[3].xyz;
	phase = wp.x * 0.7 + wp.z * 0.4;
}

void fragment() {
	float v = vcol.r;
	vec3 base = tint.rgb * mix(0.5, 1.2, v);
	ALBEDO = mix(base, vec3(1.0), smoothstep(0.92, 1.0, v) * 0.6);
	float fres = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float pulse = 0.8 + 0.2 * sin(TIME * 2.2 + phase);
	EMISSION = tint.rgb * glow * pulse * (0.25 + 0.55 * fres * fres + 0.4 * smoothstep(0.85, 1.0, v));
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	if (!LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * smoothstep(0.0, 0.08, ndl) / PI;
	} else {
		float lit = smoothstep(0.0, 0.05, ndl) * smoothstep(0.3, 0.6, ATTENUATION);
		DIFFUSE_LIGHT += LIGHT_COLOR * mix(shadow_tint * 0.62, vec3(1.0), lit) / PI;
	}
}
