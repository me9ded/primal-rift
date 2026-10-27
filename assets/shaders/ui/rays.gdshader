shader_type canvas_item;

// Rotating sunburst behind victory / defeat titles.
uniform vec4 color_a : source_color = vec4(1.0, 0.82, 0.2, 0.55);
uniform vec4 color_b : source_color = vec4(0.1, 0.3, 0.8, 0.0);
uniform float count = 18.0;
uniform float speed = 0.15;

void fragment() {
	vec2 p = UV - 0.5;
	float a = atan(p.y, p.x) + TIME * speed;
	float r = length(p) * 2.0;
	float ray = smoothstep(-0.1, 0.1, sin(a * count));
	float fade = 1.0 - smoothstep(0.15, 1.0, r);
	vec4 c = mix(color_b, color_a, ray);
	COLOR = vec4(c.rgb, c.a * fade);
}
