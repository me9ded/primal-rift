shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

// Swirling rift / gate surface.
uniform vec4 color : source_color = vec4(0.7, 0.35, 1.0, 1.0);
uniform float intensity = 1.2;

void fragment() {
	vec2 uv = UV - 0.5;
	float r = length(uv) * 2.0;
	float a = atan(uv.y, uv.x);
	float swirl = sin(a * 5.0 + r * 9.0 - TIME * 2.5) * 0.5 + 0.5;
	float mask = smoothstep(1.0, 0.6, r);
	ALBEDO = color.rgb * (0.4 + swirl * 0.8) * intensity;
	ALPHA = mask * (0.45 + swirl * 0.4);
}
