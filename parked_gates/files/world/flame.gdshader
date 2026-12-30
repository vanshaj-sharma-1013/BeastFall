shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// A flame on a card that always turns to the camera. The card is 1 m wide and high and stands on its foot;
// scale it for bigger ones.

uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform vec3 fire : source_color = vec3(1.0, 0.32, 0.05);
uniform float power = 1.0;

varying flat float own;

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 to_eye = normalize(vec3(CAMERA_POSITION_WORLD.x - at.x, 0.0, CAMERA_POSITION_WORLD.z - at.z));
	vec3 across = vec3(to_eye.z, 0.0, -to_eye.x) * length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(across, 0.0), MODEL_MATRIX[1], vec4(to_eye, 0.0), MODEL_MATRIX[3]);
	own = fract(at.x * 0.37 + at.y * 0.73 + at.z * 0.71);
}

void fragment() {
	float x = UV.x * 2.0 - 1.0;
	float y = 1.0 - UV.y;
	float t = TIME + own * 40.0;
	float a = texture(noise, vec2(x * 0.16 + own, y * 0.24 - t * 0.42)).r - 0.5;
	float b = texture(noise, vec2(x * 0.42 - own, y * 0.50 - t * 0.85)).g - 0.5;
	x += (a * 1.7 + b * 0.5) * y;
	float wide = 0.62 * pow(max(1.0 - y, 0.0), 0.75) * smoothstep(-0.04, 0.16, y);
	float body = (1.0 - abs(x) / max(wide, 0.001)) * (1.0 - y * 0.55) + a * 0.9 + b * 0.7;
	float glow = smoothstep(0.02, 0.55, body) * smoothstep(1.0, 0.82, y);
	vec3 color = mix(fire * fire * 0.8, fire, smoothstep(0.0, 0.5, body));
	color = mix(color, vec3(1.0, 0.86, 0.60), smoothstep(0.48, 1.05, body) * 0.85);
	ALBEDO = color * glow * power;
}
