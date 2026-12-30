shader_type canvas_item;

// regions.r holds the number of the region (x 32 / 255), regions.g holds land (1) or sea (0).
// Both pictures are made by tools/art/8_map_picture.py.

uniform sampler2D regions : filter_nearest;
uniform sampler2D island : source_color, filter_linear_mipmap;
uniform float unlocked[5];
// Width of the line between two regions, as a share of the map.
uniform float line = 0.002;
uniform vec3 fog_color : source_color = vec3(0.045, 0.05, 0.07);

int region_at(vec2 uv) {
	return clamp(int(texture(regions, uv).r * 255.0 / 32.0 + 0.5), 0, 4);
}

void fragment() {
	int region = region_at(UV);
	float land = texture(regions, UV).g;
	vec3 lit = texture(island, UV).rgb;
	// Closed regions keep a faint silhouette under drifting fog.
	float drift = sin(UV.x * 38.0 + TIME * 0.4) * sin(UV.y * 31.0 - TIME * 0.3) * 0.02;
	vec3 dark = mix(fog_color + drift, vec3(dot(lit, vec3(0.333))), 0.24);
	vec3 color = mix(dark, lit, unlocked[region]);
	bool border = region_at(UV + vec2(line, 0.0)) != region || region_at(UV + vec2(0.0, line)) != region;
	if (border) {
		color *= 0.62;
	}
	COLOR = vec4(mix(lit, color, step(0.5, land)), 1.0);
}
