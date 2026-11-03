shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// Cel shading for forged environment props (tools/forge/props.py). Base
// colour is sRGB vertex colour; vertex alpha is the wind-sway weight.
uniform vec3 shadow_tint : source_color = vec3(0.6, 0.62, 0.92);
uniform float shadow_floor = 0.58;
uniform float band_softness = 0.08;
uniform float sway = 0.0;
uniform float sway_speed = 1.4;
uniform float saturation = 1.05;
// Contact shading: props darken towards the ground (y = 0) so rocks, trunks
// and grass sit in the terrain instead of looking pasted on.
uniform float contact_height = 0.55;
uniform float contact_dark = 0.6;

varying vec4 vcol;
varying float world_y;

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void vertex() {
	vcol = COLOR;
	if (sway > 0.0) {
		vec3 wp = MODEL_MATRIX[3].xyz;
		float t = TIME * sway_speed + wp.x * 0.31 + wp.z * 0.23;
		float w = COLOR.a * COLOR.a * sway;
		VERTEX.x += (sin(t) + 0.35 * sin(t * 2.7 + VERTEX.y * 2.0)) * w;
		VERTEX.z += cos(t * 0.83 + 1.3) * w * 0.6;
	}
	world_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	vec3 base = to_linear(vcol.rgb);
	float l = dot(base, vec3(0.299, 0.587, 0.114));
	float contact = mix(contact_dark, 1.0, smoothstep(0.0, contact_height, world_y));
	ALBEDO = max(mix(vec3(l), base, saturation), vec3(0.0)) * contact;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	if (!LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * smoothstep(0.0, 0.08, ndl) / PI;
	} else {
		float lit = smoothstep(0.0, band_softness, ndl) * smoothstep(0.3, 0.6, ATTENUATION);
		DIFFUSE_LIGHT += LIGHT_COLOR * mix(shadow_tint * shadow_floor, vec3(1.0), lit) / PI;
	}
}
