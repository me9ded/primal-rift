shader_type canvas_item;

// Battle transition: diagonal blue and gold bands sweep across the screen.
// progress 0 = fully covered, 1 = fully revealed.
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec4 color_a : source_color = vec4(0.05, 0.16, 0.45, 1.0);
uniform vec4 color_b : source_color = vec4(1.0, 0.78, 0.18, 1.0);
uniform float bands = 7.0;

void fragment() {
	vec2 uv = UV;
	float diag = uv.x * 0.75 + uv.y * 0.25;
	float band = floor(uv.y * bands);
	float delay = mod(band * 0.37, 1.0) * 0.25;
	float edge = progress * 1.6 - 0.3 - delay;
	float covered = step(edge, diag);
	float trim = step(edge - 0.035, diag) * (1.0 - covered);
	vec3 c = mix(color_a.rgb, color_a.rgb * 1.4, step(0.5, fract(uv.y * bands)));
	COLOR = vec4(mix(c, color_b.rgb, trim), max(covered, trim));
}
