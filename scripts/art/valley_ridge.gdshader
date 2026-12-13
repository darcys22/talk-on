shader_type spatial;
render_mode specular_disabled;

uniform sampler2D noise_map : repeat_enable, filter_linear_mipmap;
varying vec3 world;
varying float slope;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	slope = 1.0 - abs(normalize(MODEL_NORMAL_MATRIX * NORMAL).y);
}

void fragment() {
	// A broken tree line gives way to exposed scree on steeper faces.
	vec2 p = world.xz + world.y * vec2(.57, .87);
	vec3 climate = texture(noise_map, p / 1410.0).rgb - .5;
	vec3 scree = texture(noise_map, p / 283.0).rgb - .5;
	float line = world.y + 240.0 * climate.r + 67.0 * scree.g;
	float bare = smoothstep(240.0, 430.0, line + 460.0 * slope);
	vec3 forest = mix(vec3(.088, .158, .15), vec3(.224, .285, .199), climate.g + .48);
	vec3 rock = vec3(.34, .353, .342) + vec3(.15 * scree.r + .11 * climate.g);
	vec3 albedo = mix(forest, rock, bare) * (1.0 + .27 * climate.r + .51 * scree.b);
	ALBEDO = OUTPUT_IS_SRGB ? albedo : pow(albedo, vec3(2.2));
	ROUGHNESS = 1.0;
}
