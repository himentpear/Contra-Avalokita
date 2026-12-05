shader_type canvas_item;
render_mode unshaded;

uniform vec4 top_color : source_color = vec4(0.14, 0.22, 0.32, 0.15);
uniform vec4 horizon_color : source_color = vec4(0.30, 0.44, 0.58, 0.48);
uniform vec4 abyss_color : source_color = vec4(0.10, 0.18, 0.27, 0.75);
uniform float density : hint_range(0.0, 1.5) = 0.85;
uniform float drift_speed : hint_range(0.0, 0.5) = 0.035;
uniform float strata_scale : hint_range(1.0, 24.0) = 6.0;
uniform float phase = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float smooth_noise(vec2 p) {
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
	vec2 uv = UV;
	float n1 = smooth_noise(vec2(uv.x * strata_scale + TIME * drift_speed + phase, uv.y * 3.0 + phase * 0.5));
	float n2 = smooth_noise(vec2(uv.x * strata_scale * 2.1 - TIME * drift_speed * 0.6 + phase * 1.3, uv.y * 6.0));
	float wisps = mix(0.76, 1.18, n1 * 0.65 + n2 * 0.35);

	// Three-band vertical atmospheric stratification: upper ceiling haze -> horizon scatter -> abyssal mist.
	vec4 upper = mix(top_color, horizon_color, smoothstep(0.08, 0.55, uv.y));
	vec4 stratified = mix(upper, abyss_color, smoothstep(0.58, 0.96, uv.y));

	float top_guard = smoothstep(0.0, 0.14, uv.y);
	float bottom_guard = 1.0 - smoothstep(0.90, 1.0, uv.y);
	float side_guard = smoothstep(0.0, 0.04, uv.x) * (1.0 - smoothstep(0.96, 1.0, uv.x));

	float alpha = stratified.a * wisps * density * top_guard * bottom_guard * side_guard;
	COLOR = vec4(stratified.rgb, clamp(alpha, 0.0, 1.0)) * COLOR;
}
