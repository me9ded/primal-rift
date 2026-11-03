shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// Painted anime terrain. Large domain-warped colour patches, sunlit and
// shaded tones, brush-stroke detail that fades out with distance (no
// shimmer), a worn dirt path with a ragged rim and pebbles, sparse
// flower specks. `surface` picks the biome treatment:
//   0 grass (basin, station)  1 dry earth + sand ripples (mesa)
//   2 ash and basalt with ember-lit cracks (caldera)
uniform vec4 color_a : source_color = vec4(0.36, 0.6, 0.28, 1.0);
uniform vec4 color_b : source_color = vec4(0.28, 0.5, 0.24, 1.0);
uniform vec4 color_path : source_color = vec4(0.62, 0.52, 0.36, 1.0);
uniform vec4 speck_a : source_color = vec4(1.0, 0.95, 0.75, 1.0);
uniform vec4 speck_b : source_color = vec4(1.0, 0.55, 0.7, 1.0);
uniform vec4 ember : source_color = vec4(1.0, 0.45, 0.12, 1.0);
uniform int surface = 0;
uniform float scale = 0.08;
uniform float path_width = 3.0;
uniform float speck_density = 0.6;
uniform vec3 shadow_tint : source_color = vec3(0.6, 0.62, 0.92);
uniform float shadow_floor = 0.6;

varying vec3 wpos;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
vec2 hash2(vec2 p) { return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}
// `octaves` trades detail for cost: the very low-frequency warp and the
// smoothstep-thresholded mesa masks use 2-3, where the fine octaves were
// barely visible (measured with tools/ground_profile.gd).
float fbm_n(vec2 p, int octaves) {
	float v = 0.0; float a = 0.5;
	for (int i = 0; i < octaves; i++) { v += a * noise(p); p = p * 2.03 + vec2(17.1, 9.3); a *= 0.5; }
	return v;
}
float fbm(vec2 p) { return fbm_n(p, 4); }
// Distance to the nearest cell edge (cracks).
float voronoi_edge(vec2 p) {
	vec2 n = floor(p); vec2 f = fract(p);
	vec2 mg; vec2 mr; float md = 8.0;
	for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
		vec2 g = vec2(float(i), float(j));
		vec2 r = g + hash2(n + g) - f;
		float d = dot(r, r);
		if (d < md) { md = d; mr = r; mg = g; }
	}
	md = 8.0;
	for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
		vec2 g = mg + vec2(float(i), float(j));
		vec2 r = g + hash2(n + g) - f;
		if (dot(mr - r, mr - r) > 0.00001) md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
	}
	return md;
}
// Short painted strokes leaning along the wind; returns stroke coverage.
// A stroke reaches at most ~0.46 cell from its centre (len <= 0.9), so only
// the 2x2 cells on this side of the cell can touch the pixel.
float strokes(vec2 p, float density, float len) {
	vec2 q = p * density;
	vec2 c = floor(q);
	vec2 lo = c - step(fract(q), vec2(0.5));
	float best = 0.0;
	for (int j = 0; j <= 1; j++) for (int i = 0; i <= 1; i++) {
		vec2 g = lo + vec2(float(i), float(j));
		vec2 h = hash2(g);
		vec2 o = g + h;
		float ang = 0.6 + (h.x - 0.5) * 0.9;
		vec2 d = vec2(cos(ang), sin(ang));
		vec2 r = q - o;
		float along = dot(r, d);
		float across = dot(r, vec2(-d.y, d.x));
		float s = (1.0 - smoothstep(len * 0.35, len * 0.5, abs(along))) * (1.0 - smoothstep(0.035, 0.07, abs(across)));
		best = max(best, s * (0.5 + 0.5 * h.y));
	}
	return best;
}

