shader_type spatial;
render_mode diffuse_lambert, specular_disabled, cull_disabled;

// Water or lava pool on an organic disc (EnvKit.pool). UV.x is the radial
// coordinate: 0 centre .. 1 waterline .. >1 shore. Deep centre, bright
// shallows, an animated foam line, glints, and a sandy (or basalt) shore
// with a ragged outer edge.
uniform vec4 shallow : source_color = vec4(0.3, 0.75, 0.9, 1.0);
uniform vec4 deep : source_color = vec4(0.1, 0.35, 0.65, 1.0);
uniform vec4 shore : source_color = vec4(0.91, 0.84, 0.63, 1.0);
uniform vec4 foam : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float shore_end = 1.25;
uniform float emissive = 0.0;
uniform float speed = 0.4;
uniform vec3 shadow_tint : source_color = vec3(0.6, 0.62, 0.92);

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	float t = UV.x;
	float n = noise(wpos.xz * 0.9) * 0.6 + noise(wpos.xz * 2.3) * 0.4;
	if (t > 1.0) {
		float edge = 1.0 + (shore_end - 1.0) * (0.45 + 0.55 * n);
		if (t > edge) {
			discard;
		}
		float wet = 1.0 - smoothstep(1.0, 1.0 + (shore_end - 1.0) * 0.35, t);
		vec3 c = mix(shore.rgb, shore.rgb * 0.72, wet);
		c *= 0.94 + 0.12 * noise(wpos.xz * 6.0);
		ALBEDO = c;
		EMISSION = emissive > 0.0 ? deep.rgb * wet * emissive * 0.6 : vec3(0.0);
	} else {
		float depth = smoothstep(0.0, 0.8, 1.0 - t);
		float w = sin(wpos.x * 0.8 + TIME * speed * 2.0 + n * 3.0) * 0.5 + sin(wpos.z * 1.1 - TIME * speed * 1.6) * 0.5;
		float band = smoothstep(0.6, 0.95, w) * (0.35 + 0.65 * depth);
		vec3 c = mix(shallow.rgb, deep.rgb, depth);
		c = mix(c, shallow.rgb * 1.15, band * 0.5);
		// foam: a fixed rim at the waterline and a ripple ring that breathes
		float rim = smoothstep(0.93, 0.985, t);
		float ripple = 1.0 - smoothstep(0.0, 0.025, abs(t - (0.86 + 0.04 * sin(TIME * speed * 3.0 + n * 4.0))));
		float f = max(rim, ripple * (0.55 + 0.45 * n));
		// glints
		float g = step(0.965, noise(wpos.xz * 3.0 + vec2(TIME * speed, -TIME * speed * 0.7))) * depth;
		c = mix(c, foam.rgb, clamp(f + g, 0.0, 1.0));
		ALBEDO = c;
		EMISSION = c * (emissive > 0.0 ? emissive * (0.8 + band * 0.6) : 0.12);
	}
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	if (!LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * smoothstep(0.0, 0.08, ndl) / PI;
	} else {
		float lit = smoothstep(0.0, 0.08, ndl) * smoothstep(0.3, 0.6, ATTENUATION);
		DIFFUSE_LIGHT += LIGHT_COLOR * mix(shadow_tint * 0.6, vec3(1.0), lit) / PI;
	}
}
