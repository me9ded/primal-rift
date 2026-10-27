shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// Additive anime effect sprites. Billboarded quads (particles or one-shot
// meshes) drawn as a soft orb, a spiky starburst, a ring, a speed streak,
// a flame tongue or a four-point sparkle. Colour comes from the particle
// colour ramp (COLOR) times `tint`.
uniform int shape = 0;  // 0 orb, 1 starburst, 2 ring, 3 streak, 4 flame, 5 sparkle
uniform bool billboard = true;
uniform bool keep_y = false;  // billboard around Y only (pillars, flames)
uniform vec4 tint : source_color = vec4(1.0);
uniform float energy = 1.6;
uniform float ring_width = 0.12;
uniform float seed = 0.0;

void vertex() {
	if (billboard) {
		mat4 m = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
		if (keep_y) {
			vec3 x = normalize(vec3(INV_VIEW_MATRIX[0].x, 0.0, INV_VIEW_MATRIX[0].z));
			m = mat4(vec4(x, 0.0), vec4(0.0, 1.0, 0.0, 0.0), vec4(cross(x, vec3(0.0, 1.0, 0.0)), 0.0), MODEL_MATRIX[3]);
		}
		MODELVIEW_MATRIX = VIEW_MATRIX * m * mat4(
			vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
			vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
			vec4(0.0, 0.0, 0.0, 1.0));
	}
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	float m = 0.0;
	if (shape == 0) {
		m = pow(1.0 - smoothstep(0.0, 1.0, r), 2.0) + (1.0 - smoothstep(0.15, 0.35, r)) * 0.8;
	} else if (shape == 1) {
		float spikes = 0.3 + 0.7 * pow(abs(cos(a * 4.0 + seed)), 10.0) + 0.35 * pow(abs(cos(a * 7.0 + seed * 3.0)), 18.0);
		m = (1.0 - smoothstep(spikes * 0.85, spikes, r)) + (1.0 - smoothstep(0.1, 0.3, r)) * 1.5;
	} else if (shape == 2) {
		m = 1.0 - smoothstep(0.0, ring_width, abs(r - (1.0 - ring_width)));
	} else if (shape == 3) {
		m = (1.0 - smoothstep(0.0, 1.0, abs(p.x) * 3.0)) * (1.0 - smoothstep(0.4, 1.0, abs(p.y)));
	} else if (shape == 4) {
		float w = (1.0 - UV.y) * 0.9 + 0.1;
		float wob = sin(UV.y * 9.0 + TIME * 14.0 + seed * 6.0) * 0.12 * (1.0 - UV.y);
		float d = abs(p.x + wob) / max(w * (1.0 - pow(1.0 - UV.y, 3.0)), 0.001);
		m = 1.0 - smoothstep(0.7, 1.0, d);
		m *= smoothstep(0.0, 0.15, UV.y);
		m += (1.0 - smoothstep(0.0, 0.4, d)) * 0.7 * smoothstep(0.4, 1.0, UV.y);
	} else {
		float cross_shape = max(1.0 - smoothstep(0.0, 0.12, abs(p.x)) , 1.0 - smoothstep(0.0, 0.12, abs(p.y)));
		m = cross_shape * (1.0 - smoothstep(0.2, 1.0, r)) + (1.0 - smoothstep(0.0, 0.25, r));
	}
	vec3 c = COLOR.rgb * tint.rgb;
	ALBEDO = c * energy * m * COLOR.a * tint.a;
}
