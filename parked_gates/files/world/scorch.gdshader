shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;

// Burnt ground around a gate, with fire in its cracks. UV: 0..1 across.

uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D cracks : filter_linear_mipmap, repeat_enable;
uniform vec3 fire : source_color = vec3(1.0, 0.32, 0.05);
uniform float power = 1.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = texture(noise, UV * 1.7).r;
	vec3 broken = texture(cracks, UV * 1.35).rgb;
	float burnt = smoothstep(1.0, 0.42, r + (a - 0.5) * 0.55);
	float heat = smoothstep(0.80, 0.10, r + (a - 0.5) * 0.45);
	float beat = 0.72 + 0.28 * sin(TIME * 1.7 + broken.b * 6.0);
	float crack = smoothstep(0.10 * heat, 0.0, broken.r) * heat + smoothstep(0.10, 0.0, broken.g) * heat * heat * 0.35;
	float hot = clamp(crack * power * beat * 1.5, 0.0, 1.0);
	vec3 ash = vec3(0.022, 0.017, 0.016) * (0.6 + broken.b * 0.9);
	ALBEDO = mix(ash, fire * 1.25 + vec3(0.30, 0.20, 0.08) * hot * hot, hot);
	ALPHA = clamp(burnt * 0.93 + hot, 0.0, 1.0);
}
