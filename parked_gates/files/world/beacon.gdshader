shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// The glow in the sky above a gate, to find it from afar. It fades away for whoever comes close.

uniform vec3 fire : source_color = vec3(1.0, 0.32, 0.05);
uniform float power = 1.0;

varying float near;

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 off = CAMERA_POSITION_WORLD - at;
	vec3 to_eye = normalize(vec3(off.x, 0.0, off.z));
	vec3 across = vec3(to_eye.z, 0.0, -to_eye.x) * length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(across, 0.0), MODEL_MATRIX[1], vec4(to_eye, 0.0), MODEL_MATRIX[3]);
	near = smoothstep(45.0, 190.0, length(off.xz));
}

void fragment() {
	float x = abs(UV.x * 2.0 - 1.0);
	float y = 1.0 - UV.y;
	float glow = pow(1.0 - x, 2.5) * pow(1.0 - y, 1.6) * (0.85 + 0.15 * sin(TIME * 1.3 + y * 9.0));
	ALBEDO = fire * glow * near * (0.12 + 0.38 * power);
}
