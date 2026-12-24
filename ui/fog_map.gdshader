shader_type canvas_item;

// region_map.r holds the region index (index / 8), region_map.g holds land (1) or sea (0).

uniform sampler2D region_map : filter_nearest;
uniform vec3 region_colors[5] : source_color;
uniform float unlocked[5];
uniform vec3 sea_color : source_color = vec3(0.10, 0.22, 0.32);
uniform vec3 fog_color : source_color = vec3(0.045, 0.05, 0.07);

int region_at(vec2 uv) {
	return clamp(int(texture(region_map, uv).r * 8.0 + 0.5), 0, 4);
}

void fragment() {
	int region = region_at(UV);
	float land = texture(region_map, UV).g;
	vec3 lit = region_colors[region];
	// Locked regions keep a faint silhouette.
	vec3 dark = mix(fog_color, vec3(dot(lit, vec3(0.333))), 0.12);
	float drift = sin(UV.x * 38.0 + TIME * 0.4) * sin(UV.y * 31.0 - TIME * 0.3) * 0.015;
	vec3 color = mix(dark + drift, lit, unlocked[region]);
	float e = 0.006;
	bool border = region_at(UV + vec2(e, 0.0)) != region || region_at(UV + vec2(0.0, e)) != region;
	if (border) {
		color *= 0.6;
	}
	COLOR = vec4(mix(sea_color, color, step(0.5, land)), 1.0);
}
