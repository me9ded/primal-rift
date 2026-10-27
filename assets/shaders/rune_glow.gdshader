shader_type spatial;
render_mode unshaded, shadows_disabled;

// Emissive rune inlays on ruins and arena stones; brightness above 1 feeds the glow pass.
uniform float energy = 2.4;
uniform float pulse = 0.25;
uniform vec4 tint : source_color = vec4(1.0);

varying vec3 vcol;

void vertex() {
	vcol = COLOR.rgb;
	vec3 wp = MODEL_MATRIX[3].xyz;
	vcol *= 1.0 - pulse + pulse * sin(TIME * 2.2 + wp.x * 0.7 + wp.z * 0.5);
}

void fragment() {
	vec3 c = mix(vcol / 12.92, pow((vcol + 0.055) / 1.055, vec3(2.4)), step(0.04045, vcol));
	ALBEDO = c * tint.rgb * energy;
}
