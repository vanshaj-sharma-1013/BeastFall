shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// Sky dome drawn around the camera: gradient, sun glow, a drifting cloud layer and a band of tall
// clouds on the horizon. A dome is used because an animated Godot sky would redraw its reflection
// maps every frame, which phones cannot afford.

uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;
uniform sampler2D cloud_band : filter_linear_mipmap, repeat_enable;
uniform vec3 zenith_color : source_color = vec3(0.16, 0.42, 0.80);
uniform vec3 mid_color : source_color = vec3(0.42, 0.70, 0.94);
uniform vec3 haze_color : source_color = vec3(0.70, 0.84, 0.95);
uniform vec3 sun_color : source_color = vec3(1.0, 0.90, 0.68);
uniform vec3 to_sun = vec3(0.4, 0.7, 0.5);
// Near a gate the day turns into a dark dusk in the colour of its fire.
uniform float gloom = 0.0;
uniform vec3 gloom_color : source_color = vec3(1.0, 0.35, 0.1);

varying vec3 dir;

void vertex() {
	dir = VERTEX;
}

void fragment() {
	vec3 d = normalize(dir);
	float y = max(d.y, 0.0);
	vec3 color = mix(haze_color, mid_color, smoothstep(0.0, 0.22, y));
	color = mix(color, zenith_color, smoothstep(0.18, 0.85, y));
	float sun = max(dot(d, to_sun), 0.0);
	color += sun_color * (pow(sun, 6.0) * 0.16 + pow(sun, 60.0) * 0.30 + smoothstep(0.9988, 0.9994, sun) * 1.6);

	float turn = atan(d.x, d.z) / TAU;
	vec2 band_uv = vec2(turn * 2.0 + TIME * 0.00025, 1.0 - clamp((d.y + 0.012) / 0.21, 0.0, 0.999));
	vec2 band = textureLod(cloud_band, band_uv, 0.0).rg;
	vec3 puff = mix(vec3(0.60, 0.72, 0.86), vec3(1.0, 0.99, 0.96), smoothstep(0.35, 0.95, band.r));
	// The band texture ends at about 12 degrees up; fading out before then avoids streaks from its top row.
	float band_fade = step(-0.012, d.y) * (1.0 - smoothstep(0.15, 0.19, d.y));
	color = mix(color, mix(puff, haze_color, 0.28 * (1.0 - smoothstep(0.02, 0.12, d.y))), band.g * 0.92 * band_fade);

	vec2 plane = d.xz / (y + 0.16);
	vec3 cloud = textureLod(clouds, plane * 0.17 + TIME * vec2(0.0011, 0.0004), 0.0).rgb;
	float show = smoothstep(0.10, 0.34, d.y);
	color = mix(color, vec3(1.0), cloud.b * 0.30 * show);
	color = mix(color, mix(vec3(0.72, 0.80, 0.90), vec3(1.0), cloud.g), cloud.r * 0.88 * show);
	float grey = dot(color, vec3(0.25, 0.45, 0.30));
	vec3 dusk = mix(vec3(0.050, 0.036, 0.046), gloom_color * 0.42, exp(-y * 5.0)) * (0.25 + grey * grey * 1.15);
	ALBEDO = mix(color, dusk, gloom);
	ALPHA = 1.0;
}
