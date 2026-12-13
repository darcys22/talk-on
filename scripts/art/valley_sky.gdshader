shader_type sky;

uniform sampler2D noise_map : repeat_enable, filter_linear_mipmap;
uniform vec3 horizon : source_color;
uniform vec3 zenith : source_color;
uniform vec3 cloud_base : source_color;
uniform vec3 cloud_top : source_color;

// Projection onto a low cloud deck, with a finer backlit layer above it.
// Both are fixed in world space so turning or zooming never moves the sky.
void sky() {
	vec3 ray = EYEDIR;
	float h = max(ray.y, 0.0);
	vec3 air = mix(horizon, zenith, pow(h, .52));
	float sun = max(dot(ray, LIGHT0_DIRECTION), 0.0);
	air += vec3(.46, .31, .14) * pow(sun, 18.0);
	vec2 uv = ray.xz / (h + .052) * vec2(.117, .172);
	vec3 low = texture(noise_map, uv).rgb;
	vec3 fine = texture(noise_map, uv * 2.83).rgb;
	float cloud = low.r + .37 * (low.g - .5) + .23 * (fine.r - .5) + .13 * (fine.g - .5);
	float light = texture(noise_map, uv + LIGHT0_DIRECTION.xz * .022).r;
	float cover = smoothstep(.47, .66, cloud) * smoothstep(.012, .17, h);
	vec3 cumulus = mix(cloud_base, cloud_top, smoothstep(-.18, .24, cloud - light + .65 * h - .12));
	cumulus += vec3(.26, .19, .11) * pow(sun, 9.0);
	vec3 sky = mix(air, cumulus, cover);
	sky += vec3(1.6, 1.24, .76) * pow(sun, 560.0) * (1.0 - cover);
	COLOR = mix(horizon * .35, sky, smoothstep(-.32, -.005, ray.y));
}
