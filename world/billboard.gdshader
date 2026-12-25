shader_type spatial;
render_mode cull_disabled, specular_disabled, world_vertex_coords, shadows_disabled;

// Distant trees: one camera-facing card each. Instance data: r sheet cell, g brightness, b snow.

uniform sampler2D sheet : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 cells = vec2(8.0, 3.0);

varying float snow;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float size = length(MODEL_MATRIX[1].xyz);
	vec3 to_eye = CAMERA_POSITION_WORLD - root;
	vec2 flat_eye = normalize(to_eye.xz + vec2(0.0001));
	vec3 right = vec3(flat_eye.y, 0.0, -flat_eye.x);
	vec2 corner = vec2(UV.x - 0.5, 1.0 - UV.y);
	VERTEX = root + right * corner.x * size + vec3(0.0, corner.y * size, 0.0);
	// Rounded normals, so the card is shaded like the tree it replaces.
	NORMAL = normalize(vec3(flat_eye.x, 0.0, flat_eye.y) * 0.45 + right * corner.x * 1.1 + vec3(0.0, 0.35 + corner.y * 0.7, 0.0));
	float cell = floor(INSTANCE_CUSTOM.r + 0.5);
	UV = (vec2(mod(cell, cells.x), floor(cell / cells.x)) + UV) / cells;
	COLOR.rgb = vec3(INSTANCE_CUSTOM.g);
	snow = INSTANCE_CUSTOM.b;
}

void fragment() {
	vec4 texel = texture(sheet, UV);
	if (texel.a < 0.42) {
		discard;
	}
	vec3 color = texel.rgb * COLOR.rgb;
	float light = dot(texel.rgb, vec3(0.4));
	ALBEDO = mix(color, vec3(0.62, 0.70, 0.80) + light, snow * 0.55);
	ROUGHNESS = 1.0;
}

void light() {
	float lit = clamp(dot(NORMAL, LIGHT) * 0.68 + 0.32, 0.0, 1.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * lit * lit * 1.1 / PI;
}
