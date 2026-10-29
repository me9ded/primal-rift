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
uniform vec4 flash_color : source_color = vec4(1.0, 0.86, 0.68, 1.0);
uniform float saturation = 1.08;
// < 1 softens cast shadows on the model (keeps faces readable under hats and hair)
uniform float shadow_receive = 1.0;
uniform bool use_vertex_color = true;
uniform vec4 albedo : source_color = vec4(1.0);
// Textured models (tools/blender/remake_dino.py): albedo rgb with the glow
// mask in alpha, plus a tangent-space normal map. Off for forged models.
uniform bool use_textures = false;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float normal_depth = 1.0;

varying vec4 vcol;

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void vertex() {
	vcol = COLOR;
}

void fragment() {
	vec4 tex = use_textures ? texture(albedo_tex, UV) : vec4(0.0);
	vec3 base = use_textures ? tex.rgb : (use_vertex_color ? to_linear(vcol.rgb) : albedo.rgb);
	float l = dot(base, vec3(0.299, 0.587, 0.114));
	base = max(mix(vec3(l), base, saturation), vec3(0.0));
	ALBEDO = mix(base, flash_color.rgb, flash * 0.16);
	float pulse = 0.82 + 0.18 * sin(TIME * 3.4);
	float mask = use_textures ? tex.a : (use_vertex_color ? vcol.a : 0.0);
	if (use_textures) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_depth;
	}
	EMISSION = glow_color.rgb * mask * glow_strength * pulse + flash_color.rgb * flash * 0.02;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	if (!LIGHT_IS_DIRECTIONAL) {
		// point lights (VFX flashes, beacons): plain falloff, no cel floor
		DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * smoothstep(0.0, band_softness, ndl) / PI;
	} else {
		// Three painted value planes preserve the original cel identity while
		// separating form under the restrained mobile key light.
		float shadow_band = smoothstep(-0.18, 0.035, ndl);
		float highlight_band = smoothstep(0.28, 0.48, ndl);
		float shadow_attenuation = mix(1.0, smoothstep(0.35, 0.6, ATTENUATION), shadow_receive);
		vec3 shadow_plane = shadow_tint * shadow_floor;
		vec3 middle_plane = vec3(0.82, 0.84, 0.9);
		vec3 shade = mix(shadow_plane, middle_plane, shadow_band);
		shade = mix(shadow_plane, shade, shadow_attenuation);
		shade = mix(shade, vec3(1.0), highlight_band * shadow_attenuation);
		DIFFUSE_LIGHT += LIGHT_COLOR * shade / PI;
		vec3 hv = normalize(LIGHT + VIEW);
		float s = smoothstep(1.0 - spec_size, 1.0 - spec_size + 0.012, dot(NORMAL, hv)) * shadow_band;
		float fres = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float rim = smoothstep(0.82, 0.9, fres) * smoothstep(-0.1, 0.35, ndl);
		SPECULAR_LIGHT += LIGHT_COLOR * (s * spec_strength + rim * rim_strength * rim_color.rgb * 0.42) / PI;
	}
}
