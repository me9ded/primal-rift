shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// Cel-shaded smoke/dust puff: a lumpy disc with a lit upper-left side.
uniform vec4 tint : source_color = vec4(1.0);

void vertex() {
	mat4 m = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = VIEW_MATRIX * m * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float a = atan(p.y, p.x);
	float edge = 0.82 + 0.1 * sin(a * 5.0) + 0.05 * sin(a * 9.0 + 1.3);
	float r = length(p);
	float disc = 1.0 - smoothstep(edge - 0.04, edge, r);
	float lit = step(0.0, dot(normalize(p + vec2(0.0001)), vec2(-0.6, -0.8)) + 0.25 - r * 0.3);
	vec3 c = COLOR.rgb * tint.rgb * mix(0.78, 1.08, lit);
	ALBEDO = c;
	ALPHA = disc * COLOR.a * tint.a;
}
