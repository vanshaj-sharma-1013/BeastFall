shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;

// What is in the mouth of a gate: fire that turns around a black middle, and something in there that looks back.

uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform vec3 fire : source_color = vec3(1.0, 0.32, 0.05);
uniform float power = 1.0;
// How far the eyes are open.
uniform float awake = 1.0;

float eye(vec2 p, float side) {
	vec2 q = p - vec2(side * 0.40, 0.62);
	float s = sin(side * 0.42);
	float c = cos(side * 0.42);
	q = vec2(q.x * c + q.y * s, q.y * c - q.x * s);
	float blink = 1.0 - smoothstep(0.985, 0.995, sin(TIME * 0.9) * sin(TIME * 0.31 + 2.0) * 0.5 + 0.55);
	float d = length(q / vec2(0.27, 0.125 * max(awake * blink, 0.02)));
	float pupil = smoothstep(0.035, 0.06, abs(q.x));
	return smoothstep(1.0, 0.75, d) * (0.35 + 0.65 * pupil) + 0.35 * smoothstep(2.6, 0.6, d);
}

void fragment() {
	vec2 p = vec2((UV.x - 0.5) * 4.8, (1.0 - UV.y) * 6.0 - 2.45);
	// Follows the shape of the doorway, so the fire is as strong along the sides as in the corners.
	vec2 q = abs(p) / vec2(1.95, 3.0);
	float r = min(pow(q.x * q.x * q.x + q.y * q.y * q.y, 0.3333), 1.08) * 1.72;
	float turn = atan(p.y, p.x) / TAU;
	float deep = log2(r + 0.22);
	float a = textureLod(noise, vec2(turn * 2.0 + deep * 0.45 + TIME * 0.035, deep * 0.55 + TIME * 0.11), 0.0).r;
	float b = textureLod(noise, vec2(turn * 5.0 - deep * 0.8 + TIME * 0.06, deep * 1.3 + TIME * 0.26), 0.0).g;
	float heat = (r - 1.02) * 0.95 + (a - 0.5) * 1.9 + (b - 0.5) * 0.75;
	// Asleep it is only smoke, with a little of the fire behind it.
	float lit = smoothstep(0.2, 1.0, power);
	vec3 smoke = mix(vec3(0.030, 0.028, 0.034), fire * 0.16, 0.45) * smoothstep(-0.5, 0.9, heat);
	vec3 burning = fire * fire * 0.30 * smoothstep(-0.35, 0.25, heat);
	burning = mix(burning, fire, smoothstep(0.12, 0.75, heat));
	burning = mix(burning, mix(fire, vec3(1.0, 0.84, 0.58), 0.75), smoothstep(0.80, 1.60, heat));
	vec3 color = vec3(0.012, 0.004, 0.006) + mix(smoke, burning, lit);
	float watch = (eye(p, 1.0) + eye(p, -1.0)) * smoothstep(0.02, 0.3, awake);
	color = mix(color, mix(fire, vec3(1.0, 0.88, 0.55), 0.55), clamp(watch, 0.0, 1.0) * (0.55 + 0.45 * power));
	ALBEDO = color;
}
