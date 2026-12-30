shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// The stone, bone and iron of the gates and of the arena behind them. Colour, shape and fire come from the
// pictures made by tools/art/gate. Whatever covers the ground around it settles on top.

uniform sampler2D colors : source_color, filter_linear_mipmap;
uniform sampler2D facings : filter_linear_mipmap;
uniform sampler2D glows : filter_linear_mipmap;
uniform sampler2D rock : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 cover_color : source_color = vec3(0.3, 0.3, 0.3);
uniform float cover = 0.75;
uniform vec3 fire : source_color = vec3(1.0, 0.32, 0.05);
// How wild the fire is: 0 out, 1 burning.
uniform float power = 1.0;
// How far the whole thing glows, like iron in a forge. For chains that are about to break.
uniform float forged = 0.0;

varying mat3 turned;
varying vec3 local;

void vertex() {
	turned = mat3(MODELVIEW_MATRIX);
	local = VERTEX * 0.42;
}

void fragment() {
	vec3 facing = normalize(texture(facings, UV).rgb * 2.0 - 1.0);
	NORMAL = normalize(turned * facing);
	vec3 n = abs(facing);
	vec3 gx = dFdx(local);
	vec3 gy = dFdy(local);
	bool flat_ = n.y > max(n.x, n.z);
	bool side = n.x > n.z;
	vec2 uv = flat_ ? local.xz : (side ? local.zy : local.xy);
	vec2 dx = flat_ ? gx.xz : (side ? gx.zy : gx.xy);
	vec2 dy = flat_ ? gy.xz : (side ? gy.zy : gy.xy);
	float grain = textureGrad(rock, uv, dx, dy).g;
	vec3 color = texture(colors, UV).rgb;
	float settled = smoothstep(0.55, 0.88, facing.y + (grain - 0.24) * 0.7) * cover * smoothstep(0.004, 0.05, color.g);
	color *= 0.55 + grain * 1.9;
	color = mix(color, cover_color * (0.6 + grain * 1.3), settled);
	float hot = texture(glows, UV).r * power * (0.82 + 0.18 * sin(TIME * 2.6 + local.y * 3.0 + local.x * 2.0));
	hot = max(hot, forged * (0.55 + grain * 1.6));
	ALBEDO = color * (1.0 - min(hot, 1.0) * 0.8);
	EMISSION = fire * hot * 1.5 + vec3(1.0, 0.72, 0.42) * hot * hot * hot * 0.8;
	ROUGHNESS = 1.0;
}
