shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// Storm wall between unlocked and locked regions. One transparent layer, no textures.

uniform vec3 mist_color : source_color = vec3(0.52, 0.58, 0.68);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float along = world_pos.x + world_pos.z;
	float swirl = sin(along * 0.23 + TIME * 0.7) * sin(world_pos.y * 0.31 - TIME * 0.5 + along * 0.07);
	ALBEDO = mist_color * (0.85 + swirl * 0.15);
	ALPHA = clamp((1.0 - smoothstep(0.35, 1.0, 1.0 - UV.y)) * (0.72 + swirl * 0.2), 0.0, 1.0);
}
