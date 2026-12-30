shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// Boulders use the same stone as the cliffs, and whatever covers the ground around them (moss,
// snow, sand) settles on top. Instance data: rgb stone tint, a how much settles.

uniform sampler2D ground_color : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D rock : source_color, filter_linear_mipmap, repeat_enable;
uniform float world_size = 30000.0;

varying vec3 local;
varying vec3 facing;
varying flat vec3 cover;
varying flat vec4 tint;
varying float up;

void vertex() {
	float size = length(MODEL_MATRIX[1].xyz);
	local = VERTEX * size * 0.17;
	facing = NORMAL;
	tint = INSTANCE_CUSTOM;
	up = normalize(mat3(MODEL_MATRIX) * NORMAL).y;
	cover = textureLod(ground_color, MODEL_MATRIX[3].xz / world_size + 0.5, 1.0).rgb;
}

void fragment() {
	vec3 n = abs(facing);
	vec2 uv = n.y > max(n.x, n.z) ? local.xz : (n.x > n.z ? local.zy : local.xy);
	vec3 gx = dFdx(local);
	vec3 gy = dFdy(local);
	vec2 dx = n.y > max(n.x, n.z) ? gx.xz : (n.x > n.z ? gx.zy : gx.xy);
	vec2 dy = n.y > max(n.x, n.z) ? gy.xz : (n.x > n.z ? gy.zy : gy.xy);
	vec3 stone = textureGrad(rock, uv, dx, dy).rgb;
	float settled = smoothstep(0.60, 0.88, up + (stone.g - 0.25) * 0.6) * tint.a;
	ALBEDO = mix(stone * 1.7 * tint.rgb, cover * (0.75 + stone.g), settled) * COLOR.r;
	ROUGHNESS = 1.0;
}
