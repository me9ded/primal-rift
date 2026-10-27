shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque;

// Inverted-hull outline used as a next_pass on creature materials.
uniform vec4 outline_color : source_color = vec4(0.07, 0.05, 0.09, 1.0);
uniform float thickness = 0.016;

void vertex() {
	VERTEX += NORMAL * thickness;
}

void fragment() {
	ALBEDO = outline_color.rgb;
}
