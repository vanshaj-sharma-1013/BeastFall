shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;

// Floating health bar that always faces the camera. `ratio` is the health left, 0 to 1.

uniform float ratio : hint_range(0.0, 1.0) = 1.0;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	vec3 color = UV.x < ratio ? mix(vec3(0.85, 0.15, 0.12), vec3(0.35, 0.8, 0.25), smoothstep(0.3, 0.7, ratio)) : vec3(0.12);
	if (UV.y < 0.18 || UV.y > 0.82 || UV.x < 0.015 || UV.x > 0.985) {
		color = vec3(0.02);
	}
	ALBEDO = color;
}
