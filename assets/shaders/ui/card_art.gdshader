shader_type canvas_item;

// Procedural card illustration: an elemental motif (flame tongues, waves,
// leaves, a lightning bolt, crystal shards, a snowflake or a starburst) over
// a radial glow, with an anime action overlay per attack category.
// element: 0 none, 1 flame, 2 tide, 3 nature, 4 thunder, 5 stone, 6 frost
// category: 0 power (impact burst), 1 speed (speed lines), 2 technique (spiral), 3 guard (hex shield)
uniform int element = 1;
uniform int category = 0;
uniform vec4 color_a : source_color = vec4(1.0, 0.8, 0.3, 1.0);
uniform vec4 color_b : source_color = vec4(0.8, 0.2, 0.1, 1.0);
uniform vec4 accent : source_color = vec4(1.0, 0.3, 0.2, 1.0);
uniform float seed = 0.0;
uniform float aspect = 1.6;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * noise(p);
		p *= 2.1;
		a *= 0.5;
	}
	return v;
}
float seg(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}

void fragment() {
	vec2 uv = UV;
	vec2 p = (uv - 0.5) * vec2(aspect, 1.0);
	float r = length(p);
	float ang = atan(p.y, p.x);
	float t = TIME * 0.6 + seed * 13.0;
	vec3 bg_dark = color_b.rgb * 0.35;
	vec3 col = mix(color_a.rgb * 0.9, bg_dark, smoothstep(0.0, 0.75, r));
	float m = 0.0;
	if (element == 1) {
		vec2 q = vec2(p.x * 3.0, p.y * 2.0 + t * 1.6);
		float f = fbm(q + seed);
		float shape = (uv.y - 0.3) * 1.5 + f * 0.9 - abs(p.x) * 0.8;
		m = smoothstep(0.35, 0.37, shape);
		float core = smoothstep(0.62, 0.64, shape);
		col = mix(col, color_b.rgb, m);
		col = mix(col, color_a.rgb, core);
		col = mix(col, vec3(1.0, 0.97, 0.8), smoothstep(0.85, 0.87, shape));
	} else if (element == 2) {
		for (int i = 0; i < 4; i++) {
			float fi = float(i);
			float y = 0.15 + fi * 0.2 + sin(p.x * 7.0 + t * 1.4 + fi * 1.7 + seed) * 0.05;
			float band = smoothstep(y, y + 0.012, uv.y);
			col = mix(col, mix(color_a.rgb, color_b.rgb, fi / 3.0), band * 0.75);
			float foam = 1.0 - smoothstep(0.0, 0.018, abs(uv.y - y));
			col = mix(col, vec3(0.95, 1.0, 1.0), foam * 0.9);
		}
	} else if (element == 3) {
		for (int i = 0; i < 6; i++) {
			float fi = float(i);
			float a = fi * 1.047 + t * 0.15 + seed;
			vec2 c = vec2(cos(a), sin(a)) * 0.28;
			vec2 d = p - c;
			float ca = cos(a + 0.8);
			float sa = sin(a + 0.8);
			d = vec2(ca * d.x + sa * d.y, -sa * d.x + ca * d.y);
			float leaf = length(vec2(d.x * 0.55, d.y * 1.6)) - 0.12 + 0.05 * abs(d.x) * 4.0;
			float lm = 1.0 - smoothstep(0.0, 0.01, leaf);
			col = mix(col, mix(color_b.rgb, color_a.rgb, 0.5 + 0.5 * sign(d.y)), lm);
			col = mix(col, color_b.rgb * 0.6, lm * (1.0 - smoothstep(0.004, 0.01, abs(d.y))));
		}
	} else if (element == 4) {
		vec2 b0 = vec2(0.08, -0.48);
		vec2 b1 = vec2(-0.1, -0.05);
		vec2 b2 = vec2(0.1, 0.0);
		vec2 b3 = vec2(-0.08, 0.48);
		float d = min(min(seg(p, b0, b1), seg(p, b1, b2)), seg(p, b2, b3));
		float flick = 0.75 + 0.25 * step(0.5, fract(t * 3.0));
		col = mix(col, color_b.rgb, (1.0 - smoothstep(0.03, 0.08, d)) * 0.7);
		col = mix(col, color_a.rgb, 1.0 - smoothstep(0.018, 0.03, d));
		col = mix(col, vec3(1.0), (1.0 - smoothstep(0.004, 0.012, d)) * flick);
		float sparks = step(0.93, hash(floor(vec2(ang * 6.0, r * 8.0 - t * 2.0)))) * smoothstep(0.2, 0.5, r);
		col = mix(col, color_a.rgb, sparks);
	} else if (element == 5) {
		vec2 g = p * 4.0 + seed;
		vec2 cell = floor(g);
		float best = 9.0;
		float second = 9.0;
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				vec2 o = cell + vec2(float(x), float(y));
				vec2 c = o + vec2(hash(o), hash(o + 7.0));
				float dd = length(g - c);
				if (dd < best) { second = best; best = dd; } else if (dd < second) { second = dd; }
			}
		}
		float edge = second - best;
		float shard = smoothstep(0.0, 0.5, edge);
		col = mix(color_b.rgb * 0.8, color_a.rgb, shard) * (0.75 + 0.35 * hash(floor(g)));
		col = mix(col, vec3(1.0, 0.95, 0.85), 1.0 - smoothstep(0.02, 0.05, edge));
		col = mix(col, bg_dark, smoothstep(0.35, 0.8, r));
	} else if (element == 6) {
		float a6 = mod(ang + 0.2 * sin(t * 0.3), 1.0472) - 0.5236;
		vec2 q = vec2(cos(a6), sin(a6)) * r;
		float arm = abs(q.y);
		float branch = min(abs(q.y - (q.x - 0.18) * 0.7), abs(q.y + (q.x - 0.18) * 0.7));
		float d = min(arm, branch + step(q.x, 0.18) * 9.0);
		d = max(d, r - 0.42);
		float flake = 1.0 - smoothstep(0.012, 0.025, d);
		col = mix(col, color_a.rgb, smoothstep(0.03, 0.0, d - 0.03) * 0.5);
		col = mix(col, vec3(0.95, 1.0, 1.0), flake);
		col = mix(col, vec3(1.0), (1.0 - smoothstep(0.03, 0.05, r)));
	} else {
		float rays = smoothstep(0.4, 0.6, sin(ang * 12.0 + t));
		col = mix(col, color_a.rgb, rays * (1.0 - smoothstep(0.1, 0.8, r)) * 0.6);
	}
	// category overlay
	if (category == 0) {
		float burst = smoothstep(0.75, 1.0, sin(ang * 9.0 + seed * 5.0) * 0.5 + 0.5) * smoothstep(0.25, 0.6, r);
		col = mix(col, accent.rgb, burst * 0.45);
	} else if (category == 1) {
		float line = step(0.82, hash(vec2(floor(uv.y * 40.0), 3.0))) * step(fract(uv.x * 0.7 - t * 1.5 + hash(vec2(floor(uv.y * 40.0), 9.0))), 0.45);
		col = mix(col, vec3(1.0), line * 0.55);
	} else if (category == 2) {
		float sp = sin(ang * 3.0 + r * 18.0 - t * 2.0);
		col = mix(col, accent.rgb, smoothstep(0.92, 1.0, sp) * smoothstep(0.15, 0.5, r) * 0.5);
	} else {
		vec2 h = p * 6.0;
		vec2 hx = abs(fract(h + vec2(0.5 * floor(h.y), 0.0)) - 0.5);
		float hex = smoothstep(0.42, 0.46, max(hx.x, hx.y));
		col = mix(col, accent.rgb, hex * 0.35);
	}
	// vignette and a crisp inner border
	col *= 1.0 - 0.35 * smoothstep(0.45, 0.95, r);
	COLOR = vec4(col, 1.0);
}
