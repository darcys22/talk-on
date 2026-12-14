shader_type spatial;
render_mode specular_disabled;

// UV is post-local east/north in metres. The paths, crop seams and water
// share one depth surface even in a two-degree eyepiece.
uniform sampler2D noise_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D land_use : repeat_disable, filter_linear_mipmap;
uniform sampler2D vehicle_ground : repeat_disable, filter_linear_mipmap;
uniform vec3 water_color : source_color;
uniform vec3 bank_color : source_color;
uniform vec2 river; // north, half width
uniform vec4 through_road;
uniform vec4 cross_road;
uniform bool cropland;
uniform vec2 mask_origin;
uniform float mask_span;
uniform int footprint_count;
uniform vec4 footprints[16];
uniform vec4 projections[16]; // local east unit vector, atlas column and row

float road_distance(vec2 p, vec4 ends) {
	vec2 axis = ends.zw - ends.xy;
	vec2 rel = p - ends.xy;
	return length(rel - axis * clamp(dot(rel, axis) / max(0.01, dot(axis, axis)), 0.0, 1.0));
}

void fragment() {
	vec2 p = UV;
	vec3 broad = texture(noise_map, p / 632.0).rgb - 0.5;
	vec3 detail = texture(noise_map, p / 51.0).rgb - 0.5;
	vec2 mask_uv = (p - mask_origin) / mask_span;
	vec2 border = abs(mask_uv - 0.5);
	vec2 use_map = texture(land_use, mask_uv).rg * (1.0 - smoothstep(0.49, 0.5, max(border.x, border.y)));
	float aspect = step(COLOR.r, COLOR.g * 0.95);
	float drill = mix(p.x, p.y, aspect) * 1.52 + broad.g * 1.5;
	float furrow = cos(drill) * (1.0 - smoothstep(0.6, 3.0, fwidth(drill)));
	float stubble = texture(noise_map, mix(p, p.yx, aspect) / vec2(24.0, 168.0)).b - .5;
	float soil = broad.r * .39 + broad.g * .23 + detail.g * .19 + detail.b * .29;
	float blades = texture(noise_map, p / 6.0).b - .5;
	soil += .36 * blades;
	if (!OUTPUT_IS_SRGB) { soil *= 1.62; }
	vec3 parcel = COLOR.rgb * vec3(.65, .76, .88);
	if (!OUTPUT_IS_SRGB) { parcel = pow(COLOR.rgb * vec3(.85, .95, .98), vec3(2.2)); }
	vec3 grass = parcel * (1.0 + soil + (cropland ? .042 * furrow + stubble * .13 : detail.r * .35));
	grass = mix(grass, grass * vec3(1.3, 1.18, .87), smoothstep(-.18, .45, broad.g));
	float road = min(road_distance(p, through_road), road_distance(p, cross_road));
	float gravel = max(use_map.g, 1.0 - smoothstep(3.7, 5.35, road + detail.r * 1.6));
	float rut = 1.0 - smoothstep(.18, .62, abs(road - 2.05 + .18 * detail.r));
	vec3 dirt = bank_color * (.95 + .21 * detail.b + .21 * broad.g - .23 * rut);
	vec3 ground = mix(grass, dirt, gravel);
	float edge = abs(p.y - river.x) - river.y + broad.g * min(12.0, river.y * .5) + detail.g * 2.0;
	// Gravel aprons taper from the causeway abutments into the tidal flats.
	float apron = 1.0 - smoothstep(11.0, 65.0, abs(p.x - through_road.x));
	edge += apron * smoothstep(30.0, 75.0, river.y) * 43.0;
	float bank = 1.0 - smoothstep(1.5, 7.0, abs(edge));
	ground = mix(ground, bank_color * (.8 + .43 * detail.g), bank);
	float ripple = texture(noise_map, p * vec2(.011, .19)).b - .5;
	vec3 stream = water_color * (1.0 + .17 * broad.r + .19 * detail.r + .64 * ripple);
	stream += .22 * smoothstep(.18, .49, ripple + .12 * detail.b);
	float wet = 1.0 - smoothstep(-.7, .3, edge);
	ground = mix(ground, stream, wet);
	float shade = min(1.0, use_map.r * (1.13 + detail.r * .4));
	for (int i = 0; i < min(footprint_count, 16); i++) {
		vec2 delta = p - footprints[i].xy;
		if (footprints[i].z > 0.0) {
			delta /= max(footprints[i].zw, vec2(.5));
			shade = max(shade, 1.0 - smoothstep(.3, 1.35, dot(delta, delta)));
		} else if (dot(delta, delta) < 144.0) {
			vec2 axis = projections[i].xy;
			vec2 offset = vec2(dot(axis, delta), dot(vec2(-axis.y, axis.x), delta));
			vec2 tile = projections[i].zw + .5 + offset / 24.0;
			vec3 shadow = textureLod(vehicle_ground, tile / vec2(8., 4.), .6).rgb;
			// Retain the live sun shadows at close range. At the post the
			// projected silhouette extends beyond the directional light cascades.
			float cast = shadow.b * .72 * smoothstep(120., 160., length(VERTEX));
			float contact = min(1.0, .78 * shadow.r + .65 * shadow.g);
			shade = max(shade, contact + cast * (1.0 - contact));
		}
	}
	ALBEDO = ground * mix(vec3(1.0), vec3(.27, .34, .43), shade);
	ROUGHNESS = 1.0;
}
