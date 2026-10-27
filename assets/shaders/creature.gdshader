shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// Anime cel shading for creatures and characters. Base colour comes from
// sRGB vertex colours (alpha = emissive mask). One hard light band with a
// tinted shadow, a hard specular highlight and a lit-side rim light.
uniform vec3 shadow_tint : source_color = vec3(0.74, 0.6, 0.86);
uniform float shadow_floor = 0.58;
uniform float band_softness = 0.05;
uniform float spec_size = 0.018;
uniform float spec_strength = 0.06;
uniform vec4 rim_color : source_color = vec4(1.0, 0.95, 0.85, 1.0);
uniform float rim_strength = 0.35;
uniform vec4 glow_color : source_color = vec4(1.0, 0.5, 0.15, 1.0);
uniform float glow_strength = 0.0;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float saturation = 1.08;
// < 1 softens cast shadows on the model (keeps faces readable under hats and hair)
uniform float shadow_receive = 1.0;
uniform bool use_vertex_color = true;
uniform vec4 albedo : source_color = vec4(1.0);

varying vec4 vcol;

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void vertex() {
	vcol = COLOR;
}

void fragment() {
	vec3 base = use_vertex_color ? to_linear(vcol.rgb) : albedo.rgb;
	float l = dot(base, vec3(0.299, 0.587, 0.114));
	base = max(mix(vec3(l), base, saturation), vec3(0.0));
	ALBEDO = mix(base, flash_color.rgb, flash);
	float pulse = 0.82 + 0.18 * sin(TIME * 3.4);
	float mask = use_vertex_color ? vcol.a : 0.0;
	EMISSION = glow_color.rgb * mask * glow_strength * pulse + flash_color.rgb * flash * 0.6;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	if (!LIGHT_IS_DIRECTIONAL) {
		// point lights (VFX flashes, beacons): plain falloff, no cel floor
		DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * smoothstep(0.0, band_softness, ndl) / PI;
	} else {
		float lit = smoothstep(0.0, band_softness, ndl) * mix(1.0, smoothstep(0.35, 0.6, ATTENUATION), shadow_receive);
		vec3 shade = mix(shadow_tint * shadow_floor, vec3(1.0), lit);
		DIFFUSE_LIGHT += LIGHT_COLOR * shade / PI;
		vec3 hv = normalize(LIGHT + VIEW);
		float s = smoothstep(1.0 - spec_size, 1.0 - spec_size + 0.012, dot(NORMAL, hv)) * lit;
		float fres = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float rim = smoothstep(0.84, 0.88, fres) * smoothstep(-0.1, 0.35, ndl);
		SPECULAR_LIGHT += LIGHT_COLOR * (s * spec_strength + rim * rim_strength * rim_color.rgb * 0.5) / PI;
	}
}
