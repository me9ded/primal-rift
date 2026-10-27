shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// Carved stone battle platform: concentric rings of worn flagstones, moss
// creeping in at the rim, an inlaid rune circle that lights up in the colour of the
// element being used, and a weathered side wall.
uniform vec3 stone_a : source_color = vec3(0.78, 0.72, 0.6);
uniform vec3 stone_b : source_color = vec3(0.68, 0.63, 0.53);
uniform vec3 grout : source_color = vec3(0.36, 0.38, 0.3);
uniform vec3 moss : source_color = vec3(0.36, 0.62, 0.25);
uniform vec3 rune_color : source_color = vec3(0.5, 0.9, 1.0);
uniform float rune_energy = 1.6;
uniform vec3 shadow_tint : source_color = vec3(0.72, 0.68, 0.86);
uniform float shadow_floor = 0.6;
uniform float radius = 8.6;

varying vec3 wpos;
varying vec3 lpos;
varying vec3 wnrm;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	lpos = VERTEX;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 p = lpos.xz;
	float r = length(p);
	float a = atan(p.y, p.x) / 6.2831853 + 0.5;
	vec3 col;
	float emit = 0.0;
	if (wnrm.y > 0.5) {
		// ring index and segment
		float rn = r / radius;
		float ring = floor(rn * 5.0);
		float fr = fract(rn * 5.0);
		float segs = 6.0 + ring * 6.0;
		float sa = a * segs + ring * 0.37;
		float fs = fract(sa);
		float seg = floor(sa);
		float h = hash(vec2(ring, seg));
		col = mix(stone_a, stone_b, h * h);
		col *= 0.84 + 0.16 * noise(p * 2.3) + 0.08 * h;
		// grout lines
		float gw = 0.03;
		float edge_r = min(fr, 1.0 - fr) * radius / 5.0;
		float edge_a = min(fs, 1.0 - fs) * 6.2831853 * r / segs;
		float g = 1.0 - smoothstep(gw * 0.6, gw, min(edge_r, edge_a));
		if (r < radius * 0.2) {
			g = 0.0;
		}
		col = mix(col, grout, g);
		// worn bevel highlight along tile edges
		col *= 1.0 + 0.1 * (1.0 - smoothstep(gw, gw * 2.5, min(edge_r, edge_a))) * (1.0 - g);
		// moss creeping in from the rim
		float mm = smoothstep(0.78, 0.98, rn) * smoothstep(0.5, 0.75, noise(p * 0.9 + 3.0));
		col = mix(col, moss, mm * 0.8);
		// inlaid rune circles
		float c1 = 1.0 - smoothstep(0.03, 0.06, abs(r - radius * 0.2));
		float c2 = 1.0 - smoothstep(0.025, 0.05, abs(r - radius * 0.92));
		float ticks = step(0.86, fract(a * 24.0)) * (1.0 - smoothstep(0.1, 0.16, abs(r - radius * 0.86)));
		float star = (1.0 - smoothstep(0.03, 0.06, abs(fract(a * 6.0) - 0.5) * r)) * step(r, radius * 0.2);
		emit = max(max(c1, c2), max(ticks, star));
		col = mix(col, rune_color * 0.6, emit);
	} else {
		// side wall: stacked blocks
		float band = floor((lpos.y + 1.0) * 5.0);
		float blk = floor(a * 64.0 + band * 0.5);
		col = mix(stone_b, stone_a, hash(vec2(band, blk))) * 0.85;
		float seam = 1.0 - smoothstep(0.02, 0.05, min(fract(a * 64.0 + band * 0.5), 1.0 - fract(a * 64.0 + band * 0.5)) * 6.28 * r / 64.0);
		col = mix(col, grout, seam * 0.8);
	}
	ALBEDO = col;
	EMISSION = rune_color * emit * rune_energy;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	if (!LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * smoothstep(0.0, 0.08, ndl) / PI;
	} else {
		float lit = smoothstep(0.0, 0.08, ndl) * smoothstep(0.3, 0.6, ATTENUATION);
		DIFFUSE_LIGHT += LIGHT_COLOR * mix(shadow_tint * shadow_floor, vec3(1.0), lit) / PI;
	}
}
