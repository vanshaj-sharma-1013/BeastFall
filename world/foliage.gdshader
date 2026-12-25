shader_type spatial;
render_mode cull_disabled, specular_disabled;

// Trees, bushes, plants and palms. UV2.x picks the texture layer (0-2 bark, 3 and up leaves,
// 8 plain). Instance data: rgb leaf tint, a snow cover.

uniform sampler2DArray layers : source_color, filter_linear_mipmap, repeat_enable;
uniform float wind = 1.0;

varying flat float layer;
varying flat float snow;
varying vec3 soft_normal;
varying float up;

void vertex() {
	layer = floor(UV2.x + 0.5);
	snow = INSTANCE_CUSTOM.a;
	float leaf = step(2.5, layer);
	float flutter = leaf * step(layer, 7.5);
	// Colours are stored gamma encoded.
	COLOR.rgb = COLOR.rgb * COLOR.rgb * mix(vec3(1.0), INSTANCE_CUSTOM.rgb, leaf);
	vec3 root = MODEL_MATRIX[3].xyz;
	float beat = TIME * 1.1 + dot(root.xz, vec2(0.11, 0.07));
	float lean = VERTEX.y * VERTEX.y * 0.0011;
	VERTEX.xz += vec2(sin(beat), cos(beat * 0.83)) * lean * wind;
	VERTEX += NORMAL * sin(TIME * 3.4 + dot(VERTEX, vec3(1.7, 2.3, 1.1))) * 0.035 * flutter * wind;
	soft_normal = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	up = normalize(mat3(MODEL_MATRIX) * NORMAL).y;
}

void fragment() {
	vec4 texel = texture(layers, vec3(UV, layer));
	// Keeps leaves full at a distance, where smaller mip levels would thin them out.
	vec2 px = fwidth(UV) * 512.0;
	float mip = max(0.0, log2(max(px.x, px.y)));
	if (texel.a * (1.0 + mip * 0.22) < 0.5) {
		discard;
	}
	vec3 color = texel.rgb * COLOR.rgb;
	color = mix(color, vec3(0.86, 0.91, 0.97), smoothstep(0.25, 0.75, up + texel.g * 0.3) * snow);
	ALBEDO = color;
	NORMAL = soft_normal;
	ROUGHNESS = 1.0;
}

void light() {
	// Light wraps around and glows through leaves a little.
	float lit = clamp(dot(NORMAL, LIGHT) * 0.68 + 0.32, 0.0, 1.0);
	float through = pow(clamp(dot(-VIEW, LIGHT), 0.0, 1.0), 4.0) * 0.45 * step(2.5, layer);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (lit * lit * 1.1 + through) / PI;
}
