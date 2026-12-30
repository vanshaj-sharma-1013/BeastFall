shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// The floor of the arena: broken black stone with fire underneath, and three claw marks in the middle.
// The vertices know how far out they are: UV.x is the distance from the middle in metres.

uniform sampler2D cracks : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D rock : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 fire : source_color = vec3(1.0, 0.32, 0.05);
uniform vec3 cover_color : source_color = vec3(0.3, 0.3, 0.3);
uniform float cover = 0.5;
uniform float power = 1.0;

varying vec2 at;

void vertex() {
	at = VERTEX.xz;
}

float claw(vec2 p, float off, float long_) {
	vec2 q = vec2(p.x * 0.8 + p.y * 0.6, p.y * 0.8 - p.x * 0.6);
	q.x -= off + 0.05 * q.y * q.y * 0.5;
	float t = clamp(1.0 - abs(q.y) / long_, 0.0, 1.0);
	return smoothstep(0.0, 0.10, sqrt(t) * 0.34 - abs(q.x));
}

void fragment() {
	float r = UV.x;
	vec3 broken = texture(cracks, at * 0.052).rgb;
	vec3 stone = texture(rock, at * 0.16).rgb;
	float a = texture(noise, at * 0.021).r;
	float grain = stone.g;
	vec3 color = vec3(0.080, 0.074, 0.078) * (0.45 + broken.b * 0.8) * (0.5 + grain * 2.0);
	float edge = smoothstep(0.0, 0.16, broken.r) * (0.55 + 0.45 * smoothstep(0.0, 0.25, broken.g));
	color *= 0.25 + 0.75 * edge;
	float settled = smoothstep(0.42, 0.72, a + (grain - 0.25) * 0.5) * cover * edge;
	color = mix(color, cover_color * (0.45 + grain * 0.9), settled);
	// Only in some places, and more of them towards the edge.
	float heat = clamp((a - 0.50) * 3.2 + smoothstep(15.0, 27.0, r) * 0.75, 0.0, 1.0);
	float beat = 0.75 + 0.25 * sin(TIME * 1.5 + broken.b * 6.28);
	float hot = smoothstep(0.015 + 0.085 * heat, 0.0, broken.r + (grain - 0.25) * 0.05) * heat * beat;
	float marks = claw(at, 0.0, 4.6) + claw(at, 1.25, 3.7) + claw(at, -1.25, 3.7);
	color *= 1.0 - 0.7 * clamp(marks, 0.0, 1.0);
	hot = max(hot, marks * (0.55 + 0.25 * a + 0.2 * beat));
	hot *= power;
	ALBEDO = color * (1.0 - clamp(hot, 0.0, 1.0));
	EMISSION = fire * hot * 1.25 + vec3(1.0, 0.7, 0.4) * hot * hot * hot * 0.5;
	ROUGHNESS = 1.0;
}
