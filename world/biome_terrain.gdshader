shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// Opaque, texture-free terrain for mobile. Vertex colour carries the biome tint and
// its alpha marks ground where lava may glow.

uniform float sea_y = 0.0;
uniform float lava_glow : hint_range(0.0, 3.0) = 0.9;
uniform vec3 rock_color : source_color = vec3(0.36, 0.34, 0.32);
uniform vec3 sand_color : source_color = vec3(0.76, 0.69, 0.50);
uniform vec3 lava_color : source_color = vec3(1.0, 0.27, 0.04);

varying vec3 world_pos;
varying float slope;

float hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x),
		f.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	slope = 1.0 - NORMAL.y;
}

void fragment() {
	float broad = value_noise(world_pos.xz * 0.06);
	float fine = value_noise(world_pos.xz * 0.7);
	vec3 color = COLOR.rgb * mix(0.78, 1.15, broad * 0.65 + fine * 0.35);
	color = mix(color, rock_color, smoothstep(0.18, 0.42, slope));
	color = mix(sand_color, color, smoothstep(0.5, 3.0, world_pos.y - sea_y));
	float crack = 1.0 - smoothstep(0.0, 0.05, abs(broad - 0.5));
	ALBEDO = color;
	EMISSION = lava_color * crack * COLOR.a * lava_glow;
	ROUGHNESS = 1.0;
}
