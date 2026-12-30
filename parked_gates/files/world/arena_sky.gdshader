shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// The sky over the arena: smoke that glows from below, and a black sun.

uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform vec3 fire : source_color = vec3(1.0, 0.32, 0.05);
uniform vec3 to_sun = vec3(0.0, 0.42, -0.9);

varying vec3 dir;

void vertex() {
	dir = VERTEX;
}

void fragment() {
	vec3 d = normalize(dir);
	float y = max(d.y, 0.0);
	vec2 plane = d.xz / (y + 0.22);
	float a = textureLod(noise, plane * 0.055 + TIME * vec2(0.004, 0.0022), 0.0).r;
	float b = textureLod(noise, plane * 0.15 - TIME * vec2(0.007, 0.003), 0.0).r;
	float smoke = smoothstep(0.30, 0.78, a * 0.7 + b * 0.38);
	float low = exp(-y * 4.2);
	vec3 color = mix(vec3(0.012, 0.008, 0.012), fire * fire * 0.34, low);
	color += fire * smoke * (0.05 + low * 0.42);
	color = mix(color, vec3(0.015, 0.010, 0.013), smoothstep(0.45, 0.8, b) * 0.55);
	// The black sun and its burning rim.
	vec3 s = normalize(to_sun);
	float off = acos(clamp(dot(d, s), -1.0, 1.0));
	vec3 side = normalize(cross(s, vec3(0.0, 1.0, 0.0)));
	float turn = atan(dot(d, cross(side, s)), dot(d, side)) / TAU;
	float flare = textureLod(noise, vec2(turn * 3.0, TIME * 0.02 + off * 0.8), 0.0).r;
	float rim = smoothstep(0.112, 0.124, off) * exp(-(off - 0.12) * mix(22.0, 7.0, flare));
	color += (fire * 1.1 + vec3(0.35, 0.22, 0.12) * rim) * rim;
	color *= smoothstep(0.108, 0.121, off) * 0.96 + 0.04;
	ALBEDO = color;
}
