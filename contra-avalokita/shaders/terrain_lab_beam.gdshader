shader_type canvas_item;
render_mode unshaded, blend_add;

uniform vec4 beam_color : source_color = vec4(1.0, 0.78, 0.44, 0.26);
uniform vec4 core_color : source_color = vec4(1.0, 0.92, 0.72, 0.45);
uniform float intensity : hint_range(0.0, 2.0) = 0.85;
uniform float softness : hint_range(0.05, 0.5) = 0.26;
uniform float dust_strength : hint_range(0.0, 1.0) = 0.22;
uniform float pulse_speed : hint_range(0.0, 3.0) = 0.55;
uniform float pulse_amount : hint_range(0.0, 0.5) = 0.14;
uniform float phase = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

void fragment() {
	// Horizontal soft beam profile, slightly widening toward the bottom.
	float half_width = mix(0.24, 0.46, UV.y);
	float dist_x = abs(UV.x - 0.5);
	float lateral = 1.0 - smoothstep(max(0.02, half_width - softness), half_width, dist_x);
	float core = 1.0 - smoothstep(0.0, half_width * 0.42, dist_x);

	// Vertical attenuation: soft entry near vent, long fade toward the floor.
	float top_fade = smoothstep(0.0, 0.14, UV.y);
	float bottom_fade = 1.0 - smoothstep(0.45, 1.0, UV.y);
	float vertical = top_fade * bottom_fade;

	// Subtle drifting incense/dust striations (pure UV, Compatibility-safe).
	float streak = value_noise(vec2(UV.x * 9.0 + phase, UV.y * 2.5 - TIME * 0.08));
	float motes = value_noise(vec2(UV.x * 22.0 - TIME * 0.05 + phase * 1.7, UV.y * 16.0 - TIME * 0.12));
	float dust = mix(1.0, 0.72 + streak * 0.42 + smoothstep(0.76, 0.94, motes) * 0.45, dust_strength);

	float pulse = 1.0 + sin(TIME * pulse_speed + phase) * pulse_amount;
	vec3 rgb = mix(beam_color.rgb, core_color.rgb, core * 0.65);
	float alpha = lateral * vertical * dust * pulse * intensity * mix(beam_color.a, core_color.a, core * 0.5);

	COLOR = vec4(rgb, clamp(alpha, 0.0, 1.0)) * COLOR;
}
