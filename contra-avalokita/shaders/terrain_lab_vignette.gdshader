shader_type canvas_item;
render_mode unshaded;

// Pure analytic UV vignette: no screen-texture reads, no blur on characters or UI.
uniform vec4 vignette_color : source_color = vec4(0.02, 0.04, 0.07, 1.0);
uniform float intensity : hint_range(0.0, 1.0) = 0.34;
uniform float inner_radius : hint_range(0.1, 1.2) = 0.58;
uniform float outer_radius : hint_range(0.4, 2.0) = 1.18;
uniform float aspect_bias : hint_range(0.5, 1.5) = 0.85;

void fragment() {
	vec2 centered = (UV - vec2(0.5)) * 2.0;
	centered.x *= aspect_bias;
	float dist = length(centered);
	float edge = smoothstep(inner_radius, outer_radius, dist);
	COLOR = vec4(vignette_color.rgb, clamp(edge * intensity * vignette_color.a, 0.0, 1.0));
}