void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	vec2 p = wpos.xz;
	// Fade fine detail with screen-space footprint so distant ground stays calm.
	float fw = length(fwidth(p));
	float near = 1.0 - smoothstep(0.04, 0.22, fw);
	// Large patches: warped fbm, three tones (shade, base, sunlit).
	vec2 warp = vec2(fbm_n(p * 0.03, 2), fbm_n(p * 0.03 + 5.2, 2)) * 18.0;
	float n = fbm((p + warp) * scale);
	vec3 shade = color_b.rgb;
	vec3 base = color_a.rgb;
	vec3 sun = mix(color_a.rgb, vec3(0.94, 0.78, 0.42), 0.16);
	vec3 c = mix(shade, base, smoothstep(0.36, 0.54, n));
	c = mix(c, sun, smoothstep(0.6, 0.74, n) * 0.72);
	float m = noise(p * 0.45);
	c *= 0.93 + 0.1 * m;
	// Very broad value swells (tens of metres) so open ground reads as
	// rolling meadow / plain rather than one flat colour.
	float swell = fbm_n(p * 0.011 + 31.0, 2);
	c *= mix(0.8, 1.06, smoothstep(0.28, 0.66, swell));

	if (surface == 1) {
		// dry earth: sandy drifts between hard baked patches split by
		// polygonal cracks; wind ripples across the sand
		float hard = smoothstep(0.42, 0.58, fbm_n(p * 0.05 + 3.0, 3));
		vec3 sand = mix(color_path.rgb, base, 0.35) * 1.04;
		c = mix(mix(c, sand, 0.55), c, hard);
		// cracks only show on hard ground
		if (near > 0.01 && hard > 0.001) {
			float e = voronoi_edge(p * 0.42 + fbm_n(p * 0.2, 2) * 0.6);
			float crack = (1.0 - smoothstep(0.012, 0.04, e)) * hard * near;
			c = mix(c, shade * 0.62, crack);
			c = mix(c, c * 1.07, (1.0 - smoothstep(0.04, 0.1, e)) * (1.0 - crack) * hard * near * 0.6);
		}
		if (near > 0.01 && hard < 0.99) {
			float rip = sin(dot(p, vec2(0.9, 0.35)) * 3.4 + fbm_n(p * 0.35, 3) * 7.0);
			c = mix(c, c * 1.1, smoothstep(0.55, 0.95, rip) * (1.0 - hard) * near);
			c = mix(c, c * 0.9, smoothstep(0.55, 0.95, -rip) * (1.0 - hard) * near);
		}
	} else if (surface == 2) {
		// ash: pale ash drifts over dark basalt; broken fissures, some of
		// them lit from below by magma
		float ash = smoothstep(0.42, 0.62, fbm(p * 0.09 + 7.0));
		c = mix(c, mix(c, vec3(0.55, 0.5, 0.48), 0.45), ash);
		float broken = smoothstep(0.35, 0.55, fbm(p * 0.07 + 2.0));
		// fissures (and their glow) only show where the crust is broken
		// and not buried in ash: skip the Voronoi search everywhere else
		if (broken > 0.001 && ash < 0.999) {
			float e = voronoi_edge(p * 0.16 + vec2(fbm(p * 0.12), fbm(p * 0.12 + 4.0)) * 1.4);
			float width = 0.008 + 0.02 * noise(p * 0.3);
			float crack = (1.0 - smoothstep(width, width + 0.02, e)) * (1.0 - ash) * broken;
			float hot = smoothstep(0.4, 0.62, fbm(p * 0.04 + 11.0));
			c = mix(c, c * 0.5, crack);
			c = mix(c, mix(c, ember.rgb, 0.35), (1.0 - smoothstep(0.0, 0.12, e)) * hot * broken * (1.0 - ash) * 0.5);
			EMISSION = ember.rgb * crack * hot * (1.8 + 0.6 * sin(TIME * 1.7 + p.x * 0.3));
		}
		if (near > 0.01) {
			c = mix(c, c * 0.85, strokes(p, 1.4, 0.6) * near * 0.5);
		}
	} else {
		// grass: two layers of brush strokes, darker blades and sunlit tips
		float s1 = near > 0.01 ? strokes(p, 2.2, 0.9) : 0.0;
		float s2 = near > 0.01 ? strokes(p + 0.37, 3.4, 0.7) : 0.0;
		c = mix(c, c * 0.78, s1 * near * 0.7);
		c = mix(c, mix(c, sun * 1.08, 0.5), s2 * near * 0.45);
	}

	// Path: ragged dirt band with a darker worn rim and pebbles.
	// The ragged edge moves dx by at most 0.6, so fragments further than
	// that beyond the outer edge skip the path work entirely.
	float wobble = (noise(vec2(wpos.z * 0.05, 3.0)) - 0.5) * 10.0;
	float path = 0.0;
	if (abs(wpos.x - wobble) < path_width * 0.75 + 0.6) {
		float edge_noise = (fbm(p * 0.5) - 0.5) * 1.2;
		float dx = abs(wpos.x - wobble) + edge_noise;
		path = 1.0 - smoothstep(path_width * 0.55, path_width * 0.75, dx);
		float rim = smoothstep(path_width * 0.42, path_width * 0.62, dx) * path;
		vec3 pc = color_path.rgb * (0.9 + 0.1 * fbm(p * 0.8));
		pc = mix(pc, pc * 1.04, 1.0 - smoothstep(0.0, 0.3, dx / path_width));
		vec2 pg = floor(p * 2.2);
		vec2 pr = fract(p * 2.2) - hash2(pg);
		float pebble = (1.0 - smoothstep(0.05, 0.09, length(pr))) * step(0.72, hash(pg + 3.1)) * near;
		pc = mix(pc, pc * 1.25 + 0.04, pebble);
		pc = mix(pc, pc * 0.78, rim * 0.7);
		c = mix(c, pc, path);
	}

	// Flower / pebble specks off the path.
	vec2 sg = floor(p * 1.3);
	vec2 sr = fract(p * 1.3) - (0.25 + 0.5 * hash2(sg + 7.0));
	float sh = hash(sg + 1.7);
	float speck = (1.0 - smoothstep(0.035, 0.06, length(sr))) * step(1.0 - speck_density * 0.25, sh) * (1.0 - path) * near;
	c = mix(c, mix(speck_a.rgb, speck_b.rgb, step(0.5, hash(sg + 2.9))), speck);

	ALBEDO = c;
	ROUGHNESS = 0.95;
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
