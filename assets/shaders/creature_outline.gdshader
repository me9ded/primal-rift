shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque, shadows_disabled;

// Thin inverted-hull outline tinted from the surface colour (never pure black).
uniform float thickness = 0.012;
uniform float darken = 0.28;
uniform vec3 tint : source_color = vec3(0.22, 0.08, 0.2);
uniform bool use_vertex_color = true;
uniform vec4 albedo : source_color = vec4(0.5, 0.5, 0.5, 1.0);

varying vec3 col;

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void vertex() {
	col = use_vertex_color ? COLOR.rgb : albedo.rgb;
	VERTEX += NORMAL * thickness;
}

void fragment() {
	ALBEDO = mix(to_linear(col) * darken, tint * 0.25, 0.35);
}
