shader_type spatial;
render_mode diffuse_toon, specular_schlick_ggx;

// Stylised creature material: toon diffuse, belly countershading by world
// normal, rim light, optional emissive glow and a hit-flash channel.
uniform vec4 albedo : source_color = vec4(0.8, 0.4, 0.2, 1.0);
uniform vec4 belly : source_color = vec4(0.95, 0.85, 0.65, 1.0);
uniform float belly_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec4 rim_color : source_color = vec4(1.0, 0.93, 0.8, 1.0);
uniform float rim_strength = 0.35;
uniform vec4 glow_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float glow_strength = 0.0;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float roughness_value = 0.7;

varying float world_ny;

void vertex() {
	world_ny = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz).y;
}

void fragment() {
	float b = smoothstep(0.15, -0.55, world_ny) * belly_amount;
	vec3 base = mix(albedo.rgb, belly.rgb, b);
	base = mix(base, flash_color.rgb, flash);
	ALBEDO = base;
	ROUGHNESS = roughness_value;
	SPECULAR = 0.35;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	float pulse = 0.85 + 0.15 * sin(TIME * 3.0);
	EMISSION = rim_color.rgb * fres * rim_strength + glow_color.rgb * glow_strength * pulse + flash_color.rgb * flash * 0.7;
}
