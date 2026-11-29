shader_type canvas_item;
render_mode unshaded;

uniform vec2 aperture_half = vec2(0.44, 0.42);

void fragment() {
	vec2 position = abs((UV - vec2(0.5)) / aperture_half);
	float edge = pow(pow(position.x, 2.9) + pow(position.y, 2.9), 1.0 / 2.9);
	float opacity = smoothstep(0.955, 1.0, edge);
	// One continuous eyebrow shades only the upper glass behind the digits.
	float from_top = (UV.y - (0.5 - aperture_half.y)) / aperture_half.y;
	float eyebrow = 0.28 * (1.0 - smoothstep(0.0, 0.18, from_top));
	opacity = max(opacity, eyebrow);
	COLOR = vec4(0.008, 0.011, 0.008, opacity);
}
