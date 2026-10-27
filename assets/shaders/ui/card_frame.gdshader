shader_type canvas_item;

// Animated selection frame: a gold border with a bright light running
// around the perimeter, used for the focused card and buttons.
uniform vec4 frame_color : source_color = vec4(1.0, 0.82, 0.2, 1.0);
uniform vec4 glint_color : source_color = vec4(1.0, 1.0, 0.92, 1.0);
uniform float thickness = 4.0;
uniform float radius = 12.0;
uniform vec2 rect_size = vec2(150.0, 220.0);
uniform float speed = 0.6;

float rbox(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 p = (UV - 0.5) * rect_size;
	float d = rbox(p, rect_size * 0.5 - 1.0, radius);
	float ring = 1.0 - smoothstep(0.0, 1.2, abs(d + thickness * 0.5) - thickness * 0.5);
	float glow = exp(-max(-d, 0.0) / 6.0) * step(d, 0.0) * 0.35;
	float a = atan(p.y * rect_size.x / rect_size.y, p.x) / 6.2831853 + 0.5;
	float run = fract(a - TIME * speed);
	float glint = smoothstep(0.86, 1.0, run) + smoothstep(0.36, 0.5, run) * (1.0 - step(0.5, run));
	vec3 c = mix(frame_color.rgb, glint_color.rgb, glint);
	COLOR = vec4(c, max(ring, glow * (0.6 + 0.4 * sin(TIME * 5.0))) * frame_color.a);
}
