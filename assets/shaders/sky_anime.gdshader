shader_type sky;

// Painted anime sky: deep zenith, bright horizon, a skyline of cel-shaded
// cumulus and a flat layer of drifting-looking cloud puffs. Static (no TIME)
// so the radiance never needs re-rendering.
uniform vec3 top_color : source_color = vec3(0.16, 0.42, 0.85);
uniform vec3 horizon_color : source_color = vec3(0.72, 0.88, 0.98);
uniform vec3 ground_color : source_color = vec3(0.35, 0.5, 0.3);
uniform vec3 cloud_light : source_color = vec3(1.0, 0.99, 0.96);
uniform vec3 cloud_shade : source_color = vec3(0.68, 0.74, 0.92);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.8);
uniform float coverage = 0.56;
uniform float skyline = 0.16;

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
	for (int i = 0; i < 5; i++) {
		v += a * noise(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 d = EYEDIR;
	float y = d.y;
	vec3 col = mix(horizon_color, top_color, pow(smoothstep(0.0, 0.7, y), 0.75));
	if (y < 0.0) {
		col = mix(horizon_color, ground_color, smoothstep(0.0, -0.12, y));
	}
	// skyline of towering cumulus around the horizon
	float az = atan(d.z, d.x);
	float ridge = skyline * (0.35 + 0.65 * fbm(vec2(az * 2.2, 0.5))) + 0.05 * fbm(vec2(az * 9.0, 3.0));
	if (y > -0.02 && y < ridge) {
		float depth = clamp(y / max(ridge, 0.001), 0.0, 1.0);
		float lit = smoothstep(0.35, 0.55, depth + 0.25 * (fbm(vec2(az * 14.0, y * 30.0)) - 0.5));
		vec3 cc = mix(cloud_shade, cloud_light, lit);
		col = mix(col, cc, smoothstep(-0.02, 0.01, y) * 0.92);
	}
	// flat puffs overhead
	if (y > 0.04) {
		vec2 uv = d.xz / (y + 0.08) * 0.55 + vec2(3.0, 1.0);
		float n = fbm(uv);
		float c = smoothstep(coverage, coverage + 0.025, n) * smoothstep(0.04, 0.16, y);
		float lit = smoothstep(coverage + 0.04, coverage + 0.12, fbm(uv + vec2(-0.05, -0.08)));
		col = mix(col, mix(cloud_shade, cloud_light, lit), c * 0.95);
	}
	if (LIGHT0_ENABLED) {
		float s = dot(d, LIGHT0_DIRECTION);
		col += sun_color * (smoothstep(0.9985, 0.9992, s) * 3.0 + pow(max(s, 0.0), 64.0) * 0.35);
	}
	COLOR = col;
}
